#!/usr/bin/env bash
# Configure Keycloak OIDC SSO on the Shuffle org via the Shuffle API, idempotently.
# Mirrors what the Shuffle UI (Admin > Organization > SSO) sends in 2.3.x: a POST of the whole
# org to /api/v1/orgs/<id> with sso_config {client_id, client_secret, openid_authorization,
# openid_token, auto_provision, SSORequired}. Password login is kept (SSORequired=false);
# auto_provision creates Shuffle users on their first SSO login (the Keycloak demo users).
# Still wrapped failed_when:false in the role: if a future Shuffle release changes the shape,
# finish in the UI (docs/12-access-control.md) - client/roles/users already exist in Keycloak.
# Env: LAB_IP, SHUFFLE_ADMIN_PW, CLIENT_ID, CLIENT_SECRET. Output: "changed: ..." when applied.
set -euo pipefail
: "${LAB_IP:?}"; : "${SHUFFLE_ADMIN_PW:?}"; : "${CLIENT_ID:?}"; : "${CLIENT_SECRET:?}"
BE="http://$LAB_IP:5001/api/v1"
KC="http://$LAB_IP:8080/realms/range/protocol/openid-connect"

cookie="$(mktemp)"; trap 'rm -f "$cookie"' EXIT
login="$(curl -fsS -c "$cookie" -H 'Content-Type: application/json' \
  -d "{\"username\":\"admin\",\"password\":\"$SHUFFLE_ADMIN_PW\"}" "$BE/login" || true)"
echo "$login" | grep -q '"success": *true' || { echo "shuffle login failed (configure SSO in UI)" >&2; exit 1; }

org_id="$(curl -fsS -b "$cookie" "$BE/orgs" | jq -r '.[0].id // empty')"
[ -n "$org_id" ] || { echo "could not resolve Shuffle org id (configure SSO in UI)" >&2; exit 1; }
org="$(curl -fsS -b "$cookie" "$BE/orgs/$org_id")"

# Idempotency on the non-secret fields (GET may not echo the secret back).
if echo "$org" | jq -e --arg cid "$CLIENT_ID" --arg auth "$KC/auth" --arg token "$KC/token" \
     '.sso_config.client_id == $cid and .sso_config.openid_authorization == $auth
      and .sso_config.openid_token == $token and .sso_config.auto_provision == true' >/dev/null; then
  echo "shuffle org SSO already configured"; exit 0
fi

body="$(echo "$org" | jq --arg id "$org_id" --arg cid "$CLIENT_ID" --arg sec "$CLIENT_SECRET" \
  --arg auth "$KC/auth" --arg token "$KC/token" '{
    org_id: $id, name, description, image, defaults, mfa_required,
    sso_config: ((.sso_config // {}) + {client_id: $cid, client_secret: $sec,
      openid_authorization: $auth, openid_token: $token, auto_provision: true, SSORequired: false})
  }')"
resp="$(curl -sS -b "$cookie" -H 'Content-Type: application/json' -d "$body" "$BE/orgs/$org_id" || true)"
if ! echo "$resp" | grep -q '"success": *true'; then
  echo "shuffle SSO API refused: $(echo "$resp" | jq -r '.reason // empty' 2>/dev/null | cut -c1-200)" >&2
  exit 1
fi
# Shuffle 2.3.0 (open-source) answers success:true but does NOT persist sso_config (verified
# 2026-12-07: the org document in Shuffle's OpenSearch keeps every SSO field empty). So trust
# only a read-back, never the success flag.
if curl -fsS -b "$cookie" "$BE/orgs/$org_id" | jq -e --arg cid "$CLIENT_ID" '.sso_config.client_id == $cid' >/dev/null; then
  echo "changed: shuffle org SSO configured"
else
  echo "Shuffle accepted the SSO config but did not store it (Shuffle 2.3.0 OSS limitation; see docs/12-access-control.md)" >&2
  exit 1
fi
