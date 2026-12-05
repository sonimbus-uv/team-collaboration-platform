#!/usr/bin/env bash
# Dedicated development CA. Run as root to provision numeric container ownership.
set -euo pipefail
umask 077
usage() { echo "Usage: sudo bash $0 /absolute/path/to/dev-pki [--renew]"; exit 2; }
[[ $# -ge 1 && $# -le 2 && "$1" = /* ]] || usage
[[ $# -eq 1 || "$2" = --renew ]] || usage
[[ $EUID -eq 0 ]] || usage
root="$1"
if [[ -L "$root" ]] || [[ -d "$root" && ! -f "$root/.sonimbus-development-pki" &&
  -n "$(find "$root" -mindepth 1 -maxdepth 1 -print -quit)" ]]; then
  echo 'Choose an empty directory or a previously prepared development PKI.' >&2
  exit 1
fi
install -d -m 0700 "$root"
: > "$root/.sonimbus-development-pki"
exec 9>"$root/.lock"
flock 9
install -d -m 0700 "$root/ca"
install -d -m 0755 "$root/auth" "$root/core" "$root/files" "$root/nginx" "$root/public"
stage="$(mktemp -d "$root/.stage.XXXXXX")"
trap 'rm -f -- "$stage"/*; rmdir -- "$stage"' EXIT

if [[ ! -e "$root/ca/key.pem" && ! -e "$root/ca/cert.pem" ]]; then
  [[ ! -e "$root/auth/auth.crt" && ! -e "$root/nginx/nginx.crt" && ! -e "$root/public/ca.crt" ]] ||
    { echo 'Existing leaves require the original CA.' >&2; exit 1; }
  openssl req -x509 -newkey rsa:3072 -nodes -days 3650 -sha256 \
    -subj /CN=Sonimbus-Auth-Development-CA \
    -addext basicConstraints=critical,CA:TRUE,pathlen:0 \
    -addext keyUsage=critical,keyCertSign,cRLSign \
    -keyout "$stage/ca.key" -out "$stage/ca.crt"
  mv -- "$stage/ca.key" "$root/ca/key.pem"
  mv -- "$stage/ca.crt" "$root/ca/cert.pem"
fi
[[ -f "$root/ca/key.pem" && -f "$root/ca/cert.pem" ]] ||
  { echo 'Incomplete CA. Restore the original material.' >&2; exit 1; }
if [[ -e "$root/public/ca.crt" ]]; then
  cmp -s "$root/ca/cert.pem" "$root/public/ca.crt" ||
    { echo 'The public CA does not match the original CA.' >&2; exit 1; }
else
  install -m 0444 "$root/ca/cert.pem" "$root/public/ca.crt"
fi
install -m 0444 "$root/public/ca.crt" "$root/nginx/ca.crt"

issue() {
  local service="$1" name="$2" owner="$3"
  local dir="$root/$service"
  if [[ -e "$dir/$service.key" || -e "$dir/$service.crt" ]]; then
    [[ -f "$dir/$service.key" && -f "$dir/$service.crt" ]] ||
      { echo "Incomplete $service certificate pair." >&2; return 1; }
    if [[ "$renew" != --renew ]]; then
      openssl verify -CAfile "$root/public/ca.crt" -verify_hostname "$name" "$dir/$service.crt"
      diff -q <(openssl x509 -in "$dir/$service.crt" -noout -pubkey) \
        <(openssl pkey -in "$dir/$service.key" -pubout) >/dev/null
      return
    fi
  fi
  printf 'subjectAltName=DNS:%s\nbasicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\n' "$name" >"$stage/leaf.ext"
  openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$name" \
    -keyout "$stage/leaf.key" -out "$stage/leaf.csr"
  openssl x509 -req -in "$stage/leaf.csr" -CA "$root/ca/cert.pem" -CAkey "$root/ca/key.pem" \
    -set_serial "0x$(openssl rand -hex 16)" -days 90 -sha256 -extfile "$stage/leaf.ext" -out "$stage/leaf.crt"
  openssl verify -CAfile "$root/public/ca.crt" -verify_hostname "$name" "$stage/leaf.crt"
  chown "$owner" "$stage/leaf.key"
  chmod 0400 "$stage/leaf.key"
  chmod 0444 "$stage/leaf.crt"
  mv -f -- "$stage/leaf.key" "$dir/$service.key"
  mv -f -- "$stage/leaf.crt" "$dir/$service.crt"
}
renew="${2:-}"
issue auth auth-upstream 10001:10001
issue nginx auth-gateway 0:0
issue core core-upstream 10001:10001
issue files files-upstream 10001:10001
