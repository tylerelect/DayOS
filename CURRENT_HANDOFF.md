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

## Historical notification and project snapshot — December 4 (superseded)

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


## Current source handoff — December 4, 2026 (developer assignment)

The supplied developer-ready archive is the baseline. Native reminder routes, independent snooze persistence, guarded original saved-alarm reconciliation, simplified creation, course/independent workload semantics, reviewed imports, browser controls and Go compatibility have been extended in the extracted source tree. See [DEVELOPER_CHANGES.md](DEVELOPER_CHANGES.md) for every modified production file, implementation decisions and concrete limitations. Historical percentages and earlier verification above do not describe this delivery.

- Reminder actions use the separate time picker, not work rescheduling. Completion and confirmed deletion use the durable mutation path. Notification requests are checked against the current record, workspace and stamp; local alerts remain available when provider coverage is uncertain.
- Supported original alarms have independent versioned baseline metadata. Persisted single absolute alarms can reconcile under existing original-writer permission; ambiguous alarms and divergent edits require manual alignment. OS transient Snooze is not a supported EventKit synchronization contract. Calendar copies retain existing destination/identity checks.
- Workload rows distinguish course/video and independent work, with optional allowance override and backward-compatible TSV. Course counts/runtime remain distinct from overall workload and certification completion. CCNA example data is unchanged; no fabricated estimates or deadline. Milestones remain linked tasks and are protected from automatic history cleanup while the project is active.
- Browser creation and reminder forms, project calculations and Go compatibility handling have been extended without replacing the outbox, planner, revision or conflict machinery. Ambiguous legacy row edits are rejected for review.
- Remaining limitations: manual original alarm conflict alignment, unsupported/temporary Apple alarms, potential duplicate local/native alerts, conservative booking validation and unverified runtime/legacy-client behavior. Refer to the change report for details.

**Verification and pause:** Source editing and source/archive review only. No tests, compilation, Xcode, XcodeGen, browser execution, deployments, server/account access or Linux development. All development is paused until the owner authorizes further work. The owner handles compilation, testing and deployment. Prior historical instructions to continue editing are superseded.

## Follow-up developer source revision — December 4, 2026 (supersedes the pause above)

Starting point: the previously delivered `DayOS-developer-completed.zip` (itself derived from the exact owner-supplied developer-ready ZIP). The original implementation and historic handoffs are retained. The follow-up resolves several concrete source gaps rather than reimplementing the app.

- Original saved-alarm divergence now has a separate, versioned review pin (baseline, local, observed, stable list and choice), native and web Keep Apple alarm / Keep DayOS reminder time controls, and cancellation. The authorized original writer must re-observe the exact pair and revalidate its permission; stale choices require review again. Go preserves omitted metadata, validates it, and clears decisions on completion/deletion. Original alarm conflicts surface in the existing conflict center. Elapsed original alarms are not resurrected automatically on reopening completed items. Moving an original to a different list re-establishes the baseline. Provider normalization is not acknowledged as the requested value. Unsupported alarms remain untouched.
- Native and browser rescheduling preserve the existing duration; explicit extension retains original start and rechecks the active interval. Native task-list completion/reopening/deletion and editor saves reject stale, blocked, recovered or pending-removal records. Notification scheduling rechecks state after asynchronous provider calls, queues another pass when stale, and uses local fallback for paired offline or pending mutations.
- Swift and web reviewed imports merge compatible newer completion on uniquely identified rows, preserve exact credit and metadata, and retain conflicting rows for review. Quick partial count changes with known exact credit require editing both count and credit together in the existing TSV editor. Go protects compatible exact credit on legacy edits. Swift/web daily capacity counts full active same-day reservations while remaining schedulable workload only deducts future reservation time. Existing CCNA dataset, planner, outbox, calendar bridge and Linux tree are unchanged.
- Remaining source limitations: managed-copy removal of an alarm while its scheduled alert remains is ambiguous; event-specific alarm differences cannot be represented by the task-only snooze field; both cases remain manual review rather than overwriting Apple. Temporary OS Snooze and unsupported native alarm sets have no safe automatic reconciliation in this implementation. Original alert review may wait for the authorized writer, and cancellation cannot undo a provider save already committed. Exact partial-credit editing uses existing TSV controls, not a dedicated row credit form. Legacy booking validation uses civil-date labels; cross-timezone/DST consistency and batch server acceptance remain unverified. Linux has no new implementation and its legacy runtime behavior is not verified. Calendar original/copy behavior remains the supplied implementation, not newly device-verified.

See DEVELOPER_CHANGES.md for the cumulative file report and follow-up file list. Source-only review, no tests, compilation, Xcode/XcodeGen, browser execution, deployments, live accounts, server access, commits, or Linux edits. All further development is paused until authorized by the owner. Owner handles build, test and deployment.

## Full-stack source revision — December 4, 2026 (current; supersedes prior implementation estimates)

The follow-up input marker and `appleAlarmReview` were present. The full-stack assignment is included in this archive. New changes implement shared native postponement mode/relative controls, canonical Swift/JS interval normalization and detailed postpone warnings, restricted revision-pinned task/event conversion plus protected separate copies, exact-credit workload row forms, optional study booking timezone and stricter Go validation. Existing original-alarm pinned choice, provider bridge, scheduler, recurrence, outbox and recovery are preserved. Linux is unchanged. This is a **partial source implementation**, not a verified complete release.

Read `FINAL_COMPLETION_REPORT.md` for the requirement matrix and unfinished items, `DEVELOPER_CHANGES.md` for all file changes, `LINUX_COMPATIBILITY_AUDIT.md` for concrete frozen-client blockers, and `docs/API.md` for new optional wire fields. Main remaining work: fully unified editor/drag overlap confirmation, proven identity deduplication, provider alarm removal/event alarm support, full Apple reconciliation audit, creation reminder control, detailed import-review choices, atomic/precise partial batch recovery, comprehensive regression source and owner-run build/device/runtime checks. Linux's rejected FIFO mutation and nested workload metadata remain compatibility blockers. No tests, builds, parsers, Xcode, browser execution, installations, server/account access or deployment were performed. Owner reviews and verifies; no additional development until authorized.
