import AppKit
import SwiftUI

/// Left column of a browser window: favorite folders, recently opened archives, volumes
/// and a drop zone that creates a new archive.
struct SidebarView: View {
    @ObservedObject var model: BrowserModel
    @ObservedObject private var settings = AppSettings.shared
    @State private var dropTargeted = false

    private struct Entry: Identifiable {
        var id: String { path }
        let path: String
        let name: String
        let symbol: String
        var isCustomFavorite = false
    }

    /// Not a `List`: its table view tracks the mouse itself and swallowed the mouse-up, so
    /// clicks on rows got lost. Plain buttons in a scroll view always receive the click – also
    /// on the row that is already highlighted (the open archive, while browsing its folders).
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 1) {
                section(L("Favorites"), favorites)
                if !recents.isEmpty { section(L("Recent Archives"), recents) }
                section(L("Locations"), locations)
            }
            .padding(.horizontal, 10)
            .padding(.bottom, 8)
        }
        .safeAreaInset(edge: .bottom) { dropZone }
    }

    @ViewBuilder
    private func section(_ title: String, _ entries: [Entry]) -> some View {
        Text(title)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.tertiary)
            .padding(.horizontal, 8)
            .padding(.top, 12)
            .padding(.bottom, 4)
        ForEach(entries) { row($0) }
    }

    private func row(_ entry: Entry) -> some View {
        Button { activate(entry) } label: {
            HStack(spacing: 7) {
                Image(systemName: entry.symbol)
                    .frame(width: 20)
                    .foregroundStyle(.secondary)
                Text(entry.name).lineLimit(1).truncationMode(.middle)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 6).fill(entry.path == currentPath ? Color.primary.opacity(0.12) : .clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(entry.path)
        .contextMenu {
            Button(L("Show in Finder")) { NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)]) }
            if entry.isCustomFavorite {
                Button(L("Remove from Favorites")) { settings.favorites.removeAll { $0 == entry.path } }
            }
        }
    }

    // MARK: Entries

    private var favorites: [Entry] {
        let fm = FileManager.default
        func dir(_ d: FileManager.SearchPathDirectory, _ symbol: String) -> Entry? {
            guard let url = fm.urls(for: d, in: .userDomainMask).first else { return nil }
            return Entry(path: url.path, name: fm.displayName(atPath: url.path), symbol: symbol)
        }
        let home = fm.homeDirectoryForCurrentUser
        var list: [Entry] = [Entry(path: home.path, name: fm.displayName(atPath: home.path), symbol: "house")]
        list += [dir(.desktopDirectory, "menubar.dock.rectangle"), dir(.documentDirectory, "doc"),
                 dir(.downloadsDirectory, "arrow.down.circle")].compactMap { $0 }
        list.append(Entry(path: "/Applications", name: fm.displayName(atPath: "/Applications"), symbol: "square.grid.2x2"))
        let standard = Set(list.map(\.path))
        for path in settings.favorites where !standard.contains(path) {
            list.append(Entry(path: path, name: (path as NSString).lastPathComponent, symbol: "folder", isCustomFavorite: true))
        }
        return list
    }

    private var recents: [Entry] {
        settings.recentArchives
            .filter { FileManager.default.fileExists(atPath: $0) }
            .prefix(6)
            .map { Entry(path: $0, name: ($0 as NSString).lastPathComponent, symbol: "archivebox") }
    }

    private var locations: [Entry] {
        let keys: [URLResourceKey] = [.volumeLocalizedNameKey, .volumeIsRemovableKey, .volumeIsInternalKey]
        let volumes = FileManager.default.mountedVolumeURLs(includingResourceValuesForKeys: keys, options: [.skipHiddenVolumes]) ?? []
        return volumes.map { url in
            let v = try? url.resourceValues(forKeys: Set(keys))
            let internalDisk = v?.volumeIsInternal ?? (url.path == "/")
            return Entry(path: url.path, name: v?.volumeLocalizedName ?? url.lastPathComponent,
                         symbol: internalDisk ? "internaldrive" : "externaldrive")
        }
    }

    /// The highlighted row: the archive opened from disk, or the current folder.
    private var currentPath: String? {
        model.rootSession?.fileURL.path ?? model.currentFolderURL?.standardizedFileURL.path
    }

    private func activate(_ entry: Entry) {
        if let root = model.rootSession, root.fileURL.path == entry.path {
            // Already open: back to the top of the archive.
            if model.currentSession !== root || !model.currentArchiveFolder.isEmpty {
                model.navigate(to: .archive(root, folder: ""))
            }
        } else if entry.path != model.currentFolderURL?.standardizedFileURL.path {
            model.navigate(toPath: entry.path)
        }
    }

    // MARK: Drop zone

    private var dropZone: some View {
        VStack(spacing: 6) {
            Image(systemName: "square.and.arrow.down.on.square")
                .font(.title2)
            Text(L("Drop files here to create an archive"))
                .font(.caption)
                .multilineTextAlignment(.center)
        }
        .foregroundStyle(dropTargeted ? Color.accentColor : .secondary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 10)
                .strokeBorder(dropTargeted ? Color.accentColor : Color.secondary.opacity(0.5),
                              style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                .background(RoundedRectangle(cornerRadius: 10).fill(dropTargeted ? Color.accentColor.opacity(0.08) : .clear))
        )
        .padding(10)
        .onDrop(of: [.fileURL], isTargeted: $dropTargeted) { providers in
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
            group.notify(queue: .main) {
                if !urls.isEmpty { AddToArchiveDialog.present(sources: urls, parent: model.window) }
            }
            return true
        }
    }
}
