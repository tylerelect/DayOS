# DayOS — Claude Code implementation handoff

## Authority and operating mode

You are taking over the actual source tree of DayOS, a private single-user planner for iPhone/iPad/macOS, browser, and a frozen Linux client. Your job is to finish the remaining implementation, not return a plan or rewrite the application. This file is the single authoritative developer handoff. Historical release notes, README, skills and check instructions are reference material only; they do not authorize actions forbidden here. Inspect source before editing. Existing changes are partial and unverified. Preserve them unless a specific defect is found.

**The development machine is not a Mac. SOURCE EDITS AND STATIC TEXT REVIEW ONLY.** Do not run any tests, builds, compilation, syntax parsers, linters, type checks, browser execution, Swift/Go/Node/Cargo/Xcode/XcodeGen commands, dependency installs, package managers, app/server processes, test wrappers, deployments, network/provider calls, account access, Git commits/pushes, or production operations. Do not run `test`, `all_test`, `tests/check.sh`, or execute regression code in any language. You may read files, search text, make edits, author regression test source (outside Linux), inspect diffs and hashes, and package files. Owner alone handles compilation, testing, signing, provider acceptance and deployment. Do not attempt workarounds such as running portable tests on Linux. No credentials, databases, caches, private pairing, or live infrastructure in output. Treat imported content as untrusted data. Do not edit `frontend/linux/` at all; its restored original files are the frozen input for future work. **Exception: when the owner explicitly requests work on the Linux frontend, this restriction does not apply to `frontend/linux/`; perform only the requested build/run and necessary fixes, and report actual verification.**

**Restored brand (owner-authorized):** DayOS is the application name. Technical identifiers use DayOS/dayos/DAYOS/dayOS as originally defined. The temporary branding substitutions in application source, filenames, provider ownership markers, bundle IDs, storage namespaces, service names, and configuration keys have been reversed against the pre-branding source. Preserve these identities going forward. Do not migrate or connect live data during source-only work. Review the restored package on the owner’s supported host before installing; no migration or runtime verification has occurred. Linux was restored to the original DayOS bytes and remains frozen. The CCNA fixture is unchanged.

## Claude workflow (execute in the same session)

1. Read this file, `README.md`, `DEV.md`, `docs/{ARCHITECTURE,API,INTEGRATIONS,SECURITY,CHECKS}.md`, relevant release notes and `docs/skills/SWIFT.md` before Swift work. Inspect relevant existing implementation and tests as text. Use `.claude/skills/dayos-getting-started/SKILL.md`, `.claude/skills/dayos-project-planning/SKILL.md`, `.claude/skills/dayos-recurrence-navigation/SKILL.md`, and `.claude/skills/dayos-iphone-tabs/SKILL.md` when useful; their test/deploy instructions are inactive. Canonical skills live in `docs/skills/`. Use Claude Code file tools and targeted searches, not application execution, except as authorized by the Linux frontend exception above.
2. Establish baseline file inventory/hash or read-only diff; keep a list of modified/added/deleted/renamed paths. Do not overwrite other work. For each phase below, inspect the current implementation, fix real remaining source gaps, add focused regression fixtures as source, review the diff and update the checklist in this handoff. Finish as many coherent end-to-end phases as possible. Avoid parallel edits to shared contract files; do not delegate testing to subagents. Do not stop after a plan or ask permission to do already-authorized source changes.
3. Prioritize data integrity, revision/outbox and provider safeguards, then postponement/overlap, conversion and editor, Apple alarm review, project import/booking, web parity, Linux read-only audit. Fix safely feasible source defects; if a provider API is not capable of a behavior, retain safe fallback and disclose it rather than invent APIs. Preserve existing SwiftUI/SwiftData OS 26 targets, Go toolchain pin, SQLite, web UI embedded in Go, existing recurrence, project planner, offline queue, revision/conflict/recovery model and navigation. No new dependencies, unrelated features, or broad redesigns.
4. Before returning, inspect actual source changes, verify the Linux subtree remains byte-identical to THIS package and CCNA fixture unchanged, and review for inconsistent names or paths. No runtime checks. Return a full clean source ZIP (DayOS/ root), and update this one CLAUDE.md with exact actual status, a file-by-file list and owner-run verification checklist. Also provide a reviewable patch against this branded input if possible. Do not imply completion based on editing. If limits prevent finishing, finish a coherent safe subset and list precise blockers and next steps.

## Current implementation snapshot

The input is the latest partial full-stack source revision, not the earlier implementation. A previous developer modified 35 files across Apple native, shared Swift, Go, browser, docs and regression source. No tests/builds were run for that revision. Preserve these existing changes:

