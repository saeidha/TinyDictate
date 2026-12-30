#!/usr/bin/env bash
# Builds dist/TinyDictate.app and packages it as dist/TinyDictate-<version>.dmg and .zip,
# plus dist/SHA256SUMS.txt.
#
# Usage: scripts/package_app.sh [--universal] [--version X.Y.Z]
#   --universal     build arm64 + x86_64 (default: host architecture only)
#   --version       CFBundleShortVersionString / file names (default: 0.0.0)
#
# Environment:
#   SIGN_IDENTITY       Developer ID Application identity. Unset = ad-hoc signature ("-").
#   NOTARY_APPLE_ID     \
#   NOTARY_TEAM_ID       > all three set = notarize with notarytool and staple the app.
#   NOTARY_PASSWORD     /  Requires SIGN_IDENTITY.
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME=TinyDictate
BUNDLE_ID=io.github.tinydictate.TinyDictate
MIN_OS=14.0
DIST=dist
ENTITLEMENTS=scripts/TinyDictate.entitlements

UNIVERSAL=0
VERSION=0.0.0

die() { echo "error: $*" >&2; exit 1; }

while [[ $# -gt 0 ]]; do
  case "$1" in
    --universal) UNIVERSAL=1; shift ;;
    --version) [[ $# -ge 2 ]] || die "--version needs a value"; VERSION="$2"; shift 2 ;;
    -h|--help) sed -n '2,13p' "$0"; exit 0 ;;
    *) die "unknown argument: $1" ;;
  esac
done

[[ $VERSION =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]] || die "version must be X.Y.Z, got '$VERSION'"

NOTARIZE=0
if [[ -n "${NOTARY_APPLE_ID:-}${NOTARY_TEAM_ID:-}${NOTARY_PASSWORD:-}" ]]; then
  [[ -n "${NOTARY_APPLE_ID:-}" && -n "${NOTARY_TEAM_ID:-}" && -n "${NOTARY_PASSWORD:-}" ]] \
    || die "set all of NOTARY_APPLE_ID, NOTARY_TEAM_ID, NOTARY_PASSWORD, or none"
  [[ -n "${SIGN_IDENTITY:-}" ]] || die "notarization requires SIGN_IDENTITY (Developer ID)"
  NOTARIZE=1
fi

# 1. Rust static library (build/tinyasr/lib/libtinyasr.a), then the Swift product.
# Empty arrays are expanded with the ${arr[@]+...} idiom because macOS ships bash 3.2 (set -u).
if [[ $UNIVERSAL == 1 ]]; then
  ARCH_ARGS=(--arch arm64 --arch x86_64)
  scripts/build_tinyasr.sh --universal
else
  ARCH_ARGS=()
  scripts/build_tinyasr.sh
fi

swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"}
BIN_DIR=$(swift build -c release ${ARCH_ARGS[@]+"${ARCH_ARGS[@]}"} --show-bin-path)
BIN="$BIN_DIR/$APP_NAME"
[[ -x $BIN ]] || die "executable not found: $BIN"

# 2. Assemble the bundle.
rm -rf "$DIST"
APP="$DIST/$APP_NAME.app"
CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
mkdir -p "$MACOS_DIR" "$RES_DIR"

cp "$BIN" "$MACOS_DIR/$APP_NAME"

# SwiftPM resource bundles (*.bundle) sit next to the binary; Bundle.module looks in Resources.
shopt -s nullglob
for b in "$BIN_DIR"/*.bundle; do
  [[ $b == *Tests.bundle ]] && continue  # test fixtures do not belong in the app
  cp -R "$b" "$RES_DIR/"
done
shopt -u nullglob

# Optional icon: only if the user has provided one.
ICON_XML=""
if [[ -f Resources/AppIcon.icns ]]; then
  cp Resources/AppIcon.icns "$RES_DIR/AppIcon.icns"
  ICON_XML="  <key>CFBundleIconFile</key><string>AppIcon</string>"
fi

# Licence texts: tinyasr's Apache-2.0 LICENSE and the consolidated third-party notices.
cp third_party/tinyasr/LICENSE "$RES_DIR/LICENSE-tinyasr.txt"
cp THIRD_PARTY_NOTICES.md "$RES_DIR/THIRD_PARTY_NOTICES.md"

cat > "$CONTENTS/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleDevelopmentRegion</key><string>en</string>
  <key>CFBundleExecutable</key><string>$APP_NAME</string>
  <key>CFBundleIdentifier</key><string>$BUNDLE_ID</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleName</key><string>$APP_NAME</string>
  <key>CFBundleDisplayName</key><string>$APP_NAME</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$VERSION</string>
  <key>CFBundleVersion</key><string>$VERSION</string>
$ICON_XML
  <key>LSMinimumSystemVersion</key><string>$MIN_OS</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.productivity</string>
  <key>LSUIElement</key><false/>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSMicrophoneUsageDescription</key><string>TinyDictate uses the microphone to transcribe your speech on this Mac.</string>
  <key>NSPrincipalClass</key><string>NSApplication</string>
</dict>
</plist>
PLIST
plutil -lint "$CONTENTS/Info.plist" >/dev/null

# 3. Code signing (hardened runtime + audio-input entitlement).
[[ -f $ENTITLEMENTS ]] || die "missing $ENTITLEMENTS"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  echo "Signing with: $SIGN_IDENTITY"
  codesign --force --options runtime --timestamp --entitlements "$ENTITLEMENTS" \
    --sign "$SIGN_IDENTITY" "$APP"
else
  echo "Signing ad-hoc (set SIGN_IDENTITY for a Developer ID signature)"
  codesign --force --options runtime --entitlements "$ENTITLEMENTS" --sign - "$APP"
fi
codesign --verify --strict --verbose=2 "$APP"

# 4. Notarize and staple the app before it is archived, so the zip and dmg carry the ticket.
if [[ $NOTARIZE == 1 ]]; then
  NOTARY_ZIP="$DIST/notarize-upload.zip"
  ditto -c -k --keepParent "$APP" "$NOTARY_ZIP"
  OUT=$(xcrun notarytool submit "$NOTARY_ZIP" \
          --apple-id "$NOTARY_APPLE_ID" --team-id "$NOTARY_TEAM_ID" --password "$NOTARY_PASSWORD" \
          --wait 2>&1) || true
  echo "$OUT"
  rm -f "$NOTARY_ZIP"
  grep -q "status: Accepted" <<<"$OUT" || die "notarization was not accepted (see output above)"
  xcrun stapler staple "$APP"
  xcrun stapler validate "$APP"
fi

# 5. Archives.
ZIP="$DIST/$APP_NAME-$VERSION.zip"
DMG="$DIST/$APP_NAME-$VERSION.dmg"

ditto -c -k --sequesterRsrc --keepParent "$APP" "$ZIP"

STAGE="$DIST/.dmg-stage"
rm -rf "$STAGE"
mkdir -p "$STAGE"
cp -R "$APP" "$STAGE/"
ln -s /Applications "$STAGE/Applications"
hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$STAGE" -ov -format UDZO "$DMG"
rm -rf "$STAGE"
if [[ -n "${SIGN_IDENTITY:-}" ]]; then
  codesign --force --timestamp --sign "$SIGN_IDENTITY" "$DMG"
fi

(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" "$(basename "$ZIP")" > SHA256SUMS.txt)

echo
echo "Built:"
ls -1 "$DIST" | sed "s|^|  $DIST/|"
