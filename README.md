# Skydive Text to Speech

**Skydive Text to Speech** is a macOS menu bar app that reads Skydive replies out loud using a local [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) voice. It doesn't save your replies or upload them anywhere ([privacy](PRIVACY.md)).

<img src="Artwork/controls.png" width="420" alt="The app's waveform icon in the macOS menu bar with its controls open below: stop, sound level, pause and replay buttons, a speed slider at 1.3×, the voice menu set to Jessica, and an Open at login checkbox">

## Install

You need an Apple silicon Mac with macOS 14 or later.

The download is coming soon. Until then, you can [build the app from source](#build-from-source).

1. [Download the app](https://github.com/bw2/skydive-text-to-speech/releases/latest/download/Skydive-Text-To-Speech.dmg) (about 150 MB, voices included) and open it.
2. Drag **Skydive Text to Speech** onto **Applications**, then open it from there.

The app checks GitHub once a day and updates itself.

## Use

1. Click the **Skydive Text to Speech** icon in the macOS menu bar.
2. If you see **Permissions needed**, click the gray speaker and turn on **Skydive Text to Speech** in System Settings.
3. Reading starts automatically. After a new installation, macOS needs about a minute before the first reply can be read.

The controls also let you:

- choose one of ten voices and a speed from 0.75× to 2×
- pause and resume, or replay the last reply
- turn on **Open at login**

To quit, right-click the icon and choose **Quit Skydive Text to Speech**.

## Build from source

With Xcode 26 or later, run `./build.sh`. It downloads the speech model (about 140 MB) and builds an app for your own Mac, without automatic updates. `./test.sh` and `./Tests/sample-ui.sh` run the tests.

## License

[GPL 3.0](LICENSE.txt). Other components have [their own licenses](THIRD_PARTY.md). This project is not affiliated with OpenAI or Skydive.
