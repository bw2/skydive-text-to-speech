"""Offline Kokoro punctuation experiment. No playback, app changes or saved audio."""

import io
import time
from types import SimpleNamespace
import unittest
import wave

import numpy as np

import voice


def audible_frames(samples):
    """Find 5 ms frames at or above -40 dBFS RMS in mono 24 kHz PCM."""
    frames = samples[:len(samples) // 120 * 120].reshape(-1, 120).astype(np.float64)
    return np.flatnonzero(np.mean(frames * frames, axis=1) >= (32768 * 0.01) ** 2)


def longest_gap(samples):
    """Return the longest internal stretch of quiet frames in milliseconds."""
    return (np.diff(audible_frames(samples)).max() - 1) * 5


class PunctuationTests(unittest.TestCase):
    def test_synthetic_separators(self):
        """Compare emitted PCM for identical words, then try a test-only fixed gap."""
        model, phonemize = voice.load_model_and_phonemizer()
        import torch

        examples = {"space": " ", "em": " — ", "joined-em": "—", "en": " – ", "hyphen": " - ",
                    "double-hyphen": " -- ", "comma": ", ", "semicolon": "; ", "colon": ": ",
                    "period": ". ", "question": "? ", "exclamation": "! ", "ellipsis": "… ",
                    "three-dots": "... ", "newline": "\n"}
        for text in [f"I agree{sep}we can begin." for sep in examples.values()] + [
                "A well-known fact.", "Pages 3–5.", "It is -5 degrees.", "It costs $3.14.", "Dr. Lee arrived."]:
            phonemes, _ = phonemize(SimpleNamespace(text=" ".join(text.split())))
            print(repr(text), repr(phonemes), "outside vocabulary", sorted(set(phonemes) - set(model.vocab)))

        for name in ("af_heart", "am_michael", "af_bella"):
            pack = torch.load(f"models/voices/{name}.pt", map_location="cpu", weights_only=True)

            def render(text):
                """Run the project's unchanged synthesizer on fixed-seed synthetic text."""
                torch.manual_seed(0)
                with wave.open(io.BytesIO(voice.synthesize(model, phonemize, pack, text))) as wav:
                    self.assertEqual((wav.getframerate(), wav.getsampwidth(), wav.getnchannels()), (24000, 2, 1))
                    return np.frombuffer(wav.readframes(wav.getnframes()), dtype="<i2")

            render("Warm up.")
            baseline = render("I agree we can begin.")
            for label, separator in examples.items():
                start = time.monotonic()
                samples = render(f"I agree{separator}we can begin.")
                print("GAP", name, label, longest_gap(samples), "ms", "same_as_space", np.array_equal(samples, baseline),
                      "render_ms", round((time.monotonic() - start) * 1000))
                self.assertGreater(len(samples), 12000)
            # A mechanical test of gap control, not a production splice algorithm.
            start = time.monotonic()
            first = render("I agree.")
            second = render("We can begin.")
            raw = np.concatenate((first, second))
            fixed = np.concatenate((first[:(audible_frames(first)[-1] + 1) * 120],
                                    np.zeros(5760, dtype=np.int16), second[audible_frames(second)[0] * 120:]))
            print("SPLIT", name, "raw_ms", longest_gap(raw), "trimmed_plus_gap_ms", longest_gap(fixed),
                  "render_ms", round((time.monotonic() - start) * 1000))
            self.assertEqual(longest_gap(fixed), 240)