- `AcademicsView.swift`: `PostponeView`, `ReminderSnoozeView`, `PostponeTimeFields` share modes and independent drafts; numeric amount/unit, relative/absolute, quick choices and anchor; completion/deletion, error and stale guards. `Progress.swift`: `postponedDate`, `scheduledInterval`, `overlaps`; calendar/study use common ranges. Native postpone shows individual intersection details and existing/new extension overlap. Browser has equivalent postpone/overlap UI and recalculates at save.
- `Record.swift`: `canConvertInPlace`, `convertedDraft`, optional revision-pinned `conversionIntent` and `studyTimeZone`. `AcademicsView.RecordConversionView`, `RecordEditor`, web `conversionDialog` support safe same-ID conversion for eligible synced manual records and separate unapproved copy for protected records. `sync.go` validates conversion, strips intent from canonical records but retains receipt fingerprint, preserves stale conflict versions, requires server choice before retrying stale cross-kind conversion. Task-only fields explicitly cleared. No provider type conversion.
- Existing notification routing, independent `reminderSnoozedUntil`, saved original reminder alarm baseline/issue/review, pinned Keep Apple/Keep DayOS/cancel, managed-copy link version and fallback already exist. Do not roll these back. Calendar reconciliation exists for supported fields; event alarm synchronization is not implemented.
- `ProjectDetailView.WorkloadRowEditor` and web row editor expose exact partial credit, section/title/classification, counts, durations and allowance. `ProjectPlan.swift`, `ProjectStudy.swift`, `project-planning.js`, Go `project_plan.go` retain course vs independent workload, reviewed merge, history, milestones and project-completion distinction. Go validates changed/reopened/restored study bookings, timezone and capacity, conflicts; not atomic multi-booking. Legacy no-zone clients remain a limitation.
- `AppStore`, `SyncState`, `TaskReminders`, `sync.go`, `main.go`, `purge.go` preserve durable outbox, receipt/revision, explicit clears vs omission, original/copy metadata and history. Browser offline replay remains. Existing regression source is not proof of acceptance.

## Phase 1 — Native postponement and notifications

Primary: `frontend/Sources/Features/{AcademicsView,RootView,TodayView,RecordList,RecordEditor,PlannerCalendar,CalendarTimeline,AdaptiveActions}.swift`, `frontend/Sources/Data/{AppStore,TaskReminders}.swift`, `frontend/Core/Sources/DayCore/{Progress,Record,SyncState,NativeNavigation}.swift`.

Complete source review and remaining route/presentation gaps. One visible mode selector: Remind me later (default for task/reminder and notification), Reschedule work (explicit work entry), Extend current session (only active valid timed interval; recheck at save). Events move timed elapsed duration or all-day exclusive civil span; no accidental task snooze. Keep per-mode drafts. Relative/absolute selector, editable integer minutes/hours/days up to 365 days equivalent, 15m/30m/1h/2h/4h/tomorrow/3d/custom. Relative move/snooze anchors when edited, not silently shifted at save; extension anchored at original end. Minutes/hours elapsed; days calendar arithmetic at local wall clock, DST adjusted time visible. Show actual time and exact proposed interval, duration, unchanged deadline or warning. Unscheduled task uses visible estimate/60m. Snooze only changes reminder field, clear restores effective next reminder and does not move work/deadline. Past saved snooze stays effective for overdue checks. Validate future, finite bounds, date arithmetic, active session and full stale base, no silent mode change. Preserve cancel, green Mark complete, confirmed deletion, inline errors and durable success-only dismissal. Accessible native keyboard and Dynamic Type without requiring Mac execution.

Audit all notification and Home/task/calendar/academics entry points. Body tap => task action menu (complete/postpone/delete/cancel), explicit Postpone => reminder mode. Workspace/action/record/stamp dedup; reject stale/expired, deleted/purged, blocked/conflicted, pending deletion, completed or stale same-revision records. Defer dirty/modal/recovery routes. Guard event moves by kind, not reminder-only predicates. Reopening must not resurrect expired snooze. Refresh after durable edits, pulls, acknowledgments, provider changes, conversion, deletion, completion and recovery. No second scheduler; no lost async refresh. Local fallback when provider coverage uncertain.

## Phase 2 — Exact overlap, preview and confirmation

Primary: shared `Progress`, `CalendarLayout`, `DailyPlan`, `ProjectStudy`, `CalendarIdentity`, `CalendarImportPlanner`; native editor/calendar/drag; web `app.js`, `project-planning.js`; Go `project_plan.go`, `sync.go`.

Use the existing canonical interval helper per language across actual rendering, preview, drag and booking. Half-open intervals, timezone-aware times, valid all-day local exclusive civil end (busy by default), start-only task estimate/60m, no invented invalid explicit ends or due-only work. Exclude self ID, deleted/purged, completed task, nonblocking/inactive templates; include other profiles. Preserve genuinely distinct identical-title/time records. Collapse projections ONLY with proven provider identity; review `CalendarImport`/`AppleCalendarExport`/`AppleReminderBridge` identity boundaries, not title/time. Never delete to dedup. Remaining gap: proven alias dedup and all native/editor/drag/web confirmation parity. Use exact same candidate for preview/conflicts/save. Show individual sorted intersections, title/kind/date/time or all-day/profile/short ID/source, old vs newly introduced extension conflict. Repaint on selection and incoming records; require re-confirm if snapshot changes at save. Snooze-only does not show moved-work warning. Ordinary intentional overlaps allowed only after explicit current confirmation; study bookings reject/regenerate.

Regression source: Exercise A 13:45–14:15, B 15–16; 30m move 13:30 => A, 15:00 => B, tomorrow => none unless actual tomorrow busy; 14:15 does not conflict A; 13–13:30 extend 30m => A, further through B => both. Add adjacency, DST, all-day/midnight, missing/invalid range, cross-profile, completed/deleted/purged, same title distinct vs proven alias, incoming change, matching preview/save and duration fixtures. Do not execute.

