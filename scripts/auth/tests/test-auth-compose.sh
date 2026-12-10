#!/usr/bin/env bash
# Runs only on a disposable Docker host. No production material.
set -euo pipefail
repo="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../../.." && pwd)"
tmp="$(mktemp -d)"
export COMPOSE_PROJECT_NAME="auth-integration-$$"
export AUTH_IMAGE=sonimbus-auth:ci
export AUTH_RUNTIME_ENV="$tmp/auth.env"
export AUTH_PKI_DIR="$tmp/pki"
export AUTH_MATERIAL_DIR="$tmp/material"
export GATEWAY_TLS_DIR="$tmp/public-tls"
export AUTH_DB_PASSWORD=ci-auth CORE_DB_PASSWORD=ci-core FILES_DB_PASSWORD=ci-files REPORTS_DB_PASSWORD=ci-reports
export CORE_SECRET_KEY_BASE=ci-only-secret CORE_JWT_ISSUER=https://auth.example.invalid
export REDIS_PASSWORD=ci-redis
# Compose interpolates inactive profiles too. LiveKit is never started by this test.
export LIVEKIT_API_KEY=ci-unused LIVEKIT_API_SECRET=ci-unused
export RABBITMQ_ADMIN_PASSWORD=ci-unused RABBITMQ_AUTH_PASSWORD=ci-unused RABBITMQ_CORE_PASSWORD=ci-unused
base=(docker compose -f "$repo/infrastructure/compose.yaml")
compose=("${base[@]}" -f "$repo/infrastructure/compose.auth-tls.yaml" -f "$repo/infrastructure/compose.auth.yaml")
trap '"${compose[@]}" down -v --remove-orphans >/dev/null 2>&1 || true; sudo rm -rf -- "$tmp"' EXIT
"${base[@]}" config --quiet
mkdir -p "$AUTH_MATERIAL_DIR" "$GATEWAY_TLS_DIR"
sudo bash "$repo/scripts/auth/dev/prepare-auth-pki.sh" "$AUTH_PKI_DIR"
sudo bash "$repo/scripts/auth/dev/prepare-auth-pki.sh" "$AUTH_PKI_DIR"
openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=localhost \
  -addext subjectAltName=DNS:localhost -keyout "$GATEWAY_TLS_DIR/gateway.key" \
  -out "$GATEWAY_TLS_DIR/gateway.crt"
openssl genpkey -algorithm ED25519 -out "$AUTH_MATERIAL_DIR/jwt-private.pem"
python3 - "$AUTH_MATERIAL_DIR" "$tmp" <<'PY'
import base64, hashlib, json, pathlib, subprocess, sys

material, tmp = map(pathlib.Path, sys.argv[1:])
der = subprocess.check_output(["openssl", "pkey", "-in", str(material / "jwt-private.pem"),
                               "-pubout", "-outform", "DER"])
encoded = lambda b: base64.urlsafe_b64encode(b).decode().rstrip("=")
(material / "jwt-public-jwks.json").write_text(json.dumps({"keys": [
    {"kty": "OKP", "crv": "Ed25519", "alg": "EdDSA", "use": "sig", "kid": "ci", "x": encoded(der[-32:])}
]}))
credentials = {}
for seed, name in enumerate(("core", "files", "reports"), 1):
    token = "svc_" + encoded(bytes([seed]) * 32)
    credentials[name] = {"enabled": True, "permissions": ["sessions:check"] if name != "files" else [],
                         "active_sha256": hashlib.sha256(token.encode()).hexdigest()}
    (tmp / f"{name}.curl").write_text(f'header = "Authorization: Bearer {token}"\n')
