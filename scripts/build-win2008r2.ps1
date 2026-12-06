# Build the Windows Server 2008 R2 lab box with Packer (portable exe from _tools\packer).
# Result: <lab>\_cache\boxes\win2008r2-vmware.box  ->  vagrant box add range/win2008r2 <that file>
param([switch]$AddBox)
. (Join-Path $PSScriptRoot 'env.ps1') | Out-Null
$tpl = Join-Path $env:RANGE_ROOT 'packer\win2008r2'
$box = Join-Path (Split-Path $env:RANGE_ROOT -Parent) '_cache\boxes\win2008r2-vmware.box'
New-Item -ItemType Directory -Force (Split-Path $box) | Out-Null
$env:PACKER_LOG = '1'
$env:PACKER_LOG_PATH = Join-Path (Split-Path $env:RANGE_ROOT -Parent) '_cache\downloads\packer-win2008r2.log'

Push-Location $tpl
try {
    packer init .
    if ($LASTEXITCODE -ne 0) { throw 'packer init failed' }
    # Pass machine-specific paths from env.ps1 so nothing is hardcoded to one laptop's drives.
    # ISO: default RANGE_ISO\'Windows Server 2008 R2 En.iso'. A student can point at their own
    # 2008 R2 ISO with  $env:RANGE_WIN_ISO='<full path>'  (any build/edition of 2008 R2).
    $isoRaw = if ($env:RANGE_WIN_ISO) { $env:RANGE_WIN_ISO } else { Join-Path $env:RANGE_ISO 'Windows Server 2008 R2 En.iso' }
    if (-not (Test-Path $isoRaw)) { throw "ISO not found: $isoRaw  (set `$env:RANGE_WIN_ISO to your 2008 R2 ISO path)" }
    $iso    = $isoRaw -replace '\\','/'
    $outdir = (Join-Path $env:RANGE_VM_DIR 'packer-win2008r2') -replace '\\','/'
    # Checksum: the template pins the instructor's ISO hash. A student's own ISO differs, so skip
    # verification when they override the ISO (RANGE_WIN_ISO), or set RANGE_ISO_SHA256 explicitly.
    $shaArg = @()
    if     ($env:RANGE_ISO_SHA256) { $shaArg = @('-var', "iso_sha256=$($env:RANGE_ISO_SHA256)") }
    elseif ($env:RANGE_WIN_ISO)    { $shaArg = @('-var', 'iso_sha256=none') }
    packer build -force `
      -var "iso_path=$iso" `
      -var "output_dir=$outdir" `
      -var "box_path=$($box -replace '\\','/')" `
      @shaArg .
    if ($LASTEXITCODE -ne 0) { throw 'packer build failed' }
} finally { Pop-Location }

if ($AddBox) { vagrant box add range/win2008r2 $box --provider vmware_desktop --force }
