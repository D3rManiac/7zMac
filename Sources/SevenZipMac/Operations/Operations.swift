import AppKit
import SevenZipKit
import SwiftUI

extension Notification.Name {
    /// Posted (object: archive file URL) after an archive was modified.
    static let archiveDidChange = Notification.Name("7zMac.archiveDidChange")
}

/// Where a password comes from when 7-Zip asks for one.
@MainActor
final class PasswordBox {
    var value: String?
    let displayName: String
    private(set) var wasAsked = false
    private var answered = 0

    init(_ value: String?, displayName: String) {
        self.value = value
        self.displayName = displayName
    }

    /// Called for every prompt of 7zz.
    func answer() -> String? {
        answered += 1
        if let value, !value.isEmpty { return value }
        wasAsked = true
        let pw = askPassword(for: displayName)
        value = pw
        return pw
    }

    /// After a "wrong password" result: ask again.
    func askAgain() -> Bool {
        wasAsked = true
        guard let pw = askPassword(for: displayName, wrongBefore: true) else { return false }
        value = pw
        return true
    }
}

/// All the high-level jobs the GUI can start. Every job shows a progress window.
@MainActor
enum Ops {
    // MARK: - Generic runner

    /// Runs the given 7zz processes (all at once, e.g. a tar pipeline) with a progress window.
    static func run(title: String, subject: String, totalBytes: UInt64? = nil, parent: NSWindow?,
                    password: PasswordBox?, processes: [SevenZipProcess]) async -> SevenZipProcess.Result {
        let op = ArchiveOperation(title: title, subject: subject)
        op.totalBytes = totalBytes
        op.processes = processes

        for p in processes {
            p.onProgress = { [weak op] snap in op?.apply(snap) }
            p.onPasswordRequest = { password?.answer() }
        }

        var progressWindow: NSWindow?
        let showTask = Task { @MainActor in
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            progressWindow = PanelPresenter.present(title: title, parent: parent, asSheet: false) { _ in
                ProgressDialogView(operation: op)
            }
            if let parent, let w = progressWindow {
                let pf = parent.frame
                w.setFrameOrigin(NSPoint(x: pf.midX - w.frame.width / 2, y: pf.midY - w.frame.height / 2))
            }
        }

        // Start consumers (with stdin pipes) before producers.
        let ordered = processes.sorted { ($0.standardInputPipe != nil ? 0 : 1) < ($1.standardInputPipe != nil ? 0 : 1) }
        var results: [SevenZipProcess.Result] = []
        await withTaskGroup(of: SevenZipProcess.Result.self) { group in
            for p in ordered {
                group.addTask { await p.run() }
            }
            for await r in group { results.append(r) }
        }

        showTask.cancel()
        op.finish()
        if let progressWindow {
            progressWindow.orderOut(nil)
            progressWindow.close()
        }

        let worst = results.max { $0.exitCode < $1.exitCode } ?? SevenZipProcess.Result(exitCode: 0, output: [], errors: [], wasCancelled: false)
        return SevenZipProcess.Result(
            exitCode: worst.exitCode,
            output: results.flatMap(\.output),
            errors: results.flatMap(\.errors),
            wasCancelled: op.isCancelled || results.contains { $0.wasCancelled }
        )
    }

    /// Shows errors/warnings of a finished job. Returns true if it succeeded (warnings count as success).
    @discardableResult
    static func report(_ result: SevenZipProcess.Result, action: String, subject: String) -> Bool {
        if result.wasCancelled { return false }
        if result.exitCode == 0 { return true }
        let headline: String
        if result.looksLikeWrongPassword {
            headline = LF("%@: Wrong password?", subject)
        } else if result.exitCode == 1 {
            headline = LF("%@ finished with warnings: %@", action, subject)
        } else {
            headline = LF("%@ failed: %@", action, subject)
        }
        var lines = result.problemLines
        if lines.isEmpty { lines = [LF("7-Zip exit code %d", Int(result.exitCode))] }
        PanelPresenter.present(title: action, parent: nil, asSheet: false) { close in
            ProblemsView(headline: headline, lines: lines, close: close)
        }
        return result.exitCode == 1
    }

