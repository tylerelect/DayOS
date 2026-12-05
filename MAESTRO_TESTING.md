# Claude Code instructions — DayOS native UI verification with Maestro

**Apply this workflow to every native UI change.** A successful Swift compilation is not UI verification. Build and install the changed simulator app, then run focused Maestro flows covering the affected behavior. Keep user instructions such as “do not run tests yet” authoritative: in that case, prepare/update the flows but report them as unrun. Do not claim success without an actual passing run.

## Scope and safeguards

- Maestro is for the native iPhone/iPad app on a local Xcode simulator; Playwright covers the embedded browser UI. For native macOS or unsupported simulator APIs, use XCUITest or an explicit manual local verification. Go and DayCore tests cover correctness that UI automation cannot prove.
- Use a dedicated disposable iOS 26-or-newer simulator, with synthetic planner records and a local, temporary HTTPS test server/database when pairing is necessary. Never use the user's production server, real token, private tasks, Apple accounts, or Mac analysis data in a test. Do not upload screenshots or test data to Maestro Cloud. Do not erase the user's simulator or Keychain.
- Preserve `frontend/Sources/LocalPairing.plist` in the user's working tree; it is private and may contain a live credential. Build testing copies from a separate sanitized checkout without this file or `.dayos.local.env`. Never print credentials. Verify no production endpoint is configured in the simulator. Do not change Git or deploy without explicit instruction.
- Use existing icon assets before adding new icons; consult Lucide when an asset is missing. Keep accessibility identifiers stable and meaningful. Use identifiers instead of pixel coordinates, add identifiers to new controls and provide descriptive VoiceOver labels.

## Install once (on Mac)

