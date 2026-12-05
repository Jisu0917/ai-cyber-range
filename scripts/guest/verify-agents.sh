#!/usr/bin/env bash
# Checks after stage 5d (Wazuh agents). Prints PASS/FAIL; never prints passwords.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-agents.sh [agent] [attacker_ip] [mode]'
#   agent   : range-rocky (default) or range-win (scenario B)
#   mode    : full (default) = also require SSH attack data (run the attack from Kali first);
#             ready          = connectivity/health only (enrollment, Active, version, alerts flow).
#                              setup.ps1 uses 'ready' because the one-click run performs no attack.
AGENT="${1:-range-rocky}"
# Lab subnet differs per laptop: resolve from the IP the soar role wrote (TS-008).
NET="$(cut -d. -f1-3 /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3)"
ATTACKER="${2:-$NET.20}"
MODE="${3:-full}"
M=wazuh-wazuh.manager-1
I=wazuh-wazuh.indexer-1
ADMIN_PW="$(cat /vagrant/soc/secrets/wazuh_admin_password).Aa9"
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
mx() { docker exec "$M" "$@"; }
idx_count() { docker exec "$I" curl -sk -u "admin:$ADMIN_PW" "https://localhost:9200/wazuh-alerts-*/_count" \
                -H 'Content-Type: application/json' -d "$1" | grep -o '"count":[0-9]*' | cut -d: -f2; }

# SSH brute-force / auth failure rules (sshd decoder): 5710 invalid user, 5712 brute force,
# 5716 auth failed, 5758 max auth attempts, 5760 password failed, 5503/5551 PAM failures.
SSH_RULES='5710|5712|5716|5758|5760|5503|5551'

echo "## enrollment settings (running manager)"
mx sed -n '/<auth>/,/<\/auth>/p' /var/ossec/etc/ossec.conf | grep -E 'use_password|port'
echo
echo "## agents"
mx /var/ossec/bin/agent_control -l | grep -E 'ID:'
echo
echo "## SSH failure alerts for $AGENT from $ATTACKER (alerts.json, by rule)"
mx grep -F "\"name\":\"$AGENT\"" /var/ossec/logs/alerts/alerts.json | grep -F "\"srcip\":\"$ATTACKER\"" \
  | grep -oE "\"rule\":\{\"level\":[0-9]+,\"description\":\"[^\"]*\",\"id\":\"($SSH_RULES)\"" | sort | uniq -c
ALERTS=$(mx grep -F "\"name\":\"$AGENT\"" /var/ossec/logs/alerts/alerts.json | grep -F "\"srcip\":\"$ATTACKER\"" | grep -cE "\"id\":\"($SSH_RULES)\"")
IDX_AGENT=$(idx_count "{\"query\":{\"term\":{\"agent.name\":\"$AGENT\"}}}")
IDX_SSH=$(idx_count "{\"query\":{\"bool\":{\"filter\":[{\"term\":{\"agent.name\":\"$AGENT\"}},{\"term\":{\"data.srcip\":\"$ATTACKER\"}}]}}}")
AGENT_ID=$(mx /var/ossec/bin/agent_control -l | grep -F "Name: $AGENT," | grep -oE 'ID: [0-9]+' | cut -d' ' -f2)
MGR_V=$(mx /var/ossec/bin/wazuh-control info -v | tr -d '\r')
AGT_V=$( [ -n "$AGENT_ID" ] && mx /var/ossec/bin/agent_control -i "$AGENT_ID" | grep 'Client version' | grep -oE 'v[0-9.]+')
echo
echo "manager version / agent version        : ${MGR_V:-?} / ${AGT_V:-?}"
echo "alerts.json SSH failures from attacker : ${ALERTS:-0}"
echo "indexer wazuh-alerts-* for $AGENT      : ${IDX_AGENT:-0}"
echo "indexer alerts with srcip $ATTACKER    : ${IDX_SSH:-0}"
echo
echo "## checks"
check "manager requires enrollment password"   'mx grep -q "<use_password>yes</use_password>" /var/ossec/etc/ossec.conf'
check "authd.pass present in the manager"      'mx test -s /var/ossec/etc/authd.pass'
check "$AGENT registered and Active"           'mx /var/ossec/bin/agent_control -l | grep -F "Name: $AGENT," | grep -q "Active"'
check "agent version = manager version"        '[ -n "$AGT_V" ] && [ "$MGR_V" = "$AGT_V" ]'
check "alerts from $AGENT reach the indexer"    '[ "${IDX_AGENT:-0}" -gt 0 ]'
if [ "$MODE" = "full" ]; then
  check "SSH attack from $ATTACKER detected"     '[ "${ALERTS:-0}" -gt 0 ]'
  check "attack alerts searchable in indexer"    '[ "${IDX_SSH:-0}" -gt 0 ]'
else
  echo "SKIP  attack-detection checks (mode=ready: one-click runs no attack)"
fi
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
