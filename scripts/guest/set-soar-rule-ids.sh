#!/usr/bin/env bash
# Set the <rule_id> of the live SOAR integration block and recreate the manager so it reloads.
# Keeps the live config in step with ansible/roles/soar/defaults (soar_rule_ids) between provisions.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/set-soar-rule-ids.sh 5712,5720,5763,5551,60204'
set -e
RULES="${1:?rule ids required, e.g. 5712,5720,5763,5551,60204}"
CONF=/opt/range/wazuh/config/wazuh_cluster/wazuh_manager.conf
grep -q '<name>shuffle</name>' "$CONF" || { echo "no shuffle integration block in $CONF" >&2; exit 1; }
cur=$(grep -oP '(?<=<rule_id>)[^<]+(?=</rule_id>)' "$CONF" | tail -1)
if [ "$cur" = "$RULES" ]; then echo "rule_id already $RULES (no change)"; exit 0; fi
sed -i "s#<rule_id>$cur</rule_id>#<rule_id>$RULES</rule_id>#" "$CONF"
echo "rule_id: $cur -> $RULES"
bash /vagrant/scripts/guest/reload-wazuh-manager.sh
echo "== integration block now"
docker compose -f /opt/range/wazuh/docker-compose.yml exec -T wazuh.manager \
  sed -n '/<name>shuffle<\/name>/,/<\/integration>/p' /var/ossec/etc/ossec.conf
