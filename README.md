# TinyDictate

TinyDictate is a native macOS (14 or later) speech-to-text app for English and Persian. Speech is transcribed on your Mac using [tinyasr](https://github.com/dkaraush/tinyasr).

## Features

- Live dictation as you speak
- File transcription
- English and Persian, detected automatically
- Menu bar item and main window, with a history of recent transcripts
- Dark interface with right-to-left layout for Persian text (see [DESIGN.md](DESIGN.md))
- Drop an audio file on the menu bar icon or the window
- Global hotkey: double-tap Fn

## Install

Download `TinyDictate-<version>.dmg` (or the `.zip`) from the [GitHub Releases](https://github.com/saeidha/TinyDictate/releases) page, then drag TinyDictate to Applications.

Release builds are ad-hoc signed and are not notarized by Apple unless the release notes say otherwise. On first launch macOS will block the app. To open it:

1. Try to open TinyDictate once and dismiss the warning.
2. Open **System Settings > Privacy & Security**.
3. Scroll to the **Security** section and click **Open Anyway** next to TinyDictate.
4. Confirm with your password or Touch ID.

Check the download against `SHA256SUMS.txt` from the same release if you want to verify it:

```sh
shasum -a 256 -c SHA256SUMS.txt
```

## Interface

- **Menu bar:** the icon shows whether TinyDictate is idle, recording or processing. Click it for the language picker, record button, transcript and Copy.
- **Window** (Cmd-0): the editable transcript, with record, open file and float-on-top in the toolbar. The history column is hidden until you turn it on. An empty transcript shows where to drop a file.
- **Settings** (Cmd-,): auto-copy, show in Dock, idle unload, models and the hotkey.

Shortcuts: Cmd-R start or stop, Cmd-O open a file, Cmd-S save the transcript.

## Permissions

- **Microphone**: required for dictation. macOS asks on first use.
- **Input Monitoring or Accessibility**: required for the global Fn hotkey. Use **Grant Permission** in TinyDictate's settings, or **System Settings > Privacy & Security**. If the status does not change, quit and reopen the app. After rebuilding or updating an ad-hoc signed app you may have to remove the old entry and grant it again.
- **Keyboard settings may conflict with the Fn hotkey.** If macOS uses Fn for Dictation or the emoji picker, the double-tap may not reach TinyDictate. Set **System Settings > Keyboard > "Press 🌐 key to"** to **Do Nothing**, and check the Dictation shortcut in the same pane.

## Using the hotkey

Tap Fn (Globe) twice quickly: each press shorter than 300 ms, both within 400 ms. The same gesture stops the recording. Holding Fn, or combining it with another key or a mouse click, does nothing.

When it starts a recording, TinyDictate opens the surface chosen in Settings: the desktop window, or a panel under the menu bar icon with the same controls as the menu. The panel closes when you click elsewhere; recording continues.

## Models

On first launch TinyDictate downloads its speech models (about 37 MB in total). They are stored in:

```
~/Library/Application Support/TinyDictate/models
```

The app needs network access for this one-time download. Dictation runs on-device after that.

## Build from source

Requirements:

- macOS 14 or later
- Xcode with Swift 6
- A Rust toolchain (`rustup`), with the `aarch64-apple-darwin` target (and `x86_64-apple-darwin` for universal builds)
- Git, to fetch the tinyasr submodule

```sh
git clone https://github.com/saeidha/TinyDictate.git
cd REPO
git submodule update --init --depth 1 --filter=blob:none third_party/tinyasr

scripts/build_tinyasr.sh        # builds build/tinyasr/lib/libtinyasr.a
swift build -c release
swift test
```

The submodule is large, so the shallow, blobless form above is recommended. Do not use `--recursive`.

To run from Xcode or `swift run`, build `build/tinyasr/lib/libtinyasr.a` first; `Package.swift` links it from that path.

### Package the app

```sh
scripts/package_app.sh [--universal] [--version X.Y.Z]
```

This produces, in `dist/`:

- `TinyDictate.app`
- `TinyDictate-<version>.dmg`
- `TinyDictate-<version>.zip`
- `SHA256SUMS.txt`

Without `SIGN_IDENTITY`, the app is ad-hoc signed. Set `SIGN_IDENTITY` to a `Developer ID Application` identity to sign with it. Set `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID` and `NOTARY_PASSWORD` as well to notarize and staple the app. Notarization requires `SIGN_IDENTITY`.

## Release process

Releases are built on a Mac and published with the GitHub CLI:

```sh
scripts/release.sh 1.2.3   # from a clean, pushed main
```

The script builds a universal app, packages the DMG, ZIP and `SHA256SUMS.txt`, and publishes them as the latest GitHub Release. Signing and notarization use the environment variables described above.

The `Release` workflow (`.github/workflows/release.yml`) does the same on GitHub and is started by hand on a version tag.

Signing secrets for the workflow (all optional): `MACOS_CERTIFICATE` (base64 `.p12`), `MACOS_CERTIFICATE_PASSWORD`, `SIGN_IDENTITY`, and for notarization `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID`, `NOTARY_PASSWORD`. Without them the release is ad-hoc signed.

## Attribution and licences

No project licence has been chosen yet.

Third-party components:

- **tinyasr**: Apache License 2.0. Includes the speech models in `third_party/tinyasr/models`.
- **Silero VAD** (voice activity detection, shipped inside tinyasr): MIT License.
- **Training data**: tinyasr models were trained primarily on YODAS v3, licensed CC BY 3.0. See the dataset card for per-source attribution.

Full texts and attributions are in [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
