import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

/// One file manager window: toolbar, address bar, file list and status bar –
/// the layout of the 7-Zip File Manager on Windows.
struct BrowserWindow: View {
    let initialPath: String?
    @StateObject private var model: BrowserModel
    @Environment(\.openWindow) private var openWindow
    private let router = OpenRouter.shared

    /// `initialPath` is either a folder path ("New Window") or a token from `OpenRouter`
    /// for an archive that was already opened (and unlocked) before the window was created.
    init(initialPath: String?) {
        self.initialPath = initialPath
        _model = StateObject(wrappedValue: BrowserModel(location: OpenRouter.shared.claim(initialPath)))
    }

    var body: some View {
        VStack(spacing: 0) {
            ToolbarStrip(model: model)
            Divider()
            AddressBar(model: model)
            Divider()
            FileList(model: model)
            Divider()
            StatusBar(model: model)
        }
        .frame(minWidth: 720, minHeight: 420)
        .background(WindowAccessor { window in
            model.window = window
            window.title = model.title
            window.tabbingMode = .preferred
            // Never bring back windows of the last session – only what the user opens.
            window.isRestorable = false
            if window.frame.width < 1000 { window.setContentSize(NSSize(width: 1100, height: max(window.frame.height, 600))) }
            router.openWindow = { value in openWindow(id: "browser", value: value) }
            router.windowAppeared(model, window: window, isPlainWindow: initialPath == nil)
        })
        .focusedSceneObject(model)
        .navigationTitle(model.title)
        .onAppear {
            if let initialPath, !OpenRouter.isToken(initialPath) {
                model.navigate(toPath: initialPath)
            }
        }
    }
}

// MARK: - Toolbar

private struct ToolbarStrip: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var settings = AppSettings.shared

    var body: some View {
        HStack(spacing: 2) {
            ToolButton(title: L("Add"), symbol: "plus", color: .green, help: L("Add files to an archive")) {
                model.addAction()
            }
            .disabled(model.isReadOnly)
            ToolButton(title: L("Extract"), symbol: "minus", color: .blue, help: L("Extract files from archives")) {
                model.extractAction()
            }
            ToolButton(title: L("Test"), symbol: "checkmark", color: .purple, help: L("Test archive integrity")) {
                model.testAction()
            }
            Divider().frame(height: 36).padding(.horizontal, 6)
            ToolButton(title: L("Copy"), symbol: "arrow.right.doc.on.clipboard", color: .teal, help: L("Copy to another folder")) {
                model.copyAction(move: false)
            }
            ToolButton(title: L("Move"), symbol: "arrow.right.circle", color: .orange, help: L("Move to another folder")) {
                model.copyAction(move: true)
            }
            .disabled(model.isReadOnly)
            ToolButton(title: L("Delete"), symbol: "xmark", color: .red, help: L("Delete selected items")) {
                model.deleteAction()
            }
            .disabled(model.isReadOnly)
            ToolButton(title: L("Info"), symbol: "info.circle", color: .blue, help: L("Show properties")) {
                model.infoAction()
            }
            Spacer()
            if model.isBusy { ProgressView().controlSize(.small).padding(.trailing, 8) }
            if model.isReadOnly {
                Label(L("Read-only"), systemImage: "lock.fill")
                    .font(.caption).foregroundStyle(.secondary).padding(.trailing, 8)
            }
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .buttonStyle(.plain)
    }
}

private struct ToolButton: View {
    let title: String
    let symbol: String
    let color: Color
    let help: String
    let action: () -> Void
    @Environment(\.isEnabled) private var isEnabled
    @ObservedObject private var settings = AppSettings.shared
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            VStack(spacing: 2) {
                Image(systemName: symbol)
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(isEnabled ? color : .secondary)
                    .frame(height: 24)
                if settings.showToolbarLabels {
                    Text(title).font(.system(size: 11))
                }
            }
            .frame(minWidth: 52)
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(hovering && isEnabled ? Color.primary.opacity(0.08) : .clear))
            .contentShape(Rectangle())
        }
        .onHover { hovering = $0 }
        .help(help)
        .opacity(isEnabled ? 1 : 0.45)
    }
}

// MARK: - Address bar

