# Wazuh agent install for the Windows Server 2008 R2 target (PowerShell 2.0 compatible).
# The MSI is downloaded on the HOST (2008 R2 has no TLS 1.2 / Invoke-WebRequest) and copied in
# by Vagrant's file provisioner to C:\Windows\Temp\wazuh-agent.msi.
# Settings come from environment variables set by the Vagrantfile (same names as the Linux script):
#   WAZUH_MANAGER, WAZUH_REGISTRATION_PASSWORD, WAZUH_AGENT_NAME
$ErrorActionPreference = 'Stop'
$msi = 'C:\Windows\Temp\wazuh-agent.msi'
$mgr = $env:WAZUH_MANAGER
$pw  = $env:WAZUH_REGISTRATION_PASSWORD
$name = $env:WAZUH_AGENT_NAME
if (-not $mgr -or -not $pw -or -not $name) { throw 'WAZUH_MANAGER / WAZUH_REGISTRATION_PASSWORD / WAZUH_AGENT_NAME not set' }
if (-not (Test-Path $msi)) { throw "$msi not found (file provisioner did not run?)" }

$svc = Get-Service WazuhSvc -ErrorAction SilentlyContinue
if ($svc -and $svc.Status -eq 'Running') { Write-Output "[agent] WazuhSvc already running -> skip"; exit 0 }

Write-Output "[agent] installing Wazuh agent -> manager $mgr as $name"
$args = "/i `"$msi`" /qn /l*v C:\Windows\Temp\wazuh-agent-install.log WAZUH_MANAGER=$mgr WAZUH_REGISTRATION_SERVER=$mgr WAZUH_REGISTRATION_PASSWORD=$pw WAZUH_AGENT_NAME=$name"
$p = Start-Process msiexec.exe -ArgumentList $args -Wait -PassThru
if ($p.ExitCode -ne 0) { throw "msiexec exit $($p.ExitCode) (see C:\Windows\Temp\wazuh-agent-install.log)" }

Start-Service WazuhSvc
Start-Sleep 15
Write-Output ("[agent] WazuhSvc: " + (Get-Service WazuhSvc).Status)
$state = 'C:\Program Files (x86)\ossec-agent\wazuh-agent.state'
if (Test-Path $state) { Get-Content $state | Select-String 'status' | ForEach-Object { Write-Output "[agent] $_" } }
