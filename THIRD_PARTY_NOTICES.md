# Third-party notices

## 7-Zip

7zMac is a graphical front end. All compression, extraction and testing is done
by **7-Zip** (`7zz`, the console version of 7-Zip for macOS), which is bundled
unchanged inside the app (`7zMac.app/Contents/MacOS/7zz`) and in this repository
(`vendor/7zip/7zz`). It runs as a separate program; 7zMac does not link to it.

- 7-Zip Copyright (C) 1999-2026 Igor Pavlov
- Website and source code: <https://www.7-zip.org/>
- License: GNU LGPL (most code), BSD 3-clause / 2-clause (some parts) and the
  unRAR license restriction (RAR decompression code). The full text is in
  [`vendor/7zip/License.txt`](vendor/7zip/License.txt) and inside the app at
  `Contents/Resources/7-Zip/License.txt`.

Important unRAR restriction (from the 7-Zip license): the unRAR source code
cannot be used to reproduce the RAR compression algorithm, which is proprietary.

The `7zz` binary in this repository is the unmodified `7zz` from the 7-Zip 26.06
package for macOS (`7z2606-mac.tar.xz`, <https://www.7-zip.org/download.html>).
It can be replaced with `./scripts/update-7zz.sh <version>`.

7zMac is an independent, unofficial project and is not affiliated with or
endorsed by Igor Pavlov or the 7-Zip project.
