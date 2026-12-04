#!/usr/bin/env bash
# Read-only: find Windows logon-failure / brute-force rules (level >= 10) in the Wazuh ruleset,
# so the SOAR integration forwards the right rule ids. Usage:
#   vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-win-rules.sh'
WDIR=/opt/range/wazuh
M="docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager"
echo "== Windows security ruleset: rules mentioning logon failure / brute force"
$M sh -c 'grep -rniE "windows logon|logon failure|brute force|multiple windows" /var/ossec/ruleset/rules/*win*security* 2>/dev/null' | head -30
echo
echo "== level 10+ rules in the Windows security ruleset (id + level + description)"
$M sh -c 'cat /var/ossec/ruleset/rules/*win*security* 2>/dev/null' | \
  python3 -c '
import sys,re
txt=sys.stdin.read()
for m in re.finditer(r"<rule id=\"(\d+)\" level=\"(\d+)\"", txt):
    rid,lvl=m.group(1),int(m.group(2))
    if lvl>=10:
        seg=txt[m.end():m.end()+400]
        d=re.search(r"<description>(.*?)</description>", seg, re.S)
        print(rid, "level", lvl, "|", (d.group(1).strip()[:70] if d else ""))'
