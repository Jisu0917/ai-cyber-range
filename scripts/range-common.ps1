# 공통 함수 (prepare.ps1 / setup.ps1 에서 dot-source)
# Windows PowerShell 5.1 호환. 이 파일은 UTF-8 BOM 으로 저장해야 한글이 깨지지 않는다 (TS-003).

$script:RangeLog = $null
$script:StepTimes = New-Object System.Collections.Generic.List[object]

function Write-Step([string]$msg) { Write-Host ""; Write-Host "==== $msg" -ForegroundColor Cyan; if ($script:RangeLog) { Add-Content $script:RangeLog "==== $msg" } }
function Write-Ok([string]$msg)   { Write-Host "  [OK]   $msg" -ForegroundColor Green;  if ($script:RangeLog) { Add-Content $script:RangeLog "[OK] $msg" } }
function Write-Warn2([string]$msg){ Write-Host "  [주의] $msg" -ForegroundColor Yellow; if ($script:RangeLog) { Add-Content $script:RangeLog "[WARN] $msg" } }
function Write-Fail([string]$msg) { Write-Host "  [실패] $msg" -ForegroundColor Red;    if ($script:RangeLog) { Add-Content $script:RangeLog "[FAIL] $msg" } }

function Invoke-Timed([string]$name, [scriptblock]$block) {
    Write-Step $name
    $t = Get-Date
    & $block
    $min = ((Get-Date) - $t).TotalMinutes
    $script:StepTimes.Add([pscustomobject]@{ 단계 = $name; 분 = [math]::Round($min, 1) })
    Write-Host ("  ({0:N1}분)" -f $min) -ForegroundColor DarkGray
}

function Invoke-Native([string]$exe, [string[]]$argv) {
    # 외부 명령 실행 + 종료 코드 확인 (출력은 화면과 로그에 함께)
    & $exe @argv 2>&1 | ForEach-Object { $l = "$_"; Write-Host "  $l"; if ($script:RangeLog) { Add-Content $script:RangeLog $l } }
    if ($LASTEXITCODE -ne 0) { throw "$exe $($argv -join ' ') 실패 (exit $LASTEXITCODE)" }
}

function Get-VMwareVersion {
    foreach ($p in 'C:\Program Files (x86)\VMware\VMware Workstation\vmware.exe', 'C:\Program Files\VMware\VMware Workstation\vmware.exe') {
        if (Test-Path $p) { return [version]((Get-Item $p).VersionInfo.ProductVersion -replace '\s.*$', '') }
    }
    return $null
}

function Get-LabNet {
    # 노트북마다 다른 vmnet1(host-only) 서브넷을 감지 (TS-008). 예: 192.168.3
    $ip = Get-NetIPAddress -InterfaceAlias 'VMware Network Adapter VMnet1' -AddressFamily IPv4 -ErrorAction SilentlyContinue | Select-Object -First 1
    if (-not $ip) { return $null }
    if ($ip.PrefixLength -ne 24) { Write-Warn2 "vmnet1 서브넷이 /$($ip.PrefixLength) 입니다. /24 기준으로 계산합니다." }
    return ($ip.IPAddress -split '\.')[0..2] -join '.'
}

function Get-HostRamGB { [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1) }
function Get-FreeRamGB { [math]::Round((Get-CimInstance Win32_OperatingSystem).FreePhysicalMemory / 1MB, 1) }

function Resolve-Profile([string]$requested) {
    if ($requested -and $requested -ne 'auto') { return $requested }
    # Default is lite (student distribution: smaller VMs, reuses local boxes). Big machines can
    # still opt into standard with -Profile standard / $env:RANGE_PROFILE='standard'.
    return 'lite'
}

