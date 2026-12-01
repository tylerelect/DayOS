# DayOS

**Your day, your devices, your data.** A private, single-user planning workspace for iPhone, iPad, Mac and a browser. Native clients work offline, generate summaries locally and sync to a lightweight Go/SQLite server on Proxmox.

> Source starter 0.1, self-hosting layout revision. The Go server, shared Swift core, and embedded web UI have automated checks. Both native targets build in Xcode and still need physical-device acceptance. No live accounts or personal data are included.

## Get started

| Goal | Start here |
|---|---|
| Quick development/deployment commands | [DEV.md](DEV.md) |
| Security review and scheduled scans | [Security](docs/SECURITY.md) |
| Deploy to existing the DayOS container | [Self-hosting guide](docs/SELF-HOSTING.md) |
| Build iPhone, iPad and Mac app | [Frontend README](frontend/README.md) |
| Develop API and embedded web UI | [Backend README](backend/README.md) |
| Understand architecture and features | [Architecture](docs/ARCHITECTURE.md) |
| Implement a client or change sync | [API contract](docs/API.md) |
| Connect calendars, email, TickTick and local AI | [Integration guide](docs/INTEGRATIONS.md) |
| Check security, backups and upgrades | [Operations](docs/OPERATIONS.md) |
| Verify before deployment | [Checks and acceptance](docs/CHECKS.md) |
| Work with Codex | [AGENTS.md](AGENTS.md), [getting-started skill](docs/skills/dayos-getting-started/SKILL.md) |

## Repository layout

```text
DayOS/
  README.md                  Start here
  DEV.md                     Concise development/deployment commands
  AGENTS.md                  Repository-wide Codex instructions
  docs/                      Human and agent technical documentation
    skills/                  Canonical project skills and Swift skill guide
  .agents/skills/            Codex discovery copy of getting-started skill
  frontend/                  SwiftUI app and shared DayCore package
  backend/                   Go + SQLite API, embedded web UI and TickTick helper
    web/                     Browser assets served directly by the backend
  deploy/                    Proxmox and systemd installation scripts
  tests/                     Automated checks and smoke tests
```

The browser assets intentionally stay in `backend/web/`: Go embeds them at compile time, avoiding a separate build pipeline, asset copy or web server. The native application is in `frontend/`.

## Quick deployment

If you are already in the Debian container’s console, use the [container console installer](docs/SELF-HOSTING.md#install-directly-from-the-container-console).

On the Mac, from this repository root. Replace the example host and container settings with your own.

```sh
export DAYOS_HOST=proxmox.example
tar -czf /tmp/dayos-server.tar.gz backend deploy
scp /tmp/dayos-server.tar.gz root@"$DAYOS_HOST":/root/
```

On Proxmox:

```sh
export CTID=123 DAYOS_IP=192.0.2.10
mkdir -p /root/DayOS
tar -xzf /root/dayos-server.tar.gz -C /root/DayOS
cd /root/DayOS
bash deploy/install-host.sh
```

Assumes the DayOS container is running Debian 13 at a private IPv4 address, with the `dayos` service account already created. The installer creates TLS certificates and credentials on your host. Read the [complete setup](docs/SELF-HOSTING.md) before pairing devices. No changes to RAM, backups or networking are made by the installer.

On the Mac (Xcode with Apple OS 26 SDKs and Swift 6.2+):

```sh
cd frontend
brew install xcodegen
xcodegen generate
open DayOS.xcodeproj
```

Select your signing team and the macOS or iOS scheme. Pair using a token and a trusted DayOS CA certificate. The browser uses your container’s HTTPS address on port 8000; it has no separate installation.

## Engineering priorities

Reliability and privacy first, then responsiveness and measured performance, then convenience. No cloud inference by default, no public exposure, no silent overwrite of a conflicting edit, no automatic external task writes. Keep the backend simple enough to run in the existing LXC without an AI runtime.