    static func process(_ args: [String], cwd: URL? = nil) -> SevenZipProcess? {
        guard let exe = SevenZip.requireExecutable() else { return nil }
        return SevenZipProcess(executable: exe, arguments: args, currentDirectory: cwd)
    }

    // MARK: - Listing

    struct Listed {
        var listing: ArchiveListing
        var password: String?
        var headersEncrypted: Bool
    }

    enum ListError: Error {
        case cancelled
        case notAnArchive(String)
    }

    static func list(_ url: URL, displayName: String, password: String?) async -> Result<Listed, ListError> {
        guard let exe = SevenZip.requireExecutable() else { return .failure(.cancelled) }
        let box = PasswordBox(password, displayName: displayName)
        var prompted = false
        for _ in 0..<5 {
            let p = SevenZipProcess(executable: exe, arguments: ["l", "-slt", "-sccUTF-8", "--", url.path])
            p.onPasswordRequest = {
                prompted = true
                return box.answer()
            }
            let result = await p.run()
            if result.wasCancelled { return .failure(.cancelled) }
            if result.looksLikeWrongPassword {
                if box.askAgain() { continue }
                return .failure(.cancelled)
            }
            let listing = ArchiveListingParser.parse(result.outputText)
            if result.exitCode >= 2 || (listing.type == nil && listing.entries.isEmpty) {
                let msg = result.problemLines.joined(separator: "\n")
                return .failure(.notAnArchive(msg.isEmpty ? L("Can not open the file as archive") : msg))
            }
            return .success(Listed(listing: listing, password: box.value, headersEncrypted: prompted))
        }
        return .failure(.cancelled)
    }

    // MARK: - Compress

    static func compress(_ sources: [URL], options: CompressionOptions, parent: NSWindow?) async -> Bool {
        guard let exe = SevenZip.requireExecutable(), !sources.isEmpty else { return false }
        let archive = options.archiveURL
        let total = await totalSize(of: sources)
        let box = PasswordBox(options.password.isEmpty ? nil : options.password, displayName: archive.lastPathComponent)

        // Use names relative to the common folder so the archive contains "Folder/…" not "/Users/…".
        let parents = Set(sources.map { $0.deletingLastPathComponent().standardizedFileURL.path })
        let cwd: URL? = (parents.count == 1 && options.pathMode == .relative) ? sources[0].deletingLastPathComponent() : nil
        let names = sources.map { cwd == nil ? $0.path : $0.lastPathComponent }

        try? FileManager.default.createDirectory(at: archive.deletingLastPathComponent(), withIntermediateDirectories: true)

        var processes: [SevenZipProcess] = []
        if options.format.isTarPipeline {
            // Single-stream formats cannot be updated – start fresh.
            try? FileManager.default.removeItem(at: archive)
            let pipe = Pipe()
            // switches(forInnerTar:) already contains -ttar.
            let tarArgs = ["a", "-so", "-an"] + options.switches(forInnerTar: true)
                + ["-bsp2", "-bb0", "-sccUTF-8", "-y", "--"] + names
            let tar = SevenZipProcess(executable: exe, arguments: tarArgs, currentDirectory: cwd)
            tar.standardOutputPipe = pipe
            let innerName = archive.archiveBaseName + ".tar"
            let packArgs = ["a", archive.path, "-si" + innerName] + options.switches()
                + ["-bsp0", "-bb0", "-sccUTF-8", "-y"]
            let pack = SevenZipProcess(executable: exe, arguments: packArgs)
            pack.standardInputPipe = pipe
            processes = [pack, tar]
        } else {
            if options.format.isSingleFileOnly { try? FileManager.default.removeItem(at: archive) }
            let args = options.commandAndUpdateSwitches + [archive.path] + options.switches()
                + SevenZipArgs.common + ["--"] + names
            processes = [SevenZipProcess(executable: exe, arguments: args, currentDirectory: cwd)]
        }

        let result = await run(title: L("Compressing"), subject: archive.lastPathComponent, totalBytes: total,
                               parent: parent, password: box, processes: processes)
        if result.wasCancelled || result.exitCode >= 2, options.format.isTarPipeline || options.format.isSingleFileOnly {
            try? FileManager.default.removeItem(at: archive)
        }
        NotificationCenter.default.post(name: .archiveDidChange, object: archive)
        return report(result, action: L("Compressing"), subject: archive.lastPathComponent)
    }