## Phase 3 — Safe task/event conversion and ordinary creation

Primary: `Record.swift`, `SyncState`, `AppStore`, `RecordEditor`, `AcademicsView.RecordConversionView`, `ConflictView`, `TaskReminders`, `sync.go`, `main.go`, web editors. Preserve explicit `conversionIntent` revision pin and existing identity restrictions. Type is `kind`, not `appleTarget`. Prominent conversion from editor/postpone, explicit reviewed draft, mapped/lost fields and provider consequences, cancellation no mutation, switching back restores draft. Improve reversible pre-save input and where safely supported versioned provenance for lost task metadata without putting task-only fields on events. Preserve same ID/created/title/body/profile/project/provenance for eligible manual records. Task => valid interval or visibly chosen future start/estimate, no hidden date-only due conversion; clear task-only priority/deadline/estimate/snooze/alarm fields explicitly. Event => scheduled timed work or unscheduled, suggested estimate, optional explicit date-only deadline and independent alert; all-day requires explicit mapping, never midnight by accident. Remove incompatible event flags. No automatic alert/publication.

Protected completed/history, recurrence, generated/imported, original/linked provider, study and milestone records cannot convert in place if identity/history cannot be proven safe. Offer separate unlinked record, preserve originals and link/history, no auto-delete or republish. Block stale/recovery/purged/conflicted/pending removal. For unsynced records choose safe supported path; do not invent bypass. Server must reject unpinned/tampered kind changes, validate post-merge final kind and explicit clear vs omission, preserve attempted IDs/receipts/conflicts, revalidate resolution; stale local cross-kind choice remains blocked unless safely revalidated. Never reset provider links to evade guard. No destructive migrations. Ordinary native/web creation must expose independent reminder time separate from date-only deadline, title-first simple fields, More for details/priority/estimate/work, contextual create and project/subject; event start/end/all-day; project title/profile/target/workload. Defaults only truly new manual blank records with known unique writable authorized Apple destination; web explicit approval. Preserve original/import/AI/recurrence/study policy and dirty edits. Keep current tabs, Home Active projects and general create menu.

## Phase 4 — Apple provider saved alarms and calendar

Primary `AppleReminderBridge`, `AppleCalendarExport`, `CalendarImport`, `AppleReconciliation`, `ReminderLink`, `ReminderDue`, `CalendarIdentity`, `CalendarImportPlanner`, `Record`, `SyncState`, `AppStore`, `TaskReminders`, `BackgroundSync`, `ConflictView`, `SettingsView`, web review, Go omission/purge, `docs/API.md`, `docs/INTEGRATIONS.md`.

Preserve existing original saved-alarm baseline/issue/review, content fingerprint and pinned choices. Verify statically that zero/single absolute persisted alarms reconcile independently of content, minute precision, clear/equal/divergence/completion/reopen/permission/list/normalization; only authorized original writer with full access, writable nonrecurring original. Revalidate pinned choice against observed state immediately before write, acknowledge only after exact provider result; keep unresolved review on failure. Native/web controls visible offline and explain pending writer. No unknown or ambiguous alarm overwrite.

**Remaining managed-copy gap:** absent alarm with scheduled due alert may be removal or legacy/provider behavior. Distinguish explicit no alert from clearing snooze and restoring normal due alert. If feasible introduce narrowly scoped optional policy with omission-safe legacy default, validate across Swift/Go/JS and local scheduler, preserve backward-compatible versioned managed link, pinned Keep Apple removal / Restore DayOS alert only when observed state proves it. If not safely representable, preserve provider intact, give actionable review/manual guidance. No blind re-add/remove. Calendar event alarms stay in Apple unless a safe separate event-specific optional policy and baseline can be implemented without task-only fields, auto-writes or altering unknown sets. Document limitation. Audit Calendar supported original/copy edits, all-day exclusive end, timezone, ownership, import/export loop, recurrence/future scope, confirmed deletion, missing/permission/link changes; never recreate missing original. No provider calls on this host. Original/copy state, single authorized writer, history and deletion acknowledgements remain protected.

External limit: transient OS notification Snooze is not established as saved EventKit alarm; no private API or promise of sync. Relative/location/multiple/recurring/read-only/ambiguous alarm sets untouched unless exact semantics supported. Uncertain/pending/offline coverage retains local fallback; possible earlier/duplicate native alert. Do not suppress merely because link exists. Event-specific alarm policy is optional only if demonstrably safe; honest user-facing fallback is acceptable.

## Phase 5 — Project workload, CCNA, import and study booking

Primary `ProjectPlan.swift`, `ProjectStudy.swift`, `ProjectDetailView`, `RecordEditor`, `TodayView`, `ProgressDashboard`, web `project-planning.js`, Go `project_plan.go`/`sync.go`/`purge.go`. Existing exact-credit editor is implemented in source; review stale base, explicit estimated vs exact mode, numeric input, row identity, bounds and invalidation on count/minute changes. Exact credit 0..minutes, zero completed => 0, full => full minutes; never infer ratio over known exact. Legacy 5/6-column and extended lossless TSV; course default, independent 1x/no inherited allowance; course playback speed only video minutes. Override omitted/-1 inherits, zero disables, positive replaces; section allowance once per unfinished inherited section, no double count. Keep course item/runtime progress separate from workload-weighted progress, actual time, earned credit, daily/weekly requirements, capacity/forecast/shortfall/historical pace; no invented exam success. Explicit project complete distinct from course complete; active incomplete projects/milestones visible, milestone source `DayOS milestone`, stable project link, protect active history, only approved study blocks/explicit tasks globally visible.

