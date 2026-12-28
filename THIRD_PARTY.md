# Third-party components

This source tree contains the reader, tests, icon drawing code and build scripts. It does not include Python wheels, model data, compiled Apple frameworks, fonts, system symbols or recordings. The notes below describe the dependencies identified in a local Python 3.12 setup. Review the terms for the versions and assets you actually use. These notes do not grant rights in the reader, voices or other components.

## Speech runtime

[setup.sh](setup.sh) requests three specific versions from PyPI. The installed distributions for [Kokoro 0.9.4](https://pypi.org/project/kokoro/0.9.4/), [Misaki 0.9.4](https://pypi.org/project/misaki/0.9.4/) and [Transformers 4.57.6](https://pypi.org/project/transformers/4.57.6/) each include an Apache License 2.0 text. Kokoro pulls in Misaki's English dependencies. The worker calls Misaki's English eSpeak fallback directly and does not download a spaCy language model.

The following dependencies need particular attention. Their versions can change when pip resolves a fresh environment.

| Component in the local environment | Evidence and open checks |
| --- | --- |
| [phonemizer-fork 3.3.2](https://pypi.org/project/phonemizer-fork/3.3.2/) | The installed classifier and module header specify GPL-3.0-or-later. The English fallback imports this library in the worker process. Review compatibility when choosing terms for the worker and before distribution. |
| [espeakng-loader 0.2.4](https://pypi.org/project/espeakng-loader/0.2.4/) | The worker uses the loader to locate the bundled eSpeak NG library data for the project-relative fallback. The wheel supplies the shared library and language data. Its installed metadata did not identify a license. Verify terms for the loader, [eSpeak NG](https://github.com/espeak-ng/espeak-ng) and its data separately, including GPL and source obligations. |
| [num2words](https://pypi.org/project/num2words/) | An English dependency. The installed 0.5.6 source header identifies LGPL-2.1-or-later. |
| [PyTorch](https://pypi.org/project/torch/), [NumPy](https://pypi.org/project/numpy/) and other wheels | The inspected wheels include multiple licenses and third-party notices. Preserve and review the applicable files if redistributing any environment or binary. |

Setup pins three direct requirements. Transitive versions may vary. For a local inventory after setup, run `.venv/bin/python3 -m pip list --local --disable-pip-version-check`. Check each distribution's `METADATA`, license files, bundled libraries and data under `.venv/lib/python3.12/site-packages/`. A package listing alone cannot establish redistribution rights.

## Model and voice data

Setup fetches the configuration, model weights and ten voice packs from [hexgrad/Kokoro-82M at revision f3ff357](https://huggingface.co/hexgrad/Kokoro-82M/tree/f3ff3571791e39611d31c381e3a41a3af07b4987). [models.sha256](models.sha256) identifies every file, including the exact voice IDs. Local Kokoro documentation describes Apache-licensed weights. Verify the pinned model card, configuration, voice data terms and any limits on use or redistribution of individual voices and generated audio separately. The hashes establish file identity only.

## Apple platform and identity

The app uses macOS frameworks including SwiftUI, AppKit, ScreenCaptureKit, Vision, Core ML and AVFoundation. It requests system symbol names at runtime. Tests use system fonts. Apple tools, SDKs and those platform resources are obtained separately under Apple's terms. The application icon is generated from [DrawIcon.swift](Artwork/DrawIcon.swift). References to Skydive and the window owner identifier describe compatibility.
