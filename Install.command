#!/bin/bash
# One local build for a fresh checkout. Never launch the reader or change access.
set -euo pipefail
cd "$(dirname "$0")"

fail() {
    echo "Stopped: $*" >&2
    exit 1
}

mode="${1:-}"
case "$mode" in
    ""|--check|--offline) ;;
    *) fail "Usage: ./Install.command [--check | --offline]" ;;
esac
[[ $# -le 1 ]] || fail "Choose one mode."
echo "Skydive Voice • $PWD"
app="Skydive Voice.app"
[[ ! -e "$app" && ! -L "$app" ]] || fail "$app is already here. Use a fresh folder to avoid replacing it."
[[ -w . ]] || fail "Move the whole source folder to a writable local folder."
for file in build.sh finish-bundle.sh setup.sh install_files.py Info.plist Artwork/DrawIcon.swift models.sha256 requirements.txt \
            Sources/{App,Detector,Live,Reader,Scope,Text,Voice}.swift voice.py voice_tests.py; do
    [[ -f "$file" && -s "$file" ]] || fail "Missing $file. Extract the complete source folder first."
done
[[ -x finish-bundle.sh ]] || fail "finish-bundle.sh is not executable. Use a source copy that preserves executable modes."
source ./setup.sh
[[ $(uname -s) == Darwin && $(uname -m) == arm64 ]] || fail "Use an Apple silicon Mac in native mode. Intel builds are unverified."
version=$(sw_vers -productVersion)
[[ ${version%%.*} -ge 14 ]] || fail "macOS 14 or later is required. Found $version."

# Report both common missing prerequisites in one pass, before any downloads.
ready=true
if ! xcode-select -p >/dev/null 2>&1 || ! xcrun --find swiftc >/dev/null 2>&1 ||
   ! xcrun --find swift >/dev/null 2>&1 || ! sdk=$(xcrun --sdk macosx --show-sdk-version) ||
   [[ ! $sdk =~ ^([0-9]+)\.([0-9]+)(\.[0-9]+)?$ ]] ||
   (( BASH_REMATCH[1] < 14 || (BASH_REMATCH[1] == 14 && BASH_REMATCH[2] < 2) )); then
    echo "Install or update Apple Command Line Tools (xcode-select --install) or Xcode with a macOS 14.2+ SDK." >&2
    ready=false
fi
check_python || ready=false
[[ "$ready" == true ]] || fail "Finish the prerequisites in README.md and run Install.command again."
for tool in swiftc swift plutil iconutil codesign xattr curl; do
    command -v "$tool" >/dev/null || fail "Missing $tool. Check the Apple tools and your PATH."
done
"$python" -I -B install_files.py check
if [[ "$mode" == --offline && ! -x .venv/bin/python3 ]]; then
    fail "Offline mode needs a trusted local .venv from setup.sh."
fi
if [[ "$mode" == --check ]]; then
    echo "Local prerequisites found. Downloads, compilation and speech have not been tested."
    exit 0
fi

if [[ "$mode" != --offline ]]; then
    require_fresh_environment
    echo "This builds a locally signed app here and sets up .venv and models in this folder."
    echo "pip uses the PyPI index with pip configuration files disabled. Every package has a fixed version"
    echo "and is checked against the SHA-256 hashes in requirements.txt. Downloads may use redirects and CDNs."
    echo "Kokoro files come from a fixed Hugging Face revision and are checked against 12 SHA-256 hashes."
    echo "Setup creates a fresh .venv and may replace damaged model files. It preserves existing environments."
    echo "Allow several GB of free space. Review THIRD_PARTY.md before continuing."
    printf 'Build and download now? [y/N] '
    read -r answer && [[ "$answer" == [yY] || "$answer" == [yY][eE][sS] ]] || fail "Cancelled before setup."
fi

# Keep incomplete bundles out of the way and never overwrite an existing app.
begin_setup
# A second installer may have finished while this one waited for consent.
[[ ! -e "$app" && ! -L "$app" ]] || fail "$app is already here. Leaving the app and speech files alone."
if [[ "$mode" == --offline ]]; then
    "$python" -I -B install_files.py offline-env
    compatible_python .venv/bin/python3 || fail "Offline mode needs a compatible Python 3.12 environment."
    "$python" -I -B install_files.py verify
else
    require_fresh_environment
fi
echo "Building and checking the local ad hoc signature…"
cp -R Sources Artwork Info.plist build.sh finish-bundle.sh "$stage/"
/bin/bash "$stage/build.sh" || fail "Build or signing failed. Check the Apple tools and use a local, unsynced folder."
if [[ "$mode" != --offline ]]; then
    [[ ! -e "$app" && ! -L "$app" ]] || fail "$app appeared during the build. Leaving it alone."
    setup_speech || fail "Speech setup failed. Check the error above, disk space, network and wheel availability. Rerun to retry."
fi
echo "Testing ten voices without playing sound…"
mkdir -p .build/tmp
export TMPDIR="$PWD/.build/tmp"
.venv/bin/python3 -I -B voice_tests.py VoiceTests.test_offline_voice_selection ||
    fail "Local speech failed. Check Python, the model files and the error above."
"$python" -I -B install_files.py place "$stage"
echo "Ready. Double-click $PWD/$app"
echo "Keep the folder together. Reading starts once screen recording is allowed. Click the waveform icon for permission help."
