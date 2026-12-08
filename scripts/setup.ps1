<#
.SYNOPSIS
  [수업 시간] AI Cyber Range 실행: SOC + Kali + 타깃 1대를 켜고, 타깃에 Wazuh 에이전트를 붙인 뒤 검증한다.
.DESCRIPTION
  prepare.ps1 을 먼저 실행해 두어야 한다 (다운로드·SOC 설치 완료 상태).
  prepare 없이 실행해도 동작은 하지만, 다운로드 때문에 1시간 이상 걸릴 수 있다.
  시나리오 A = Linux 타깃(Rocky), 시나리오 B = Windows Server 2008 R2 타깃.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1                       # 전체 설치/프로비전 (최초 1회, 느림)
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Profile lite -Scenario B
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Suspend             # 데모용 일시정지 (RAM 저장)
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Resume              # 데모 시작 (복원, 가장 빠름)
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Start               # 빠른 시작 (provision 생략)
  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Stop                 # 실습 종료 (전부 정상 종료)

  [빠른 데모 흐름] 최초 1회 전체 설치 → 이후 -Suspend 로 정지 → 데모 때 -Resume (내장 SSD면 보통 1~2분).
  -Resume/-Start 는 재프로비저닝을 하지 않습니다(컨테이너 restart 정책으로 스택 자동 복구). 설정을
  바꿔 다시 적용하려면 인자 없이 전체 설치를 한 번 돌리세요. 기본으로 SOC+타깃만 켭니다(-WithKali 로 Kali 포함).
