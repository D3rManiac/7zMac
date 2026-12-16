#!/bin/bash
# Builds build/7zMac.app (release build, ad-hoc signed, with 7zz bundled).
#
#   ./scripts/build-app.sh                          # architecture(s) of the bundled 7zz
#   ARCHS="arm64 x86_64" ./scripts/build-app.sh     # force a universal build (needs full Xcode)
set -euo pipefail
cd "$(dirname "$0")/.."

APP_NAME="7zMac"
VERSION="$(cat VERSION)"
BUILD_NUMBER="$(git rev-list --count HEAD 2>/dev/null || echo 1)"
SEVENZ="vendor/7zip/7zz"
APP="build/$APP_NAME.app"

if [[ ! -x "$SEVENZ" ]]; then
    echo "error: $SEVENZ not found. Run ./scripts/update-7zz.sh first." >&2
    exit 1
fi

# Build for the architectures the bundled 7zz supports (default), or for $ARCHS.
if [[ -z "${ARCHS:-}" ]]; then
    ARCHS="$(lipo -archs "$SEVENZ" 2>/dev/null || uname -m)"
fi
ARCH_FLAGS=()
for a in $ARCHS; do ARCH_FLAGS+=(--arch "$a"); done

echo "==> Building $APP_NAME $VERSION ($ARCHS)"
swift build -c release "${ARCH_FLAGS[@]}"
BIN_DIR="$(swift build -c release "${ARCH_FLAGS[@]}" --show-bin-path)"

echo "==> Assembling $APP"
if [[ -d "$APP" ]]; then rm -r "build/$APP_NAME.app"; fi
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources/7-Zip"
cp "$BIN_DIR/SevenZipMac" "$APP/Contents/MacOS/SevenZipMac"
mkdir -p "$APP/Contents/Frameworks"
ditto "$BIN_DIR/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
cp "$SEVENZ" "$APP/Contents/MacOS/7zz"
chmod 755 "$APP/Contents/MacOS/7zz"
sed -e "s/__VERSION__/$VERSION/" -e "s/__BUILD__/$BUILD_NUMBER/" Resources/Info.plist > "$APP/Contents/Info.plist"
printf 'APPL????' > "$APP/Contents/PkgInfo"
cp Resources/AppIcon.icns "$APP/Contents/Resources/"
cp -R Resources/*.lproj "$APP/Contents/Resources/"
cp vendor/7zip/License.txt vendor/7zip/readme.txt vendor/7zip/History.txt "$APP/Contents/Resources/7-Zip/"
if [[ -d vendor/7zip/MANUAL ]]; then cp -R vendor/7zip/MANUAL "$APP/Contents/Resources/7-Zip/"; fi
cp LICENSE THIRD_PARTY_NOTICES.md "$APP/Contents/Resources/"

echo "==> Signing (ad-hoc)"
codesign --force --deep --sign - --timestamp=none "$APP/Contents/Frameworks/Sparkle.framework"
codesign --force --sign - --timestamp=none "$APP/Contents/MacOS/7zz"
codesign --force --sign - --timestamp=none "$APP"
codesign --verify --strict "$APP"

echo "==> Done: $APP"