Use current Xcode with an installed iOS Simulator runtime and Java 17 or newer. Check the official [Maestro installation guide](https://docs.maestro.dev/maestro-cli/how-to-install-maestro-cli) for prerequisites. Install only if missing and authorized:

```bash
java -version
brew tap mobile-dev-inc/tap
brew install mobile-dev-inc/tap/maestro
maestro --version
xcodebuild -version
xcrun simctl list devices available
```

Use `maestro hierarchy` or Maestro Studio locally to inspect actual accessibility selectors. Do not silently skip a missing selector or replace a substantive assertion with a screenshot.

## Build and install the actual changed app

From the sanitized repository root, select a dedicated simulator UDID from `simctl list devices available`. Set `SIM_UDID` manually and verify it is not a personal data-bearing simulator. Use a temporary derived-data path outside the repo:

```bash
: "${SIM_UDID:?Select the dedicated test simulator UDID}"
DD=$(mktemp -d /tmp/dayos-maestro.XXXXXX)
# Simulator-only identity for Keychain. Keep these entitlements out of device builds.
python3 - "$DD/Simulator.entitlements" <<'PYTHON'
import plistlib
import sys

identity = 'DAYOSTEST0.local.dayos.ios'
with open(sys.argv[1], 'wb') as output:
    plistlib.dump({'application-identifier': identity, 'keychain-access-groups': [identity]}, output)
PYTHON
xcrun simctl boot "$SIM_UDID" || xcrun simctl list devices booted
xcrun simctl bootstatus "$SIM_UDID" -b
xcodebuild -project frontend/DayOS.xcodeproj \
  -scheme DayOS-iOS -configuration Release \
  -destination "platform=iOS Simulator,id=$SIM_UDID" \
  -derivedDataPath "$DD" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  CODE_SIGN_ENTITLEMENTS="$DD/Simulator.entitlements" build
APP="$DD/Build/Products/Release-iphonesimulator/DayOS-iOS.app"
test ! -e "$APP/LocalPairing.plist" || exit 1
test -d "$APP" || exit 1
xcrun simctl install "$SIM_UDID" "$APP"
export MAESTRO_CLI_NO_ANALYTICS=1
maestro --device "$SIM_UDID" test tests/maestro/home-menu.yaml
maestro --device "$SIM_UDID" test tests/maestro/settings.yaml
maestro --device "$SIM_UDID" test tests/maestro/calendar-category.yaml
maestro --device "$SIM_UDID" test tests/maestro/task-priority.yaml
# Run on an empty synthetic task list. The flow creates and removes its own task.
maestro --device "$SIM_UDID" test tests/maestro/delete-task.yaml
```

If the synthetic simulator shows a Calendar permission prompt, dismiss it for the Home and Settings flows. Exercise permissions separately for the Apple integration scenarios. If DayOS shows Keychain error -34018, confirm Xcode built the app with the simulator-only entitlements above.

Stop after a failed build; do not run tests against an older installed app. Regenerate the Xcode project with `xcodegen generate` from `frontend/` when source files or project configuration change, if authorized. For Mac changes also build the `DayOS-macOS` scheme. The included smoke flows are starter flows, not a comprehensive tested suite; inspect and adjust them against the real accessibility hierarchy on first execution. Launch without `clearState` or `clearKeychain`. On a dedicated synthetic fixture, establish a known starting screen before each flow.

## Required focused scenarios after each relevant change

| Area | Required actual interactions |
|---|---|
| Home | Verify visible numbered due/scheduled/calendar icons; overdue only with overdue data, red plus text. Tap each part of the count strip; assert that the same labeled menu opens, then select a label and inspect the matching records. Verify heatmap and returning Home. |
| Navigation | Open Settings, Theme, Conflicts, Recovery, Recently Deleted, import pages and back navigation; verify native badge changes and independent tab stacks. Pull to refresh and verify sync status. |
| Recurrences | Seed historical recurring data. Verify a silently prefilled category and Needs review warning; save Reviewed, reopen, verify persistence. Test dirty back/Discard and failed save retention. Ignore then restore; confirm deletion separately; verify unaffected records and no automatic Apple writes. |
| Apple copies | In a synthetic Apple integration environment verify event→Calendar and task/habit→Reminders defaults, destination override, date handling, explicit approval and named DayOS destination. Existing linked copies must not be duplicated. Simulator limitations require a separate authorized native integration check. |
| Original Apple items | Use a dedicated test account or local simulator calendars and lists. Import a timed event, all-day event, recurring occurrence and dated original reminder. Edit Apple and DayOS separately, then both before refreshing. Try a stale conflict choice, a denied permission and a read-only calendar. Confirm a DayOS deletion only on synthetic linked items. Verify bulk review leaves recurring Apple Reminders series intact until the separate whole-series confirmation. Remove one item from Apple and verify DayOS lists it for individual review before applying a tombstone. Check that neighboring occurrences and unlinked items survive. Edit one Calendar occurrence, then separately edit this and future occurrences and verify the prior occurrence stays intact. Complete a repeating reminder through DayOS, then verify the prior completion remains when EventKit exposes the next occurrence. |
| Mac analysis | Use a temporary server and simulated worker states; queued/offline/available/busy/processing/completed/failed/timed out/cancelled. Verify duplicate protection, retry and cancellation, request history, stale result rejection and explicit Mac approval. Never send real input to a model. |
| Appearance | Check light/dark/custom colors, compact and large devices, portrait/landscape where applicable, Dynamic Type and scroll behavior. Use screenshots as supporting evidence. |
| Planner | Verify conflict values, unscheduled reschedule without extend, delete confirmation at the intended row, and duplicate project title disambiguation. |

Add or update focused YAML flows for the particular change in `tests/maestro/`. Use `assertVisible`, `assertNotVisible`, text/ID selectors, `scrollUntilVisible`, and screenshots where appropriate. Avoid arbitrary sleeps. If a flow needs fixtures, document how to create synthetic records and start the test server; don't hard-code secrets or depend on the user's data. Existing starter YAML is intentionally minimal until first Mac execution.

## EventKit recurrence fixture

Use the same dedicated simulator with local Calendar and Reminders storage and no Apple account. Run from the repository root. The fixture has a separate bundle identifier, requires a simulator, checks for local EventKit sources, and creates and removes its own named lists. It checks the 21-day lookback and two-year lookahead as well as recurrence behavior. The Calendar-copy fixture now also checks timezone-independent all-day fingerprints, imported title/notes and exclusive end dates, preservation of the Apple alarm and link, both concurrent versions, the durable Apple review entry, stale-choice rejection, each explicit resolution choice, unsupported recurrence preservation, committed-copy readback, duplicate-link deletion refusal, restoration after correcting a duplicate, unambiguous copy deletion, and recurring-copy deletion refusal. These checks are prepared but have not been executed for this source-only revision. Its app entry point replaces DayOS only in a temporary copy.

```bash
: "${SIM_UDID:?Select the dedicated test simulator UDID}"
fixture=$(mktemp -d /tmp/dayos-eventkit.XXXXXX)
mkdir -p "$fixture/frontend"
rsync -a --exclude LocalPairing.plist --exclude .build \
  frontend/Sources frontend/Core frontend/project.yml frontend/DayOS-macOS.entitlements "$fixture/frontend/"
cp tests/fixtures/AppleRecurrenceFixture.swift "$fixture/frontend/Sources/DayOSApp.swift"
python3 - "$fixture" <<'PYTHON'
from pathlib import Path
import plistlib
import sys

root = Path(sys.argv[1])
project = root / "frontend" / "project.yml"
project.write_text(project.read_text().replace(
    "PRODUCT_BUNDLE_IDENTIFIER: local.dayos.ios",
    "PRODUCT_BUNDLE_IDENTIFIER: local.dayos.eventkitfixture"
))
identity = "DAYOSTEST0.local.dayos.eventkitfixture"
(root / "Fixture.entitlements").write_bytes(plistlib.dumps({
    "application-identifier": identity, "keychain-access-groups": [identity]
}))
PYTHON
(cd "$fixture/frontend" && xcodegen generate)
xcodebuild -project "$fixture/frontend/DayOS.xcodeproj" \
  -scheme DayOS-iOS -configuration Release \
  -destination "platform=iOS Simulator,id=$SIM_UDID" \
  -derivedDataPath "$fixture/build" CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=- \
  CODE_SIGN_ENTITLEMENTS="$fixture/Fixture.entitlements" build
APP="$fixture/build/Build/Products/Release-iphonesimulator/DayOS-iOS.app"
test -d "$APP" && test ! -e "$APP/LocalPairing.plist" || exit 1
xcrun simctl install "$SIM_UDID" "$APP"
MAESTRO_CLI_NO_ANALYTICS=1 maestro --device "$SIM_UDID" test tests/maestro/apple-recurrence.yaml
```

## Complementary checks

- Web: use Playwright on an isolated HTTPS Go instance, verifying default dark mode, the toggle immediately left of sync status, reload persistence, shared icons, Home count menu, settings and recurrence dialogs, and Mac request states. Update the existing `tests/planner_ui_smoke.py` and other browser smoke scripts for changed labels/selectors. Do not use Maestro in place of the browser suite.
- Backend: `cd backend && go test ./... && go vet ./...` and `go test -race ./...` in the supported Go environment; include cancellation, duplicate claims, stale result, timeouts, and conflict/recovery checks.
- Core: `cd frontend/Core && swift test` when the required Swift toolchain is installed.
- `bash tests/check.sh` is the existing portable baseline; follow `docs/CHECKS.md` and `CLAUDE.md`.
- After authorized verification, report the exact commands, test names, results, failures, and skipped checks. Distinguish build, static analysis, simulated UI, real device/provider testing. Keep logs/screenshots local and redact private data.

Official references: [iOS support](https://docs.maestro.dev/get-started/supported-platform/ios), [CLI commands](https://docs.maestro.dev/maestro-cli/maestro-cli-commands-and-options), [launchApp](https://docs.maestro.dev/reference/commands-available/launchapp).

## Follow-up acceptance: calendar movement and Trash

On a synthetic paired workspace, drag a timed event, an all-day event and a scheduled task in an hourly Calendar view. Confirm that the editor shows the proposed move, Cancel leaves the revision unchanged, and Save preserves the task deadline and duration. Test a stale revision while the editor is open. In Recently Deleted, confirm permanent removal of a synthetic unlinked item; sync a second client and verify it cannot restore the redacted ID. Test an acknowledged linked Apple copy and a blocked pending removal separately. Never run against personal calendars or backups. The Linux preview should hide purged items. Run `./all_test` using the required Go toolchain and native SDKs; record any unavailable checks.


## Retention and Linux editing revision

- Recurrence removal preserves completed occurrences and elapsed calendar events by default. Only the series and unfinished/upcoming records are selected for removal.
- Recently Deleted offers five-second Undo before a purge request. Closing the client before the delay expires cancels the local intent. Bulk cleanup has the same delay; stale revisions, unsynced edits and linked-item restrictions can block removal. The server retains minimal tombstones and history checkpoints. Backups and unsynchronized devices may still contain copies.
- Settings → Storage cleanup: choose a cutoff (creation date for deleted records). Completed-task history is optional and off by default; it uses completion date, skips active repeating templates and linked Apple items. Explicit server compaction runs SQLite VACUUM/checkpoint, potentially requiring extra free space and temporarily blocking sync. Synced phone caches replace content with tombstones; physical SwiftData file shrinkage is not guaranteed.
- Linux adds native GTK record editing, task completion, scheduling, project/priority controls, Apple destination fields, soft deletion/restoration, delayed purge, conflict choices, private durable journal, recovery archive and storage settings. Existing Luna appearance is retained. Full Linux feature parity and Cargo/GTK runtime verification remain outstanding. Apple actions still require an authorized Apple device.

Synthetic acceptance: confirm a trash purge then tap Undo within five seconds, confirm a second purge and wait, verify stale revisions and linked items are rejected, test cutoff selection and opt-in completion retention, test offline/restart/retry and conflict/recovery in Linux with Cargo on Ubuntu. Do not use real Apple records.

## Additional owner-run acceptance (not executed)

Exercise `postpone-mode`, `postpone-amount`, `postpone-complete`, `postpone-delete` and `postpone-confirm-delete` in the new common form. Verify default notification reminder mode, direct 2-hour/3-day input, mode draft preservation, exact proposed interval, changed overlap confirmation, active session expiration, conversion review/cancel and unlinked protected copy. Existing flows may need updating for the new control layout; no Maestro run or flow update was performed.
