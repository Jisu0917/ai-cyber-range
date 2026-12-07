#!/usr/bin/env bash
# Seed soc/secrets/<name> files into Vault KV v2 at secret/range/<name>, idempotently.
# Used by the vault ansible role (access control opt-in). curl + jq only, so no vault
# binary is needed outside the container. Values are never printed.
#
# Env:  VAULT_ADDR   e.g. http://192.168.3.10:8200   (required)
#       VAULT_TOKEN  Vault token with write access    (required)
#       RANGE_SECRETS directory of secret files (default /vagrant/soc/secrets)
#       VAULT_KV_BASE KV path under secret/ (default: range)
# Args: one or more secret names (files under RANGE_SECRETS). Missing files are skipped.
# Output: one "changed: <name>" line per secret actually written (for ansible changed_when).
set -euo pipefail
: "${VAULT_ADDR:?VAULT_ADDR not set}"
: "${VAULT_TOKEN:?VAULT_TOKEN not set}"
SECRETS="${RANGE_SECRETS:-/vagrant/soc/secrets}"
BASE="${VAULT_KV_BASE:-range}"

for n in "$@"; do
  f="$SECRETS/$n"
  [ -f "$f" ] || continue
  val="$(cat "$f")"
  cur="$(curl -fsS -H "X-Vault-Token: $VAULT_TOKEN" \
          "$VAULT_ADDR/v1/secret/data/$BASE/$n" 2>/dev/null | jq -r '.data.data.value // empty' || true)"
  if [ "$cur" != "$val" ]; then
    jq -n --arg v "$val" '{data:{value:$v}}' \
      | curl -fsS -H "X-Vault-Token: $VAULT_TOKEN" -X POST -d @- \
          "$VAULT_ADDR/v1/secret/data/$BASE/$n" >/dev/null
    echo "changed: $n"
  fi
done
exit 0