(material / "internal-credentials.json").write_text(json.dumps(credentials))
PY
sudo chown 10001:10001 "$AUTH_MATERIAL_DIR"/{jwt-private.pem,internal-credentials.json}
sudo chmod 400 "$AUTH_MATERIAL_DIR"/{jwt-private.pem,internal-credentials.json}
chmod 444 "$AUTH_MATERIAL_DIR/jwt-public-jwks.json"
cat >"$AUTH_RUNTIME_ENV" <<'ENV'
DATABASE_URL=postgres://auth_service:ci-auth@postgres:5432/team_collaboration
REDIS_URL=redis://:ci-redis@redis:6379/0
AUTH_INTERNAL_ENABLED=true
AUTH_REGISTRATION_CODE_HMAC_SECRET=ephemeral-registration-0000000000000000
AUTH_RECIPIENT_HMAC_SECRET=ephemeral-recipient-00000000000000000000
AUTH_JWT_ACTIVE_KID=ci
AUTH_JWT_ISSUER=https://auth.example.invalid
AUTH_JWT_AUDIENCES=sonimbus-core,sonimbus-files,sonimbus-auth
EMAIL_PROVIDER=mailpit
EMAIL_FROM=ci@example.invalid
ENV
chmod 600 "$AUTH_RUNTIME_ENV"
sudo cp "$AUTH_PKI_DIR/public/ca.crt" "$tmp/ca.crt"
sudo chmod 444 "$tmp/ca.crt"
"${compose[@]}" config --quiet
"${compose[@]}" up -d --no-build --wait --wait-timeout 150 auth mailpit nginx
public() { curl -sS --max-time 6 --cacert "$GATEWAY_TLS_DIR/gateway.crt" "$@"; }
consumer() {
  docker run --rm --network "${COMPOSE_PROJECT_NAME}_auth_consumers" \
    -v "$tmp/ca.crt:/test-ca.crt:ro" \
    -v "$tmp/core.curl:/core.curl:ro" -v "$tmp/files.curl:/files.curl:ro" \
    -v "$tmp/reports.curl:/reports.curl:ro" curlimages/curl:8.12.1 -sS --max-time 6 "$@"
}
status() { "$@" -o /dev/null -w '%{http_code}'; }
public --retry 10 --retry-all-errors --retry-delay 1 -f https://localhost:8443/health
public -f https://localhost:8443/health/db
public -f https://localhost:8443/health/redis
[[ "$(status public -X POST https://localhost:8443/internal/v1/sessions/check)" == 404 ]]
[[ "$(status public -H 'Host: auth-gateway' -X POST https://localhost:8443/internal/v1/sessions/check)" == 404 ]]
[[ "$(status public -X POST https://localhost:8443/%69nternal/v1/sessions/check)" == 404 ]]
[[ "$(status public http://localhost:8080/health)" == 426 ]]
consumer --cacert /test-ca.crt -f https://auth-gateway:8445/.well-known/jwks.json
url=https://auth-gateway:8444/internal/v1/sessions/check
body='{"sid":"12345678-1234-1234-1234-123456789abc","account_id":"12345678-1234-1234-1234-123456789abc"}'
send() { consumer --cacert /test-ca.crt -H 'Content-Type: application/json' -d "$body" "$@" "$url"; }
[[ "$(status send)" == 401 ]]
[[ "$(status send -H 'Authorization: Bearer invalid')" == 401 ]]
[[ "$(status send --config /files.curl)" == 403 ]]
[[ "$(status send --config /core.curl)" == 200 ]]
[[ "$(status send --config /reports.curl)" == 200 ]]
[[ "$(status consumer --cacert /test-ca.crt --config /core.curl \
  -H 'Content-Type: application/json' -d "$body" "$url?extra=1")" == 400 ]]
[[ "$(status consumer --cacert /test-ca.crt "$url")" == 405 ]]
for path in check check-batch; do
  jwks_session_url="https://auth-gateway:8445/internal/v1/sessions/$path"
  [[ "$(status consumer --cacert /test-ca.crt "$jwks_session_url")" == 404 ]]
  [[ "$(status consumer --cacert /test-ca.crt --config /core.curl \
    -H 'Content-Type: application/json' -d "$body" "$jwks_session_url")" == 404 ]]
