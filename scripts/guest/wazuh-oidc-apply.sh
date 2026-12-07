#!/usr/bin/env bash
# Apply Keycloak OIDC to the Wazuh indexer's security backend (opensearch-security), surgically
# and idempotently, from inside the indexer container (9200 is not published). Keeps the default
# basic_internal_auth_domain, so existing admin/kibanaserver logins keep working (fallback).
# Only called by the keycloak ansible role when RANGE_ACCESS_CONTROL=on.
#
# Env: WAZUH_DIR (compose dir), LAB_IP, ADMIN_PW (indexer 'admin' password), CLIENT_ID (unused
#      here, backend is JWT-only). Output: "changed: ..." lines for ansible changed_when.
set -euo pipefail
: "${WAZUH_DIR:?}"; : "${LAB_IP:?}"; : "${ADMIN_PW:?}"
DC="docker compose -f $WAZUH_DIR/docker-compose.yml"
API="https://localhost:9200/_plugins/_security/api"
CURL="curl -ksS -u admin:$ADMIN_PW -H Content-Type:application/json"
CONNECT_URL="http://$LAB_IP:8080/realms/range/.well-known/openid-configuration"

run() { $DC exec -T wazuh.indexer bash -lc "$1"; }

# --- 1) openid authc domain (add only if missing) ---
if run "$CURL $API/securityconfig" | grep -q openid_auth_domain; then
  echo "openid_auth_domain already present"
else
  body='[{"op":"add","path":"/config/dynamic/authc/openid_auth_domain","value":{'
  body+='"http_enabled":true,"transport_enabled":false,"order":1,'
  body+='"http_authenticator":{"type":"openid","challenge":false,"config":{'
  body+="\"subject_key\":\"preferred_username\",\"roles_key\":\"roles\",\"openid_connect_url\":\"$CONNECT_URL\"}},"
  body+='"authentication_backend":{"type":"noop"}}}]'
  run "$CURL -XPATCH $API/securityconfig -d '$body'" >/dev/null
  echo "changed: securityconfig openid_auth_domain"
fi

# --- 2) role mappings: Keycloak realm roles -> OpenSearch roles (append if missing) ---
map_role() {  # <opensearch_role> <keycloak_backend_role>
  local role="$1" br="$2"
  if run "$CURL $API/rolesmapping/$role" | grep -q "\"$br\""; then
    echo "$role already maps $br"
  else
    # create backend_roles array if the mapping has none yet, else append
    if run "$CURL $API/rolesmapping/$role" | grep -q '"backend_roles"'; then
      run "$CURL -XPATCH $API/rolesmapping/$role -d '[{\"op\":\"add\",\"path\":\"/backend_roles/-\",\"value\":\"$br\"}]'" >/dev/null
    else
      run "$CURL -XPATCH $API/rolesmapping/$role -d '[{\"op\":\"add\",\"path\":\"/backend_roles\",\"value\":[\"$br\"]}]'" >/dev/null
    fi
    echo "changed: rolesmapping $role += $br"
  fi
}
map_role all_access soc-admin
map_role readall soc-analyst
map_role kibana_user soc-analyst
map_role kibana_user soc-admin
exit 0
