# Runs once at first logon (from the Packer floppy A:\). PowerShell 2.0 compatible.
# Opens WinRM over HTTP (5985) with Basic auth so Packer and Vagrant can connect.
# Lab-only setting: the VM lives on an isolated host-only network.
$log = 'C:\Windows\Temp\enable-winrm.log'
Start-Transcript -Path $log -Force | Out-Null

# Server 2008 R2: password policy would block later password changes of "vagrant"; keep accounts from expiring.
& net accounts /maxpwage:unlimited
& wmic useraccount where "name='vagrant'" set PasswordExpires=FALSE

& netsh advfirewall firewall add rule name="WinRM-HTTP-5985" dir=in localport=5985 protocol=TCP action=allow
& winrm quickconfig -q
& winrm quickconfig -transport:http -q
& winrm set winrm/config '@{MaxTimeoutms="1800000"}'
& winrm set winrm/config/winrs '@{MaxMemoryPerShellMB="1024"}'
& winrm set winrm/config/service '@{AllowUnencrypted="true"}'
& winrm set winrm/config/service/auth '@{Basic="true"}'
& sc.exe config WinRM start= auto
& net stop winrm
& net start winrm

# Allow ICMP echo so lab connectivity can be tested (ping) from the lab network.
& netsh advfirewall firewall add rule name="ICMPv4-In-Echo" dir=in 'protocol=icmpv4:8,any' action=allow

Stop-Transcript | Out-Null
