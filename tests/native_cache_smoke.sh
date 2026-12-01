#!/usr/bin/env bash
set -euo pipefail
[[ $(uname -s) == Darwin ]] || { echo 'SwiftData smoke test requires macOS'; exit 1; }
root=$(cd "$(dirname "$0")/.." && pwd)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export CLANG_MODULE_CACHE_PATH="$work/clang"
swiftc -swift-version 6 -emit-module -emit-library -module-name DayCore \
  "$root"/frontend/Core/Sources/DayCore/*.swift -o "$work/libDayCore.dylib"
swiftc -swift-version 6 -parse-as-library -I "$work" -L "$work" -lDayCore \
  -Xlinker -rpath -Xlinker "$work" \
  "$root/frontend/Sources/Data/APIClient.swift" "$root/frontend/Sources/Data/LocalCache.swift" \
  "$root/tests/native_cache_smoke.swift" -o "$work/native-cache-smoke"
for stage in seed recover review verify; do
  "$work/native-cache-smoke" "$stage" "$work/cache.store"
done
echo 'PASS: SwiftData preserves an attempted offline edit, recovery comparison, and reviewed resubmission across process restarts'
