"""Exercise the real installer and file operations with offline tool stand-ins."""

from contextlib import contextmanager
import hashlib
import os
from pathlib import Path
import select
import shutil
import subprocess
import sys
import tempfile
import unittest


class InstallTests(unittest.TestCase):
    def setUp(self):
        folder = tempfile.TemporaryDirectory(prefix="Skydive test ")
        self.addCleanup(folder.cleanup)
        self.root = Path(folder.name).resolve()
        self.app = self.root / "Skydive Voice.app"
        self.stage = self.root / ".build/install-in-progress"
        self.calls = self.root / "calls"
        source = Path(__file__).resolve().parents[1]
        for name in ["Install.command", "setup.sh", "build.sh", "finish-bundle.sh",
                     "Info.plist", "voice.py", "voice_tests.py", "install_files.py", "requirements.txt"]:
            shutil.copy(source / name, self.root)
        for name in ["Sources", "Artwork"]:
            shutil.copytree(source / name, self.root / name)
        self.manifest = self.root / "models.sha256"
        self.assets = [line.split("  ")[1] for line in (source / "models.sha256").read_text().splitlines()]
        self.assertEqual(len(self.assets), 12)
        self.manifest.write_text("".join(f"{hashlib.sha256(b'fixture').hexdigest()}  {name}\n"
                                         for name in self.assets))

        # Supply an explicit interpreter stand-in. Only install_files.py runs with real Python.
        self.bin = self.root / "bin"
        self.bin.mkdir()
        self.env = {"HOME": str(self.root), "PATH": str(self.bin), "FAIL": "",
                    "TEST_PYTHON": sys.executable, "PYTHON_BIN": str(self.bin / "python3.12")}
        for name in ["cp", "dirname", "ln", "mkdir", "mv", "rm"]:
            (self.bin / name).symlink_to(shutil.which(name))
        for name in ["swift", "swiftc", "plutil", "iconutil", "xcode-select"]:
            self.stub(name, '[[ "$FAIL" != "${0##*/}" ]]')
        self.stub("codesign", """
[[ "$FAIL" != codesign ]] || exit 1
if [[ "$PWD" == "$HOME" && "$1" == --verify ]]; then
    case "$FAIL" in
        final) exit 1 ;;
        swapped) mv "$3" held; mkdir "$3"; printf keep > "$3/other"; exit 1 ;;
    esac
fi""")
        self.stub("xattr", "exit 1")
        self.stub("uname", 'if [[ "$1" == -m ]]; then echo arm64; else echo Darwin; fi')
        self.stub("sw_vers", 'echo "${VERSION:-14.0}"')
        self.stub("xcrun", 'echo "${SDK-14.2}"')
        self.stub("python3.12", """
case "$*" in
    *" -c "*) [[ "$FAIL" != python ]] ;;
    *install_files.py*)
        if [[ "$*" == *" new-env" && "$FAIL" == race-env ]]; then
            mkdir .venv
            printf keep > .venv/other
        fi
        if [[ "$*" == *" place "* ]]; then
            if [[ -f interleave.py ]]; then
                exec "$TEST_PYTHON" -I -B interleave.py "${!#}"
            fi
            case "$FAIL" in
                directory) mkdir "Skydive Voice.app" ;;
                link) ln -s "$HOME/other" "Skydive Voice.app" ;;
            esac
        fi
        exec "$TEST_PYTHON" "$@" ;;
    *" -m venv "*) mkdir -p .venv/bin && cp "$0" .venv/bin/python3 ;;
    *" -m pip "*) echo pip >> calls; echo "$PIP_CONFIG_FILE $*" > pip-args; [[ "$FAIL" != pip ]] ;;
    *voice_tests.py*) echo speech >> calls; [[ "$FAIL" != speech ]] ;;
    *) exit 2 ;;
esac""")
        self.stub("curl", """
echo curl >> calls
echo "$*" >> curl-args
[[ "$FAIL" != curl ]] || exit 1
if [[ "$FAIL" == digest ]]; then printf bad; else printf fixture; fi
""")

    def stub(self, name, body):
        path = self.bin / name
        path.write_text("#!/bin/bash\nset -eu\n" + body + "\n")
        path.chmod(0o755)

    def install(self, *args, answer="y\n", success=False, script="Install.command", **env):
        result = subprocess.run([self.root / script, *args], cwd=self.bin, env={**self.env, **env},
                                input=answer, text=True, capture_output=True, timeout=20)
        output = result.stdout + result.stderr
        self.assertEqual(result.returncode == 0, success, output)
        self.assertFalse(self.stage.exists(), output)
        return output

    def offline_runtime(self):
        (self.root / ".venv/bin").mkdir(parents=True)
        shutil.copy(self.bin / "python3.12", self.root / ".venv/bin/python3")
        (self.root / "models/voices").mkdir(parents=True)
        for name in self.assets:
            (self.root / name).write_bytes(b"fixture")

    def test_preflight_and_cancellation_make_no_build_or_runtime(self):
        self.install("--check", success=True)
        for answer in ["", "\n", "no\n"]:
            self.assertIn("Cancelled", self.install(answer=answer))
        self.assertIn("Usage", self.install("--typo"))
        self.assertIn("macOS 14", self.install(VERSION="13.6"))
        self.assertIn("Command Line Tools", self.install(FAIL="xcode-select"))
        self.assertIn("Python 3.12", self.install(FAIL="python"))
        self.assertIn("Python 3.12", self.install(PYTHON_BIN="/missing/python"))
        self.assertIn("Offline mode", self.install("--offline"))
        for path in [".build", ".venv", "models", self.calls, self.app]:
            self.assertFalse((self.root / path).exists())

    def test_sdk_minimum_and_executable_helper(self):
        for sdk in ["", "invalid", "13.5", "14.0", "14.1.9"]:
            self.assertIn("14.2+", self.install("--check", SDK=sdk))
        for sdk in ["14.2", "14.2.1", "14.10", "15.0"]:
            self.install("--check", SDK=sdk, success=True)
        (self.root / "finish-bundle.sh").chmod(0o644)
        self.assertIn("finish-bundle.sh is not executable", self.install("--check"))

    def test_discovery_skips_incompatible_candidate_but_respects_override(self):
        (self.bin / "bad").mkdir()
        self.stub("bad/python3.12", "exit 1")
        path = f"{self.bin}/bad:{self.bin}"
        self.assertIn(str(self.bin / "python3.12"), self.install("--check", success=True, PATH=path, PYTHON_BIN=""))
        self.assertIn("Need Python", self.install("--check", PATH=path, PYTHON_BIN=str(self.bin / "bad/python3.12")))

    def test_existing_bundle_is_preserved(self):
        self.app.mkdir()
        (self.app / "original").write_text("keep")
        self.assertIn("already here", self.install())
        self.assertEqual(list(self.app.iterdir()), [self.app / "original"])
        self.assertFalse(self.calls.exists())

    def test_build_and_signing_fail_before_network(self):
        for tool in ["swiftc", "codesign"]:
            self.assertIn("Build or signing failed", self.install(FAIL=tool))
            self.assertFalse(self.app.exists())
            self.assertFalse(self.calls.exists())

    def test_failed_setup_and_retry(self):
        for failure in ["pip", "curl", "digest"]:
            self.assertIn("Speech setup failed", self.install(FAIL=failure))
            self.assertEqual(list((self.root / "models").glob("*")), [])
            self.assertFalse(self.app.exists())
        self.assertIn("Local speech failed", self.install(FAIL="speech"))
        self.assertFalse(self.app.exists())
        self.calls.write_text("")
        self.assertIn("Ready", self.install(success=True))
        self.assertEqual(self.calls.read_text().splitlines(), ["pip", "speech"])
        self.assertTrue((self.app / "Contents/Info.plist").is_file())

    def test_consent_and_sources(self):
        output = self.install(success=True, PIP_CONFIG_FILE="/other/pip.conf", PIP_EXTRA_INDEX_URL="https://invalid.invalid")
        for text in ["PyPI", "Hugging Face", "redirects", "SHA-256", "requirements.txt"]:
            self.assertLess(output.index(text), output.index("Build and download now?"))
        args = (self.root / "pip-args").read_text()
        self.assertTrue(args.startswith("/dev/null "))
        for option in ["--isolated", "--require-virtualenv", "--only-binary=:all:", "--index-url https://pypi.org/simple",
                       "--require-hashes -r requirements.txt"]:
            self.assertIn(option, args)
        self.assertEqual(self.calls.read_text().splitlines(), ["pip"] + ["curl"] * 12 + ["speech"])
        for args in (self.root / "curl-args").read_text().splitlines():
            self.assertIn("--proto =https --proto-redir =https", args)
            self.assertRegex(args, r"https://huggingface\.co/hexgrad/Kokoro-82M/resolve/[0-9a-f]{40}/")

    def test_offline_checks_hashes_and_skips_online_setup(self):
        self.offline_runtime()
        asset = self.root / self.assets[-1]
        asset.write_bytes(b"wrong")
        self.assertIn("damaged model", self.install("--offline"))
        asset.write_bytes(b"fixture")
        self.assertIn("Ready", self.install("--offline", success=True))
        self.assertEqual(self.calls.read_text().splitlines(), ["speech"])
        self.assertTrue(self.app.exists())

    def test_strict_manifest_before_online_or_offline_work(self):
        self.offline_runtime()
        valid = self.manifest.read_text()
        for bad in ["", valid.splitlines(True)[0], valid + "bad\n", valid + valid.splitlines(True)[1],
                    valid.replace(self.assets[2], self.assets[3]), valid.replace("models/config.json", "../other"),
                    valid.replace(self.assets[-1], "models/voices/unexpected.pt"), "z" + valid[1:]]:
            with self.subTest(row=bad[-50:]):
                self.manifest.write_text(bad)
                self.assertIn("models.sha256", self.install("--offline"))
                self.assertIn("models.sha256", self.install(script="setup.sh"))
        self.assertFalse(self.calls.exists())
        self.assertFalse((self.root / ".build").exists())

    def test_symlink_destinations_are_left_alone(self):
        other = self.root / "outside"
        other.write_text("keep")
        for name in [self.assets[0], self.assets[-1], ".build/tmp", "models/voices"]:
            path = self.root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            if path.exists():
                path.rename(self.root / "saved")
            path.symlink_to(other)
            expected = (f"Stopped: {name} is a symlink." if name in (".build/tmp", "models/voices")
                        else f"Stopped: unsafe destination for {name}.")
            for script in ("Install.command", "setup.sh"):
                with self.subTest(name=name, script=script):
                    self.assertIn(expected, self.install("--check", script=script))
            self.assertTrue(path.is_symlink())
            self.assertEqual(other.read_text(), "keep")
            path.unlink()
            if (self.root / "saved").exists():
                (self.root / "saved").rename(path)
        self.assertFalse(self.calls.exists())

    def test_signature_failure_only_after_move_withdraws_app_and_allows_retry(self):
        self.offline_runtime()
        self.assertIn("withdrawn", self.install("--offline", FAIL="final"))
        self.assertFalse(self.app.exists())
        saved, = self.root.glob(".Skydive-Voice-recovery-*/failed.bundle-backup")
        self.assertTrue((saved / "Contents/Info.plist").is_file())
        self.install("--offline", success=True)
        self.assertTrue(saved.exists())

    def test_failed_final_check_does_not_remove_a_replacement(self):
        self.offline_runtime()
        self.install("--offline", FAIL="swapped")
        self.assertEqual((self.app / "other").read_text(), "keep")

    def test_substitution_between_identity_check_and_withdrawal(self):
        """Interpose precisely at the rename, then let the real exit trap run."""
        self.offline_runtime()
        (self.root / "interleave.py").write_text("""
import os
from pathlib import Path
import sys
sys.path.insert(0, os.getcwd())
import install_files

move = install_files.move_exclusively

def interleave(source, destination):
    if source != Path("Skydive Voice.app"):
        return move(source, destination)
    source.rename("held")
    source.mkdir()
    (source / "other").write_text("keep")
    Path("other-inode").write_text(str(source.stat().st_ino))
    move(source, destination)
    if os.environ["OCCUPIED"] == "yes":
        source.mkdir()
        (source / "third").write_text("keep too")

install_files.move_exclusively = interleave
install_files.place_app(Path(sys.argv[1]))
""")
        for occupied in ("no", "yes"):
            output = self.install("--offline", FAIL="final", OCCUPIED=occupied)
            self.assertIn("substituted item", output)
            if occupied == "no":
                self.app.rename(self.root / "restored")
                recovered = self.root / "restored"
                (self.root / "held").rename(self.root / "held-first")
            else:
                self.assertEqual((self.app / "third").read_text(), "keep too")
                recovered, = self.root.glob(".Skydive-Voice-recovery-*/failed.bundle-backup")
                self.assertIn(str(recovered.relative_to(self.root)), output)
            self.assertEqual((recovered / "other").read_text(), "keep")
            self.assertEqual(str(recovered.stat().st_ino), (self.root / "other-inode").read_text())
            self.assertFalse(self.stage.exists())

    def test_nested_links_never_receive_environment_writes(self):
        self.offline_runtime()
        external = self.root / "outside"
        external.write_text("keep")
        for name in ["bin/activate", "lib/python3.12/site-packages/linked", "bin/python3.12"]:
            with self.subTest(name=name):
                link = self.root / ".venv" / name
                link.parent.mkdir(parents=True, exist_ok=True)
                link.symlink_to(external)
                for script in ["Install.command", "setup.sh"]:
                    self.assertIn(".venv already exists", self.install(script=script))
                self.assertIn("symlink", self.install("--offline"))
                self.assertEqual(external.read_text(), "keep")
                self.assertTrue(link.is_symlink())
                link.unlink()
        self.assertFalse(self.calls.exists())

    def test_stale_interpreter_is_never_executed(self):
        self.offline_runtime()
        self.stub("stale", 'echo executed > stale-invocation')
        activated = self.root / ".venv/bin"
        (activated / "python3.12").symlink_to(self.bin / "stale")
        self.install("--check", success=True, PYTHON_BIN="", PATH=f"{activated}:{self.bin}")
        self.assertFalse((self.root / "stale-invocation").exists())
        (activated / "python3.12").unlink()
        interpreter = self.root / ".venv/bin/python3"
        interpreter.unlink()
        for target in [self.bin / "stale", self.bin / "missing"]:
            interpreter.symlink_to(target)
            self.install("--offline")
            self.install()
            self.assertFalse((self.root / "stale-invocation").exists())
            self.assertTrue(interpreter.is_symlink())
            interpreter.unlink()
        self.assertFalse(self.calls.exists())

    def test_incompatible_offline_python_stops_before_speech(self):
        self.offline_runtime()
        (self.root / ".venv/bin/python3").write_text("#!/bin/bash\nexit 1\n")
        self.assertIn("compatible Python", self.install("--offline"))
        self.assertFalse(self.calls.exists())

    def test_environment_created_during_setup_is_preserved(self):
        self.assertIn("Speech setup failed", self.install(FAIL="race-env"))
        self.assertEqual((self.root / ".venv/other").read_text(), "keep")
        self.assertFalse(self.calls.exists())

    def test_online_final_failure_reserves_fresh_environment_on_retry(self):
        self.assertIn("withdrawn", self.install(FAIL="final"))
        self.assertFalse((self.root / ".venv").exists())
        saved, = self.root.glob(".Skydive-Voice-recovery-*/incomplete-environment")
        self.install(success=True)
        self.assertTrue((saved / "bin/python3").is_file())
        self.assertFalse(saved.samefile(self.root / ".venv"))

    def test_partial_transfer_retries_use_distinct_empty_files(self):
        self.stub("curl", 'exec "$TEST_PYTHON" -I -B transfer.py "$@"')
        (self.root / "transfer.py").write_text("""
import os
from pathlib import Path
import sys
assert "--retry" not in sys.argv
trace = Path("transfers")
first = not trace.exists()
with trace.open("a") as log:
    print(os.fstat(1).st_ino, os.fstat(1).st_size, os.lseek(1, 0, os.SEEK_CUR), file=log)
if first:
    sys.stdout.write("partial response")
    sys.exit(18)
sys.stdout.write("fixture")
""")
        self.install(success=True)
        records = [row.split() for row in (self.root / "transfers").read_text().splitlines()]
        self.assertEqual(len(records), 13)
        self.assertNotEqual(records[0][0], records[1][0])
        self.assertTrue(all(row[1:] == ["0", "0"] for row in records))
        for name in self.assets:
            self.assertEqual((self.root / name).read_bytes(), b"fixture")
        self.assertEqual(len(list((self.root / "models").rglob("*"))), 13)

    def test_exhausted_partial_transfers_preserve_old_file(self):
        self.stub("curl", 'echo try >> calls; printf partial; exit 18')
        asset = self.root / self.assets[0]
        asset.parent.mkdir(parents=True)
        asset.write_bytes(b"previous")
        self.assertIn("Speech setup failed", self.install())
        self.assertEqual(self.calls.read_text().splitlines(), ["pip", "try", "try", "try"])
        self.assertEqual(asset.read_bytes(), b"previous")
        self.assertEqual(list(asset.parent.iterdir()), [asset])
        self.assertFalse(self.app.exists())

    def test_destination_created_at_rename_is_never_replaced_or_nested(self):
        self.offline_runtime()
        other = self.root / "other"
        other.mkdir()
        for kind in ["directory", "link"]:
            self.assertIn("File exists", self.install("--offline", FAIL=kind))
            self.assertEqual(list(self.app.iterdir()), [])
            self.assertEqual(self.app.is_symlink(), kind == "link")
            if kind == "link":
                self.app.unlink()
            else:
                self.app.rmdir()
        self.assertEqual(list(other.iterdir()), [])

    @contextmanager
    def paused_installer(self, marker, answer=b""):
        """Wait for a specific output boundary before starting a second process."""
        with subprocess.Popen([self.root / "Install.command"], cwd=self.bin, env=self.env,
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT) as proc:
            try:
                proc.stdin.write(answer)
                proc.stdin.flush()
                output = b""
                while marker not in output:
                    self.assertTrue(select.select([proc.stdout], [], [], 10)[0], output)
                    chunk = os.read(proc.stdout.fileno(), 4096)
                    self.assertTrue(chunk, output)
                    output += chunk
                yield proc
            finally:
                if proc.poll() is None:
                    proc.kill()

    def test_consent_waiter_cannot_modify_finished_installation(self):
        with self.paused_installer(b"Build and download now?") as waiting:
            self.install(success=True)
            calls = self.calls.read_bytes()
            result, _ = waiting.communicate(b"y\n", timeout=10)
            self.assertNotEqual(waiting.returncode, 0)
            self.assertIn(b"already here", result)
        self.assertEqual(self.calls.read_bytes(), calls)
        self.assertTrue((self.app / "Contents/Info.plist").is_file())
        self.assertFalse(self.stage.exists())

    def test_lock_loser_cannot_remove_active_staging(self):
        self.stub("swiftc", 'echo holding-stage; read -r resume')
        with self.paused_installer(b"holding-stage", b"y\n") as winner:
            loser = subprocess.run([self.root / "Install.command"], env=self.env, input="y\n",
                                   capture_output=True, text=True, timeout=10)
            self.assertNotEqual(loser.returncode, 0)
            self.assertIn("already be running", loser.stderr)
            self.assertTrue((self.stage / "build.sh").is_file())
            result, _ = winner.communicate(b"continue\n", timeout=20)
            self.assertEqual(winner.returncode, 0, result)
        self.assertFalse(self.stage.exists())
