# DayOS — implementation evidence and historical notes

Reference only; NOT a second handoff or an authorization to execute commands. These reports describe the preceding source revision, before the temporary namespace rebrand. All historic completion claims and file-byte assertions refer to that earlier revision, not the current package. Earlier requests, filenames and operational directions are superseded by `CLAUDE.md`. Source code is authoritative.


---

# DayOS full-stack completion report — December 4, 2026

**Partial source implementation, not a release or verified completion.** The most recent follow-up archive was identified by the required handoff marker and `Record.swift` containing `appleAlarmReview`; both separately uploaded assignment documents are byte-identical. The separately uploaded older handoff/change report was used as historical context; the archive's follow-up sections supersede their older manual-only original-alarm limitation. The original cumulative-comparison archive and the specific earlier postpone screenshot were not supplied. The input archive has not been overwritten. The requested final filename does not imply full acceptance.

No application tests, compilation, source parser, Xcode/XcodeGen, Cargo, browser execution, dependency installation, account/server access, deployment, commits or pushes were performed. All new code requires owner review and verification. This is an incremental implementation, not a comprehensive completion of every assignment item.

| Requirement / assignment section | Implemented behavior | Exact source locations | Source status | Verification | Remaining work / safe fallback |
|---|---|---|---|---|---|
| 0 baseline, precedence, source restrictions | Verified follow-up markers, matching assignment copies; isolated extracted tree, historical files retained | root handoffs; assignment included | Implemented for baseline/restrictions | archive/source inspection only | Full exhaustive audit of every referenced source/release document not completed; original comparison ZIP absent |
| 1.1 native postpone | Shared mode picker, separate per-mode drafts, editable amount/unit, relative/absolute, 15/30m, 1/2/4h, tomorrow/3d, captured anchor, explicit clear, active extension checks, summary, deadline warning, green completion, confirmed deletion, inline errors | `AcademicsView.swift`: `PostponeView`, `ReminderSnoozeView`, `PostponeTimeFields`; `Progress.swift`: `postponedDate` | Partial | Not run | Narrow iPhone/iPad/Mac accessibility/presentation, exact fractional-second round-trip, DST nonexistent/ambiguous local-time UX and selected-state/clear behavior need device verification; not all event move routes use this sheet. Existing all-day event move controls remain elsewhere. |
| 1.2 notification routing/action/state (original A1–A3) | Preserved RootView route/stamp logic; wrapper defaults reminder mode; stale full-record/workspace checks; pending conversion guarded; refresh on kind changes | `AcademicsView`, `AppStore.persistEdits`, existing `TaskReminders`, `RootView`, `SyncState` | Partial | Not run | Dirty-draft/cold-launch modal behavior, all routes, recovery and provider refresh interleaving not exhaustively audited; notifications may duplicate while provider uncertain. |
| 2 overlap normalization | Half-open actual proposed range, all-day exclusive dates, missing task end uses estimate/60m, rejects invalid explicit ends, current workspace, self/completed/deleted/purged exclusions, sorted by intersection and ID; shared native timeline/study and web allocator | `Progress.scheduledInterval/overlaps`, `CalendarLayout.blocks`, `ProjectStudyScheduler.slots`, `project-planning.js:scheduledRange/proposedOverlaps`, `app.js:onDay`, `taskDialog`, `eventDialog` | Partial | Regression source added, not run | Proven Apple identity alias collapse not implemented; no inference from same title/time. Nonblocking/templates classification and every calendar renderer/drag path not exhaustively reconciled. Legacy invalid/missing event ranges no longer render as fabricated 30m blocks; owner verify intended history behavior. |
| 2 proposed preview + confirmation | Native postpone details include source/profile/short ID, exact intersection and existing/new extension overlap; confirm against freshly computed list and candidate. Browser postpone displays current proposal and recomputes at save. Ordinary event/task browser saves warn; conversion review lists conflicts. | `AcademicsView.PostponeView`, `RecordConversionView`; `app.js:reminderSnoozeDialog`, `taskDialog`, `eventDialog`, `conversionDialog` | Partial | Not run | Browser remote changes while dialog is idle do not necessarily repaint until input/save; native editor/drag and browser ordinary editor live disclosure/confirmation not fully implemented. Conversion confirmation may need a stricter pinned overlap snapshot. No alias dedup proof. |
| 3.1 task/event conversion | Same-ID explicit conversion for ordinary synced manual/Web, preserving title/body/profile/project/created/source, task-only metadata cleared; reverse optional date-only deadline/scheduled work; protected records only separate unapproved copy, no original deletion. Native and browser review forms. | `Record.canConvertInPlace/convertedDraft`, `AcademicsView.RecordConversionView`, `RecordEditor`, `app.js:conversionDialog` | Partial | Swift/Go regression source, not run | No retained versioned archive of lost task fields, no general reversible pre-save type switch in the original editor, no direct unsynced in-place conversion; old completion history after reopening not provable from current record alone. Conversion uses saved record, not unsaved editor edits (warned). Cross-kind provider transitions deliberately not performed. |
| 3.2 backend conversion/sync | `conversionIntent` v1 revision pin; Go checks eligibility/identity, explicit snooze clear, valid dates and children; receipt fingerprint preserves intent, canonical record strips it; stale cross-kind conflicts preserved but local choice refused; native/web indicate server choice first. | `backend/sync.go:validRecord,convertibleRecord,validateConversion,saveRecord,mutate,resolve`; `main.go`; `ConflictView`; `AppStore` | Partial | Not run | Offline outbox/recovery/purge and legacy receipt paths need end-to-end checks. Server conflict policy conservative: keep server then reopen. No new DB migration. Cannot certify old clients handling all type changes. |
| 4 original Apple saved alarms (original B) | Existing versioned baseline and pinned Keep Apple/DayOS/Cancellation preserved; no rewrite | existing `AppleReminderBridge`, `AppleReconciliation`, `ReminderLink`, `ConflictView`, `app.js`, `sync.go` | Existing source retained, partial | Not run | Provider permission/list, normalization, saved alarm clear/divergence, writer acknowledgment and fallback not independently revalidated in full. |
| 4 managed-copy alarm removal | Existing ambiguity review retained; settings explicitly identifies limitation | `SettingsView`, existing `AppleReminderBridge` | Blocked / not implemented | Not run | No explicit independent no-alert policy or pinned Keep Apple removal / Restore DayOS choice; cannot conflate removal with snooze clear. Leave unknown alarms intact. |
| 4 event alarms & Calendar bridge | Existing calendar reconciliation unchanged; explicit event alarm limitation documented | `SettingsView`, `docs/INTEGRATIONS.md`, existing `AppleCalendarExport/CalendarImport` | Partial | Not run | Event alarm sets remain in Apple; no event-specific alarm baseline, no automatic alarm writes. Comprehensive calendar provider identity, recurrence, deletion and duplicate audit not completed. |
| 5.1 simplified creation (original A4) | Existing create routes, title-first forms, Apple policy retained; native event displays retained linked project; new conversion and postponement controls | `RecordEditor`, existing `RootView`, web editors | Partial | Not run | Dedicated independent reminder-time input in ordinary creation/editor and complete parity not finished; no broad redesign. |
| 5.2 exact-credit editor | New native sheet and browser row disclosure for title/section/classification/count/completed/listed minutes/exact credit/allowance; preserve full current base, existing validation/history, explicit estimation switch | `ProjectDetailView.WorkloadRowEditor`, `project-planning.js` row editor | Implemented in source; partial acceptance | Not run | Native numeric keyboard and UI confirmation details, browser stale draft/discard behavior and exact legacy merge require testing. Existing quick controls remain. |
| 5.3 CCNA / metrics (original C) | Existing course vs independent formulas, per-row allowance, course/workload split, history, milestone links, project completion retained. CCNA unchanged. | existing `ProjectPlan.swift`, `ProjectStudy.swift`, `project-planning.js`, `docs/examples/ccna-course.tsv` | Existing source retained; partial | Byte comparison only | No independent recalculation/forecast verification or new fabricated exam data. Owner fixture expected: 334/22, 2,574 base, 116 credited, 2,458 left, 3,568 with allowance. |
| 5.4 import/progress | Existing safe merge/advanced TSV retained | `ProjectStudy.mergeCourseSections`, `RecordEditor`, web merge | Partial | Not run | Explicit per-row side-by-side unmatched/ambiguous/conflict resolution UI and import idempotency acceptance unfinished. |
| 5.5 study booking timezone/capacity | New native/browser booking zone, server checks actual civil day and exclusive end, whole minutes, clips same-project reservations, checks changed/reopened/restored study bookings and local conflict resolution, protects source/project/kind, invalid explicit intervals not fabricated. | `Record.studyTimeZone`, `ProjectStudyScheduler.task`, `project-planning.js`, `project_plan.go:validateStudyBooking`, `sync.go:saveRecord` | Partial | Not run | Legacy no-zone labels remain unverifiable; booking timezone across travel, all-day timestamps and DST edge cases need verification. Server does not derive target-based capacity when explicit capacity absent; no atomic batch or precise partial success UX implemented. Locally queued individual records can partially succeed; preserve existing receipts and rejected draft. |
| 6.1 browser parity | New shared postpone and conversion dialogs, exact row editing, overlap and study zone | `backend/web/app.js`, `project-planning.js` | Partial | Not run | Event move modes, remote refresh of overlap disclosure, complete keyboard/accessibility, independent creation reminder, dirty dialog navigation and batch status remain. Existing offline outbox, OCR and CSP retained. |
| 6.2 Go wire/data integrity | Explicit conversion and study fields, safe legacy omissions, kind protection, merged record vs workload errors separated, final validation, conflict handling and existing receipt/tombstone machinery | `sync.go`, `main.go`, `project_plan.go`; unchanged `db.go/purge.go` | Partial | Not run | No complete audit of all restore/export/provider-import paths; stricter kind/booking rules may expose legacy edge cases. No atomic batch protocol or new per-item rejection mechanism. |
| 7 Linux read-only gate | Per-file source findings and byte comparison, no changes | `CLAUDE.md` | Partial audit / source freeze implemented | Byte comparison, no runtime | Concrete FIFO rejection blocker, nested metadata/metrics, old alarm/timezone UI, cross-kind conflict choice. See audit; full comprehensive source/runtime interoperability not established. |
| 8 regression/acceptance | Added focused Swift overlap/DST/conversion, Go explicit conversion/receipt/stale conflict, JS overlap cases | `PlannerTests.swift`, `project_plan_test.go`, `project_plan_web_test.cjs` | Partial | Authored only | Remaining specified test fixtures, UI flows and comprehensive provider/batch/legacy cases not authored; all existing and new test executions are owner work. |
| 9–10 deliverables | Complete tree, patch against follow-up, updated reports and contract docs | root files + ZIP/patch | Implemented for packaging | Read-only byte/diff comparison | Cumulative patch against original absent because original archive unavailable; no claim that all source requirements are complete. |

