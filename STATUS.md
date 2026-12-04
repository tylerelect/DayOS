# Current implementation and verification status

Documentation baseline: DayOS 0.2.5 maintenance source archive, updated 2026-12-02. Distinguish source implementation, historical automated checks, and live operator/device evidence. No percentage implies bug-free operation.

| Area | Current source status | Remaining acceptance / work |
|---|---|---|
| Calendar | Month, day, 3-day, week, agenda, responsive hourly lanes, separate all-day rows and event creation/editing | Provider testing for linked originals and future-series edits. Original Calendar imports remain bounded to the last 21 days and next two years. |
| Academics | Subjects, tasks, deadlines, estimates and independent study sessions | Native SDK/device testing and scheduling UX |
| Tasks / progress | Completion timestamps, home progress, completed filters, 84-day adaptive heatmap | Device rendering, legacy completion dates not fabricated |
| Recurrence | Editable series, occurrence evidence, staged Save/discard, reversible Ignore, confirmed deletion, and approved Apple recurrence copies | Broader provider and device acceptance |
| Task generation | Live daily plan plus separate saved AI viewer; local-time prompts, source-quote validation and actionable calendar keyword rules | Verify Apple Intelligence/MLX; explicit acceptance only; semantic hallucinations still possible |
| Notifications | Native actionable Yes/Postpone/Delete, browser in-page prompts | Dismissed unchanged task follow-up, persistent browser alert deduplication; no ActivityKit/APNs/Web Push |
| Apple Reminders | Linked two-way completion/reopening/date sync, primary writer, OS alerts | EventKit/iCloud/device tests; changes reach backend when bridge runs; temporary snooze not guaranteed to change due date |
| Sync | One-second active polling, native durable outbox, same-record conflict review, browser durable remembered-session journal and cached offline startup | No guaranteed iOS background cadence |
| Web | Responsive viewport layout, remembered token opt-in default, logout, automatic foreground/focus/network refresh, local button themes and custom web icons | Real browser HTTPS integration; security of local token storage; logout is not token revocation |
| Native UI | Current source has Home, Tasks, Academics/Projects and Calendar tabs, Settings from Home, toolbar sync status, and local School/Work/Personal mode | Verify current edits on device, including navigation, accessibility, layout, Dark Mode and sync status |
| Capture/OCR | Vision/VisionKit reviewed native text, web paste and bundled same-origin Tesseract.js adapter | Run real OCR recognition on an equipped browser; never upload image for recognition |
| ChatGPT | Exported conversation text import, chunked long chats | No official direct account-history API integration; no attachments/alternate branches |
| TickTick | Read-only import, manual refresh and improved diagnostics | Verify live personal Bearer authentication, alternative OAuth, and provider data |
| Backend security | Go minimum 1.27.4, checksum-based toolchain updater and source/binary vulnerability gates | Repeat scans at deploy; review compatibility defaults, Debian/cgo and optional OCR dependencies; no complete audit claim |

## Apple reconciliation

The current source adds original Calendar occurrence and Reminder mirroring, explicit Apple deletion intent, review of missing originals, and Apple conflict choices. The Apple device executes EventKit operations. Dedicated DayOS destinations are used for new approved copies. Real provider and account permission changes, recurring originals, identifier migration and two-device writes still need device acceptance. See [integrations](docs/INTEGRATIONS.md).

## Verification evidence

