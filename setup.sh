#!/bin/bash
# Shared by the Finder installer and the standalone online speech setup.
set -euo pipefail

python_candidates() {
    if [[ -n ${PYTHON_BIN:-} ]]; then
        printf '%s\n' "$PYTHON_BIN"
    else
        type -aP python3.12 2>/dev/null || true
        printf '%s\n' /Library/Frameworks/Python.framework/Versions/3.12/bin/python3.12 \
            /opt/homebrew/bin/python3.12 /usr/local/bin/python3.12 "$HOME/.local/bin/python3.12"
    fi
}

compatible_python() {
    "$1" -I -B -c '
import ensurepip, platform, sys, venv
sys.exit(sys.version_info[:2] != (3, 12) or platform.machine() != sys.argv[1])
' "$(uname -m)" >/dev/null 2>&1
}

check_python() {
    local candidate directory
    while IFS= read -r candidate; do
        candidate=$(command -v "$candidate") || continue
        # A previously activated project environment must not bootstrap its own check.
        directory=$(cd -P "$(dirname "$candidate")" && pwd -P) || continue
        [[ "$directory/" != "$(pwd -P)/.venv/"* && ! "$directory" -ef .venv/bin ]] || continue
        if compatible_python "$candidate"; then
            python="$candidate"
            echo "Python 3.12: $python"
            return 0
        fi
    done < <(python_candidates)
    echo "Need Python 3.12 for $(uname -m) with venv and ensurepip. See README.md or set PYTHON_BIN to its path." >&2
    return 1
}

require_fresh_environment() {
    if [[ -e .venv || -L .venv ]]; then
        echo "Stopped: .venv already exists. Use a fresh folder, or Install.command --offline for a trusted runtime." >&2
        exit 1
    fi
}

finish_setup() {
    local status=$?
    if [[ "$status" != 0 && -n "$new_environment" ]]; then
        "$python" -I -B install_files.py withdraw-env "$new_environment" ||
            echo "Inspect .venv and the recovery folder before retrying." >&2
    fi
    # Only private build inputs and generated files belong here. No rollback
    # path ever moves anything from the project root back into staging.
    rm -R "$stage"
}

begin_setup() {
    # mkdir is exclusive. Only its owner registers cleanup.
    [[ ! -L .build ]] || { echo "Stopped: .build is a symlink." >&2; exit 1; }
    mkdir -p .build
    stage=.build/install-in-progress
    if ! mkdir "$stage"; then
        echo "An install may already be running. See README.md before retrying." >&2
        exit 1
    fi
    new_environment=""
    trap finish_setup EXIT
}

setup_speech() {
    "$python" -I -B install_files.py check || return 1
    mkdir -p .build/tmp || return 1
    export TMPDIR="$PWD/.build/tmp"
    # mkdir is exclusive and precedes all venv and pip writes.
    new_environment=$("$python" -I -B install_files.py new-env) || return 1
    "$python" -I -m venv .venv || return 1
    echo "Installing binary wheels into .venv using the PyPI index…"
    # --isolated alone still permits global and virtual-environment pip.conf files.
    PIP_CONFIG_FILE=/dev/null .venv/bin/python3 -I -m pip --isolated --require-virtualenv install \
        --index-url https://pypi.org/simple --disable-pip-version-check --no-cache-dir --only-binary=:all: \
        kokoro==0.9.4 misaki==0.9.4 transformers==4.57.6 || return 1
    "$python" -I -B install_files.py download
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
    cd "$(dirname "$0")"
    if [[ $# -gt 1 || ( $# == 1 && $1 != --check && $1 != --verify ) ]]; then
        echo "Usage: [PYTHON_BIN=path/to/python3.12] ./setup.sh [--check | --verify]" >&2
        exit 2
    fi
    check_python
    case "${1:-}" in
        --verify) "$python" -I -B install_files.py verify ;;
        --check) "$python" -I -B install_files.py check ;;
        *)
            "$python" -I -B install_files.py check
            require_fresh_environment
            begin_setup
            setup_speech
            ;;
    esac
fi
