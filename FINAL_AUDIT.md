# Feature audit — 2026-12-03 follow-up

Status describes the inspected source, not a promise of production acceptance. Percentages are rough implementation-and-verification judgments, not measured coverage. **Partial** means some requested behavior exists but gaps or acceptance checks remain. **Unverified** means implementation or behavior has not been established by the checks listed below.

| Requirement | Status | Evidence and remaining work |
|---|---|---|
| Apple Calendar | Partial (80%) | Original links, baselines, edits, confirmed deletion, recurrence scopes, permission checks and conflict review exist. Import covers 21 days back and two years forward. Enabled Calendar sync now also runs during eligible iOS background refresh when full access is already granted; its timing is controlled by iOS. Provider identifier changes, read-only/denied access and real-account synchronization need device testing; future-series edits can affect occurrences beyond the checked window, now disclosed in the editor. Oversized event text is left unchanged; confirmed missing originals acknowledge removal. |
| Apple Reminders | Partial (70%) | Original-list import, edit, completion, due dates and confirmed deletion are implemented. Confirmed missing originals and successful copy removal now acknowledge removal; real providers, failure recovery and recurring reminder behavior need device acceptance. |
| Home | Partial (90%) | Heatmap, numbered shortcut menu, completion checks and suggestions exist. Full accessibility and device interaction matrix remains unverified. |
| Calendar views | Partial (85%) | Month, day, multi-day, week and list views, all-day rows, overlaps and event editing exist. Dragging a timed event, scheduled task or all-day event opens its proposed change for review in native and web hourly views; task deadlines remain unchanged. Original Apple edits require an enabled writer and eligible writable source. Drag interaction needs simulator testing. |
| Tasks | Partial (85%) | Create, edit, complete, postpone, priority, scheduling and deletion controls exist. Tasks sharing a deadline are ordered by priority; full device and multi-client acceptance remains unverified. |
| Academics and Projects | Partial (80%) | Subjects, assignments, study sessions, project choices and source labels exist. Full device and board acceptance remains unverified. |
| Recurring activities | Partial (80%) | Suggested category, review, repeat controls, ignore/restore, Apple destination and deletion consent exist. Real provider series and deletion cases need device acceptance. |
| Mac analysis | Partial (75%) | Worker, request state, cancellation, retry, expiry and history exist. Real paired-Mac availability, worker recovery and end-to-end diagnostics remain unverified. |
| AI | Partial (80%) | Local generation, saved results, evidence gating and explicit suggestion approval exist. Hardware model and full acceptance tests remain unverified. |
| Integrations | Partial (75%) | Calendar, Reminders, TickTick token configuration, ChatGPT import and local OCR are present. Live TickTick and real provider/OCR tests remain unverified. |
| Inbox and Sources | Partial (80%) | Imports, editor, project selection and duplicate disambiguation exist. Complete live source coverage remains unverified. |
| Synchronization | Partial (80%) | Durable queues, status, conflicts, recovery and authentication exist and have portable tests. Full multi-device and real-provider acceptance remains unverified. |
| Settings | Partial (85%) | Integration and theme pages, workspace links and badges exist. Full native UI acceptance remains unverified. |
| Appearance | Partial (90%) | Presets, custom RGB, theme modes and contrast checks exist. Full Dynamic Type, device and accessibility acceptance remains unverified. |
| Trash | Implemented; acceptance pending (90% judgment) | Revision-checked permanent removal, redacted tombstones, scrubbed resolved conflicts and receipts, stale-client protection and native/web controls are present. Linked Apple removal and referenced completion history can block removal. Real multi-device acceptance remains. |
| Navigation | Partial (85%) | Independent iPhone navigation paths and adaptive layouts exist. Full iPad, Mac and device acceptance remains unverified. |
| Website | Partial (80%) | Sync, planner, settings, recurrence, conflicts and responsive styling exist. Web scheduled-task dragging and purge controls are present. Full feature parity and browser/device acceptance are not established. |
| Go backend | Partial (85%) | Persistence, validation, authentication, synchronization and request processing have unit, race and process checks. A source vulnerability scan found no known vulnerabilities; production load remains unverified. |
| Linux frontend | Partial; editing source implemented | Revisioned create/edit/complete/delete/restore, pending writes, conflict choices, recovery archive and retention controls exist. Cargo/GTK compilation and UI testing remain unavailable; advanced platform parity is outstanding. |
| Documentation | Partial (80%) | Integration and testing instructions updated for this revision. Older release notes are historical and not a substitute for current device acceptance. |
| Testing | Partial (75%) | On 2026-12-03, `./all_test` passed on macOS: Apple SDK builds, Go tests and race checks, 66 Swift tests, process checks, and three Playwright smoke flows. Maestro and `govulncheck` were skipped; Linux compilation, real providers and physical devices remain unverified. |
| Source and testing guide | Partial (90%) | Current source and Maestro guide are in the repository. The existing source archive is stale and is not a delivery artifact. |