CCNA fixture `docs/examples/ccna-course.tsv` must remain byte-identical: 40 sections, 47 rows, 334 items, 22 complete, 2574 listed minutes, 116 credited, 2458 remaining, next Lesson 23 (10m), Section 40's 7m provisional. 1x + 30m per 37 unfinished sections = 3568m/59h28m. Eight weeks/five days illustrative, no invented dates/scores/runtimes. Independent rows not in course denominator.

**Remaining import gap:** replace count-only feedback with side-by-side unmatched/ambiguous/conflicting rows/totals/credit and explicit Keep existing / Accept reviewed incoming / cancel. Merge by default, preserve exact progress, history, independent work and metadata. Aggregate refinement only when totals/credit reconcile or explicitly resolved; no duplicate or inferred lessons; idempotent re-import, destructive replacement explicit review, stale full-base rejection. Raw TSV advanced only.

**Remaining booking gap:** align Swift/JS allocator and Go authoritative validation; IANA zone + civil day, no arbitrary server timezone for legacy labels. Handle DST 23/25h, travel, midnight, all-day busy, other profiles, valid start-only fallback, exact minutes, due label, deadline/mask, daily capacity, clipping reservations per day, elapsed vs future/earned credit. Reject overlaps and stale changed/reopened/restored bookings, including resolution, no save anyway. Go validates not forecast; do not fake capacity if unknown. Prefer atomic batch with transaction/receipts if existing architecture can safely support; otherwise precise partial success UI, preserved attempted IDs, rejected drafts, no silent retry/rollback/duplication. Legacy no-zone ambiguity conservatively document. Never remove approved study linkage or completed history by edits/conversion.

## Phase 6 — Web and Go cross-layer completion

Review browser `backend/web/{app.js,project-planning.js,index.html,style.css,recurrence.js}`, Go `main.go`, `sync.go`, `project_plan.go`, `purge.go`, `db.go`, native `APIClient`, `LocalCache`, `SyncState`. Keep current web embedded/offline architecture. Finish parity for mode/time/overlap disclosure (including incoming sync while dialog open), conversion, independent reminder time, exact rows, reviewed import, booking results, alarm reviews. Preserve dirty drafts, current-record comparisons and durable outbox; stable mutation IDs, immutable attempted payloads and atomic record+receipt, revision/history checkpoint, blocked/purged/recovery protections, conflict versions, explicit provider approval, no remote Apple writes. Validate optional fields and kind-specific state after omission merging; omitted legacy fields preserve, explicit clears clear, unknown nested legacy row edits merged only unambiguous or rejected with actionable reason. Receipt replay must distinguish intentional clears/conversion and old encodings safely. No weakened security or false acknowledgments. Keep API envelope and existing database intact unless a necessary narrowly scoped migration is explicitly documented. Protect milestone history and minimal tombstones. Review all source paths for remaining concrete integrity errors; update API/integration docs as needed.

## Phase 7 — Final frozen Linux compatibility review

Read only after backend finalized. Previous static audit found: `src/model.rs` flattens unknown top-level fields (snooze/alarm/timezone) but date-prefix filtering and reminder display lag; typed `src/project_plan.rs` loses nested `workKind`, `studyAllowance`, `rowSchema` and extended TSV, so metrics may be wrong. Go restores omitted metadata for unique legacy identities; ambiguous edits must fail, not silently drop data. `src/api.rs` FIFO `write(...)?` returns on rejected head; later queued edits cannot drain, generic HTTP error lacks server reason, no granular retry/drop recovery. Do not fake receipt to bypass. `src/main.rs` stale cross-kind conflict still offers local choice refused by Go; server choice works in principle, no alarm review. `src/project_ui.rs` old reservation/no-zone booking may be rejected; partial server success may leave stale UI. Recovery/purge constraints, source provenance, GTK assets, TLS and journal retained. Review whole tree and final wire contract, resolve safe compatibility issues through shared/backend only, report remaining Linux changes required, never claim runtime compatibility. Confirm byte-identical frozen subtree to this input.

## Phase 8 — Regression source and final response (no execution)

Author focused regression source in existing `frontend/Core/Tests/DayCoreTests` (Planner, CalendarDailyPlan, NativeNavigation, Sync, Recovery, ReminderDue/Link, AppleReconciliation, CalendarImportPlanner, Recurrence, ProjectPlan), Go `*_test.go`, web `tests/*_web_test.cjs`, and relevant Maestro fixtures. No Linux changes or test wrapper modifications to bypass checks. Owner will later run platform-specific checks and synthetic provider/device acceptance: native iOS/iPad/Mac presentation, notification cold launch/dirty state, offline/recovery/replay and stale conflicts, exact overlap fixtures, DST, conversion restrictions, original/copy alarms and permission/deletion, Calendar timed/all-day/recurrence, CCNA metrics/merge/booking, browser parity, Go SQLite/receipts and legacy Linux integration. None of these may be run by Claude in this session.