## Decisions not explicitly specified

- Chose narrow one-shot record intent rather than new endpoint/schema; reject stale local cross-kind resolution, require fresh review. Restrict in-place conversion to known manual/Web records with no provider/recurrence/child/completed metadata. Protected copies retain original and project association, do not inherit provider identity, recurrence or approval. No conversion data archive; loss is explicitly disclosed.
- Positive relative amount bound 365 calendar days or equivalent elapsed hours/minutes. Calendar days use current local timezone; DST normalization is shown as selected timestamp, no promise that nonexistent wall time is preserved. Preserve exact existing duration as Date/JS arithmetic to available precision; timestamp serialization needs verification.
- Start-only task estimate fallback is 60 minutes when missing/invalid; all-day valid events block study. Do not deduplicate by title. Invalid explicitly ended intervals are omitted rather than invented.
- New booking timezone is per-record and immutable once set; legacy labels intentionally preserved, no arbitrary server timezone assumption. Changed study moves that cannot preserve approved day/conflict constraints are refused; regenerate rather than bypass.
- No provider API extension or unsafe alarm inference, no Linux workaround via false success. No automatic batch rollback.

## External API limits vs unfinished implementation

External: Apple's transient notification Snooze is not established as a persisted EventKit alarm; unsupported/relative/location/multiple/recurring/read-only alarms and unknown provider state must remain untouched. Provider normalization, link movement and actual notification delivery need synthetic authorized device checks. Possible duplicate or earlier alerts during uncertain/offline coverage. Event alarm sync and explicit managed-copy no-alert/removal review are unfinished source work, not claimed to be universally impossible.

## Owner-run verification (not performed)

1. Review patch and these limitations first. Use only a synthetic workspace and supported Go 1.27.4+ / SQLite/cgo, Apple OS 26 Xcode/XcodeGen and Node tooling described in DEV.md; do not deploy until reviewed. Build native targets and Go, then execute the existing `./test` / `./all_test` wrappers or focused Swift DayCore, Go, JS tests per docs/CHECKS.md. Review the new test source before executing.
2. Exercise mode/units, elapsed vs civil days around DST, all-day exclusive spans, adjacency, same-title separate records, start-only and invalid intervals, other profiles, incoming sync and precise preview/save. Verify all entry routes on iPhone, iPad, macOS, browser offline/online. Check old UI flows and update Maestro flows as needed.
3. Exercise eligible conversion both ways, protected copies and rejection (including original/managed/recurrence/milestone/study/purged/conflicted), stale kind, idempotent receipt, recovery and old clients. Confirm notifications removed only after durable local commit and no accidental provider changes.
4. Authorized synthetic Apple writer: saved absolute alarms changes/clear/divergence, pinned choices, cancellation, permission/list loss, offline fallback, copy removal ambiguity, timed/all-day Calendar edits, original vs copy and recurrence scope, no duplicate imports or original deletion. Observe transient Snooze separately; do not infer saved state.
5. Verify exact partial credit edit, explicit estimated reset, legacy unique merge/reorder vs ambiguous rejection, CCNA unchanged expected totals, milestones, reviewed imports and study capacity/zone/day/overlap including concurrent clients and partially accepted batches. Inspect durable rejected drafts and accepted receipts.
6. Separately authorize Linux runtime interoperability on Ubuntu 24.04+; verify legacy wire cases in audit. Do not treat current Linux as fully compatible or install/build it without explicit authorization.

**No further work or deployment is authorized after this delivery.**


---

# Linux compatibility audit — source only, December 4, 2026

Scope: unchanged `frontend/linux/`, Ubuntu 24.04+, Rust/GTK4/reqwest. No Rust build, parser, tests, installer, runtime, account, network or deployment. This is a static review of wire paths and source, not a guarantee of compatibility. Final package comparison below is byte-level, not functional verification.

