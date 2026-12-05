> **Isolated DayOS evaluation copy.** Any server address/repository below is a non-production placeholder. Historical deployment details do not authorize installation or updates. Follow `CLAUDE.md`.

# Deployment reference — existing DayOS installation

As reported by the operator on 2026-12-02: DayOS is running in a Debian 13 LXC at `https://192.0.2.10:8000`. GitHub source is `example-owner/DayOS`, branch `main`. The normal manual update is `/usr/local/sbin/dayos-daily-update`; the same command runs automatically at 05:00 America/Detroit. All commands here are for the LXC console, not the Proxmox host, unless expressly noted. This document records the existing operator configuration; it does not install or modify it.

## Existing updater (reference, not a command to reinstall)

The operator supplied the following script at `/usr/local/sbin/dayos-daily-update`:

```bash
#!/bin/bash
set -euo pipefail
exec 9>/run/lock/dayos-daily-update.lock
flock -n 9 || exit 0
export DEBIAN_FRONTEND=noninteractive
apt-get -o Acquire::Retries=2 update
apt-get -o DPkg::Lock::Timeout=300 -o Dpkg::Options::=--force-confdef \
  -o Dpkg::Options::=--force-confold upgrade -y --with-new-pkgs
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
curl -fsSL --retry 3 --max-time 120 \
  https://example.invalid/DayOS/tar.gz/refs/heads/main \
  -o "$work/dayos.tar.gz"
tar -xzf "$work/dayos.tar.gz" --strip-components=1 -C "$work"
DAYOS_IP=192.0.2.10 bash "$work/deploy/install-container.sh"
```

The supplied `/etc/cron.d/dayos-daily-update`:

```cron
PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin
0 5 * * * root /usr/local/sbin/dayos-daily-update 2>&1 | /usr/bin/logger -t dayos-daily-update
```

The script is root-executed and follows mutable `main`; protect GitHub access, review changes before publishing, and use the pinned-commit alternative in [DEV.md](DEV.md) when appropriate. A local ZIP alone does not change GitHub or the server. The cron pipeline logs output but may mask the script's nonzero exit code because logger is the last command; check logs and service health rather than interpreting cron execution as success. The script's lock does not cover independently invoked installers unless they take the same lock. No cron rewrite is necessary for routine updates.

## What the update covers

| Component | Daily updater |
|---|---|
| Debian packages | Upgrades available packages; check holds and security reports separately |
| Go compiler | Selects current stable upstream archive, verifies checksum when downloaded and rejects below module minimum |
| Go backend / embedded web | Tests, vets, source/binary vulnerability scans, rebuilds and restarts |
| TLS and health | Validates existing cert/IP/key and HTTPS health; does not rotate existing certificates automatically |
| Native Apple apps | Not covered; rebuild using Xcode |
| Optional OCR engine | Not prepared automatically; prepare reviewed assets in the exact source used for the build if needed |

A separate `dayos-security.timer` is installed by the container installer. Its checks are not a substitute for rebuilding after Go updates.

## Data, backups and recovery

Before a release, keep a tested Proxmox backup or consistent SQLite backup (use SQLite backup support or stop writes). Preserve `/var/lib/dayos/`, `/etc/dayos/`, `/root/dayos-pki/` (private CA material), and operator-maintained cron/updater configuration securely. Never copy a live SQLite database file alone as a reliable backup. Do not expose port 8000 publicly, disable certificate validation, reset the CA, or replace tokens to fix an update. Follow [operations](docs/OPERATIONS.md) for history-aware database restoration. The installer gates binary replacement on tests/scans, but it does not guarantee automatic rollback if startup or health checks fail after replacement. Inspect service logs and recover a reviewed known-good build if needed; do not restore older data casually.

## Confirmed deployment evidence

The operator ran the normal updater and reported no pending Debian upgrades, `go version go1.27.4 linux/amd64`, passing Go tests, two `No vulnerabilities found.` lines, `/etc/dayos/server.crt: OK`, and `{"status":"ok"}`. The subsequent `go version -m /opt/dayos/dayos-server` output showed `go1.27.4`, `CGO_ENABLED=1`, `GOOS=linux`, `GOARCH=amd64`. The exact deployed Git commit was not supplied. The reports do not establish a complete system vulnerability audit or native build success. No live host access or modification was performed in preparing this documentation.
