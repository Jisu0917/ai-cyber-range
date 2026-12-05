#!/usr/bin/env bash
# Checks after stage 7 (ML API). Prints PASS/FAIL; never prints the API key.
# Usage: vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-ml.sh [lab_ip] [attacker_ip] [minutes]'
# Lab subnet differs per laptop: resolve from the IP the soar role wrote (TS-008).
LAB_IP="${1:-$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)}"; NET="${LAB_IP%.*}"
ATTACKER="${2:-$NET.20}"; MIN="${3:-5}"
KEY="$(cat /vagrant/soc/secrets/ml_api_key)"
U="http://$LAB_IP:8000"
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
code() { curl -s -o /dev/null -w '%{http_code}' "$@"; }
post() { curl -s -H "X-API-Key: $KEY" -H 'Content-Type: application/json' -d "$2" "$U$1"; }
jqr() { python3 -c "import json,sys; d=json.load(sys.stdin); print($1)"; }

echo "## container"
docker ps --filter name=ml-api --format '{{.Names}}  {{.Image}}  {{.Status}}'
docker stats --no-stream --format '{{.Name}}  {{.MemUsage}}' ml-api
echo
echo "## model (trained at build time on synthetic windows)"
post /model '' >/dev/null
curl -s -H "X-API-Key: $KEY" "$U/model" | jqr "'\n'.join(f'{k}: {v}' for k,v in d['metrics'].items() if k not in ('scenarios',))"
echo
echo "## 1) real Kali alerts: srcip $ATTACKER, last $MIN min"
ATT=$(post /report "{\"srcip\":\"$ATTACKER\",\"minutes\":$MIN}")
echo "$ATT" | jqr "d['report']"
echo "features: $(echo "$ATT" | jqr "d['features']")"
echo
echo "## 2) normal user (synthetic alert list: 1 typo, then 2 successful logins)"
NORMAL='{"minutes":5,"alerts":[
 {"rule":{"id":"5760","level":5,"groups":["sshd","authentication_failed"]},"data":{"srcip":"192.168.3.99","srcuser":"alice"},"agent":{"name":"range-rocky"}},
 {"rule":{"id":"5715","level":3,"groups":["sshd","authentication_success"]},"data":{"srcip":"192.168.3.99","dstuser":"alice"},"agent":{"name":"range-rocky"}},
 {"rule":{"id":"5715","level":3,"groups":["sshd","authentication_success"]},"data":{"srcip":"192.168.3.99","dstuser":"alice"},"agent":{"name":"range-rocky"}}]}'
NOR=$(post /report "$NORMAL")
echo "$NOR" | jqr "d['report']"
echo
echo "## 3) IP with no alerts (host 192.168.3.1)"
QUIET=$(post /score '{"srcip":"192.168.3.1","minutes":5}')
echo "verdict=$(echo "$QUIET" | jqr "d['verdict']") alerts_used=$(echo "$QUIET" | jqr "d['alerts_used']")"
echo
echo "## checks"
check "health 200 (no key needed)"           '[ "$(code $U/health)" = 200 ]'
check "score without API key -> 401"          '[ "$(code -X POST -H Content-Type:application/json -d {} $U/score)" = 401 ]'
check "score with wrong API key -> 401"       '[ "$(code -X POST -H X-API-Key:wrong -H Content-Type:application/json -d {} $U/score)" = 401 ]'
check "invalid srcip rejected (422)"          '[ "$(curl -s -o /dev/null -w %{http_code} -H "X-API-Key: $KEY" -H Content-Type:application/json -d "{\"srcip\":\"x; rm -rf /\"}" $U/score)" = 422 ]'
check "Kali alerts read from the indexer"     '[ "$(echo "$ATT" | jqr "d[\"alerts_used\"]")" -gt 0 ]'
check "Kali brute force -> verdict attack"    '[ "$(echo "$ATT" | jqr "d[\"verdict\"]")" = attack ]'
check "normal user -> verdict normal"         '[ "$(echo "$NOR" | jqr "d[\"verdict\"]")" = normal ]'
check "quiet IP -> normal, 0 alerts"          '[ "$(echo "$QUIET" | jqr "d[\"verdict\"]")" = normal ] && [ "$(echo "$QUIET" | jqr "d[\"alerts_used\"]")" = 0 ]'
check "port 8000 bound to lab IP only"        '! ss -tlnH | awk "{print \$4}" | grep -qE "^(0\.0\.0\.0|\*|\[::\]):8000$"'
echo
echo "RESULT: $pass passed, $fail failed"
[ "$fail" -eq 0 ]