done
if consumer "$url"; then exit 1; fi
if consumer --cacert /test-ca.crt --connect-to wrong:8444:auth-gateway:8444 https://wrong:8444/; then exit 1; fi
if curl --max-time 2 --noproxy '*' --cacert "$tmp/ca.crt" \
   --resolve auth-upstream:3001:172.30.250.3 -sS https://auth-upstream:3001/health; then exit 1; fi
direct_session=https://auth-upstream:3443/internal/v1/sessions/check
assert_transport_rejected() {
  local result=0
  "$@" || result=$?
  case "$result" in
    7|28|35|52|55|56) ;;
    *) echo "Expected transport rejection, got exit code $result" >&2; return 1 ;;
  esac
}
assert_transport_rejected curl --max-time 2 --noproxy '*' --cacert "$tmp/ca.crt" \
  --resolve auth-upstream:3443:172.30.250.3 --config "$tmp/core.curl" \
  -sS -H 'Content-Type: application/json' -d "$body" "$direct_session"
for network in backend auth_consumers auth_gateway; do
  # Resolve the address explicitly so Docker DNS isolation alone cannot pass the probe.
  assert_transport_rejected docker run --rm --network "${COMPOSE_PROJECT_NAME}_$network" \
    -v "$tmp/ca.crt:/test-ca.crt:ro" -v "$tmp/core.curl:/core.curl:ro" \
    curlimages/curl:8.12.1 --max-time 2 --noproxy '*' --cacert /test-ca.crt \
    --resolve auth-upstream:3443:172.30.250.3 --config /core.curl \
    -sS -H 'Content-Type: application/json' -d "$body" "$direct_session"
done
host_private=$(curl --max-time 2 --noproxy '*' --cacert "$tmp/ca.crt" -sS -o /dev/null \
  -w '%{http_code}' --resolve auth-gateway:8444:172.30.251.2 "$url" || true)
[[ "$host_private" == 000 || "$host_private" == 403 ]]
if docker run --rm --network "${COMPOSE_PROJECT_NAME}_backend" curlimages/curl:8.12.1 \
   --max-time 2 -sS http://172.30.250.3:3001/health; then exit 1; fi
if docker run --rm --network "${COMPOSE_PROJECT_NAME}_auth_gateway" \
   -v "$tmp/ca.crt:/test-ca.crt:ro" curlimages/curl:8.12.1 \
   --max-time 2 -sS --cacert /test-ca.crt https://auth-upstream:3001/health; then exit 1; fi
if "${compose[@]}" port nginx 8444; then exit 1; fi

# An unrelated self-signed leaf must fail verification in Nginx.
sudo openssl req -x509 -newkey rsa:2048 -nodes -days 1 -subj /CN=auth-upstream \
  -addext subjectAltName=DNS:auth-upstream -keyout "$AUTH_PKI_DIR/auth/auth.key" \
  -out "$AUTH_PKI_DIR/auth/auth.crt"
sudo chown 10001:10001 "$AUTH_PKI_DIR/auth/auth.key"
sudo chmod 400 "$AUTH_PKI_DIR/auth/auth.key"
assert_bad_upstream() {
  "${compose[@]}" up -d --force-recreate --no-deps --wait --wait-timeout 90 auth
  [[ "$(status public https://localhost:8443/health)" == 502 ]]
  [[ "$(status send --config /core.curl)" == 502 ]]
}
assert_bad_upstream

