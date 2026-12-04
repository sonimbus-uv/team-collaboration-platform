#!/usr/bin/env bash
set -Eeuo pipefail

tag=${1:?Missing virtiofs mount tag}
[[ "$tag" =~ ^[0-9a-f]{31}$ ]]
expected="$tag virtiofs"
registered=$(findmnt --fstab -n -r -M /vagrant -o SOURCE,FSTYPE || true)
mounted=$(findmnt -n -r -M /vagrant -o SOURCE,FSTYPE || true)
if [[ -L /vagrant || ( -n "$registered" && "$registered" != "$expected" ) ||
      ( -n "$mounted" && "$mounted" != "$expected" ) ]]; then
  printf '%s\n' 'Unexpected /vagrant mount configuration.' >&2
  exit 1
fi

install -d -m 0755 /vagrant /etc/systemd/system/docker.service.d /etc/systemd/system/docker.socket.d
if [[ -z "$registered" ]]; then
  printf '\n%s /vagrant virtiofs defaults,nofail 0 0\n' "$tag" >> /etc/fstab
fi

write_mount_dependency() {
  local section=$1
  local target=$2
  cat > "$target" <<EOF
[Unit]
BindsTo=vagrant.mount
After=vagrant.mount

[$section]
ExecStartPre=/usr/bin/findmnt -n -M /vagrant -S $tag -t virtiofs
ExecStartPre=/usr/bin/test -f /vagrant/infrastructure/compose.yaml
EOF
}

write_mount_dependency Service /etc/systemd/system/docker.service.d/sonimbus-vagrant.conf
write_mount_dependency Socket /etc/systemd/system/docker.socket.d/sonimbus-vagrant.conf
systemctl daemon-reload
systemctl start vagrant.mount
findmnt -n -M /vagrant -S "$tag" -t virtiofs
test -f /vagrant/infrastructure/compose.yaml