| Path and source reference | Compatibility finding | Limitation / required remedy |
|---|---|---|
| `src/model.rs:6–28` Record, `:30–47` Conflict/Snapshot/Mutation/Journal/visible | Top-level unknown JSON fields use `serde(flatten)`; snooze, alarm baseline/issue/review, `studyTimeZone` and submitted `conversionIntent` survive normal clone/edit serialization. Canonical conversion receipt has no intent. Both task/event kinds already decode. Pending overlay does not supersede a purged server record. | Nested typed project-plan fields are not flattened. An older queued type can still overlay a converted server record until conflict/rejection; no dedicated conversion control. |
| `src/model.rs:49–70` linked/remove/restore/matches | Linked removal retains explicit deletion intent and recurring-series flag; server owns acknowledgments/tombstones. Task/event filtering responds to current kind. | Today filtering uses due/start strings rather than `reminderSnoozedUntil`; elapsed/future snooze is not presented consistently. Calendar date-prefix comparisons do not normalize timezone or task estimate fallback. Requires Linux UI/domain changes. |
| `src/model.rs:72–89` demo | Sample records use existing kinds; no external account use; local sample timestamps may lack offsets. | Demo is not a wire-compatibility test. |
| `src/project_plan.rs:7–32` WorkItem/ProjectPlan/TSV, `:33–69` parse/metrics | Existing exact partial credit and basic plan/history fields decode. Go `preserveProjectSettings` restores omitted work kind/allowance/row schema on unique section/title/count identity. | Rust does not know `workKind`, `studyAllowance`, `rowSchema`; independent rows treated as course, new extended TSV unsupported, estimates/forecast can be wrong. Ambiguous old row identity/count changes are rejected, not acknowledged. Linux needs nested metadata and updated metrics/TSV. |
| `src/project_plan.rs:73–126` civil days, history, allocation; `:129+` merge | Local date helpers and old single-slot contract remain. Server validates changed approved bookings and exact whole minutes. | Old reservation policy and fallback differ from new native/browser; may offer rejected slots. Merge cannot represent new nested metadata. Add correct credit/type/allowance and daily reservation semantics in future Linux work. |
| `src/project_ui.rs:12–56` project/milestone guards | Existing project selection and milestone linkage remain. New data types need no new route. | Revisions alone do not prove same-revision draft freshness; old editor cannot expose saved alarm or row metadata. |
| `src/project_ui.rs:57+` preview/import/row editing, `:127` local OCR | Existing six-column forms and local OCR remain. | Typed parsing can lose newer row fields in drafts; server protects unique rows and refuses ambiguous edits. No side-by-side modern import parity. |
| `src/project_ui.rs:137–156` local_stamp/study_slots/study_task | Creates UTC timestamps, local due label, estimate and existing source. Legacy no-zone creation still accepted when otherwise valid. | Legacy booking zone cannot be inferred from UTC. Existing zone stored by new clients survives `extra`, but legacy edits using a different local date can be rejected. Add IANA zone and aligned booking preview. |
| `src/api.rs:12–28` origin/client, `:29–65` snapshot | Existing HTTPS/native TLS, bounded response and history/cursor proof stay unchanged. No new routes or response envelope required. | No runtime TLS or pagination validation performed; compatibility based on unchanged envelope. |
| `src/api.rs:66–78` write | HTTP 400/409/412 still recognized as non-success; no false receipt acknowledgment. Conversion intent appears only in stale conflict evidence, not canonical record. | Non-412 errors discard server reason and show generic HTTP status. Local choice of stale cross-kind conflict will be refused by Go; Linux does not disable that choice. |
| `src/api.rs:79–110` journal/save/sync/archive | Private journal atomic replacement, refresh before FIFO write, existing mutation IDs and durable receipt removal are preserved. Purged queued item is rejected before send. | **Concrete blocker:** `write(...)?` at ~101 exits on rejected head mutation; later queued edits cannot drain. Journal retains failed item but no per-item edit/retry/drop/skip with explicit recovery. Whole journal archive is coarse, not a safe automatic retry. Linux must implement per-mutation rejection recovery, refresh disk journal on partial failure, preserve attempted IDs and show reason. Server must not fake success to work around this. |
| `src/main.rs:93–213` render/navigation/rows/conflicts | Existing sections, profiles, recurrence display, source/overview rendering and task/event icons use canonical records. Server-choice resolves cross-kind conflicts. | Conflict display still offers local when cross-kind unless purged; no alarm review choice. Today and Calendar use old date semantics. |
| `src/main.rs:214–287` editor | Existing kind-specific fields, clones unknown top-level values, approved destination, edit/complete/delete and restore routes. | No new conversion or alarm UI. Legacy explicit edits to kind-specific/provider data may be rejected rather than guessed. No automatic provider writes from Linux. |
| `src/main.rs:303–338` load_server/save_record/save_study_batch | Existing queue IDs, revision and pending checks; one-record and locally durable multi-record queue remain. | Server batches not atomic; partial results can leave UI state stale on error and rejected mutation blocks following work. Owner must review journal/receipts; no automatic rollback. |
| `src/main.rs:339–360` purge/undo/recovery | Existing five-second undo, revision/history guard, archive and compact routes unchanged. Server retains minimal tombstones and linked/milestone restrictions. | Generic rejection handling; no per-item recovery; old cleanup candidate selection may offer protected milestones that server rejects. |
| `src/theme.rs`, `assets/` (19 SVG/CSS resources) | Native Luna style and bundled asset paths independent of browser changes. | No GTK rendering or asset check run. |
| `Cargo.toml`, `.gitignore`, `README.md`, `install-user.sh`, `tests/check_assets.py` | GTK4 0.9, serde, reqwest 0.12/native TLS; prerequisites and user-local installer unchanged. | No dependency resolution/installation/build or asset test. |

## Legacy input/output cases (source reasoning, not executed)

1. Task with `reminderSnoozedUntil`, `appleAlarmBaseline`, `appleAlarmIssue`, `appleAlarmReview`: flatten preserves values when changing title, and Go omission preservation applies. Completion clears obsolete snooze/review through Go. Linux has no reminder-time display/choice; pending original alarm decisions remain provider-writer only.
2. Converted event: canonical record retains ID/title/project/profile and loses task-specific fields. Linux edits event normally. An older stale task submission creates cross-kind conflict with both records; Go refuses local kind overwrite and permits server choice. Linux currently presents unusable local choice and generic error; no destructive downgrade.
3. Project with course and independent rows, allowance -1/0/positive, known partial minutes, rowSchema 1/history: unique old identity merges metadata; nested fields are dropped by typed Rust serialization, but Go reattaches them for unambiguous matches. Reordering unique rows works. Renaming/changing count of protected row or ambiguous duplicate triggers review. Linux may show wrong metrics even when data persists.
4. Ambiguous legacy replacement: HTTP 400; no receipt, head mutation retained on disk, later queued operations blocked. No false acknowledgment. Repair requires Linux rejected-mutation UX; whole journal archive retains evidence but is not fine-grained recovery.
5. Single study booking: UTC+due label legacy contract retained; Go rejects actual timed overlap/capacity and changed bookings, including local conflict resolution. New zone-pinned records enforce civil day and zone; no-zone legacy client cannot prove day across travel/DST. Replay retains same mutation ID and receipt. A rejected head remains blocking.
6. Completion/reopening, original/copy link retention, deletion/purge/history: existing Go completion and link-preservation logic retained. Reopened study task revalidates and may be rejected when no longer eligible. Purged IDs cannot be resurrected, unresolved conflict blocks purge, old history requires recovery. Linux preserves top-level link fields but lacks new review UI and detailed recovery.

## Conclusion

Wire shape remains readable, with conservative refusals where unsupported data could be corrupted. Full Linux compatibility is **not** established: the FIFO rejection dead-end, nested workload metadata/metrics, alarm and timezone presentation, and conflict choice UX require Linux source changes and later owner-run interoperability checks. No Linux modifications were authorized or made. No safe backend workaround can acknowledge a rejected mutation as successful without violating integrity.

## Byte comparison

30/30 Linux files match original archive bytes; zero added, removed or changed Linux files. CCNA fixture matches byte-for-byte (SHA-256 `ddfd7e409048e7b95da97b605ef9c30b3043409d8b80c1c8057da9f6bb504cb4`).


---

# DayOS — December 4 developer source handoff

## Scope and verification

Starting point: the supplied `DayOS developer-help me lol.zip`, extracted to a separate working tree. The original source and data were retained. This report describes source changes, not a verified executable or release. No tests, compiler, Xcode/XcodeGen, Go build, Swift parser, browser runtime, dependency installation, server access, account access, deployment, commits or pushes were performed. Linux development remains paused. Source changes were reviewed against the original archive; owner verification is required.

## Modified production files

| File | Source changes |
|---|---|
| `frontend/Sources/Features/RootView.swift` | General three-type Create menu; serialized task action sheets; notification request identity/stamp validation, deletion confirmation, save error/retry and deferred routing. |
| `frontend/Sources/Features/TodayView.swift` | Reminder actions use independent snooze; guarded completion/deletion; unfinished projects remain visible after course completion. |
| `frontend/Sources/Features/RecordList.swift` | Distinguishes reminder postponement from work rescheduling; exposes alarm review. |
| `frontend/Sources/Features/AcademicsView.swift` | Quick/custom reminder time and clear; independent persistence; explicit work rescheduling and active-interval extension; preserve duration, deadline and estimate; stale-save guards. |
| `frontend/Sources/Data/TaskReminders.swift` | Request deduplication, workspace proof, record/stamp guards, queued refresh and local coverage handling. |
| `frontend/Sources/Data/AppStore.swift` | Shared durable task action guards, refresh on edits and provider coverage changes, original-reminder alarm reconciliation separated from original content fingerprint, workspace/version checks. |
| `frontend/Core/Sources/DayCore/SyncState.swift` | Completion clears obsolete snooze and marks an original alarm baseline inactive; reopening removes elapsed snooze; existing outbox coalescing retained. |
| `frontend/Core/Sources/DayCore/Record.swift` | Optional original alarm baseline/review metadata and conflict descriptions, without changing the legacy original-content fingerprint. |
| `frontend/Core/Sources/DayCore/AppleReconciliation.swift` | Versioned original-alarm state and bounded three-way comparison. |
| `frontend/Core/Sources/DayCore/ReminderLink.swift` | Managed-copy alarm projection recognizes a snooze matching the scheduled due alert, preserving the existing link format. |
| `frontend/Sources/Integrations/AppleReminderBridge.swift` | Saved absolute-alarm reconciliation for supported originals and managed copies; unsupported/divergent alarms are preserved; acknowledged matching coverage and conservative local fallback. |
| `frontend/Sources/Features/SettingsView.swift` | Accurate Apple permission and alert limitations; completed-history cleanup protects active milestones. |
| `frontend/Sources/Features/RecordEditor.swift` | Type-specific fields/More, date-only deadline, project vs subject, guarded manual Apple defaults and destination changes, reviewed workload imports, stale record protection. |
| `frontend/Core/Sources/DayCore/ProjectPlan.swift` | Course vs independent estimates, optional per-row allowance, workload and course metrics, daily/weekly requirements, extended lossless TSV. |
| `frontend/Core/Sources/DayCore/ProjectStudy.swift` | Conservative import merge, aggregate/detail reconciliation, preserved independent workload, scheduler eligibility checks. |
| `frontend/Sources/Features/ProjectDetailView.swift` | Independent workload, row classification/allowance and credit editing, stale-draft protection, separate project completion, portable numeric controls. |
| `backend/project_plan.go` | Optional row metadata and schema marker, validation/bounds, unique identity legacy merge, study booking weekday/capacity/open-project checks. |
| `backend/sync.go` | Alarm field omission preservation and validation, explicit snooze clearing, compatibility on stale revisions and conflict resolution, legacy receipt fallback, completion semantics. |
| `backend/main.go` | Incompatible legacy workload mutations/resolutions receive a reviewable client error instead of silently dropping data. |
| `backend/purge.go` | Automatic completed-task cleanup protects milestones linked to active projects; existing minimal tombstone redaction remains in place. |
| `backend/web/project-planning.js` | Matching workload calculations and row metadata, safe merge and extended TSV, weekly targets, course and workload progress, independent workload and milestone/project controls, stale-base and booking checks. |
| `backend/web/app.js` | Dedicated reminder picker with quick/custom/clear, effective elapsed snooze, guarded actions, separate work rescheduling, general/context-specific creation, simplified forms and Apple publication wording, alarm conflict fields, active projects and milestone retention. |
| `backend/web/index.html` | General creation menu and context-specific creation entry. |
| `backend/web/style.css` | Layout for creation and workload controls. |

