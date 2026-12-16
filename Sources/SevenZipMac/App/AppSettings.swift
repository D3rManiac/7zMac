import AppKit
import Foundation
import SevenZipKit
import SwiftUI

/// User preferences (Tools ▸ Options in the Windows version).
final class AppSettings: ObservableObject {
    static let shared = AppSettings()

    private let defaults = UserDefaults.standard

    @Published var customSevenZipPath: String { didSet { defaults.set(customSevenZipPath, forKey: "customSevenZipPath"); SevenZip.bannerCache = nil } }
    @Published var showHiddenFiles: Bool { didSet { defaults.set(showHiddenFiles, forKey: "showHiddenFiles") } }
    @Published var openArchivesInside: Bool { didSet { defaults.set(openArchivesInside, forKey: "openArchivesInside") } }
    @Published var revealAfterExtract: Bool { didSet { defaults.set(revealAfterExtract, forKey: "revealAfterExtract") } }
    @Published var confirmDelete: Bool { didSet { defaults.set(confirmDelete, forKey: "confirmDelete") } }
    @Published var defaultFormat: ArchiveFormat { didSet { defaults.set(defaultFormat.rawValue, forKey: "defaultFormat") } }
    @Published var defaultLevel: CompressionLevel { didSet { defaults.set(defaultLevel.rawValue, forKey: "defaultLevel") } }
    @Published var excludeMacMetadata: Bool { didSet { defaults.set(excludeMacMetadata, forKey: "excludeMacMetadata") } }
    @Published var defaultOverwrite: OverwriteMode { didSet { defaults.set(defaultOverwrite.rawValue, forKey: "defaultOverwrite") } }
    @Published var showToolbarLabels: Bool { didSet { defaults.set(showToolbarLabels, forKey: "showToolbarLabels") } }
    @Published var favorites: [String] { didSet { defaults.set(favorites, forKey: "favorites") } }
    @Published var archiveHistory: [String] { didSet { defaults.set(archiveHistory, forKey: "archiveHistory") } }

    @Published var recentArchives: [String] { didSet { defaults.set(recentArchives, forKey: "recentArchives") } }
    @Published var presets: [CompressionPreset] {
        didSet { defaults.set(try? JSONEncoder().encode(presets), forKey: "compressionPresets") }
    }

    private init() {
        defaults.register(defaults: [
            "showHiddenFiles": false,
            "openArchivesInside": true,
            "revealAfterExtract": false,
            "confirmDelete": true,
            "defaultFormat": ArchiveFormat.sevenZip.rawValue,
            "defaultLevel": CompressionLevel.normal.rawValue,
            "excludeMacMetadata": true,
            "defaultOverwrite": OverwriteMode.ask.rawValue,
            "showToolbarLabels": true,
        ])
        customSevenZipPath = defaults.string(forKey: "customSevenZipPath") ?? ""
        showHiddenFiles = defaults.bool(forKey: "showHiddenFiles")
        openArchivesInside = defaults.bool(forKey: "openArchivesInside")
        revealAfterExtract = defaults.bool(forKey: "revealAfterExtract")
        confirmDelete = defaults.bool(forKey: "confirmDelete")
        defaultFormat = ArchiveFormat(rawValue: defaults.string(forKey: "defaultFormat") ?? "") ?? .sevenZip
        defaultLevel = CompressionLevel(rawValue: defaults.integer(forKey: "defaultLevel")) ?? .normal
        excludeMacMetadata = defaults.bool(forKey: "excludeMacMetadata")
        defaultOverwrite = OverwriteMode(rawValue: defaults.string(forKey: "defaultOverwrite") ?? "") ?? .ask
        showToolbarLabels = defaults.bool(forKey: "showToolbarLabels")
        favorites = defaults.stringArray(forKey: "favorites") ?? []
        archiveHistory = defaults.stringArray(forKey: "archiveHistory") ?? []
        recentArchives = defaults.stringArray(forKey: "recentArchives") ?? []
        presets = defaults.data(forKey: "compressionPresets").flatMap { try? JSONDecoder().decode([CompressionPreset].self, from: $0) } ?? []
    }

    /// Remembers an opened archive for File ▸ Open Recent (and the Dock menu).
    func noteRecent(_ url: URL) {
        NSDocumentController.shared.noteNewRecentDocumentURL(url)
        var r = recentArchives.filter { $0 != url.path }
        r.insert(url.path, at: 0)
        recentArchives = Array(r.prefix(10))
    }

    /// Remembers archive paths typed/used in the "Add to archive" dialog.
    func rememberArchive(_ path: String) {
        var h = archiveHistory.filter { $0 != path }
        h.insert(path, at: 0)
        archiveHistory = Array(h.prefix(15))
    }
}
