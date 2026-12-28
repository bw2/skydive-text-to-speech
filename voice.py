"""Offline Kokoro worker. JSON lines in, length-prefixed readiness or WAV replies out."""

import io
import json
import os
import pickle
from pathlib import Path
import signal
import struct
import sys
import textwrap
from types import SimpleNamespace
import wave


def synthesize(model, phonemize, pack, text):
    """Return a mono WAV, splitting long phoneme sequences at word boundaries."""
    if not text.strip() or len(text) > 4096:
        raise ValueError("Expected 1–4096 characters")
    buffer = io.BytesIO()
    with wave.open(buffer, "wb") as output:
        output.setparams((1, 2, 24000, 0, "NONE", ""))
        # Misaki's English fallback converts text to Kokoro phonemes only.
        # It uses the bundled eSpeak library and needs no spaCy model download.
        phonemes, _ = phonemize(SimpleNamespace(text=" ".join(text.split())))
        for part in textwrap.wrap(phonemes or "", width=min(300, model.context_length - 2)):
            if not any(c in model.vocab and c.isalpha() for c in part):
                continue
            samples = model(part, pack[len(part) - 1])
            output.writeframes((samples.clamp(-1, 1) * 32767).short().numpy().tobytes())
        if not output.getnframes():
            raise ValueError("No pronounceable text")
    return buffer.getvalue()


def english_phonemizer():
    """Load the bundled English data even in a deeply nested checkout."""
    from espeakng_loader import get_data_path
    from misaki.espeak import EspeakFallback
    from phonemizer.backend.espeak.wrapper import EspeakWrapper

    # Misaki registers an absolute path on import. The wrapper resolves even
    # relative overrides to absolute paths, which eSpeak can silently truncate.
    # Let eSpeak use its short, project-relative fallback from the start.
    # The app and Python can refer to the same folder via different symlinks.
    os.environ["ESPEAK_DATA_PATH"] = os.path.relpath(Path(get_data_path()).resolve())
    os.environ.pop("PHONEMIZER_ESPEAK_DATA_PATH", None)
    EspeakWrapper.set_data_path(None)
    return EspeakFallback(british=False)


def load_model_and_phonemizer():
    """Load the local weights and English phonemizer offline, from the project folder."""
    root = Path(__file__).resolve().parent
    os.chdir(root)
    os.environ.update(HF_HUB_OFFLINE="1", TRANSFORMERS_OFFLINE="1",
                      HF_HUB_DISABLE_TELEMETRY="1", HF_HOME=str(root / ".build/hf"),
                      XDG_CACHE_HOME=str(root / ".build"), TMPDIR=str(root / ".build/tmp"))
    import torch
    from kokoro import KModel

    torch.set_num_threads(4)
    model = KModel(repo_id="hexgrad/Kokoro-82M", config="models/config.json",
                   model="models/kokoro-v1_0.pth").eval()
    return model, english_phonemizer()


def main():
    """Load the local weights once and serve requests until the parent closes stdin or terminates this process."""
    # Exit normally when the app stops this process. Otherwise the eSpeak wrapper never
    # deletes the temporary copies that it makes of its library.
    signal.signal(signal.SIGTERM, lambda *_: sys.exit())
    # Keep library diagnostics off the binary channel.
    channel = sys.stdout.buffer
    sys.stdout = sys.stderr
    model, phonemize = load_model_and_phonemizer()
    import torch

    # Only known IDs can reach the filesystem. Keep each used pack for this worker's lifetime.
    voices = dict.fromkeys(("af_heart", "am_michael", "af_bella", "af_jessica", "af_nicole",
                           "af_sarah", "am_adam", "am_echo", "am_liam", "am_onyx"))
    for line in sys.stdin:
        try:
            request = json.loads(line)
            if request == {"op": "ready"}:
                reply = b"ready"
            else:
                name = request["voice"]
                if voices[name] is None:
                    voices[name] = torch.load(f"models/voices/{name}.pt", map_location="cpu", weights_only=True)
                reply = synthesize(model, phonemize, voices[name], request["text"])
        except (ValueError, KeyError, TypeError, RuntimeError, OSError, EOFError, pickle.UnpicklingError):
            reply = b""
        channel.write(struct.pack(">I", len(reply)))
        channel.write(reply)
        channel.flush()


if __name__ == "__main__":
    main()