At delivery update this file with requirement-by-requirement actual implementation status and precise file/function references, source defects still outstanding, unsupported APIs, unverified acceptance, design decisions and owner steps. **Give ChatGPT (the previous developer) a complete modified-file list in your final reply** so the owner can paste it back: one line per added/modified/deleted/renamed path, what changed and why; include new regression source, documentation and any intentional no-change review files separately. Also include the list in this handoff. State explicitly zero tests/builds/executions and no Linux changes, if true. Deliver source, not just a report; do not claim all requirements finished if they are not. Do not begin deployment or additional work after delivery.

## Packaging baseline note

Historical note: these Linux files received temporary branding substitutions before Claude’s session. Those substitutions have now been reversed; all 30 Linux files match the pre-branding DayOS archive. Do not change them further:

- `frontend/linux/Cargo.toml`
- `frontend/linux/README.md`
- `frontend/linux/assets/luna.css`
- `frontend/linux/install-user.sh`
- `frontend/linux/src/api.rs`
- `frontend/linux/src/main.rs`
- `frontend/linux/src/model.rs`
- `frontend/linux/src/project_ui.rs`
- `frontend/linux/src/theme.rs`
- `frontend/linux/tests/check_assets.py`

No application tests, builds or execution were performed to create this package. The original branding has now been restored by textual/path-level reversal, not a verified migration.


## Session status — 2026-12-04 (source edits only)

**Claude reported zero tests, builds, compilation, syntax checks, installs, executions or deployments in its session. `frontend/linux/` was not changed by Claude (all 30 files matched its branded baseline); all 30 have since been restored to their original DayOS bytes. `docs/examples/ccna-course.tsv` is unchanged (sha256 `ddfd7e409048e7b95da97b605ef9c30b3043409d8b80c1c8057da9f6bb504cb4`).** Everything below is implemented in source and verified only by reading. Nothing counts as accepted until the owner checklist passes.

Scope: the first pass stopped before sync conflicts and Apple EventKit reconciliation. The owner then asked for both, and for the deferred items. All were done in later rounds. A read-only accuracy review found no must-fix issues. One should-fix (a dead Move button in `RecordList`) was removed, and one test caveat is noted in the checklist. Claude also reviewed the date and time math by reading; see "Task start-change rule" and "Math review".

### Requirement status

| Phase | Requirement | Status | Where |
|---|---|---|---|
| 1 | Completion entry points use the guarded toggle | Implemented | `PlannerCalendar.daySection`, `TodayView` Next tasks, `ProjectDetailView.completeMilestone` → `AppStore.toggleReminderCompletion` |
| 1 | Event Move: events only, opens `PostponeView` in move mode titled "Move". Timed events keep their duration, all-day events keep their civil span, overlap confirmation applies, stale edits are refused, no snooze is created | Implemented | `PlannerCalendar.daySection` and `TodayView` "Calendar today" set `postponeID`; `RootView.drainNotificationRequest` (`canEditCurrent`, kind event); `AcademicsView` `.navigationTitle` |
| 1 | Notification menu, dedup, stale/dirty/modal deferral | Pre-existing, reviewed, no change | `RootView`, `TaskReminders` |
| 2 | Shared overlap detail helper | Implemented | `Progress.swift` `PlannerDates.OverlapDetail`, `overlapDetails` |
| 2 | Native editor and conversion overlap rows, explicit confirm, re-confirm if the list changes | Implemented | `RecordEditor.save(approved:)`; `AcademicsView.RecordConversionView`, `OverlapDetailList` |
| 2 | Web overlap wording parity | Implemented; web recomputes at submit | `project-planning.js` `overlapLine`; `app.js` task, event, conversion and snooze dialogs |
| 2 | Drag-to-move save and overlap confirmation. The stale check used to compare against the moved draft, so a drag could never save | Fixed | `RecordEditor.init(store:draft:original:onSave:)`; `RootView` `editingBase`; `CalendarTimeline.move`, `dragged(_:by:)`; `PlannerCalendar.move` |
| 2 | Proven-alias dedup | Documented only. DayOS copies are already filtered on import, and the same event in two calendars stays separate on purpose; no provider identity proves the two are one item | `docs/INTEGRATIONS.md` |
| 3 | Independent "Remind me at" time on task create/edit, separate from the date-only deadline. Reuses `reminderSnoozedUntil` (no new wire field). Written only if changed; a past saved time is left untouched; a new time must be in the future | Implemented | `RecordEditor` `remindOn`/`remindAt`/`remindInitial`; `app.js` `reminderField`, taskDialog `remind` |
| 3 | Task start-change rule: a new start keeps the current positive duration (for example 1.5 h), otherwise 30 min. Elapsed time, so midnight and DST carry correctly. Turning on "Schedule work" for an unscheduled task defaults to 30 min; a start-only saved task falls back to `scheduledInterval` (estimate or 60 min) | Implemented | `Progress.swift` `PlannerDates.endAfterMovingStart`; `RecordEditor` Start `DatePicker` binding, Schedule toggle, `onAppear`; `app.js` `movedEnd`, taskDialog `start.onchange` (postpone mode replaces this handler) |
| 3 | Conversion and creation | Pre-existing, no change | — |
| 4 | Original alarm: zero/single absolute alarm, minute precision, pinned choice revalidated. The item is re-read (`item.refresh()`) before the write and before acknowledging; the review stays open on failure | Implemented and reviewed | `AppleReminderBridge` original-alarm reconcile; `OriginalReminderAlarm` |
| 4 | Managed copy with no alarm but a scheduled due alert: never interpreted. The user is told to restore or remove it in Reminders | Implemented (message only) | `AppleReminderBridge`, `shortcut:` comment |
| 4 | Event alarms stay in Apple | Documented limitation | `docs/INTEGRATIONS.md` |
| 4 | All-day events reported with a midnight end or a 23:59:59 end map to the exclusive next civil day | Implemented | `CalendarImportPlanner.allDayKeys`; `CalendarImport.snapshot`; `AppleCalendarExport` `fingerprint` (civil path), `importedCopy`, `previewCopy` |
| 5 | Reviewed course import, native and web | Implemented | `ProjectStudy.swift` `ProjectCourseMergeRow`, `ProjectCourseMerge.rows`; `RecordEditor` `CourseMergeReview`; `project-planning.js` `reviewMerge` |
| 5 | Booking alignment Swift/JS/Go | Aligned; Go cap raised to 25 h | see Booking alignment |
| 5 | Per-block booking results (owner chose this over an atomic batch) | Implemented | `ProjectDetailView` `bookedIDs`, `bookingResults`; `project-planning.js` `bookedIDs`, `renderBooking` "Booking results", Refresh/Clear results |
| 6 | Server error reason shown to the user and kept in Recovery | Implemented | `APIClient` `DayOSHTTPError.reason(from:)`; `Recovery.swift` `RecoveryItem.serverReason`, `quarantine(_:rejection:reason:)`; `RecoveryView`; `app.js` `api()` `error.reason`, `sendPending` |
| 6 | Conflict resolve: a 400/409 shows "Resolution not saved" and refreshes; web shows "The server version changed" | Implemented | `AppStore.resolve` → `sync()`; `app.js` conflicts action |
| 6 | Server rejects stale cross-kind local choice, revalidates study booking on resolve, rejects resolve after purge | Pre-existing in Go; tests added | `backend/main_test.go` |
| 7 | Linux read-only audit | Done; see below | — |
| 8 | Regression source | Written, not run | see file list |