    // MARK: - Extract

    /// Extracts an archive (or some items of it).
    /// - Parameters:
    ///   - items: archive paths to extract; empty = everything.
    ///   - stripPrefix: archive folder whose contents should land directly in the destination
    ///     (used when extracting from inside a sub folder of an archive).
    /// - Returns: the password that worked (to cache it), or nil on failure.
    @discardableResult
    static func extract(_ archive: URL, displayName: String? = nil, options: ExtractionOptions, items: [String] = [],
                        stripPrefix: String = "", knownPassword: String? = nil, totalBytes: UInt64? = nil,
                        parent: NSWindow?, reveal: Bool = false, quiet: Bool = false) async -> (ok: Bool, password: String?) {
        guard let exe = SevenZip.requireExecutable() else { return (false, nil) }
        let name = displayName ?? archive.lastPathComponent
        let fm = FileManager.default
        let finalDest = options.destination
        do {
            try fm.createDirectory(at: finalDest, withIntermediateDirectories: true)
        } catch {
            showError(L("Can not create folder"), error.localizedDescription)
            return (false, nil)
        }

        // 7zz extracts into a hidden folder inside the destination first. There the files get their
        // creation dates, and are then moved into place (same volume, so this is only a rename) –
        // asking before replacing files, stripping folders, removing a duplicate root folder.
        // Only absolute paths (-spf) are written by 7zz directly.
        let useStaging = options.pathMode != .absolute
        var opts = options
        var staging: URL?
        if useStaging {
            let s = finalDest.appendingPathComponent(".7zMac-extract-\(UUID().uuidString.prefix(8))", isDirectory: true)
            try? fm.createDirectory(at: s, withIntermediateDirectories: true)
            staging = s
            opts.destination = s
            opts.overwrite = .overwrite
            // -spe compares with the name of the output folder – that would be the hidden folder.
            opts.eliminateRootDuplication = false
        }
        defer { if let staging { try? fm.removeItem(at: staging) } }

        let box = PasswordBox(knownPassword ?? (options.password.isEmpty ? nil : options.password), displayName: name)
        var result: SevenZipProcess.Result
        while true {
            let p = SevenZipProcess(executable: exe, arguments: opts.arguments(archive: archive, items: items))
            result = await run(title: L("Extracting"), subject: name, totalBytes: totalBytes, parent: parent,
                               password: box, processes: [p])
            if !result.wasCancelled, result.looksLikeWrongPassword, box.askAgain() {
                if let staging { try? fm.removeItem(at: staging); try? fm.createDirectory(at: staging, withIntermediateDirectories: true) }
                continue
            }
            break
        }

        if result.wasCancelled { return (false, nil) }

        if let staging {
            await applyCreationDates(archive, password: box.value, items: items, pathMode: opts.pathMode, in: staging)
            var source = staging
            if !stripPrefix.isEmpty && opts.pathMode == .full {
                source = staging.appendingPathComponent(stripPrefix, isDirectory: true)
            }
            if options.eliminateRootDuplication && stripPrefix.isEmpty && opts.pathMode == .full {
                source = withoutDuplicateRoot(source, destinationName: finalDest.lastPathComponent)
            }
            var state = MergeState(policy: options.overwrite)
            _ = merge(from: source, into: finalDest, state: &state)
        }

        let ok = quiet ? result.exitCode <= 1 : report(result, action: L("Extracting"), subject: name)
        if ok && (reveal || AppSettings.shared.revealAfterExtract) {
            NSWorkspace.shared.open(finalDest)
        }
        return (ok, box.value)
    }

