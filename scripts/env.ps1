# AI Cyber Range - session environment
# Usage (dot-source, current PowerShell session only):
#     . E:\CHUCHU\security-lab\ai-cyber-range\scripts\env.ps1
# Sets variables for THIS process only. Does not touch user/system environment variables.

$ErrorActionPreference = 'Stop'

# Paths are derived from this script's location so the repo can move to another laptop.
$RangeRoot = Split-Path -Parent $PSScriptRoot            # ...\ai-cyber-range
$LabRoot   = Split-Path -Parent $RangeRoot               # ...\security-lab
$CacheRoot = Join-Path $LabRoot '_cache'
$ToolsRoot = Join-Path $LabRoot '_tools'

# VM disk location (fast NVMe). Override before dot-sourcing: $env:RANGE_VM_DIR = 'X:\vms'
if (-not $env:RANGE_VM_DIR) { $env:RANGE_VM_DIR = 'D:\security-lab-vms' }

$env:RANGE_ROOT   = $RangeRoot
$env:RANGE_ISO    = Join-Path $LabRoot 'ISO'
$env:RANGE_BACKUP = Join-Path $LabRoot '_backup'

# Vagrant: boxes/plugins on E:, VMware clones (VM disks) on D:
$env:VAGRANT_HOME                   = Join-Path $CacheRoot 'vagrant-home'
$env:VAGRANT_VMWARE_CLONE_DIRECTORY = $env:RANGE_VM_DIR

# Packer: portable exe on E:, cache/plugins/config on E:
$env:PACKER_CACHE_DIR   = Join-Path $CacheRoot 'packer-cache'
$env:PACKER_PLUGIN_PATH = Join-Path $CacheRoot 'packer-plugins'
$env:PACKER_CONFIG_DIR  = Join-Path $CacheRoot 'packer-config'
$env:TMPDIR             = Join-Path $CacheRoot 'tmp'   # Packer temp files, keeps C: clean

$packerBin = Join-Path $ToolsRoot 'packer'
if (($env:PATH -split ';') -notcontains $packerBin) { $env:PATH = "$packerBin;$env:PATH" }

foreach ($d in $env:VAGRANT_HOME, $env:RANGE_VM_DIR, $env:PACKER_CACHE_DIR, $env:PACKER_PLUGIN_PATH, $env:PACKER_CONFIG_DIR, $env:TMPDIR) {
    if (-not (Test-Path $d)) { New-Item -ItemType Directory -Path $d | Out-Null }
}

# 박스 버전 선택(prepare.ps1 의 Select-BoxVersion 이 저장) 로드: 머신별 RANGE_BOXVER_<NAME>.
# 한 줄에 KEY=VALUE. Vagrantfile 이 이 값을 읽어 해당 머신의 box 버전을 고정한다.
$BoxChoices = Join-Path $CacheRoot 'box-choices.env'
if (Test-Path $BoxChoices) {
    Get-Content $BoxChoices | ForEach-Object {
        if ($_ -match '^\s*(RANGE_BOXVER_[A-Za-z0-9_]+)\s*=\s*(.+?)\s*$') { Set-Item -Path "Env:$($Matches[1])" -Value $Matches[2] }
    }
}

Write-Host "[range] RANGE_ROOT                     = $env:RANGE_ROOT"
Write-Host "[range] VAGRANT_HOME                   = $env:VAGRANT_HOME"
Write-Host "[range] VAGRANT_VMWARE_CLONE_DIRECTORY = $env:VAGRANT_VMWARE_CLONE_DIRECTORY"
Write-Host "[range] PACKER_CACHE_DIR               = $env:PACKER_CACHE_DIR"
Write-Host "[range] PACKER_PLUGIN_PATH             = $env:PACKER_PLUGIN_PATH"
$p = Get-Command packer -ErrorAction SilentlyContinue
Write-Host ("[range] packer                         = " + $(if ($p) { $p.Source } else { "not yet placed in $packerBin" }))
$ErrorActionPreference = 'Continue'
