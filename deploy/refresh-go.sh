#!/bin/bash
# Run inside Debian LXC as root. Official stable Go archive, verified against official SHA256 metadata.
set -euo pipefail
umask 022
# Keep this minimum aligned with backend/go.mod. Later stable releases are accepted.
minimum=go1.27.4
[[ $(id -u) == 0 ]]
arch=$(dpkg --print-architecture); [[ $arch == amd64 || $arch == arm64 ]]
work=$(mktemp -d); trap 'rm -rf "$work"' EXIT
curl -fsS --proto '=https' --proto-redir '=https' --max-time 30 https://go.dev/dl/?mode=json -o "$work/releases.json"
read -r version archive sha < <(jq -er --arg arch "$arch" '[.[]|select(.stable)][0] as $r | $r.files[]|select(.os=="linux" and .arch==$arch and .kind=="archive")|[$r.version,.filename,.sha256]|@tsv' "$work/releases.json")
[[ $version =~ ^go[0-9]+\.[0-9]+\.[0-9]+$ && $archive == "$version.linux-$arch.tar.gz" && $sha =~ ^[0-9a-f]{64}$ ]]
if [[ $(printf '%s\n' "$minimum" "$version" | sort -V | head -n 1) != "$minimum" ]]; then
  echo "Refusing outdated Go release $version; minimum is $minimum." >&2
  exit 1
fi
install -d -m 755 /opt/dayos-tools
if [[ ! -x /opt/dayos-tools/$version/go/bin/go ]]; then
  curl -fLSs --proto '=https' --proto-redir '=https' --retry 2 --max-time 300 "https://go.dev/dl/$archive" -o "$work/$archive"
  (cd "$work"; printf '%s  %s\n' "$sha" "$archive" | sha256sum -c -)
  mkdir "$work/unpacked"; tar -xzf "$work/$archive" -C "$work/unpacked" --no-same-owner
  mv "$work/unpacked" "/opt/dayos-tools/$version"
fi
actual=$(GOTOOLCHAIN=local "/opt/dayos-tools/$version/go/bin/go" version)
[[ $actual == "go version $version linux/$arch" ]] || {
  echo "Go executable does not match the verified release: $actual" >&2
  exit 1
}
ln -sfn "/opt/dayos-tools/$version/go" /opt/dayos-tools/go.new
mv -Tf /opt/dayos-tools/go.new /opt/dayos-tools/go
/opt/dayos-tools/go/bin/go version
