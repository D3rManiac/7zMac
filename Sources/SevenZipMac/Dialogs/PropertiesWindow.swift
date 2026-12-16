import AppKit
import SevenZipKit
import SwiftUI

/// File ▸ Properties (⌘I): details about files on disk or about an archive and its items.
@MainActor
enum PropertiesWindow {
    static func showFiles(_ urls: [URL]) {
        guard !urls.isEmpty else { return }
        let single = urls.count == 1 ? urls[0] : nil
        let v = try? single?.resourceValues(forKeys: [.localizedTypeDescriptionKey, .creationDateKey,
                                                      .contentModificationDateKey, .contentAccessDateKey,
                                                      .isDirectoryKey])
        let isDirectory = v?.isDirectory == true

        // The window appears at once; sizes and counts of big folders are filled in when they are known.
        func rows(total: UInt64?, counts: (Int, Int)?) -> [(String, String)] {
            let size = total.map { "\(Fmt.size($0)) (\(Fmt.bytes($0)) \(L("bytes")))" } ?? L("Calculating…")
            var rows: [(String, String)] = []
            if let url = single {
                rows.append((L("Name"), url.lastPathComponent))
                rows.append((L("Folder"), url.deletingLastPathComponent().path))
                rows.append((L("Kind"), v?.localizedTypeDescription ?? ""))
                rows.append((L("Size"), size))
                if isDirectory {
                    rows.append((L("Files"), counts.map { "\($0.0)" } ?? L("Calculating…")))
                    rows.append((L("Folders"), counts.map { "\($0.1)" } ?? L("Calculating…")))
                }
                rows.append((L("Modified"), Fmt.date(v?.contentModificationDate)))
                rows.append((L("Created"), Fmt.date(v?.creationDate)))
                rows.append((L("Accessed"), Fmt.date(v?.contentAccessDate)))
            } else {
                rows.append((L("Items"), "\(urls.count)"))
                rows.append((L("Folder"), urls[0].deletingLastPathComponent().path))
                rows.append((L("Size"), size))
            }
            return rows
        }

        let model = PropertiesModel(sections: [(L("General"), rows(total: nil, counts: nil))])
        let title = single?.lastPathComponent ?? LF("%d items", urls.count)
        InfoWindow.show(title: L("Properties") + " – " + title, width: 460, height: 320) {
            LivePropertiesView(model: model)
        }
        Task {
            // Both walk the folder tree – off the main thread, or the app freezes on big folders.
            async let total = Ops.totalSize(of: urls)
            async let counts: (Int, Int)? = isDirectory && single != nil
                ? Task.detached(priority: .utility) { count(single!) }.value : nil
            let (t, c) = await (total, counts)
            model.sections = [(L("General"), rows(total: t, counts: c))]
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

    private nonisolated static func count(_ url: URL) -> (Int, Int) {
        var files = 0, folders = 0
        let e = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey])
        while let f = e?.nextObject() as? URL {
            if (try? f.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true { folders += 1 } else { files += 1 }
        }
        return (files, folders)
    }
}

@MainActor
final class PropertiesModel: ObservableObject {
    @Published var sections: [(String, [(String, String)])]
    init(sections: [(String, [(String, String)])]) { self.sections = sections }
}

struct LivePropertiesView: View {
    @ObservedObject var model: PropertiesModel
    var body: some View { PropertiesView(sections: model.sections) }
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
