#!/usr/bin/env bash
# Read-only: how does the Wazuh manager accept agent enrollment?
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-wazuh-auth.sh'
C=/opt/range/wazuh/config/wazuh_cluster/wazuh_manager.conf
echo "## <auth> block in $C"
sed -n '/<auth>/,/<\/auth>/p' "$C"
echo "## <remote> block"
sed -n '/<remote>/,/<\/remote>/p' "$C"
echo "## authd.pass inside the manager container"
docker exec wazuh-wazuh.manager-1 ls -l /var/ossec/etc/authd.pass 2>&1 | sed 's/^/  /'
echo "## registered agents"
docker exec wazuh-wazuh.manager-1 /var/ossec/bin/agent_control -l 2>&1 | head
echo "## manager volumes for etc"
grep -n 'ossec.conf\|wazuh_etc\|wazuh_manager.conf' /opt/range/wazuh/docker-compose.yml
