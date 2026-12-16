import AppKit
import Combine
import SevenZipKit
import SwiftUI

/// An archive that is currently opened in a browser window.
@MainActor
final class ArchiveSession {
    /// The archive file on disk (a temporary copy for archives inside archives).
    let fileURL: URL
    /// Path shown in the address bar, e.g. `/Users/me/a.zip` or `/Users/me/a.zip/inner.7z`.
    let displayPath: String
    /// For nested archives: the outer archive and the folder the nested archive lives in.
    let parent: (session: ArchiveSession, folder: String)?
    var password: String?
    var headersEncrypted: Bool
    private(set) var listing: ArchiveListing
    private(set) var tree: ArchiveTree
    /// Temp folder to delete when the nested archive is closed.
    let temporaryFolder: URL?

    init(fileURL: URL, displayPath: String, parent: (ArchiveSession, String)?, listed: Ops.Listed, temporaryFolder: URL?) {
        self.fileURL = fileURL
        self.displayPath = displayPath
        self.parent = parent
        self.password = listed.password
        self.headersEncrypted = listed.headersEncrypted
        self.listing = listed.listing
        self.tree = ArchiveTree(entries: listed.listing.entries,
                                fallbackName: fileURL.deletingPathExtension().lastPathComponent)
        self.temporaryFolder = temporaryFolder
    }

    var displayName: String { (displayPath as NSString).lastPathComponent }

    /// Archives inside archives and formats 7-Zip cannot update are read-only.
    var isReadOnly: Bool {
        if parent != nil { return true }
        guard let type = listing.type?.lowercased() else { return true }
        if listing.property("Multivolume") == "+" || (listing.property("Volumes").flatMap(Int.init) ?? 1) > 1 {
            return true
        }
        return !["7z", "zip", "tar", "wim"].contains(type)
    }

    func reload(_ listed: Ops.Listed) {
        listing = listed.listing
        tree = ArchiveTree(entries: listed.listing.entries,
                           fallbackName: fileURL.deletingPathExtension().lastPathComponent)
        if let pw = listed.password { password = pw }
        headersEncrypted = headersEncrypted || listed.headersEncrypted
    }

    func cleanUp() {
        if let temporaryFolder { try? FileManager.default.removeItem(at: temporaryFolder) }
    }
}

/// Where a browser window currently is.
enum BrowserLocation: Equatable {
    case fileSystem(URL)
    case archive(ArchiveSession, folder: String)

    static func == (a: BrowserLocation, b: BrowserLocation) -> Bool {
        switch (a, b) {
        case let (.fileSystem(x), .fileSystem(y)): return x.standardizedFileURL == y.standardizedFileURL
        case let (.archive(s1, f1), .archive(s2, f2)): return s1 === s2 && f1 == f2
        default: return false
        }
    }
}

/// One row in the file list.
struct BrowserItem: Identifiable, Hashable {
    let id: String
    let name: String
    let isFolder: Bool
    let isPackage: Bool
    let size: UInt64?
    let packedSize: UInt64?
    let modified: Date?
    let created: Date?
    let attributes: String
    let encrypted: Bool
    let crc: String
    let method: String
    let comment: String
    let kind: String
    /// File system item.
    let url: URL?
    /// Path inside the archive.
    let archivePath: String?
    /// false in solid archives: 7-Zip reports the packed size of a whole block on one of its
    /// files and nothing on the others, so a ratio per item would be wrong.
    var hasOwnPackedSize = true

    // Non-optional keys for sorting.
    var sortName: String { name }
    var sortSize: UInt64 { size ?? 0 }
    var sortPacked: UInt64 { packedSize ?? 0 }
    var sortModified: Date { modified ?? .distantPast }
    var sortCreated: Date { created ?? .distantPast }
    var sortEncrypted: String { encrypted ? "+" : "" }
    var sortSaved: Double { savedFraction ?? -1 }

