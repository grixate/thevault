#!/bin/zsh
set -euo pipefail

APP_PATH="${1:-/Users/grixate/Library/Developer/Xcode/DerivedData/TheVault-duyomangrkirpchdjfmcquipfdyc/Build/Products/Debug/TheVaultApp.app}"
HELPER="$APP_PATH/Contents/MacOS/VaultAIEngine"
RUNTIME="$APP_PATH/Contents/MacOS/LlamaRuntime"
PORT="${VAULT_VERIFY_PORT:-48753}"
TOKEN="verify-$(uuidgen | tr '[:upper:]' '[:lower:]')"

fail() {
  echo "error: $*" >&2
  exit 1
}

[[ -d "$APP_PATH" ]] || fail "app bundle not found: $APP_PATH"
[[ -x "$HELPER" ]] || fail "helper not executable: $HELPER"
[[ -x "$RUNTIME/bin/llama-cli" ]] || fail "bundled llama-cli missing"
[[ -x "$RUNTIME/bin/llama-embedding" ]] || fail "bundled llama-embedding missing"
[[ -f "$RUNTIME/lib/libllama.0.dylib" ]] || fail "bundled llama dylibs missing"

echo "== codesign"
codesign --verify --deep --strict "$APP_PATH"

echo "== runtime linkage"
for file in "$RUNTIME/bin/llama-cli" "$RUNTIME/bin/llama-embedding" "$RUNTIME/lib"/*.dylib; do
  if otool -L "$file" | grep -q "/opt/homebrew"; then
    fail "Homebrew path leaked into bundled runtime linkage: $file"
  fi
done

echo "== helper health"
health="$("$HELPER" --health)"
echo "$health"
echo "$health" | grep -q "LlamaRuntime.*/bin.*/llama-cli\\|LlamaRuntime.*bin.*llama-cli" || fail "helper is not preferring bundled llama-cli"

echo "== model registry"
models="$("$HELPER" --models)"
echo "$models"

echo "== structured extraction"
"$HELPER" --serve --token "$TOKEN" --port "$PORT" >/tmp/thevault-verify-helper.log 2>&1 &
helper_pid=$!
trap 'kill "$helper_pid" >/dev/null 2>&1 || true' EXIT

for _ in {1..40}; do
  if curl -fsS -H "Authorization: Bearer $TOKEN" "http://127.0.0.1:$PORT/health" >/tmp/thevault-verify-health.json; then
    break
  fi
  sleep 0.25
done

if ! grep -q "gemma-object-compatible.*installed.*true\\|installed.*true.*gemma-object-compatible" <<< "$models"; then
  echo "object model pack is not installed; skipping extraction smoke"
  exit 0
fi

payload='{"model":"gemma-object-compatible","prompt":"Extract Vault objects from the source text. Return only JSON. No markdown. Rules: source_quote must be an exact substring from the source text. SOURCE:\n<<<\nDecision: The bundled runtime should answer locally.\n>>>"}'
response="$(curl -fsS -H "Authorization: Bearer $TOKEN" -H "Content-Type: application/json" -d "$payload" "http://127.0.0.1:$PORT/generate-structured")"
echo "$response"
echo "$response" | grep -q 'objects' || fail "structured extraction response did not contain objects"
echo "$response" | grep -q 'The bundled runtime should answer locally' || fail "structured extraction response was not source-grounded"

echo "app bundle verification passed"
