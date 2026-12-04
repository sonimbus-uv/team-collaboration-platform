#!/usr/bin/env bash
set -euo pipefail

PROJECT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
cd "$PROJECT_DIR/infrastructure"

start_accepted_candidate() (
  local acceptance_env="$1"
  local variable_name
  while IFS='=' read -r variable_name _value; do
    if [[ "$variable_name" =~ ^(AUTH_|CORE_|RABBITMQ_)[A-Z0-9_]+$ || "$variable_name" == GATEWAY_TLS_DIR ]]; then
      unset "$variable_name"
    fi
  done < "$acceptance_env"

  local -a compose=(docker compose --env-file .env --env-file "$acceptance_env"
    -f compose.yaml -f compose.auth-tls.yaml -f compose.auth.yaml -f compose.auth-events.yaml
    --profile broker --profile messaging --profile core)
  echo 'Starting the local Auth MVP candidate with its acceptance configuration.'
  "${compose[@]}" config --quiet
  "${compose[@]}" up -d --no-deps --no-build --pull never --wait --wait-timeout 120 auth nginx
)

acceptance_env="$HOME/.local/share/sonimbus-auth-mvp-acceptance/compose.env"
case "$#:${1-}" in
  0:)
    if [[ -f "$acceptance_env" ]]; then
      start_accepted_candidate "$acceptance_env"
      exit
    fi
    ;;
  1:--published) ;;
  *)
    echo 'Usage: bash scripts/auth/dev/start-auth-dev.sh [--published]' >&2
    exit 2
    ;;
esac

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