    /// How much smaller the item is in the archive (0…1). nil when unknown, e.g. for files
    /// in solid blocks whose packed size 7-Zip does not report.
    var savedFraction: Double? {
        guard hasOwnPackedSize, let size, size > 0, let packedSize, packedSize > 0 else { return nil }
        return max(0, 1 - Double(packedSize) / Double(size))
    }
}

@MainActor
final class BrowserModel: ObservableObject {
    @Published private(set) var location: BrowserLocation {
        didSet { if location != oldValue { filterText = "" } }
    }
    @Published private(set) var items: [BrowserItem] = []
    @Published var selection: Set<BrowserItem.ID> = []
    @Published var sortOrder: [KeyPathComparator<BrowserItem>] = [KeyPathComparator(\.sortName, comparator: .localizedStandard)] {
        didSet { applySort() }
    }
    @Published var addressText = ""
    /// The path bar shows breadcrumbs; true while the user types a path instead.
    @Published var isEditingPath = false
    /// Search field in the toolbar: filters the current folder by name.
    @Published var filterText = "" {
        didSet {
            guard filterText != oldValue, !selection.isEmpty else { return }
            let visible = Set(visibleItems.map(\.id))
            if !selection.isSubset(of: visible) { selection.formIntersection(visible) }
        }
    }
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?

    weak var window: NSWindow?
    /// True until the user navigated somewhere – a fresh window may be reused for "Open With".
    private(set) var isPristine = true

    private var backStack: [BrowserLocation] = []
    private var forwardStack: [BrowserLocation] = []
    private var watcher: DirectoryWatcher?
    private var observers: [NSObjectProtocol] = []
    private var settingsObserver: AnyCancellable?

    init(location start: BrowserLocation? = nil) {
        location = start ?? .fileSystem(FileManager.default.homeDirectoryForCurrentUser)
        isPristine = start == nil
        if case let .archive(session, _) = location {
            AppSettings.shared.noteRecent(session.fileURL)
        }
        observers.append(NotificationCenter.default.addObserver(forName: .archiveDidChange, object: nil, queue: .main) { [weak self] note in
            guard let url = note.object as? URL else { return }
            MainActor.assumeIsolated { self?.archiveChanged(url) }
        })
        settingsObserver = AppSettings.shared.$showHiddenFiles.dropFirst().sink { [weak self] _ in
            DispatchQueue.main.async { self?.refresh() }
        }
        refresh()
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Derived state

    var currentSession: ArchiveSession? {
        if case let .archive(s, _) = location { return s }
        return nil
    }

    var currentFolderURL: URL? {
        if case let .fileSystem(u) = location { return u }
        return nil
    }

    var currentArchiveFolder: String {
        if case let .archive(_, f) = location { return f }
        return ""
    }

    var isInArchive: Bool { currentSession != nil }
    var isReadOnly: Bool { currentSession?.isReadOnly ?? false }
    var canGoBack: Bool { !backStack.isEmpty }
    var canGoForward: Bool { !forwardStack.isEmpty }

    var canGoUp: Bool {
        switch location {
        case let .fileSystem(u): return u.path != "/"
        case .archive: return true
        }
    }

    var displayPath: String {
        switch location {
        case let .fileSystem(u): return u.path
        case let .archive(s, f): return f.isEmpty ? s.displayPath : s.displayPath + "/" + f
        }
    }

    /// Window/tab title: the name of the current folder or archive (the full path is in the path bar).
    var title: String {
        switch location {
        case let .fileSystem(u): return u.path == "/" ? (volumeName(of: u) ?? "/") : FileManager.default.displayName(atPath: u.path)
        case let .archive(s, f): return f.isEmpty ? s.displayName : (f as NSString).lastPathComponent
        }
    }

    /// Second line under the title, e.g. "7z · 704 KB → 583 KB · 17 % smaller".
    var subtitle: String {
        guard let session = currentSession else { return LF("%d object(s)", items.count) }
        var parts: [String] = []
        if let type = session.listing.type { parts.append(type) }
        let unpacked = session.tree.node(at: "")?.size ?? 0
        if let physical = session.listing.physicalSize, unpacked > 0 {
            parts.append(LF("%@ → %@", Fmt.size(unpacked), Fmt.size(physical)))
            if physical < unpacked {
                parts.append(LF("%@ smaller", Fmt.percent(1 - Double(physical) / Double(unpacked))))
            }
        }
        return parts.joined(separator: " · ")
    }

    /// The archive opened from disk (for nested archives: the outermost one).
    var rootSession: ArchiveSession? {
        var s = currentSession
        while let parent = s?.parent { s = parent.session }
        return s
    }

    var selectedItems: [BrowserItem] { items.filter { selection.contains($0.id) } }

    /// The rows shown in the list (all items, or those matching the search field).
    var visibleItems: [BrowserItem] {
        let q = filterText.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return items }
        return items.filter { $0.name.localizedCaseInsensitiveContains(q) }
    }

