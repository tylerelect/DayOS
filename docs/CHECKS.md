# DayOS validation report

The following historical review passes were performed before the original packaging; `tests/check.sh` reproduces the executable checks. Environment: Linux x86-64, Go 1.23.2, Swift 6.2.1, system SQLite, Node, OpenSSL. Neither Apple SDKs/Xcode nor Proxmox the DayOS container are accessible in this environment.

1. **Behavior:** Go unit tests cover idempotent mutation retries, reused operation IDs with different payloads, conflict creation, stale conflict choices, 80 concurrent writes, incremental cursor paging, tombstones, reopen/persistence, integrity checks, authentication/validation, web asset security headers, and mocked TickTick import/conflicts. Swift Testing covers coalescing offline writes, durable encoding, retry-with-new-edit, conflict preservation, stale forms/responses, and reset preserving the outbox.
2. **Security/concurrency/static:** Go vet and race detector; Swift source parser and full typecheck of portable API client; Swift core compiled and tested with Swift 6; JS syntax, Bash syntax. Reviewed TLS trust/redirect handling, parameterized SQL, bounded inputs, token storage, root-owned executable and non-root service, no plaintext off-loopback HTTP, no remote AI writes, no HTML injection through user data (textContent). Changed cache to per-record rows with an atomic explicit save; fixed an initially incorrect date formatter call and mutation-ID reuse behavior. Apple-specific SwiftData/SwiftUI/FoundationModels/EventKit/Vision code could not be typechecked against Apple's SDK.
3. **Process-level integration:** real Go process over HTTPS using a generated private CA and matching IP certificate; trusted TLS succeeds, untrusted certificate fails, unauthorized API reads return 401; embedded assets/CSP available, retry is idempotent, stale edit becomes conflict, selected version and conflict history survive process restart. A browser end-to-end test is included but could not run here: Chromium blocked the local navigation with `ERR_BLOCKED_BY_ADMINISTRATOR`. The web JS passed syntax and its routes were served, but DOM interactions are not verified.

This is not a formal security audit, performance benchmark, or production certification. Provider imports tested only with mocks or code review. No live credentials or user's personal data were used.

## macOS validation — 2026-11-30

- Xcode 27.2 built both unsigned application targets against the macOS and iOS SDKs. The iOS app's generated Info.plist includes the supported iPad orientations for multitasking.
- The full `bash tests/check.sh` suite passed using Go 1.27.4, including 13 Go tests, nine Swift Testing cases, static and race checks, and a real loopback HTTPS server restart. Source and binary `govulncheck` v1.10.0 found no known vulnerabilities in this Mac build.
- The browser smoke test passed using Playwright and Chrome on a synthetic HTTPS server. It checked oversized input recovery, task creation and completion across two tabs, literal HTML display, conflict resolution, and restart persistence.
- Physical-device pairing, native offline synchronization across devices, Apple and provider integrations, Debian advisory scanning, and actual the DayOS container deployment and recovery still need acceptance testing.

## Restore regression coverage

The HTTPS smoke test makes a SQLite backup, restarts the server, restores the older database, and advances it until the same revision numbers are in use. It checks that the old checkpoint fails on pull, mutation, and conflict resolution, and that a reviewed edit can be submitted on the new history. The browser smoke test keeps its tabs open across a restore and verifies that a pending edit remains available for explicit review. Shared Swift tests cover legacy cache migration and rejection of stale comparison choices. On macOS, `bash tests/native_cache_smoke.sh` verifies that the actual SwiftData cache preserves attempted drafts and recovery decisions across process restarts using a temporary store.

## Acceptance checklist on your real devices