- Native theme contrast fix: 50 Swift core tests passed, including a regression reproduced before the fix and checks against six reference backgrounds. Native rendered controls remain unverified. See [theme color release](THEME_COLOR_RELEASE.md#native-grouped-surface-contrast-fix).

- Native navigation update: 47 Swift core tests passed, including six new navigation tests; portable Swift/JS/shell checks and Go unit tests in a compatibility checkout passed. New native builds, physical-device checks and the timed-out race/HTTPS run remain outstanding. See [native navigation release](NATIVE_NAVIGATION_RELEASE.md).

- Follow-up audit: both unsigned Xcode 27.2 Release builds, 41 Swift core tests, SwiftData restart, Go 1.27.4 tests/race/vet, synthetic HTTPS and planner browser suites, and Go source and macOS binary vulnerability scans passed. See [maintenance notes](MAINTENANCE.md#follow-up-audit-and-verification) for the fixes, coverage and outstanding device checks.

- 0.2.5 maintenance: 41 Swift core tests and portable Go/Swift/JS/TLS checks passed in a disposable Go 1.23.2 compatibility checkout; the shipped Go minimum is unchanged. Theme persistence and synthetic browser UI tests with icon and light/dark assertions passed. See [maintenance notes](MAINTENANCE.md) for exact limitations.

- 0.2.4: 41 Swift core tests, Swift syntax and API-client typecheck, synthetic Chromium planner tests including editable events, all-day strip and historical overview viewer, JS recurrence/outbox/token/OCR tests. Go tests, race checks, vet and process-level TLS/recovery smoke passed in a disposable Go 1.23.2 compatibility checkout only; the distributed module still requires Go 1.27.4. Actual current-toolchain scans and Apple SDK builds are pending.

- Historical UI/OCR source checks: 37 portable Swift core tests, Go unit/race/vet tests, Swift/JS/shell syntax, mocked OCR, browser outbox/replay, recurrence and token checks, HTTPS/recovery integration and synthetic browser UI checks. These results predate the final Go minimum bump; they are not a fresh test of this documentation archive.
- Go security source change: shell/version enforcement and archive integrity checks; new compiler download was unavailable in the original build environment.
- Operator-confirmed live deployment: Go 1.27.4 compiled server, Go tests and both vulnerability scans successful, TLS and health successful on December 2. Exact Git commit not established. See [deployment](DEPLOYMENT.md).
- Still unverified: real-device UI/notifications, iCloud, live TickTick, model quality, actual Tesseract engine, and login from a browser and phone using the live server CA. No dependency scan of all optional components or live penetration test has been demonstrated.

No live tasks, credentials, calendar records or server configuration were changed. This maintenance pass changes web behavior and adds backend/native comments. Rebuild the backend for web changes; if upgrading from before 0.2.4, rebuild both native schemes too. See [calendar and overview release](CALENDAR_OVERVIEW_RELEASE.md).

## Custom theme color update

See [theme color release](THEME_COLOR_RELEASE.md) for implementation, 49 passing portable Swift tests, Node and synthetic Chromium results, and outstanding Apple SDK/device and CSP-origin verification.

### Native Settings navigation refresh

Settings groups sync/pairing, appearance, workspace, integrations and preferences into pushed pages. The bottom sync strip was replaced by toolbar status. TickTick authorization remains server-side; ChatGPT remains a manual export import. Earlier portable Swift tests passed (50); later edits are described below and remain unverified.

### Current working-tree native changes

The latest edits are uncommitted. iPhone tabs are Home, Tasks, Academics/Projects and Calendar; Home has sync status on the left and Settings on the right. Settings stores School, Work or Personal locally; School selects Academics and the others select Projects, without filtering records. Calendar view selection persists locally; hourly views show AM/PM and a current-time line. A supplied app icon and unplug asset replace previous artwork. Recurrence review requests an on-device Apple Intelligence category suggestion and saves an explicitly chosen habit/task/event label with the review; it does not create a schedule or alter source records. The personal iPhone pairing file is gitignored and must be preserved.

Earlier unsigned iOS/macOS builds and 50 Swift core tests passed before the latest navigation and classification edits. Those results do not verify the current working tree. The user requested no agent-run testing and will test; current builds, model behavior, sync, pairing, accessibility and physical-device rendering remain unverified. No live server change or deployment was made.

## December 3 follow-up

The current source includes web scheduled-task dragging and server-backed permanent removal, not just the earlier planned implementation. Apple removal acknowledgments, copy-baseline clearing and stale-purge client protections were corrected. The Linux frontend now has revisioned write paths and a durable local journal; compilation and runtime checks are outstanding. See [FINAL_AUDIT.md](FINAL_AUDIT.md) for current implementation and verification boundaries. Older release/handoff documents are historical unless specifically updated.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

## Project workload planning source preview

See [PROJECT_PLANNING_RELEASE.md](PROJECT_PLANNING_RELEASE.md) for implementation, import data, verification and outstanding Apple/Linux/browser checks. This is a source update, not an installed or deployed release.