Design decision: "Accept reviewed incoming" applies the merge result. Conflicting rows keep existing values and are never force-overwritten.

### Booking alignment

`ProjectStudyScheduler.slots` (Swift), `projectStudySlots` (JS) and Go `validateStudyBooking` agree on: IANA zone plus civil day, half-open intervals, exact whole minutes, busy all-day events, other profiles counted, valid start-only fallback, clipping to the civil day, and rejecting overlaps and stale changed/reopened/restored bookings. Go capped a booking at 24 h, which rejects a full civil day when DST ends (25 h); it now allows 25 h (`backend/project_plan.go`). Gaps that remain: no atomic batch; legacy no-zone labels are clipped conservatively; Go has no test for an all-day date-label booking; Go validates, it does not check the forecast; `dailyReservations` differs cosmetically between Swift and JS.

### Math review (read only)

Checked: `endAfterMovingStart`/`movedEnd` (1.5 h across midnight, equal or reversed range gives 30 min, DST fall-back adds elapsed time); `postponedDate` (minutes/hours elapsed, days calendar); `scheduledInterval` (estimate or 60 min, invalid end rejected); `overlapDetails` (half-open, clipped); `allDayKeys`; Go 25 h cap; alarm minute flooring. One fix: in the web task editor, clearing the start used to forget the old start, so the next pick fell back to 30 min instead of keeping the duration (`app.js` taskDialog `start.onchange`). Not re-derived: `ReminderLink.apply` and the web drag-drop minute rounding (unchanged code). The math agent was stopped before it reported, and its work is not counted.

### Linux changes still required (frozen subtree; not made)

- Data-loss risk: `src/project_plan.rs` `WorkItem`/`ProjectPlan` drop `workKind`, `studyAllowance` and `rowSchema`. Go `preserveProjectSettings` restores them only when row identities are unique; otherwise it returns 400.
- Blocked sync: the `src/api.rs` outbox loop (`write(...)?`) stops at the first rejected edit and discards the server's reason (now sent as `{"error": string}`). `main.rs` `write_action` refuses while the outbox is non-empty, which also blocks conflict resolution and purge. A stale cross-kind conflict always offers "Keep incoming", which Go refuses (`errKindChange`). A partial batch booking does not say which item was rejected.
- Wrong display: day filtering uses a string prefix on UTC timestamps (`model::matches`); `reminderSnoozedUntil` (now also the "Remind me at" time) is ignored; the 8-column TSV is rejected; metrics include independent rows and ignore allowance; an unparseable explicit end is treated as busy; new study bookings send no `studyTimeZone`; all-day 23:59:59 ends are not normalized.
- No safe backend-only fix was found. Do not fake receipts or invent zones server-side.

### Modified files (vs this package's input)

