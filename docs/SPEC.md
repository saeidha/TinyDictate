# TinyDictate: Specification

Native macOS 14+ SwiftUI speech-to-text app for English and Persian, powered by
[dkaraush/tinyasr](https://github.com/dkaraush/tinyasr) (Rust, C API, INT4 Zipformer models). UI in English.

## 1. Engine integration
- `tinyasr` is a git submodule; `scripts/build_tinyasr.sh` builds `libtinyasr.a` (arm64, optionally universal).
- `Sources/CTinyASR` exposes the upstream headers through a module map. No C symbol is invented.
- All C calls live in the `TinyASREngine` actor; inference never runs on the `MainActor`.

### Upstream facts the design depends on
- Audio is mono Float32, 16 kHz, in [-1, 1].
- One language per session or file.
- The library reads uncompressed models; downloads are `.gz` and are unpacked by the app.
- `tinyasr_session_finish` finalizes the stream. There is no separate second-pass call: the second pass
  re-runs the recorded audio through `tinyasr_file_*` (up to 30 minutes).
- Language ID is `tinylid_detect` with candidates `en,fa`, after `tinylid_set_vad`.

## 2. Models
- Stored in `~/Library/Application Support/TinyDictate/models/`.
- Required: `en-fa`, `tinylid`, `silero_vad`, `tinypar` (about 37 MB). Optional: `fa`.
- Downloaded on first launch from a pinned upstream commit, SHA-256 checked, moved into place atomically,
  with per-file progress and retry.
- Optional idle unload after 5 minutes. Idle memory target: under 40 MB.

## 3. Language
- Modes: Auto (EN/FA), English, Persian. Auto detects on the first seconds of speech and shows a badge.
- Transcript direction is RTL for Persian and LTR for English.

## 4. Live transcription
- `AVAudioEngine` + `AVAudioConverter`, microphone permission handling, level meter.
- Partial text while speaking; second pass on stop.

## 5. File transcription
- Open panel or drag and drop. wav, m4a, mp3, aac, flac, caf, mp4 (ogg/opus when the OS can decode them).
- Streaming decode with low memory use, progress and cancel.

## 6. Interface
- **Menu bar:** state icon, popover with language picker, start/stop, open file, transcript, Copy,
  Open Desktop Window, Quit.
- **Window:** toolbar (language, record, open, float on top, settings), editable transcript, Copy, Clear,
  Save as .txt, counts, detected-language pill, session history.
- **Settings:** auto-copy, show in Dock, idle unload, model storage (location, re-download, clear), hotkey.

## 7. Global double-tap Fn hotkey
- Two press-release cycles of `Fn`/Globe within 400 ms, each press under 300 ms, with no other modifier,
  key or click in between.
- Idle: open the chosen surface (popover or window) and start recording. Recording: stop, run the second
  pass, auto-copy if enabled.
- Needs Accessibility / Input Monitoring permission; Settings shows the status and a button to grant it.
- Enable toggle (on by default). Event-driven, no polling.

## 8. Release
- `scripts/package_app.sh`: signed `.app` (ad-hoc by default), `.dmg`, `.zip`, `SHA256SUMS.txt`.
- `ci.yml`: build and test on push and pull request.
- `scripts/release.sh`: universal build on a Mac, published as the latest GitHub Release.
- `release.yml`: manual fallback with the same result and optional Developer ID signing and notarization.
