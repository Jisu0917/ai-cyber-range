#!/usr/bin/env bash
# Send ONE alert shaped like Wazuh's shuffle integration (pretext/all_fields) to the workflow
# webhook, to test the flow without a live attack. Usage (SOC):
#   sudo bash /vagrant/scripts/guest/test-soar-webhook.sh [srcip] [agent_id]
NET="$(cut -d. -f1-3 /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3)"
SRC="${1:-$NET.20}"; AGENT="${2:-001}"
HOOK=$(python3 /vagrant/scripts/guest/shuffle-soar.py import | python3 -c 'import json,sys; print(json.load(sys.stdin)["hook_url"])')
BODY=$(cat <<EOF
{"severity": 2, "pretext": "WAZUH Alert", "title": "sshd: brute force trying to get access to the system. Non existent user.",
 "text": "test alert", "rule_id": "5712", "timestamp": "$(date -u +%FT%T.000Z)", "id": "test-$(date +%s)",
 "all_fields": {"rule": {"id": "5712", "level": 10, "groups": ["syslog","sshd","authentication_failures"]},
                "agent": {"id": "$AGENT", "name": "range-rocky"}, "data": {"srcip": "$SRC", "srcuser": "admin"}}}
EOF
)
echo "POST $HOOK"
curl -s -H 'Content-Type: application/json' -d "$BODY" "$HOOK"; echo
