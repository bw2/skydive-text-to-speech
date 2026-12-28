# Skydive Voice Reader

**Skydive Voice** is an independent macOS menu bar app that provides text-to-speech voice reading of Skydive output messages. It works by finding visible Skydive reply panels, recognizes English text using Apple Vision and reads it aloud with a local text-to-speech voice from the Kokoro library. 

## Use the reader

1. Click the **waveform circle** in the menu bar. Choose a voice from the dropdown. Heart is the default. Other choices are Michael, Bella, Jessica, Nicole, Sarah, Adam, Echo, Liam and Onyx. Changes apply to newly queued speech.
2. If **Permissions needed** appears, click the gray speaker. It opens System Settings and selects the running app in Finder. In **Privacy & Security → Screen & System Audio Recording** (or **Screen Recording**), look for **Skydive Voice**. If missing, click **+**, drag the selected app from Finder into the Applications picker and click **Open**. You can also browse to that same app manually. Turn it on only if you want live reading, because reading starts as soon as the app detects access. Reopen the app if macOS asks.
3. Voice starts automatically at launch when access is already available, or when the app detects a new grant. A black stop button indicates active reading. The bars show playback levels and stay still with Reduce Motion. Clicking outside the panel hides it while reading continues.
4. Click **Disable Voice** to cancel input, drop queued speech, stop playback and release the worker. A manual stop stays in effect until you click **Enable Voice**, relaunch the app or grant access again after revoking it. To quit, right-click the menu bar icon and select **Quit Skydive Voice**.

## Install on an Apple silicon Mac

This is a **source build** for macOS 14 or later. There is no prebuilt, Developer ID signed or notarized release. Use a source copy you trust. If macOS or an organization’s policy blocks a script or the app, stop and check the source or ask your administrator. Keep the security protections in place.

