# Changelog

## Unreleased

## 1.0.7 – 2026-12-16

- Fixed the sidebar of 1.0.6: the rows reacted to clicks about a toolbar height above where they
  were drawn. Rows now react exactly where they are shown, over their whole height and width

## 1.0.6 – 2026-12-16

- Fixed: after a click on a file or folder inside an archive, the next click elsewhere in the
  window was lost – most visibly, the sidebar did not react (since 1.0.4). A plain click started
  an invisible drag that never ended; dragging out of an archive now only starts when the mouse
  really moves, and the click after a finished drag is no longer lost either
- Sidebar rows always react to a click; clicking the open archive goes back to its top level

## 1.0.5 – 2026-12-16

- New main window: sidebar (favorites, recent archives, volumes, drop zone to create an archive),
  toolbar in the title bar with a search field that filters the current folder, breadcrumb path
  bar (double-click or ⇧⌘G to type a path) and an inspector with item details, compression ratio
  and archive properties
- New Compression column; CRC, method, attributes and encrypted are hidden by default (right-click
  the column header to show them) and listed in the inspector
- The title shows the name of the archive or folder, the subtitle its type and compression
- Windows are no longer forced to a fixed size when they open; macOS restores the size you last used

## 1.0.4 – 2026-12-16

- Dragging files and folders out of an archive into Finder works now (1.0.2 offered the drag, but
  Finder did not accept it). The whole selection is dragged, and files are extracted on drop
- "Use 7zMac for archives" no longer ends with "The file couldn't be opened": archive types macOS
  does not know (deb, rpm, msi) are skipped, and a message says how many types were set

## 1.0.3 – 2026-12-16

- 7zMac now looks for updates at every start (before: once a day, and never on the first start).
  Can be switched off in Settings ▸ General
- The updater writes what it does to the system log (Console.app, search for "7zMac update")

## 1.0.2 – 2026-12-16

- Drag files and folders out of an open archive straight into Finder (they are extracted on drop)
- File ▸ Open Recent lists the last opened archives
- Presets in the "Add to Archive" dialog: four built-in ones and your own (passwords are never saved)
- Settings ▸ General ▸ "Use 7zMac for archives" makes 7zMac the default app for archive files
- The update window shows what is new (taken from this changelog)
- "Info" on a large folder no longer freezes the app: the window opens at once and fills in size
  and file counts when they are known
- Homebrew: `brew tap D3rManiac/7zmac https://github.com/D3rManiac/7zMac`, then `brew install --cask 7zmac`

## 1.0.1 – 2026-12-16

- Automatic updates with Sparkle: checks once a day (switch in Settings ▸ General) and via
  "Check for Updates…" in the 7zMac menu. Updates are verified with an EdDSA signature.
- Release downloads are now signed with a Developer ID and notarized by Apple (`scripts/release-signed.sh`);
  no more "Open Anyway" workaround on first start
- Extracted files get their original creation date when the archive stores one
  (e.g. ZIP and 7z archives made with 7-Zip or WinRAR on Windows); before, macOS showed the
  modification date as creation date
- "Eliminate duplication of root folder" works again with the default overwrite mode "Ask"
- Opening an archive from Finder shows only that archive's window, and only after the password
  was entered correctly – no extra window at the home folder; cancelling leaves no window behind

## 1.0.0 – 2026-12-09

First release.

- File manager window modelled after the 7-Zip File Manager for Windows
  (toolbar, address bar, sortable columns, status bar, favorites, back/forward/up)
- Browse archives like folders, including archives inside archives
- Add to Archive dialog: 7z, zip, tar, tar.gz, tar.xz, tar.bz2, gzip, bzip2, xz, wim;
  level, method, dictionary, word size, solid blocks, threads, volumes, update and path modes,
  AES-256 encryption with encrypted file names
- Extract dialog with path and overwrite modes and a "Confirm File Replace" dialog
- Edit 7z/zip/tar/wim archives: add (also via drag & drop), delete, rename, create folders,
  write back files edited in other apps
- Test, checksums (CRC/MD5/SHA/XXH64/BLAKE2sp), split/combine files, benchmark, properties
- Progress window with speed, remaining time, pause and cancel
- Finder Quick Actions / Services
- English and German user interface
- Bundles 7-Zip 26.06 (`7zz`)