    // MARK: - Breadcrumbs

    struct Crumb: Identifiable {
        let id: Int
        let name: String
        let location: BrowserLocation
        let isArchive: Bool
    }

    /// The path bar: home or volume, folders, the archive, folders inside the archive.
    var crumbs: [Crumb] {
        var out: [(String, BrowserLocation, Bool)] = []
        func addFileSystem(_ url: URL) {
            let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL
            var chain: [URL] = []
            var u = url.standardizedFileURL
            while true {
                chain.insert(u, at: 0)
                if u.path == home.path || u.path == "/" { break }
                if u.pathComponents.count == 3 && u.path.hasPrefix("/Volumes/") { break }
                u = u.deletingLastPathComponent()
            }
            for c in chain {
                let name = c.path == "/" ? (volumeName(of: c) ?? "/") : FileManager.default.displayName(atPath: c.path)
                out.append((name, .fileSystem(c), false))
            }
        }
        func addSession(_ s: ArchiveSession) {
            if let (parent, folder) = s.parent {
                addSession(parent)
                addFolders(folder, in: parent)
            } else {
                addFileSystem(s.fileURL.deletingLastPathComponent())
            }
            out.append((s.displayName, .archive(s, folder: ""), true))
        }
        func addFolders(_ folder: String, in s: ArchiveSession) {
            var acc: [String] = []
            for part in ArchiveTree.components(of: folder) {
                acc.append(part)
                out.append((part, .archive(s, folder: acc.joined(separator: "/")), false))
            }
        }
        switch location {
        case let .fileSystem(u): addFileSystem(u)
        case let .archive(s, f): addSession(s); addFolders(f, in: s)
        }
        return out.enumerated().map { Crumb(id: $0.offset, name: $0.element.0, location: $0.element.1, isArchive: $0.element.2) }
    }

    private func volumeName(of url: URL) -> String? {
        try? url.resourceValues(forKeys: [.volumeLocalizedNameKey]).volumeLocalizedName
    }

    // MARK: - Navigation

    func navigate(to newLocation: BrowserLocation, select: String? = nil, recordHistory: Bool = true) {
        if recordHistory && newLocation != location {
            backStack.append(location)
            if backStack.count > 50 { backStack.removeFirst() }
            forwardStack.removeAll()
        }
        isPristine = false
        location = newLocation
        refresh(select: select)
    }

    func goBack() {
        guard let previous = backStack.popLast() else { return }
        forwardStack.append(location)
        location = previous
        refresh()
    }

    func goForward() {
        guard let next = forwardStack.popLast() else { return }
        backStack.append(location)
        location = next
        refresh()
    }