## Modified documentation

- `CLAUDE.md`: new current state, historical section retained and marked superseded; explicit pause and verification limits.
- `docs/API.md`: optional alarm/workload fields, omission semantics and TSV rules.
- `docs/INTEGRATIONS.md`: supported saved alarms, authorization, acknowledgement and fallback limits.
- `REMINDERS_RELEASE.md`, `PROJECT_PLANNING_RELEASE.md`: current source behavior supersedes historical release notes, without claiming new verification.
- `docs/skills/dayos-project-planning/SKILL.md`, `.claude/skills/dayos-project-planning/SKILL.md`: matching calculation and import rules.
- `CLAUDE.md`: this report.

## Decisions and remaining limitations

- EventKit's temporary system notification Snooze is not established as an observable saved alarm edit. Only persisted supported alarm changes can be reconciled. Original writes require original-writer mode, full access, stable identity, writable list, nonrecurring item and a safe zero/single absolute alarm. Relative, location, repeating, multiple and otherwise ambiguous alarms are left intact. Divergent original alarm edits expose review text and require the user to align the saved times manually; there is no new one-click original alarm conflict resolver. A missing expected managed-copy alarm with a scheduled due alert is ambiguous and remains a review case. A failed/unacknowledged provider write must not suppress local alerts; duplicate alerts or an earlier native alert while offline remain possible. Original alarms deliberately use the local fallback even when present. The existing Calendar bridge was reviewed and kept rather than rewritten; no provider behavior has been exercised.
- Legacy alarm metadata is preserved on omission. Empty strings are explicit clears; older receipt hashes historically could not distinguish an omitted field from a clear, so a compatibility fallback is retained for receipts encoded by that earlier server. Existing notification payloads lacking workspace proof are ignored until refreshed.
- Course rows with no classification retain legacy course semantics. Independent rows use 1x listed duration and no inherited course allowance; row override -1/omission inherits, zero disables, positive sets a per-row allowance. Section defaults apply once to remaining inherited course rows per section. Allowance credit is estimated for partial aggregates. No row IDs were added: unique section/title/count identity is used for legacy metadata merges; ambiguous edits require review instead of guessing. Reviewed TSV merges preserve matching rows and only refine aggregates when the evidence agrees; manual raw TSV editing is an explicit draft, and destructive replacement is not automatic. Detailed data and the CCNA example are unchanged. No target date or exam estimates were invented.
- The existing Swift/JS planner and Go validation architecture are preserved; Go does not independently generate forecasts. Server booking capacity is conservative for already reserved same-day blocks and relies on client civil-day labels; cross-timezone and DST behavior needs owner verification. Runtime compatibility of Linux with the optional wire fields and legacy rejection handling is not tested; Linux recovery improvements remain outside scope.
- The implementation has not been compiled or executed. Source review does not prove platform presentation, EventKit normalization, Swift Codable, browser offline replay, SQLite migration/revision compatibility, or native booking behavior. Owner acceptance should cover those and the original developer handoff scenarios. No additional development is authorized until the owner requests it.

## Follow-up developer implementation — December 4, 2026

The starting tree was the first delivered archive, not an earlier checkout. The preceding table describes the first delivery. The following production files were additionally modified in the follow-up (some appear in both tables):

| File | Additional source changes |
|---|---|
| `frontend/Core/Sources/DayCore/AppleReconciliation.swift` | Versioned saved-alarm review pin, exact pair matching and display values. |
| `frontend/Core/Sources/DayCore/Record.swift` | Optional `appleAlarmReview` field and conflict comparison. |
| `frontend/Core/Sources/DayCore/SyncState.swift` | Include alarm issues in conflict attention; invalidate review on completion/deletion. |
| `frontend/Core/Sources/DayCore/ReminderLink.swift` | Do not use snoozed follow-up as fallback work duration during copy reconciliation. |
| `frontend/Core/Sources/DayCore/ProjectStudy.swift` | Safe progress merge for matched course/independent rows; separate daily reservations from future workload reservations. |
| `frontend/Sources/Data/AppStore.swift` | List-specific alarm baseline reset; shared current-record guards and completion toggle; local fallback for offline/pending coverage. |
| `frontend/Sources/Data/TaskReminders.swift` | Revalidate state version after notification-center awaits; retry stale refreshes and persist successful stamps. |
| `frontend/Sources/Integrations/AppleReminderBridge.swift` | Apply only pinned original-alarm choices after re-observation; cancellation, inactive elapsed alarms, normalization handling, task-only snooze guard for event copies. |
| `frontend/Sources/Features/ConflictView.swift` | Native saved-alarm comparisons, Keep Apple/DayOS, cancel choice, full metadata comparison. |
| `frontend/Sources/Features/AcademicsView.swift` | Guard completion/reopening and rescheduling; preserve exact interval length except explicit extension. |
| `frontend/Sources/Features/RecordList.swift` | Guard completion/reopening and confirmed deletion, retaining the retry path. |
| `frontend/Sources/Features/RecordEditor.swift` | Guard pending removals in save and confirmed deletion. |
| `frontend/Sources/Features/ProjectDetailView.swift` | Guard pending removal/milestone saves and prevent partial count changes silently dropping exact credited minutes. |
| `frontend/Sources/Features/SettingsView.swift` | Updated Apple alarm review wording. |
| `backend/sync.go` | Validate and preserve optional pinned review on normal/stale writes and conflict resolution; clear it on completion/deletion. |
| `backend/project_plan.go` | Preserve compatible known credited minutes on legacy rows; reject ambiguous loss of exact partial credit. |
| `backend/web/app.js` | Browser alarm conflict choices/cancellation, stale and pending removal safeguards, duration-preserving work moves and extension. |
| `backend/web/project-planning.js` | Mirrored exact progress merges, credit-preserving quick controls, full daily reservation accounting and pending-removal guards. |

Updated docs: `CLAUDE.md`, `CLAUDE.md`, `docs/API.md`, `docs/INTEGRATIONS.md`, `REMINDERS_RELEASE.md`, `PROJECT_PLANNING_RELEASE.md`, and both canonical/discovery project-planning skill copies.

### Outstanding after the follow-up

- Temporary system notification Snooze is not established as an observable EventKit saved-alarm edit. Relative/location/multiple/recurring/read-only alarm sets remain untouched. Managed-copy removal of a scheduled alarm remains ambiguous; event-specific divergent alarms are not representable by the task-only snooze field. These use safe review/local fallback rather than automatic overwrite.
- Supported original-alarm divergent edits now have explicit resolution controls; that replaces the first report's manual-only limitation. The decision is pinned and only an authorized writer may act. A cancellation is not an undo of a provider write that already succeeded. Apple provider notification delivery, normalization and permissions remain unverified; possible duplicates or earlier Apple alerts while offline remain.
- Exact partial credited count edits requiring new exact values use the existing TSV editor rather than a dedicated input sheet. Conflicting or ambiguous imports require review; no missing course durations, exam readiness estimates or target dates were fabricated.
- Server validation still uses civil-date labels for legacy bookings; DST and multi-timezone behavior, server rejection/recovery and batch atomicity across separately queued bookings remain unverified. No new server-side forecasting engine was added.
- Native Apple Calendar bridge remains the supplied existing implementation. No runtime acceptance is claimed. Linux is intentionally unchanged; its old-client behavior has not been executed. No tests, parsing, compilation, Xcode, browser execution, deployment, network/account access or commits were performed.

## Full-stack source follow-up — December 4, 2026 (current)

Input: latest supplied follow-up ZIP, not an older checkout. Earlier sections above are cumulative historical notes. This section is the incremental diff against that input. No tests/builds/parsers or runtime/provider checks. No Linux changes. No database schema migration. All new production paths remain unverified.

