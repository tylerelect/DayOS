> **Isolated DayOS evaluation copy.** Any server address/repository below is a non-production placeholder. Historical deployment details do not authorize installation or updates. Follow `CLAUDE.md`.

# DayOS

**Your day, your devices, your data.** A private, single-user planning workspace for iPhone, iPad, Mac and a browser. Native clients work offline, generate summaries locally and sync to a lightweight Go/SQLite server on Proxmox.

> DayOS 0.2.5 maintenance source preview (web icons, button themes and code cleanup). The operator reported a successful Go 1.27.4 deployment and two clean Go vulnerability scans on 2026-12-02. Historical portable Swift and synthetic browser checks passed; native Xcode, device notification and live-provider testing remain required. See [current status](STATUS.md) and [release notes](RELEASE_NOTES.md). No live accounts or personal data are included.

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

Reliability and privacy first, then responsiveness and measured performance, then convenience. No cloud inference by default, no public exposure, no silent overwrite of a conflicting edit, no unapproved external task writes (opt-in linked Apple Reminders sync is supported). Keep the backend simple enough to run in the existing LXC without an AI runtime.

## Native navigation update

See [NATIVE_NAVIGATION_RELEASE.md](NATIVE_NAVIGATION_RELEASE.md) for iPhone navigation, staged recurring-activity review and device acceptance. Current uncommitted native changes and verification status are tracked in [STATUS.md](STATUS.md).

## 0.2.5 maintenance update

Website and native Settings provide locally remembered rainbow and legacy button palettes, plus arbitrary RGB colors. See [theme color release](THEME_COLOR_RELEASE.md). Source files are formatted and documented; the supplied book-search, pencil and cog icons use foreground colors. See [maintenance notes](MAINTENANCE.md).

## 0.2.4 update

See [CALENDAR_OVERVIEW_RELEASE.md](CALENDAR_OVERVIEW_RELEASE.md) for editable calendars, date-only all-day events, live daily planning, overview viewing and evidence-gated model suggestions.

## 0.2.3 update

See [UI_OCR_RELEASE.md](UI_OCR_RELEASE.md) for the adaptive native interface, reviewed image capture, bundled browser OCR, durable browser edits, and acceptance checks.

## Existing installation: quick update

On the DayOS LXC (`192.0.2.10`), after reviewed changes are on GitHub `main`:

```bash
/usr/local/sbin/dayos-daily-update
```

Already scheduled daily at 05:00 America/Detroit. This updates the backend and embedded web UI, not Apple apps. See [DEV.md](DEV.md) for pinned-commit installation, verification and Xcode commands; [DEPLOYMENT.md](DEPLOYMENT.md) records the existing cron and security evidence. Preserve the existing database, TLS CA and tokens.

## Project workload planning

See [Project planning release](PROJECT_PLANNING_RELEASE.md) for optional course/workload tracking across Apple, web and Linux, CCNA sample import, and verification limits.

See [follow-up release](PROJECT_PLANNING_FOLLOWUP.md) for notification task actions, custom weekdays, capacity forecasts and reviewed curriculum screenshot/text imports.

The later [project planning completion update](PROJECT_PLANNING_COMPLETION.md) adds calendar-aware study booking, daily study history, safe course merging and native Linux screenshot OCR.
