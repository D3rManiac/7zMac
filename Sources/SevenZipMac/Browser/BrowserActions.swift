import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

/// The toolbar / menu commands of the file manager (Add, Extract, Test, Copy, Move, Delete, Info, …).
extension BrowserModel {
    // MARK: Add

    func addAction() {
        if let session = currentSession {
            guard !session.isReadOnly else { return readOnlyBeep() }
            let panel = NSOpenPanel()
            panel.canChooseFiles = true
            panel.canChooseDirectories = true
            panel.allowsMultipleSelection = true
            panel.prompt = L("Add")
            panel.message = LF("Add files to \"%@\"", session.displayName)
            guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
            addFiles(panel.urls)
        } else {
            let urls = selectedItems.compactMap(\.url)
            guard !urls.isEmpty else {
                showError(L("Add to Archive"), L("Select one or more files or folders first."), window: window)
                return
            }
            AddToArchiveDialog.present(sources: urls, parent: window)
        }
    }

    /// Adds files to the open archive (toolbar "Add" inside an archive, or drag & drop).
    func addFiles(_ urls: [URL]) {
        guard let session = currentSession, !session.isReadOnly else { return readOnlyBeep() }
        let folder = currentArchiveFolder
        Task {
            await Ops.add(urls, to: folder, in: session, parent: window)
        }
    }

    /// Files dropped onto the list.
    func handleDrop(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        if isInArchive {
            let names = urls.map(\.lastPathComponent).joined(separator: ", ")
            guard confirm(L("Add to Archive"), LF("Add %@ to \"%@\"?", names, currentSession?.displayName ?? ""),
                          ok: L("Add")) else { return }
            addFiles(urls)
        } else if let folder = currentFolderURL {
            copyOrMove(urls, to: folder, move: false)
        }
    }

    // MARK: Extract

    func extractAction() {
        if let session = currentSession {
            let selected = selectedItems
            let items = selected.map(\.id)
            let base = session.parent == nil
                ? session.fileURL.deletingLastPathComponent()
                : FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Downloads")
            let suggestion = base.appendingPathComponent(session.fileURL.archiveBaseName)
            let total: UInt64 = selected.isEmpty ? session.tree.root.totalSize : selected.reduce(0) { $0 + ($1.size ?? 0) }
            ExtractDialog.present(
                archives: [session.fileURL], suggestedDestination: suggestion, multiple: false,
                knownPassword: session.password, parent: window
            ) { [weak self] options, _ in
                guard let self else { return }
                Task {
                    let (_, pw) = await Ops.extract(session.fileURL, displayName: session.displayName, options: options,
                                                    items: items, stripPrefix: self.currentArchiveFolder,
                                                    knownPassword: session.password ?? (options.password.isEmpty ? nil : options.password),
                                                    totalBytes: total, parent: self.window)
                    if let pw { session.password = pw }
                }
            }
        } else {
            let archives = selectedItems.filter { !$0.isFolder }.compactMap(\.url)
            guard !archives.isEmpty else {
                showError(L("Extract"), L("Select one or more archives first."), window: window)
                return
            }
            ExtractDialog.presentForFiles(archives, parent: window)
        }
    }

    // MARK: Test

    func testAction() {
        if let session = currentSession {
            let items = selectedItems.map(\.id)
            Task {
                if let pw = await Ops.test(session.fileURL, displayName: session.displayName, items: items,
                                           knownPassword: session.password, parent: window) {
                    session.password = pw
                }
            }
        } else {
            let archives = selectedItems.filter { !$0.isFolder }.compactMap(\.url)
            guard !archives.isEmpty else {
                showError(L("Test"), L("Select one or more archives first."), window: window)
                return
            }
            Task {
                for a in archives { _ = await Ops.test(a, parent: window) }
            }
        }
    }

    // MARK: Copy / Move

    func copyAction(move: Bool) {
        let selected = selectedItems
        guard !selected.isEmpty else { return NSSound.beep() }
        if move && isReadOnly { return readOnlyBeep() }
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = move ? L("Move") : L("Copy")
        panel.message = move ? LF("Move %d item(s) to:", selected.count) : LF("Copy %d item(s) to:", selected.count)
        panel.directoryURL = currentFolderURL ?? currentSession?.fileURL.deletingLastPathComponent()
        guard panel.runModal() == .OK, let dest = panel.url else { return }

        if let session = currentSession {
            // Copying out of an archive = extracting the selected items there.
            var options = ExtractionOptions(destination: dest)
            options.overwrite = AppSettings.shared.defaultOverwrite
            let folder = currentArchiveFolder
            let paths = selected.map(\.id)
            Task {
                let (ok, pw) = await Ops.extract(session.fileURL, displayName: session.displayName, options: options,
                                                 items: paths, stripPrefix: folder, knownPassword: session.password,
                                                 parent: window)
                if let pw { session.password = pw }
                if ok && move { _ = await Ops.delete(paths, in: session, parent: window) }
            }
        } else {
            copyOrMove(selected.compactMap(\.url), to: dest, move: move)
        }
    }

