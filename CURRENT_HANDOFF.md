# Current handoff — Apple sync remains unfinished

This archive combines the last UI consistency revision with the uploaded Rust Linux frontend under `frontend/linux/`. It does **not** implement the requested two-way Apple integration. Do not represent it as a completed Apple sync release.

## Highest priority: Apple data control
- Import original Apple Calendar events and Reminders with stable identity and source calendar/list metadata. Edit originals in place, not only DayOS-owned copies; do not create duplicates or overwrite original URLs/alarms unnecessarily.
- Reconcile edits and explicit deletions in both directions using durable last-synced baselines, conflict detection and recovery. Never infer deletion from permission loss, incomplete fetch, changed date window, or missing identifier alone. Respect read-only calendars and authorization. Distinguish occurrence and series scope.
- Confirm destructive actions, preserve offline mutations and unresolved conflicts, and ensure ignored recurrence suggestions never change Apple items. Surface pending Apple writes and errors in all clients. Apple operations execute on an authorized Apple device; web/Linux use the shared backend.
- Current blockers: `CalendarImport.swift` lacks original-item linkage; `AppleCalendarExport.swift` requires a writable DayOS calendar, approved records and DayOS URL for deletion; `AppleReminderBridge.swift` fetches only a writable DayOS list and only DayOS-linked items. The full reconciliation rewrite has not been made.

## Other requested work / regressions to verify
- Home heading retains counted icons for overdue (red, only if nonzero), due, scheduled and remaining calendar. Any count opens labeled shortcuts; selecting a labeled shortcut navigates. Keep the GitHub-style completion heatmap and remove empty sections and redundant suggested-action subtitle.
- Recurrence editor: auto-select category quietly, indicate unreviewed entries, allow changes, use labeled repeat and date controls rather than raw rule field, preserve existing dates. Reversible ignore vs explicit deletion; restore ignored suggestions later. Default events to Calendar and tasks/habits to Reminders, with selectable destination and appropriate dates. Review before bulk changes.
- Conflict cards must show actual changed fields and local times, not identical schedule ranges. Unscheduled tasks should reschedule directly; delete confirmation anchored to tapped row; pull-to-refresh imports then syncs. Project picker duplicate/ambiguous names need provenance labels and verification.
- Mac analysis: show waiting/processing/failure/timeout/completed status, heartbeat, cancellation, retry, diagnostics and history; prevent duplicate jobs and stale results. Verify on a paired Mac. Existing implementation uses explicit Mac approval and cancellation does not interrupt MLX computation.
- Settings: persistent top-left sync state without Wi-Fi icon; theme page; workspace conflict/recovery badges; organized Calendar, TickTick, Reminders and ChatGPT controls. Website parity: default dark mode, toggle left of sync indicator, refresh, native icon assets, Home/recurrence/settings features. Verify visual consistency across screens.
- TickTick: personal `tp_` API token is accepted as Bearer authentication; update outdated OAuth-first documentation. Live authentication not confirmed. Keep device pairing separate.
- Linux: preserve supplied Rust frontend in its own folder; feature parity and testing are deferred.
- Update relevant Markdown files (AGENTS, architecture, API, integrations, release notes, checks). Existing documentation describing DayOS-only Apple writes reflects current code, not desired behavior.
- Maestro guide included; use simulator UI flows for affected native screens, Playwright for web, backend/core checks when authorized. No new build or test run for this archive. No deployment or Git operations. Keep private pairing/environment files from local checkout.
