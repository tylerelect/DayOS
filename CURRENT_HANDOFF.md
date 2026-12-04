# Current handoff — December 3 follow-up

This archive is based on DayOS 2(2).zip. Earlier handoffs describing original Apple editing as missing are superseded: the uploaded source already implements original Calendar/Reminder reconciliation with baselines and confirmed deletion. This revision finishes specific gaps in web scheduled-task dragging, permanent-removal handling and Apple deletion acknowledgments, and preserves the Rust client, superseded by the editing revision below.

Read FINAL_AUDIT.md for the full feature matrix and verification. Do not represent provider/device acceptance as finished. The supplied Go version is unchanged. Before applying to a personal workspace, build the native targets and test original Apple edits, deletion, conflicts, recurrence and provider identifier changes using synthetic accounts. Run `./all_test` on a supported host and follow MAESTRO_TESTING.md.

Permanent removal redacts active workspace content, not offline Recovery copies or backups. Unacknowledged Apple links and recurring completion history intentionally block removal. Historical completions are retained by default; selected age-based cleanup is opt-in. Linux editing is implemented in source; complete parity and native verification remain outstanding.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

Verification for this revision: 66 portable Swift tests passed, Go tests and vet passed in a temporary Go 1.23 compatibility copy (delivery still requires Go 1.27.4), Node syntax/regressions and Linux asset checks passed. Xcode, Maestro, Rust/Cargo compilation, Playwright and real provider acceptance were not run. Do not treat source-level Linux implementation as verified full parity.

## Project workload planning source preview

See [PROJECT_PLANNING_RELEASE.md](PROJECT_PLANNING_RELEASE.md) for implementation, import data, verification and outstanding Apple/Linux/browser checks. This is a source update, not an installed or deployed release.

## Notification and project work in progress — December 4

Implementation estimates below are judgments about source completion, not test coverage or deployment readiness.

| File or feature | Implementation | Remaining work |
|---|---:|---|
| `TaskReminders.swift`, `RootView.swift` | 90% | Final source review |
| `AcademicsView.swift`, `Progress.swift` | 90% | Review reminder scheduling and stale actions |
| `RecordEditor.swift` | 85% | Review creation and Apple defaults |
| `AppleReminderBridge.swift`, `ReminderLink.swift` | 75% | Original-reminder alarm sync in progress |
| `ProjectDetailView.swift`, `ProjectPlan.swift` | 90% | Native workload controls in progress |
| `project-planning.js`, `app.js` | 90% | Review workload edits and navigation |
| `sync.go`, `Record.swift` | 85% | Preserve new Apple alarm baseline across legacy clients |
| Linux files | 80% | Development paused at user request |

The user explicitly paused all Linux development, tests, builds, Xcode commands and deployment. Preserve existing Linux changes and do not continue Linux work until requested. Continue other source implementation and review only. Preserve the dirty working tree and private pairing configuration. The user will run XcodeGen and open Xcode personally.

- `TaskReminders.swift`, `RootView.swift`, `AppStore.swift` and `AcademicsView.swift` route notification-body taps to a task action menu and explicit Postpone to a separate snooze editor. `Record.reminderSnoozedUntil` stores the independent synchronized reminder time. A blank string explicitly clears it; omitted legacy writes preserve it. Home completion checks use the effective follow-up time.
- `ReminderLink.swift` and `AppleReminderBridge.swift` implement guarded alarm reconciliation for DayOS-created reminder copies. Their URL retains the old query and copy fragment and stores the new baseline in its path. Original reminder alert snoozes and Apple's transient notification Snooze are not synchronized. Arbitrary or legacy divergent Apple alarms require review. Do not change task deadlines or scheduled work when snoozing.
- `RecordEditor.swift`, `TodayView.swift` and `ProjectDetailView.swift` contain simplified creation, manual-item Apple sync defaults when configured, project workload file import, expandable sections and explicit project milestones. `docs/examples/ccna-course.tsv` contains 334 items and 22 completed; 2,458 minutes remain plus configurable study allowances. The Home web progress control navigates to Projects and opens the course editor.
- `backend/sync.go` and web files carry the snooze field and compatibility handling. `frontend/linux/src/api.rs`, `main.rs`, `model.rs` and `project_ui.rs` contain incremental sync, purge, conflict, OCR and project changes. Preserve other agents' existing uncommitted edits.
- Remaining source work includes generic separate lab/exam-preparation workloads and per-item overrides, safe Linux rejected-mutation recovery, further Apple original reminder alarm support where safe, and cross-platform review of all changes. Agents may still be editing shared files; check their status and `git status` before taking ownership.
- Earlier focused checks passed before the user paused testing, including Swift snooze/ReminderLink tests and JavaScript project calculations. These do not establish current build or device behavior. Do not run more tests until the user changes that instruction.
