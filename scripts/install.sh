#!/bin/bash
# One-step install from source: builds 7zMac and copies it to /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."

if ! xcode-select -p >/dev/null 2>&1; then
    echo "The Xcode Command Line Tools are required. A dialog will open – click \"Install\","
    echo "wait until it has finished, then run this script again."
    xcode-select --install || true
    exit 1
fi

./scripts/build-app.sh

DEST="/Applications"
if [[ ! -w "$DEST" ]]; then
    DEST="$HOME/Applications"
    mkdir -p "$DEST"
fi

echo "==> Installing to $DEST/7zMac.app"
if pgrep -xq SevenZipMac; then osascript -e 'quit app "7zMac"' || true; sleep 1; fi
if [[ -d "$DEST/7zMac.app" ]]; then rm -r "${DEST:?}/7zMac.app"; fi
cp -R build/7zMac.app "$DEST/"

# Register the app and its Finder services with macOS.
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "$DEST/7zMac.app" || true
/System/Library/CoreServices/pbs -update || true

echo ""
echo "7zMac is installed in $DEST. Starting it now…"
open "$DEST/7zMac.app"
