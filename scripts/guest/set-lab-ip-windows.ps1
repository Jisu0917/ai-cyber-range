# Set the static lab IP on the Windows target (PowerShell 2.0 compatible).
# vagrant-vmware cannot configure secondary NICs on Windows guests ("not yet supported"),
# so the vmnet1 adapter first gets a DHCP address (.128-.254). This moves it to LAB_IP.
# WinRM runs over the NAT adapter (port forward), so changing the lab NIC does not cut the session.
$ErrorActionPreference = 'Stop'
$ip = $env:LAB_IP; $mask = '255.255.255.0'
if (-not $ip) { throw 'LAB_IP not set' }
$prefix = ($ip -split '\.')[0..2] -join '.'

$nic = Get-WmiObject Win32_NetworkAdapterConfiguration -Filter 'IPEnabled=TRUE' |
       Where-Object { $_.IPAddress | Where-Object { $_ -like "$prefix.*" } } | Select-Object -First 1
if (-not $nic) { throw "no adapter with an address in $prefix.0/24" }
# Allow ping (ICMP echo) so lab connectivity can be checked. Idempotent.
# Quote the protocol argument: unquoted, PowerShell splits 'icmpv4:8,any' at the comma (TS-W03).
$rule = & netsh advfirewall firewall show rule name=Range-ICMPv4-In-Echo 2>$null
if ($LASTEXITCODE -ne 0 -or -not ($rule -match 'Range-ICMPv4-In-Echo')) {
    & netsh advfirewall firewall add rule name=Range-ICMPv4-In-Echo dir=in action=allow 'protocol=icmpv4:8,any' profile=any
    Write-Output '[lab-ip] firewall: ICMP echo allowed'
}

if ($nic.IPAddress -contains $ip -and -not $nic.DHCPEnabled) { Write-Output "[lab-ip] already $ip -> skip"; exit 0 }

Write-Output ("[lab-ip] adapter '" + $nic.Description + "' " + ($nic.IPAddress -join ',') + " -> $ip/24 (static, no gateway)")
$r = $nic.EnableStatic(@($ip), @($mask))
if ($r.ReturnValue -ne 0 -and $r.ReturnValue -ne 1) { throw "EnableStatic failed: $($r.ReturnValue)" }
Start-Sleep 5
$now = (Get-WmiObject Win32_NetworkAdapterConfiguration -Filter "Index=$($nic.Index)").IPAddress -join ','
Write-Output "[lab-ip] now: $now"
