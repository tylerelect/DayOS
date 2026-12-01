# Development quick start

**Fast path:** a running Debian 13 LXC with a private IPv4 address and the `dayos` service account, plus trusted SSH access to the Proxmox host. No changes to CT RAM, storage, networking, backups or Proxmox packages. The first download/build, scans, OS upgrades and Xcode installation can take several minutes; the commands take under a minute to enter, not necessarily to finish. Reliability gates are not skipped to meet a timer.

## Deploy or update backend (Mac terminal, repo root)

```sh
export DAYOS_HOST=proxmox.example CTID=123 DAYOS_IP=192.0.2.10
tar -czf /tmp/dayos-server.tar.gz backend deploy
scp /tmp/dayos-server.tar.gz root@"$DAYOS_HOST":/root/
ssh root@"$DAYOS_HOST" "mkdir -p /root/DayOS && tar -xzf /root/dayos-server.tar.gz -C /root/DayOS && cd /root/DayOS && CTID='$CTID' DAYOS_IP='$DAYOS_IP' bash deploy/install-host.sh"
```

Replace the example host, container ID, and address with your own. Store real values in `.dayos.local.env` if you want a reusable local file. Git ignores it. First deploy installs/updates Debian packages in CT only, fetches latest stable Go (SHA256 verified), updates scanner, runs tests/vet and Go vulnerability scans, builds, installs and checks HTTPS. Rerun the same commands after changes; existing data/tokens/CA are retained. The web UI is embedded and deploys with the binary.

## Native app (Mac, repo root)

```sh
# once, if missing: brew install xcodegen
cd frontend && xcodegen generate && open DayOS.xcodeproj
```

Select signing team and `DayOS-macOS` or `DayOS-iOS`, then Cmd+R. Trust only your own `/root/dayos-pki/dayos-ca.cer`, pair at your container’s HTTPS address on port 8000, use a distinct device token. See [self-hosting](docs/SELF-HOSTING.md) for secure certificate transfer and physical-device installation.

## Tests before submitting changes

```sh
(cd backend && go test ./... && go vet ./... && go test -race ./...)
(cd frontend/Core && swift test)
bash tests/check.sh
```

Go+cgo+SQLite headers, Swift, Node, Python3 and OpenSSL are needed for full **developer** checks, not the server runtime. Use latest stable Go and Xcode; run `govulncheck ./...` in backend. Native SDK and permissions tests are separate. See [checks](docs/CHECKS.md) and [security](docs/SECURITY.md).

## Operations (Proxmox host)

Set `CTID` and `DAYOS_IP` in this host shell before running the checks.

```sh
pct exec "$CTID" -- systemctl status dayos.service --no-pager
curl --cacert /root/dayos-pki/ca.crt "https://$DAYOS_IP:8000/health"
pct exec "$CTID" -- systemctl start dayos-security.service
pct exec "$CTID" -- journalctl -u dayos-security.service -n 150 --no-pager
```

The security timer runs daily; inspect reports even when the exit code is zero. If a Go patch or scanner update is available, redeploy using the first commands. If OS packages need changes, review and apply those inside the DayOS container, not blindly on the Proxmox host. Never bypass TLS or scan failures, never upload real records or credentials to an external scanner. Review [operations](docs/OPERATIONS.md) before restoring backups.
