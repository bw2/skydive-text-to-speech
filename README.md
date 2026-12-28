# Skydive Voice Reader

**Skydive Voice** is a macOS menu bar app that reads Skydive replies out loud using a local [Kokoro](https://huggingface.co/hexgrad/Kokoro-82M) voice. It doesn't save or upload anything to any external location.

## Install

You need an Apple silicon Mac with macOS 14 or later, up-to-date Apple Command Line Tools (`xcode-select --install`), [Python 3.12](https://www.python.org/downloads/macos/) and about 2 GB of free disk space.

1. [Download the ZIP](https://github.com/bw2/skydive-voice-reader/archive/refs/heads/main.zip) and double-click it to unpack it. Move the folder to where you want to keep it.
2. Open the folder and double-click `Install.command`. If macOS blocks it, go to **System Settings → Privacy & Security**, click **Open Anyway** and confirm. Type `y` when asked and wait for **Ready**.
3. Double-click `Skydive Voice.app`. Keep it in this folder.

## Use

1. Click the **Skydive Voice** icon in the macOS menu bar.
2. If you see **Permissions needed**, click the gray speaker and turn on **Skydive Voice** in System Settings.
3. Reading starts automatically. Use the menu bar icon to change the voice or stop reading.

To quit, right-click the icon and choose **Quit Skydive Voice**.

## License

[GPL 3.0](LICENSE.txt). Other components have [their own licenses](THIRD_PARTY.md). This project is not affiliated with OpenAI or Skydive.
