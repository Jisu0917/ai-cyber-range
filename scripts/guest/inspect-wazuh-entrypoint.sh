#!/usr/bin/env bash
# Read-only: how does the wazuh-manager image apply files from /wazuh-config-mount?
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/inspect-wazuh-entrypoint.sh'
M=wazuh-wazuh.manager-1
docker exec $M sh -c 'grep -rn "wazuh-config-mount" /init /etc/cont-init.d /etc/s6-overlay 2>/dev/null | head -20'
echo "## authd process user"
docker exec $M sh -c 'ps -eo user,comm | grep -E "authd|remoted" | sort -u'
