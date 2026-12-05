#!/usr/bin/env bash
# Recreate the Wazuh manager so its entrypoint re-copies the mounted ossec.conf, then check that
# the integration loaded. Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/reload-wazuh-manager.sh'
set -e
# Lab subnet differs per laptop: read the IP the soar role wrote, else last-resort default. (TS-008)
LAB_IP="$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)"
WDIR=/opt/range/wazuh
cd $WDIR
docker compose up -d --force-recreate wazuh.manager 2>&1 | tail -2
echo "== waiting for manager API"
for i in $(seq 1 30); do
  code=$(curl -sk -o /dev/null -w '%{http_code}' https://$LAB_IP:55000/ || true)
  [ "$code" = "200" ] || [ "$code" = "401" ] && { echo "api up ($code) after $((i*5))s"; break; }
  sleep 5
done
M="docker compose -f $WDIR/docker-compose.yml exec -T wazuh.manager"
echo "== in-container integration blocks"; $M grep -c '<integration>' /var/ossec/etc/ossec.conf
echo "== integratord"; $M pgrep -a wazuh-integratord || echo "(not running)"
sleep 3
$M tail -5 /var/ossec/logs/ossec.log 2>/dev/null | grep -i integrat || true
