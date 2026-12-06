<#
.SYNOPSIS
  [수업 전, 집에서] AI Cyber Range 준비: 사전 점검 → 도구 설치 → box 다운로드 → SOC 설치(컨테이너 이미지 다운로드)
.DESCRIPTION
  다운로드가 많은 작업(약 13GB)을 모두 여기서 끝낸다. 수업 시간에는 setup.ps1 만 실행한다.
  미리 설치되어 있어야 하는 것: VMware Workstation 17 이상, Vagrant 2.4 이상 (둘 다 관리자 설치).
  관리자 권한이 필요한 단계(vagrant-vmware-utility 설치)에서는 UAC 창이 뜬다 → 직접 "예"를 누른다.
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1                 # 기본 프로필 lite
  powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1 -Profile lite   # 16GB PC
  powershell -ExecutionPolicy Bypass -File .\scripts\prepare.ps1 -VmDir D:\range-vms
#>
param(
    [ValidateSet('auto', 'lite', 'standard')][string]$Profile = 'auto',
    [string]$VmDir,                 # VM 디스크 위치 (기본: env.ps1 의 RANGE_VM_DIR = D:\security-lab-vms)
    [switch]$SkipSoc,               # box 만 받고 SOC 설치는 건너뜀
    [string]$WindowsBox             # 미리 받은 win2008r2-vmware.box 경로 (강사 배포본)
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'range-common.ps1')
if ($VmDir) { $env:RANGE_VM_DIR = $VmDir }
. (Join-Path $PSScriptRoot 'env.ps1') | Out-Null
$lab = Split-Path $env:RANGE_ROOT -Parent
$script:RangeLog = Join-Path $lab ("_cache\logs\prepare-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
New-Item -ItemType Directory -Force (Split-Path $script:RangeLog) | Out-Null

$Profile = Resolve-Profile $Profile
$env:RANGE_PROFILE = $Profile

# Box version pinning mirrors the Vagrantfile: standard pins exact versions (reproducible),
# lite reuses whatever version of each box the student already has (no re-download).
# Override: RANGE_PIN_BOXVER=on|off.
$Pin = switch ($env:RANGE_PIN_BOXVER) {
    'on'    { $true }
    'off'   { $false }
    default { $Profile -ne 'lite' }
}

# box 목록 (Vagrantfile 과 같은 버전으로 고정)
$Boxes = @(
    @{ name = 'bento/ubuntu-22.04'; version = '202510.26.0' },
    @{ name = 'bento/rockylinux-8'; version = '202510.26.0' },
    @{ name = 'kalilinux/rolling';  version = '2026.2.0' }
)
# 어느 box가 어느 머신에 쓰이는지 (버전 선택 시 머신별 RANGE_BOXVER_<NAME> 로 저장하기 위함)
$BoxMachines = @{
    'bento/ubuntu-22.04' = @('soc', 'ubuntu')
    'bento/rockylinux-8' = @('rocky')
    'kalilinux/rolling'  = @('kali')
}
$CacheRoot = Join-Path $lab '_cache'
$UtilityVersion = '1.0.24'

try {
    Invoke-Timed '1. 사전 점검' {
        $vmw = Get-VMwareVersion
        if (-not $vmw) { throw 'VMware Workstation 이 설치되어 있지 않습니다 (17 이상 필요).' }
        if ($vmw -lt [version]'17.0') { throw "VMware Workstation $vmw → 17 이상이 필요합니다." }
        Write-Ok "VMware Workstation $vmw"
        Ensure-Vagrant $lab   # 없으면 설치 (VMware WS만 있고 Vagrant 미설치인 PC 대응)

        $ram = Get-HostRamGB; $free = Get-FreeRamGB
        $thr = (Get-CimInstance Win32_Processor | Measure-Object NumberOfLogicalProcessors -Sum).Sum
        Write-Ok "RAM ${ram}GB (여유 ${free}GB), CPU ${thr}스레드 → 프로필: $Profile"
        if ($ram -lt 15) { throw "RAM ${ram}GB → 최소 16GB 가 필요합니다." }
        if ($thr -lt 8) { Write-Warn2 'CPU 8스레드 미만 → SOC vCPU 를 2로 자동 조정합니다.' }

        $vmDrive = (Split-Path $env:RANGE_VM_DIR -Qualifier).TrimEnd(':')
        $cacheDrive = (Split-Path $env:VAGRANT_HOME -Qualifier).TrimEnd(':')
        $vmFree = [int]((Get-PSDrive $vmDrive).Free / 1GB); $cacheFree = [int]((Get-PSDrive $cacheDrive).Free / 1GB)
        Write-Ok "디스크 여유: VM 위치 ${vmDrive}: ${vmFree}GB / 캐시 위치 ${cacheDrive}: ${cacheFree}GB"
        $need = if ($vmDrive -eq $cacheDrive) { 80 } else { 50 }
        if ($vmFree -lt $need) { throw "VM 디스크 위치 여유가 ${need}GB 이상 필요합니다 (현재 ${vmFree}GB)." }
        if ($cacheFree -lt 30) { throw "캐시 위치 여유가 30GB 이상 필요합니다 (현재 ${cacheFree}GB)." }

        $net = Get-LabNet
        if (-not $net) { throw 'VMware host-only 네트워크(VMnet1)를 찾을 수 없습니다. VMware Virtual Network Editor 에서 VMnet1 을 확인하세요.' }
        $env:RANGE_LAB_NET = $net
        Write-Ok "실습망(VMnet1): $net.0/24 → SOC $net.10 / Kali $net.20 / Rocky $net.31 / Windows $net.40"

        $heavy = Get-Process steam, EpicGamesLauncher, 'Docker Desktop' -ErrorAction SilentlyContinue
        if ($heavy) { Write-Warn2 ("메모리를 많이 쓰는 앱이 실행 중입니다: " + (($heavy.Name | Sort-Object -Unique) -join ', ') + ' → 트레이에서 직접 종료하세요 (TS-004).') }
    }

    Invoke-Timed '2. vagrant-vmware-utility (VMware 연동 서비스)' {
        if (Get-Service VagrantVMware -ErrorAction SilentlyContinue) { Write-Ok '이미 설치됨 → 건너뜀'; return }
        $dl = Join-Path $lab "_cache\downloads\vagrant-vmware-utility_$UtilityVersion"
        New-Item -ItemType Directory -Force $dl | Out-Null
        $base = "https://releases.hashicorp.com/vagrant-vmware-utility/$UtilityVersion"
        $msi = "vagrant-vmware-utility_${UtilityVersion}_windows_amd64.msi"
        $ProgressPreference = 'SilentlyContinue'
        Invoke-WebRequest "$base/$msi" -OutFile "$dl\$msi" -UseBasicParsing
        Invoke-WebRequest "$base/vagrant-vmware-utility_${UtilityVersion}_SHA256SUMS" -OutFile "$dl\SHA256SUMS" -UseBasicParsing
        $exp = ((Get-Content "$dl\SHA256SUMS") | Where-Object { $_ -match [regex]::Escape($msi) }).Split(' ')[0]
        $act = (Get-FileHash "$dl\$msi" -Algorithm SHA256).Hash.ToLower()
        if ($exp -ne $act) { throw 'vagrant-vmware-utility 체크섬 불일치' }
        if ((Get-AuthenticodeSignature "$dl\$msi").Status -ne 'Valid') { throw 'vagrant-vmware-utility 서명 검증 실패' }
        Write-Ok '체크섬·서명 확인 → 설치 (UAC 창에서 "예")'
        $p = Start-Process msiexec.exe -ArgumentList "/i `"$dl\$msi`" /qb /norestart /l*v `"$dl\install.log`"" -Verb RunAs -Wait -PassThru
        if ($p.ExitCode -ne 0) { throw "msiexec exit $($p.ExitCode)" }
        Start-Sleep 10
        Write-Ok ("서비스 상태: " + (Get-Service VagrantVMware).Status)
    }

    Invoke-Timed '3. vagrant-vmware-desktop 플러그인' {
        if ((vagrant plugin list) -match 'vagrant-vmware-desktop') { Write-Ok '이미 설치됨 → 건너뜀'; return }
        Invoke-Native 'vagrant' @('plugin', 'install', 'vagrant-vmware-desktop')
    }

    $boxStep = if ($Pin) { '4. box 다운로드 (약 7GB, 가장 오래 걸림)' } else { '4. box 준비 (로컬 박스/오프라인 시드 재사용)' }
    Invoke-Timed $boxStep {
        $SeedDir = $env:RANGE_BOX_SEED
        if ($SeedDir -and (Test-Path $SeedDir)) { Write-Ok "오프라인 박스 시드 폴더: $SeedDir (여기 <박스>.box 가 있으면 다운로드 대신 가져옴)" }
        $have = vagrant box list 2>$null
        foreach ($b in $Boxes) {
            # (A) 이 박스를 쓰는 머신이 모두 RANGE_BOX_<머신> 으로 다른 박스를 지정했으면 기본 박스는 건너뜀
            $mns = $BoxMachines[$b.name]
            $ovrCount = @($mns | Where-Object { [Environment]::GetEnvironmentVariable("RANGE_BOX_$($_.ToUpper())") }).Count
            if ($mns.Count -gt 0 -and $ovrCount -eq $mns.Count) { Write-Ok "$($b.name): 머신별 지정 박스 사용 → 다운로드 건너뜀"; continue }
            # (B) 로컬에 없고 오프라인 시드가 있으면 시드에서 가져온다(다운로드 안 함)
            $present = [bool]($have -match ([regex]::Escape($b.name) + '\s+\(vmware_desktop'))
            if (-not $present -and (Import-SeedBox $SeedDir $b.name)) { $have = vagrant box list 2>$null }

            if ($Pin) {
                # standard: 정확한 버전으로 고정 (없으면 그 버전 다운로드)
                if ($have -match ([regex]::Escape($b.name) + '\s+\(vmware_desktop, ' + [regex]::Escape($b.version))) { Write-Ok "$($b.name) $($b.version) 이미 있음"; continue }
                Invoke-Native 'vagrant' @('box', 'add', $b.name, '--box-version', $b.version, '--provider', 'vmware_desktop', '--architecture', 'amd64')
            }
            else {
                # lite: 로컬 박스를 재사용(버전 무관)한다. 같은 box가 여러 버전 있으면 고르게 하고,
                # 선택을 머신별로 저장(env.ps1 이 매 세션 RANGE_BOXVER_<MACHINE> 로 로드).
                $choice = Select-BoxVersion $b.name           # '' / 'NEW' / '<버전>'
                $pinVer = if ($choice -and $choice -ne 'NEW') { $choice } else { '' }
                foreach ($mName in $BoxMachines[$b.name]) { Save-BoxChoice $CacheRoot $mName $pinVer }
                if ($choice -eq 'NEW') {
                    Write-Warn2 "$($b.name) 새 버전 다운로드(새 VM 생성)"
                    Invoke-Native 'vagrant' @('box', 'add', $b.name, '--provider', 'vmware_desktop', '--architecture', 'amd64')
                }
                elseif ($have -match ([regex]::Escape($b.name) + '\s+\(vmware_desktop')) {
                    Write-Ok "$($b.name) 로컬 박스 재사용 → 다운로드 건너뜀"
                }
                else {
                    Write-Warn2 "$($b.name) 로컬에 없음 → 최신 버전 다운로드"
                    Invoke-Native 'vagrant' @('box', 'add', $b.name, '--provider', 'vmware_desktop', '--architecture', 'amd64')
                }
            }
        }
        # Windows 타깃용 Wazuh 에이전트 MSI (2008 R2 는 TLS 1.2 가 없어 VM 안에서 못 받는다 - 07 문서)
        $msi = Join-Path $lab '_cache\downloads\wazuh-agent-4.14.11-1.msi'
        New-Item -ItemType Directory -Force (Split-Path $msi) | Out-Null
        if (-not (Test-Path $msi)) {
            $ProgressPreference = 'SilentlyContinue'
            Invoke-WebRequest 'https://packages.wazuh.com/4.x/windows/wazuh-agent-4.14.11-1.msi' -OutFile $msi -UseBasicParsing
        }
        if ((Get-AuthenticodeSignature $msi).Status -ne 'Valid') { throw 'Wazuh 에이전트 MSI 서명 검증 실패' }
        Write-Ok 'Wazuh 에이전트 MSI (Windows용) 준비됨'
        # Windows 2008 R2 box (시나리오 B) - 배포 라이선스 때문에 공개 다운로드가 없다
        $wb = if ($WindowsBox) { $WindowsBox } else { Join-Path $lab '_cache\boxes\win2008r2-vmware.box' }
        if ($have -match 'range/win2008r2') { Write-Ok 'range/win2008r2 이미 있음' }
        elseif (Test-Path $wb) { Invoke-Native 'vagrant' @('box', 'add', 'range/win2008r2', $wb, '--provider', 'vmware_desktop', '--force') }
        elseif (Import-SeedBox $SeedDir 'range/win2008r2') { Write-Ok 'range/win2008r2 오프라인 시드에서 가져옴' }
        else { Write-Warn2 "Windows box 없음 → (a) 강사 배포 box:  -WindowsBox <경로>   또는   (b) 내 2008 R2 ISO 로 빌드:  `$env:RANGE_WIN_ISO='<내 ISO 경로>'; scripts\build-win2008r2.ps1 -AddBox" }
    }

    if (-not $SkipSoc) {
        Invoke-Timed '5. SOC 설치 (Docker, Wazuh, Shuffle 이미지 약 6GB)' {
            Push-Location (Join-Path $env:RANGE_ROOT 'vagrant')
            try { Invoke-Native 'vagrant' @('up', 'soc', '--provision') } finally { Pop-Location }
        }
        # v2: lite 는 각 VM 에 데스크톱(XFCE)을 설치한다. 그 apt/dnf 다운로드는 인터넷이 필요하므로
        # 수업 전(집, 인터넷 있음)에 Kali·Rocky 를 한 번 켜서 설치를 끝내 둔다. 수업 때 setup.ps1 은
        # 이미 설치된 데스크톱을 띄우기만 한다. (standard=헤드리스는 이 단계를 건너뛴다.)
        if ($Profile -eq 'lite' -and $env:RANGE_GUI -ne 'off') {
            Invoke-Timed '5b. lite GUI: Kali·Rocky 데스크톱 미리 설치 (집에서 1회)' {
                Push-Location (Join-Path $env:RANGE_ROOT 'vagrant')
                try {
                    # 한 번에 한 대씩만 켠다(SOC 와 합쳐 최대 2대). SOC 는 켜진 상태라 Rocky 에이전트가 등록된다.
                    Invoke-Native 'vagrant' @('up', 'kali', '--provision')
                    Invoke-Native 'vagrant' @('halt', 'kali')
                    Invoke-Native 'vagrant' @('up', 'rocky', '--provision')
                    Invoke-Native 'vagrant' @('halt', 'rocky')
                } finally { Pop-Location }
            }
        }
        Invoke-Timed '6. 종료 (수업 때 setup.ps1 로 다시 켬)' {
            Push-Location (Join-Path $env:RANGE_ROOT 'vagrant')
            try { Invoke-Native 'vagrant' @('halt', 'soc') } finally { Pop-Location }
        }
    }

    Show-StepTimes
    Write-Host ""
    Write-Host "준비 완료. 수업 시간에는:  powershell -ExecutionPolicy Bypass -File .\scripts\setup.ps1 -Profile $Profile" -ForegroundColor Green
    Write-Host "로그: $script:RangeLog"
}
catch {
    Write-Fail $_.Exception.Message
    Write-Host "로그: $script:RangeLog" -ForegroundColor Yellow
    exit 1
}
