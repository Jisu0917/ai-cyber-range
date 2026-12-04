# Host memory snapshot for profile sizing (read-only).
# Prints totals and the VMware processes only (no other process names: borrowed laptop).
# Usage: .\scripts\host-mem.ps1 [-Label 'lite, SOC+Kali+Rocky']
param([string]$Label = '')
$os = Get-CimInstance Win32_OperatingSystem
$totalGB = $os.TotalVisibleMemorySize / 1MB
$freeGB  = $os.FreePhysicalMemory / 1MB
$commitGB = ($os.TotalVirtualMemorySize - $os.FreeVirtualMemory) / 1MB
"## host memory $Label ($(Get-Date -Format 'yyyy-MM-dd HH:mm:ss'))"
"total        : {0:N1} GB" -f $totalGB
"used         : {0:N1} GB" -f ($totalGB - $freeGB)
"available    : {0:N1} GB" -f $freeGB
"commit       : {0:N1} GB" -f $commitGB
$vmx = Get-Process vmware-vmx -ErrorAction SilentlyContinue
"vmware-vmx   : {0} process(es), private {1:N1} GB" -f @($vmx).Count, (($vmx | Measure-Object PrivateMemorySize64 -Sum).Sum / 1GB)
$cfgs = & "${env:ProgramFiles(x86)}\VMware\VMware Workstation\vmrun.exe" list 2>$null | Select-Object -Skip 1
$alloc = 0
foreach ($c in $cfgs) {
  $m = (Select-String -Path $c -Pattern '^memsize\s*=\s*"(\d+)"').Matches
  $n = (Select-String -Path $c -Pattern '^displayName\s*=\s*"(.*)"').Matches
  if ($m) { $mb = [int]$m[0].Groups[1].Value; $alloc += $mb
            "  running VM : {0,-14} memsize {1} MB" -f $n[0].Groups[1].Value, $mb }
}
"VM allocation: {0:N1} GB (host cost of a running VM is about its memsize, TS-015)" -f ($alloc / 1024)