    /// Like 7-Zip's -spe: if everything is inside one folder named like the destination folder
    /// ("Photos.zip" → "Photos/Photos/…"), take the contents of that folder.
    private static func withoutDuplicateRoot(_ source: URL, destinationName: String) -> URL {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              items.count == 1, let only = items.first,
              only.lastPathComponent.precomposedStringWithCanonicalMapping == destinationName.precomposedStringWithCanonicalMapping,
              let v = try? only.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey]),
              v.isDirectory == true, v.isSymbolicLink != true else { return source }
        return only
    }

    /// 7zz restores the modification date but not the creation date on macOS (files end up with
    /// creation = modification). Archives from Windows often store the real creation date
    /// ("Created", e.g. NTFS times in ZIP, 7z with -mtc, RAR) – set it on the extracted files.
    private static func applyCreationDates(_ archive: URL, password: String?, items: [String],
                                           pathMode: ExtractPathMode, in folder: URL) async {
        guard let exe = SevenZip.executable else { return }
        let p = SevenZipProcess(executable: exe, arguments: ["l", "-slt", "-slmu", "-sccUTF-8", "--", archive.path])
        p.onPasswordRequest = { password }
        let result = await p.run()
        guard !result.wasCancelled, result.exitCode <= 1 else { return }
        let listing = ArchiveListingParser.parse(result.outputText)
        let wanted = items.map { ArchiveTree.normalize($0) }
        var dates: [String: Date] = [:]   // relative path in `folder` → creation date
        for entry in listing.entries {
            guard let created = entry.created else { continue }
            let path = ArchiveTree.normalize(entry.path)
            if !wanted.isEmpty && !wanted.contains(where: { path == $0 || path.hasPrefix($0 + "/") }) { continue }
            switch pathMode {
            case .full: dates[path] = created
            case .none: if !entry.isFolder { dates[(path as NSString).lastPathComponent] = created }
            case .absolute: return
            }
        }
        guard !dates.isEmpty else { return }
        for (relative, date) in dates {
            var url = folder.appendingPathComponent(relative)
            var values = URLResourceValues()
            values.creationDate = date
            try? url.setResourceValues(values)
        }
    }

    struct MergeState {
        var policy: OverwriteMode
        var cancelled = false
    }

    /// Moves everything from `source` into `destination`, resolving name conflicts.
    static func merge(from source: URL, into destination: URL, state: inout MergeState) -> Bool {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: source, includingPropertiesForKeys: [.isDirectoryKey, .isSymbolicLinkKey]) else {
            return true
        }
        try? fm.createDirectory(at: destination, withIntermediateDirectories: true)
        for item in items {
            if state.cancelled { return false }
            let target = destination.appendingPathComponent(item.lastPathComponent)
            var isDir: ObjCBool = false
            let exists = fm.fileExists(atPath: target.path, isDirectory: &isDir)
            if !exists && (try? target.checkResourceIsReachable()) != true {
                try? fm.moveItem(at: item, to: target)
                continue
            }
            let itemIsDir = (try? item.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            let itemIsLink = (try? item.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) ?? false
            if isDir.boolValue && itemIsDir && !itemIsLink {
                if !merge(from: item, into: target, state: &state) { return false }
                continue
            }
            var decision = state.policy
            if decision == .ask {
                let (choice, applyAll) = askReplace(existing: target, new: item)
                switch choice {
                case nil:
                    state.cancelled = true
                    return false
                case let c?:
                    decision = c
                    if applyAll { state.policy = c }
                }
            }
            switch decision {
            case .overwrite, .ask:
                try? fm.removeItem(at: target)
                try? fm.moveItem(at: item, to: target)
            case .skip:
                break
            case .renameNew:
                try? fm.moveItem(at: item, to: uniqueURL(target))
            case .renameExisting:
                try? fm.moveItem(at: target, to: uniqueURL(target))
                try? fm.moveItem(at: item, to: target)
            }
        }
        return true
    }

    /// "Confirm File Replace" dialog. Returns nil for Cancel.
    static func askReplace(existing: URL, new: URL) -> (OverwriteMode?, Bool) {
        func describe(_ url: URL) -> String {
            let v = try? url.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey])
            let size = v?.fileSize.map { Fmt.bytes(UInt64($0)) + " " + L("bytes") } ?? ""
            return "\(size)\n\(L("modified on")) \(Fmt.date(v?.contentModificationDate))"
        }
        let alert = NSAlert()
        alert.messageText = L("Confirm File Replace")
        alert.informativeText = LF("The destination folder already contains \"%@\".", existing.lastPathComponent)
            + "\n\n" + L("Would you like to replace the existing file") + "\n" + describe(existing)
            + "\n\n" + L("with this one?") + "\n" + describe(new)
        alert.addButton(withTitle: L("Replace"))
        alert.addButton(withTitle: L("Skip"))
        alert.addButton(withTitle: L("Keep Both"))
        alert.addButton(withTitle: L("Cancel"))
        alert.showsSuppressionButton = true
        alert.suppressionButton?.title = L("Apply to all remaining conflicts")
        let response = alert.runModal()
        let all = alert.suppressionButton?.state == .on
        switch response {
        case .alertFirstButtonReturn: return (.overwrite, all)
        case .alertSecondButtonReturn: return (.skip, all)
        case .alertThirdButtonReturn: return (.renameNew, all)
        default: return (nil, false)
        }
    }

    /// Extracts items to a fresh temporary folder (for opening, hashing, nested archives).
    static func extractToTemporary(_ archive: URL, displayName: String, items: [String], password: String?,
                                   parent: NSWindow?) async -> (folder: URL, password: String?)? {
        guard let tmp = makeTemporaryDirectory("open") else { return nil }
        var opts = ExtractionOptions(destination: tmp)
        opts.overwrite = .overwrite
        let (ok, pw) = await extract(archive, displayName: displayName, options: opts, items: items,
                                     knownPassword: password, parent: parent, quiet: true)
        guard ok else {
            try? FileManager.default.removeItem(at: tmp)
            return nil
        }
        return (tmp, pw)
    }

    // MARK: - Test

    static func test(_ archive: URL, displayName: String? = nil, items: [String] = [], knownPassword: String? = nil,
                     parent: NSWindow?) async -> String? {
        guard let exe = SevenZip.requireExecutable() else { return nil }
        let name = displayName ?? archive.lastPathComponent
        let box = PasswordBox(knownPassword, displayName: name)
        var result: SevenZipProcess.Result
        while true {
            var args = ["t", archive.path] + SevenZipArgs.common
            if !items.isEmpty { args += ["-spd", "--"] + items }
            let p = SevenZipProcess(executable: exe, arguments: args)
            result = await run(title: L("Testing"), subject: name, parent: parent, password: box, processes: [p])
            if !result.wasCancelled, result.looksLikeWrongPassword, box.askAgain() { continue }
            break
        }
        if result.wasCancelled { return box.value }
        if result.exitCode == 0 {
            let summary = result.output.filter { line in
                ["Folders:", "Files:", "Size:", "Compressed:"].contains { line.hasPrefix($0) }
            }
            let alert = NSAlert()
            alert.messageText = L("There are no errors")
            alert.informativeText = name + "\n\n" + summary.joined(separator: "\n")
            alert.addButton(withTitle: L("OK"))
            alert.runModal()
        } else {
            report(result, action: L("Testing"), subject: name)
        }
        return box.value
    }

    // MARK: - Modify archives

    /// Switches needed to keep an encrypted archive encrypted while updating it.
    static func encryptionSwitches(for session: ArchiveSession) -> [String] {
        guard session.password != nil else { return [] }
        var s: [String] = []
        if session.headersEncrypted || session.listing.hasEncryptedEntries { s.append("-p") }
        if session.headersEncrypted { s.append("-mhe=on") }
        if session.listing.type == "zip",
           session.listing.entries.contains(where: { $0.method?.contains("AES") ?? false }) {
            s.append("-mem=AES256")
        }
        return s
    }

    static func modify(_ session: ArchiveSession, title: String, args: [String], cwd: URL? = nil,
                       totalBytes: UInt64? = nil, parent: NSWindow?) async -> Bool {
        guard let p = process(args, cwd: cwd) else { return false }
        let box = PasswordBox(session.password, displayName: session.displayName)
        let result = await run(title: title, subject: session.displayName, totalBytes: totalBytes, parent: parent,
                               password: box, processes: [p])
        NotificationCenter.default.post(name: .archiveDidChange, object: session.fileURL)
        return report(result, action: title, subject: session.displayName)
    }

    static func delete(_ paths: [String], in session: ArchiveSession, parent: NSWindow?) async -> Bool {
        let args = ["d", session.fileURL.path] + encryptionSwitches(for: session) + SevenZipArgs.common
            + ["-spd", "--"] + paths
        return await modify(session, title: L("Deleting"), args: args, parent: parent)
    }

    static func rename(_ path: String, to newPath: String, in session: ArchiveSession, parent: NSWindow?) async -> Bool {
        let args = ["rn", session.fileURL.path] + encryptionSwitches(for: session) + SevenZipArgs.common
            + ["-spd", "--", path, newPath]
        return await modify(session, title: L("Renaming"), args: args, parent: parent)
    }

    /// Adds files from disk into `folder` (archive path, "" = root) of an archive.
    static func add(_ sources: [URL], to folder: String, in session: ArchiveSession, parent: NSWindow?) async -> Bool {
        let base = ["a", session.fileURL.path] + encryptionSwitches(for: session) + SevenZipArgs.common
        let total = await totalSize(of: sources)
        let parts = ArchiveTree.components(of: folder)
        if parts.isEmpty {
            let parents = Set(sources.map { $0.deletingLastPathComponent().path })
            let cwd = parents.count == 1 ? sources[0].deletingLastPathComponent() : nil
            let names = sources.map { cwd == nil ? $0.path : $0.lastPathComponent }
            return await modify(session, title: L("Adding"), args: base + ["--"] + names, cwd: cwd,
                                totalBytes: total, parent: parent)
        }
        // Build "folder/sub/<symlinks to sources>" in a temp dir; 7zz follows the links.
        guard let stage = makeTemporaryDirectory("add") else { return false }
        defer { try? FileManager.default.removeItem(at: stage) }
        let target = parts.reduce(stage) { $0.appendingPathComponent($1, isDirectory: true) }
        do {
            try FileManager.default.createDirectory(at: target, withIntermediateDirectories: true)
            for src in sources {
                try FileManager.default.createSymbolicLink(at: target.appendingPathComponent(src.lastPathComponent),
                                                           withDestinationURL: src)
            }
        } catch {
            showError(L("Adding"), error.localizedDescription)
            return false
        }
        return await modify(session, title: L("Adding"), args: base + ["--", parts[0]], cwd: stage,
                            totalBytes: total, parent: parent)
    }

    static func createFolder(named name: String, in folder: String, session: ArchiveSession, parent: NSWindow?) async -> Bool {
        guard let stage = makeTemporaryDirectory("mkdir") else { return false }
        defer { try? FileManager.default.removeItem(at: stage) }
        let parts = ArchiveTree.components(of: folder) + [name]
        let dir = parts.reduce(stage) { $0.appendingPathComponent($1, isDirectory: true) }
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let args = ["a", session.fileURL.path] + encryptionSwitches(for: session) + SevenZipArgs.common + ["--", parts[0]]
        return await modify(session, title: L("Create Folder"), args: args, cwd: stage, parent: parent)
    }

    // MARK: - Hash

    enum HashAlgorithm: String, CaseIterable, Identifiable {
        case crc32 = "CRC32", crc64 = "CRC64", md5 = "MD5", sha1 = "SHA1", sha256 = "SHA256", sha512 = "SHA512"
        case sha3_256 = "SHA3-256", xxh64 = "XXH64", blake2sp = "BLAKE2sp"
        var id: String { rawValue }
        var displayName: String {
            switch self {
            case .crc32: return "CRC-32"
            case .crc64: return "CRC-64"
            case .sha1: return "SHA-1"
            case .sha256: return "SHA-256"
            case .sha512: return "SHA-512"
            default: return rawValue
            }
        }
    }

    struct HashLine: Identifiable, Hashable {
        let id = UUID()
        let name: String
        let size: String
        let hash: String
    }

    static func hash(_ files: [URL], algorithm: HashAlgorithm, displayNames: Bool = true, parent: NSWindow?) async {
        guard !files.isEmpty else { return }
        let parents = Set(files.map { $0.deletingLastPathComponent().path })
        let cwd = parents.count == 1 ? files[0].deletingLastPathComponent() : nil
        let names = files.map { cwd == nil ? $0.path : $0.lastPathComponent }
        guard let p = process(["h", "-scrc" + algorithm.rawValue] + SevenZipArgs.common + ["--"] + names, cwd: cwd) else { return }
        let total = await totalSize(of: files)
        let result = await run(title: L("Checksum calculation"), subject: names.joined(separator: ", "),
                               totalBytes: total, parent: parent, password: nil, processes: [p])
        guard !result.wasCancelled else { return }
        guard result.exitCode <= 1 else {
            report(result, action: L("Checksum calculation"), subject: algorithm.displayName)
            return
        }
        let parsed = parseHashOutput(result.output)
        InfoWindow.show(title: algorithm.displayName, width: 640, height: 360) {
            HashResultView(algorithm: algorithm.displayName, lines: parsed.lines, summary: parsed.summary)
        }
    }

    static func parseHashOutput(_ lines: [String]) -> (lines: [HashLine], summary: [String]) {
        var result: [HashLine] = []
        var summary: [String] = []
        var inTable = false
        var dashes = 0
        let rowRegex = try! NSRegularExpression(pattern: #"^([0-9A-Fa-f]+)\s+(\d*)\s\s(.+)$"#)
        for line in lines {
            if line.hasPrefix("----") { dashes += 1; inTable = dashes == 1; continue }
            if inTable {
                let ns = line as NSString
                if let m = rowRegex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) {
                    result.append(HashLine(name: ns.substring(with: m.range(at: 3)),
                                           size: ns.substring(with: m.range(at: 2)),
                                           hash: ns.substring(with: m.range(at: 1))))
                }
            } else if dashes >= 2 {
                let t = line.trimmingCharacters(in: .whitespaces)
                if !t.isEmpty && t != "Everything is Ok" { summary.append(t) }
            }
        }
        return (result, summary)
    }

    // MARK: - Helpers

    static func totalSize(of urls: [URL]) async -> UInt64 {
        await Task.detached(priority: .utility) {
            var total: UInt64 = 0
            let fm = FileManager.default
            for url in urls {
                var isDir: ObjCBool = false
                guard fm.fileExists(atPath: url.path, isDirectory: &isDir) else { continue }
                if isDir.boolValue {
                    let e = fm.enumerator(at: url, includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
                    while let f = e?.nextObject() as? URL {
                        let v = try? f.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                        if v?.isRegularFile == true { total += UInt64(v?.fileSize ?? 0) }
                    }
                } else {
                    total += UInt64((try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0)
                }
            }
            return total
        }.value
    }
}

struct HashResultView: View {
    let algorithm: String
    let lines: [Ops.HashLine]
    let summary: [String]

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Table(lines) {
                TableColumn(L("Name"), value: \.name)
                TableColumn(L("Size"), value: \.size).width(min: 60, ideal: 90)
                TableColumn(algorithm) { line in
                    Text(line.hash).font(.system(.body, design: .monospaced)).textSelection(.enabled)
                }.width(min: 120, ideal: 300)
            }
            if !summary.isEmpty {
                Text(summary.joined(separator: "\n"))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
            }
            HStack {
                Spacer()
                Button(L("Copy")) {
                    let text = lines.map { "\($0.hash)  \($0.name)" }.joined(separator: "\n")
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(text, forType: .string)
                }
            }
        }
        .padding(16)
    }
}
