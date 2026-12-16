import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

/// One file manager window: sidebar, toolbar in the title bar, breadcrumb path bar,
/// file list, inspector and status bar.
struct BrowserWindow: View {
    let initialPath: String?
    @StateObject private var model: BrowserModel
    @Environment(\.openWindow) private var openWindow
    @AppStorage("showSidebar") private var showSidebar = true
    @AppStorage("showInspector") private var showInspector = true
    private let router = OpenRouter.shared

    /// `initialPath` is either a folder path ("New Window") or a token from `OpenRouter`
    /// for an archive that was already opened (and unlocked) before the window was created.
    init(initialPath: String?) {
        self.initialPath = initialPath
        _model = StateObject(wrappedValue: BrowserModel(location: OpenRouter.shared.claim(initialPath)))
    }

    var body: some View {
        NavigationSplitView(columnVisibility: sidebarVisibility) {
            SidebarView(model: model)
                .navigationSplitViewColumnWidth(min: 170, ideal: 210, max: 300)
        } detail: {
            VStack(spacing: 0) {
                PathBar(model: model)
                Divider()
                FileList(model: model)
                Divider()
                StatusBar(model: model)
            }
            .toolbar { BrowserToolbar(model: model, showInspector: $showInspector) }
            .inspector(isPresented: $showInspector) {
                InspectorView(model: model)
                    .inspectorColumnWidth(min: 230, ideal: 270, max: 380)
            }
        }
        .searchable(text: $model.filterText, placement: .toolbar, prompt: L("Search"))
        .frame(minWidth: 760, minHeight: 440)
        .background(WindowAccessor { window in
            model.window = window
            window.title = model.title
            window.tabbingMode = .preferred
            // Never bring back windows of the last session – only what the user opens.
            window.isRestorable = false
            router.openWindow = { value in openWindow(id: "browser", value: value) }
            router.windowAppeared(model, window: window, isPlainWindow: initialPath == nil)
        })
        .focusedSceneObject(model)
        .navigationTitle(model.title)
        .navigationSubtitle(model.subtitle)
        .onAppear {
            if let initialPath, !OpenRouter.isToken(initialPath) {
                model.navigate(toPath: initialPath)
            }
        }
    }

    private var sidebarVisibility: Binding<NavigationSplitViewVisibility> {
        Binding(get: { showSidebar ? .all : .detailOnly },
                set: { showSidebar = $0 != .detailOnly })
    }
}

// MARK: - Toolbar

private struct BrowserToolbar: ToolbarContent {
    @ObservedObject var model: BrowserModel
    @Binding var showInspector: Bool
    @ObservedObject private var settings = AppSettings.shared

    var body: some ToolbarContent {
        ToolbarItemGroup(placement: .navigation) {
            Button { model.goBack() } label: { Label(L("Back"), systemImage: "chevron.left") }
                .disabled(!model.canGoBack).help(L("Back"))
            Button { model.goForward() } label: { Label(L("Forward"), systemImage: "chevron.right") }
                .disabled(!model.canGoForward).help(L("Forward"))
            Button { model.goUp() } label: { Label(L("Up One Level"), systemImage: "chevron.up") }
                .disabled(!model.canGoUp).help(L("Up One Level"))
        }
        ToolbarItem(placement: .primaryAction) {
            Button { model.extractAction() } label: {
                Label(L("Extract"), systemImage: "arrow.down.to.line")
                    .labelStyle(ToolbarLabelStyle(showTitle: settings.showToolbarLabels))
                    .fontWeight(.semibold)
                    .foregroundStyle(.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 4)
                    .background(Color.accentColor, in: Capsule())
                    .contentShape(Capsule())
            }
            .buttonStyle(.plain)
            .help(L("Extract files from archives"))
        }
        ToolbarItem(placement: .primaryAction) {
            ControlGroup {
                Button { model.addAction() } label: {
                    Label(L("Add"), systemImage: "plus")
                        .labelStyle(ToolbarLabelStyle(showTitle: settings.showToolbarLabels))
                }
                .disabled(model.isReadOnly)
                .help(L("Add files to an archive"))
                Button { model.testAction() } label: {
                    Label(L("Test"), systemImage: "checkmark.seal")
                        .labelStyle(ToolbarLabelStyle(showTitle: settings.showToolbarLabels))
                }
                .help(L("Test archive integrity"))
            }
        }
        ToolbarItemGroup(placement: .primaryAction) {
            Button { model.copyAction(move: false) } label: { Label(L("Copy"), systemImage: "doc.on.doc") }
                .help(L("Copy to another folder"))
            Button { model.copyAction(move: true) } label: { Label(L("Move"), systemImage: "arrow.right.doc.on.clipboard") }
                .disabled(model.isReadOnly)
                .help(L("Move to another folder"))
            Button { model.deleteAction() } label: { Label(L("Delete"), systemImage: "trash") }
                .disabled(model.isReadOnly)
                .help(L("Delete selected items"))
            Button { model.infoAction() } label: { Label(L("Info"), systemImage: "info.circle") }
                .help(L("Show properties"))
        }
        ToolbarItem(placement: .primaryAction) {
            Button { withAnimation { showInspector.toggle() } } label: {
                Label(L("Inspector"), systemImage: "sidebar.right")
            }
            .help(showInspector ? L("Hide Inspector") : L("Show Inspector"))
        }
    }
}

