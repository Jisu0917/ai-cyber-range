#!/usr/bin/env bash
# Auto-unseal Vault. Run by range-vault-unseal.service after a VM reboot (Vault always
# comes up sealed), and by the vault ansible role after init. 1 key share (lab setup).
# The unseal key is read from a root-only VM-local file; it is never printed.
# Env: VAULT_ADDR (required), VAULT_UNSEAL_KEY_FILE (default /opt/range/vault/unseal.key)
set -euo pipefail
: "${VAULT_ADDR:?VAULT_ADDR not set}"
KEY_FILE="${VAULT_UNSEAL_KEY_FILE:-/opt/range/vault/unseal.key}"
[ -f "$KEY_FILE" ] || { echo "no unseal key at $KEY_FILE (Vault not initialized?)"; exit 0; }

# Wait for the Vault API to answer (container start after a reboot).
for _ in $(seq 1 60); do
  curl -fsS "$VAULT_ADDR/v1/sys/seal-status" >/dev/null 2>&1 && break
  sleep 2
done

# Not '.sealed // true': jq's // also replaces false, so an unsealed Vault would read as sealed.
sealed="$(curl -fsS "$VAULT_ADDR/v1/sys/seal-status" 2>/dev/null | jq -r 'if .sealed == false then "false" else "true" end')"
if [ "$sealed" = "true" ]; then
  jq -n --arg k "$(cat "$KEY_FILE")" '{key:$k}' \
    | curl -fsS -X PUT -d @- "$VAULT_ADDR/v1/sys/unseal" >/dev/null
  echo "unsealed"
else
  echo "already unsealed"
fi
