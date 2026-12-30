# TinyDictate: Plan

See [SPEC.md](SPEC.md). Each milestone is verified before it counts as done.

## Milestone 1: Build and FFI
- [x] Submodule (shallow, sparse) and header review
- [x] `libtinyasr.a` build script, `CTinyASR` module
- [x] `TinyASREngine`, EN and FA transcription tests

## Milestone 2: Models and audio
- [x] `ModelManager` (download, checksum, unpack)
- [x] `AudioFileDecoder`
- [x] `AudioCaptureManager` (not yet tried with a real microphone)
- [x] Auto EN/FA detection

## Milestone 3: App (built; UI not yet exercised by hand)
- [x] Menu bar popover and desktop window
- [x] Live streaming UI, file drag and drop, RTL/LTR
- [x] Settings, auto-copy, history
- [x] Double-tap Fn hotkey

## Milestone 4: Packaging and release
- [x] `package_app.sh`, workflows, README (written)
- [x] Local `.app` / `.dmg` verified
- [ ] CI green
- [x] `v0.1.0` published (built locally)

## Manual checks before calling it done
- [ ] Microphone permission and live dictation in English and Persian
- [ ] Double-tap Fn from another app; Fn+arrow, Fn+F-keys and holding Fn do not trigger
- [ ] First-launch model download
