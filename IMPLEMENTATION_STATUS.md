# DayOS 3 — implementation handoff

Source update: native Home counted plan menu, recurrence review and deletion, Apple destination selection, settings and sync indicators, Mac analysis server lifecycle and client UI, web UI refresh, and Codex Maestro instructions. The embedded website ships in `backend/web/` and requires rebuilding the Go service to update. Native apps must be rebuilt separately.

## Verification status

- JavaScript syntax checked with `node --check` on `backend/web/app.js` and `backend/web/recurrence.js`.
- Swift sources parsed with `swiftc -frontend -parse`; this is not an Xcode build or type check.
- Changed Go files parsed/formatted by `gofmt`.
- No automated tests or native builds executed, following the user's earlier instructions. No production changes or Git operations.
- Maestro flows are starter templates, not validated against an actual simulator. Browser interaction, Go compilation/tests, Xcode builds and Apple integration verification remain outstanding.

## Behavior and boundaries

- Remote Mac analysis uses the existing local MLX path with explicit Mac approval. No paid AI service is introduced. Cancellation prevents stale publication, but does not terminate underlying MLX computation. A lease lapse becomes a failed request; retry is explicit. Expiration is evaluated by status/analysis commands rather than an independent daemon.
- Deletion removes DayOS records and approved, linked DayOS-owned Apple copies when the authorized integration syncs; original unrelated/imported Apple items are not deleted. Existing linked copies keep their destination to avoid duplicates.
- Browser multi-record recurrence changes are saved together in a remembered browser's durable journal; individual server mutations are revision-checked, not one server-wide transaction. A remembered session is required for that operation. Browser Apple controls do not grant device EventKit permissions.
- Private pairing plist, local env, generated builds and personal metadata are excluded. Preserve your existing private files when applying the source. If you use the local pairing plist, regenerate the Xcode project in your own checkout to include it as appropriate.

See `MAESTRO_TESTING.md`, `docs/API.md` and `docs/INTEGRATIONS.md`.

## Follow-up UI consistency revision

- Native and browser recurrence review now use labeled repeat choices and separate activity, schedule, Apple integration, decision and evidence controls. Unknown/low-confidence schedules remain unconfirmed rather than displaying a blank raw rule field. Existing custom rules are preserved.
- Existing series dates are retained and can be explicitly edited; native screens also use localized timestamps, clearer navigation labels and fewer empty Home sections.
- Follow-up static checks: JavaScript syntax and Swift source parsing passed. Shared core compilation was reported during the revision; Xcode type checking, simulator/device UI checks and automated test suites remain outstanding. This is a targeted consistency pass, not a verified audit of every screen.