- [ ] Run install-host.sh on Proxmox, verify HTTPS health from host and Mac, ensure service is non-root and no public access. Verify firewall/Tailscale routing.
- [ ] Verify backup job and restore a test CT without overwriting the original. Protect backup and CA secrets. Leave copies on two upgraded native devices, make one offline edit, then restore an earlier database. Verify both devices enter Recovery and review and submit the pending edit. Relaunch the app during review and confirm the comparison survives.
- [ ] Generate Xcode project; build and run both Apple targets on current Xcode, check warnings. Install on actual iPhone/iPad. Check Keychain survives relaunch.
- [ ] Verify both native clients and web browser show the same task within a few seconds. Test offline edit, app termination while offline, reconnect, same-field conflict, delete versus edit, and same operation replay. Verify restart persistence.
- [ ] Test rejected edits in Recovery. A record the server rejects must remain reviewable while another record syncs.
- [ ] Enable background sync on a signed iPhone or iPad. Confirm the system schedules it, test expiry with an unsent edit, and confirm foreground sync resumes.
- [ ] Generate an Apple Intelligence overview on each eligible device. Verify permissions/model availability errors do not overwrite the existing overview. Request analysis from iPad/iPhone and approve it in DayOS on the Mac. Verify the result and source revisions sync back, then edit a source and check the changed source indicator. Confirm AI suggestions require approval.
- [ ] Import one calendar account and one small mailbox, then check event timezones, recurring events, duplicate handling, titles/notes, Mail Automation permission and folder mapping. Confirm auto-refresh behavior when foregrounded. No source deletion inference.
- [ ] Import a small sanitized ChatGPT export and one screenshot. Check OCR and source links. Inspect what data was synchronized before importing large archives.
- [ ] Authorize TickTick read-only and test one list. Complete one imported task in TickTick, remove a different task, and edit a third task in both apps. Verify explicit completion, preservation of the missing task, and conflict handling without provider writes. In a disposable TickTick list with publishing explicitly enabled, verify the preview, one created copy, and no duplicate on resubmission.
- [ ] Run browser smoke test on an unrestricted test environment: `python3 tests/browser_smoke.py` (Playwright and Chromium are development-only dependencies; optional CHROMIUM env var).
- [ ] Review actual resource usage and speed on your devices; test large imports, backoff behavior and storage retention. Fix any findings before trusting it with irreplaceable data.

## Self-hosting layout and security revision — 2026-11-30

Three review stages were rerun after the network/input hardening changes: Go tests (12 named tests, including five security regression tests), six Swift synchronization tests, static checks and race detector, and actual HTTPS/restart smoke checks passed. Security regression coverage is listed in [SECURITY.md](SECURITY.md). No live provider login, Apple Mail execution, Apple SDK build, or the DayOS container installation was performed. The Linux environment used Go 1.23.2 for compatibility testing; the production installer explicitly fetches current stable Go and gates deployment on real vulnerability scans. Network access to Go release/advisory servers was unavailable in this environment, so govulncheck and Debian advisory scanning were NOT verified here. The timer/install scripts were syntax-checked but require a real Proxmox/Debian run. Browser interaction test remains blocked as noted above. Do not mistake passing synthetic security regressions for a vulnerability-free system.

### Apple Calendar and Reminders acceptance (requires Apple hardware)

- Verify profile defaults show all; assign School, Work, and Personal records, then test each filter and School toggle.
- Create a DayOS Apple Calendar and Reminders list; enable global writers and approve one event series and one task series. Confirm no unapproved item is written and no personal calendar/list is touched.
- Create a scheduled task in web; verify one reminder appears with correct end time and an alert, and the mirror arrives on iPhone/iPad. Edit title/time in DayOS; verify no duplicate. Check off on iPhone; verify Mac, web and native clients show completion and heatmap increments after the writer syncs. Reopen in Reminders and verify DayOS reopens it.
- Change a reminder's actual due time; verify the corresponding DayOS session moves with the same duration and deadline. Test conflicting edits on both sides; verify status reports conflict and neither side is silently overwritten. Resolve by matching dates. Test an ordinary event does not get a reminder.
- Close DayOS before due time; verify the OS reminder alert arrives (account/notification settings permitting). Check off, reopen the writer, and verify sync. Test permission revocation and missing list; verify local fallback when enabled. Test deleting or unapproving a DayOS task leaves its Apple copy intact. Test moving/deleting a reminder does not delete DayOS data.
- Edit approved titles and schedules; verify matching linked items update without duplicates. Delete a DayOS series and confirm Apple copies remain. Test denied permissions, iCloud propagation, sleep, offline edits, time zones, all-day events/reminders, and OS snooze. Validate native builds with Xcode and physical devices; portable tests do not exercise EventKit itself.