#>
param(
    [ValidateSet('auto', 'lite', 'standard')][string]$Profile = 'auto',
    [ValidateSet('A', 'B')][string]$Scenario = 'A',
    [string]$VmDir,
    [switch]$Start,
    [switch]$Resume,
    [switch]$Suspend,
    [switch]$WithKali,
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

    # VM 상태를 안정적으로 읽는다. 'vagrant status' 의 사람용 출력은 "not running" 처럼 'running' 을
    # 부분 포함해 오판하기 쉬우므로, machine-readable 로 정확한 토큰(running|saved|poweroff|not_created)만 본다.
    function Get-VmState([string]$m) {
        $out = & vagrant status $m --machine-readable 2>$null
        $stateLine = $out | Where-Object { $_ -match ',state,' } | Select-Object -First 1
        if ($stateLine) { return (($stateLine -split ',')[3]).Trim() }
        return 'unknown'
    }

    if ($Stop) {
        Invoke-Timed '실습 종료 (모든 VM 정상 종료)' { Invoke-Native 'vagrant' @('halt') }
        Show-StepTimes; return
    }

    if ($Suspend) {
        # 데모용 빠른 정지: halt(정상 종료) 대신 RAM 상태를 디스크에 저장한다. 다음에 -Resume 하면
        # OS 부팅·컨테이너 기동·OpenSearch 워밍업을 전부 건너뛰고 메모리 스냅샷을 복원한다.
        Invoke-Timed '실습 일시정지 (RAM 상태 저장)' { Invoke-Native 'vagrant' @('suspend') }
        Show-StepTimes
        Write-Host ""
        Write-Host "일시정지 완료. 데모 시작: .\scripts\setup.ps1 -Resume" -ForegroundColor Green
        Write-Host "  (호스트를 재부팅하면 저장상태가 무효가 될 수 있습니다 → 그때는 -Start)" -ForegroundColor DarkYellow
        return
    }

    if ($Resume -or $Start) {
        # 빠른 시작: 재프로비저닝(ansible 전체 재실행)을 하지 않는다. 컨테이너 재시작 정책
        # (wazuh=always, shuffle/ml=unless-stopped)으로 스택이 자동 복구되므로, 이미 1회 설치된
        # 랩이라면 이 경로로 수 분 안에(또는 resume 로 1~2분) 데모 준비가 끝난다.
        $modeName = if ($Resume) { '복원(Resume)' } else { '빠른 시작(Start, provision 생략)' }
        $machines = @('soc', $target)
        if ($WithKali) { $machines += 'kali' }

        Invoke-Timed '사전 점검 (빠른 시작)' {
            if (-not $net) { throw 'VMnet1(host-only) 을 찾을 수 없습니다.' }
            if (-not (Get-Service VagrantVMware -ErrorAction SilentlyContinue)) { throw 'vagrant-vmware-utility 가 없습니다 → prepare.ps1 을 먼저 실행하세요.' }
            # 다른 시나리오의 타깃이 켜져/저장돼 있으면 정리한다 (동시 실행은 SOC + 타깃 1대).
            # 다른 시나리오의 타깃 정리는 best-effort: 이 데모에 꼭 필요한 게 아니므로, halt 가
            # 일시적 vmx 락(EACCES) 등으로 실패해도 빠른 시작 전체를 중단시키지 않는다.
            $other = if ($target -eq 'rocky') { 'win' } else { 'rocky' }
            if ((Get-VmState $other) -in @('running', 'suspended', 'saved')) {
                Write-Warn2 "$other 는 이 데모에 불필요 → halt 시도"
                try { Invoke-Native 'vagrant' @('halt', $other) }
                catch {
                    Start-Sleep -Seconds 3
                    try { Invoke-Native 'vagrant' @('halt', $other, '-f') }
                    catch { Write-Warn2 "$other halt 실패(무시하고 계속 진행): $($_.Exception.Message)" }
                }
            }
        }

        Invoke-Timed "$modeName : $($machines -join ', ')" {
            foreach ($m in $machines) {
                $st = Get-VmState $m
                if ($st -eq 'running') { Write-Ok "$m 이미 실행 중 → 건너뜀"; continue }
                if ($st -eq 'not_created') { Write-Warn2 "$m 미생성 → 최초 전체 설치 필요(.\scripts\setup.ps1). 지금은 생성/프로비전됩니다." }
                if ($st -in @('suspended', 'saved')) {
                    # vmware_desktop 은 일시정지를 :suspended 로 보고한다(*.vmss 존재). resume 가 cold up 보다 빠르고,
                    # 무엇보다 여기서 'vagrant up' 을 부르면 DiscardSuspendedState 로 스냅샷이 폐기되어 cold 부팅된다.
                    Invoke-Native 'vagrant' @('resume', $m)
                }
                else {
                    if ($Resume) { Write-Warn2 "$m 일시정지 상태 아님 → provision 없이 cold start 로 대체" }
                    Invoke-Native 'vagrant' @('up', $m)   # --provision 없음: ansible 재실행 생략, run:always 만 수행
                }
            }
        }

        Invoke-Timed '스택 복구 대기 (Wazuh API + Shuffle)' {
            # 재프로비전을 안 하므로, 스택이 실제로 떴는지만 확인한다 (resume 면 즉시 통과).
            $ready = 'for i in $(seq 1 30); do curl -sk -o /dev/null -w ''%{http_code}'' https://' + $net + '.10:55000/ 2>/dev/null | grep -qE ''^(200|401)$'' && { echo WAZUH_API_READY; break; }; sleep 4; done; printf ''shuffle_health=''; curl -s -o /dev/null -w ''%{http_code}\n'' http://' + $net + '.10:5001/api/v1/_ah/health 2>/dev/null || echo NA'
            & vagrant ssh soc -c $ready 2>&1 | ForEach-Object { Write-Host "  $_"; Add-Content $script:RangeLog "$_" }
        }

        Show-StepTimes
        Write-Host ""
        Write-Host "준비 완료 ($modeName, 시나리오 $Scenario)" -ForegroundColor Green
        Write-Host "  Wazuh 대시보드 : https://$net.10        (계정: soc\secrets\ACCESS-wazuh.txt)"
        Write-Host "  Shuffle        : https://$net.10:3443   (계정: soc\secrets\ACCESS-shuffle.txt)"
        Write-Host "  데모 끝나면    : .\scripts\setup.ps1 -Suspend   (다음에 -Resume 으로 빠르게)"
        Write-Host "  설정 변경 적용 : .\scripts\setup.ps1            (전체 provision, 최초/변경 시에만)"
        return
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