Calendar copy follow-up: task title and notes edits can now be imported when the Apple copy's schedule and recurrence match the DayOS baseline. Schedule changes still require review. A synthetic EventKit fixture was added; this follow-up has not yet been built or tested.

The original Apple calendars and lists are not accessed by the Go server. Apple operations require an authorized Apple device. No live server, real account or production data was used for these checks.

The Source editor's project picker reads DayOS records whose kind is `project` or `subject`. TickTick imports each accessible project as a separate `project` record keyed by its TickTick ID. Two entries named “Reminders” can therefore be distinct records with the same title; the picker shows source and, when needed, an ID suffix to distinguish them. The names alone do not establish which provider created a particular entry.

## Follow-up verification (current archive)

- Swift 6.2.1: 65 tests passed in 10 suites; native Swift syntax parsing passed. Apple SDK/Xcode type checking is not available here.
- JavaScript syntax and Node regression checks passed (including new scheduled-task drop test and purge replay protections); background-runner and Linux asset checks passed.
- Go 1.23.2: backend unit tests and vet passed in an isolated compatibility copy with only the temporary `go.mod` requirement lowered. The shipped `go.mod` remains Go 1.27.4. `./all_test` stopped at this toolchain gate. No claim of current-toolchain/race/process/security-scan acceptance.
- Playwright was attempted but Chromium blocked the synthetic `https://fixture.test/` navigation with ERR_BLOCKED_BY_ADMINISTRATOR. Actual drag interactions remain unverified.
- Linux Cargo, Apple devices/SDK, real Apple providers, live TickTick, MLX and physical device checks were not available. No deployment or production data changes.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

Verification for this revision: 66 portable Swift tests passed, Go tests and vet passed in a temporary Go 1.23 compatibility copy (delivery still requires Go 1.27.4), Node syntax/regressions and Linux asset checks passed. Xcode, Maestro, Rust/Cargo compilation, Playwright and real provider acceptance were not run. Do not treat source-level Linux implementation as verified full parity.

## Test runner and build-fix follow-up (2026-12-03)

- The supplied main archive already contains the correction to `EKEvent.timeZone` in `AppleCalendarExport.swift`. The operator's subsequent Mac test log reports both Apple SDK builds and 66 Swift tests passing, Go race/behavior checks, JavaScript regressions, SwiftData restart and process-level TLS checks passing. This is evidence for the supplied revision, not a fresh Apple SDK build of this archive.
- `all_test` now runs the Go and web suite even without Swift; only Swift-specific checks are skipped. Browser tests discover Playwright-managed Chromium or a system browser, with explicit `CHROMIUM` overrides validated. Browser fixtures now model the Apple worker's acknowledgement and check the five-second purge delay, Undo and stale rejection. A standalone Node regression tests the delay and session/recovery guards.
- Rewritten `DEV.md` included with platform-specific build, testing and dependency instructions. Browser selection unit checks, Node regressions, Python/shell syntax, Linux asset and background-runner checks passed locally. The portable Go/Swift suite passed with a temporary Go 1.23.2 compatibility copy (including race, vet and HTTPS/restart checks); shipped Go version remains 1.27.4. Current-host Xcode, Cargo/GTK, live providers, Maestro and vulnerability scan are unavailable. Playwright navigation failed with ERR_BLOCKED_BY_ADMINISTRATOR; browser UI acceptance remains open.

## Mac browser-test follow-up (2026-12-03)

The operator logs confirm both Apple builds, 66 Swift tests, Go unit/race checks, JavaScript regressions, TLS/restart tests, SwiftData persistence and the Playwright synchronization test passed. Planner UI smoke stopped on outdated Apple recurrence text and, in a subsequent local run, an immediate-purge status assertion. This archive includes the corrected recurrence assertion and the five-second purge/Undo test with fixture request counting and server-conflict checks. Python syntax and archive integrity were verified; the full corrected Playwright run, vulnerability scan, Maestro and Linux build remain unverified. No application source changed in this packaging revision.

## Current full test run — 2026-12-03

`./all_test` passed on macOS with the local Playwright environment and Chrome. It included macOS and iOS SDK builds, Go tests and race checks, 66 Swift tests, process and persistence checks, and browser smoke flows. Maestro was skipped because no dedicated synthetic simulator was selected; `govulncheck` was unavailable. Cargo/GTK builds run only on Linux in this script. Real Apple and TickTick integrations, Mac AI processing, physical devices, and full UI parity remain unverified. Earlier entries below describe historical runs and do not override this result.

## Follow-up verification — 2026-12-03

After the Calendar copy, Reminders status, notification, task, and web changes, macOS and iOS SDK builds, Go checks, 66 Swift tests, process checks, and browser synchronization passed. The full script stopped on an outdated heatmap selector; the corrected planner Playwright flow then exposed a mobile overflow, which was fixed. The planner and theme browser flows passed separately after that fix. The entire script was not rerun after the final CSS change. Maestro, live provider acceptance, and Linux GTK compilation remain outstanding.


