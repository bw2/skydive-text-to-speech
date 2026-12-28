#!/bin/bash
# Build an app for this Mac only. build-dmg.sh and build-app-store.sh build the apps for other people.
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 0 ]]; then
    echo "Usage: ./build.sh" >&2
    exit 2
fi
app="Skydive Text to Speech.app"
./assemble-app.sh "$app"
# With a certificate, macOS keeps the screen recording permission when the app is built again.
identity="Apple Development"
security find-identity -v -p codesigning | grep -qF "$identity" || identity=-
codesign --force --sign "$identity" "$app/Contents/MacOS/SpeechWorker"
codesign --force --sign "$identity" "$app"
codesign --verify --deep --strict "$app"
echo "$PWD/$app"
