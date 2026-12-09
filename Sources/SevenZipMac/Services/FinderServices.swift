import AppKit
import SevenZipKit

/// Finder integration: right-click ▸ Quick Actions / Services ▸ "7zMac: …".
/// The entries are declared in Info.plist (NSServices); macOS calls these methods.
@MainActor
final class FinderServices: NSObject {
    static let shared = FinderServices()

    private func urls(from pboard: NSPasteboard) -> [URL] {
        (pboard.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL]) ?? []
    }

    @objc func openArchive(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        OpenRouter.shared.open(urls(from: pboard))
        NSApp.activate(ignoringOtherApps: true)
    }

    @objc func addToArchive(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let files = urls(from: pboard)
        guard !files.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        AddToArchiveDialog.present(sources: files, parent: nil)
    }

    @objc func compressTo7z(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        quickCompress(urls(from: pboard), format: .sevenZip)
    }

    @objc func compressToZip(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        quickCompress(urls(from: pboard), format: .zip)
    }

    @objc func extractFiles(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let files = urls(from: pboard)
        guard !files.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        ExtractDialog.presentForFiles(files, parent: nil)
    }

    @objc func extractHere(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        quickExtract(urls(from: pboard), toSubfolder: false)
    }

    @objc func extractToFolder(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        quickExtract(urls(from: pboard), toSubfolder: true)
    }

    @objc func testArchive(_ pboard: NSPasteboard, userData: String?, error: AutoreleasingUnsafeMutablePointer<NSString?>) {
        let files = urls(from: pboard)
        NSApp.activate(ignoringOtherApps: true)
        Task { for f in files { _ = await Ops.test(f, parent: nil) } }
    }

    // MARK: -

    private func quickCompress(_ files: [URL], format: ArchiveFormat) {
        guard let first = files.first else { return }
        NSApp.activate(ignoringOtherApps: true)
        let dir = first.deletingLastPathComponent()
        let base = files.count == 1
            ? (first.isDirectoryOnDisk ? first.lastPathComponent : first.deletingPathExtension().lastPathComponent)
            : L("Archive")
        var options = CompressionOptions(archiveURL: uniqueURL(dir.appendingPathComponent(base + "." + format.fileExtension)))
        options.format = format
        options.level = AppSettings.shared.defaultLevel
        options.excludeMacMetadata = AppSettings.shared.excludeMacMetadata
        Task { _ = await Ops.compress(files, options: options, parent: nil) }
    }

    private func quickExtract(_ files: [URL], toSubfolder: Bool) {
        guard !files.isEmpty else { return }
        NSApp.activate(ignoringOtherApps: true)
        Task {
            for archive in files {
                let dir = archive.deletingLastPathComponent()
                var options = ExtractionOptions(destination: toSubfolder ? dir.appendingPathComponent(archive.archiveBaseName) : dir)
                options.overwrite = AppSettings.shared.defaultOverwrite
                await Ops.extract(archive, options: options, parent: nil)
            }
        }
    }
}
