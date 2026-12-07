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

function Ensure-VagrantOnPath {
    # 설치는 됐는데 새 PowerShell 창의 PATH 에 vagrant 가 아직 안 잡힌 경우(설치 직후 반영 전) 대응:
    # 알려진 설치 폴더를 찾아 이 세션 PATH 에 추가한다. 그래도 없으면 명확한 안내로 중단.
    if (Get-Command vagrant -ErrorAction SilentlyContinue) { return }
    foreach ($b in 'C:\Program Files\Vagrant\bin', 'C:\HashiCorp\Vagrant\bin') {
        if (Test-Path (Join-Path $b 'vagrant.exe')) { $env:PATH = "$b;$env:PATH"; break }
    }
    if (Get-Command vagrant -ErrorAction SilentlyContinue) {
        Write-Ok ("vagrant 경로 자동 추가: " + (Get-Command vagrant).Source)
    }
    else {
        throw 'vagrant 명령을 찾을 수 없습니다 → 먼저 prepare.ps1 로 설치하거나, 새 PowerShell 창에서 다시 실행하세요.'
    }
}

function Ensure-GuestSyncedFolder([string]$machine, [string]$probe) {
    # VMware 에서 VM 을 손으로(또는 외부에서) 먼저 켜면, vagrant 가 부팅 과정을 건너뛰어
    # 공유폴더(/vagrant)나 업로드된 파일이 게스트에 없어 프로비저닝이 깨진다(예: ansible 플레이북 못 찾음).
    # 해당 VM 이 이미 running 인데 게스트에 probe 경로가 없으면 reload 로 다시 부팅해 바로잡는다.
    # (꺼져 있으면 아무것도 안 함: 이후 'vagrant up' 이 vagrant 통제 하에 정상 부팅한다.)
    $st = (& vagrant status $machine 2>$null | Out-String)
    if ($st -notmatch "(?m)^\s*$([regex]::Escape($machine))\s+running") { return }
    & vagrant ssh $machine -c "test -e $probe" 2>$null | Out-Null
    if ($LASTEXITCODE -ne 0) {
        Write-Warn2 "$machine 이(가) vagrant 밖에서 켜진 것 같습니다(공유폴더/업로드 누락) → reload 로 바로잡습니다."
        Invoke-Native 'vagrant' @('reload', $machine)
    }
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

function Set-BoxChoiceLine([string]$cacheRoot, [string]$key, [string]$value) {
    # _cache\box-choices.env 에 KEY=VALUE 한 줄을 쓰고(기존 같은 KEY는 교체) 현재 세션 env 에도 반영.
    # env.ps1 이 매 세션 이 파일을 로드하므로 prepare 의 선택이 setup(다른 프로세스)까지 이어진다.
    $file = Join-Path $cacheRoot 'box-choices.env'
    $lines = @()
    if (Test-Path $file) { $lines = @(Get-Content $file | Where-Object { $_ -notmatch "^\s*$([regex]::Escape($key))\s*=" }) }
    if ($value) { $lines += "$key=$value" }
    Set-Content -Path $file -Value $lines -Encoding ASCII
    Set-Item -Path "Env:$key" -Value $value
}

function Save-BoxChoice([string]$cacheRoot, [string]$machine, [string]$version) {
    # 머신별 box 버전 선택 → RANGE_BOXVER_<MACHINE>
    Set-BoxChoiceLine $cacheRoot ("RANGE_BOXVER_" + $machine.ToUpper()) $version
}

function Save-BoxName([string]$cacheRoot, [string]$machine, [string]$boxName) {
    # 머신별 box 이름 지정(기존 박스를 역할에 매핑) → RANGE_BOX_<MACHINE>
    Set-BoxChoiceLine $cacheRoot ("RANGE_BOX_" + $machine.ToUpper()) $boxName
}

function Select-BoxForMachine([string]$machine, [string]$defaultBox) {
    # 로컬에 있는 vmware_desktop 박스들 중에서 이 머신에 쓸 박스를 고르게 한다(이름이 달라도 OK).
    # 반환값: ''=기본 박스 사용 / '<box 이름>'=이 박스를 이 머신에 매핑
    $boxes = @((vagrant box list 2>$null) | Where-Object { $_ -match '\(vmware_desktop' } |
        ForEach-Object { ($_ -split '\s+\(')[0].Trim() } | Sort-Object -Unique)
    if ($boxes.Count -eq 0) { return '' }
    # 기본 박스가 이미 있으면 굳이 묻지 않는다
    if ($boxes -contains $defaultBox) { return '' }
    Write-Warn2 "$machine : 기본 박스 '$defaultBox' 가 없습니다. 로컬 박스 중에서 쓰거나 새로 받으세요."
    for ($i = 0; $i -lt $boxes.Count; $i++) { Write-Host ("    [{0}] {1}" -f ($i + 1), $boxes[$i]) }
    Write-Host     "    [n] 기본 박스 '$defaultBox' 새로 다운로드"
    $ans = Read-Host "  번호 선택 (엔터=n)"
    if ($ans -match '^\d+$') {
        $idx = [int]$ans - 1
        if ($idx -ge 0 -and $idx -lt $boxes.Count) { Write-Ok "$machine → $($boxes[$idx]) 매핑"; return $boxes[$idx] }
    }
    return ''
}

function Get-SeedFileName([string]$boxName) {
    # 'bento/ubuntu-22.04' -> 'bento__ubuntu-22.04.box'
    return (($boxName -replace '[\\/]', '__') + '.box')
}

function Import-SeedBox([string]$seedDir, [string]$boxName) {
    # 오프라인 박스 시드 폴더(USB/공유폴더)에 <박스이름>.box 가 있으면 그걸로 box 를 추가한다.
    # 추가 시 이름을 직접 지정하므로 항상 기대한 이름(예: bento/ubuntu-22.04)으로 들어온다 → 이름 불일치/다운로드 없음.
    if (-not $seedDir -or -not (Test-Path $seedDir)) { return $false }
    $file = Join-Path $seedDir (Get-SeedFileName $boxName)
    if (-not (Test-Path $file)) { return $false }
    Write-Ok "$boxName : 오프라인 박스 발견 → 가져오기 (다운로드 안 함)"
    Invoke-Native 'vagrant' @('box', 'add', $boxName, $file, '--provider', 'vmware_desktop', '--force')
    return $true
}

function Show-StepTimes {
    Write-Step '단계별 소요 시간'
    $script:StepTimes | Format-Table -AutoSize | Out-String | Write-Host
    $total = ($script:StepTimes | Measure-Object 분 -Sum).Sum
    Write-Host ("  합계 {0:N1}분" -f $total) -ForegroundColor Cyan
}
