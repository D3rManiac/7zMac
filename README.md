<p align="center">
  <img src="docs/icon.png" width="128" alt="7zMac icon">
</p>

<h1 align="center">7zMac</h1>

<p align="center">
  <b>A free graphical 7-Zip for macOS – modelled after the 7-Zip File Manager for Windows.</b><br>
  Open, create, test and extract 7z, zip, rar, tar, gz, xz, iso and many more archives.
</p>

<p align="center">
  <a href="README.de.md">🇩🇪 Deutsche Anleitung</a>
</p>

![7zMac main window](docs/screenshot-main.png)

> **Unofficial project.** 7zMac is a graphical front end for the official 7-Zip command line
> program (`7zz`) by Igor Pavlov. It is not affiliated with the 7-Zip project.

---

## Contents

- [Features](#features)
- [Installation (for everyone)](#installation-for-everyone)
- [First start](#first-start)
- [How to use](#how-to-use)
- [Finder integration (right-click menu)](#finder-integration-right-click-menu)
- [Building from source](#building-from-source)
- [FAQ & troubleshooting](#faq--troubleshooting)
- [Project structure](#project-structure)
- [License](#license)

## Features

**File manager for archives**
- Toolbar in the title bar with **Extract, Add, Test, Copy, Move, Delete, Info** and a search field that filters the current folder
- Sidebar with favorite folders, recently opened archives, volumes and a drop zone that creates a new archive
- Path bar with breadcrumbs through folders and archives; double-click it (or press ⇧⌘G) to type a path, even *into* an archive: `/Users/me/Downloads/photos.zip/2024`
- Inspector with the details of the selected item, its compression ratio and the properties of the archive
- Browse archives like folders, archives inside archives (e.g. `.tar` in `.tar.gz`) included
- Sortable columns: Name, Size, Packed Size, Compression, Modified – and on request Created, Attributes, Encrypted, CRC, Method, Comment (right-click the header to show/hide columns)
- Back / forward / up one level, favorites, status bar with selection size
- Drag & drop: drop files onto an open archive to add them

**Compression** ("Add to Archive" dialog)
- Formats: **7z, zip, tar, tar.gz, tar.xz, tar.bz2, gzip, bzip2, xz, wim**
- Compression level (Store … Ultra), method (LZMA2, LZMA, PPMd, BZip2, Deflate, Deflate64), dictionary size, word size, solid block size, CPU threads
- **AES-256 encryption**, optionally with encrypted file names (7z)
- Split into volumes (e.g. 100 MB, 4 GB for FAT drives)
- Update modes (add & replace, update, freshen, synchronize), path modes
- Leaves out macOS clutter (`.DS_Store`, `._*`, `__MACOSX`) – switchable

**Extraction**
- Extract all or only the selected files, also from sub folders of an archive
- Overwrite modes: ask, overwrite, skip, auto rename, rename existing – with a "Confirm File Replace" dialog
- Supports everything 7-Zip can read: 7z, zip, rar, tar, gz, bz2, xz, zst, lzma, cab, iso, dmg, wim, arj, lzh, cpio, rpm, deb, msi, vhd(x), vmdk, squashfs, … and split archives (`.001`)

**Editing archives** (7z, zip, tar, wim)
- Add files into any folder of an archive, delete, rename, create folders
- Open a file from an archive, edit and save it – 7zMac offers to put the changed file back into the archive

**More**
- Test archives for errors
- Checksums: CRC-32, CRC-64, MD5, SHA-1, SHA-256, SHA-512, SHA3-256, XXH64, BLAKE2sp
- Split and combine files, benchmark, properties window
- Progress window with speed, remaining time, **pause** and **cancel**
- Finder right-click menu (Quick Actions / Services)
- English and German user interface

| Add to Archive | Extract | Progress |
|---|---|---|
| ![Add](docs/screenshot-add.png) | ![Extract](docs/screenshot-extract.png) | ![Progress](docs/screenshot-progress.png) |

## Installation (for everyone)

**Requirements:** a Mac with **macOS 14 (Sonoma) or newer**.

1. Open the [**Releases**](../../releases) page of this repository.
2. Download the latest `7zMac-….dmg`.
3. Double-click the downloaded file. A window opens.
4. Drag **7zMac** onto the **Applications** folder.
5. Open your *Applications* folder and double-click **7zMac**.
   The first time, macOS asks for confirmation – see the next section.

That's it. 7-Zip itself is already included, you don't need to install anything else.

**With Homebrew** (Apple Silicon):

```bash
brew tap D3rManiac/7zmac https://github.com/D3rManiac/7zMac
brew install --cask 7zmac
```

7zMac keeps itself up to date (*7zMac → Check for Updates…*).

## First start

Since 1.0.0 the downloads on the [Releases page](../../releases) are signed with an Apple
Developer ID and **notarized by Apple**. On the first start macOS only asks
*"7zMac was downloaded from the Internet. Are you sure you want to open it?"* – click **Open**.

<details>
<summary>Warning "Apple could not verify 7zMac is free of malware" (older or self-signed builds)</summary>

Builds that are not notarized (for example your own builds that you passed on to someone else) show this
warning. You only have to allow it **once**:

1. Click **Done** (or **OK**) in the warning.
2. Open **System Settings** → **Privacy & Security**.
3. Scroll down. Next to *"7zMac" was blocked…* click **Open Anyway**.
4. Confirm with your password or Touch ID, then click **Open Anyway** again.

Terminal alternative:

```bash
xattr -dr com.apple.quarantine /Applications/7zMac.app
```
</details>

If you build 7zMac yourself (see below), no warning appears.

## How to use

| I want to … | Do this |
|---|---|
| **Look into an archive** | Double-click it in 7zMac – or in Finder right-click → *Open With* → *7zMac* |
| **Extract everything** | Select the archive → **Extract** → choose a folder → OK |
| **Extract only some files** | Open the archive, select the files → **Extract** (or **Copy**) |
| **Create an archive** | Select files/folders → **Add** → choose format and options → OK |
| **Create a password-protected archive** | In *Add to Archive* type a password under *Encryption* (for 7z also tick *Encrypt file names*) |
| **Add files to an existing archive** | Open the archive and drag files into the window, or click **Add** |
| **Check an archive for damage** | Select it → **Test** |
| **Calculate a checksum (SHA-256 …)** | Right-click a file → *CRC SHA* → choose the algorithm |
| **Go up one folder** | ⌫ (Backspace) or ⌘↑ |

Useful shortcuts: **⌘O** open archive · **⌘I** properties · **⌘⌫** delete · **F5** copy to · **F6** move to ·
**⇧⌘N** new folder · **⌘R** refresh · **⇧⌘.** show hidden files · **⌘,** settings.

> **Tip:** Want 7zMac to be the default app for an archive type (e.g. all `.7z` files)?
> In Finder select such a file → **⌘I** → *Open with:* **7zMac** → **Change All…**

## Finder integration (right-click menu)

Right-click files in Finder → **Quick Actions** (or **Services**):

- 7zMac: Open Archive · Extract Files… · Extract Here · Extract to Subfolder · Test Archive
- 7zMac: Add to Archive… · Compress to .7z · Compress to .zip

If the entries don't show up:
1. Make sure 7zMac is in the *Applications* folder and was started once.
2. **System Settings** → **Keyboard** → **Keyboard Shortcuts…** → **Services** → *Files and Folders* → tick the 7zMac entries.
3. Or in 7zMac: **Settings (⌘,)** → *Finder* → **Refresh Services**, then log out and in again.

## Building from source

You need the free **Xcode Command Line Tools** (the install script asks for them if they are missing).
No Apple developer account is needed (only for the notarized release build, see `scripts/release-signed.sh`).

```bash
git clone https://github.com/YOUR-GITHUB-NAME/7zMac.git
cd 7zMac
./scripts/install.sh
```

`install.sh` builds the app, copies it to `/Applications` (or `~/Applications`) and starts it.

Other commands:

| Command | What it does |
|---|---|
| `./scripts/build-app.sh` | builds `build/7zMac.app` |
| `swift test` | runs the unit and integration tests |
| `./scripts/make-dmg.sh` | builds `dist/7zMac-<version>-<arch>.dmg` + `.zip` for a GitHub release |
| `./scripts/update-7zz.sh 2606` | downloads 7-Zip 26.06 from 7-zip.org into `vendor/7zip/` |
| `python3 scripts/translations_de.py` | regenerates the German texts and reports missing translations |
| `make app` / `make run` / `make test` / `make dmg` | the same via `make` |

The app is built for the CPU architecture(s) of the bundled `vendor/7zip/7zz`
(check with `lipo -archs vendor/7zip/7zz`). If that binary supports both Apple Silicon and Intel,
you can build a universal app with full Xcode: `ARCHS="arm64 x86_64" ./scripts/build-app.sh`.

You can also open `Package.swift` in Xcode to work on the code.

## FAQ & troubleshooting

**Which 7-Zip version is used?**
The bundled one (currently 7-Zip 26.06). See *7zMac → About 7zMac* or *Settings → 7-Zip*.
You can point 7zMac to another `7zz` there (e.g. from Homebrew: `brew install sevenzip`).

**Can I create RAR archives?**
No. RAR is a proprietary format – 7-Zip (and therefore 7zMac) can only *extract* RAR files.

**My ZIP password with umlauts (ä, ö, ü) is rejected.**
The ZIP format only supports plain ASCII passwords in 7-Zip. Use another password or the 7z format.

**Why can't I change a .rar / .iso / .tar.gz archive?**
7-Zip can only modify 7z, zip, tar and wim archives. Other formats are read-only ("Read-only" in the status bar).

**Where are temporary files stored?**
Files opened from inside archives are extracted to a temporary folder that is deleted when 7zMac quits.

**Does 7zMac send any data anywhere?**
Only the update check. At every start (and once a day while it runs) 7zMac downloads a small file (`appcast.xml`) from GitHub to see whether a new version exists (via Sparkle; GitHub sees your IP address like for any download). Nothing about you or your files is sent, and there is no telemetry. You can switch the check off in *Settings → General → Check for updates automatically*.

**Something doesn't work.**
Please open an [issue](../../issues) and describe what you did, what you expected and what happened.
The error window has a *Copy* button for the 7-Zip messages.

## Project structure

```
Sources/SevenZipKit/     UI-free core: finds and runs 7zz, parses its output (tested)
Sources/SevenZipMac/     the app (SwiftUI + AppKit)
  App/                   app entry, menus, settings, helpers
  Browser/               file manager window (model, actions, view)
  Operations/            compress / extract / test / edit jobs, progress window
  Dialogs/               Add to Archive, Extract, Properties, Settings, Benchmark
  Services/              Finder right-click integration
Tests/SevenZipKitTests/  unit tests + integration tests against the real 7zz
Resources/               Info.plist, app icon, translations
scripts/                 build, install, DMG, icon and translation scripts
vendor/7zip/             the official 7-Zip console program (7zz) + its license
```

How it works: 7zMac never touches the archive formats itself. Every action runs the official `7zz`
program with the right command line (e.g. `7zz x archive.7z -o… -aoa`), reads its progress output and
shows the result. Passwords are passed via standard input, never on the command line.

## License

- 7zMac source code: [MIT License](LICENSE)
- 7-Zip (`vendor/7zip/7zz`, bundled in the app): © Igor Pavlov, GNU LGPL + unRAR restriction –
  see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md) and [vendor/7zip/License.txt](vendor/7zip/License.txt)
