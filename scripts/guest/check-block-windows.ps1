# Windows target: show / remove the firewall rule that Wazuh's netsh Active Response added.
# Run ON the Windows target (range-win), elevated. PowerShell 2.0 compatible (no -Tail).
#   show:     powershell -ExecutionPolicy Bypass -File check-block-windows.ps1
#   unblock:  powershell -ExecutionPolicy Bypass -File check-block-windows.ps1 -Unblock
# The netsh AR adds an inbound block rule named "WAZUH ACTIVE RESPONSE BLOCKED IP"
# with RemoteIP = the attacker. This shows that rule's details (incl. the blocked IP).
param([switch]$Unblock)

$ruleName = 'WAZUH ACTIVE RESPONSE BLOCKED IP'

Write-Output '== Wazuh Active Response firewall rule (netsh) =='
# show only this rule; its output includes Enabled / Action / RemoteIP
$detail = netsh advfirewall firewall show rule name="$ruleName" verbose 2>&1
$found = $false
foreach ($line in $detail) {
    if ($line -match 'Rule Name:|Enabled:|Direction:|Action:|Protocol:|RemoteIP:|LocalPort:') { Write-Output ("  " + $line.Trim()); $found = $true }
}
if (-not $found) { Write-Output '  (no WAZUH block rule present)' }

Write-Output ''
Write-Output '== active-response log (last 5 lines) =='
$log = Join-Path ${env:ProgramFiles(x86)} 'ossec-agent\active-response\active-responses.log'
if (Test-Path $log) { Get-Content $log | Select-Object -Last 5 } else { Write-Output '(log not found)' }

if ($Unblock) {
    Write-Output ''
    Write-Output '== removing WAZUH active-response rule =='
    $r = netsh advfirewall firewall delete rule name="$ruleName" 2>&1
    $r | ForEach-Object { Write-Output ("  " + $_) }
    Write-Output 'done'
}
