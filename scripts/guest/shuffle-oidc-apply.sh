#!/usr/bin/env bash
# Best-effort: configure Keycloak OIDC SSO on the Shuffle org via the Shuffle API.
# Shuffle's SSO config shape varies between releases, so this is wrapped failed_when:false in the
# role; if it does not take, finish in the UI (docs/12-access-control.md) - the Keycloak "shuffle"
# client, roles and users already exist, so only the org SSO fields remain.
# Env: LAB_IP, SHUFFLE_ADMIN_PW, CLIENT_ID, CLIENT_SECRET. Output: "changed: ..." when applied.
set -euo pipefail
: "${LAB_IP:?}"; : "${SHUFFLE_ADMIN_PW:?}"; : "${CLIENT_ID:?}"; : "${CLIENT_SECRET:?}"
BE="http://$LAB_IP:5001/api/v1"
KC="http://$LAB_IP:8080/realms/range/protocol/openid-connect"

cookie="$(mktemp)"; trap 'rm -f "$cookie"' EXIT
login="$(curl -fsS -c "$cookie" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"$SHUFFLE_ADMIN_PW\"}" "$BE/login" || true)"
echo "$login" | grep -q '"success": *true' || { echo "shuffle login failed (configure SSO in UI)"; exit 0; }

org_id="$(curl -fsS -b "$cookie" "$BE/getusers" 2>/dev/null | jq -r '.[0].active_org.id // empty' 2>/dev/null || true)"
[ -z "$org_id" ] && org_id="$(curl -fsS -b "$cookie" "$BE/users/getusers" 2>/dev/null | jq -r '.[0].active_org.id // empty' 2>/dev/null || true)"
if [ -z "$org_id" ]; then echo "could not resolve Shuffle org id (configure SSO in UI)"; exit 0; fi

body="$(jq -n --arg auth "$KC/auth" --arg token "$KC/token" --arg cid "$CLIENT_ID" --arg sec "$CLIENT_SECRET" \
  '{sso_config:{sso_entrypoint:"", openid_authorization:$auth, openid_token:$token, openid_client_id:$cid, openid_client_secret:$sec}}')"
resp="$(curl -fsS -b "$cookie" -H 'Content-Type: application/json' -d "$body" "$BE/orgs/$org_id" 2>/dev/null || true)"
if echo "$resp" | grep -q '"success": *true'; then
  echo "changed: shuffle org SSO configured"
else
  echo "shuffle SSO API did not confirm (finish in UI; client/roles already exist)"
fi
exit 0