/// Icon with or without its title – View ▸ Show Toolbar Labels.
private struct ToolbarLabelStyle: LabelStyle {
    let showTitle: Bool
    func makeBody(configuration: Configuration) -> some View {
        if showTitle {
            HStack(spacing: 5) { configuration.icon; configuration.title }
        } else {
            configuration.icon
        }
    }
}

// MARK: - Path bar

/// Breadcrumbs (home › folder › archive.7z › folder). Double-click or ⇧⌘G to type a path.
private struct PathBar: View {
    @ObservedObject var model: BrowserModel
    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 6) {
            if model.isEditingPath {
                TextField(L("Path"), text: $model.addressText)
                    .textFieldStyle(.roundedBorder)
                    .focused($focused)
                    .onSubmit { model.navigate(toPath: model.addressText) }
                    .onExitCommand { endEditing() }
                    .onAppear { focused = true }
                    .onChange(of: focused) { _, isFocused in if !isFocused { endEditing() } }
            } else {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 2) {
                        let crumbs = model.crumbs
                        ForEach(crumbs) { crumb in
                            if crumb.id > 0 {
                                Image(systemName: "chevron.right")
                                    .font(.system(size: 9, weight: .semibold))
                                    .foregroundStyle(.tertiary)
                            }
                            CrumbButton(crumb: crumb, isCurrent: crumb.id == crumbs.count - 1) {
                                model.navigate(to: crumb.location)
                            }
                        }
                    }
                }
                .defaultScrollAnchor(.trailing)
                Spacer(minLength: 8)
                Button { model.isEditingPath = true } label: { Image(systemName: "character.cursor.ibeam") }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.secondary)
                    .help(L("Go to Path…"))
            }
        }
        .frame(height: 24)
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .contentShape(Rectangle())
        .onTapGesture(count: 2) { model.isEditingPath = true }
    }

    private func endEditing() {
        model.addressText = model.displayPath
        model.isEditingPath = false
    }
}