private struct AddressBar: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var settings = AppSettings.shared
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            Button { model.goBack() } label: { Image(systemName: "chevron.left") }
                .disabled(!model.canGoBack).help(L("Back"))
            Button { model.goForward() } label: { Image(systemName: "chevron.right") }
                .disabled(!model.canGoForward).help(L("Forward"))
            Button { model.goUp() } label: { Image(systemName: "arrow.turn.left.up") }
                .disabled(!model.canGoUp).help(L("Up One Level"))

            Image(nsImage: locationIcon).resizable().frame(width: 16, height: 16)
            TextField(L("Path"), text: $model.addressText)
                .textFieldStyle(.roundedBorder)
                .focused($focused)
                .onSubmit { model.navigate(toPath: model.addressText) }
                .onExitCommand { model.addressText = model.displayPath; focused = false }

            Menu {
                Button(L("Home")) { model.goHome() }
                Button(L("Desktop")) { go(.desktopDirectory) }
                Button(L("Documents")) { go(.documentDirectory) }
                Button(L("Downloads")) { go(.downloadsDirectory) }
                Button(L("Applications")) { model.navigate(to: .fileSystem(URL(fileURLWithPath: "/Applications"))) }
                Button(L("Volumes")) { model.navigate(to: .fileSystem(URL(fileURLWithPath: "/Volumes"))) }
                Button(L("Computer (/)")) { model.navigate(to: .fileSystem(URL(fileURLWithPath: "/"))) }
                if !settings.favorites.isEmpty {
                    Divider()
                    ForEach(settings.favorites, id: \.self) { path in
                        Button(path) { model.navigate(toPath: path) }
                    }
                }
            } label: {
                Image(systemName: "star")
            }
            .menuStyle(.borderlessButton)
            .frame(width: 36)
            .help(L("Favorites"))
        }
        .buttonStyle(.borderless)
        .padding(.horizontal, 8)
        .padding(.vertical, 6)
    }

    private var locationIcon: NSImage {
        if let session = model.currentSession {
            return FileKinds.icon(forFile: session.parent == nil ? session.fileURL : session.fileURL)
        }
        if let url = model.currentFolderURL { return FileKinds.icon(forFile: url) }
        return NSWorkspace.shared.icon(for: .folder)
    }

    private func go(_ dir: FileManager.SearchPathDirectory) {
        if let url = FileManager.default.urls(for: dir, in: .userDomainMask).first {
            model.navigate(to: .fileSystem(url))
        }
    }
}

// MARK: - File list

private struct FileList: View {
    @ObservedObject var model: BrowserModel
    @State private var dropTargeted = false
    @State private var fsColumns = TableColumnCustomization<BrowserItem>()
    @State private var archiveColumns = TableColumnCustomization<BrowserItem>()

