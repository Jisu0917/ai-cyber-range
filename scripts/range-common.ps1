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

function Show-StepTimes {
    Write-Step '단계별 소요 시간'
    $script:StepTimes | Format-Table -AutoSize | Out-String | Write-Host
    $total = ($script:StepTimes | Measure-Object 분 -Sum).Sum
    Write-Host ("  합계 {0:N1}분" -f $total) -ForegroundColor Cyan
}
