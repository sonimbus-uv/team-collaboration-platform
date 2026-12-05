#!/usr/bin/env bash
set -Eeuo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
CORE_DIR="$(cd "$HERE/../.." && pwd)"
RESULTS_DIR="${RESULTS_DIR:-/tmp/core-load-results}"
PORT="${PORT:-3002}"

cd "$CORE_DIR"
set -a
. /vagrant/infrastructure/.env
set +a
export MIX_ENV=test PORT

mkdir -p "$RESULTS_DIR"
rm -f "$HERE/fixtures.json"

cleanup() {
  kill "${SERVER_PID:-0}" 2>/dev/null || true
  env -u PHX_SERVER mix run test/load/cleanup.exs
}
trap cleanup EXIT

PHX_SERVER=true mix run --no-halt test/load/server.exs >"$RESULTS_DIR/server.log" 2>&1 &
SERVER_PID=$!

for _ in $(seq 1 120); do
  if [ -f "$HERE/fixtures.json" ] && curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null 2>&1; then
    break
  fi
  sleep 1
done
curl -fsS "http://127.0.0.1:$PORT/health" >/dev/null

status=0
for script in invitation-last-slot task-version read-latency; do
  echo "== $script"
  docker run --rm --network host -v "$HERE:/scripts:ro" grafana/k6 run "/scripts/$script.js" \
    2>&1 | tee "$RESULTS_DIR/$script.txt" || status=1
done
exit "$status"
