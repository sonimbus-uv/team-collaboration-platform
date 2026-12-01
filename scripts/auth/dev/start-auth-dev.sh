#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$PROJECT_DIR/infrastructure"
: "${AUTH_IMAGE:?Set AUTH_IMAGE to a GHCR digest or explicit version}"
: "${AUTH_RUNTIME_ENV:?Set AUTH_RUNTIME_ENV to the protected Auth environment file}"
: "${AUTH_PKI_DIR:?Set AUTH_PKI_DIR to the prepared TLS material directory}"
: "${AUTH_MATERIAL_DIR:?Set AUTH_MATERIAL_DIR to the protected JWT and credentials directory}"
if [[ ! "$AUTH_IMAGE" =~ (@sha256:[a-f0-9]{64}|:sha-[a-f0-9]{40})$ ]]; then
  echo 'Select a digest or full SHA tag.' >&2
  exit 2
fi
export GATEWAY_TLS_DIR="${GATEWAY_TLS_DIR:-$HOME/.local/share/sonimbus-gateway-dev}"
[[ -r "$GATEWAY_TLS_DIR/gateway.crt" && -r "$GATEWAY_TLS_DIR/gateway.key" ]] ||
  { echo 'Prepare the public gateway certificate first.' >&2; exit 1; }
compose=(docker compose --env-file .env -f compose.yaml -f compose.auth-tls.yaml -f compose.auth.yaml)
"${compose[@]}" config --quiet
"${compose[@]}" pull auth
# Wait for the development mail sink before enabling Auth operations that send mail.
"${compose[@]}" up -d --wait --wait-timeout 120 mailpit
"${compose[@]}" up -d --no-build --wait --wait-timeout 120 auth nginx
