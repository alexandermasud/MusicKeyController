<p align="center">
  <img src="assets/icon.png" width="128" height="128" alt="MusicKeyController icon" />
</p>

<h1 align="center">MusicKeyController</h1>

<p align="center">
  A lightweight macOS menu bar app that routes your media keys (<code>F7</code>, <code>F8</code>, <code>F9</code>) exclusively to <strong>Apple Music</strong> (default) or <strong>Spotify</strong> — with fast, audible rewind and fast-forward scrubbing.
</p>

<p align="center">
  <img src="assets/screenshot.jpg" width="640" alt="MusicKeyController menu bar dropdown" />
</p>

## Features

- **Apple Music & Spotify support:** Intercepts `F7`, `F8`, and `F9` at the system level so browsers never steal your media keys. Switch between **Apple Music** (default) and **Spotify** right from the menu bar.
- **Tap vs. Hold scrubbing:**
  - **F8:** Play / Pause (optionally launches the selected player if closed).
  - **F7 / F9 (tap):** Previous / Next track.
  - **F7 / F9 (hold):** Fast, audible rewind / fast-forward with configurable speeds (`5×`, `10×`, `15×`, or `25×`) and optional acceleration on long holds. *(Most responsive on local or buffered tracks; streaming tracks on slower connections may have slight seek latency.)*
- **Dedicated background event tap:** Runs on its own background thread and timer queue so keys continue working even while menus are open, and automatically re-enables after sleep/wake.
- **Universal Binary:** Native support for both **Apple Silicon** (`arm64`) and **Intel** (`x86_64`) Macs running macOS 14 or later.
- **Built-in update checker:** Checks GitHub Releases once a week or on demand via **Check for Updates...** in the menu.
- **Localized in 16 languages:** Automatically matches your macOS language (with English fallback).

## Installation (from GitHub Releases)

1. Download the latest `MusicKeyController-v*-macOS-universal.dmg` (or `.zip`) from the [Releases](https://github.com/alexandermasud/MusicKeyController/releases) page.
2. Open the `.dmg` and drag `MusicKeyController.app` into the **Applications** folder.
3. **First launch (Gatekeeper notice):** Because this open-source build is not notarized with a paid Apple Developer account, macOS may show a warning the first time you open it:
   - Try opening `MusicKeyController.app`, then go to **System Settings → Privacy & Security** and click **Open Anyway** (or run `xattr -dr com.apple.quarantine /Applications/MusicKeyController.app` in Terminal).
4. **Grant permissions (one-time):**
   - **Accessibility:** Enable `MusicKeyController` under **System Settings → Privacy & Security → Accessibility** so it can intercept media keys before other apps. *(Note: When updating an unsigned release, macOS may still show the previous entry checked — if media keys don’t respond after an update, select `MusicKeyController`, remove it with **−**, and add it again with **+**.)*
   - **Automation:** Allow `MusicKeyController` to control **Music** (or **Spotify**, whichever you select) when prompted on your first key press.

## Building from Source

Requires only Apple's Xcode Command Line Tools (`xcode-select --install`) — full Xcode is not needed.

```bash
# Optional one-time setup: creates a local code-signing certificate in your Keychain
# so macOS preserves your Accessibility permission across future local rebuilds
./setup-signing.sh

# Build Universal Binary, cleanly install to /Applications, and launch
./install.sh
```

To build a release zip for distribution:

```bash
./build.sh --release
```

## Supported Languages

Automatically uses your macOS system language (falling back to English):

English (`en`), Swedish (`sv`), Norwegian Bokmål (`nb`), Danish (`da`), Finnish (`fi`), German (`de`), French (`fr`), Spanish (`es`), Italian (`it`), Portuguese (`pt`), Dutch (`nl`), Polish (`pl`), Japanese (`ja`), Korean (`ko`), Simplified Chinese (`zh-Hans`), and Traditional Chinese (`zh-Hant`).

## License

MIT License — see [LICENSE](LICENSE).
