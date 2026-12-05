#!/usr/bin/env bash
# Checks after stage 5c (Shuffle) + combined SOC memory. Prints PASS/FAIL; never prints passwords.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-shuffle.sh 192.168.3.10'
# Lab subnet differs per laptop, so never hardcode it: use the arg, else the IP the soar role
# wrote to the host share, else a last-resort default. (TS-008)
LAB_IP="${1:-$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)}"
S=/vagrant/soc/secrets
ADMIN_PW="$(cat $S/shuffle_admin_password).Aa9"
OS_PW="$(cat $S/shuffle_opensearch_password).Aa9"
cd /opt/range/shuffle || exit 1
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
code() { curl -sk -o /dev/null -w '%{http_code}' "$@"; }
login() { curl -sk -o /dev/null -w '%{http_code}' -H 'Content-Type: application/json' \
          -d "{\"username\":\"admin\",\"password\":\"$1\"}" "http://$LAB_IP:5001/api/v1/login"; }
os_code() { docker compose exec -T opensearch curl -sk -o /dev/null -w '%{http_code}' -u "admin:$1" https://localhost:9200; }

echo "## containers"
docker compose ps --format 'table {{.Service}}\t{{.Image}}\t{{.Status}}'
echo
echo "## listening ports on the SOC"
ss -tulnH | awk '{print $1, $5}' | grep -E ':(3001|3002|3443|3444|5001|9200)$' | sort -u
echo
echo "## HTTP status codes"
echo "frontend https :3443            : $(code https://$LAB_IP:3443/)"
echo "backend health :5001            : $(code http://$LAB_IP:5001/api/v1/_ah/health)"
# Each login attempt counts toward Shuffle's rate limit (429), so call it exactly twice.
LOGIN_OK=$(login "$ADMIN_PW"); LOGIN_BAD=$(login 'wrong-Password.1')
echo "login admin/<generated>         : $LOGIN_OK"
echo "login admin/wrong-password      : $LOGIN_BAD   (429 = rate limited, re-run later)"
echo "opensearch admin/<generated>    : $(os_code "$OS_PW")"
echo "opensearch admin/upstream-default: $(os_code 'StrongShufflePassword321!')"
echo
echo "## checks"
check "5 containers running"                   '[ $(docker compose ps --status running -q | wc -l) -eq 5 ]'
check "frontend reachable on lab IP :3443"     '[ "$(code https://$LAB_IP:3443/)" = 200 ]'
check "backend health 200"                     '[ "$(code http://$LAB_IP:5001/api/v1/_ah/health)" = 200 ]'
check "admin login with generated password"    '[ "$LOGIN_OK" = 200 ]'
check "login with wrong password rejected"     '[ "$LOGIN_BAD" != 200 ]'
check "opensearch accepts generated password"  '[ "$(os_code "$OS_PW")" = 200 ]'
check "opensearch rejects upstream default"    '[ "$(os_code StrongShufflePassword321!)" = 401 ]'
check "Shuffle ports bound to lab IP only"     '! ss -tlnH | awk "{print \$4}" | grep -qE "^(0\.0\.0\.0|\*|\[::\]):(3001|3002|3443|3444|5001)$"'
check "9200 not published on the SOC"          '! ss -tlnH | awk "{print \$4}" | grep -qE ":9200$"'
check "Wazuh still running (3 containers)"     '[ $(docker compose -f /opt/range/wazuh/docker-compose.yml ps --status running -q | wc -l) -eq 3 ]'
# TS-020: orborus must not deploy Tenzir pipelines (no container, no image, no pull since start).
check "orborus pipelines disabled (env)"       'docker inspect -f "{{range .Config.Env}}{{println .}}{{end}}" shuffle-orborus | grep -qx SHUFFLE_SKIP_PIPELINES=true'
check "no Tenzir container or image"           '[ -z "$(docker ps -aq -f name=tenzir)" ] && ! docker image inspect tenzir/tenzir:main'
check "orborus has not pulled Tenzir"          '! docker logs shuffle-orborus 2>&1 | grep -qi "pulling image tenzir"'
echo
echo "## tenzir lines in orborus log since start (expect none or 'disabled')"
docker logs shuffle-orborus 2>&1 | grep -iE 'tenzir|pipeline' | tail -3
echo
echo "## memory (docker stats, all SOC containers)"
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}\t{{.CPUPerc}}'
total=$(docker stats --no-stream --format '{{.MemUsage}}' | awk '{v=$1; if (v ~ /GiB/) {sub("GiB","",v); s+=v*1024} else if (v ~ /MiB/) {sub("MiB","",v); s+=v} else if (v ~ /KiB/) {sub("KiB","",v); s+=v/1024}} END {printf "%.0f", s}')
echo "containers total: ${total} MiB"
echo
free -m | head -2
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
