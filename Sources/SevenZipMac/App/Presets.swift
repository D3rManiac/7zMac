import Foundation
import SevenZipKit

/// A saved set of options for the "Add to Archive" dialog (never contains a password).
struct CompressionPreset: Codable, Identifiable, Equatable {
    var name: String
    var format: String
    var level: Int
    var method: String? = nil
    var dictionarySize: String? = nil
    var wordSize: Int? = nil
    var solidBlockSize: String? = nil
    var threads: Int? = nil
    var encryptFileNames = false
    var excludeMacMetadata = true
    var extraParameters = ""

    var id: String { name }

    /// Presets that ship with the app (names are translated when shown).
    static let builtIn: [CompressionPreset] = [
        CompressionPreset(name: "Smallest (7z, Ultra)", format: ArchiveFormat.sevenZip.rawValue, level: CompressionLevel.ultra.rawValue),
        CompressionPreset(name: "Fast (7z)", format: ArchiveFormat.sevenZip.rawValue, level: CompressionLevel.fast.rawValue),
        CompressionPreset(name: "Compatible (zip)", format: ArchiveFormat.zip.rawValue, level: CompressionLevel.normal.rawValue),
        CompressionPreset(name: "Private (7z, encrypted names)", format: ArchiveFormat.sevenZip.rawValue, level: CompressionLevel.normal.rawValue,
                          encryptFileNames: true),
    ]
}