    var body: some View {
        ZStack {
            if model.isInArchive {
                archiveTable
            } else {
                fileSystemTable
            }
            if let message = model.errorMessage {
                VStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle").font(.largeTitle).foregroundStyle(.secondary)
                    Text(message).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding()
            } else if model.items.isEmpty && !model.isBusy {
                Text(L("This folder is empty.")).foregroundStyle(.tertiary)
            }
        }
        .overlay {
            if dropTargeted {
                RoundedRectangle(cornerRadius: 6)
                    .stroke(Color.accentColor, lineWidth: 3)
                    .padding(2)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
            loadURLs(providers) { urls in model.handleDrop(urls) }
            return true
        }
    }

    private var fileSystemTable: some View {
        Table(of: BrowserItem.self, selection: $model.selection, sortOrder: $model.sortOrder,
              columnCustomization: $fsColumns) {
            TableColumn(L("Name"), value: \.sortName, comparator: .localizedStandard) { item in
                NameCell(item: item)
            }
            .width(min: 160, ideal: 320)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)

            TableColumn(L("Size"), value: \.sortSize) { item in
                Text(item.isFolder ? "" : Fmt.bytes(item.size)).monospacedDigit()
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 100)
            .customizationID("size")

            TableColumn(L("Modified"), value: \.sortModified) { item in
                Text(Fmt.date(item.modified)).monospacedDigit()
            }
            .width(min: 100, ideal: 140)
            .customizationID("modified")

            TableColumn(L("Created"), value: \.sortCreated) { item in
                Text(Fmt.date(item.created)).monospacedDigit()
            }
            .width(min: 100, ideal: 140)
            .customizationID("created")

            TableColumn(L("Kind"), value: \.kind) { item in
                Text(item.kind).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 140)
            .customizationID("kind")

            TableColumn(L("Attributes"), value: \.attributes) { item in
                Text(item.attributes).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            .width(min: 80, ideal: 100)
            .customizationID("attributes")
            .defaultVisibility(.hidden)
        } rows: {
            ForEach(model.items) { item in
                TableRow(item)
                    .itemProvider { item.url.map { NSItemProvider(object: $0 as NSURL) } }
            }
        }
        .contextMenu(forSelectionType: BrowserItem.ID.self) { ids in
            ItemContextMenu(model: model, ids: ids)
        } primaryAction: { ids in
            if let id = ids.first, let item = model.items.first(where: { $0.id == id }) { model.open(item) }
        }
        .onKeyPress(.delete) { model.goUp(); return .handled }
        .id("fs")
    }

    @State private var archiveDrag = ArchiveDragSource()

    private var archiveTable: some View {
        Table(of: BrowserItem.self, selection: $model.selection, sortOrder: $model.sortOrder,
              columnCustomization: $archiveColumns) {
            TableColumn(L("Name"), value: \.sortName, comparator: .localizedStandard) { item in
                NameCell(item: item)
            }
            .width(min: 160, ideal: 300)
            .customizationID("name")
            .disabledCustomizationBehavior(.visibility)

            TableColumn(L("Size"), value: \.sortSize) { item in
                Text(Fmt.bytes(item.size)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 100)
            .customizationID("size")

            TableColumn(L("Packed Size"), value: \.sortPacked) { item in
                Text(Fmt.bytes(item.packedSize)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
            }
            .width(min: 60, ideal: 100)
            .customizationID("packed")

            TableColumn(L("Modified"), value: \.sortModified) { item in
                Text(Fmt.date(item.modified)).monospacedDigit()
            }
            .width(min: 100, ideal: 140)
            .customizationID("modified")

            TableColumn(L("Created"), value: \.sortCreated) { item in
                Text(Fmt.date(item.created)).monospacedDigit()
            }
            .width(min: 100, ideal: 140)
            .customizationID("created")
            .defaultVisibility(.hidden)

            TableColumn(L("Attributes"), value: \.attributes) { item in
                Text(item.attributes).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 110)
            .customizationID("attributes")

            TableColumn(L("Encrypted"), value: \.sortEncrypted) { item in
                Text(item.encrypted ? "+" : "").frame(maxWidth: .infinity)
            }
            .width(min: 50, ideal: 70)
            .customizationID("encrypted")

            TableColumn(L("CRC"), value: \.crc) { item in
                Text(item.crc).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 90)
            .customizationID("crc")

            TableColumn(L("Method"), value: \.method) { item in
                Text(item.method).foregroundStyle(.secondary)
            }
            .width(min: 70, ideal: 120)
            .customizationID("method")

            TableColumn(L("Comment"), value: \.comment) { item in
                Text(item.comment).foregroundStyle(.secondary)
            }
            .width(min: 60, ideal: 120)
            .customizationID("comment")
            .defaultVisibility(.hidden)
        } rows: {
            ForEach(model.items) { item in
                TableRow(item)
                    .itemProvider {
                        // The table wants to start a drag: do it with file promises instead.
                        if let row = model.items.firstIndex(where: { $0.id == item.id }) { _ = archiveDrag.beginDrag(row: row) }
                        return nil
                    }
            }
        }
        .contextMenu(forSelectionType: BrowserItem.ID.self) { ids in
            ItemContextMenu(model: model, ids: ids)
        } primaryAction: { ids in
            if let id = ids.first, let item = model.items.first(where: { $0.id == id }) { model.open(item) }
        }
        .onKeyPress(.delete) { model.goUp(); return .handled }
        .background(ArchiveDragInstaller(model: model, source: archiveDrag))
        .id("archive")
    }


    private func loadURLs(_ providers: [NSItemProvider], completion: @escaping ([URL]) -> Void) {
        var urls: [URL] = []
        let group = DispatchGroup()
        let lock = NSLock()
        for p in providers where p.canLoadObject(ofClass: URL.self) {
            group.enter()
            _ = p.loadObject(ofClass: URL.self) { url, _ in
                if let url, url.isFileURL { lock.lock(); urls.append(url); lock.unlock() }
                group.leave()
            }
        }
        group.notify(queue: .main) { completion(urls) }
    }
}

private struct NameCell: View {
    let item: BrowserItem

    var body: some View {
        HStack(spacing: 6) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 16, height: 16)
            Text(item.name)
                .lineLimit(1)
                .truncationMode(.middle)
            if item.encrypted {
                Image(systemName: "lock.fill").font(.caption2).foregroundStyle(.secondary)
            }
        }
    }

    private var icon: NSImage {
        if let url = item.url { return FileKinds.icon(forFile: url) }
        return FileKinds.icon(forName: item.name, isFolder: item.isFolder)
    }
}

/// Right-click menu on items – mirrors the 7-Zip context menu.
private struct ItemContextMenu: View {
    @ObservedObject var model: BrowserModel
    let ids: Set<BrowserItem.ID>

