"""Exercise the actual worker and model without playing or saving sound."""

import array
import io
import json
from pathlib import Path
import struct
import subprocess
import sys
import tempfile
import unittest
import wave

# Kokoro adds random noise, so even one voice never renders the same way twice. Run the
# real worker loop with a fixed seed so that only a different voice changes the audio.
SEEDED_WORKER = """
import sys
sys.path.insert(0, sys.argv[1])
import torch
import voice

synthesize = voice.synthesize
load = torch.load

def count_loads(path, *args, **kwargs):
    if str(path).endswith(".pt"):
        print("LOAD", path, file=sys.stderr)
    return load(path, *args, **kwargs)

def synthesize_with_fixed_seed(*args):
    print("RENDER", file=sys.stderr)
    torch.manual_seed(0)
    return synthesize(*args)

torch.load = count_loads
voice.synthesize = synthesize_with_fixed_seed
voice.main()
"""


class VoiceTests(unittest.TestCase):
    def test_long_symlink_to_project(self):
        """Exercise Python's alias for the project while the worker uses the physical path."""
        with tempfile.TemporaryDirectory() as folder:
            alias = Path(folder) / ("long folder " * 15)
            alias.symlink_to(Path(__file__).resolve().parent, target_is_directory=True)
            result = subprocess.run([alias / ".venv/bin/python3", "-I", "voice.py"], cwd=alias,
                                    input=b'{"op":"ready"}\n{"voice":"af_heart","text":"The voice is ready."}\n',
                                    capture_output=True, timeout=120)
            self.assertEqual(result.returncode, 0, result.stderr.decode(errors="replace"))
            self.assertEqual(result.stdout[:9], struct.pack(">I", 5) + b"ready")
            self.assertEqual(struct.unpack(">I", result.stdout[9:13])[0], len(result.stdout) - 13)
            with wave.open(io.BytesIO(result.stdout[13:])) as wav:
                self.assertEqual((wav.getnchannels(), wav.getsampwidth(), wav.getframerate()), (1, 2, 24000))
                self.assertGreater(wav.getnframes(), 12000)
                self.assertGreater(max(map(abs, array.array("h", wav.readframes(wav.getnframes())))), 200)

    def test_offline_voice_selection(self):
        # Start with a nondefault voice to catch accidental eager loading of Heart.
        names = ["af_bella", "am_michael", "af_heart", "af_jessica", "af_nicole",
                 "af_sarah", "am_adam", "am_echo", "am_liam", "am_onyx"]
        requests = [dict(voice=name, text="The two lines are now ready to read.")
                    for name in ["../invalid", *names, names[0]]]
        result = subprocess.run(
            [sys.executable, "-I", "-B", "-c", SEEDED_WORKER, str(Path(__file__).resolve().parent)],
            input=b'{"op":"ready"}\n' + b"".join(json.dumps(item).encode() + b"\n" for item in requests),
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=120)
        self.assertEqual(result.returncode, 0, result.stderr.decode(errors="replace"))
        self.assertEqual([line for line in result.stderr.decode().splitlines()
                          if line.startswith(("LOAD ", "RENDER"))],
                         [event for name in names for event in (f"LOAD models/voices/{name}.pt", "RENDER")]
                         + ["RENDER"])
        channel = io.BytesIO(result.stdout)
        self.assertEqual(channel.read(9), struct.pack(">I", 5) + b"ready")
        self.assertEqual(channel.read(4), bytes(4))
        outputs = []
        for item in requests[1:]:
            with wave.open(io.BytesIO(channel.read(struct.unpack(">I", channel.read(4))[0]))) as wav:
                self.assertEqual((wav.getnchannels(), wav.getsampwidth(), wav.getframerate()), (1, 2, 24000))
                self.assertGreater(wav.getnframes(), 12000)
                outputs.append(wav.readframes(wav.getnframes()))
                peak = max(map(abs, array.array("h", outputs[-1])))
                self.assertGreater(peak, 200)
                print(item["voice"], wav.getnframes(), "frames, peak", peak)
        self.assertTrue(outputs[0] == outputs[-1], "one voice must render identically with a fixed seed")
        self.assertEqual(len(set(outputs)), len(names), "some voices rendered identical audio")
        self.assertFalse(channel.read())

    def test_termination_runs_exit_cleanup(self):
        with subprocess.Popen([sys.executable, "-I", str(Path(__file__).resolve().parent / "voice.py")],
                              stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL) as worker:
            worker.stdin.write(b'{"op":"ready"}\n')
            worker.stdin.flush()
            self.assertEqual(worker.stdout.read(9), struct.pack(">I", 5) + b"ready")
            worker.terminate()
            # Python skips the cleanup and reports -SIGTERM if the signal kills it directly.
            self.assertEqual(worker.wait(timeout=10), 0)


if __name__ == "__main__":
    unittest.main()
