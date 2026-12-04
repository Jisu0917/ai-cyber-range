#!/usr/bin/env bash
# Read-only: Wazuh agent state and memory on a target VM (targets have no /vagrant share).
# Usage (host): vagrant upload ../scripts/guest/agent-mem.sh /tmp/agent-mem.sh rocky
#               vagrant ssh rocky -c 'sudo bash /tmp/agent-mem.sh'
echo "wazuh-agent service : $(systemctl is-active wazuh-agent)"
echo "wazuh repo          : $(grep '^enabled' /etc/yum.repos.d/wazuh.repo 2>/dev/null || apt-mark showhold 2>/dev/null | grep wazuh)"
echo "manager address     : $(grep -oP '(?<=<address>)[^<]+' /var/ossec/etc/ossec.conf)"
echo "## agent processes (RSS)"
ps -C wazuh-agentd,wazuh-execd,wazuh-logcollector,wazuh-modulesd,wazuh-syscheckd -o rss=,comm= \
  | awk '{s+=$1; printf "  %-20s %6.1f MiB\n", $2, $1/1024} END {printf "  agent total          %6.1f MiB\n", s/1024}'
echo "## guest memory"
free -m | head -2
