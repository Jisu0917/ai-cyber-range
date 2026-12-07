<#
.SYNOPSIS
  [수업 시간] AI Cyber Range 실행: SOC + Kali + 타깃 1대를 켜고, 타깃에 Wazuh 에이전트를 붙인 뒤 검증한다.
.DESCRIPTION
  prepare.ps1 을 먼저 실행해 두어야 한다 (다운로드·SOC 설치 완료 상태).
  prepare 없이 실행해도 동작은 하지만, 다운로드 때문에 1시간 이상 걸릴 수 있다.
  시나리오 A = Linux 타깃(Rocky), 시나리오 B = Windows Server 2008 R2 타깃.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1                       # 프로필 자동, 시나리오 A
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Profile lite -Scenario B
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Stop                 # 실습 종료 (전부 정상 종료)
#>
param(
    [ValidateSet('auto', 'lite', 'standard')][string]$Profile = 'auto',
    [ValidateSet('A', 'B')][string]$Scenario = 'A',
    [string]$VmDir,
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'range-common.ps1')
if ($VmDir) { $env:RANGE_VM_DIR = $VmDir }
. (Join-Path $PSScriptRoot 'env.ps1') | Out-Null
$lab = Split-Path $env:RANGE_ROOT -Parent
$script:RangeLog = Join-Path $lab ("_cache\logs\setup-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
New-Item -ItemType Directory -Force (Split-Path $script:RangeLog) | Out-Null

$Profile = Resolve-Profile $Profile
$env:RANGE_PROFILE = $Profile
$net = Get-LabNet
if ($net) { $env:RANGE_LAB_NET = $net }
$target = if ($Scenario -eq 'A') { 'rocky' } else { 'win' }
$vagrantDir = Join-Path $env:RANGE_ROOT 'vagrant'

Push-Location $vagrantDir
try {
    Ensure-VagrantOnPath   # 새 창에서 vagrant 가 PATH 에 없으면 자동 탐지해 추가 (없으면 안내 후 중단)

    if ($Stop) {
        Invoke-Timed '실습 종료 (모든 VM 정상 종료)' { Invoke-Native 'vagrant' @('halt') }
        Show-StepTimes; return
    }

    Invoke-Timed '1. 사전 점검' {
        if (-not $net) { throw 'VMnet1(host-only) 을 찾을 수 없습니다.' }
        if (-not (Get-Service VagrantVMware -ErrorAction SilentlyContinue)) { throw 'vagrant-vmware-utility 가 없습니다 → prepare.ps1 을 먼저 실행하세요.' }
        $free = Get-FreeRamGB
        # v2: lite now runs a desktop (GUI) in every VM, so it needs a bit more free RAM than v1.
        $need = if ($Profile -eq 'lite') { 10 } else { 13 }
        Write-Ok "프로필 $Profile / 시나리오 $Scenario (타깃: $target) / 실습망 $net.0/24 / 여유 RAM ${free}GB"
        if ($free -lt $need) { Write-Warn2 "여유 RAM 이 ${need}GB 보다 적습니다. 브라우저 탭·Steam·Epic·Docker Desktop 을 종료하세요." }
        if ($Scenario -eq 'B' -and -not ((vagrant box list) -match 'range/win2008r2')) { throw 'Windows box(range/win2008r2) 가 없습니다 → prepare.ps1 -WindowsBox <경로>' }
        # 다른 시나리오의 타깃이 켜져 있으면 끈다 (동시 실행은 SOC + Kali + 타깃 1대)
        $other = if ($target -eq 'rocky') { 'win' } else { 'rocky' }
        & vagrant status $other 2>$null | Select-String 'running' | ForEach-Object { Write-Warn2 "$other 가 켜져 있어 종료합니다."; Invoke-Native 'vagrant' @('halt', $other) }
    }

    Invoke-Timed '2. SOC 켜기 + 설치 확인 (Wazuh, Shuffle, ML API)' {
        # VM 을 손으로 미리 켜면 공유폴더(/vagrant)가 안 붙어 ansible 플레이북을 못 찾는다 → 자동 복구.
        Ensure-GuestSyncedFolder 'soc' '/vagrant/ansible/soc.yml'
        Invoke-Native 'vagrant' @('up', 'soc', '--provision')
    }

    Invoke-Timed '3. Kali (공격 VM) 켜기' {
        # Kali 도 손으로 미리 켜면 업로드된 스크립트(/vagrant/scripts)가 없을 수 있다 → 자동 복구.
        Ensure-GuestSyncedFolder 'kali' '/vagrant/scripts'
        Invoke-Native 'vagrant' @('up', 'kali')
    }

    Invoke-Timed "4. 타깃($target) 켜기 + Wazuh 에이전트 연결" {
        Invoke-Native 'vagrant' @('up', $target, '--provision')
    }

    Invoke-Timed '5. 검증' {
        # 타깃 에이전트는 시나리오에 따라 다르다 (A=range-rocky, B=range-win).
        # verify-agents 는 ready 모드로 돈다: 원클릭은 공격을 돌리지 않으므로 연결·건강성만 본다.
        $agent = "range-$target"
        $checks = @(
            @{ script = '/vagrant/scripts/guest/verify-wazuh.sh';   cmd = "sudo bash /vagrant/scripts/guest/verify-wazuh.sh $net.10" },
            @{ script = '/vagrant/scripts/guest/verify-shuffle.sh'; cmd = "sudo bash /vagrant/scripts/guest/verify-shuffle.sh $net.10" },
            @{ script = '/vagrant/scripts/guest/verify-agents.sh';  cmd = "sudo bash /vagrant/scripts/guest/verify-agents.sh $agent $net.20 ready" }
        )
        $fail = 0
        foreach ($c in $checks) {
            if (-not (Test-Path (Join-Path $env:RANGE_ROOT ($c.script -replace '^/vagrant/', '')))) { Write-Warn2 "$($c.script) 없음 → 건너뜀"; continue }
            & vagrant ssh soc -c $c.cmd 2>&1 | ForEach-Object { $l = "$_"; Write-Host "  $l"; Add-Content $script:RangeLog $l }
            if ($LASTEXITCODE -eq 0) { Write-Ok $c.script } else { Write-Fail $c.script; $fail++ }
        }
        # 실습망 통신: Kali → SOC, Kali → 타깃 (TS-002: 원격 명령에 큰따옴표 금지)
        $tip = if ($target -eq 'rocky') { "$net.31" } else { "$net.40" }
        $ping = "for ip in $net.10 $tip; do echo == kali to `$ip; ping -c 2 -W 2 -I eth1 `$ip | tail -1; done"
        & vagrant ssh kali -c $ping 2>&1 | ForEach-Object { Write-Host "  $_"; Add-Content $script:RangeLog "$_" }
        if ($fail) { throw "검증 실패 $fail 건 (로그 확인)" }
    }

    Show-StepTimes
    Write-Host ""
    Write-Host "실습 준비 완료 (프로필 $Profile, 시나리오 $Scenario)" -ForegroundColor Green
    if ($Profile -eq 'lite') {
        Write-Host "  [GUI] lite 프로필은 각 VM 이 VMware 창(바탕화면+터미널)으로 뜹니다." -ForegroundColor Cyan
        Write-Host "        학생은 VM 바탕화면의 'Lab Terminal' 을 열어 직접 스크립트를 실행합니다:"
        Write-Host "          공격(Kali) : ~/lab/01-scan.sh → 02-attack-ssh.sh → 03-reach-test.sh"
        Write-Host "          방어(SOC)  : sudo ~/lab/01-watch-pending.sh → 02-approve.sh yes → 03-show-block.sh"
    }
    Write-Host "  Wazuh 대시보드 : https://$net.10        (계정: soc\secrets\ACCESS-wazuh.txt)"
    Write-Host "  Shuffle        : https://$net.10:3443   (계정: soc\secrets\ACCESS-shuffle.txt)"
    Write-Host "  공격 VM 접속   : cd vagrant; vagrant ssh kali   (GUI 는 VM 창에서 바로 터미널)"
    Write-Host "  실습 종료      : .\scripts\setup.ps1 -Stop"
    Write-Host "  [안내] VM 은 VMware 에서 손으로 켜지 마세요. 이 스크립트(vagrant)가 켜야 공유폴더·네트워크가 제대로 붙습니다." -ForegroundColor DarkYellow
    Write-Host "  로그           : $script:RangeLog"
}
catch {
    Write-Fail $_.Exception.Message
    Write-Host "로그: $script:RangeLog" -ForegroundColor Yellow
    exit 1
}
finally { Pop-Location }
