#!/usr/bin/env bash
# Read-only: what AR commands does the manager define, and what does the agents API return for OS?
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-ar-commands.sh [agent_id]'
AID="${1:-001}"
# Lab subnet differs per laptop: read the IP the soar role wrote, else last-resort default. (TS-008)
LAB_IP="$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)"
WDIR=/opt/range/wazuh
M="docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager"
echo "== <command> blocks in /var/ossec/etc/ossec.conf"
$M sh -c 'grep -A3 "<command>" /var/ossec/etc/ossec.conf' 2>/dev/null
echo "== default AR commands shipped (shared/default or internal): grep for netsh/firewalld/firewall-drop"
$M sh -c 'grep -rniE "netsh|firewalld-drop|firewall-drop" /var/ossec/etc/ossec.conf 2>/dev/null' || echo "(none in ossec.conf)"
echo "== AR binaries present on the MANAGER (/var/ossec/active-response/bin)"
$M ls /var/ossec/active-response/bin 2>/dev/null
echo "== Wazuh API: agent $AID os.platform / os.uname"
PW="$(cat /vagrant/soc/secrets/wazuh_api_password 2>/dev/null).Aa9"
[ -f /vagrant/soc/secrets/wazuh_api_password ] || PW="$(cat /vagrant/soc/secrets/wazuh_admin_password).Aa9"
TOKEN=$(curl -sk -u "wazuh-wui:$PW" -X POST "https://$LAB_IP:55000/security/user/authenticate?raw=true")
curl -sk -H "Authorization: Bearer $TOKEN" \
  "https://$LAB_IP:55000/agents?agents_list=$AID&select=os.platform,os.name,os.uname,name,status" | \
  python3 -c 'import sys,json; d=json.load(sys.stdin); print(json.dumps(d.get("data",{}).get("affected_items"), ensure_ascii=False, indent=2))' 2>/dev/null || echo "(api query failed)"
