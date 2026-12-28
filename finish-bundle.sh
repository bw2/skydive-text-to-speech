#!/bin/bash
# Shared final step for the regular and simulated UI builds.
set -euo pipefail
cd "$(dirname "$0")"
case "$1" in
    "Skydive Voice.app"|.SampleUI.app) app="$1" ;;
    *) exit 2 ;;
esac
(
    cd .build
    swift -module-cache-path modules ../Artwork/DrawIcon.swift
)
iconutil --convert icns .build/Artwork/SkydiveReader.iconset \
    --output "$app/Contents/Resources/SkydiveReader.icns"
# Some Documents folders add Finder metadata to new bundles, which breaks signing.
if xattr -p com.apple.FinderInfo "$app" >/dev/null 2>&1; then
    xattr -d com.apple.FinderInfo "$app"
fi
codesign --force --sign - "$app"
codesign --verify --strict "$app"
