#!/usr/bin/env bash
set -euo pipefail
# Run ONLY on the Proxmox host. This CA is dedicated to your personal DayOS deployment.
CTID=${CTID:?Set CTID to the DayOS container ID}
DAYOS_IP=${DAYOS_IP:?Set DAYOS_IP to the DayOS container IPv4 address}
PKI=${PKI:-/root/dayos-pki}
[[ $(id -u) == 0 ]] || { echo 'Run as root on the Proxmox host'; exit 1; }
[[ $DAYOS_IP =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]] || { echo 'Expected IPv4 address'; exit 1; }
umask 077
install -d -m 700 "$PKI"
if [[ ! -e "$PKI/ca.key" && ! -e "$PKI/ca.crt" ]]; then
  openssl req -new -newkey rsa:3072 -nodes -x509 -sha256 -days 3650 \
    -subj '/CN=DayOS Private Root CA' -keyout "$PKI/ca.key" -out "$PKI/ca.crt" \
    -addext 'basicConstraints=critical,CA:TRUE,pathlen:0' -addext 'keyUsage=critical,keyCertSign,cRLSign' -addext 'subjectKeyIdentifier=hash'
fi
[[ -s "$PKI/ca.key" && -s "$PKI/ca.crt" ]] || { echo 'CA is incomplete; recover the existing CA rather than replacing it'; exit 1; }
openssl x509 -in "$PKI/ca.crt" -outform der -out "$PKI/dayos-ca.cer"
if [[ ${FORCE_RENEW:-0} != 1 ]] && pct exec "$CTID" -- test -s /etc/dayos/server.key && pct exec "$CTID" -- openssl x509 -in /etc/dayos/server.crt -checkend 2592000 -noout 2>/dev/null && pct exec "$CTID" -- openssl x509 -in /etc/dayos/server.crt -checkip "$DAYOS_IP" -noout 2>/dev/null; then
  echo 'Server certificate is valid for at least 30 more days'; exit 0
fi
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
openssl req -new -newkey rsa:2048 -nodes -subj "/CN=$DAYOS_IP" -keyout "$work/server.key" -out "$work/server.csr"
cat > "$work/extensions" <<EXT
basicConstraints=critical,CA:FALSE
keyUsage=critical,digitalSignature,keyEncipherment
extendedKeyUsage=serverAuth
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer:always
subjectAltName=IP:$DAYOS_IP
EXT
openssl x509 -req -in "$work/server.csr" -CA "$PKI/ca.crt" -CAkey "$PKI/ca.key" -CAcreateserial -days 365 -sha256 -extfile "$work/extensions" -out "$work/server.crt"
openssl verify -purpose sslserver -CAfile "$PKI/ca.crt" -verify_ip "$DAYOS_IP" "$work/server.crt"
pct exec "$CTID" -- install -d -m 750 -o root -g dayos /etc/dayos
pct push "$CTID" "$work/server.key" /etc/dayos/server.key.new --perms 0640 --user root --group dayos
pct push "$CTID" "$work/server.crt" /etc/dayos/server.crt.new --perms 0644 --user root --group root
pct exec "$CTID" -- mv /etc/dayos/server.key.new /etc/dayos/server.key
pct exec "$CTID" -- mv /etc/dayos/server.crt.new /etc/dayos/server.crt
if pct exec "$CTID" -- systemctl is-active --quiet dayos.service; then pct exec "$CTID" -- systemctl restart dayos.service; fi
printf 'Public root certificate: %s/dayos-ca.cer\nKeep %s/ca.key private, backed up securely, and on the host.\n' "$PKI" "$PKI"
