#!/usr/bin/env bash
set -euo pipefail
# Run from the unpacked repository on the Proxmox host, not inside the LXC.
CTID=${CTID:?Set CTID to the DayOS container ID}
DAYOS_IP=${DAYOS_IP:?Set DAYOS_IP to the DayOS container IPv4 address}
export CTID DAYOS_IP
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
[[ $(id -u) == 0 ]] || { echo 'Run as root on Proxmox'; exit 1; }
command -v curl >/dev/null && command -v openssl >/dev/null || { echo "Proxmox host needs curl and openssl"; exit 1; }
command -v pct >/dev/null || { echo 'Not on a Proxmox host'; exit 1; }
pct status "$CTID" | grep -q 'status: running' || { echo "Start CT $CTID first"; exit 1; }
pct exec "$CTID" -- id dayos >/dev/null || { echo 'Create the dayos system user first (see README)'; exit 1; }
pct exec "$CTID" -- hostname -I | tr ' ' '\n' | grep -Fxq "$DAYOS_IP" || { echo "Container does not have $DAYOS_IP. Set DAYOS_IP to its actual IP."; exit 1; }
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
umask 077
# Build on the target Debian release to match its C library and SQLite.
pct exec "$CTID" -- apt-get -o Acquire::Retries=2 update
pct exec "$CTID" -- env DEBIAN_FRONTEND=noninteractive apt-get upgrade -y --with-new-pkgs
pct exec "$CTID" -- apt list --upgradable
pct exec "$CTID" -- apt-mark showhold
pct exec "$CTID" -- apt-get install -y --no-install-recommends gcc libc6-dev libsqlite3-dev openssl ca-certificates sqlite3 curl jq debsecan unattended-upgrades
pct exec "$CTID" -- install -d -m 755 /opt/dayos-tools
for script in refresh-go.sh security-check.sh; do
  pct push "$CTID" "$root/deploy/$script" "/opt/dayos-tools/$script" --perms 0755 --user root --group root
done
pct exec "$CTID" -- /opt/dayos-tools/refresh-go.sh
# Fetch the official Go vulnerability scanner using the Go checksum database.
pct exec "$CTID" -- env GOTOOLCHAIN=local GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org GOBIN=/opt/dayos-tools /opt/dayos-tools/go/bin/go install golang.org/x/vuln/cmd/govulncheck@latest
pct exec "$CTID" -- systemctl enable --now apt-daily.timer apt-daily-upgrade.timer
pct exec "$CTID" -- install -d -m 755 -o root -g root /opt/dayos
pct exec "$CTID" -- install -d -m 750 -o dayos -g dayos /var/lib/dayos
pct exec "$CTID" -- install -d -m 750 -o root -g dayos /etc/dayos
# Keep existing credentials and data across upgrades.
if ! pct exec "$CTID" -- test -s /etc/dayos/tokens; then
  openssl rand -hex 32 > "$work/tokens"
  pct push "$CTID" "$work/tokens" /etc/dayos/tokens --perms 0640 --user root --group dayos
fi
"$root/deploy/renew-cert.sh"
# Never overwrite an existing config without asking the operator to reconcile it.
if ! pct exec "$CTID" -- test -e /etc/dayos/server.env; then
  cat > "$work/server.env" <<ENV
DAYOS_ADDR=$DAYOS_IP:8000
DAYOS_DB=/var/lib/dayos/dayos.db
DAYOS_TOKEN_FILE=/etc/dayos/tokens
DAYOS_TLS_CERT=/etc/dayos/server.crt
DAYOS_TLS_KEY=/etc/dayos/server.key
ENV
  pct push "$CTID" "$work/server.env" /etc/dayos/server.env --perms 0640 --user root --group dayos
fi
tar -czf "$work/backend.tar.gz" -C "$root" backend
pct push "$CTID" "$work/backend.tar.gz" /tmp/dayos-backend.tar.gz --perms 0600
pct exec "$CTID" -- bash -ec '
  work=$(mktemp -d); trap '\''rm -rf "$work" /tmp/dayos-backend.tar.gz'\'' EXIT
  tar -xzf /tmp/dayos-backend.tar.gz -C "$work"
  cd "$work/backend"
  export PATH=/opt/dayos-tools/go/bin:$PATH CGO_ENABLED=1 GOTOOLCHAIN=local GOPROXY=off
  export GOMAXPROCS=2
  go test ./...
  go vet ./...
  /opt/dayos-tools/govulncheck ./...
  go build -trimpath -ldflags="-s -w" -o "$work/dayos-server" .
  /opt/dayos-tools/govulncheck -mode=binary "$work/dayos-server"
  install -m 755 -o root -g root "$work/dayos-server" /opt/dayos/dayos-server.new
  mv /opt/dayos/dayos-server.new /opt/dayos/dayos-server
'
pct push "$CTID" "$root/deploy/dayos.service" /etc/systemd/system/dayos.service --perms 0644
for unit in dayos-security.service dayos-security.timer; do
  pct push "$CTID" "$root/deploy/$unit" "/etc/systemd/system/$unit" --perms 0644 --user root --group root
done
pct exec "$CTID" -- systemctl daemon-reload
pct exec "$CTID" -- systemctl enable --now dayos-security.timer
pct exec "$CTID" -- systemctl enable dayos.service
pct exec "$CTID" -- systemctl restart dayos.service
# Check the real HTTPS endpoint with the private CA (no insecure TLS bypass).
for i in {1..15}; do
  if curl --silent --show-error --fail --connect-timeout 2 --cacert "${PKI:-/root/dayos-pki}/ca.crt" "https://$DAYOS_IP:8000/health"; then
    printf '\nDayOS is ready at https://%s:8000\n' "$DAYOS_IP"
    printf 'Read your first device token privately: pct exec %s -- cat /etc/dayos/tokens\n' "$CTID"
    exit 0
  fi
  sleep 1
done
pct exec "$CTID" -- journalctl -u dayos.service -n 30 --no-pager
exit 1
