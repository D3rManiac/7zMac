import CoreTransferable
import Foundation
import SevenZipKit
import UniformTypeIdentifiers

/// An item dragged out of an open archive. It is extracted to a temporary folder only when the
/// drop target (Finder, Mail …) asks for the file – a "file promise".
///
/// The extraction runs `7zz` directly and off the main thread: the drop target waits for the
/// file, so nothing here may depend on the user interface.
struct ArchiveDragItem: Transferable {
    let executable: URL
    let archive: URL
    let password: String?
    /// Path inside the archive.
    let path: String
    let name: String
    let isFolder: Bool

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .data) { item in
            SentTransferredFile(try item.extract(), allowAccessingOriginalFile: true)
        }
        .exportingCondition { !$0.isFolder }
        .suggestedFileName { $0.name }

        FileRepresentation(exportedContentType: .folder) { item in
            SentTransferredFile(try item.extract(), allowAccessingOriginalFile: true)
        }
        .exportingCondition { $0.isFolder }
        .suggestedFileName { $0.name }
    }

    /// Extracts the item and returns where it is. Blocks until 7zz has finished.
    func extract() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent("7zMac", isDirectory: true)
        let folder = base.appendingPathComponent("drag-\(UUID().uuidString.prefix(8))", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        var options = ExtractionOptions(destination: folder)
        options.overwrite = .overwrite
        var arguments = options.arguments(archive: archive, items: [path])
        // Always pass -p: without it 7zz would wait for a password on the terminal.
        arguments.insert("-p" + (password ?? ""), at: 3)

        let process = Process()
        process.executableURL = executable
        process.arguments = arguments
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try process.run()
        process.waitUntilExit()

        var relative = path
        while relative.hasSuffix("/") { relative.removeLast() }
        let result = folder.appendingPathComponent(relative)
        // Exit code 1 = warnings only; the file is there.
        guard process.terminationStatus <= 1, FileManager.default.fileExists(atPath: result.path) else {
            try? FileManager.default.removeItem(at: folder)
            throw CocoaError(.fileReadUnknown)
        }
        return result
    }
}