Source:
- `backend/project_plan.go` — `validateStudyBooking` allows 25 h, so a full civil day when DST ends is accepted.
- `backend/web/app.js` — `overlapLine` wording in five dialogs; `api()` keeps the server reason (`error.reason`), `sendPending` stores it; conflict resolve notices and refresh; `reminderField` and the taskDialog "Remind me at" input; `movedEnd` plus the start `onchange` rule.
- `backend/web/project-planning.js` — `overlapLine`; merge `rows` and `reviewMerge` (Accept/Keep/Cancel, stale base); `bookedIDs`, `renderBooking` per-block "Booking results".
- `frontend/Core/Sources/DayCore/Progress.swift` — `OverlapDetail`, `overlapDetails`; `endAfterMovingStart`.
- `frontend/Core/Sources/DayCore/ProjectStudy.swift` — `ProjectCourseMergeRow`, `ProjectCourseMerge.rows`.
- `frontend/Core/Sources/DayCore/CalendarImportPlanner.swift` — `allDayKeys` for midnight and 23:59:59 all-day ends.
- `frontend/Core/Sources/DayCore/Recovery.swift` — optional `serverReason`; `quarantine(_:rejection:reason:)` sets it on the head item only.
- `frontend/Sources/Data/APIClient.swift` — `DayOSHTTPError.reason` and `reason(from:)`; reads at most 4096 bytes of an error body.
- `frontend/Sources/Data/AppStore.swift` — rejection reason passed to Recovery; `resolve` handles 400/409 and refreshes.
- `frontend/Sources/Integrations/AppleReminderBridge.swift` — `item.refresh()` before the alarm write and before verifying; managed-copy no-alarm message.
- `frontend/Sources/Integrations/CalendarImport.swift` — `snapshot` uses `allDayKeys`.
- `frontend/Sources/Integrations/AppleCalendarExport.swift` — `fingerprint` (civil path), `importedCopy`, `previewCopy` use `allDayKeys`.
- `frontend/Sources/Features/RecordEditor.swift` — `save(approved:)` overlap confirm; course merge review; `original:` parameter for the drag stale check; "Remind me at"; Start binding with `endAfterMovingStart`, Schedule toggle 30-min default, `onAppear` fallback.
- `frontend/Sources/Features/AcademicsView.swift` — `OverlapDetailList`; conversion overlaps; "Move" title for events.
- `frontend/Sources/Features/PlannerCalendar.swift` — guarded toggle; `move` closure; `step(_:)` rename; Move button.
- `frontend/Sources/Features/CalendarTimeline.swift` — `move: (Record, Record) -> Void`; `dragged(_:by:)`.
- `frontend/Sources/Features/RootView.swift` — `postponeID` drain for events; `editingBase` passed as `original:`.
- `frontend/Sources/Features/TodayView.swift` — guarded toggle; Move button on event rows.
- `frontend/Sources/Features/ProjectDetailView.swift` — guarded milestone toggle; per-block booking results.
- `frontend/Sources/Features/RecoveryView.swift` — shows "Server: <reason>".

Regression source (not run):
- `backend/project_plan_test.go` — `TestStudyBookingCivilDayDSTAndCapacity`.
- `backend/main_test.go` — `storedConflictResolved`; `TestResolveCrossKindLocalChoiceBlocked`, `TestResolveLocalChoiceRevalidatesStudyBooking`, `TestResolveAfterPurgeRejected`.
- `frontend/Core/Tests/DayCoreTests/PlannerTests.swift` — `overlapDetails` fixtures; `movingTaskStartKeepsDurationOrDefaultsToThirtyMinutes`.
- `frontend/Core/Tests/DayCoreTests/ProjectPlanTests.swift` — merge rows and idempotent re-import.
- `frontend/Core/Tests/DayCoreTests/AppleReconciliationTests.swift` — alarm divergence, minute precision, strict review parsing.
- `frontend/Core/Tests/DayCoreTests/ReminderLinkTests.swift` — absent managed alarm never interpreted; completion and snooze conflicts are independent.
- `frontend/Core/Tests/DayCoreTests/RecoveryTests.swift` — `serverReason` on head only; old items without it decode.
- `frontend/Core/Tests/DayCoreTests/CalendarImportPlannerTests.swift` — `allDayKeys` ends; distinct external IDs stay distinct.
- `tests/project_plan_web_test.cjs` — merge rows, `overlapLine`.
- `tests/calendar_move_web_test.cjs` — `reminderField`, `movedEnd`.

Documentation:
- `CLAUDE.md` — this status section.
- `docs/API.md` — error body and caps, "Remind me at" field, 25 h booking, non-atomic batch.
- `docs/INTEGRATIONS.md` — alarm refresh, managed-copy message, event alarms, all-day 23:59:59, alias finding.
- `docs/ARCHITECTURE.md` — drag path, event Move, start-change rule, per-block results, `serverReason`, resolve.
- `docs/CHECKS.md` — owner-run checks.
- `docs/IMPLEMENTATION_EVIDENCE.md` — pointer to this section; nothing executed.

Reviewed, no change: `RecordList.swift` (a temporary Move line was removed again; matches the input), `ConflictView.swift`, `AppleReconciliation.swift`, `ReminderLink.swift`, `backend/main.go`, `backend/sync.go`, `frontend/linux/**` (read-only audit).

### Deferred / outstanding

- Atomic multi-booking (owner chose per-block results).
- Versioned managed-copy alarm policy (explicit "no alert"); see the `shortcut:` comment in `AppleReminderBridge`.
- Calendar event alarm sync.
- Proven-alias dedup (documented only).
- The Linux client changes listed above.

