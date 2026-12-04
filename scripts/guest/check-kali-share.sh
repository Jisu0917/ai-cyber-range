#!/usr/bin/env bash
# Read-only check on Kali: no shared folder; scripts are a local copy; soc/secrets is not reachable.
# Usage: vagrant ssh kali -c 'bash /vagrant/scripts/guest/check-kali-share.sh'
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
echo "## shared-folder mounts"
mount | grep -E 'hgfs|vmhgfs' | sed 's/^/  /'
echo "## ls /vagrant"
ls -la /vagrant | sed 's/^/  /'
echo "## search for secrets / repo files on the whole VM (expect nothing)"
find / -xdev \( -path /proc -o -path /sys \) -prune -o \( -name 'wazuh_admin_password' -o -name 'ACCESS-wazuh.txt' -o -name 'Vagrantfile' -path '*ai-cyber-range*' \) -print 2>/dev/null | sed 's/^/  /'
echo "## write test"
touch /vagrant/scripts/guest/.write-test 2>&1 | sed 's/^/  /'
echo
check "soc/secrets not reachable"            '[ ! -e /vagrant/soc ] && [ ! -e /vagrant/soc/secrets ]'
check "no secret files anywhere on Kali"      '[ -z "$(find / -xdev \( -path /proc -o -path /sys \) -prune -o \( -name wazuh_admin_password -o -name ACCESS-wazuh.txt \) -print 2>/dev/null)" ]'
check "no HGFS shared folder mounted"         '! mount | grep -q hgfs'
check "host offers no HGFS share to Kali"     '[ -z "$(vmware-hgfsclient 2>/dev/null)" ]'
check "/vagrant/scripts not writable by vagrant" '! touch /vagrant/scripts/guest/.write-test'
check "attack script readable"                '[ -r /vagrant/scripts/guest/attack-ssh-bruteforce.sh ]'
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
