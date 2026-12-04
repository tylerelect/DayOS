# Sync reconciliation and responsiveness handoff

Based on the supplied DayOS 3(3) source snapshot. No live host, user Apple account, production workspace, commit or deployment was accessed or changed.

## Implemented

- The server acknowledges equivalent stale mutations without replacing authoritative metadata; exact no-op writes do not advance record revisions. Incremental conflict reconciliation preserves evidence, marks equivalent/duplicate/already-applied proposals resolved, and retains genuine edits, completion history, Apple review decisions and pins. Reversed proposals are not treated as identical.
- Native queued-operation counts and unresolved review counts are separate. One cached workspace projection supplies native badges and lists. The web uses the same categories, including Apple review records, with its status now beside the DayOS title on the left.
- Native sync freezes bounded FIFO batches of distinct records before sending, preserves immutable attempted IDs and durable receipts, and rebases only unattempted successors after acknowledgment. Cache diff/JSON preparation runs off the main actor with generation checks. SwiftData transactions remain on their owning actor. Calendar imports match immutable snapshots off-main and persist bounded chunks.
- Paired Calendar imports pull the server first. Provider-scoped external IDs and occurrence anchors exclude device-local account IDs for shared calendars. Local-only calendars remain separate. A unique, unchanged legacy match can retain its existing record ID. Ambiguous scopes, potential duplicate imports and missing identity information require review; no bulk deletion of existing records is attempted. Calendar copy reconciliation and existing Apple write guards are retained.
- Browser launches on macOS require explicit opt-in, including an explicit CHROMIUM executable. Browser-free regression tests are registered in tests/check.sh.

## Validation on the extracted source

- Swift 6.2.1 on Linux: 81 tests in 12 suites passed, including a synthetic 10,000-event cross-device reimport with zero new operations, legacy migration, duplicate scopes, local-only separation and batch receipt durability. This is not a device performance benchmark.
- Go unit tests, vet and race tests passed with Go 1.23.2 in a temporary compatibility copy whose go.mod alone was changed for that test. The delivered go.mod remains Go 1.27.4. The isolated HTTPS/process/restore smoke also passed in that copy. Its restore fixture now changes the title each time because no-op writes no longer advance revisions.
- Twelve browser-free JavaScript regression scripts passed, including the new conflict counts/header test. Python browser-driver tests (3) passed without launching a browser. Native Swift source syntax parsing and portable APIClient typechecking passed.
- Not run: Apple SDK compilation, SwiftData runtime, Maestro/EventKit, Playwright/Chrome, GTK/Cargo runtime, govulncheck, or profiling on actual Apple devices. Provider labels and external IDs are not universally stable. Distinct accounts with identical visible labels or events without usable identifiers can require manual identity review. Concurrent first imports from two devices are not an atomic server-side provider-identity claim; stable identifiers cover common cases, but ambiguous historical duplicates remain for review. EventKit enumeration and SwiftData writes may still affect UI responsiveness.

## Installation and remaining verification

Preserve local pairing files and credentials separately. Extract or compare the supplied source into a clean local working directory; do not replace uncommitted work blindly. Upgrade native and server code together after reviewing and backing up the workspace. No source change can clean up the existing server conflicts until the updated backend is running and clients pull its results. Do not clear the database or pending queues. First verify synthetic cross-device imports and conflict counts, then profile large queues on an isolated iOS device. Run the current Go toolchain, Apple SDK and applicable browser tests before deploying.

## Full-stack source follow-up (unverified)

A narrow explicit revision-pinned task/event conversion request is supported for synced, unlinked manual records. Cross-kind stale conflicts retain submitted evidence but only server choice is permitted, followed by a fresh conversion. Approved study changes and conflict resolution are revalidated; optional studyTimeZone pins new bookings. Individual batch receipts and legacy rejection recovery remain limitations. See docs/API.md.
