import Foundation

/// A folder or file inside an archive. Folders that only exist implicitly
/// (an entry `a/b/c.txt` without separate entries for `a` and `a/b`) are
/// created automatically so the archive can be browsed like a disk.
public final class ArchiveNode {
    public let name: String
    /// Path inside the archive using `/` as separator, without leading slash.
    public let path: String
    public internal(set) var isFolder: Bool
    public internal(set) var entry: ArchiveEntry?
    public internal(set) var children: [String: ArchiveNode] = [:]
    public internal(set) weak var parent: ArchiveNode?

    // Aggregated values (for folders: sum over everything below).
    public internal(set) var totalSize: UInt64 = 0
    public internal(set) var totalPackedSize: UInt64 = 0
    public internal(set) var fileCount = 0
    public internal(set) var folderCount = 0

    init(name: String, path: String, isFolder: Bool) {
        self.name = name
        self.path = path
        self.isFolder = isFolder
    }

    public var sortedChildren: [ArchiveNode] {
        children.values.sorted { a, b in
            if a.isFolder != b.isFolder { return a.isFolder }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }

    public var size: UInt64? { isFolder ? totalSize : entry?.size }
    public var packedSize: UInt64? { isFolder ? totalPackedSize : entry?.packedSize }
    public var modified: Date? { entry?.modified }

    /// All file and folder paths at and below this node (used for selections).
    public func allDescendantPaths() -> [String] {
        var result = [path]
        for c in children.values { result += c.allDescendantPaths() }
        return result
    }
}

public final class ArchiveTree {
    public let root: ArchiveNode
    public private(set) var entryCount = 0

    public init(entries: [ArchiveEntry], fallbackName: String = "[Content]") {
        root = ArchiveNode(name: "", path: "", isFolder: true)
        for var entry in entries {
            let components = ArchiveTree.components(of: entry.path)
            if components.isEmpty {
                entry.path = fallbackName
                insert(entry, components: [fallbackName])
            } else {
                insert(entry, components: components)
            }
        }
        aggregate(root)
    }

    /// Splits an archive path into clean components (no empty parts, no `.` / `..`).
    public static func components(of path: String) -> [String] {
        path.replacingOccurrences(of: "\\", with: "/")
            .split(separator: "/", omittingEmptySubsequences: true)
            .map(String.init)
            .filter { $0 != "." && $0 != ".." }
    }

    public static func normalize(_ path: String) -> String {
        components(of: path).joined(separator: "/")
    }

    private func insert(_ entry: ArchiveEntry, components: [String]) {
        entryCount += 1
        var node = root
        for (i, name) in components.enumerated() {
            let isLast = i == components.count - 1
            let path = components[0...i].joined(separator: "/")
            if let existing = node.children[name] {
                if isLast {
                    existing.entry = entry
                    existing.isFolder = existing.isFolder || entry.isFolder
                }
                node = existing
            } else {
                let child = ArchiveNode(name: name, path: path, isFolder: isLast ? entry.isFolder : true)
                if isLast { child.entry = entry }
                child.parent = node
                node.children[name] = child
                node = child
            }
        }
    }

    @discardableResult
    private func aggregate(_ node: ArchiveNode) -> (UInt64, UInt64, Int, Int) {
        guard node.isFolder else {
            return (node.entry?.size ?? 0, node.entry?.packedSize ?? 0, 1, 0)
        }
        var size: UInt64 = 0, packed: UInt64 = 0, files = 0, folders = 0
        for child in node.children.values {
            let (s, p, f, d) = aggregate(child)
            size += s; packed += p; files += f; folders += d
            if child.isFolder { folders += 1 }
        }
        node.totalSize = size
        node.totalPackedSize = packed
        node.fileCount = files
        node.folderCount = folders
        return (size, packed, files, folders)
    }

    public func node(at path: String) -> ArchiveNode? {
        var node = root
        for name in ArchiveTree.components(of: path) {
            guard let next = node.children[name] else { return nil }
            node = next
        }
        return node
    }
}