| Modified/added file | New changes and reasons |
|---|---|
| `frontend/Core/Sources/DayCore/Progress.swift` | Introduces `scheduledInterval`, half-open sorted overlap with explicit valid ranges/all-day/fallback, on-day reuse, purged exclusion and bounded calendar-day/elapsed postpone date calculation. |
| `frontend/Core/Sources/DayCore/CalendarLayout.swift` | Uses normalized schedule interval for timeline lanes, removing fabricated missing/invalid event range; completed historical blocks remain visible. |
| `frontend/Core/Sources/DayCore/ProjectStudy.swift` | Busy slots use shared interval; newly created study tasks carry calendar's IANA timezone and matching civil-day key. Existing allocator retained. |
| `frontend/Core/Sources/DayCore/Record.swift` | Optional one-shot `conversionIntent`, optional `studyTimeZone`, narrow in-place eligibility and clean target draft mapping; protected copies new ID, provider metadata not inherited. |
| `frontend/Sources/Features/AcademicsView.swift` | Replaces independent reminder/old stepper work form with common mode and time drafts, bounded units, exact displayed proposal, overlap details/confirmation, live active-session check, completion/deletion and separate conversion review. Existing routes keep initial reminder vs move choice. |
| `frontend/Sources/Features/RecordEditor.swift` | Saved-record conversion action, retained linked event association label and normalized overlap computation; ordinary editor still has incomplete live/confirmation parity. |
| `frontend/Sources/Features/ConflictView.swift` | Disables submitted choice for cross-kind/stale conversion, guides user to server choice and fresh review. |
| `frontend/Sources/Features/ProjectDetailView.swift` | Dedicated exact workload credit sheet, stale full-base and row comparison, plan validation, preserve history, no routine TSV requirement. |
| `frontend/Sources/Features/SettingsView.swift` | Explicit event-specific alarm limitation and managed-removal ambiguity. |
| `frontend/Sources/Data/AppStore.swift` | Prevent successors during revision-pinned conversion and refresh reminders when kind changes; existing durable outbox retained. |
| `backend/sync.go` | Optional intent and zone, narrow conversion validator with child/identity checks and explicit snooze clear, canonical intent stripping, cross-kind stale evidence, refuses local cross-kind resolution, validates changed study bookings and immutable source/project/zone, merged validation and error distinction. Existing receipts/history schema retained. |
| `backend/main.go` | Returns reviewable 400 for kind/merged-record/study conflicts rather than generic database errors. |
| `backend/project_plan.go` | Whole elapsed minutes, validates optional IANA civil-day range, clips daily reservation capacity to candidate day, invalid interval handling; legacy due labels retained. |
| `backend/web/app.js` | Shared postponement form with mode/units/custom, overlap details and current checks; type conversion form, protected copy and explicit pin, current-kind conflict policy, shared interval in calendar/render/editor, event overlap confirmation. |
| `backend/web/project-planning.js` | Shared JS busy normalization and ordered overlaps, planner reuses it; native-equivalent exact-credit row editor and new booking zone. |
| `frontend/Core/Tests/DayCoreTests/PlannerTests.swift` | Authored unrun interval adjacency, same title, all-day, fallback, DST and conversion mapping regressions. |
| `backend/project_plan_test.go` | Authored unrun explicit conversion, implicit rejection, idempotent receipt and stale conflict regression. |
| `tests/project_plan_web_test.cjs` | Authored unrun shared browser overlap regression. |
| `docs/API.md`, `docs/ARCHITECTURE.md`, `docs/INTEGRATIONS.md` | Documents optional intent/zone, legacy/presence semantics, interval policy and provider limits. |
| `REMINDERS_RELEASE.md`, `CALENDAR_OVERVIEW_RELEASE.md`, `SYNC_RECONCILIATION_RELEASE.md`, `PROJECT_PLANNING_RELEASE.md`, `NATIVE_NAVIGATION_RELEASE.md` | Appends source-only current changes and unresolved behavior; historical notes retained. |
| `docs/skills/dayos-project-planning/SKILL.md`, `.claude/skills/dayos-project-planning/SKILL.md` | Matched new workload row/booking zone and non-atomic batch policy. |
| `MAESTRO_TESTING.md`, `docs/CHECKS.md` | Owner-run verification additions, no flows executed. |
| `CLAUDE.md` (added) | Exact supplied assignment for reference. |
| `CLAUDE.md`, `CLAUDE.md` | Updated current section and incremental file inventory. |
| `CLAUDE.md`, `CLAUDE.md` (added) | Per-file frozen-client findings, requirement status, limitations and verification checklist. |

**No-change review:** existing `AppleReminderBridge.swift`, `AppleCalendarExport.swift`, `CalendarImport.swift`, `TaskReminders.swift`, `RootView.swift`, `SyncState.swift`, `ProjectPlan.swift`, `backend/db.go`, `backend/purge.go`, Linux tree and `docs/examples/ccna-course.tsv` retained. Source review was targeted, not an exhaustive audit of every path. The previous pinned original alarm implementation was not replaced. Browser HTML/CSS and OCR assets unchanged. No files deleted. See final report for source defects, protected-conversion limits, provider limits, timezone/booking caveats and intentionally unexecuted verification.


---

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

The supplied developer-ready archive is the baseline. Native reminder routes, independent snooze persistence, guarded original saved-alarm reconciliation, simplified creation, course/independent workload semantics, reviewed imports, browser controls and Go compatibility have been extended in the extracted source tree. See [CLAUDE.md](CLAUDE.md) for every modified production file, implementation decisions and concrete limitations. Historical percentages and earlier verification above do not describe this delivery.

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

See CLAUDE.md for the cumulative file report and follow-up file list. Source-only review, no tests, compilation, Xcode/XcodeGen, browser execution, deployments, live accounts, server access, commits, or Linux edits. All further development is paused until authorized by the owner. Owner handles build, test and deployment.

## Full-stack source revision — December 4, 2026 (current; supersedes prior implementation estimates)

The follow-up input marker and `appleAlarmReview` were present. The full-stack assignment is included in this archive. New changes implement shared native postponement mode/relative controls, canonical Swift/JS interval normalization and detailed postpone warnings, restricted revision-pinned task/event conversion plus protected separate copies, exact-credit workload row forms, optional study booking timezone and stricter Go validation. Existing original-alarm pinned choice, provider bridge, scheduler, recurrence, outbox and recovery are preserved. Linux is unchanged. This is a **partial source implementation**, not a verified complete release.

Read `CLAUDE.md` for the requirement matrix and unfinished items, `CLAUDE.md` for all file changes, `CLAUDE.md` for concrete frozen-client blockers, and `docs/API.md` for new optional wire fields. Main remaining work: fully unified editor/drag overlap confirmation, proven identity deduplication, provider alarm removal/event alarm support, full Apple reconciliation audit, creation reminder control, detailed import-review choices, atomic/precise partial batch recovery, comprehensive regression source and owner-run build/device/runtime checks. Linux's rejected FIFO mutation and nested workload metadata remain compatibility blockers. No tests, builds, parsers, Xcode, browser execution, installations, server/account access or deployment were performed. Owner reviews and verifies; no additional development until authorized.


---

# DayOS — developer handoff and remaining implementation

**Required starting archive: `DayOS developer-help me lol.zip` (December 4, 2026).** Use the owner-supplied developer-ready copy of this exact filename. It contains the latest source snapshot, including previously uncommitted edits, and this guide at `DayOS/CLAUDE.md`. The original uploaded archive was verified to have identical file contents to `DayOS(1).zip`; the developer-ready copy excludes local configuration, Git metadata and generated artifacts only. Do not use any earlier ZIP, clone, Git checkout, or partial patch as the starting point.

**Paid development assignment:** Complete the remaining Apple/native, browser and Go source work in this guide. This is a continuation of an existing application, not a greenfield project. Linux is explicitly out of scope for this round. Completion means delivering the actual modified source implementing workstreams A–C, meeting the source-level behavior contracts below, and identifying any genuinely unsupported provider behavior. No testing, builds or deployment are authorized; these are separate owner responsibilities. Do not substitute a review report or percentage estimate for working implementation. If an external API limitation blocks a requirement, document the exact limitation and safe fallback; do not silently omit it.

## Getting started with the supplied ZIP

