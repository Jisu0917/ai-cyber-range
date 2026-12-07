#!/usr/bin/env bash
# Apply Keycloak OIDC to the Wazuh indexer's security backend (opensearch-security), idempotently.
# Keeps the default basic_internal_auth_domain, so existing admin/kibanaserver logins keep working
# (fallback). Only called by the keycloak ansible role when RANGE_ACCESS_CONTROL=on.
#
# Why securityadmin and not the REST API: opensearch-security refuses REST changes to
# securityconfig (403 unless an "unsupported" flag is set) and to reserved mappings such as
# all_access. So we READ the live config over REST (allowed for admin), add our pieces with jq
# (on the SOC; the indexer image has no jq), and upload only the changed config type with
# securityadmin.sh + the admin client cert - the procedure Wazuh documents for SSO.
# The wazuh role seeds the security index once (first boot) and only mounts internal_users.yml,
# so these uploads are not overwritten by later provisions.
#
# Env: WAZUH_DIR (compose dir), LAB_IP, ADMIN_PW (indexer 'admin' password), CLIENT_ID (unused
#      here, backend is JWT-only). Output: "changed: ..." lines for ansible changed_when.
#      Exits non-zero on a real failure (ansible reports it; verify-access-control.sh checks it).
set -euo pipefail
: "${WAZUH_DIR:?}"; : "${LAB_IP:?}"; : "${ADMIN_PW:?}"
command -v jq >/dev/null || { echo "jq is required on the SOC" >&2; exit 1; }

DC="docker compose -f $WAZUH_DIR/docker-compose.yml"
API="https://localhost:9200/_plugins/_security/api"
CONNECT_URL="http://$LAB_IP:8080/realms/range/.well-known/openid-configuration"
IDX=/usr/share/wazuh-indexer
CERTS=$IDX/config/certs
TMP="$(mktemp -d)"; trap 'rm -rf "$TMP"' EXIT

# GET <path> -> $TMP/<out>; fails unless HTTP 200. curl appends the status as the last line.
get() {  # <api path> <out file>
  local resp code
  resp="$($DC exec -T -e PW="$ADMIN_PW" wazuh.indexer bash -c \
    "curl -ksS -w '\n%{http_code}' -u \"admin:\$PW\" $API/$1" </dev/null)"
  code="${resp##*$'\n'}"
  [ "$code" = 200 ] || { echo "GET $1 -> HTTP $code" >&2; exit 1; }
  printf '%s\n' "${resp%$'\n'*}" > "$TMP/$2"
}

# Upload one config type (<file> is YAML/JSON with a _meta block) with the admin client cert.
upload() {  # <local file> <type>
  local remote="/tmp/range-oidc-$2.yml" out
  $DC exec -T wazuh.indexer bash -c "cat > $remote" < "$1"
  out="$($DC exec -T wazuh.indexer bash -c \
    "JAVA_HOME=$IDX/jdk bash $IDX/plugins/opensearch-security/tools/securityadmin.sh \
       -f $remote -t $2 -icl -nhnv -h localhost \
       -cacert $CERTS/root-ca.pem -cert $CERTS/admin.pem -key $CERTS/admin-key.pem; rc=\$?; rm -f $remote; exit \$rc" \
    </dev/null 2>&1)" || { echo "$out" | tail -5 >&2; echo "securityadmin -t $2 failed" >&2; exit 1; }
  echo "$out" | grep -q 'Done with success' || { echo "$out" | tail -5 >&2; exit 1; }
}

# --- 1) openid authc domain (add only if missing) ---
get securityconfig sc.json
if jq -e '.config.dynamic.authc.openid_auth_domain' "$TMP/sc.json" >/dev/null; then
  echo "openid_auth_domain already present"
else
  jq --arg url "$CONNECT_URL" '{
      _meta: {type: "config", config_version: 2},
      config: {dynamic: (.config.dynamic | .authc.openid_auth_domain = {
        http_enabled: true, transport_enabled: false, order: 1,
        http_authenticator: {type: "openid", challenge: false, config: {
          subject_key: "preferred_username", roles_key: "roles", openid_connect_url: $url}},
        authentication_backend: {type: "noop"}})}
    }' "$TMP/sc.json" > "$TMP/config.yml"
  upload "$TMP/config.yml" config
  echo "changed: securityconfig openid_auth_domain"
fi

# --- 2) role mappings: Keycloak realm roles -> OpenSearch roles (append if missing) ---
get rolesmapping rm.json
WANT='[["all_access","soc-admin"],["readall","soc-analyst"],["kibana_user","soc-analyst"],["kibana_user","soc-admin"]]'
MISSING="$(jq -r --argjson want "$WANT" \
  '[ $want[] | select(((.[0]) as $r | (.[1]) as $b | ($root[$r].backend_roles // []) | index($b)) | not) ]
   | map(join("+=")) | join(" ")' --argjson root "$(cat "$TMP/rm.json")" -n)"
if [ -z "$MISSING" ]; then
  echo "role mappings already present"
else
  jq --argjson want "$WANT" '
      reduce $want[] as $w (.; .[$w[0]].backend_roles = (((.[$w[0]].backend_roles // []) + [$w[1]]) | unique))
      | {_meta: {type: "rolesmapping", config_version: 2}} + .' "$TMP/rm.json" > "$TMP/roles_mapping.yml"
  upload "$TMP/roles_mapping.yml" rolesmapping
  for m in $MISSING; do echo "changed: rolesmapping $m"; done
fi
exit 0
