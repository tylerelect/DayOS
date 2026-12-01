#!/usr/bin/env bash
# Run as root inside the DayOS Debian container.
set -euo pipefail
root=$(cd -- "$(dirname -- "$0")/.." && pwd)
DAYOS_IP=${DAYOS_IP:?Set DAYOS_IP to the container IPv4 address}
[[ $(id -u) == 0 ]] || { echo 'Open the container console as root.' >&2; exit 1; }
[[ $DAYOS_IP =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Expected an IPv4 address.' >&2; exit 1; }
hostname -I | tr ' ' '\n' | grep -Fxq "$DAYOS_IP" || { echo "This container does not have $DAYOS_IP." >&2; exit 1; }

config=/etc/dayos
pki=/root/dayos-pki
ca=${DAYOS_CA_FILE:-$pki/ca.crt}
cert=$config/server.crt
key=$config/server.key
if [[ -e $cert || -e $key ]]; then
  [[ -s $cert && -s $key && -s $ca ]] || {
    echo 'Existing TLS setup is incomplete. Supply the matching public CA file with DAYOS_CA_FILE; preserve the existing certificate and key.' >&2
    exit 1
  }
elif [[ ${DAYOS_CREATE_LOCAL_CA:-0} != 1 ]]; then
  echo 'No TLS certificate exists. Provide a signed certificate and key, or explicitly set DAYOS_CREATE_LOCAL_CA=1 for a fresh local CA.' >&2
  exit 1
elif [[ $ca != "$pki/ca.crt" || ( -e $pki/ca.key && ! -s $pki/ca.crt ) || ( -e $pki/ca.crt && ! -s $pki/ca.key ) ]]; then
  echo 'Incomplete or external CA setup. Supply a signed certificate and its key instead.' >&2
  exit 1
fi

umask 077
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
apt-get -o Acquire::Retries=2 update
DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends gcc libc6-dev libsqlite3-dev openssl ca-certificates sqlite3 curl jq debsecan unattended-upgrades
install -d -m 755 /opt/dayos-tools /opt/dayos
install -m 755 "$root"/deploy/{refresh-go,security-check}.sh /opt/dayos-tools/
bash /opt/dayos-tools/refresh-go.sh
export PATH=/opt/dayos-tools/go/bin:$PATH GOTOOLCHAIN=local CGO_ENABLED=1
GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org GOBIN=/opt/dayos-tools go install golang.org/x/vuln/cmd/govulncheck@latest
(
  cd "$root/backend"
  export GOPROXY=off GOMAXPROCS=2
  go test ./...
  go vet ./...
  /opt/dayos-tools/govulncheck ./...
  go build -trimpath -ldflags="-s -w" -o "$work/dayos-server" .
  /opt/dayos-tools/govulncheck -mode=binary "$work/dayos-server"
)

if ! id dayos >/dev/null 2>&1; then
  useradd --system --user-group --home-dir /var/lib/dayos --shell /usr/sbin/nologin dayos
fi
install -d -m 750 -o dayos -g dayos /var/lib/dayos
install -d -m 750 -o root -g dayos "$config"

if [[ ! -e $cert && ! -e $key ]]; then
  install -d -m 700 "$pki"
  if [[ ! -e $pki/ca.crt && ! -e $pki/ca.key ]]; then
    openssl req -new -newkey rsa:3072 -nodes -x509 -sha256 -days 3650 \
      -subj '/CN=DayOS Private Root CA' -keyout "$work/ca.key" -out "$work/ca.crt" \
      -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' \
      -addext 'keyUsage=critical,keyCertSign,cRLSign' -addext 'subjectKeyIdentifier=hash'
    install -m 600 "$work/ca.key" "$pki/ca.key"
    install -m 644 "$work/ca.crt" "$pki/ca.crt"
  fi
  openssl x509 -in "$ca" -outform der -out "$pki/dayos-ca.cer"
  openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$DAYOS_IP" -keyout "$work/server.key" -out "$work/server.csr"
  cat > "$work/extensions" <<EXT
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer:always
subjectAltName=IP:$DAYOS_IP
EXT
  openssl x509 -req -in "$work/server.csr" -CA "$ca" -CAkey "$pki/ca.key" -CAcreateserial \
    -days 365 -sha256 -extfile "$work/extensions" -out "$work/server.crt"
  openssl verify -purpose sslserver -CAfile "$ca" -verify_ip "$DAYOS_IP" "$work/server.crt"
  install -m 640 -o root -g dayos "$work/server.key" "$key"
  install -m 644 "$work/server.crt" "$cert"
fi
openssl verify -purpose sslserver -CAfile "$ca" -verify_ip "$DAYOS_IP" "$cert"
openssl pkey -in "$key" -pubout > "$work/key.pub"
openssl x509 -in "$cert" -pubkey -noout > "$work/cert.pub"
cmp -s "$work/key.pub" "$work/cert.pub" || { echo 'The server certificate and key do not match.' >&2; exit 1; }

if [[ ! -e $config/tokens ]]; then
  openssl rand -hex 32 > "$work/tokens"
  install -m 640 -o root -g dayos "$work/tokens" "$config/tokens"
fi
[[ -s $config/tokens ]] || { echo 'The existing token file is empty. Recover it before continuing.' >&2; exit 1; }
if [[ ! -e $config/server.env ]]; then
  cat > "$work/server.env" <<ENV
DAYOS_ADDR=$DAYOS_IP:8000
DAYOS_DB=/var/lib/dayos/dayos.db
DAYOS_TOKEN_FILE=/etc/dayos/tokens
DAYOS_TLS_CERT=/etc/dayos/server.crt
DAYOS_TLS_KEY=/etc/dayos/server.key
ENV
  install -m 640 -o root -g dayos "$work/server.env" "$config/server.env"
fi
install -m 755 "$work/dayos-server" /opt/dayos/dayos-server.new
mv /opt/dayos/dayos-server.new /opt/dayos/dayos-server
install -m 644 "$root"/deploy/{dayos.service,dayos-security.service,dayos-security.timer} /etc/systemd/system/
systemctl daemon-reload
if ! systemctl restart dayos.service; then
  journalctl -u dayos.service -n 30 --no-pager
  exit 1
fi
for i in {1..15}; do
  if curl --silent --fail --connect-timeout 2 --cacert "$ca" "https://$DAYOS_IP:8000/health"; then
    systemctl enable dayos.service
    systemctl enable --now dayos-security.timer
    printf '\nDayOS is ready at https://%s:8000\n' "$DAYOS_IP"
    printf 'Public TLS trust certificate: %s\n' "$ca"
    exit 0
  fi
  sleep 1
done
journalctl -u dayos.service -n 30 --no-pager
exit 1