function Ensure-Vagrant([string]$lab) {
    # 학생/교수 PC에 VMware WS는 있으나 Vagrant가 없을 수 있다 → 없으면 설치한다
    # (vagrant-vmware-utility 설치 단계와 같은 방식: 체크섬+서명 검증 후 UAC 설치).
    if (Get-Command vagrant -ErrorAction SilentlyContinue) {
        Write-Ok ("Vagrant " + ((vagrant --version) -replace 'Vagrant ', '') + " (이미 설치됨)")
        return
    }
    $ver = '2.4.3'
    Write-Warn2 "Vagrant 미설치 → $ver 설치를 진행합니다 (UAC 창에서 '예')."
    $dl = Join-Path $lab "_cache\downloads\vagrant_$ver"
    New-Item -ItemType Directory -Force $dl | Out-Null
    $msi  = "vagrant_${ver}_windows_amd64.msi"
    $base = "https://releases.hashicorp.com/vagrant/$ver"
    [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
    $ProgressPreference = 'SilentlyContinue'
    Invoke-WebRequest "$base/$msi" -OutFile "$dl\$msi" -UseBasicParsing
    Invoke-WebRequest "$base/vagrant_${ver}_SHA256SUMS" -OutFile "$dl\SHA256SUMS" -UseBasicParsing
    $exp = ((Get-Content "$dl\SHA256SUMS") | Where-Object { $_ -match [regex]::Escape($msi) }).Split(' ')[0]
    $act = (Get-FileHash "$dl\$msi" -Algorithm SHA256).Hash.ToLower()
    if ($exp -ne $act) { throw 'Vagrant MSI 체크섬 불일치' }
    if ((Get-AuthenticodeSignature "$dl\$msi").Status -ne 'Valid') { throw 'Vagrant MSI 서명 검증 실패' }
    Write-Ok '체크섬·서명 확인 → 설치 (UAC 창에서 "예")'
    $p = Start-Process msiexec.exe -ArgumentList "/i `"$dl\$msi`" /qb /norestart" -Verb RunAs -Wait -PassThru
    if ($p.ExitCode -ne 0 -and $p.ExitCode -ne 3010) { throw "Vagrant 설치 실패 (msiexec exit $($p.ExitCode))" }
    foreach ($b in 'C:\Program Files\Vagrant\bin', 'C:\HashiCorp\Vagrant\bin') { if (Test-Path $b) { $env:PATH = "$b;$env:PATH" } }
    if (-not (Get-Command vagrant -ErrorAction SilentlyContinue)) {
        throw 'Vagrant 설치는 됐으나 이 창의 PATH에서 못 찾습니다 → 새 PowerShell 창을 열어 prepare.ps1 을 다시 실행하세요.'
    }
    Write-Ok ("Vagrant 설치됨: " + ((vagrant --version) -replace 'Vagrant ', ''))
}

function Get-BoxVersions([string]$name) {
    # 로컬에 설치된 이 box(vmware_desktop)의 버전 목록
    $list = (vagrant box list 2>$null) | Where-Object { $_ -match ([regex]::Escape($name) + '\s+\(vmware_desktop,') }
    @($list | ForEach-Object { if ($_ -match '\(vmware_desktop,\s*([^,\)]+)') { $Matches[1].Trim() } }) | Sort-Object -Unique
}

function Select-BoxVersion([string]$name) {
    # 같은 box가 여러 버전 설치돼 있으면 어느 것을 쓸지(또는 새로 받을지) 고르게 한다.
    # 반환값: ''=선택 없음(기존 1개 재사용/newest) / 'NEW'=새로 받기 / '<버전>'=이 버전으로 고정
    $vers = Get-BoxVersions $name
    if ($vers.Count -le 1) { return '' }   # 0개 또는 1개면 고를 것이 없다
    Write-Warn2 "$name : 로컬에 여러 버전이 있습니다. 어느 것을 쓸까요?"
    for ($i = 0; $i -lt $vers.Count; $i++) { Write-Host ("    [{0}] {1}" -f ($i + 1), $vers[$i]) }
    Write-Host     "    [n] 새 버전 다운로드(새 VM 생성)"
    $ans = Read-Host "  번호 선택 (엔터=1)"
    if ($ans -match '^[nN]') { return 'NEW' }
    $idx = 0; if ($ans -match '^\d+$') { $idx = [int]$ans - 1 }
    if ($idx -lt 0 -or $idx -ge $vers.Count) { $idx = 0 }
    Write-Ok "$name → $($vers[$idx]) 사용"
    return $vers[$idx]
}

function Save-BoxChoice([string]$cacheRoot, [string]$machine, [string]$version) {
    # 선택한 버전을 _cache\box-choices.env 에 저장 → env.ps1 이 매 세션 RANGE_BOXVER_<MACHINE> 로 로드.
    $file = Join-Path $cacheRoot 'box-choices.env'
    $key = "RANGE_BOXVER_" + $machine.ToUpper()
    $lines = @()
    if (Test-Path $file) { $lines = @(Get-Content $file | Where-Object { $_ -notmatch "^\s*$key\s*=" }) }
    if ($version) { $lines += "$key=$version" }
    Set-Content -Path $file -Value $lines -Encoding ASCII
    Set-Item -Path "Env:$key" -Value $version
}

function Show-StepTimes {
    Write-Step '단계별 소요 시간'
    $script:StepTimes | Format-Table -AutoSize | Out-String | Write-Host
    $total = ($script:StepTimes | Measure-Object 분 -Sum).Sum
    Write-Host ("  합계 {0:N1}분" -f $total) -ForegroundColor Cyan
}
