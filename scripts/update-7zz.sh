#!/bin/bash
# Downloads the official 7-Zip console version for macOS into vendor/7zip/.
#   ./scripts/update-7zz.sh 2606     # = 7-Zip 26.06
set -euo pipefail
cd "$(dirname "$0")/.."
VER="${1:?usage: $0 <version without dot, e.g. 2606>}"
URL="https://www.7-zip.org/a/7z${VER}-mac.tar.xz"
TMP="$(mktemp -d)"
echo "==> Downloading $URL"
curl -fL --proto '=https' -o "$TMP/7z.tar.xz" "$URL"
mkdir "$TMP/x"
tar -xJf "$TMP/7z.tar.xz" -C "$TMP/x"
if [[ -d vendor/7zip ]]; then rm -r vendor/7zip; fi
mkdir -p vendor/7zip
cp "$TMP/x/7zz" "$TMP/x/License.txt" "$TMP/x/readme.txt" "$TMP/x/History.txt" vendor/7zip/
if [[ -d "$TMP/x/MANUAL" ]]; then cp -R "$TMP/x/MANUAL" vendor/7zip/; fi
rm -r "${TMP:?}"
echo "==> vendor/7zip updated:"
vendor/7zip/7zz | head -3
lipo -archs vendor/7zip/7zz
