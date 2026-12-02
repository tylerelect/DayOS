# DayOS

**Your day, your devices, your data.** A private, single-user planning workspace for iPhone, iPad, Mac and a browser. Native clients work offline, generate summaries locally and sync to a lightweight Go/SQLite server on Proxmox.

> Planner update 0.2 (source preview). Go, portable Swift and synthetic browser checks pass. Native Xcode builds, actual device notification delivery and live-provider testing remain required. See [release notes](RELEASE_NOTES.md). No live accounts or personal data are included.

## Start here

| Component | What it runs | Quick instructions |
|---|---|---|
| **Backend + web** | Go/SQLite server and embedded browser UI in a Debian container | [Backend setup](backend/README.md) |
| **iPhone + iPad** | Native SwiftUI app, built and installed from your Mac | [iPhone setup](frontend/README.md) |
| **Mac** | Native SwiftUI app | [Mac setup](frontend/README.md#run-on-mac) |
| **Tests and updates** | Local checks and deployment commands | [DEV.md](DEV.md) |

The server serves the web app from `backend/web/`. Rebuild the backend to deploy browser changes. The native app lives in `frontend/`; its Xcode project is generated from `frontend/project.yml`.

Detailed guides cover [self-hosting](docs/SELF-HOSTING.md), [integrations](docs/INTEGRATIONS.md), [security](docs/SECURITY.md), [recovery](docs/OPERATIONS.md), and [acceptance tests](docs/CHECKS.md).

## Engineering priorities

Reliability and privacy first, then responsiveness and measured performance, then convenience. No cloud inference by default, no public exposure, no silent overwrite of a conflicting edit, no automatic external task writes. Keep the backend simple enough to run in the existing LXC without an AI runtime.

## 0.2.3 update

See [UI_OCR_RELEASE.md](UI_OCR_RELEASE.md) for the adaptive native interface, reviewed image capture, optional browser OCR preparation, durable browser edits, and acceptance checks.
