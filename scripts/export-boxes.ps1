<#
.SYNOPSIS
  [1회, 인터넷 있는 PC에서] 설치된 Vagrant 박스를 .box 파일로 내보내 "오프라인 박스 시드"를 만든다.
.DESCRIPTION
  학원처럼 여러 대를 깔아야 할 때: 인터넷 되는 PC 한 대에서 prepare.ps1 로 박스를 받은 뒤
  이 스크립트로 .box 파일들을 USB/공유폴더에 모아 둔다. 나머지 PC에서는 그 폴더를
  $env:RANGE_BOX_SEED 로 가리키거나 security-lab\box-seed 에 두고 prepare.ps1 을 돌리면
  다운로드 없이 그 박스를 가져온다(각 PC당 7GB 다운로드가 사라짐).

  주의: 이건 "Vagrant 박스"를 복사하는 것이다. 손으로 만든 VMware VM 은 Vagrant 박스가
  아니므로 여기서 내보낼 수 없다(재사용하려면 결국 박스화가 필요 → 복잡·비권장).
.EXAMPLE
  powershell -ExecutionPolicy Bypass -File .\scripts\export-boxes.ps1 -Dest E:\box-seed
  powershell -ExecutionPolicy Bypass -File .\scripts\export-boxes.ps1 -Dest \\nas\share\box-seed -IncludeWindows
#>
param(
    [Parameter(Mandatory = $true)][string]$Dest,   # .box 들을 모을 폴더 (USB/공유폴더)
    [switch]$IncludeWindows                        # range/win2008r2 + Wazuh MSI 까지 포함
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'range-common.ps1')
. (Join-Path $PSScriptRoot 'env.ps1') | Out-Null
$lab = Split-Path $env:RANGE_ROOT -Parent
$script:RangeLog = Join-Path $lab ("_cache\logs\export-boxes-{0:yyyyMMdd-HHmmss}.log" -f (Get-Date))
New-Item -ItemType Directory -Force (Split-Path $script:RangeLog) | Out-Null
New-Item -ItemType Directory -Force $Dest | Out-Null

$boxes = @('bento/ubuntu-22.04', 'bento/rockylinux-8', 'kalilinux/rolling')
if ($IncludeWindows) { $boxes += 'range/win2008r2' }

# 임시 repackage 폴더는 대상(Dest)과 같은 드라이브에 둔다 → 이동이 즉시(복사 없음), C: 용량도 안 씀.
$tmp = Join-Path $Dest ("_export-tmp-" + [guid]::NewGuid().ToString('N').Substring(0, 8))
New-Item -ItemType Directory -Force $tmp | Out-Null
try {
    foreach ($name in $boxes) {
        Write-Step "내보내기: $name"
        $vers = Get-BoxVersions $name
        if ($vers.Count -eq 0) { Write-Warn2 "$name : 로컬에 없음 → 건너뜀 (먼저 prepare.ps1 로 받으세요)"; continue }
        $ver = ($vers | Sort-Object { [version]($_ -replace '[^0-9.].*$', '') } -ErrorAction SilentlyContinue | Select-Object -Last 1)
        if (-not $ver) { $ver = $vers[-1] }
        $out = Join-Path $Dest (Get-SeedFileName $name)
        if (Test-Path $out) { Write-Ok "이미 있음 → 건너뜀: $out"; continue }
        Push-Location $tmp
        try {
            Remove-Item (Join-Path $tmp 'package.box') -ErrorAction SilentlyContinue
            Invoke-Native 'vagrant' @('box', 'repackage', $name, 'vmware_desktop', $ver)
            Move-Item (Join-Path $tmp 'package.box') $out -Force
        } finally { Pop-Location }
        Write-Ok ("저장됨: $out  ({0:N1} GB)" -f ((Get-Item $out).Length / 1GB))
    }
    if ($IncludeWindows) {
        $msi = Join-Path $lab '_cache\downloads\wazuh-agent-4.14.11-1.msi'
        if (Test-Path $msi) { Copy-Item $msi (Join-Path $Dest 'wazuh-agent-4.14.11-1.msi') -Force; Write-Ok 'Wazuh 에이전트 MSI 포함' }
    }
    Write-Host ""
    Write-Host "오프라인 시드 생성 완료: $Dest" -ForegroundColor Green
    Write-Host "다른 PC에서:  `$env:RANGE_BOX_SEED='$Dest'  설정 후 prepare.ps1 실행 (또는 security-lab\box-seed 에 복사)" -ForegroundColor Green
}
finally { Remove-Item $tmp -Recurse -Force -ErrorAction SilentlyContinue }
