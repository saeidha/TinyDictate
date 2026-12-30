#!/usr/bin/env bash
# Builds a universal release on this Mac and publishes it as the latest GitHub Release.
# Usage: scripts/release.sh X.Y.Z
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=${1:?usage: scripts/release.sh X.Y.Z}
[[ -z $(git status --porcelain) ]] || { echo "Commit or stash your changes first." >&2; exit 1; }
git fetch -q origin main
[[ $(git rev-parse HEAD) == $(git rev-parse origin/main) ]] || { echo "HEAD must match origin/main." >&2; exit 1; }

scripts/package_app.sh --universal --version "$VERSION"

gh release create "v$VERSION" \
  "dist/TinyDictate-$VERSION.dmg" "dist/TinyDictate-$VERSION.zip" dist/SHA256SUMS.txt \
  --target "$(git rev-parse HEAD)" --title "TinyDictate $VERSION" --latest --generate-notes \
  --notes "Universal build (Apple silicon and Intel), macOS 14 or later. Not notarized: after the first launch is blocked, open System Settings > Privacy & Security and choose Open Anyway."
