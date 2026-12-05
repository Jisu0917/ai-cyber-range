#!/usr/bin/env bash
# Read-only: trace one attack through the SOAR chain. Where did it stop?
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-soar-flow.sh 192.168.3.20'
NET="$(cut -d. -f1-3 /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3)"
SRC="${1:-$NET.20}"
WDIR=/opt/range/wazuh
echo "== 1. Wazuh alerts.json for $SRC (last 5, rule id/level/desc)"
docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager \
  grep -h "\"srcip\":\"$SRC\"" /var/ossec/logs/alerts/alerts.json 2>/dev/null | tail -5 | \
  python3 -c 'import sys,json
for l in sys.stdin:
    try: a=json.loads(l)
    except: continue
    r=a.get("rule",{}); print(r.get("id"),"| level",r.get("level"),"|",r.get("description"))'
echo "== 2. integration block in wazuh_manager.conf"
grep -A5 '<name>shuffle</name>' $WDIR/config/wazuh_cluster/wazuh_manager.conf
echo "== 3. manager integrator log (shuffle)"
docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager \
  tail -20 /var/ossec/logs/integrations.log 2>/dev/null | tail -10
echo "== 4. ossec.log integrator errors"
docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager \
  grep -iE 'integrat|shuffle' /var/ossec/logs/ossec.log 2>/dev/null | tail -8
echo "== 5. recent Shuffle executions"
python3 /vagrant/scripts/guest/shuffle-soar.py last 5
