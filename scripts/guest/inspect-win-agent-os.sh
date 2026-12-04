#!/usr/bin/env bash
# Read-only: show each agent's id/name/os.platform/status via the Wazuh manager API.
# Credentials are read from the running manager container's own environment (source of truth).
set -e
C=$(sudo docker ps -qf name=wazuh.manager)
U=$(sudo docker exec "$C" printenv API_USERNAME 2>/dev/null); U=${U:-wazuh-wui}
P=$(sudo docker exec "$C" printenv API_PASSWORD 2>/dev/null)
echo "api_user=$U pwlen=${#P}"
TOK=$(sudo docker exec "$C" curl -s -k -u "$U:$P" -X POST https://localhost:55000/security/user/authenticate \
  | sed -n 's/.*"token": *"\([^"]*\)".*/\1/p')
if [ -z "$TOK" ]; then echo "auth failed"; exit 1; fi
sudo docker exec "$C" curl -s -k -H "Authorization: Bearer $TOK" \
  "https://localhost:55000/agents?select=id,name,os.platform,os.name,status&pretty=true" \
  | grep -E '"(id|name|platform|status)"'
