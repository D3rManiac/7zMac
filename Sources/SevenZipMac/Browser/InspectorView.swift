import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

/// Right column of a browser window: details of the selected item, or of the current
/// folder, plus the properties of the open archive. Replaces the technical table columns.
struct InspectorView: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                let selected = model.selectedItems
                if selected.count == 1 {
                    ItemDetails(model: model, item: selected[0])
                } else if selected.count > 1 {
                    MultipleDetails(model: model, items: selected)
                } else {
                    LocationDetails(model: model)
                }
                if let session = model.currentSession {
                    Divider()
                    ArchiveDetails(session: session, readOnly: model.isReadOnly)
                }
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

// MARK: - One item

private struct ItemDetails: View {
    @ObservedObject var model: BrowserModel
    let item: BrowserItem

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Header(icon: icon, title: item.name, subtitle: kind)

            if let saved = item.savedFraction {
                RatioCard(saved: saved, from: item.size, to: item.packedSize)
            }

            DetailGrid(rows: rows)

            HStack {
                Button(L("Open")) { model.open(item) }
                if model.isInArchive {
                    Button(L("Extract…")) { model.extractAction() }
                } else {
                    Button(L("Show in Finder")) { model.revealInFinder() }
                }
            }
            .controlSize(.regular)
            .frame(maxWidth: .infinity)
        }
    }

    private var icon: NSImage {
        if let url = item.url { return FileKinds.icon(forFile: url) }
        return FileKinds.icon(forName: item.name, isFolder: item.isFolder)
    }

    private var kind: String {
        if !item.kind.isEmpty { return item.kind }
        if item.isFolder { return L("Folder") }
        let ext = (item.name as NSString).pathExtension
        return UTType(filenameExtension: ext)?.localizedDescription ?? L("File")
    }

    private var rows: [(String, String, Bool)] {
        var r: [(String, String, Bool)] = []
        func add(_ label: String, _ value: String, mono: Bool = false) {
            if !value.isEmpty { r.append((label, value, mono)) }
        }
        add(L("Size"), sizeText(item.size))
        if model.isInArchive {
            if let p = item.packedSize, p > 0 { add(L("Packed Size"), sizeText(p)) }
            add(L("Method"), item.method)
            add(L("CRC"), item.crc, mono: true)
        }
        add(L("Modified"), Fmt.date(item.modified))
        add(L("Created"), Fmt.date(item.created))
        add(L("Attributes"), item.attributes, mono: true)
        if model.isInArchive && !item.isFolder { add(L("Encrypted"), item.encrypted ? L("Yes") : L("No")) }
        add(L("Comment"), item.comment)
        return r
    }

    private func sizeText(_ bytes: UInt64?) -> String {
        guard let bytes else { return "" }
        return bytes < 1000 ? Fmt.size(bytes) : "\(Fmt.size(bytes)) (\(Fmt.bytes(bytes)))"
    }
}

// MARK: - Several items

private struct MultipleDetails: View {
    @ObservedObject var model: BrowserModel
    let items: [BrowserItem]

    var body: some View {
        let size = items.reduce(UInt64(0)) { $0 + ($1.size ?? 0) }
        let packed = items.reduce(UInt64(0)) { $0 + ($1.packedSize ?? 0) }
        VStack(alignment: .leading, spacing: 16) {
            Header(icon: NSWorkspace.shared.icon(for: .item), title: LF("%d object(s) selected", items.count),
                   subtitle: Fmt.size(size))
            if model.isInArchive, items.allSatisfy(\.hasOwnPackedSize), packed > 0, size > 0, packed < size {
                RatioCard(saved: 1 - Double(packed) / Double(size), from: size, to: packed)
            }
            if model.isInArchive {
                Button(L("Extract…")) { model.extractAction() }
                    .frame(maxWidth: .infinity)
            }
        }
    }
}

// MARK: - Nothing selected

private struct LocationDetails: View {
    @ObservedObject var model: BrowserModel

    var body: some View {
        Header(icon: icon, title: model.title, subtitle: model.subtitle)
    }

    private var icon: NSImage {
        if let session = model.rootSession, model.currentArchiveFolder.isEmpty { return FileKinds.icon(forFile: session.fileURL) }
        if let url = model.currentFolderURL { return FileKinds.icon(forFile: url) }
        return NSWorkspace.shared.icon(for: .folder)
    }
}

// MARK: - Archive

private struct ArchiveDetails: View {
    let session: ArchiveSession
    let readOnly: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Archive").uppercased())
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
            DetailGrid(rows: rows)
        }
    }

    private var rows: [(String, String, Bool)] {
        let listing = session.listing
        let root = session.tree.root
        let files = root.fileCount
        let folders = root.folderCount
        var r: [(String, String, Bool)] = []
        if let type = listing.type { r.append((L("Type"), type, false)) }
        if let physical = listing.physicalSize { r.append((L("Archive size"), Fmt.size(physical), false)) }
        if let unpacked = session.tree.node(at: "")?.size { r.append((L("Unpacked"), Fmt.size(unpacked), false)) }
        r.append((L("Contents"), LF("%d files, %d folders", files, folders), false))
        if let method = listing.method { r.append((L("Method"), method, false)) }
        if listing.property("Solid") != nil { r.append((L("Solid"), listing.isSolid ? L("Yes") : L("No"), false)) }
        let encryption = session.headersEncrypted ? L("Names and contents")
            : listing.hasEncryptedEntries ? L("Contents") : L("No")
        r.append((L("Encrypted"), encryption, false))
        if readOnly { r.append((L("Read-only"), L("Yes"), false)) }
        return r
    }
}

// MARK: - Building blocks

private struct Header: View {
    let icon: NSImage
    let title: String
    let subtitle: String

    var body: some View {
        VStack(spacing: 6) {
            Image(nsImage: icon)
                .resizable()
                .frame(width: 64, height: 64)
            Text(title)
                .font(.headline)
                .multilineTextAlignment(.center)
                .lineLimit(3)
                .textSelection(.enabled)
            if !subtitle.isEmpty {
                Text(subtitle)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        }
        .frame(maxWidth: .infinity)
    }
}

/// "89 % smaller – 12.5 KB → 1.4 KB" with a ring.
private struct RatioCard: View {
    let saved: Double
    let from: UInt64?
    let to: UInt64?

    var body: some View {
        HStack(spacing: 12) {
            Gauge(value: saved) { EmptyView() }
                .gaugeStyle(.accessoryCircularCapacity)
                .tint(Color.accentColor)
                .scaleEffect(0.8)
                .frame(width: 44, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(LF("%@ smaller", Fmt.percent(saved)))
                    .font(.title3.weight(.bold))
                Text(LF("%@ → %@", Fmt.size(from), Fmt.size(to)))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 10))
    }
}

private struct DetailGrid: View {
    let rows: [(String, String, Bool)]

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 6) {
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                GridRow {
                    Text(row.0)
                        .foregroundStyle(.secondary)
                        .gridColumnAlignment(.trailing)
                    Text(row.1)
                        .font(row.2 ? .system(.callout, design: .monospaced) : .callout)
                        .textSelection(.enabled)
                        .lineLimit(3)
                }
            }
        }
        .font(.callout)
    }
}