    func goUp() {
        switch location {
        case let .fileSystem(url):
            guard url.path != "/" else { return }
            navigate(to: .fileSystem(url.deletingLastPathComponent()), select: url.path)
        case let .archive(session, folder):
            let parts = ArchiveTree.components(of: folder)
            if !parts.isEmpty {
                let parentFolder = parts.dropLast().joined(separator: "/")
                navigate(to: .archive(session, folder: parentFolder), select: folder)
            } else if let (outer, outerFolder) = session.parent {
                let nestedPath = ArchiveTree.normalize(outerFolder + "/" + session.displayName)
                navigate(to: .archive(outer, folder: outerFolder), select: nestedPath)
            } else {
                navigate(to: .fileSystem(session.fileURL.deletingLastPathComponent()), select: session.fileURL.path)
            }
        }
    }

    func goHome() {
        navigate(to: .fileSystem(FileManager.default.homeDirectoryForCurrentUser))
    }

    /// Navigates to a typed path. Paths may point into archives: `/Users/me/a.zip/folder`.
    func navigate(toPath raw: String) {
        let path = (raw.trimmingCharacters(in: .whitespacesAndNewlines) as NSString).expandingTildeInPath
        guard !path.isEmpty else { return }
        let fm = FileManager.default
        var isDir: ObjCBool = false
        if fm.fileExists(atPath: path, isDirectory: &isDir) {
            let url = URL(fileURLWithPath: path)
            if isDir.boolValue && !url.isPackageOnDisk {
                navigate(to: .fileSystem(url))
            } else {
                Task { await openArchive(url, explicit: true) }
            }
            return
        }
        // Walk up until an existing file is found – that is the archive, the rest is the folder inside.
        var current = path as NSString
        var inner: [String] = []
        while current.length > 1 {
            inner.insert(current.lastPathComponent, at: 0)
            current = current.deletingLastPathComponent as NSString
            if fm.fileExists(atPath: current as String, isDirectory: &isDir), !isDir.boolValue {
                let url = URL(fileURLWithPath: current as String)
                Task { await openArchive(url, explicit: true, folder: inner.joined(separator: "/")) }
                return
            }
        }
        NSSound.beep()
        addressText = displayPath
    }

    // MARK: - Loading

    func refresh(select: String? = nil) {
        errorMessage = nil
        addressText = displayPath
        isEditingPath = false
        window?.title = title
        window?.representedURL = currentFolderURL ?? currentSession?.fileURL
        let previous = selection
        switch location {
        case let .fileSystem(url):
            loadDirectory(url)
            watcher = DirectoryWatcher(url: url) { [weak self] in self?.refreshKeepingSelection() }
        case let .archive(session, folder):
            watcher = nil
            loadArchiveFolder(session, folder: folder)
        }
        if let select {
            selection = items.contains { $0.id == select } ? [select] : []
        } else {
            selection = previous.filter { id in items.contains { $0.id == id } }
        }
    }

    func refreshKeepingSelection() {
        let sel = selection
        refresh()
        selection = sel.filter { id in items.contains { $0.id == id } }
    }