1. **Choose a permanent local folder.** Extract the complete project from the `.tar.gz` archive or clone the repository. Keep it somewhere writable outside synced folders, for example `~/Skydive-Voice-Reader`. Allow several GB of free space. Review [third-party terms](THIRD_PARTY.md) before downloading speech dependencies.
2. **Double-click `Install.command`** in Finder. It opens Terminal and checks your Mac, Apple tools and Python before asking to download anything. If a prerequisite is missing, see the table below, then run the same command again.
3. **Type `y` and press Return** to build locally and allow downloads. Setup uses the PyPI index and a fixed Hugging Face model revision. Redirects and content delivery networks may serve the files. Model hashes are pinned. Wheel hashes and transitive dependency versions are unlocked. Wait for **Ready**. Pressing Return without typing anything cancels before setup.
4. **Double-click `Skydive Voice.app` in that folder.** The waveform icon appears in the menu bar. Reading starts right away if this copy already has screen recording access. Otherwise, follow [Use the reader](#use-the-reader) when you want to give it access.

Keep the app beside `voice.py`, `.venv/` and `models/`. Moving only the app to Applications breaks speech. Setup never opens the reader, requests recording access or changes your shell profile.

| If the check reports… | What to do |
| --- | --- |
| Apple tools or SDK missing | Install or update Apple’s Command Line Tools using `xcode-select --install` in Terminal, or finish installing Xcode. The compiler needs the macOS **14.2 or newer SDK** for `includeChildWindows`. The app can run on macOS 14.0 because it checks availability at runtime. |
| Missing file or non-executable helper | Use a fresh source copy that preserves executable modes, including `Install.command` and `finish-bundle.sh`. |
| Python missing or incompatible | Use a native [Python 3.12 macOS installer](https://www.python.org/downloads/macos/) with `venv` and `ensurepip`. Other minor versions are unverified. If already installed in a custom location, specify the executable as shown below. |
| App already here | This installer refuses to replace it. For an update, quit the old copy, keep its whole folder for rollback and use a fresh folder for the new version. Only run one copy at a time. |
| `.venv` already exists | Online setup leaves existing environments alone. Start with a fresh source folder, or use `--offline` if you trust this environment and already have all the model files. |

### Terminal options

From the project directory, choose **one** command. The first is the same guided installation as double-clicking.

```sh
./Install.command
./Install.command --check     # local prerequisites only, no build or downloads
./Install.command --offline   # build using this folder’s existing .venv and models
PYTHON_BIN="/path/to/python3.12" ./Install.command
```

The installer builds and checks an ad hoc signed bundle under `.build/`, verifies the model checksums and exercises all ten voices without playing audio. It then places the regular app in the project and checks its signature again. A local signature verifies the bundle’s contents. It provides no verified publisher identity. Moving or rebuilding the app may require renewed screen authorization.

Run one installer at a time in a trusted local folder. The guided installer and manual speech setup share a lock. The guided installer checks again for an existing app after acquiring the lock, before touching the speech environment. The final move uses macOS exclusive rename. An existing file, directory or link at the destination stops the move.

**Offline builds** run code from the existing environment without running pip or recreating it. Keep the original external Python 3.12 that created `.venv` available. If discovery selects a different Python, run `PYTHON_BIN="/path/to/original/python3.12" ./Install.command --offline` using the original interpreter’s path outside `.venv`. The installer checks for nested symlinks first. Only the usual `bin/python`, `bin/python3` and `bin/python3.12` links to the selected external interpreter are allowed. Other layouts may be rejected. These checks cannot authenticate installed packages or prevent code from writing caches. Use trusted tools and keep the project private and unchanged during setup.

### If setup stops

- **Wheel or download error.** Check free space, connectivity, Python 3.12 and the error above the stop message. A missing compatible binary wheel can block setup even when local checks pass. After an ordinary failure, online setup sets aside the environment it just created. Retry in the same folder to create a fresh one and reuse verified models.
- **Bad checksum or speech error.** Run `./setup.sh --verify` to check the exact set of 12 model files offline. If a trusted environment is already in place and assets need repair, use a fresh checkout for online setup. Use a fresh trusted copy for manifest errors or unexpected links.
- **Final signature error.** Keep any remaining app closed. The installer tries to withdraw its failed bundle and checks the identity again after moving it. If another item moved in its place, it tries to restore that item without replacing anything. If the name is taken, both items are kept. Inspect the reported paths before retrying.
- **Recovery folders.** Failed bundles and incomplete environments moved aside by the installer stay in hidden `.Skydive-Voice-recovery-*` folders in the project, outside automatic cleanup. Press Command–Shift–period in Finder to show them. They can take several GB each. Inspect their contents before deciding what to keep. If recovery failed, preserve the whole folder and start in a fresh one.
- **Interrupted build.** A forced quit or power loss can leave `.build/install-in-progress` or an unverified app. Make sure no installer is running and start in a fresh folder. Never open an app from an incomplete setup.

## Manual build requirements

- macOS 14 or later. The build targets the host architecture. Development and offline checks used Apple silicon. Intel and other OS versions are unverified.
- Xcode or Apple Command Line Tools with a Swift compiler and macOS 14.2 or newer SDK, plus `swift`, `iconutil`, `plutil`, `codesign`, `xattr` and `nm`.
- For speech, Python 3.12 with `venv` and `ensurepip`. Online setup also uses `curl`. Allow several GB of free space for wheels, the environment, models and build caches. The model can use about 1.2 GiB of memory.
- For live reading, a running Skydive instance with visible replies and screen recording access for **Skydive Voice**. Use headphones if the replies are private.

## Build and check without downloads

From the source directory in Terminal, run the following commands. These steps require only the Mac toolchain. They don't start the reader or require screen access.

```sh
./build.sh                     # build and ad hoc sign Skydive Voice.app here
./test.sh --ocr                # synthetic Vision, filtering, streaming and deduplication
./Tests/sample-ui.sh --build-only  # compile, sign and check the simulated UI without launching it
```

The build draws the icon from [its Swift source](Artwork/DrawIcon.swift) and keeps intermediates in `.build/`. A manual rebuild writes into the existing app bundle. Quit it first. The bundle identifier is `local.skydive.reader` and the executable is `SkydiveReader`.

**Signing in managed folders.** Some file providers add Finder metadata to app bundles. The build removes only the generated bundle's top-level `com.apple.FinderInfo` before signing. A provider may add it again later, causing strict verification to fail. If you see a resource-fork or Finder information error, use a local folder outside file-provider management and build from a fresh source copy there.

## Manual speech setup

The guided installer handles this step. For a manual install, review [the dependencies and their terms](THIRD_PARTY.md) first. Running `./setup.sh` directly starts **online** setup without a confirmation prompt. It requires a new environment and may replace damaged model files. Use a fresh writable checkout. The app never invokes setup.

```sh
./setup.sh --check     # local Python, manifest and destination checks only
./setup.sh             # online speech setup
./setup.sh --verify    # offline manifest and model verification
```

The scripts try external `python3.12` candidates on PATH and in common installation locations until a compatible one passes. An explicit `PYTHON_BIN="/path/to/python3.12"` selects only that executable. Setup must exclusively create `.venv/` before writing to it. It points pip at the PyPI index for binary wheels, uses isolated mode and disables pip configuration files (including global and environment-specific extra indexes). Three direct package versions are pinned. Transitive versions can change and the project supplies no wheel hash lock. Compatibility depends on Python, architecture and OS.

For the configuration, Kokoro-82M weights and ten US English voice packs, setup checks the exact paths in [models.sha256](models.sha256) and uses a fixed Hugging Face revision. It follows HTTPS redirects. A curl failure gets up to two retries, each with a new private file. Only a matching SHA-256 permits replacement. A checksum mismatch stops immediately. The checks assume you trust the source folder, manifest and tools. They do not authenticate the publisher or confine all traffic to two hostnames.

Keep the built app, `voice.py`, `.venv/` and `models/` together at the project root. Launch **Skydive Voice.app** from that folder after setup. A missing worker or voice file can stop reading. Check the hashes and run the worker tests below to diagnose local speech separately from capture.

## Privacy and limits

The app checks existing permission without prompting, at launch and every half second while running. Revoking access stops reading and cancels speech. While Voice is enabled, [ScreenCaptureKit](https://developer.apple.com/documentation/screencapturekit) enumerates on-screen windows. The reader filters by owner (`com.openai.sky.dive`), visibility, layer, title and size before requesting individual window images. The OS grant can be broader than this filter. macOS may show a notice about bypassing its picker. The app requests no microphone or Accessibility access, disables capture audio and does not inspect the clipboard.

OCR and synthesis run locally. Reply text goes to the Python process over a pipe. Audio returns as in-memory WAV data. The reader has no upload step and does not save frames, transcripts or recordings. Its worker uses local model paths, CPU inference and offline Hugging Face settings. The build and libraries can create caches and temporary files.

- Regular black-and-white panels take priority over rounded capsules. The detector checks up to four candidate panels per window. Vision checks label placement, padding and confidence. Controls and statuses can still be read aloud, especially short labels like “Yes” and “No”. Genuine replies can be missed.
- Stable text usually needs three observations spanning at least 0.9 seconds. A repeated complete sentence in a growing reply can play earlier. A 25-second in-memory history ignores position, wrapping, case and punctuation. Identical answers or prefixes can be suppressed. Rewrites can repeat.
- The reader follows one reply at a time. Transient capture failures are retried. Persistent failures disable reading and show an error. If nothing is read, check permission and try a visible, high-contrast English reply. Some windows may never expose their contents.

## Offline tests after setup

Run from the project root. The standard tests use generated inputs and local speech. No live Skydive session is required.

```sh
./test.sh                                    # OCR, worker, WAV pipeline and cancellation
python3.12 -B -m unittest -v Tests.install_tests  # simulated installer, also works before setup
./test.sh --capsules                         # short replies, controls, movement and WAV decoding
.venv/bin/python3 -m unittest -v voice_tests  # all voices, long-link WAV rendering and worker cleanup
.venv/bin/python3 -m unittest -v Tests.punctuation_tests
```

To replay a local fixture, use `./test.sh --capsules path/to/fixture.png`. It expects a 536 × 134 pixel image of “The second test is ready.” in a 478 × 84 pixel capsule at (32, 18), allowing two pixels of inset at each end. No screenshot is included or needed for the default suite.

The following optional tests open a **separate menu bar UI** in a graphical login session and use muted playback. They need a working audio output. The test build substitutes synthetic frames and simulated access, Settings and Finder actions. Its launcher checks for imports of real capture, permission, Accessibility and workspace APIs before running. Avoid interacting with the test menu while it runs.

```sh
./Tests/sample-ui.sh           # simulated controls, permissions, errors and all ten voices
./Tests/sample-ui.sh --timing  # nine launches, writes .build/app-latency.jsonl
```

**UI test limitations.** Earlier package checks under a temporary home and unique test bundle ID timed out on first OCR or Heart playback. Both simulated UI runs passed in a long temporary path after the path changes below. The earlier OCR timeout remains unexplained. These tests cannot confirm live overlay visibility, Finder selection or the behavior of the macOS permission picker.

## Portability change in this package

The [worker](voice.py) and [punctuation test](Tests/punctuation_tests.py) use the shared `english_phonemizer()` helper. It resolves folder aliases before computing a short project-relative `ESPEAK_DATA_PATH` for the bundled data. It clears the wrapper’s absolute path override in that process so eSpeak NG can use the relative path directly. This uses the same data, voices and speech model. It does not change a shell profile or system settings.

On the tested Mac with `espeakng-loader` 0.2.4, the unmodified lookup succeeded with a 156-byte absolute path to `espeak-ng-data` and failed at 160 bytes. A 172-byte path failed both with and without spaces. These measurements bracket the failure on this setup. Other versions may behave differently.

At 172 bytes, both worker tests initially failed. With the package fallback in the same folder, both passed, including ten-voice selection and termination cleanup. The full suite produced 78 PASS lines. The synthetic capsule suite and the punctuation test also passed, including 45 separator comparisons across three voices. These checks used local dependencies and synthetic input.

A later test with a 214-byte data path exposed truncation before the fallback ran. The app and worker could also see the same folder as `/tmp` and `/private/tmp`. The revised helper handles both cases. The streamed WAV pipeline, menu controls and muted ten-voice sweep passed there with local dependencies.

## License

The project includes an [MIT license](LICENSE.txt). [Third-party terms](THIRD_PARTY.md) apply to their respective components. The Skydive name identifies the intended companion app. No endorsement is implied.
