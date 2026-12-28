"""Validate the fixed Kokoro asset set and finish a local macOS installation."""

import ctypes
import hashlib
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import time


def model_files():
    """Reject malformed, missing, repeated or unexpected records before any writes."""
    for name in (".build", ".build/tmp", ".venv", ".venv/bin", ".venv/pyvenv.cfg",
                 "models", "models/voices", "models.sha256"):
        if Path(name).is_symlink():
            sys.exit(f"Stopped: {name} is a symlink. Use a fresh local folder.")
    expected = {"models/config.json", "models/kokoro-v1_0.pth"}
    expected.update(f"models/voices/{name}.pt" for name in (
        "af_heart", "am_michael", "af_bella", "af_jessica", "af_nicole",
        "af_sarah", "am_adam", "am_echo", "am_liam", "am_onyx"))
    assets = {}
    rows = Path("models.sha256").read_bytes().decode("ascii").removesuffix("\n").split("\n")
    for number, row in enumerate(rows, 1):
        record = re.fullmatch(r"([0-9a-f]{64})  (.+)", row)
        if not record or record[2] not in expected:
            sys.exit(f"Stopped: invalid or duplicate models.sha256 entry on line {number}.")
        expected.remove(record[2])
        path = Path(record[2])
        if path.is_symlink() or (path.exists() and not path.is_file()):
            sys.exit(f"Stopped: unsafe destination for {path}. Use a fresh local folder.")
        assets[path] = record[1]
    if expected:
        sys.exit("Stopped: incomplete models.sha256. Missing " + ", ".join(sorted(expected)))
    return assets


def checksum(path):
    with path.open("rb") as source:
        return hashlib.file_digest(source, "sha256").hexdigest()


def download_model(url, path, digest):
    """Retry interrupted transfers with a new output file and a new curl process."""
    with tempfile.TemporaryDirectory(dir=path.parent) as folder:
        for attempt in range(3):
            temp = Path(folder) / f"asset-{attempt}"
            try:
                with temp.open("xb") as output:
                    # Give up on a stalled transfer, not on a slow one. The model is over 300 MB.
                    subprocess.run(["curl", "-q", "-fsSL", "--proto", "=https", "--proto-redir", "=https",
                                    "--connect-timeout", "30", "--speed-limit", "1024", "--speed-time", "60",
                                    url], stdout=output, check=True)
            except subprocess.CalledProcessError:
                if attempt == 2:
                    raise
                time.sleep(2 ** attempt)
                continue
            if checksum(temp) != digest:
                sys.exit(f"Stopped: SHA-256 mismatch for {path}.")
            temp.replace(path)
            return


def check_models(download):
    """Use a private temporary directory on the target volume for each transfer."""
    revision = "f3ff3571791e39611d31c381e3a41a3af07b4987"
    for path, digest in model_files().items():
        if not path.is_file() or checksum(path) != digest:
            if not download:
                sys.exit(f"Stopped: missing or damaged model file {path}. "
                         "Run online setup in a fresh checkout. It refuses an existing .venv.")
            print(f"Downloading {path} from Hugging Face…", flush=True)
            path.parent.mkdir(parents=True, exist_ok=True)
            download_model(f"https://huggingface.co/hexgrad/Kokoro-82M/resolve/{revision}/{path.relative_to('models')}",
                           path, digest)
        print(f"{path}: OK")


def move_exclusively(source, destination):
    """Darwin renamex_np with RENAME_EXCL fails if any destination entry exists."""
    rename = ctypes.CDLL(None, use_errno=True).renamex_np
    rename.argtypes = (ctypes.c_char_p, ctypes.c_char_p, ctypes.c_uint)
    if rename(os.fsencode(source), os.fsencode(destination), 0x00000004) != 0:
        error = ctypes.get_errno()
        raise OSError(error, os.strerror(error), destination)


def identity(path):
    """Identify a directory entry itself, including a substituted symlink."""
    info = path.lstat()
    return f"{info.st_dev}:{info.st_ino}"


def withdraw(path, expected, label):
    """Keep everything moved from a public path outside all automatic cleanup."""
    if not os.path.lexists(path) or identity(path) != expected:
        print(f"{path} changed. Leaving its current location alone.", file=sys.stderr)
        return
    saved = Path(tempfile.mkdtemp(prefix=".Skydive-Voice-recovery-", dir=".")) / label
    move_exclusively(path, saved)
    if identity(saved) == expected:
        print(f"{path} withdrawn to {saved}. You can retry.", file=sys.stderr)
        return

    # A different item won the race between lstat and rename. Never discard it
    # or replace a third item that may have appeared at the original name.
    try:
        move_exclusively(saved, path)
    except OSError as error:
        sys.exit(f"Stopped: could not restore a substituted item at {path}. Preserved at {saved} ({error}).")
    sys.exit(f"Stopped: restored a substituted item at {path}.")


def check_offline_environment():
    """Check links before running tests with a trusted existing environment."""
    def inspect(folder):
        with os.scandir(folder) as entries:
            for entry in entries:
                path = Path(entry.path)
                if entry.is_symlink():
                    if (path.parent == Path(".venv/bin") and path.name in ("python", "python3", "python3.12")
                            and path.samefile(sys.executable)):
                        continue
                    sys.exit(f"Stopped: unexpected environment symlink {path}. Use a fresh checkout.")
                if entry.is_dir(follow_symlinks=False):
                    inspect(path)

    if Path(".venv").is_symlink() or not os.access(".venv/bin/python3", os.X_OK):
        sys.exit("Stopped: Offline mode needs a trusted local .venv from setup.sh.")
    inspect(".venv")


def place_app(stage):
    """Keep an open handle so the candidate inode cannot be recycled during verification."""
    app = Path("Skydive Voice.app")
    candidate = stage / app
    if candidate.is_symlink() or not candidate.is_dir():
        sys.exit("Stopped: missing or invalid staged app.")
    handle = os.open(candidate, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        info = os.fstat(handle)
        move_exclusively(candidate, app)
        try:
            subprocess.run(["codesign", "--verify", "--strict", app], check=True)
            if not os.path.samestat(info, app.lstat()):
                sys.exit("Stopped: the installed app changed during verification.")
        except BaseException:
            withdraw(app, f"{info.st_dev}:{info.st_ino}", "failed.bundle-backup")
            raise
    finally:
        os.close(handle)


if __name__ == "__main__":
    try:
        match sys.argv[1:]:
            case ["check"]:
                model_files()
            case ["verify"] | ["download"]:
                check_models(sys.argv[1] == "download")
            case ["offline-env"]:
                check_offline_environment()
            case ["new-env"]:
                Path(".venv").mkdir(mode=0o700)
                print(identity(Path(".venv")))
            case ["withdraw-env", expected]:
                withdraw(Path(".venv"), expected, "incomplete-environment")
            case ["place", directory]:
                place_app(Path(directory))
            case _:
                sys.exit("Use Install.command or setup.sh.")
    except (OSError, UnicodeError, subprocess.CalledProcessError) as error:
        sys.exit(f"Stopped: {error}")