private struct CrumbButton: View {
    let crumb: BrowserModel.Crumb
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .foregroundStyle(crumb.isArchive ? Color.accentColor : .secondary)
                Text(crumb.name)
                    .fontWeight(isCurrent ? .semibold : .regular)
                    .foregroundStyle(isCurrent ? .primary : .secondary)
                    .lineLimit(1)
                if crumb.isArchive, case let .archive(session, _) = crumb.location, let type = session.listing.type {
                    Text(type.uppercased())
                        .font(.system(size: 9, weight: .bold))
                        .padding(.horizontal, 4)
                        .padding(.vertical, 1)
                        .background(.quaternary, in: RoundedRectangle(cornerRadius: 3))
                        .foregroundStyle(.secondary)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 3)
            .background(RoundedRectangle(cornerRadius: 5).fill(hovering ? Color.primary.opacity(0.08) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
    }

    private var symbol: String {
        if crumb.isArchive { return "archivebox.fill" }
        if case let .fileSystem(url) = crumb.location {
            if url.standardizedFileURL.path == FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path { return "house" }
            if url.path == "/" || (url.pathComponents.count == 3 && url.path.hasPrefix("/Volumes/")) { return "internaldrive" }
        }
        return "folder"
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
            } else if model.visibleItems.isEmpty {
                Text(LF("No items match \"%@\".", model.filterText)).foregroundStyle(.tertiary)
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
            ForEach(model.visibleItems) { item in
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
                Text(Fmt.size(item.size)).monospacedDigit().frame(maxWidth: .infinity, alignment: .trailing)
                    .help(Fmt.bytes(item.size))
            }
            .width(min: 60, ideal: 90)
            .customizationID("size")

            TableColumn(L("Packed Size"), value: \.sortPacked) { item in
                Text(item.packedSize == 0 ? "" : Fmt.size(item.packedSize)).monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
                    .help(Fmt.bytes(item.packedSize))
            }
            .width(min: 60, ideal: 90)
            .customizationID("packed")

            TableColumn(L("Compression"), value: \.sortSaved) { item in
                CompressionCell(item: item)
            }
            .width(min: 90, ideal: 140)
            .customizationID("ratio")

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

            // Technical details – hidden by default, shown in the inspector instead.
            Group {
                TableColumn(L("Attributes"), value: \BrowserItem.attributes) { item in
                    Text(item.attributes).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 110)
                .customizationID("attributes")
                .defaultVisibility(.hidden)

                TableColumn(L("Encrypted"), value: \BrowserItem.sortEncrypted) { item in
                    Text(item.encrypted ? "+" : "").frame(maxWidth: .infinity)
                }
                .width(min: 50, ideal: 70)
                .customizationID("encrypted")
                .defaultVisibility(.hidden)

                TableColumn(L("CRC"), value: \BrowserItem.crc) { item in
                    Text(item.crc).font(.system(.body, design: .monospaced)).foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 90)
                .customizationID("crc")
                .defaultVisibility(.hidden)

                TableColumn(L("Method"), value: \BrowserItem.method) { item in
                    Text(item.method).foregroundStyle(.secondary)
                }
                .width(min: 70, ideal: 120)
                .customizationID("method")
                .defaultVisibility(.hidden)

                TableColumn(L("Comment"), value: \BrowserItem.comment) { item in
                    Text(item.comment).foregroundStyle(.secondary)
                }
                .width(min: 60, ideal: 120)
                .customizationID("comment")
                .defaultVisibility(.hidden)
            }
        } rows: {
            ForEach(model.visibleItems) { item in
                TableRow(item)
                    .itemProvider {
                        // The table wants to start a drag: do it with file promises instead.
                        if let row = model.visibleItems.firstIndex(where: { $0.id == item.id }) { _ = archiveDrag.beginDrag(row: row) }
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

/// Share of the size that compression saved, as a bar and a percentage.
private struct CompressionCell: View {
    let item: BrowserItem

    var body: some View {
        if let saved = item.savedFraction {
            HStack(spacing: 8) {
                ProgressView(value: saved)
                    .progressViewStyle(.linear)
                    .controlSize(.small)
                Text(Fmt.percent(saved))
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                    .frame(width: 40, alignment: .trailing)
            }
            .help(LF("%@ → %@", Fmt.size(item.size), Fmt.size(item.packedSize)))
        }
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
        let rows = model.visibleItems
        let selected = model.selectedItems
        let selectedSize = selected.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        let totalSize = rows.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        HStack(spacing: 8) {
            if selected.isEmpty {
                Text(LF("%d object(s)", rows.count) + " · " + Fmt.size(totalSize))
            } else {
                Text(LF("%d of %d selected", selected.count, rows.count) + " · " + Fmt.size(selectedSize))
            }
            Spacer()
            if model.isBusy { ProgressView().controlSize(.small) }
            if let session = model.currentSession {
                let details = [session.listing.isSolid ? L("Solid") : nil, session.listing.method].compactMap { $0 }
                if !details.isEmpty { StatusPill(text: details.joined(separator: " · ")) }
                if session.headersEncrypted || session.listing.hasEncryptedEntries {
                    StatusPill(text: L("Encrypted"), symbol: "lock.fill")
                }
                if model.isReadOnly { StatusPill(text: L("Read-only"), symbol: "lock.slash") }
            }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .padding(.horizontal, 12)
        .padding(.vertical, 5)
    }
}

private struct StatusPill: View {
    let text: String
    var symbol: String?

    var body: some View {
        HStack(spacing: 4) {
            if let symbol { Image(systemName: symbol).imageScale(.small) }
            Text(text)
        }
        .font(.caption)
        .padding(.horizontal, 8)
        .padding(.vertical, 2)
        .background(.quaternary, in: Capsule())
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
                let rows = model.visibleItems
                guard rows.indices.contains(row) else { return nil }
                let item = rows[row]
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
