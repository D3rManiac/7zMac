import Foundation

// MARK: - Formats

/// Archive formats 7-Zip can *create*.
public enum ArchiveFormat: String, CaseIterable, Identifiable, Codable {
    case sevenZip = "7z"
    case zip
    case tar
    case tarGz = "tar.gz"
    case tarXz = "tar.xz"
    case tarBz2 = "tar.bz2"
    case gzip
    case bzip2
    case xz
    case wim

    public var id: String { rawValue }

    public var displayName: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .tarGz: return "tar.gz"
        case .tarXz: return "tar.xz"
        case .tarBz2: return "tar.bz2"
        case .gzip: return "gzip"
        case .bzip2: return "bzip2"
        case .xz: return "xz"
        case .wim: return "wim"
        }
    }

    public var fileExtension: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .tarGz: return "tar.gz"
        case .tarXz: return "tar.xz"
        case .tarBz2: return "tar.bz2"
        case .gzip: return "gz"
        case .bzip2: return "bz2"
        case .xz: return "xz"
        case .wim: return "wim"
        }
    }

    /// The `-t` type switch value for 7zz.
    public var typeSwitch: String {
        switch self {
        case .sevenZip: return "7z"
        case .zip: return "zip"
        case .tar: return "tar"
        case .tarGz, .gzip: return "gzip"
        case .tarXz, .xz: return "xz"
        case .tarBz2, .bzip2: return "bzip2"
        case .wim: return "wim"
        }
    }

    /// Two-step formats: first a tar stream, then compressed.
    public var isTarPipeline: Bool { [.tarGz, .tarXz, .tarBz2].contains(self) }

    /// Formats that can only compress a single file (gzip, bzip2, xz).
    public var isSingleFileOnly: Bool { [.gzip, .bzip2, .xz].contains(self) }

    public var supportsPassword: Bool { self == .sevenZip || self == .zip }
    public var supportsHeaderEncryption: Bool { self == .sevenZip }
    public var supportsSolid: Bool { self == .sevenZip }
    public var supportsCompressionLevel: Bool { self != .tar && self != .wim }
    /// Formats that can be updated in place (add / delete / rename inside the archive).
    public var supportsUpdate: Bool { [.sevenZip, .zip, .tar, .wim].contains(self) }

    public var methods: [CompressionMethod] {
        switch self {
        case .sevenZip: return [.lzma2, .lzma, .ppmd, .bzip2, .deflate]
        case .zip: return [.deflate, .deflate64, .bzip2, .lzma, .ppmd]
        case .gzip, .tarGz: return [.deflate]
        case .bzip2, .tarBz2: return [.bzip2]
        case .xz, .tarXz: return [.lzma2]
        case .tar, .wim: return []
        }
    }

    /// Detects the format from an archive file name.
    public static func from(fileName: String) -> ArchiveFormat? {
        let lower = fileName.lowercased()
        if lower.hasSuffix(".tar.gz") || lower.hasSuffix(".tgz") { return .tarGz }
        if lower.hasSuffix(".tar.xz") || lower.hasSuffix(".txz") { return .tarXz }
        if lower.hasSuffix(".tar.bz2") || lower.hasSuffix(".tbz2") || lower.hasSuffix(".tbz") { return .tarBz2 }
        switch (lower as NSString).pathExtension {
        case "7z": return .sevenZip
        case "zip": return .zip
        case "tar": return .tar
        case "gz": return .gzip
        case "bz2": return .bzip2
        case "xz": return .xz
        case "wim": return .wim
        default: return nil
        }
    }
}

public enum CompressionMethod: String, CaseIterable, Identifiable, Codable {
    case lzma2 = "LZMA2"
    case lzma = "LZMA"
    case ppmd = "PPMd"
    case bzip2 = "BZip2"
    case deflate = "Deflate"
    case deflate64 = "Deflate64"
    public var id: String { rawValue }
}

public enum CompressionLevel: Int, CaseIterable, Identifiable, Codable {
    case store = 0, fastest = 1, fast = 3, normal = 5, maximum = 7, ultra = 9
    public var id: Int { rawValue }

    public var englishName: String {
        switch self {
        case .store: return "Store"
        case .fastest: return "Fastest"
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .maximum: return "Maximum"
        case .ultra: return "Ultra"
        }
    }
}

public enum UpdateMode: String, CaseIterable, Identifiable, Codable {
    case addAndReplace, updateAndAdd, freshen, synchronize
    public var id: String { rawValue }
}

public enum PathMode: String, CaseIterable, Identifiable, Codable {
    case relative, full, absolute
    public var id: String { rawValue }
}

public enum ZipEncryption: String, CaseIterable, Identifiable, Codable {
    case aes256 = "AES256"
    case zipCrypto = "ZipCrypto"
    public var id: String { rawValue }
}

// MARK: - Compression options

public struct CompressionOptions: Equatable {
    public var archiveURL: URL
    public var format: ArchiveFormat = .sevenZip
    public var level: CompressionLevel = .normal
    public var method: CompressionMethod? = nil
    /// e.g. "64m"; nil = 7-Zip default.
    public var dictionarySize: String? = nil
    /// e.g. 64; nil = default.
    public var wordSize: Int? = nil
    /// e.g. "4g", "off" (non-solid), "e" (solid per extension); nil = default.
    public var solidBlockSize: String? = nil
    /// nil = automatic.
    public var threads: Int? = nil
    /// e.g. "100m"; nil = no splitting.
    public var volumeSize: String? = nil
    public var updateMode: UpdateMode = .addAndReplace
    public var pathMode: PathMode = .relative
    public var password: String = ""
    public var encryptFileNames = false
    public var zipEncryption: ZipEncryption = .aes256
    public var deleteAfterCompression = false
    public var storeSymlinksAsLinks = false
    public var excludeMacMetadata = true
    /// Extra free-form switches typed by the user ("Parameters" field).
    public var extraParameters: String = ""

