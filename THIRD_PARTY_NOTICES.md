# Third-party notices

TinyDictate uses the components below. Their licence texts or attributions are reproduced or linked here. The packaged app copies this file to `Contents/Resources/THIRD_PARTY_NOTICES.md`, and the tinyasr licence text to `Contents/Resources/LICENSE-tinyasr.txt`.

## tinyasr

- Source: https://github.com/dkaraush/tinyasr (git submodule at `third_party/tinyasr`)
- Licence: Apache License, Version 2.0 (`third_party/tinyasr/LICENSE`). Upstream states that this licence also covers the model files in `models/`.
- Contents used: the `libtinyasr` Rust library (no third-party Rust crate dependencies, per its `Cargo.toml`) and the model files `models/en-fa.tzf.gz`, `models/tinylid.bin.gz` and `models/tinypar.tpar.gz`.
- Changes: TinyDictate links the library through a C header (`Sources/CTinyASR`) and builds it with `scripts/build_tinyasr.sh`. Upstream sources are not modified.

## Silero VAD

- Source: https://github.com/snakers4/silero-vad
- Used for: voice activity detection. The model is `models/silero_vad.onnx.gz`, shipped inside tinyasr.
- Licence: MIT

```
MIT License

Copyright (c) [COPYRIGHT LINE: copy verbatim from the upstream silero-vad LICENSE file]

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
```

## Training data: YODAS v3

- Source: https://huggingface.co/datasets/espnet/yodas3
- Licence: CC BY 3.0 (https://creativecommons.org/licenses/by/3.0/)
- Relevance: tinyasr models were trained primarily on this corpus. The corpus is not distributed with TinyDictate. The dataset card gives per-source attribution.
- Attribution as stated in the tinyasr README: "Models were trained primarily on YODAS v3 (ESPnet, CC BY 3.0), a corpus of Creative Commons-licensed YouTube audio; see the dataset card for per-source attribution."

## Swift packages

TinyDictate has no external Swift package dependencies (see `Package.swift`).