    private func loadDirectory(_ url: URL) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey,
                                      .creationDateKey, .isHiddenKey, .localizedTypeDescriptionKey, .isSymbolicLinkKey]
        let showHidden = AppSettings.shared.showHiddenFiles
        do {
            let contents = try FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: keys, options: showHidden ? [] : [.skipsHiddenFiles])
            items = contents.map { child in
                let v = try? child.resourceValues(forKeys: Set(keys))
                let isDir = v?.isDirectory ?? false
                let isPkg = v?.isPackage ?? false
                return BrowserItem(
                    id: child.path,
                    name: child.lastPathComponent,
                    isFolder: isDir && !isPkg,
                    isPackage: isPkg,
                    size: (isDir && !isPkg) ? nil : v?.fileSize.map { UInt64($0) },
                    packedSize: nil,
                    modified: v?.contentModificationDate,
                    created: v?.creationDate,
                    attributes: posixAttributes(child.path),
                    encrypted: false, crc: "", method: "", comment: "",
                    kind: v?.localizedTypeDescription ?? "",
                    url: child, archivePath: nil)
            }
        } catch {
            items = []
            errorMessage = error.localizedDescription
        }
        applySort()
    }

    private func loadArchiveFolder(_ session: ArchiveSession, folder: String) {
        guard let node = session.tree.node(at: folder) else {
            items = []
            errorMessage = L("The folder does not exist in the archive.")
            return
        }
        items = node.children.values.map { child in
            let e = child.entry
            return BrowserItem(
                id: child.path,
                name: child.name,
                isFolder: child.isFolder,
                isPackage: false,
                size: child.size,
                packedSize: child.packedSize,
                modified: e?.modified,
                created: e?.created,
                attributes: e?.attributes ?? "",
                encrypted: e?.isEncrypted ?? false,
                crc: e?.crc ?? "",
                method: e?.method ?? "",
                comment: e?.comment ?? "",
                kind: "",
                url: nil, archivePath: child.path,
                hasOwnPackedSize: !session.listing.isSolid)
        }
        applySort()
    }

    private func applySort() {
        let sorted = items.sorted(using: sortOrder)
        // Folders always first, like in 7-Zip.
        items = sorted.filter(\.isFolder) + sorted.filter { !$0.isFolder }
    }

    private func archiveChanged(_ url: URL) {
        switch location {
        case let .fileSystem(dir):
            if url.deletingLastPathComponent().standardizedFileURL == dir.standardizedFileURL { refreshKeepingSelection() }
        case let .archive(session, _):
            guard session.fileURL.standardizedFileURL == url.standardizedFileURL else { return }
            Task { await reloadArchive(session) }
        }
    }

    func reloadArchive(_ session: ArchiveSession) async {
        isBusy = true
        defer { isBusy = false }
        let result = await Ops.list(session.fileURL, displayName: session.displayName, password: session.password)
        if case let .success(listed) = result {
            session.reload(listed)
        }
        if case .archive(let s, _) = location, s === session { refreshKeepingSelection() }
    }

    // MARK: - Opening

    /// Opens an archive file from disk and shows its contents.
    /// - Parameter explicit: the user explicitly asked to open it as archive ("Open Inside").
    func openArchive(_ url: URL, explicit: Bool, folder: String = "") async {
        isBusy = true
        let result = await Ops.list(url, displayName: url.lastPathComponent, password: nil)
        isBusy = false
        switch result {
        case let .success(listed):
            let session = ArchiveSession(fileURL: url, displayPath: url.path, parent: nil, listed: listed, temporaryFolder: nil)
            let target = session.tree.node(at: folder) != nil ? folder : ""
            navigate(to: .archive(session, folder: target))
            AppSettings.shared.noteRecent(url)
        case let .failure(err):
            if case let .notAnArchive(msg) = err {
                if explicit {
                    showError(LF("Can not open file \"%@\" as archive", url.lastPathComponent), msg, window: window)
                } else {
                    NSWorkspace.shared.open(url)
                }
            }
        }
    }

    /// Double-click / Return on an item.
    func open(_ item: BrowserItem, forceInside: Bool = false, forceOutside: Bool = false) {
        if item.isFolder {
            switch location {
            case .fileSystem:
                if let url = item.url { navigate(to: .fileSystem(url)) }
            case let .archive(session, _):
                navigate(to: .archive(session, folder: item.id))
            }
            return
        }
        switch location {
        case .fileSystem:
            guard let url = item.url else { return }
            if forceOutside { NSWorkspace.shared.open(url); return }
            if forceInside { Task { await openArchive(url, explicit: true) }; return }
            if item.isPackage { NSWorkspace.shared.open(url); return }
            if AppSettings.shared.openArchivesInside && FileKinds.isArchive(url) {
                Task { await openArchive(url, explicit: false) }
            } else {
                NSWorkspace.shared.open(url)
            }
        case let .archive(session, folder):
            if forceInside || (!forceOutside && FileKinds.isArchiveName(item.name)) {
                Task { await openNestedArchive(item, in: session, folder: folder, explicit: forceInside) }
            } else {
                Task { await openFromArchive(item, in: session) }
            }
        }
    }

    func openSelection(inside: Bool = false, outside: Bool = false) {
        guard let item = selectedItems.first else { return }
        open(item, forceInside: inside, forceOutside: outside)
    }

    private func openNestedArchive(_ item: BrowserItem, in session: ArchiveSession, folder: String, explicit: Bool) async {
        guard let (tmp, pw) = await Ops.extractToTemporary(session.fileURL, displayName: session.displayName,
                                                            items: [item.id], password: session.password, parent: window) else { return }
        if let pw { session.password = pw }
        let file = tmp.appendingPathComponent(item.id)
        let display = session.displayPath + "/" + item.id
        isBusy = true
        let result = await Ops.list(file, displayName: item.name, password: nil)
        isBusy = false
        switch result {
        case let .success(listed):
            let nested = ArchiveSession(fileURL: file, displayPath: display, parent: (session, folder),
                                        listed: listed, temporaryFolder: tmp)
            navigate(to: .archive(nested, folder: ""))
        case let .failure(err):
            if case let .notAnArchive(msg) = err {
                if explicit {
                    showError(LF("Can not open file \"%@\" as archive", item.name), msg, window: window)
                    try? FileManager.default.removeItem(at: tmp)
                } else {
                    // Not an archive after all – just open the extracted file.
                    EditWatcher.shared.watch(file: file, innerPath: item.id, session: session)
                    NSWorkspace.shared.open(file)
                }
            } else {
                try? FileManager.default.removeItem(at: tmp)
            }
        }
    }

    /// Extracts a file to a temp folder and opens it with its default app.
    /// If the file is edited and saved, the user is asked whether to update the archive.
    private func openFromArchive(_ item: BrowserItem, in session: ArchiveSession) async {
        guard let (tmp, pw) = await Ops.extractToTemporary(session.fileURL, displayName: session.displayName,
                                                            items: [item.id], password: session.password, parent: window) else { return }
        if let pw { session.password = pw }
        let file = tmp.appendingPathComponent(item.id)
        EditWatcher.shared.watch(file: file, innerPath: item.id, session: session)
        NSWorkspace.shared.open(file)
    }
}

