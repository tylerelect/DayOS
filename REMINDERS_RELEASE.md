# DayOS 0.2.1 — Apple Reminders integration

## Current notification changes

A notification body opens task actions. Postpone opens a separate reminder-time picker and stores the selected time independently of the task deadline and scheduled work. The selected time syncs between DayOS clients. Supported DayOS-created Apple Reminders copies reconcile a single absolute alert with the DayOS snooze after the authorized writer syncs. Ambiguous alarm layouts require review. Supported nonrecurring original reminders now have separate saved-alarm reconciliation in source; unsupported alarms require manual review; divergent supported originals have explicit pinned conflict choices. Apple's notification Snooze action is not established as observable through EventKit. An Apple alert can still fire at its previous time while sync is pending or unavailable.

Use synthetic tasks to verify notification routing, recovery and deletion before relying on this change. The current revision has not been verified on an iPhone or with EventKit.

Based on DayOS 0.2 Planner. All existing source is retained; no server schema changes or token resets. New native EventKit integration, explicit opt-in, dedicated DayOS list, and per-device writer/alerts modes. DayOS task completion and scheduled follow-up time merge bidirectionally on the writer; native alerts fall back for unverified tasks. Ordinary events are excluded. Other Apple devices use the shared iCloud list and the DayOS revision feed; the web app receives task changes through that same feed.

See `docs/INTEGRATIONS.md` (Apple Reminders) for setup, privacy, conflict behavior and limitations. See `docs/CHECKS.md` for Apple-device acceptance steps. Keep one writer enabled to reduce duplication risks. Only actual Reminders due-date edits are synchronized, not notification snoozes that leave the stored date unchanged. A postponed task's academic deadline stays intact. Server heatmap dates reflect when completion was acknowledged by the server.

## Upgrade

Re-extract source, run `cd frontend && xcodegen generate`, then build the existing macOS and iOS schemes using the same signing identity. Install as an update; do not delete the existing app or local workspace. For this historical Reminders-only change, no backend reinstall was required if already running 0.2. Later cumulative updates include backend/web changes; use the existing updater in DEV.md for those. No deployment or live user data modifications performed.

## Verification

The portable `tests/check.sh` suite passed, including 26 Swift tests (five new reminder link/merge tests), Go unit/race/static checks, Swift syntax parsing, JavaScript syntax, portable API client type checking, and TLS/process-level recovery/sync tests. The new merge tests cover managed URL identity, completion/reopen, date shifts with preserved deadline, conflicting and independent edits, and minute-level normalization. Native EventKit API type checking, Xcode builds, iCloud round trips and actual notification delivery require Apple SDKs/devices, unavailable in this environment. Web Push and ActivityKit are not part of this patch. No guarantee of immediate iOS background sync or bug-free native behavior.


December 4 source follow-up: see `docs/IMPLEMENTATION_EVIDENCE.md` and `docs/INTEGRATIONS.md` for the current guarded actions, alarm baseline and conservative notification fallback. Historical verification does not cover this revision. No new tests or builds were run.

Follow-up source: native/browser conflict views can select or cancel a supported original saved-alarm decision, with revalidation by the writer. Work moves retain duration; only explicit extension changes it. Pending removals and stale async notification refreshes are guarded. No tests or builds performed.

## Full-stack source follow-up (unverified)

The native reminder and work postponement routes share a mode picker, separate drafts, relative minutes/hours/days and absolute dates. Relative days use local Calendar arithmetic (DST may adjust a nonexistent wall time); elapsed minutes/hours use seconds. Work extension is anchored to the saved end; reminder mode does not alter work. Browser reminder/work dialogs provide equivalent basic modes. See docs/IMPLEMENTATION_EVIDENCE.md for incomplete parity and provider limitations. No device/build checks were run.
