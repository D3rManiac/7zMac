#!/bin/bash
# Signs (Developer ID + Hardened Runtime), notarizes and staples 7zMac, then builds a DMG.
#
#   DEVID="Developer ID Application: Name (TEAMID)" NOTARY_PROFILE=7zmac ./scripts/release-signed.sh
set -euo pipefail
cd "$(dirname "$0")/.."
: "${DEVID:?set DEVID to your 'Developer ID Application: ...' identity}"
PROFILE="${NOTARY_PROFILE:-7zmac}"

./scripts/build-app.sh
APP="build/7zMac.app"
VERSION="$(cat VERSION)"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/SevenZipMac" | tr ' ' '-')"
NAME="7zMac-$VERSION-$ARCHS"

echo "==> Signing with Developer ID (hardened runtime)"
codesign --force --options runtime --timestamp --sign "$DEVID" "$APP/Contents/MacOS/7zz"
codesign --force --options runtime --timestamp --sign "$DEVID" "$APP"
codesign --verify --strict --deep --verbose=2 "$APP"

echo "==> Notarizing app"
mkdir -p dist
ditto -c -k --keepParent "$APP" "dist/notarize-app.zip"
xcrun notarytool submit "dist/notarize-app.zip" --keychain-profile "$PROFILE" --wait
rm "dist/notarize-app.zip"
xcrun stapler staple "$APP"

echo "==> Building DMG"
STAGE="$(mktemp -d)"
cp -R "$APP" "$STAGE/"; ln -s /Applications "$STAGE/Applications"
rm -f "dist/$NAME.dmg" "dist/$NAME.zip"
hdiutil create -volname "7zMac $VERSION" -srcfolder "$STAGE" -ov -format UDZO "dist/$NAME.dmg" >/dev/null
rm -r "${STAGE:?}"
codesign --force --timestamp --sign "$DEVID" "dist/$NAME.dmg"
xcrun notarytool submit "dist/$NAME.dmg" --keychain-profile "$PROFILE" --wait
xcrun stapler staple "dist/$NAME.dmg"
(cd build && ditto -c -k --keepParent 7zMac.app "../dist/$NAME.zip")

spctl -a -t exec -vv "$APP"
(cd dist && shasum -a 256 "$NAME.dmg" "$NAME.zip" | tee "$NAME.sha256")
echo "==> dist/$NAME.dmg"
