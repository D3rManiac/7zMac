#!/bin/bash
# Builds the app and packs it into dist/7zMac-<version>-<arch>.dmg and .zip (for GitHub Releases).
set -euo pipefail
cd "$(dirname "$0")/.."
./scripts/build-app.sh

VERSION="$(cat VERSION)"
ARCHS="$(lipo -archs build/7zMac.app/Contents/MacOS/SevenZipMac | tr ' ' '-')"
NAME="7zMac-$VERSION-$ARCHS"
mkdir -p dist
STAGE="$(mktemp -d)"
cp -R build/7zMac.app "$STAGE/"
ln -s /Applications "$STAGE/Applications"
rm -f "dist/$NAME.dmg" "dist/$NAME.zip"
hdiutil create -volname "7zMac $VERSION" -srcfolder "$STAGE" -ov -format UDZO "dist/$NAME.dmg" >/dev/null
rm -r "${STAGE:?}"
(cd build && ditto -c -k --keepParent 7zMac.app "../dist/$NAME.zip")
(cd dist && shasum -a 256 "$NAME.dmg" "$NAME.zip" | tee "$NAME.sha256")
echo "==> dist/$NAME.dmg and dist/$NAME.zip"
