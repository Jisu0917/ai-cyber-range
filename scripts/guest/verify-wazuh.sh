#!/usr/bin/env bash
# Checks after stage 5b (Wazuh). Prints PASS/FAIL; never prints passwords.
# Usage: vagrant ssh soc -c 'bash /vagrant/scripts/guest/verify-wazuh.sh 192.168.3.10'
# Lab subnet differs per laptop, so never hardcode it: use the arg, else the IP the soar role
# wrote to the host share, else a last-resort default. (TS-008)
LAB_IP="${1:-$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)}"
S=/vagrant/soc/secrets
ADMIN_PW="$(cat $S/wazuh_admin_password).Aa9"
API_PW="$(cat $S/wazuh_api_password).Aa9"
cd /opt/range/wazuh || exit 1
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
code() { curl -sk -o /dev/null -w '%{http_code}' "$@"; }

echo "## containers"
sudo docker compose ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'
echo
echo "## listening ports on the SOC (host side of docker)"
sudo ss -tulnH | awk '{print $1, $5}' | grep -E ':(443|1514|1515|514|55000|9200)$' | sort -u
echo
echo "## HTTP status codes"
echo "indexer  admin/<generated>      : $(sudo docker compose exec -T wazuh.indexer curl -sk -o /dev/null -w '%{http_code}' -u "admin:$ADMIN_PW" https://localhost:9200)"
echo "indexer  admin/SecretPassword   : $(sudo docker compose exec -T wazuh.indexer curl -sk -o /dev/null -w '%{http_code}' -u 'admin:SecretPassword' https://localhost:9200)"
echo "dashboard login page            : $(code https://$LAB_IP/app/login)"
echo "dashboard api/status (admin)    : $(code -u "admin:$ADMIN_PW" https://$LAB_IP/api/status)"
echo "wazuh API token (wazuh-wui)     : $(code -u "wazuh-wui:$API_PW" -X POST https://$LAB_IP:55000/security/user/authenticate)"
echo
echo "## checks"
check "3 containers running"                    '[ $(sudo docker compose ps --status running -q | wc -l) -eq 3 ]'
check "indexer accepts generated admin password" '[ "$(sudo docker compose exec -T wazuh.indexer curl -sk -o /dev/null -w "%{http_code}" -u "admin:$ADMIN_PW" https://localhost:9200)" = 200 ]'
check "indexer rejects default SecretPassword"  '[ "$(sudo docker compose exec -T wazuh.indexer curl -sk -o /dev/null -w "%{http_code}" -u "admin:SecretPassword" https://localhost:9200)" = 401 ]'
check "dashboard reachable on lab IP :443"      '[ "$(code https://$LAB_IP/app/login)" = 200 ]'
check "dashboard auth with admin works"          '[ "$(code -u "admin:$ADMIN_PW" https://$LAB_IP/api/status)" = 200 ]'
check "Wazuh API issues token for wazuh-wui"    '[ "$(code -u "wazuh-wui:$API_PW" -X POST https://$LAB_IP:55000/security/user/authenticate)" = 200 ]'
check "443 bound to lab IP only (not 0.0.0.0)"  '! sudo ss -tlnH | awk "{print \$4}" | grep -qE "^(0\.0\.0\.0|\*|\[::\]):443$"'
check "9200 not published on the SOC"           '! sudo ss -tlnH | awk "{print \$4}" | grep -qE ":9200$"'
echo
echo "## memory (docker stats)"
sudo docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}'
echo
free -m | head -2
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
