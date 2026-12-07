#!/usr/bin/env bash
# Read one secret value from Vault KV v2 (secret/range/<name>). Prints the value.
# Env: VAULT_ADDR, VAULT_TOKEN (see /opt/range/vault/range-vault.env). Usage: vault-get.sh <name>
set -euo pipefail
: "${VAULT_ADDR:?VAULT_ADDR not set}"
: "${VAULT_TOKEN:?VAULT_TOKEN not set}"
BASE="${VAULT_KV_BASE:-range}"
[ $# -eq 1 ] || { echo "usage: $0 <secret-name>" >&2; exit 2; }
curl -fsS -H "X-Vault-Token: $VAULT_TOKEN" \
  "$VAULT_ADDR/v1/secret/data/$BASE/$1" | jq -r '.data.data.value // empty'
