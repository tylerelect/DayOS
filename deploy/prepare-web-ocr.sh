#!/usr/bin/env bash
# Explicit build-time step; never downloads OCR code or language files at runtime.
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
command -v npm >/dev/null || { echo 'Install Node.js/npm on a connected build machine first.' >&2; exit 1; }
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
cd "$work"
# Exact top-level versions; npm pack verifies registry integrity metadata. No package scripts run.
npm pack --ignore-scripts --fetch-retries=1 --fetch-timeout=30000 tesseract.js@7.0.0 tesseract.js-core@7.0.0 @tesseract.js-data/eng@1.0.0 >/dev/null
mkdir js core eng assets
# Extract only the known package archives, in separate temporary directories.
tar -xzf tesseract.js-7.0.0.tgz -C js
tar -xzf tesseract.js-core-7.0.0.tgz -C core
tar -xzf tesseract.js-data-eng-1.0.0.tgz -C eng
cp js/package/dist/tesseract.min.js js/package/dist/worker.min.js assets/
# Include each LSTM variant, including relaxed SIMD when the browser supports it.
for f in core/package/tesseract-core*.wasm.js core/package/tesseract-core*.wasm; do
    [[ -f "$f" ]] || continue
    cp "$f" assets/
done
[[ -s assets/tesseract-core-lstm.wasm.js && -s assets/tesseract-core-simd-lstm.wasm.js ]] || { echo 'Missing required WASM builds' >&2; exit 1; }
lang=$(find eng/package -type f -path '*/4.0.0_best_int/eng.traineddata.gz' -print -quit)
if [[ -z "$lang" ]]; then lang=$(find eng/package -type f -name 'eng.traineddata.gz' -print -quit); fi
[[ -n "$lang" && -s "$lang" ]] || { echo 'Missing English language model' >&2; exit 1; }
cp "$lang" assets/eng.traineddata.gz
for pair in js core eng; do
    license=$(find "$pair/package" -maxdepth 1 -type f -iname 'license*' -print -quit)
    if [[ -n "$license" ]]; then cp "$license" "assets/LICENSE-$pair.txt"; fi
done
printf '{"installed":true,"version":"7.0.0","languages":["eng"]}\n' > assets/available.json
# Update only after all assets have been prepared successfully.
install -d "$root/backend/web/ocr"
find "$work/assets" -maxdepth 1 -type f -exec cp {} "$root/backend/web/ocr/" \;
echo 'Local browser OCR assets prepared. Rebuild/redeploy DayOS to embed them.'