1. Extract `DayOS developer-help me lol.zip` into a new working directory. The archive contains a `DayOS/` root. For example, from the directory containing the ZIP, run `mkdir -p dayos-work && unzip "DayOS developer-help me lol.zip" -d dayos-work` and then `cd dayos-work/DayOS`. Do not extract over an existing live checkout or workspace. Keep an unchanged copy of the supplied archive for comparison.
2. Read this document and `CLAUDE.md` first. Its December 4 section captures the last development session; older notes and readiness estimates are historical. The detailed source defects and file-level instructions below take precedence where they identify subsequent findings.
3. Read the architecture, integration, API and development documentation listed below. No account, device token, private server access or production database is required to implement this assignment. Do not configure or connect to the owner's personal services.
4. Edit the files in the extracted source tree directly. All paths in this guide are relative to the `DayOS/` root unless otherwise stated. Preserve existing source changes, including those in Linux. This export deliberately omits `.git`, the private `.dayos.local.env`, generated Xcode projects, Swift build caches and per-user metadata; it is not a Git checkout. Do not copy those back from older ZIPs. Browser OCR runtime assets are retained.
5. When returning the work, supply `DayOS-developer-completed.zip`, containing the entire revised source tree with its `DayOS/` root, a concise file-level change list and the updated `CLAUDE.md`. Do not return only instructions or snippets. Also supply a patch or diff against the extracted baseline if practical. Do not send generated builds, caches, credentials, personal configuration or Git history. The owner will review and integrate the changes into their existing repository. If you received the original archive instead of the cleaned developer-ready copy, do not inspect or use `.dayos.local.env`, `.git`, local pairing files, generated build directories or personal metadata; exclude them from the working source and return package. No real credentials or production access are part of this assignment.

### Repository map

| Area | Source location | Role |
|---|---|---|
| Apple shared domain model | `frontend/Core/Sources/DayCore/` | Records, planner calculations, reminder and sync semantics |
| Apple app UI | `frontend/Sources/Features/` | SwiftUI navigation, editing, Home, projects, sheets |
| Apple app state | `frontend/Sources/Data/` | Durable local state, synchronization, notification routing |
| Apple provider integration | `frontend/Sources/Integrations/` | EventKit calendar/reminder reconciliation |
| Backend | `backend/` | Go API, SQLite persistence, revision and history validation |
| Browser client | `backend/web/` | JS/HTML/CSS, offline outbox, planner and OCR assets |
| Linux client (paused) | `frontend/linux/` | Preserve supplied Rust/GTK code; no modifications |
| Project example | `docs/examples/ccna-course.tsv` | Actual course import data, already included |
| Handoff and conventions | `CLAUDE.md`, `CLAUDE.md`, `DEV.md`, `docs/` | Current state, coding conventions, technical contracts |

For later verification only, `DEV.md` describes the required Go 1.27.4+ toolchain, Node, SQLite/cgo and current Apple Xcode/XcodeGen tooling targeting OS 26. The source of truth for generated Apple project configuration is `frontend/project.yml`, not a generated `.xcodeproj`. Do not generate, build or run anything during this assignment. The owner handles verification and deployment separately.

## 0. Scope and execution constraints

- Begin when the owner assigns this work. The previous development session stopped mid-integration; the snapshot is the starting point for this assignment.
- **Source code only.** Do not run tests (including focused tests), `all_test`, `all_tests`, Swift parsing/compilation, XcodeGen, Xcode, Cargo, Go builds, browser tests, deployment, commits or pushes. Read source and review the resulting diff only. Do not install dependencies. No live workspace edits.
- **Linux is paused.** Do not modify anything in `frontend/linux/`, even to achieve parity. Preserve all of its uncommitted changes. Any new wire fields must have safe legacy behavior for the existing Linux client.
- Read `CLAUDE.md`, `CLAUDE.md`, `DEV.md`, `docs/ARCHITECTURE.md`, `docs/API.md`, `docs/INTEGRATIONS.md`, `docs/SECURITY.md`, and applicable skills in `docs/skills/` / `.claude/skills/`. These assignment constraints override the older handoff's test/build instructions.
- Preserve all supplied source changes, durable outbox, attempted mutation IDs, revision checks, conflict records, recovery and Apple identities. Never request, print or create private pairing files. Do not reset or clean the owner’s repository. Do not create a second planner, notification scheduler or synchronization engine. Do not change the stack, target OS, deployment setup, or unrelated features.
- Work through the three workstreams below in dependency order. If multiple developers are involved, agree on shared file ownership before parallel edits. The lead developer owns integration and shared schema. Report concrete completed changes and remaining source defects; update `CLAUDE.md` with the actual state.

## 1. What the latest ZIP actually contains

The December 4 section of `CLAUDE.md` exists. It records the following *judgment estimates*: notification routing 90%, reminder scheduling 90%, creation forms 85%, Apple reminder alarms 75%, project controls 90%, web project controls 90%, sync/model compatibility 85%, Linux 80% (paused). These are stale estimates, not measured coverage. The last complete-pause instruction was not incorporated: the document still says to continue other source work. This assignment supersedes the stale pause wording for the authorized Apple/web/backend work only.

A byte/CRC comparison with `DayOS 3.zip` confirms changes to these existing production files (all paths repository-relative):

- `frontend/Core/Sources/DayCore/{Progress,Record,ReminderLink}.swift`
- `frontend/Sources/Data/{AppStore,TaskReminders}.swift`
- `frontend/Sources/Features/{AcademicsView,ProjectDetailView,RecordEditor,RootView,SettingsView,TodayView}.swift`
- `frontend/Sources/Integrations/AppleReminderBridge.swift`
- `backend/sync.go`, `backend/web/app.js`, `backend/web/project-planning.js`
- Linux files `api.rs`, `main.rs`, `model.rs`, `project_ui.rs` (retain without further changes).

The canonical project-planning skill now has its discovery copy at `.claude/skills/dayos-project-planning/SKILL.md`. Documentation and regression source were also changed. The following features are already present in code; preserve and extend them rather than reimplementing them:

- Notification delegate request queue, body-tap action dialog, separate snooze sheet, stamp validation and confirmation before notification deletion.
- `Record.reminderSnoozedUntil`, effective `PlannerDates.followUp`, Go legacy omitted-field preservation, Home follow-up filtering, queued forced notification refresh.
- Managed Apple reminder alarm projection with versioned path `/v2/snooze/...` while retaining the old URL query and copy fragment. Original Apple reminder alarm edits and transient notification snooze are not covered.
- Native creation forms with More disclosure, configured/authorized Apple-copy defaults, workload TSV file import and screenshot/text merge.
- Project detail progress, expandable sections, study history, schedule suggestions and approved booking; milestones as linked tasks with source `DayOS milestone`; native and web additional workload insertion and row-minute editing are already present.
- Web Home Active projects navigation to Projects/course editor; iOS Projects and Home progress bars. Generic planner calculates weekday availability, daily capacity and forecasts.

No new compilation, runtime or device verification is claimed by this source audit. Earlier tests in the transcript do not verify this snapshot.

## 2. Workstream A — notification routing, snooze, native creation

### A1. Fix remaining inconsistent reminder routes

**Modify:** `frontend/Sources/Features/TodayView.swift`, `RecordList.swift`, `AcademicsView.swift`, `RootView.swift`; `frontend/Sources/Data/TaskReminders.swift` and `AppStore.swift` for shared action/refresh behavior. **Coordinate:** `frontend/Core/Sources/DayCore/Progress.swift` and `Record.swift` with schema owner. Workstream C covers web changes.

Confirmed gap: `TodayView` Completion checks still calls `store.postponeID = r.id`, which opens `PostponeView` (work rescheduling). The other Postpone buttons in TodayView, RecordList and AcademicsView do the same. A notification body tap already correctly routes to the three-action menu; do not undo that improvement.

- Route completion checks and reminder-oriented Postpone actions to the existing `ReminderSnoozeView` via `reminderSnoozeID` or a unified typed route. Preserve actual work rescheduling as an explicitly labeled **Reschedule work** action. Never open work rescheduling for an unscheduled reminder merely because Postpone was tapped.
- In `PostponeView`, `canExtend` already checks an active interval, but `onAppear` sets `extend = canExtend`. Default to rescheduling. Only show Extend for a currently active, valid interval, recheck at Save and preserve the original start. Preserve actual duration for moves and leave `due` unchanged.
- In `RootView`, consolidate competing presentation paths so a menu or deletion confirmation is dismissed before the next sheet is presented. Existing `drainNotificationRequest`, two separate `.onChange(of: store.reminderSnoozeID)` handlers and two root confirmation dialogs need review for presentation collisions. Serialize requests, deduplicate by record/action/stamp as appropriate, defer during recovery/other editors and preserve the request through cold launch. Keep stable native navigation and do not lose dirty drafts.
- Use current record + workspace identity + notification stamp + blocked/purged/conflict checks immediately before mutating. Current `notificationRecord` checks unresolved conflicts but not `blockedRecordIDs`; align it with AppStore's guard. `performNotificationAction` currently clears presentation in `defer` even when `store.edit` fails; retain a usable error/retry path and dismiss only after successful durable save or explicit cancel. Apply the same action guards to Home completion/deletion and Snooze Save. Do not apply stale snapshots over new state.
- Treat snooze as independent from `due`, `start`, `end`, estimated work, and Calendar blocks. Quick choices select a future time; Save persists it. Keep explicit clear and defined complete/reopen behavior (clear expired/obsolete snoozes without accidentally reverting an active snooze). Use the effective time consistently on Apple/web, including elapsed snoozes. Refresh on local saves and incoming sync; ensure queued refreshes and notification stamp deduplication work when coverage changes. A managed Apple alert may suppress a local alert only once its coverage is known safe.
- Keep deletion confirmation, `confirmedDeletion`, Recently Deleted, recurring-original safeguards, and green native completion action. No raw `deleted = true` shortcut that bypasses linked deletion intent.

