#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -gt 0 && ! ( $1 == --ocr && $# == 1 || $1 == --capsules && $# -le 2 ) ]]; then
    echo "Usage: ./test.sh [--ocr | --capsules [image]]" >&2
    exit 2
fi
mkdir -p .build/modules .build/tmp
export TMPDIR="$PWD/.build/tmp"
common=(-O -swift-version 5 -module-cache-path .build/modules
        Sources/Scope.swift Sources/Detector.swift Sources/Fixture.swift Sources/Text.swift)
if [[ ${1:-} == --capsules ]]; then
    shift
    swiftc "${common[@]}" Sources/Voice.swift Tests/CapsuleFixtures.swift -o .build/capsule-fixtures
    .venv/bin/python3 - "$@" <<'PY'
import subprocess
import sys

subprocess.run([".build/capsule-fixtures", *sys.argv[1:]], check=True, timeout=120)
PY
    exit
fi
swiftc "${common[@]}" Tests/OverlayFixtures.swift Tests/Fixtures.swift -o .build/fixtures
.build/fixtures
if [[ ${1:-} == --ocr ]]; then
    exit 0
fi
.venv/bin/python3 -m unittest -v voice_tests
swiftc "${common[@]}" Sources/Voice.swift Tests/Pipeline.swift -o .build/pipeline
.build/pipeline
swiftc "${common[@]}" -D SAMPLE_UI_TEST Sources/Voice.swift Tests/SpeechCancellation.swift -o .build/speech-cancellation
.build/speech-cancellation
