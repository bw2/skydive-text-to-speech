#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
if [[ $# -gt 1 || ( $# == 1 && $1 != --timing && $1 != --build-only && $1 != --screenshot && $1 != --readme-picture ) ]]; then
    echo "Usage: ./Tests/sample-ui.sh [--build-only | --timing | --screenshot | --readme-picture]" >&2
    exit 2
fi
app=".SampleUI.app"
./assemble-app.sh "$app" -D SAMPLE_UI_TEST Sources/Fixture.swift Tests/{OverlayFixtures,CapsuleFixtures,SampleUI,StoreScreenshot}.swift
plutil -replace CFBundleIdentifier -string com.longfellowlabs.agentspeech.sampletest "$app/Contents/Info.plist"
codesign --force --sign - "$app/Contents/MacOS/SpeechWorker"
codesign --force --sign - "$app"
nm -u "$app/Contents/MacOS/SkydiveReader" > .build/sample-ui-imports.txt
if grep -E 'AXIsProcessTrusted|AXMakeProcessTrusted|AXUIElement(Copy|Create|Set|Get)|CG(Request|Preflight)ScreenCaptureAccess|SCShareableContent|SCScreenshotManager|NSWorkspace' .build/sample-ui-imports.txt; then
    echo "Refusing to launch test with real Settings, permission, AX or screen calls" >&2
    exit 1
fi
if [[ ${1:-} == --build-only ]]; then
    exit 0
fi
if [[ ${1:-} == --screenshot ]]; then
    mkdir -p fastlane/screenshots/en-US
    SCREENSHOT="$PWD/fastlane/screenshots/en-US/1.png" exec "$app/Contents/MacOS/SkydiveReader"
fi
if [[ ${1:-} == --readme-picture ]]; then
    README_PICTURE=1 SCREENSHOT="$PWD/Artwork/controls.png" exec "$app/Contents/MacOS/SkydiveReader"
fi
if [[ ${1:-} == --timing ]]; then
    exec python3 -B Tests/app_latency.py
fi
# Keep the control regression and the full voice sweep independently bounded.
python3 - <<'PY'
import os
import subprocess
import sys

try:
    subprocess.run([".SampleUI.app/Contents/MacOS/SkydiveReader"], check=True, timeout=90)
    subprocess.run([".SampleUI.app/Contents/MacOS/SkydiveReader"], check=True, timeout=60,
                   env=dict(os.environ, TEST_VOICES="1"))
except subprocess.TimeoutExpired:
    sys.exit("FAIL Voice UI took too long")
PY