**Completion contract:** body tap → task-specific native Mark complete / Postpone / Delete / Cancel; explicit notification Postpone → snooze picker; completion/deletion durable and safe; no scheduling change from snooze; expired/stale alerts harmless. Preserve macOS/iPad native behavior.

### A2. Finish creation and editing UX

**Modify:** `frontend/Sources/Features/RecordEditor.swift`, `RootView.swift`, `TodayView.swift`, `RecordList.swift`, `PlannerCalendar.swift` only where required; `frontend/Core/Sources/DayCore/NativeNavigation.swift` only if needed by a new route. Handle `SettingsView.swift` under Workstream B; coordinate Apple-default predicate.

- Existing type-specific fields and More disclosure are in place. Provide a single obvious general Create menu with Calendar event, Reminder/task and Project; context-specific plus buttons bypass the menu. Current RootView has a settings button and section switcher, not a general three-type create menu. Reuse RecordEditor and existing navigation/toolbar conventions, not a new data layer.
- Reminder primary controls: title, optional date-only deadline, project, profile, Apple option. Keep notes, priority, estimates and scheduled work in More; completed control only for existing records. Events: title, start/end, all day, category, Apple option. Projects: title, profile, target, track workload; advanced plan settings/import should be discoverable on detail and not dominate creation.
- `Record.due` is a date string; do not present arbitrary due-time input that cannot round-trip. A reminder alert time is separate. Label Project vs academic subject clearly while retaining stable IDs and existing assignments. No UI string promising full two-way sync if only selected fields synchronize.
- Keep the existing safe default in RecordEditor `onAppear` (new blank manual record, no existing link, enabled mode, authorized writable unique DayOS destination). Ensure selecting a destination cannot silently approve writes to the wrong provider; imported/original, AI, recurrence-generated and study records must not acquire new approval automatically. Use the shared eligibility/default policy from Workstream B. Preserve explicitly disabled values and existing links.

## 3. Workstream B — Apple Reminders reconciliation and shared record compatibility

**Modify:** `frontend/Sources/Integrations/AppleReminderBridge.swift`, `frontend/Core/Sources/DayCore/ReminderLink.swift`, `ReminderDue.swift`, `AppleReconciliation.swift`, `Record.swift`, `frontend/Sources/Features/SettingsView.swift`; `frontend/Sources/Data/AppStore.swift` original reconciliation only, coordinate with Workstream A. Inspect `AppleCalendarExport.swift` for destination checks, modify only if required. **Main developer coordinates:** `backend/sync.go`, relevant `backend/purge.go` redaction if new record fields are introduced, and `backend/web/app.js` conflict metadata under Workstream C.

### B1. Complete safe two-way persisted alert reconciliation

The owner requires the *new reminder time* synchronized between DayOS and Apple Reminders, in either direction, while the task deadline/work schedule remain independent. Do not convert a snooze into an Apple due-date move. A supported saved Apple alarm edit is distinct from the system's temporary notification Snooze; do not invent an API for the latter or guarantee it is observable.

Current code: `ReminderProjection` strips snooze from its due-time projection and carries a separate `snoozeMinute`. `ReminderLink` keeps its legacy query fields. `AppleReminderBridge.managedAlarm`, `projection`, `writeManagedAlarm` support a single absolute alarm on DayOS-created copies; the original-reminder path `syncOriginals` reads title/notes/date/completed and writes those fields only. `Record.originalAppleValues` excludes alarms. `AppStore.snoozeReminder` explicitly warns original Apple reminders are unchanged. Do not mark original-alert work finished just because managed-copy support exists.

- Keep the existing copy reconciliation and versioned URL identity backward compatible. Check explicit clear, alarm removal, equal due/alert time, minute precision, unsupported relative/location/multiple alarms and divergent concurrent edits. Never rewrite an unknown alarm set. Do not update copy baseline until provider write is acknowledged; preserve identity and original due components.
- For imported originals, implement a separate optional, versioned alarm baseline keyed by the existing stable original identity. Prefer record metadata rather than changing original Apple URLs or the existing `originalAppleValues` fingerprint. Keep older title/notes/due/completion fingerprints valid. Distinguish no baseline, observed no alarm, supported single absolute alarm, and unsupported/ambiguous alarm. Only support safe nonrecurring original reminders in enabled original-writer mode with full permission and writable list; retain existing scope/deletion checks.
- Establish baseline from observed provider state without overwriting preexisting alarms. For a supported reminder, three-way reconcile prior acknowledged alarm, current DayOS alert time and observed Apple alarm. One-sided supported edit propagates; equal edits acknowledge; simultaneous divergence becomes explicit review. Never infer a snooze from arbitrary recurring/location/relative/multiple alarms. Do not overwrite native alarms or change `dueDateComponents` as a side effect of alert-only changes. If a preexisting alarm cannot be represented safely, retain it and expose accurate limitation. Explicit clear must not delete an unrelated original alarm.
- Extend `AppStore.reconcileApple` carefully: current fingerprint does not include alarm metadata. An alert-only change must not disappear through the `current == observed` import shortcut; keep alert reconciliation independent of normal content/deletion reconciliation or combine the decisions without triggering false conflicts on legacy records. Preserve local-only scheduling fields and pending writes. Capture workspace/version, revalidate immediately before EventKit mutation, and respect one authorized writer. No original-item write permission changes by default.
- In notification coverage (`AppleReminderBridge.covered`, `AppStore.refreshTaskNotifications`), avoid claiming a provider alarm covers a task merely because it has a link. Handle successful sync, provider failure, offline pending changes, unsupported alarms and disabled integrations. Choose safe local fallback and disclose possible duplicate native alerts rather than silently losing the reminder. Correct Settings wording for managed copies vs originals and persisted alarms vs transient Snooze.

### B2. Wire contract and old-client safety

`backend/sync.go` already has `reminderSnoozePresent` tracking in `UnmarshalJSON`, `saveRecord` and stale-revision conflict handling. Missing `reminderSnoozedUntil` preserves the old value; empty string explicitly clears. Retain that distinction, including conflict resolution, outbox replay, equivalence/receipt fingerprints, tombstone redaction and JSON serialization. New original-alarm baseline fields need analogous omission-vs-clear behavior and validation on **both** normal and conflict paths; review conflict resolution paths, not only saveRecord. Never infer an omitted new field means deletion. Show relevant changes in Swift `Record` conflict descriptions and browser conflict detail (not raw private credentials). Maintain compatibility with paused Linux and older clients. If an exact original-alarm feature cannot be safely implemented under available provider capabilities, preserve the fallback and record the specific API/representation limit, not a vague percentage.

## 4. Workstream C — CCNA and project feature completion (native + web)

**Modify:** `frontend/Core/Sources/DayCore/ProjectPlan.swift`, `ProjectStudy.swift`, `frontend/Sources/Features/ProjectDetailView.swift`; coordinate RecordEditor and TodayView/RecordList changes under Workstream A. **Main developer owns** `backend/project_plan.go`, `backend/sync.go` wire changes. **Web files:** `backend/web/project-planning.js`, `app.js`, `index.html` / `style.css` only if needed. Inspect `backend/purge.go` and native cleanup if milestone history requires protection. No Linux edits.

### C1. Correct the workload model (actual missing source feature)

Both Swift `ProjectPlan.metrics` and JS `projectMetrics` currently divide **all** row minutes by playback speed and apply global extra study allowances to **all** rows/groups. The new native `addWorkloadItem`, web `addExtraWork` and row-minute editors simply create/modify `ProjectWorkItem.minutes`. A 120-minute lab at 2x therefore incorrectly becomes 60 minutes of lab time, plus unintended extra study allowance. The existing native controls are not missing; their semantics need correction.

