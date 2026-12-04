# December 3 follow-up — calendar movement and deletion

- Web hourly calendar supports scheduled-task drag proposals with unchanged deadlines and priority; timed and all-day events retain existing movement. Native hourly movement rejects completed/deleted items.
- Permanent removal is connected to the Go purge endpoint and redacted tombstones. Native/web recovery cannot restore a purged ID; the Linux preview hides those IDs.
- Apple Calendar and Reminders acknowledge original removal after explicit missing-item review. Successful linked-copy removal sends `appleCopyRemoved`, so the server can clear obsolete fingerprints. Calendar events with text exceeding wire limits are left untouched.
- Verification: portable Swift tests (65), JavaScript regression checks, and Go test/vet in an isolated Go 1.23 compatibility copy passed. Full required-toolchain checks, native builds and real Apple providers remain unverified; browser interaction was blocked by environment policy. See FINAL_AUDIT.md.

---

# Working-tree audit update — 2026-12-03

Calendar import now covers the previous 21 days and next two years. Future-series checks use the same endpoint and stop if an affected occurrence cannot be matched. Event editors expose Personal, Work and School categories; native saves request a sync. Academics applies the profile visibility filter. Tasks support low, medium and high priority on native and web, with legacy-client preservation. See [FINAL_AUDIT.md](FINAL_AUDIT.md) for remaining gaps and verification limits. This is source status, not a deployment or a claim of complete provider acceptance.

Tasks with the same deadline now sort by priority in the task list and daily plan. In native hourly calendar views, dragging a timed event, scheduled task or all-day event opens its proposed move in the editor for review. A task's deadline is preserved. Simulator interaction testing remains pending.

Eligible iOS background refreshes now attempt enabled Calendar synchronization when full Calendar access has already been granted. iOS controls whether and when refreshes run; real-device background behavior remains unverified.

# Apple synchronization and planner update

Authorized Apple devices can reconcile supported fields on original Calendar events and Reminders, apply confirmed deletions and surface competing edits. Missing originals are reviewed individually. Original recurring reminders and EventKit identifier changes still have limits. The native and web planners share Apple conflict choices and deletion intent. See [integration settings and limits](docs/INTEGRATIONS.md).


Deletion of a repeating original reminder now requires explicit whole-series confirmation. Linked copies wait for successful original removal when the same record has both links. Restoring a DayOS record cancels pending Apple deletion intent. Dates imported from Reminders must be valid civil dates.


The Calendar editor can request updates to the selected original occurrence and later occurrences. Completing an unchanged recurring Reminder retains its acknowledged completion when EventKit reuses its identity for the next occurrence.

---

# Native theme contrast fix