    public init(archiveURL: URL) {
        self.archiveURL = archiveURL
    }

    /// Switches shared by all compression invocations (without command and archive name).
    public func switches(forInnerTar: Bool = false) -> [String] {
        var a: [String] = []
        let fmt = format
        a.append("-t" + (forInnerTar ? "tar" : fmt.typeSwitch))

        if !forInnerTar {
            if fmt.supportsCompressionLevel { a.append("-mx=\(level.rawValue)") }
            if let method, fmt.methods.contains(method), level != .store {
                switch fmt {
                case .zip: a.append("-mm=\(method.rawValue)")
                case .sevenZip: a.append("-m0=\(method.rawValue)")
                default: break
                }
            }
            if let dictionarySize, !dictionarySize.isEmpty, level != .store, fmt != .tar, fmt != .wim {
                switch fmt {
                case .sevenZip:
                    if method == .ppmd { a.append("-m0=PPMd:mem=\(dictionarySize)") }
                    else { a.append("-md=\(dictionarySize)") }
                case .zip:
                    if method == .ppmd { a.append("-mmem=\(dictionarySize)") }
                    else if method == .lzma || method == .bzip2 { a.append("-md=\(dictionarySize)") }
                default:
                    a.append("-md=\(dictionarySize)")
                }
            }
            if let wordSize, level != .store {
                switch fmt {
                case .sevenZip:
                    if method == .ppmd { a.append("-mo=\(wordSize)") } else { a.append("-mfb=\(wordSize)") }
                case .zip:
                    if method == .ppmd { a.append("-mo=\(wordSize)") } else { a.append("-mfb=\(wordSize)") }
                default: break
                }
            }
            if fmt.supportsSolid, let solidBlockSize, !solidBlockSize.isEmpty {
                a.append(solidBlockSize == "off" ? "-ms=off" : "-ms=\(solidBlockSize)")
            }
            if let threads { a.append("-mmt=\(threads)") }
            if fmt.supportsPassword, !password.isEmpty {
                // The password itself is answered on stdin so it never shows up in `ps`.
                a.append("-p")
                if fmt == .sevenZip && encryptFileNames { a.append("-mhe=on") }
                if fmt == .zip { a.append("-mem=\(zipEncryption.rawValue)") }
            }
            if let volumeSize, !volumeSize.isEmpty, !fmt.isTarPipeline { a.append("-v\(volumeSize)") }
        }

        if !(fmt.isTarPipeline && !forInnerTar) {
            switch pathMode {
            case .relative: break
            case .full: a.append("-spf2")
            case .absolute: a.append("-spf")
            }
            if storeSymlinksAsLinks { a.append("-snl") }
            if excludeMacMetadata {
                a += ["-xr!.DS_Store", "-xr!._*", "-xr!__MACOSX", "-xr!.Spotlight-V100", "-xr!.Trashes", "-xr!.fseventsd"]
            }
            if deleteAfterCompression && !fmt.isTarPipeline { a.append("-sdel") }
        }
        if !forInnerTar {
            a += Self.splitParameters(extraParameters)
        }
        return a
    }

    /// The command (`a` / `u`) and update switches.
    public var commandAndUpdateSwitches: [String] {
        switch updateMode {
        case .addAndReplace: return ["a"]
        case .updateAndAdd: return ["u"]
        case .freshen: return ["u", "-ur0"]
        case .synchronize: return ["u", "-up0"]
        }
    }

    /// Splits a parameter string at whitespace, honouring "double quotes".
    public static func splitParameters(_ s: String) -> [String] {
        var result: [String] = []
        var current = ""
        var inQuotes = false
        for ch in s {
            if ch == "\"" { inQuotes.toggle(); continue }
            if ch.isWhitespace && !inQuotes {
                if !current.isEmpty { result.append(current); current = "" }
            } else {
                current.append(ch)
            }
        }
        if !current.isEmpty { result.append(current) }
        return result
    }
}

// MARK: - Extraction options

public enum OverwriteMode: String, CaseIterable, Identifiable, Codable {
    case ask, overwrite, skip, renameNew, renameExisting
    public var id: String { rawValue }

    /// The 7zz switch; `.ask` is resolved by the app before running 7zz.
    public var switchValue: String {
        switch self {
        case .ask, .overwrite: return "-aoa"
        case .skip: return "-aos"
        case .renameNew: return "-aou"
        case .renameExisting: return "-aot"
        }
    }
}

public enum ExtractPathMode: String, CaseIterable, Identifiable, Codable {
    case full, none, absolute
    public var id: String { rawValue }
}

public struct ExtractionOptions: Equatable {
    public var destination: URL
    public var pathMode: ExtractPathMode = .full
    public var overwrite: OverwriteMode = .ask
    public var eliminateRootDuplication = false
    public var password: String = ""

    public init(destination: URL) {
        self.destination = destination
    }

    public func arguments(archive: URL, items: [String] = []) -> [String] {
        var a = [pathMode == .none ? "e" : "x", archive.path, "-o" + destination.path]
        a.append(overwrite.switchValue)
        if pathMode == .absolute { a.append("-spf") }
        if eliminateRootDuplication { a.append("-spe") }
        a += SevenZipArgs.common
        if !items.isEmpty {
            a.append("-spd") // file names are literal, not wildcards
            a.append("--")
            a += items
        }
        return a
    }
}

public enum SevenZipArgs {
    /// Switches appended to every command: progress to stdout, UTF-8 console, assume "yes".
    public static let common = ["-bsp1", "-bb0", "-sccUTF-8", "-y"]
}
