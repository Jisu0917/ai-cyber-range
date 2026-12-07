#!/usr/bin/env bash
# Checks for access control (Keycloak + Vault), opt-in (RANGE_ACCESS_CONTROL=on). PASS/FAIL,
# never prints secrets. Usage:
#   vagrant ssh soc -c 'sudo bash /vagrant/scripts/guest/verify-access-control.sh 192.168.3.10'
# Lab subnet differs per laptop, so never hardcode it (TS-008).
LAB_IP="${1:-$(cat /vagrant/soc/secrets/lab_ip 2>/dev/null || echo 192.168.3.10)}"
VADDR="http://$LAB_IP:8200"
KC="http://$LAB_IP:8080"
VTOKEN="$(cat /opt/range/vault/root.token 2>/dev/null || cat /vagrant/soc/secrets/vault_root_token 2>/dev/null)"
pass=0; fail=0
check() { if eval "$2" >/dev/null 2>&1; then echo "PASS  $1"; pass=$((pass+1)); else echo "FAIL  $1"; fail=$((fail+1)); fi; }
jqr() { jq -r "$1" 2>/dev/null; }

echo "## containers"
docker compose -f /opt/range/vault/docker-compose.yml ps --format 'table {{.Service}}\t{{.Status}}' 2>/dev/null
docker compose -f /opt/range/keycloak/docker-compose.yml ps --format 'table {{.Service}}\t{{.Status}}' 2>/dev/null
echo
echo "## listening ports (access control)"
ss -tulnH | awk '{print $1, $5}' | grep -E ':(8200|8080)$' | sort -u
echo

SEAL="$(curl -fsS "$VADDR/v1/sys/seal-status" 2>/dev/null)"
INIT="$(echo "$SEAL" | jqr '.initialized')"; SEALED="$(echo "$SEAL" | jqr '.sealed')"
KV_VALUE="$(curl -fsS -H "X-Vault-Token: $VTOKEN" "$VADDR/v1/secret/data/range/wazuh_admin_password" 2>/dev/null | jqr '.data.data.value')"
DISCO="$(curl -fsS -o /dev/null -w '%{http_code}' "$KC/realms/range/.well-known/openid-configuration" 2>/dev/null)"

echo "## checks - Vault"
check "Vault container running"                 '[ $(docker compose -f /opt/range/vault/docker-compose.yml ps --status running -q | wc -l) -eq 1 ]'
check "Vault initialized"                        '[ "$INIT" = true ]'
check "Vault unsealed"                           '[ "$SEALED" = false ]'
check "KV v2 holds a seeded secret (non-empty)"  '[ -n "$KV_VALUE" ]'
check "reboot auto-unseal service enabled"       'systemctl is-enabled range-vault-unseal.service'
check "Vault port bound to lab IP/loopback only" '! ss -tlnH | awk "{print \$4}" | grep -qE "^(0\.0\.0\.0|\*|\[::\]):8200$"'

echo
echo "## checks - Keycloak"
check "Keycloak container running"               '[ $(docker compose -f /opt/range/keycloak/docker-compose.yml ps --status running -q | wc -l) -eq 1 ]'
check "range realm OIDC discovery 200"           '[ "$DISCO" = 200 ]'
check "Keycloak port bound to lab IP/loopback"   '! ss -tlnH | awk "{print \$4}" | grep -qE "^(0\.0\.0\.0|\*|\[::\]):8080$"'

echo
echo "## checks - OIDC on Wazuh (basic auth kept as fallback)"
check "dashboard config has OIDC block"          'grep -q "range access control: Keycloak OIDC" /opt/range/wazuh/config/wazuh_dashboard/opensearch_dashboards.yml'
check "indexer securityconfig has openid domain" 'docker compose -f /opt/range/wazuh/docker-compose.yml exec -T wazuh.indexer bash -lc "curl -ksS -u admin:$(cat /vagrant/soc/secrets/wazuh_admin_password).Aa9 https://localhost:9200/_plugins/_security/api/securityconfig" | grep -q openid_auth_domain'

echo
echo "## memory (docker stats, access control containers)"
docker stats --no-stream --format 'table {{.Name}}\t{{.MemUsage}}\t{{.MemPerc}}' 2>/dev/null | grep -Ei 'vault|keycloak' || true

echo
echo "pass=$pass fail=$fail"
[ "$fail" -eq 0 ]
