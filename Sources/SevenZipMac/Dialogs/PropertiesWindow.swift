import AppKit
import SevenZipKit
import SwiftUI

/// File ▸ Properties (⌘I): details about files on disk or about an archive and its items.
@MainActor
enum PropertiesWindow {
    static func showFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        Task {
            let total = await Ops.totalSize(of: urls)
            var rows: [(String, String)] = []
            if urls.count == 1, let url = urls.first {
                let v = try? url.resourceValues(forKeys: [.localizedTypeDescriptionKey, .creationDateKey,
                                                          .contentModificationDateKey, .contentAccessDateKey,
                                                          .isDirectoryKey])
                rows.append((L("Name"), url.lastPathComponent))
                rows.append((L("Folder"), url.deletingLastPathComponent().path))
                rows.append((L("Kind"), v?.localizedTypeDescription ?? ""))
                rows.append((L("Size"), "\(Fmt.size(total)) (\(Fmt.bytes(total)) \(L("bytes")))"))
                if v?.isDirectory == true {
                    let (files, folders) = count(url)
                    rows.append((L("Files"), "\(files)"))
                    rows.append((L("Folders"), "\(folders)"))
                }
                rows.append((L("Modified"), Fmt.date(v?.contentModificationDate)))
                rows.append((L("Created"), Fmt.date(v?.creationDate)))
                rows.append((L("Accessed"), Fmt.date(v?.contentAccessDate)))
            } else {
                rows.append((L("Items"), "\(urls.count)"))
                rows.append((L("Folder"), urls[0].deletingLastPathComponent().path))
                rows.append((L("Size"), "\(Fmt.size(total)) (\(Fmt.bytes(total)) \(L("bytes")))"))
            }
            let title = urls.count == 1 ? urls[0].lastPathComponent : LF("%d items", urls.count)
            InfoWindow.show(title: L("Properties") + " – " + title, width: 460, height: 320) {
                PropertiesView(sections: [(L("General"), rows)])
            }
        }
    }

    static func showArchive(session: ArchiveSession, selected: [BrowserItem]) {
        var sections: [(String, [(String, String)])] = []
        let root = session.tree.root
        var archiveRows: [(String, String)] = [
            (L("Path"), session.displayPath),
            (L("Files"), "\(root.fileCount)"),
            (L("Folders"), "\(root.folderCount)"),
            (L("Size"), "\(Fmt.size(root.totalSize)) (\(Fmt.bytes(root.totalSize)) \(L("bytes")))"),
            (L("Packed Size"), Fmt.size(root.totalPackedSize)),
        ]
        if let physical = session.listing.physicalSize, root.totalSize > 0 {
            let ratio = Double(physical) / Double(root.totalSize) * 100
            archiveRows.append((L("Ratio"), String(format: "%.0f%%", ratio)))
        }
        for (k, v) in session.listing.properties where k != "Path" && !v.isEmpty {
            archiveRows.append((k, v))
        }
        archiveRows.append((L("Encrypted names"), session.headersEncrypted ? L("Yes") : L("No")))
        archiveRows.append((L("Read-only"), session.isReadOnly ? L("Yes") : L("No")))
        sections.append((L("Archive"), archiveRows))

        for item in selected.prefix(20) {
            guard let node = session.tree.node(at: item.id) else { continue }
            var rows: [(String, String)] = [(L("Path"), node.path)]
            if node.isFolder {
                rows.append((L("Files"), "\(node.fileCount)"))
                rows.append((L("Folders"), "\(node.folderCount)"))
                rows.append((L("Size"), Fmt.bytes(node.totalSize)))
                rows.append((L("Packed Size"), Fmt.bytes(node.totalPackedSize)))
            }
            if let entry = node.entry {
                let skip: Set<String> = ["Path"]
                for key in entry.raw.keys.sorted() where !skip.contains(key) {
                    let value = entry.raw[key] ?? ""
                    if !value.isEmpty { rows.append((key, value)) }
                }
            }
            sections.append((item.name, rows))
        }
        InfoWindow.show(title: L("Properties") + " – " + session.displayName, width: 480, height: 420) {
            PropertiesView(sections: sections)
        }
    }

    private static func count(_ url: URL) -> (Int, Int) {
        var files = 0, folders = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        while let f = e?.nextObject() as? URL {
            if (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { folders += 1 } else { files += 1 }
        }
        return (files, folders)
    }
}

struct PropertiesView: View {
    let sections: [(String, [(String, String)])]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                ForEach(Array(sections.enumerated()), id: \.offset) { _, section in
                    VStack(alignment: .leading, spacing: 6) {
                        Text(section.0).font(.headline)
                        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 12, verticalSpacing: 4) {
                            ForEach(Array(section.1.enumerated()), id: \.offset) { _, row in
                                GridRow {
                                    Text(row.0).foregroundStyle(.secondary).gridColumnAlignment(.trailing)
                                    Text(row.1).textSelection(.enabled).lineLimit(3)
                                }
                            }
                        }
                    }
                    Divider()
                }
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