Text and icon tints now meet the 5.5:1 target on representative grouped light and dark surfaces, without altering the selected fill. See [theme color release](THEME_COLOR_RELEASE.md#native-grouped-surface-contrast-fix).

---

# 0.2.5 — Web appearance and maintenance

See [MAINTENANCE.md](MAINTENANCE.md) for the cleanup, preference fixes and verification scope. Existing deployment and database schema are unchanged.

---

# 0.2.4 — Calendar and daily overview

See [CALENDAR_OVERVIEW_RELEASE.md](CALENDAR_OVERVIEW_RELEASE.md) for the changes, test scope and remaining limitations. Existing data, pairing and server deployment procedure are retained.

---

# DayOS 0.2 planner source preview (historical release)

For current cumulative status, see [STATUS.md](STATUS.md), [UI/OCR release](UI_OCR_RELEASE.md), [Go security update](GO_SECURITY_UPDATE.md) and [deployment](DEPLOYMENT.md).

This archive is an updated source tree based on the supplied DayOS-main.zip. It is **not a signed native build or a deployed server**. Upgrade the backend and all clients together; older clients do not understand academic metadata. Back up the existing database and configuration first. Do not reset the database, tokens, or TLS CA.

## Changes

- Native and browser Today: task completion counts, 84-day completion heatmap, due task completion checks, and open/completed filters. The heatmap counts server-recorded completion transitions, including explicit provider completions first observed during import; no fabricated historical dates. Reopen clears the timestamp. Unsynced completions appear in counts before they appear in the heatmap.
- Calendar: month, day, three-day, week and list; horizontal hourly timeline with non-overlapping lanes on day/multi-day/week; adaptive width; scheduled tasks and deadlines. Time-block labels are local. The fixed 24-hour timeline scales daylight-saving transition days; exact DST-day visual alignment needs further work. Calendar imports remain read-only.
- Academics: subjects, assignments/exams, effort estimates, deadline, scheduled start/end, separately completable study sessions, per-subject progress. Study sessions can overlap only after user review (warnings are advisory). Completing a session does not complete its parent. Deleting a parent does not cascade to separately recorded study sessions; they remain in Tasks/Calendar. Restore soft-deleted records in Recently Deleted.
- Follow-up: explicit tasks only. A scheduled task uses its end time; a start without end uses estimated duration or 60 minutes; due-only tasks check at 6 PM local time on the due date; unscheduled tasks check 24 hours after creation. Home shows Yes, Postpone, No. Yes completes; No hides that prompt for the current Home view without changing the task; Postpone opens the schedule editor. Delete remains available from task controls with confirmation. Extend adds time after the later of the previous end and now, retaining the start when scheduled. Reschedule changes the time range. Deadline and original estimate are retained. Conflicting tasks are excluded from completion prompts until reviewed.
- Native notifications: Settings → Task follow-up notifications. The client schedules up to 60 local notifications ahead, with Yes, Postpone and Delete actions, and cancels stale reminders after sync. The OS can deliver already-scheduled reminders when the app is closed. Delivery and cold-start actions require physical-device testing. Each enabled device may notify; completing on another cancels local reminders only after that device receives the change. Notifications are not ActivityKit Live Activities. No APNs or server Web Push has been implemented. Browser in-app actions and permission-based browser notifications work while the page is running, subject to browser support and timer throttling. Dismissed tasks remain visible in Today.
- Generation: stronger on-device prompt for evidence-backed concrete tasks, fixed commitments, prioritization and avoiding duplicates. Home also identifies likely actionable calendar items (workout, homework, study, etc.) with a deterministic keyword rule and an explicit Track as task review. Meetings/church/appointments are excluded by that rule. AI output is not auto-accepted. Review is necessary; classifications can miss or mislabel ambiguous items. Actual Apple Intelligence/MLX output quality is not verified. Web displays synchronized native generation results, not a new web inference engine.
- Sync: native edit requests upload immediately when possible, with durable outbox and revision/history protection; active clients poll roughly once per second, native backs off while disconnected. Browser waits for in-flight pulls before writing and retries a pending write automatically with backoff. Existing same-record conflicts retain both versions and require review. At the original 0.2 release, browser pending state remained in tab memory; 0.2.3 adds a durable remembered-session journal; no claim of instant or continuous iOS background sync.
- TickTick: manual import, explicit configured/unconfigured status, clearer OAuth/permission/rate-limit errors, fallback for unsupported completion-filter responses. Refresh is cancellable with the server lifetime. Mock provider tests pass; live account authorization, provider Inbox availability and the user's particular failure have not been verified. Read-only by default; no automatic provider writes.
- ChatGPT: import all exported conversations' current branch text from `conversations.json` (up to 100 MB input). Longer chats split into bounded records instead of dropping earlier text. No ChatGPT sign-in or direct history API; no attachments, alternate branches, or automatic import. Existing source IDs are reused for first parts on reimport; review outdated continuation records after a changed export. Native image OCR extracts readable text into Inbox for review; no browser OCR engine in the original 0.2 release; 0.2.3 adds an optional adapter. No cloud inference or credentials collected.

## Upgrade

1. Back up the LXC/database using the existing documented procedure. Do not copy the database while it is actively writing without SQLite backup support. Keep certificates and device tokens private.
2. For the current existing installation, publish reviewed changes to GitHub main and run `/usr/local/sbin/dayos-daily-update` inside the DayOS LXC. See DEV.md for pinned commit and fresh install alternatives. Do **not** pass `DAYOS_CREATE_LOCAL_CA=1` for an existing working TLS setup. The installer runs Go tests, updates its toolchain, performs vulnerability scans and rebuilds the embedded web UI. It may require Internet access. Do not bypass a failed scan.
3. On Mac, extract the source, run `cd frontend && xcodegen generate`, open `DayOS.xcodeproj`, select your signing team, build/run `DayOS-macOS` and `DayOS-iOS` on your devices. Use existing app identifiers and tokens; keep the same workspace/server. Back up local unsynced changes before reinstalling. Do not delete the existing app just to update it.
4. In native Settings enable Task follow-up notifications if wanted; grant OS permission. Web Today has Enable browser notifications. TickTick status is available in native Settings and web Inbox.

## Verification performed

- `bash tests/check.sh`: passed Go unit tests, 21 portable Swift tests, Go vet/race tests, JavaScript and Swift parse checks, APIClient Linux type check, shell syntax, process-level HTTPS, authorization, idempotency, conflict, restart, history-reset and recovery tests.
- `python3 tests/planner_ui_smoke.py`: passed Chromium synthetic server UI test for dashboard, calendar detection, postponing, hourly layout, creating an academic task and session, session completion and heatmap.
- `python3 tests/browser_smoke.py`: attempted; Chromium navigation to the loopback TLS server blocked by environment policy (ERR_BLOCKED_BY_ADMINISTRATOR). Synthetic test is not an end-to-end browser/network test.
- No Apple SDK/Xcode, signed app, on-device tests, live TickTick/ChatGPT account, or vulnerability scanner available here. Run `govulncheck` and native tests on the appropriate machines before rollout. No live server was accessed or changed.

The project retains its existing OS 26 minimum and no added third-party runtime dependencies. Consulted the repository's Swift guidance and upstream SwiftUI/Concurrency skills; portable checks do not prove native SDK compilation.

## Native navigation update

Implemented both native navigation skills on the latest user-supplied source. See [NATIVE_NAVIGATION_RELEASE.md](NATIVE_NAVIGATION_RELEASE.md) for features, tests and required device checks. Backend and web unchanged.

## Custom theme colors

Added rainbow and existing palettes, custom RGB picker, hex input and local appearance persistence to web and native Settings. See [theme color release](THEME_COLOR_RELEASE.md).


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

### Test tooling follow-up

The full test entry point no longer skips Go/web behavior tests on Linux when Swift is missing. Browser tests use Playwright-installed Chromium or a discovered system browser. Updated browser fixtures exercise delayed permanent removal, Undo and resolved Apple issues. Included a structured development guide and standalone purge-delay regression. The previous EventKit timezone compiler fix is retained.

## Project workload planning source preview

See [PROJECT_PLANNING_RELEASE.md](PROJECT_PLANNING_RELEASE.md) for implementation, import data, verification and outstanding Apple/Linux/browser checks. This is a source update, not an installed or deployed release.

## Follow-up — project planning and notification actions

See [PROJECT_PLANNING_FOLLOWUP.md](PROJECT_PLANNING_FOLLOWUP.md). Adds native postpone-sheet completion/deletion, selectable weekdays, capacity forecasting and local reviewed section import.

## Project planning completion update

Added reviewed single/batch calendar study bookings across Apple, web and Linux; daily actual/credited study history and historical forecast; safe section-summary merging; Linux local screenshot OCR. Go validates new bookings and protects history through legacy edits. See [PROJECT_PLANNING_COMPLETION.md](PROJECT_PLANNING_COMPLETION.md) for verification, dependency setup and remaining acceptance boundaries.
