import Foundation

/// One item inside an archive, as reported by `7zz l -slt`.
public struct ArchiveEntry: Hashable {
    public var path: String
    public var isFolder: Bool
    public var size: UInt64?
    public var packedSize: UInt64?
    public var modified: Date?
    public var created: Date?
    public var accessed: Date?
    public var attributes: String?
    public var isEncrypted: Bool
    public var crc: String?
    public var method: String?
    public var comment: String?
    /// All raw key/value pairs, for the properties window.
    public var raw: [String: String]

    public init(path: String, isFolder: Bool = false, size: UInt64? = nil, packedSize: UInt64? = nil,
                modified: Date? = nil, created: Date? = nil, accessed: Date? = nil,
                attributes: String? = nil, isEncrypted: Bool = false, crc: String? = nil,
                method: String? = nil, comment: String? = nil, raw: [String: String] = [:]) {
        self.path = path
        self.isFolder = isFolder
        self.size = size
        self.packedSize = packedSize
        self.modified = modified
        self.created = created
        self.accessed = accessed
        self.attributes = attributes
        self.isEncrypted = isEncrypted
        self.crc = crc
        self.method = method
        self.comment = comment
        self.raw = raw
    }
}

/// The result of listing an archive.
public struct ArchiveListing {
    /// Archive-level properties in the order 7-Zip printed them (Type, Method, Solid, ...).
    public var properties: [(key: String, value: String)]
    public var entries: [ArchiveEntry]

    public init(properties: [(key: String, value: String)] = [], entries: [ArchiveEntry] = []) {
        self.properties = properties
        self.entries = entries
    }

    public func property(_ key: String) -> String? {
        properties.last { $0.key == key }?.value
    }

    public var type: String? { property("Type") }
    public var physicalSize: UInt64? { property("Physical Size").flatMap { UInt64($0) } }
    public var method: String? { property("Method") }
    public var isSolid: Bool { property("Solid") == "+" }
    public var hasEncryptedEntries: Bool { entries.contains { $0.isEncrypted } }
}

public enum ArchiveListingParser {
    /// Parses the output of `7zz l -slt <archive>` (with or without `-ba`).
    public static func parse(_ text: String) -> ArchiveListing {
        var listing = ArchiveListing()
        var inEntries = false
        var current: [String: String] = [:]
        var sawHeaderSeparator = false

        func flush() {
            if let path = current["Path"] {
                listing.entries.append(makeEntry(path: path, fields: current))
            }
            current = [:]
        }

        // With -ba there is no "----------" separator: everything is entries.
        let hasSeparator = text.contains("\n----------\n") || text.hasPrefix("----------\n")
        if !hasSeparator { inEntries = true }

        for rawLine in text.components(separatedBy: "\n") {
            let line = rawLine.hasSuffix("\r") ? String(rawLine.dropLast()) : rawLine
            if !inEntries {
                if line == "--" { sawHeaderSeparator = true; continue }
                if line == "----------" { inEntries = true; continue }
                if sawHeaderSeparator, let (k, v) = keyValue(line) {
                    listing.properties.append((k, v))
                }
                continue
            }
            if line.isEmpty { flush(); continue }
            guard let (k, v) = keyValue(line) else { continue }
            if k == "Path", current["Path"] != nil { flush() }
            current[k] = v
        }
        flush()
        return listing
    }

    static func keyValue(_ line: String) -> (String, String)? {
        guard let r = line.range(of: " = ") else {
            // "Key =" with empty value
            if line.hasSuffix(" =") {
                let key = String(line.dropLast(2))
                return key.isEmpty || key.contains("  ") ? nil : (key, "")
            }
            return nil
        }
        let key = String(line[..<r.lowerBound])
        guard !key.isEmpty, !key.hasPrefix(" "), key.count < 40 else { return nil }
        return (key, String(line[r.upperBound...]))
    }

    static func makeEntry(path: String, fields f: [String: String]) -> ArchiveEntry {
        let attributes = f["Attributes"]
        let isFolder = f["Folder"] == "+" || (attributes?.hasPrefix("D") ?? false)
        return ArchiveEntry(
            path: path,
            isFolder: isFolder,
            size: f["Size"].flatMap { UInt64($0) },
            packedSize: f["Packed Size"].flatMap { UInt64($0) },
            modified: f["Modified"].flatMap(parseDate),
            created: f["Created"].flatMap(parseDate),
            accessed: f["Accessed"].flatMap(parseDate),
            attributes: attributes?.trimmingCharacters(in: .whitespaces).nilIfEmpty,
            isEncrypted: f["Encrypted"] == "+",
            crc: f["CRC"]?.nilIfEmpty,
            method: f["Method"]?.nilIfEmpty,
            comment: f["Comment"]?.nilIfEmpty,
            raw: f
        )
    }

    private static func makeFormatters(_ zone: TimeZone) -> [DateFormatter] {
        ["yyyy-MM-dd HH:mm:ss", "yyyy-MM-dd HH:mm"].map { fmt in
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = zone
            df.dateFormat = fmt
            return df
        }
    }

    private static let localFormatters = makeFormatters(.current)
    private static let utcFormatters = makeFormatters(TimeZone(identifier: "UTC")!)

    /// Parses `2026-12-09 11:29:43.6281012` (fraction optional) as local time, or
    /// `2026-12-09 10:29:43.6281012Z` (output of `-slmu`) as UTC.
    public static func parseDate(_ s: String) -> Date? {
        var trimmed = s.trimmingCharacters(in: .whitespaces)
        let isUTC = trimmed.hasSuffix("Z")
        if isUTC { trimmed.removeLast() }
        guard !trimmed.isEmpty else { return nil }
        var base = trimmed
        var fraction = 0.0
        if let dot = trimmed.lastIndex(of: "."), trimmed.distance(from: trimmed.startIndex, to: dot) >= 19 {
            base = String(trimmed[..<dot])
            fraction = Double("0" + trimmed[dot...]) ?? 0
        }
        for df in isUTC ? utcFormatters : localFormatters {
            if let d = df.date(from: base) { return d.addingTimeInterval(fraction) }
        }
        return nil
    }
}

extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}
