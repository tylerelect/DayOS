#!/bin/bash
# Root-operated maintenance; NEVER callable through HTTP. Metadata only, no workspace data sent.
set -uo pipefail
export PATH=/opt/dayos-tools/go/bin:/usr/sbin:/usr/bin:/sbin:/bin
export GOTOOLCHAIN=local
status=0
printf 'DayOS security check: %s\n' "$(date -Is)"
apt-get -o Acquire::Retries=2 update || status=1
apt list --upgradable 2>/dev/null || status=1
printf '\nHeld Debian packages:\n'
apt-mark showhold || status=1
printf '\nDebian advisories (installed packages, including unresolved):\n'
if command -v debsecan >/dev/null; then
  timeout 120 debsecan --suite trixie --format detail || status=1
else echo 'debsecan unavailable'; status=1; fi
printf '\nInstalled runtime versions:\n'
dpkg-query -W libc6 libsqlite3-0 ca-certificates openssl 2>/dev/null || status=1
binary=/opt/dayos/dayos-server
go version -m "$binary" || status=1
latest=$(curl -fsS --proto '=https' --max-time 30 'https://go.dev/dl/?mode=json' | jq -er '[.[]|select(.stable)][0].version') || status=1
built=$(go version -m "$binary" | awk 'NR==1 {print $2}')
if [[ -z $latest || $built != "$latest" ]]; then echo "REBUILD REQUIRED: built=$built current=$latest"; status=1; fi
if [[ -x /opt/dayos-tools/govulncheck ]]; then
  go version -m /opt/dayos-tools/govulncheck || status=1
  current_scanner=$(go version -m /opt/dayos-tools/govulncheck | awk '$1=="mod" && $2=="golang.org/x/vuln" {print $3}')
  latest_scanner=$(env GOPROXY=https://proxy.golang.org GOSUMDB=sum.golang.org go list -m -f '{{.Version}}' golang.org/x/vuln@latest) || status=1
  if [[ -z $latest_scanner || $current_scanner != "$latest_scanner" ]]; then echo "SCANNER UPDATE REQUIRED: installed=$current_scanner current=$latest_scanner"; status=1; fi
  timeout 180 /opt/dayos-tools/govulncheck -mode=binary "$binary" || status=1
else echo 'govulncheck unavailable'; status=1; fi
if [[ -e /var/run/reboot-required ]]; then echo 'OS restart required'; status=1; fi
printf '\nCheck exit status: %s (review all advisories and available package upgrades even if zero)\n' "$status"
exit "$status"
