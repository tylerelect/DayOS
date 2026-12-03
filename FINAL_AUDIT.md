# Feature audit — 2026-12-03

Status describes the inspected source, not a promise of production acceptance. Percentages are rough implementation-and-verification judgments, not measured coverage. **Partial** means some requested behavior exists but gaps or acceptance checks remain. **Unverified** means implementation or behavior has not been established by the checks listed below.

| Requirement | Status | Evidence and remaining work |
|---|---|---|
| Apple Calendar | Partial (80%) | Original links, baselines, edits, confirmed deletion, recurrence scopes, permission checks and conflict review exist. Import covers 21 days back and two years forward. Enabled Calendar sync now also runs during eligible iOS background refresh when full access is already granted; its timing is controlled by iOS. Provider identifier changes, read-only/denied access and real-account synchronization need device testing; future-series edits can affect occurrences beyond the checked window. |
| Apple Reminders | Partial (70%) | Original-list import, edit, completion, due dates and confirmed deletion are implemented. Real providers, failure recovery and recurring reminder behavior need device acceptance. |
| Home | Partial (90%) | Heatmap, numbered shortcut menu, completion checks and suggestions exist. Full accessibility and device interaction matrix remains unverified. |
| Calendar views | Partial (85%) | Month, day, multi-day, week and list views, all-day rows, overlaps and event editing exist. Dragging a timed event, scheduled task or all-day event opens its proposed change for review. Original Apple edits require an enabled writer and eligible writable source. Drag interaction needs simulator testing. |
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
| Trash | Partial (50%) | Tombstones can be restored. Permanent removal from the workspace is not implemented. |
| Navigation | Partial (85%) | Independent iPhone navigation paths and adaptive layouts exist. Full iPad, Mac and device acceptance remains unverified. |
| Website | Partial (80%) | Sync, planner, settings, recurrence, conflicts and responsive styling exist. Complete feature parity and all controls have not been established. |
| Go backend | Partial (85%) | Persistence, validation, authentication, synchronization and request processing have unit, race and process checks. A source vulnerability scan found no known vulnerabilities; production load remains unverified. |
| Linux frontend | Partial (90%) | Rust source remains present; feature work is deferred. An isolated Cargo toolchain was installed, but Cargo check requires GTK development libraries and pkg-config. Rustfmt check reported existing formatting differences. |
| Documentation | Partial (80%) | Integration and testing instructions updated for this revision. Older release notes are historical and not a substitute for current device acceptance. |
| Testing | Partial (65%) | Portable Go/Swift/security/process checks, selected Playwright flows, iOS/macOS builds and synthetic Maestro flows ran. Further testing is paused at the user's request. Real-provider, full-screen matrix and physical-device testing remain outstanding. |
| Source and testing guide | Partial (90%) | The working tree is authoritative and the testing guide is available. No current source archive is maintained. |

The original Apple calendars and lists are not accessed by the Go server. Apple operations require an authorized Apple device. No live server, real account or production data was used for these checks.

The Source editor's project picker reads DayOS records whose kind is `project` or `subject`. TickTick imports each accessible project as a separate `project` record keyed by its TickTick ID. Two entries named “Reminders” can therefore be distinct records with the same title; the picker shows source and, when needed, an ID suffix to distinguish them. The names alone do not establish which provider created a particular entry.
