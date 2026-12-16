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
# Sparkle: nested code first (inside-out), then the framework, then 7zz and the app.
SPK="$APP/Contents/Frameworks/Sparkle.framework/Versions/B"
for item in "$SPK/XPCServices/Installer.xpc" "$SPK/XPCServices/Downloader.xpc" "$SPK/Autoupdate" "$SPK/Updater.app"; do
    [[ -e "$item" ]] && codesign --force --options runtime --timestamp --sign "$DEVID" "$item"
done
codesign --force --options runtime --timestamp --sign "$DEVID" "$APP/Contents/Frameworks/Sparkle.framework"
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

echo "==> Updating appcast.xml (needs the Sparkle private key in the keychain)"
GEN=".build/artifacts/sparkle/Sparkle/bin/generate_appcast"
WORK="$(mktemp -d)"
cp "dist/$NAME.zip" "$WORK/"
[[ -f appcast.xml ]] && cp appcast.xml "$WORK/"
# Release notes shown in the update window: this version's section of CHANGELOG.md.
python3 scripts/release-notes.py "$VERSION" > "$WORK/$NAME.html"
"$GEN" --link "https://github.com/D3rManiac/7zMac" --download-url-prefix "https://github.com/D3rManiac/7zMac/releases/download/v$VERSION/" "$WORK"
cp "$WORK/appcast.xml" appcast.xml
rm -r "${WORK:?}"
echo "    Commit appcast.xml and Casks/7zmac.rb to main AFTER the GitHub release has been published."

echo "==> Updating Casks/7zmac.rb"
DMG_SHA="$(shasum -a 256 "dist/$NAME.dmg" | cut -d' ' -f1)"
sed -i '' -e "s/^  version \".*\"/  version \"$VERSION\"/" -e "s/^  sha256 \".*\"/  sha256 \"$DMG_SHA\"/" Casks/7zmac.rb
python3 scripts/release-notes.py "$VERSION" --markdown > "dist/$NAME-notes.md"
echo "    GitHub release notes: dist/$NAME-notes.md"

spctl -a -t exec -vv "$APP"
(cd dist && shasum -a 256 "$NAME.dmg" "$NAME.zip" | tee "$NAME.sha256")
echo "==> dist/$NAME.dmg"
