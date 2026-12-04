#!/usr/bin/env bash
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d "${TMPDIR:-/tmp}/dayos-check.XXXXXX")
trap 'rm -rf -- "$work"' EXIT
cd "$root/backend"
echo 'PASS 1 — Go behavior and Swift synchronization unit tests'
go test -count=1 ./...
if command -v swift >/dev/null 2>&1; then
    (cd "$root/frontend/Core" && swift test --scratch-path "$work/swift")
else
    echo 'SKIP Swift unit tests: Swift toolchain unavailable.'
fi
echo 'PASS 2 — static analysis, races, syntax and portable Swift client'
go vet ./...
go test -race -count=1 ./...
node --check web/app.js
node --check web/recurrence.js
node --check web/ocr.js
node --check web/project-planning.js
node "$root/tests/recurrence_web_test.cjs"
node "$root/tests/token_storage_test.cjs"
node "$root/tests/theme_web_test.cjs"
node "$root/tests/outbox_web_test.cjs"
node "$root/tests/sync_conflict_web_test.cjs"
node "$root/tests/calendar_move_web_test.cjs"
node "$root/tests/purge_delay_web_test.cjs"
node "$root/tests/ticktick_web_publish_test.cjs"
node "$root/tests/progress_web_test.cjs"
node "$root/tests/project_links_web_test.cjs"
node "$root/tests/project_plan_web_test.cjs"
node "$root/tests/source_project_link_web_test.cjs"
node "$root/tests/ocr_web_test.cjs"
for f in "$root"/deploy/*.sh; do bash -n "$f"; done
if command -v swift >/dev/null 2>&1 && command -v swiftc >/dev/null 2>&1; then
    find "$root/frontend/Sources" -name '*.swift' -print0 | xargs -0 swiftc -frontend -parse
    modules=$(cd "$root/frontend/Core" && swift build --scratch-path "$work/swift" --show-bin-path)
    if [[ -e "$modules/Modules/DayCore.swiftmodule" ]]; then modules="$modules/Modules"; fi
    [[ -e "$modules/DayCore.swiftmodule" ]] || { echo 'DayCore module missing after swift test' >&2; exit 1; }
    swiftc -typecheck -swift-version 6 -I "$modules" "$root/frontend/Sources/Data/APIClient.swift"
else
    echo 'SKIP Swift syntax and API client typecheck: Swift toolchain unavailable.'
fi
echo 'PASS 3 — end-to-end process-level TLS, restart and protocol checks'
python3 "$root/tests/api_smoke.py"