    func copyOrMove(_ urls: [URL], to dest: URL, move: Bool) {
        let fm = FileManager.default
        var state = Ops.MergeState(policy: .ask)
        for src in urls {
            if state.cancelled { break }
            var target = dest.appendingPathComponent(src.lastPathComponent)
            if src.standardizedFileURL == target.standardizedFileURL {
                if move { continue }
                target = uniqueURL(target)
            }
            if fm.fileExists(atPath: target.path) {
                var decision = state.policy
                if decision == .ask {
                    let (choice, all) = Ops.askReplace(existing: target, new: src)
                    guard let choice else { state.cancelled = true; break }
                    decision = choice
                    if all { state.policy = choice }
                }
                switch decision {
                case .skip: continue
                case .renameNew: target = uniqueURL(target)
                case .renameExisting: try? fm.moveItem(at: target, to: uniqueURL(target))
                case .overwrite, .ask: try? fm.trashItem(at: target, resultingItemURL: nil)
                }
            }
            do {
                if move { try fm.moveItem(at: src, to: target) } else { try fm.copyItem(at: src, to: target) }
            } catch {
                showError(move ? L("Move") : L("Copy"), error.localizedDescription, window: window)
                break
            }
        }
        refreshKeepingSelection()
    }

    // MARK: Delete

    func deleteAction() {
        let selected = selectedItems
        guard !selected.isEmpty else { return NSSound.beep() }
        let what = selected.count == 1 ? "\"\(selected[0].name)\"" : LF("these %d items", selected.count)
        if let session = currentSession {
            guard !session.isReadOnly else { return readOnlyBeep() }
            guard confirm(L("Confirm Deleting"),
                          LF("Are you sure you want to delete %@ from the archive? This can not be undone.", what),
                          ok: L("Delete"), destructive: true) else { return }
            Task { _ = await Ops.delete(selected.map(\.id), in: session, parent: window) }
        } else {
            if AppSettings.shared.confirmDelete {
                guard confirm(L("Confirm Deleting"), LF("Move %@ to the Trash?", what),
                              ok: L("Move to Trash"), destructive: true) else { return }
            }
            for url in selected.compactMap(\.url) {
                do { try FileManager.default.trashItem(at: url, resultingItemURL: nil) } catch {
                    showError(L("Delete"), error.localizedDescription, window: window)
                    break
                }
            }
            refresh()
        }
    }

    // MARK: Rename / New folder

    func renameAction() {
        guard selectedItems.count == 1, let item = selectedItems.first else { return NSSound.beep() }
        guard let newName = askText(L("Rename"), defaultValue: item.name, ok: L("Rename")),
              newName != item.name else { return }
        guard !newName.contains("/") else {
            return showError(L("Rename"), L("The name must not contain \"/\"."), window: window)
        }
        if let session = currentSession {
            guard !session.isReadOnly else { return readOnlyBeep() }
            let parent = (item.id as NSString).deletingLastPathComponent
            let newPath = parent.isEmpty ? newName : parent + "/" + newName
            Task {
                if await Ops.rename(item.id, to: newPath, in: session, parent: window) {
                    selection = [newPath]
                }
            }
        } else if let url = item.url {
            let target = url.deletingLastPathComponent().appendingPathComponent(newName)
            do {
                try FileManager.default.moveItem(at: url, to: target)
                refresh(select: target.path)
            } catch {
                showError(L("Rename"), error.localizedDescription, window: window)
            }
        }
    }

    func newFolderAction() {
        guard let name = askText(L("Create Folder"), message: L("Folder name:"), defaultValue: L("New Folder"),
                                 ok: L("Create")) else { return }
        if let session = currentSession {
            guard !session.isReadOnly else { return readOnlyBeep() }
            let folder = currentArchiveFolder
            Task {
                _ = await Ops.createFolder(named: name, in: folder, session: session, parent: window)
                selection = [ArchiveTree.normalize(folder + "/" + name)]
            }
        } else if let dir = currentFolderURL {
            let url = dir.appendingPathComponent(name)
            do {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
                refresh(select: url.path)
            } catch {
                showError(L("Create Folder"), error.localizedDescription, window: window)
            }
        }
    }

    func newFileAction() {
        guard let dir = currentFolderURL else { return NSSound.beep() }
        guard let name = askText(L("Create File"), message: L("File name:"), defaultValue: L("New File.txt"),
                                 ok: L("Create")) else { return }
        let url = dir.appendingPathComponent(name)
        if FileManager.default.createFile(atPath: url.path, contents: Data()) {
            refresh(select: url.path)
        } else {
            showError(L("Create File"), LF("Could not create \"%@\".", name), window: window)
        }
    }

    // MARK: Info / Properties