## Source-only EventKit review — 2026-12-03

The operator requested source inspection and implementation only. No tests, builds, validation scripts, smoke checks, or simulator fixtures were run in this session. The preceding results remain historical evidence for earlier revisions, not verification of the changes below.

- The failing Calendar-copy fixture already read `app.records` (the pending-edit overlay). The bridge read `state.allRecords` too, but its divergent-copy path only reported a transient status rather than persisting a review. Absolute-midnight all-day fingerprints could disagree with date-only records across timezones, and a long-lived EventKit store could expose cached objects. Source changes address these risks; the precise runtime cause remains unconfirmed.
- Calendar copies use civil-date fingerprints with legacy recognition, refreshed EventKit reads, persistent copy review metadata, pinned explicit choices, bounded comparisons and conservative manual review for unsupported changes. Original-item bridges do not consume copy decisions. The synthetic fixture now compares both stores and both resolution choices rather than relying only on status text. Full Apple values remain in Calendar, not duplicated into a second server record; simultaneous independent changes are not automatically merged.
- Notification refreshes are fenced by the setting generation; disabled or obsolete callbacks cannot write new task actions or repopulate notification stamps. Web review fixes cover stale TickTick previews, recovery mismatches, explicit title/details, invalid completion dates, accessible/disambiguated source links and pending project records. All four existing new web regression scripts are referenced in `tests/check.sh`.
- Estimated implementation (judgment, not measured verification): Calendar copy review 90%; fixture coverage 90%; notification controls 90%; native postpone 95%; web progress/project/source links 95%; web TickTick publishing 90%; test registration/documentation 95%; Linux GTK editing/parity 75% (not modified). Previously reported builds, 66 Swift tests, browser flows and five Maestro flows are prior operator evidence. EventKit remains unresolved until rerun; Linux GTK/Cargo, real providers, Mac analysis, physical devices and vulnerability scanning remain open. Copy review uses shared existing fields; older clients and Linux presentation need follow-up review before relying on cross-client resolution.

### Second source-only pass

Re-read the working diffs, fixture, pending overlay, original/copy bridge boundaries, web actions and regression registration. A changed Calendar copy blocking deletion now creates a persistent review instead of a transient status. TickTick publish reservations now reject unresolved server conflicts and Apple review records under the server lock; the existing synthetic Go regression includes these cases. Neither change was executed or verified at runtime. Full provider values remain in their respective stores; old clients, Linux review presentation, and provider-side races remain acceptance risks. No tests, builds, validation scripts, simulator sessions, deployment, commits or ZIP updates were performed.


## Focused completion and portable validation

The operator subsequently requested implementation and validation of web progress/heatmap, source/project linking, and Calendar copy reconciliation. Changes: a shared completion projection and accessible 12-by-7 grid; stable-ID project/subject picker and linked-record disclosures; stale source and removed-target guards; pure Calendar-copy decision policy; field-preserving EventKit writes, manual review for missing/ambiguous copies and invalid schedules, comparison previews and normalization guard. The isolated fixture additionally checks a newer DayOS edit invalidates a pending choice; the browser fixture exercises duplicate project/subject names and source linking.

Executed on Linux: all 67 DayCore tests in 11 suites passed (Swift 6.2.1); all 12 standalone JavaScript regression scripts passed, including the focused web behavior tests and TickTick eligibility; JavaScript syntax, changed Swift source parsing and planner Python syntax passed. No Apple SDK typechecking, EventKit fixture, Maestro, full Playwright browser run, Go server test suite, Linux GTK build or production access was performed in this follow-up.

Estimated source implementation (judgment): web progress and heatmap 100% for the specified scope; web source/project linking 100% for the specified scope; Calendar copy reconciliation 95%, with provider normalization, recurrence identity, alarm preservation and actual concurrent-edit handling requiring isolated EventKit verification. These are not acceptance or coverage percentages. No commit, deployment or source ZIP update.


### Final Calendar copy hardening

The last focused source pass uses bounded EventKit predicates, refuses ambiguous/detached series candidates, requires a saved matching anchor for writes to an existing recurring copy, re-reads committed copies before acknowledging saves, and uses the same identity checks for deletion. A single record deletion cannot remove a recurring series implicitly; manual series review is required. The fixture includes duplicate deletion refusal and a corrected-link deletion round trip, and a recurring-copy deletion guard. Implementation estimate: 100% of the specified conservative reconciliation and review policy; Apple SDK compilation and actual provider behavior remain unverified. A missing or unsupported copy still needs manual correction; cross-process EventKit changes between a read and a write cannot be made transactional with DayOS.

Validation of this final hardening pass: Swift parser only, plus patch applicability; the new fixture cases have not been executed.
