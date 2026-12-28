#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 0 ]]; then
    echo "Usage: ./build.sh" >&2
    exit 2
fi
app="Skydive Voice.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" .build/modules .build/tmp
export TMPDIR="$PWD/.build/tmp"
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" \
    -module-cache-path .build/modules Sources/{App,Detector,Live,Reader,Scope,Text,Voice}.swift \
    -o "$app/Contents/MacOS/SkydiveReader"
plutil -lint Info.plist
cp -X Info.plist "$app/Contents/"
./finish-bundle.sh "$app"
echo "$PWD/$app"
