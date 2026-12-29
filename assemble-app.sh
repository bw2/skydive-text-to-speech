#!/bin/bash
# Assemble an unsigned app: ./assemble-app.sh PATH.app [more swiftc arguments and source files]
set -euo pipefail
cd "$(dirname "$0")"
app="${1:-}"
[[ "$app" == *?.app ]] || { echo "Usage: ./assemble-app.sh PATH.app [swiftc arguments]" >&2; exit 2; }
shift
mkdir -p .build/modules .build/tmp
export TMPDIR="$PWD/.build/tmp"
./build-speech.sh
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -O -swift-version 5 -target arm64-apple-macos14.0 -module-cache-path .build/modules \
    Sources/{App,Detector,Live,Reader,Scope,Text,Updates,Voice}.swift "$@" -o "$app/Contents/MacOS/SkydiveReader"
cp .build/SpeechWorker "$app/Contents/MacOS/"
# -c clones the files, which takes no time and no extra space.
cp -cR .build/models "$app/Contents/Resources/"
plutil -lint -s Info.plist
cp -X Info.plist "$app/Contents/"
cp -X LICENSE.txt THIRD_PARTY.md "$app/Contents/Resources/"
# These libraries require their license texts in every copy.
library=.build/speech/checkouts/FluidAudio
mkdir "$app/Contents/Resources/Licenses"
cp -X "$library/LICENSE" "$app/Contents/Resources/Licenses/FluidAudio-LICENSE.txt"
cp -RX "$library/ThirdPartyLicenses/"{NemoTextProcessing-LICENSE.md,KokoroANE-v3} "$app/Contents/Resources/Licenses/"
(cd .build && swift -module-cache-path modules ../Artwork/DrawIcon.swift)
iconutil --convert icns .build/Artwork/SkydiveReader.iconset --output "$app/Contents/Resources/SkydiveReader.icns"
# Some copied files are read-only or private, but every user of a Mac has to be able to read the app.
chmod -R u+w,a+rX "$app"
# Some Documents folders add Finder metadata to new bundles, which breaks signing.
xattr -cr "$app"
