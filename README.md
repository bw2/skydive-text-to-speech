# Skydive Voice Reader

**Skydive Voice** is a macOS menu bar app that reads Skydive replies aloud. It recognizes the text of visible replies and speaks it with a local [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) voice. Nothing on your screen is saved or uploaded.

## Install

You need an Apple silicon Mac with macOS 14 or later, up-to-date Apple Command Line Tools (`xcode-select --install`), [Python 3.12](https://www.python.org/downloads/macos/) and about 2 GB of free space.

1. In Terminal, run `git clone https://github.com/bw2/skydive-voice-reader.git`
2. Open the new folder and double-click `Install.command`. Type `y` when asked and wait for **Ready**.
3. Double-click `Skydive Voice.app`. Keep it in this folder.

## Use

1. Click the **waveform circle** in the menu bar.
2. If you see **Permissions needed**, click the gray speaker and turn on **Skydive Voice** in System Settings.
3. Reading starts automatically. Use the same menu to change the voice or stop reading.

To quit, right-click the icon and choose **Quit Skydive Voice**.

## License

[MIT](LICENSE.txt). Other components have [their own licenses](THIRD_PARTY.md). This project is not affiliated with the makers of Skydive.
