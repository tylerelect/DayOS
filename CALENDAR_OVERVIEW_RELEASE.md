# DayOS 0.2.4 — Calendar and daily overview

## Changes

- Today has a deterministic plan built from synchronized records: overdue, due today, scheduled work, remaining calendar. It updates without invoking a model. Completed tasks are excluded and calendar events are counted separately from tasks. The web view refreshes at day changes or when plan membership changes.
- Saved AI analyses are separate from the live plan, with generation dates, a View overview reader, provenance and the saved suggestions. Existing historical output is preserved, not rewritten. Historical suggestions are available for explicit review rather than presented as current advice.
- Apple Foundation Models and local MLX now receive local times, a bounded upcoming calendar, concise planning instructions and an evidence contract. New suggested tasks require a supplied source ID and a matching quote; unsupported dates are cleared. The model still may interpret matching evidence incorrectly. No action is automatically created.
- Web and native calendar views support adding and editing events. Imported events are local overrides, protected by updated native imports. External calendars remain read-only; no Google/Outlook/iCloud writes. The original provider source is retained. There is not yet a reset-to-provider button. Old Apple clients must be updated to honor overrides.
- All-day events use optional `allDay` metadata and civil dates with an exclusive end. The hourly grid has a separate all-day strip. Legacy midnight-to-midnight events are heuristically classified until reimport or editing. Timed events use wall-clock positions on DST days; repeated fall-back hours share one grid hour. Tiny/zero-duration events receive a visible marker. Week view aligns to the beginning of the week; web uses Sunday and native uses locale settings.
- Calendar search filters its records; the browser no longer exposes a search input on views where it was ignored.
- No changes to cron, TLS, device tokens, security gates or database schema. New optional JSON fields are stored in the existing payload. Existing sources and records are not modified merely by installing the update.

## Verification

- 41 portable Swift core tests, including new all-day range, DST, daily plan and suggestion-evidence tests.
- Swift source syntax parsing and portable API-client typecheck.
- Chromium synthetic server interaction: live plan, older overview viewer, creating/editing timed and all-day events, preserved import override flag, prior recurrence/undo, task refresh, academic, OCR-preview and responsive checks.
- JS recurrence, remembered login, outbox and mocked OCR tests.
- Go unit tests, vet, race tests and real process-level HTTPS/recovery checks run in a disposable compatibility checkout with Go 1.23.2 because the release-required Go 1.27.4 is unavailable here. The packaged module and installer retain the 1.27.4 minimum. Do not deploy the compatibility build. Run the normal deployment tests and vulnerability gates on the target container.

## Install and remaining acceptance

Upload reviewed code to GitHub main, then run `/usr/local/sbin/dayos-daily-update` inside the DayOS LXC and hard-refresh Chrome. Rebuild both Apple app schemes from `frontend/` using `xcodegen generate` and Xcode. Verify that a manually edited imported event survives another EventKit import, that an all-day entry stays on the intended dates in a different time zone, and that generated output is concise on supported devices. These require Apple SDKs and real device/provider access, which were unavailable in the build environment. Browser tests use a synthetic API; no live deployment or exhaustive audit was performed. Earlier outstanding features and integration risks remain listed in STATUS.md.

## Full-stack source follow-up (unverified)

Busy interval normalization includes valid all-day spans and start-only tasks. Postpone and conversion previews distinguish separate records by ID and show intersections; manually approved overlap is still allowed. Existing original/provider identity handling is retained; proven-alias collapse and all drag/editor confirmation parity still need review. Event-specific alarms remain in Apple Calendar.
