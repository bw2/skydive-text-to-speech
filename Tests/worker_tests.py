"""Exercise the actual speech program and models, without network access, playback or saved sound.

Set APP_TO_TEST to the path of a finished app to test the program inside it.
"""

import array
import io
import json
import os
from pathlib import Path
import struct
import subprocess
import unittest
import wave

BUILD = Path(__file__).resolve().parent.parent / ".build"
WORKER = BUILD / "SpeechWorker"
MODELS = BUILD / "models"
if "APP_TO_TEST" in os.environ:
    CONTENTS = Path(os.environ["APP_TO_TEST"]).resolve() / "Contents"
    WORKER = CONTENTS / "MacOS/SpeechWorker"
    MODELS = CONTENTS / "Resources/models"
VOICES = ["af_bella", "am_michael", "af_heart", "af_jessica", "af_nicole",
          "af_sarah", "am_adam", "am_echo", "am_liam", "am_onyx"]
# The installed app can neither use the network for speech nor change its own files.
RESTRICTIONS = f'(version 1)(allow default)(deny network*)(deny file-write* (subpath "{MODELS}"))'
COMMAND = ["sandbox-exec", "-p", RESTRICTIONS, str(WORKER), str(MODELS)]


def replies(requests):
    """Send all requests to a fresh worker and return its replies after checking a clean exit."""
    result = subprocess.run(COMMAND, input=b"".join(json.dumps(item).encode() + b"\n" for item in requests),
                            stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=120)
    if result.returncode != 0:
        raise RuntimeError(f"The worker exited with {result.returncode}")
    channel = io.BytesIO(result.stdout)
    output = [channel.read(struct.unpack(">I", channel.read(4))[0]) for _ in requests]
    if channel.read():
        raise RuntimeError("The worker sent more than one reply per request")
    return output


def samples(wav_bytes):
    """Decode a reply and check its format."""
    with wave.open(io.BytesIO(wav_bytes)) as wav:
        assert (wav.getnchannels(), wav.getsampwidth(), wav.getframerate()) == (1, 2, 24000)
        return array.array("h", wav.readframes(wav.getnframes()))


class WorkerTests(unittest.TestCase):
    def test_ten_voices_offline(self):
        text = "The two lines are now ready to read."
        ready, *outputs = replies([dict(op="ready")] + [dict(voice=name, text=text) for name in VOICES])
        self.assertEqual(ready, b"ready")
        for name, output in zip(VOICES, outputs):
            decoded = samples(output)
            peak = max(map(abs, decoded))
            print(name, len(decoded), "frames, peak", peak)
            self.assertGreater(len(decoded), 24000)
            self.assertGreater(peak, 2000)
        self.assertEqual(len(set(outputs)), len(VOICES), "some voices rendered identical audio")

    def test_invalid_requests_get_empty_replies(self):
        invalid = [dict(voice="../af_heart", text="Hello."), dict(voice="af_sky", text="Hello."),
                   dict(voice="af_heart", text=" ... "), dict(voice="af_heart", text="a" * 4097),
                   dict(voice="af_heart"), dict()]
        *empty, valid = replies(invalid + [dict(voice="af_heart", text="Hello.")])
        self.assertEqual(empty, [b""] * len(invalid))
        self.assertGreater(len(samples(valid)), 6000)

    def test_short_long_and_unusual_text(self):
        short, price, price_in_words, long, mixed = map(len, map(samples, replies(
            [dict(voice="af_heart", text=text) for text in (
                "Yes.", "It costs $3.50.", "It costs three dollars and fifty cents.",
                "This sentence is repeated to make a long reply. " * 40,
                "Naïve café users wrote “hello” in GitHub’s API docs — twice… 👍")])))
        self.assertGreater(short, 6000)
        self.assertAlmostEqual(price / price_in_words, 1, delta=0.25)
        self.assertGreater(long, 40 * 24000)
        self.assertGreater(mixed, 48000)

    def test_termination(self):
        with subprocess.Popen(COMMAND, stdin=subprocess.PIPE, stdout=subprocess.PIPE,
                              stderr=subprocess.DEVNULL) as worker:
            worker.stdin.write(b'{"op":"ready"}\n')
            worker.stdin.flush()
            self.assertEqual(worker.stdout.read(9), struct.pack(">I", 5) + b"ready")
            worker.terminate()
            worker.wait(timeout=5)


if __name__ == "__main__":
    unittest.main()