### Mac verification needed (uncertain Swift, not compiled)

- `APIClient` Darwin path: the `bytes` loop that reads the error head.
- `ProjectDetailView`: `Color` ternary and `let` bindings inside `ForEach`.
- `RecoveryView` and `RootView`: trailing closure with `RecordEditor(store:draft:original:onSave:)`.
- `allDayKeys` named tuple return at the call sites.
- Whether `item.refresh()` discards unsaved EventKit changes (it is called before any change is made).
- `RecoveryTests` quarantine successor expectations.
- "Remind me at" minute rounding vs `OriginalReminderAlarm.value` flooring.
- `RecordEditor` custom Start `DatePicker` `Binding` together with the Schedule toggle `onChange`.
- `try` inside `#expect` in `movingTaskStartKeepsDurationOrDefaultsToThirtyMinutes`.
- tzdata present for the Go DST test (it skips otherwise).

### What Claude could not do in this session (owner must)

- **Run anything.** No Swift, Go or Node tests; no Xcode, XcodeGen or `swift build`; no `go build` or `go vet`; no syntax parse or lint. Every edit, and every regression test written this session, has only been read and has never been compiled or executed. Compile errors, typos in API names and wrong signatures are all possible until the owner builds.
- **Use a Mac or Apple device.** No iOS, iPadOS or macOS simulator or device. SwiftUI layout, Dynamic Type, VoiceOver, keyboard and sheet presentation are unverified.
- **Call EventKit or providers.** No Reminders or Calendar access and no permission prompts. The alarm write, re-read and acknowledge path (`EKObject.refresh()` before and after save), the managed-copy missing-alarm message, and all-day 23:59:59 import have been reviewed but never exercised against real Apple data.
- **Run the server or a browser.** No SQLite, receipts or transactions; no HTTP error bodies; no web UI. The web dialogs, the reason shown after a 400/409, the start-change end update, and the per-block booking results are unverified.
- **Check the time zone database.** The new DST booking test skips if tzdata is missing on the host, and every zoned booking would then fail validation.
- **Test notifications.** Cold launch, notification taps, a past reminder time firing immediately, and duplicate or early native alerts are all untested.
- **Touch Linux.** `frontend/linux/` is frozen. The required Linux changes are listed above, and the Linux client has not been tested against the new backend.
- **Deploy, sign, migrate, or connect to real data.** None of this was done.

### Owner verification checklist (none run by Claude)

1. `swift test` in `frontend/Core`: `PlannerTests` (overlapDetails, start-change), `ProjectPlanTests`, `AppleReconciliationTests`, `ReminderLinkTests`, `RecoveryTests`, `CalendarImportPlannerTests`. Confirm the `defer`-based outcome tagging in `mergeCourseSections`.
2. Build for iOS, iPadOS and macOS; fix anything in "Mac verification needed". Check overlap confirm and re-confirm, conversion overlap rows and `CourseMergeReview` with Dynamic Type and VoiceOver.
3. Task editor start change, native and web: a 1.5 h task moved to 23:00 ends at 00:30 the next day; an unscheduled task gets 30 min; across the DST change the elapsed length is kept; postpone mode is unaffected.
4. Drag an event and a task in the timeline: the save succeeds, overlap confirm appears, and a stale item is refused.
5. Event Move from the Calendar day list and Today: timed duration and all-day span kept, no snooze created.
6. "Remind me at": set, change, clear and past-time cases; the deadline and work stay unchanged; notifications fire at the chosen time.
7. Calendar day, Today and milestone Complete/Reopen: snooze cleared, notifications refreshed, blocked and pending records refused.
8. Apple original alarm: Keep Apple / Keep DayOS / cancel, a write failure keeps the review, re-read before acknowledging. Managed copy with no alarm shows the message and changes nothing.
9. Calendar all-day events ending at midnight and at 23:59:59 import as the same civil days; old fingerprints stay stable.
10. `node tests/project_plan_web_test.cjs` and `node tests/calendar_move_web_test.cjs`, plus the other web tests. In a browser, check overlap text, merge review, "Remind me at", booking results and server reasons.
11. `go test ./...` in `backend`. Caveat: `TestResolveAfterPurgeRejected` may hit `errPurgeBlocked` in its purge setup if a resolved conflict row or completion history blocks the purge. If so, fix the test setup; that does not mean resolve is wrong.
12. A 400/409 shows the server reason (at most 300 characters) in Recovery on native and web; resolve after a server change refreshes.
13. Study booking on the day DST ends (25 h) is accepted; per-block results show booked, rejected and pending blocks.
14. CCNA fixture metrics still match Phase 5's numbers; re-import is idempotent.
15. Legacy Linux client against the new backend, per the Linux list above.


## Naming restoration — December 5, 2026

The owner supplied the complete post-Claude 7z archive. This delivery reverses the temporary brand without replacing the newer implementation with an old source tree. All non-document production files from the earlier temporary branding were confirmed to reverse exactly to their original DayOS versions before applying the same mapping to the newer tree. Linux is byte-identical to the pre-branding DayOS archive; CCNA data is unchanged. Claude’s source edits and outstanding-work notes are retained. No tests, builds, syntax checks or application execution were performed during restoration. Deployment documentation retains non-production placeholders. Local Claude settings are excluded from the source package.
