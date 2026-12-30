#!/usr/bin/env bash
# Builds libtinyasr.a into build/tinyasr/lib.
# Usage: scripts/build_tinyasr.sh [--universal]   (default: aarch64-apple-darwin only)
set -euo pipefail
cd "$(dirname "$0")/.."

SRC=third_party/tinyasr
OUT=build/tinyasr/lib
TARGETS=(aarch64-apple-darwin)
[[ "${1:-}" == "--universal" ]] && TARGETS+=(x86_64-apple-darwin)
export MACOSX_DEPLOYMENT_TARGET=14.0

[[ -f $SRC/Cargo.toml ]] || git submodule update --init --depth 1 "$SRC"

LIBS=()
for t in "${TARGETS[@]}"; do
  command -v rustup >/dev/null && rustup target add "$t" >/dev/null
  # Target dir lives outside the submodule so its working tree stays clean.
  cargo build --manifest-path "$SRC/Cargo.toml" --release --features c-api --target "$t" --target-dir build/cargo
  LIBS+=("build/cargo/$t/release/libtinyasr.a")
done

mkdir -p "$OUT"
lipo -create "${LIBS[@]}" -output "$OUT/libtinyasr.a"
lipo -info "$OUT/libtinyasr.a"
