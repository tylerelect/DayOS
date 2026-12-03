# DayOS 0.2.5 — Source maintenance

This update starts from the 0.2.5 web icons/theme source archive. The focus is maintainability, not a new planner feature or a protocol redesign.

## Changes

- Reformatted the browser JavaScript, CSS and HTML to make the sync, recovery, task, calendar, recurrence and import paths easier to locate and review. Added comments explaining why these paths preserve IDs, revisions, pending edits, local civil dates and explicit approvals.
- Consolidated duplicated button and navigation CSS. Theme palettes are CSS custom properties selected by a validated `data-button-theme` attribute. Settings shows real selection controls and non-interactive samples, reports blocked browser storage, and retains the selected appearance across reloads when storage is available. Fixed the missing Settings heading. Selected navigation follows the chosen palette; calendar categories and destructive warnings retain their semantic colors.
- Retained the supplied book-search and cog geometry in the static navigation. The New subject pencil is constructed with SVG DOM APIs instead of a generic HTML insertion helper. All three use `currentColor`.
- Added Go and Swift comments explaining the sync transaction, immutable attempted mutations, restore-safe drafts and Apple Reminders reconciliation. Formatted Go with `gofmt`. No native behavior or API/schema changes were intended; no new application dependency was added.
- Added preference regression tests and expanded the synthetic browser planner test to cover themes in light and dark appearances, the Settings heading, and the three icons.

## Verification

- `tests/check.sh` passed in a disposable compatibility checkout using the available Go 1.23.2 compiler, with the temporary checkout's `go.mod` minimum lowered solely for that run. The shipped module remains Go 1.27.4. The run included backend unit/race/vet tests, 41 portable Swift core tests, Swift syntax and portable API-client typecheck, JavaScript syntax, recurrence, token, outbox and mock OCR tests, shell syntax, and process-level HTTPS/recovery integration.
- `node tests/theme_web_test.cjs` passed independently: all four preferences, restoration, invalid saved values and blocked storage.
- `python3 tests/planner_ui_smoke.py` passed with the new appearance and icon assertions, and the existing recurrence/undo, calendar editor, planner, automatic refresh, responsive viewport and capture checks. Uses a synthetic server, not the operator's live workspace.
- Native Xcode builds, actual Apple integration tests, real browser HTTPS UI login, actual Tesseract recognition and fresh Go 1.27.4 vulnerability scans were not performed here. These existing acceptance gaps remain. Deployment must retain its tests and vulnerability gates.

## Deploy

After committing the reviewed source to GitHub main, run `/usr/local/sbin/dayos-daily-update` inside the DayOS container, then hard-refresh the browser. Existing TLS, tokens, database and cron configuration are unchanged. Native changes are comments only relative to the preceding 0.2.5 source.


## Follow-up audit and verification

- Split wire types and synchronization logic into `backend/sync.go`. HTTP routing, TLS setup, and process lifecycle remain in `backend/main.go`. The move keeps the existing API, storage schema, transaction boundaries, and mutation receipt format.
- Fixed browser sync when a later page fails. Each applied page saves its checkpoint in the remembered session's journal. On retry, the view renders changes from earlier pages even if the cursor does not advance again. Unchanged sync heartbeats avoid replacing the status live region's text.
- Fixed the macOS VisionKit selection preview build by passing the image orientation required by the NSImage overload.
- Updated the HTTPS browser suite to assert exclusive journal ownership, use a tab-only second login, and hold the simulated offline write until the restore is detected.

Verified on macOS with Xcode 27.2 and checksum-verified Go 1.27.4. Both unsigned Release SDK builds passed. The portable suite passed all 41 Swift core tests, Go tests and race detection, Go vet, Swift/JS/shell checks, browser unit checks, and real loopback TLS and database restore checks. The SwiftData restart smoke test and both Playwright browser suites passed. Browser TLS trust rejection was exercised by the Python API suite. Chrome used a disposable certificate exception for the test server. Govulncheck v1.10.0 reported no known vulnerabilities in the Go source or the rebuilt macOS binary.

Physical device layouts, VoiceOver, notification delivery, EventKit and iCloud behavior, real OCR, live TickTick, and local model behavior still need acceptance testing. Native memory use and UI frame timing were not profiled. The browser checks exercised responsive rendering, themes and SVG icons without measuring accessibility or rendering performance across all devices. Deployment scripts passed shell syntax checks. The Debian binary, Debian advisories, and the live 05:00 updater were outside this run.
