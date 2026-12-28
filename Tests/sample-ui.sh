#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# == 1 && $1 != --timing && $1 != --build-only ) ]]; then
    echo "Usage: ./Tests/sample-ui.sh [--build-only | --timing]" >&2
    exit 2
fi
mkdir -p .build/tmp .build/modules
export TMPDIR="$PWD/.build/tmp"
app=".SampleUI.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" -module-cache-path .build/modules \
    -D SAMPLE_UI_TEST Sources/*.swift \
    Tests/OverlayFixtures.swift Tests/CapsuleFixtures.swift Tests/SampleUI.swift -o "$app/Contents/MacOS/SkydiveReader"
sed 's/local.skydive.reader/local.skydive.reader.sampletest/g' Info.plist > "$app/Contents/Info.plist"
./finish-bundle.sh "$app"
nm -u "$app/Contents/MacOS/SkydiveReader" > .build/sample-ui-imports.txt
if grep -E 'AXIsProcessTrusted|AXMakeProcessTrusted|AXUIElement(Copy|Create|Set|Get)|CG(Request|Preflight)ScreenCaptureAccess|SCShareableContent|SCScreenshotManager|NSWorkspace' .build/sample-ui-imports.txt; then
    echo "Refusing to launch test with real Settings, permission, AX or screen calls" >&2
    exit 1
fi
if [[ ${1:-} == --build-only ]]; then
    exit 0
fi
if [[ ${1:-} == --timing ]]; then
    exec .venv/bin/python3 Tests/app_latency.py
fi
# Keep the control regression and the full voice sweep independently bounded.
.venv/bin/python3 - <<'PY'
import os
import subprocess
import sys

try:
    subprocess.run([".SampleUI.app/Contents/MacOS/SkydiveReader"], check=True, timeout=60)
    subprocess.run([".SampleUI.app/Contents/MacOS/SkydiveReader"], check=True, timeout=60,
                   env=dict(os.environ, TEST_VOICES="1"))
except subprocess.TimeoutExpired:
    sys.exit("FAIL Voice UI exceeded 60 seconds")
PY