## Current deployment evidence (2026-12-02)

The operator reported successful Go 1.27.4 deployment, Go tests, two clean vulnerability scans, TLS and HTTPS health, and confirmed the compiled binary version. Exact deployed commit not supplied. See [STATUS.md](../STATUS.md) for remaining work and [DEPLOYMENT.md](../DEPLOYMENT.md) for repeatable verification. Historical test records above are not fresh tests of the documentation-only archive.


For native UI changes follow [MAESTRO_TESTING.md](../MAESTRO_TESTING.md), including real simulator build/install, focused local Maestro flows and synthetic fixtures. No production data. User-requested test skips take precedence.


## Original Apple item reconciliation

Use synthetic Calendar events and Reminders on an authorized Apple test device. Edit one side, then change both sides and verify the conflict choice checks the latest Apple revision of the content. Try an individual occurrence, a moved all-day event, a read-only calendar and an unavailable list. Verify that a temporarily missing item stays in DayOS and can be removed only by confirming it individually. Confirm that an ordinary DayOS tombstone and an ignored suggestion do not cause Apple deletion.

### Calendar movement and permanent removal regression checks

`tests/calendar_move_web_test.cjs` exercises scheduled-task drop proposals, deadline preservation, duration and stale/queued/purged rejection without a browser. `tests/planner_ui_smoke.py` exercises actual browser drag and cancel when Playwright is available. `backend/purge_test.go` verifies tombstone redaction, rejection of stale mutations and copy-removal acknowledgments. `SyncTests` and `outbox_web_test.cjs` cover stale conflict/record replay. Run `./all_test` on a supported development host and use synthetic Apple items for provider acceptance.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

Synthetic acceptance: confirm a trash purge then tap Undo within five seconds, confirm a second purge and wait, verify stale revisions and linked items are rejected, test cutoff selection and opt-in completion retention, test offline/restart/retry and conflict/recovery in Linux with Cargo on Ubuntu. Do not use real Apple records.

### Test runner follow-up

`./all_test` runs portable Go, JavaScript and HTTPS tests independently of Swift installation. Only Swift-specific checks are skipped when Swift is unavailable. Install Playwright's Chromium with `python -m playwright install chromium`; no `CHROMIUM` override is needed when that browser is installed. `tests/test_browser_driver.py` covers browser discovery. `tests/purge_delay_web_test.cjs` checks the five-second purge scheduling and cancellation without a browser; `tests/planner_ui_smoke.py` additionally exercises the Undo UI against a synthetic server. See the current `DEV.md` and `FINAL_AUDIT.md` for commands and verification boundaries.

Full-stack follow-up adds regression source in PlannerTests.swift, project_plan_test.go and project_plan_web_test.cjs; none was executed. Owner should first compile on the supported native/Go toolchains, then run the focused and existing full checks in a synthetic workspace. See docs/IMPLEMENTATION_EVIDENCE.md for the remaining acceptance matrix.

### Claude source session — 2026-12-04 (not executed)

Claude ran none of these. Owner checks, in addition to the "Owner verification checklist" in `CLAUDE.md`:

- Drag a timed event to a new slot and save, including with an overlap confirmation.
- Event Move button from the calendar day list and Today rows: timed duration kept, all-day span kept, no snooze.
- Task start change: 1.5 h duration kept, 30 minutes default, midnight rollover, DST days.
- "Remind me at" on create and edit, including clearing a shown value and leaving a past value untouched.
- Booking results with a forced rejection: per-block Pending, Booked, Rejected with reason.
- Server reason visible in Recovery and after a rejected conflict resolve.
- EventKit: alarm refresh before write, managed-copy no-alarm message, all-day events ending 23:59:59.
- `go test ./...` in `backend` (needs tzdata), `swift test` in `frontend/Core`, and the web tests with node.