    func infoAction() {
        if let session = currentSession {
            PropertiesWindow.showArchive(session: session, selected: selectedItems)
        } else {
            let urls = selectedItems.compactMap(\.url)
            PropertiesWindow.showFiles(urls.isEmpty ? [currentFolderURL].compactMap { $0 } : urls)
        }
    }

    // MARK: Checksums

    func hashAction(_ algorithm: Ops.HashAlgorithm) {
        let selected = selectedItems
        guard !selected.isEmpty else { return NSSound.beep() }
        if let session = currentSession {
            Task {
                guard let (tmp, pw) = await Ops.extractToTemporary(session.fileURL, displayName: session.displayName,
                                                                    items: selected.map(\.id), password: session.password,
                                                                    parent: window) else { return }
                if let pw { session.password = pw }
                let files = selected.map { tmp.appendingPathComponent($0.id) }
                await Ops.hash(files, algorithm: algorithm, parent: window)
                try? FileManager.default.removeItem(at: tmp)
            }
        } else {
            Task { await Ops.hash(selected.compactMap(\.url), algorithm: algorithm, parent: window) }
        }
    }

    // MARK: Quick compress / extract (context menu)

    func quickCompress(_ format: ArchiveFormat) {
        let urls = selectedItems.compactMap(\.url)
        guard !urls.isEmpty, let dir = currentFolderURL else { return NSSound.beep() }
        let base = urls.count == 1 ? urls[0].deletingPathExtension().lastPathComponent : dir.lastPathComponent
        var options = CompressionOptions(archiveURL: uniqueURL(dir.appendingPathComponent(base + "." + format.fileExtension)))
        options.format = format
        options.level = AppSettings.shared.defaultLevel
        options.excludeMacMetadata = AppSettings.shared.excludeMacMetadata
        Task {
            if await Ops.compress(urls, options: options, parent: window) {
                refresh(select: options.archiveURL.path)
            }
        }
    }

    func quickExtract(toSubfolder: Bool) {
        let archives = selectedItems.filter { !$0.isFolder }.compactMap(\.url)
        guard !archives.isEmpty else { return NSSound.beep() }
        Task {
            for a in archives {
                let dest = toSubfolder ? a.deletingLastPathComponent().appendingPathComponent(a.archiveBaseName)
                                       : a.deletingLastPathComponent()
                var options = ExtractionOptions(destination: dest)
                options.overwrite = AppSettings.shared.defaultOverwrite
                await Ops.extract(a, options: options, parent: window)
            }
        }
    }

    func revealInFinder() {
        if let session = currentSession {
            var root = session
            while let p = root.parent?.session { root = p }
            NSWorkspace.shared.activateFileViewerSelecting([root.fileURL])
        } else {
            let urls = selectedItems.compactMap(\.url)
            NSWorkspace.shared.activateFileViewerSelecting(urls.isEmpty ? [currentFolderURL].compactMap { $0 } : urls)
        }
    }

    func copyPathAction() {
        let paths = selectedItems.map { $0.url?.path ?? (displayPath + "/" + ($0.archivePath ?? $0.name)) }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(paths.isEmpty ? displayPath : paths.joined(separator: "\n"), forType: .string)
    }

    // MARK: Selection helpers (Edit menu)

    func selectAll() { selection = Set(items.map(\.id)) }
    func deselectAll() { selection = [] }
    func invertSelection() { selection = Set(items.map(\.id)).subtracting(selection) }

    func selectByMask(select: Bool) {
        guard let mask = askText(select ? L("Select") : L("Deselect"), message: L("Mask (e.g. *.jpg):"),
                                 defaultValue: "*", ok: L("OK")) else { return }
        let matching = items.filter { fnmatch(mask, $0.name, FNM_CASEFOLD) == 0 }.map(\.id)
        if select { selection.formUnion(matching) } else { selection.subtract(matching) }
    }

    // MARK: Split / Combine

    func splitAction() {
        guard let url = selectedItems.first(where: { !$0.isFolder })?.url else { return NSSound.beep() }
        SplitCombine.split(url, parent: window) { [weak self] in self?.refreshKeepingSelection() }
    }

    func combineAction() {
        guard let url = selectedItems.first(where: { !$0.isFolder })?.url else { return NSSound.beep() }
        SplitCombine.combine(url, parent: window) { [weak self] in self?.refreshKeepingSelection() }
    }

    // MARK: Favorites

    func addCurrentToFavorites() {
        guard let dir = currentFolderURL else { return NSSound.beep() }
        var favs = AppSettings.shared.favorites
        if !favs.contains(dir.path) { favs.append(dir.path) }
        AppSettings.shared.favorites = favs
    }

    private func readOnlyBeep() {
        showError(L("This archive is read-only"),
                  L("7-Zip can not update this archive. Only 7z, zip, tar and wim archives (not inside other archives and not split into volumes) can be modified."),
                  window: window)
    }
}