    var body: some View {
        let inArchive = model.isInArchive
        if !ids.isEmpty {
            Button(L("Open")) { model.openSelection() }
            Button(L("Open Inside")) { model.openSelection(inside: true) }
            Button(L("Open Outside")) { model.openSelection(outside: true) }
            Divider()
        }
        if inArchive {
            Button(L("Extract…")) { model.extractAction() }
            Button(L("Test")) { model.testAction() }
            Button(L("Copy To…")) { model.copyAction(move: false) }.disabled(ids.isEmpty)
            if !model.isReadOnly {
                Button(L("Add Files…")) { model.addAction() }
                Button(L("Rename…")) { model.renameAction() }.disabled(ids.count != 1)
                Button(L("Delete")) { model.deleteAction() }.disabled(ids.isEmpty)
                Button(L("Create Folder…")) { model.newFolderAction() }
            }
        } else if !ids.isEmpty {
            Menu("7-Zip") {
                Button(L("Open archive")) { model.openSelection(inside: true) }
                Button(L("Extract files…")) { model.extractAction() }
                Button(L("Extract Here")) { model.quickExtract(toSubfolder: false) }
                Button(L("Extract to subfolder")) { model.quickExtract(toSubfolder: true) }
                Button(L("Test archive")) { model.testAction() }
                Divider()
                Button(L("Add to archive…")) { model.addAction() }
                Button(L("Compress to .7z")) { model.quickCompress(.sevenZip) }
                Button(L("Compress to .zip")) { model.quickCompress(.zip) }
                Button(L("Compress to .tar.gz")) { model.quickCompress(.tarGz) }
            }
            Divider()
            Button(L("Copy To…")) { model.copyAction(move: false) }
            Button(L("Move To…")) { model.copyAction(move: true) }
            Button(L("Rename…")) { model.renameAction() }.disabled(ids.count != 1)
            Button(L("Move to Trash")) { model.deleteAction() }
        } else {
            Button(L("Create Folder…")) { model.newFolderAction() }
            Button(L("Create File…")) { model.newFileAction() }
        }
        if !ids.isEmpty {
            Divider()
            Menu(L("CRC SHA")) {
                ForEach(Ops.HashAlgorithm.allCases) { alg in
                    Button(alg.displayName) { model.hashAction(alg) }
                }
            }
            Button(L("Properties")) { model.infoAction() }
            Button(L("Copy Path")) { model.copyPathAction() }
            Button(L("Show in Finder")) { model.revealInFinder() }
        }
    }
}

// MARK: - Status bar

private struct StatusBar: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        let selected = model.selectedItems
        let selectedSize = selected.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        let totalSize = model.items.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        HStack(spacing: 16) {
            Text(LF("%d object(s) selected", selected.count))
            Divider().frame(height: 12)
            Text(selected.isEmpty ? "" : Fmt.size(selectedSize))
                .frame(minWidth: 70, alignment: .leading)
            Divider().frame(height: 12)
            Text(LF("%d object(s)", model.items.count) + " · " + Fmt.size(totalSize))
            Spacer()
            if selected.count == 1, let d = selected.first?.modified {
                Text(Fmt.date(d))
            }
            if let session = model.currentSession, let type = session.listing.type {
                Text(type).foregroundStyle(.secondary)
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 10)
        .padding(.vertical, 4)
    }
}

// MARK: - Window access

/// Gives SwiftUI views access to their hosting NSWindow – as soon as the view is
/// put into the window, i.e. before the window is shown for the first time.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    final class HookView: NSView {
        var onWindow: ((NSWindow) -> Void)?
        private var done = false

        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard !done, let window else { return }
            done = true
            onWindow?(window)
        }
    }

    func makeNSView(context: Context) -> HookView {
        let view = HookView()
        view.onWindow = onWindow
        return view
    }

    func updateNSView(_ nsView: HookView, context: Context) {}
}

/// Connects the `ArchiveDragSource` with the window and the items of the archive table.
struct ArchiveDragInstaller: NSViewRepresentable {
    let model: BrowserModel
    let source: ArchiveDragSource

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        source.itemsForRows = { [weak model] rows in
            guard let model, let session = model.currentSession, let exe = SevenZip.executable else { return [] }
            return rows.compactMap { row in
                guard model.items.indices.contains(row) else { return nil }
                let item = model.items[row]
                return ArchiveDragItem(executable: exe, archive: session.fileURL, password: session.password,
                                       path: item.id, name: item.name, isFolder: item.isFolder)
            }
        }
        DispatchQueue.main.async { [source] in source.window = view.window }
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        if source.window == nil { source.window = nsView.window }
    }
}