- Add optional backward-compatible work classification (e.g. course/video vs independent study/lab/exam) and a user-editable per-row study allowance override. Preserve `minutes` and `completedMinutes` as listed/base duration, separate actual time and earned history. Existing rows with absent classification must retain legacy course behavior. No arbitrary per-row estimates.
- Only playback-adjust course/video rows. Independent timed work uses its own estimates at 1x and receives no automatic course allowance. Define per-item versus per-section override semantics explicitly: avoid applying section overhead once per detailed lesson, and do not double-count a row override and section default. Expose explicit none/zero override and sensible inherited default. Keep known partial completion credit valid.
- Distinguish course item count/runtime completion from overall workload-weighted completion; lab/exam rows must not change CCNA's 334-course-item denominator. Show workload % and course item progress distinctly, including estimated status where partial aggregates lack exact completed minutes. Provide required weekly as well as daily workload, forecast/shortfall, and existing historical pace without implying it predicts exam success.
- Implement the same validation/formulas in Go `ProjectWorkItem`/`ProjectPlan.valid`, Swift and JS. Maintain bounds on item counts, durations, total workload and wire size. Introduce stable optional row IDs for new typed/override metadata if needed; preserve older aggregate/detailed rows and identities on import. Extend `preserveProjectSettings` or compatible merge to preserve new per-row metadata on legacy edits, using unambiguous stable IDs/row identity only. Reject/review ambiguous legacy replacements rather than guessing by array index. Preserve explicit resets, conflict review and history. Do not force the paused Linux client to understand new fields.
- `ProjectPlan.tsv`, `parse`, `projectTSV`, `parseProjectTSV` currently serialize 5/6-column rows only. Update round-trip format deliberately (legacy accepted; versioned extension for new metadata or a lossless separate structured editor). Do not let routine completion toggles, file imports, or `RecordEditor` draft serialization erase new metadata. Update `reviewDescription` and browser conflict rendering accordingly.

### C2. Preserve actual CCNA data, import and completion

Use existing `docs/examples/ccna-course.tsv`; no new screenshot or external account needed. It was not changed relative to `DayOS 3.zip`. Expected baseline: 40 sections, 47 data rows (39 aggregate rows + 8 exact Section 4 lesson rows), 334 course items, 22 completed, 2,574 listed minutes; 116 credited minutes and 2,458 left. Sections 1–3 complete, Section 4 4/8; next is Lesson 23, 10 minutes. Section 40's 7 minutes were provisional. Do not fabricate missing lesson runtimes, a deadline, or exam estimates. At 1x + 30 minutes per unfinished section, 37 unfinished sections add 1,110 minutes → 3,568 minutes (59h28m); eight weeks at five days/week is illustrative, not a fixed deadline.

- Existing `RecordEditor` file import assigns `planText = contents` directly; browser file import confirms replacement but is not a safe merge. Make initial import easy, and make later imports default to reviewed merge rather than silently replacing progress. Preserve existing completion, precise lesson data, metadata/overrides and history. Use `ProjectPlan.mergeCourseSections` / web counterpart for section summaries, extend to detailed TSV import: replace an aggregate with verified detailed rows only if totals and credited progress reconcile; otherwise show explicit review. Never duplicate rows. Preserve independent workload. Destructive replacement requires explicit review/confirmation.
- Keep existing section disclosure/check-off, add/edit independent workload controls and milestones. Native `ProjectDetailView.swift` currently uses unguarded `.keyboardType(.numberPad)` in two places although the source targets macOS too; guard these modifiers with `#if os(iOS)` or use a shared platform-appropriate numeric field. This is a source-level portability issue, not a claimed build result.
- Review saving row-minute edits with exact `completedMinutes` (avoid losing known credit) and stale-row edits. `ProjectDetailView.canChange` and web editor save checks should reject blocked, purged, changed or recovered records without dropping drafts. Web currently checks revision and queued/conflicts; compare complete current draft base as needed, including same-revision local changes. Keep task/record identity and sync behavior.
- Milestones already use project-linked tasks with source `DayOS milestone`; native and web controls exist. Make course completion separate from project/certification completion. Ensure Home Active projects filters in `TodayView` and web `app.js` do not hide an unfinished certification solely because all workload rows are complete; retain when open milestones or explicit project completion are outstanding. Never auto-complete a project at 100% course. Preserve milestone dates and existing schedules on edits; avoid cleanup silently erasing active milestone state. Keep certification checkpoints user-created (course, labs, Anki, review, practice exams, passing exam) with optional dates, not generated fake estimates.
- Keep the current Projects row progress indicators and Home link. Web Home must navigate to Projects and then open course editor, with checkboxes/counters and save. iOS Projects accessible through the third Academics/Projects tab; make Home link and generic Create Project discoverable, no extra top-level tab. Keep course rows out of the global Tasks list; only approved study blocks and explicit linked tasks/milestones appear there. Use compact native interface.
- Preserve `ProjectStudyScheduler.slots` / web allocator and server `validateStudyBooking`: use commitments across all profiles, respect approved study-day mask and daily capacity, deduct reserved time once, account for all-day/date/timezone behavior, revalidate proposed batches on Save and reject overlaps instead of silently overwriting. Review any change to metrics so workload completion and forecast feed the existing scheduler; do not build a new calendar engine.

### C3. Web reminder and creation parity (confirmed incomplete)

In `backend/web/app.js`, `completionCheck`/completion action rendering calls `taskDialog(r, true)` for Postpone; task rows expose only a fixed Snooze 1 hour / Unsnooze. `followUp` uses the snooze timestamp **only if it is in the future**, whereas Swift uses any valid stored timestamp. `appleCopyFields` and recurrence form still display “Approve Apple copy”. `index.html` / app.js general creation form still uses generic direct `newRecord`.

- Replace reminder Postpone with a dedicated quick/custom time dialog that writes only `reminderSnoozedUntil` via existing mutation/outbox; retain explicitly labeled work rescheduling separately. Use the same effective-time semantics as Swift, even after snooze expires. Cancel no changes; completion and delete honor existing safeguards. Refresh Home completion checks, conflict fields, and next reminder display. No pretending browser is an iOS notification provider.
- Add Calendar/Reminder/Project type-specific creation using existing eventDialog/taskDialog/openProjectPlan. Context-specific links remain direct. Simplify optional fields with native HTML disclosure; retain recurrence and existing drag/edit behavior. Use clear Apple destination terminology everywhere relevant. Browser may request publication on a configured Apple writer, but cannot inspect local EventKit authorization. Only default on if an existing safe synchronized capability/preference authorizes manual writes; otherwise explicitly request approval. No default approval for generated/imported content or existing originals. No live Apple operation from web.

## 5. Recommended implementation order

1. Review existing models and define the synchronized reminder/alarm and project row schema. Agree on explicit clear versus omitted fields, backwards compatibility and legacy fingerprints before editing clients.
2. Finish notification routing and reminder snooze behavior, including all entry points and safe mutation handling. Finish native creation UI using the existing editor and routes.
3. Implement bounded Apple saved-alarm reconciliation, reusing the existing provider-link identity and conflict policy. Do not force unsupported native notification snooze semantics.
4. Complete project workload classification, overrides, import merging, milestones and progress semantics. Update Swift, Go and browser together rather than leaving inconsistent formulas or serializers.
5. Finish browser reminder and creation parity and review the integrated source for stale edits, conflicts, history retention and preservation of unknown fields. Leave Linux unchanged.
6. Update relevant integration/API/project documentation and `CLAUDE.md`. Return the source tree and change list. Do not execute tests or builds; document any unverified assumptions and unresolved provider limitations.

## 6. Integration ownership and source-only completion report

Lead developer: establish the wire contract first, then implement and integrate workstreams A/B/C. Own `backend/sync.go`, `backend/project_plan.go`, shared record conflict/purge compatibility and coordinate `Record.swift`, `AppStore.swift`, `RecordEditor.swift`, `TodayView.swift` to prevent overlapping edits. Consolidate all `backend/web/app.js` changes under Workstream C. No changes to Linux. Use a single native presentation route policy, a single effective reminder-time calculation per language and a single planner model per language. Do not refactor unrelated features.

When finishing source work, inspect the combined changes against the contracts above. Report actual remaining source gaps, not a generic “final review” or arbitrary percentages. No tests, builds, compilation, release, commit, deployment, or live data operations; state these were not performed. Do not claim 100% provider behavior: an Apple transient notification snooze is not established as a persisted EventKit alarm update. Native/platform runtime remains unverified by explicit owner instruction.

Update relevant `docs/API.md`, `docs/INTEGRATIONS.md`, project/reminder release notes and canonical/discovery skills if the source contract changes. Update only the relevant current-state section in `CLAUDE.md`: actual modified files, implemented behavior, exact outstanding work, explicit Linux pause and no-test/no-build/no-deploy constraints. Retain prior history. If stopping, explicitly record all development paused until authorized, with shared files left intact. Keep the user-facing final report compact: feature | source status | concrete remaining gap. No more implementation estimates for files unless asked; if requested, label judgment and separate from verification.

### Claude source session — 2026-12-04

Source edits only. Zero tests, builds or executions were performed. `frontend/linux/` is unchanged and the CCNA fixture is unchanged. The full status and file list are in `CLAUDE.md`.