# Use the trusted CA for the wrong-name and expired cases, isolating the reason for rejection.
sign_test_leaf() {
  local name="$1" start="$2" end="$3"
  sudo openssl req -new -key "$AUTH_PKI_DIR/auth/auth.key" -subj "/CN=$name" -out "$tmp/leaf.csr"
  : > "$tmp/$name.index"
  openssl rand -hex 16 > "$tmp/$name.serial"
  cat > "$tmp/ca.cnf" <<EOF
[ca]
default_ca = test_ca
[test_ca]
certificate = $AUTH_PKI_DIR/ca/cert.pem
private_key = $AUTH_PKI_DIR/ca/key.pem
database = $tmp/$name.index
new_certs_dir = $tmp
serial = $tmp/$name.serial
default_md = sha256
policy = policy
x509_extensions = server
[policy]
commonName = supplied
[server]
subjectAltName = DNS:$name
extendedKeyUsage = serverAuth
basicConstraints = critical,CA:FALSE
EOF
  sudo openssl ca -batch -notext -config "$tmp/ca.cnf" -in "$tmp/leaf.csr" \
    -startdate "$start" -enddate "$end" -out "$AUTH_PKI_DIR/auth/auth.crt"
  sudo chmod 444 "$AUTH_PKI_DIR/auth/auth.crt"
}
sign_test_leaf wrong-upstream "$(date -u -d '1 minute ago' +%Y%m%d%H%M%SZ)" \
  "$(date -u -d '1 day' +%Y%m%d%H%M%SZ)"
assert_bad_upstream
sign_test_leaf auth-upstream 20200101000000Z 20200102000000Z
assert_bad_upstream
# Renewal with the original CA restores verification without replacing trust.
sudo bash "$repo/scripts/auth/dev/prepare-auth-pki.sh" "$AUTH_PKI_DIR" --renew
sudo cmp "$AUTH_PKI_DIR/public/ca.crt" "$tmp/ca.crt"
"${compose[@]}" up -d --force-recreate --no-deps --wait --wait-timeout 90 auth nginx
public --retry 10 --retry-all-errors --retry-delay 1 -f https://localhost:8443/health
[[ "$(status send --config /core.curl)" == 200 ]]
docker run --rm --network "${COMPOSE_PROJECT_NAME}_auth_consumers" \
  -e CORE_JWKS_CA_FILE=/test-ca.crt -v "$tmp/ca.crt:/test-ca.crt:ro" \
  -v "$repo/services/shared/access_tokens/lib/sonimbus:/access_tokens:ro" \
  -v "$repo/services/core/lib/core/access_token/http_fetcher.ex:/fetcher.ex:ro" \
  elixir:1.20.3-otp-29-slim elixir \
    -r /access_tokens/http.ex -r /access_tokens/access_tokens/http_fetcher.ex -r /fetcher.ex -e '
    {:ok, _} = Application.ensure_all_started(:inets)
    {:ok, _} = Application.ensure_all_started(:ssl)
    {:ok, _} = Core.AccessToken.HTTPFetcher.fetch("https://auth-gateway:8445/.well-known/jwks.json")
  '
"${compose[@]}" stop redis
[[ "$(status public https://localhost:8443/health/redis)" =~ ^5 ]]
"${compose[@]}" stop postgres
[[ "$(status public https://localhost:8443/health/db)" =~ ^5 ]]
auth_id=$("${compose[@]}" ps -q auth)
"${compose[@]}" stop -t 25 auth
[[ "$(docker inspect --format '{{.State.ExitCode}}' "$auth_id")" == 0 ]]
[[ "$(status public https://localhost:8443/health)" == 502 ]]
"${compose[@]}" up -d --wait --wait-timeout 90 auth nginx
auth_id=$("${compose[@]}" ps -q auth)
docker update --restart=no "$auth_id" >/dev/null
docker kill --signal=SIGINT "$auth_id" >/dev/null
[[ "$(timeout 25 docker wait "$auth_id")" == 0 ]]

"${compose[@]}" logs --no-color auth nginx >"$tmp/app.log"
for name in core files reports; do
  bearer=$(sed -n 's/^header = "Authorization: Bearer \(.*\)"$/\1/p' "$tmp/$name.curl")
  ! grep -Fq -- "$bearer" "$tmp/app.log"
done