/// POSIX permission string such as `drwxr-xr-x`.
private func posixAttributes(_ path: String) -> String {
    var st = stat()
    guard lstat(path, &st) == 0 else { return "" }
    let mode = st.st_mode
    var s = ""
    switch mode & S_IFMT {
    case S_IFDIR: s = "d"
    case S_IFLNK: s = "l"
    default: s = "-"
    }
    let bits: [(mode_t, Character)] = [(S_IRUSR, "r"), (S_IWUSR, "w"), (S_IXUSR, "x"),
                                       (S_IRGRP, "r"), (S_IWGRP, "w"), (S_IXGRP, "x"),
                                       (S_IROTH, "r"), (S_IWOTH, "w"), (S_IXOTH, "x")]
    for (bit, ch) in bits { s.append(mode & bit != 0 ? ch : "-") }
    return s
}

/// Watches a directory and calls back (debounced) when its contents change.
final class DirectoryWatcher {
    private var source: DispatchSourceFileSystemObject?
    private var pending: DispatchWorkItem?

    init?(url: URL, onChange: @escaping @MainActor () -> Void) {
        let fd = open(url.path, O_EVTONLY)
        guard fd >= 0 else { return nil }
        let src = DispatchSource.makeFileSystemObjectSource(fileDescriptor: fd, eventMask: [.write, .rename, .delete], queue: .main)
        src.setEventHandler { [weak self] in
            self?.pending?.cancel()
            let work = DispatchWorkItem { MainActor.assumeIsolated { onChange() } }
            self?.pending = work
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3, execute: work)
        }
        src.setCancelHandler { close(fd) }
        src.resume()
        source = src
    }

    deinit {
        pending?.cancel()
        source?.cancel()
    }
}
