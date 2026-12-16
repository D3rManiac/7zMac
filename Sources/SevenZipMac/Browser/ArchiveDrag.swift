import AppKit
import Foundation
import SevenZipKit
import UniformTypeIdentifiers

/// An item dragged out of an open archive. It is extracted only when the drop target
/// (Finder, Mail …) asks for the file – a "file promise".
///
/// The extraction runs `7zz` directly and off the main thread: the drop target waits for the
/// file, so nothing here may depend on the user interface.
struct ArchiveDragItem {
    let executable: URL
    let archive: URL
    let password: String?
    /// Path inside the archive.
    let path: String
    let name: String
    let isFolder: Bool

    /// The `drag-…` folder an extracted item lives in.
    func temporaryFolder(of extracted: URL) -> URL {
        var url = extracted
        while !url.lastPathComponent.hasPrefix("drag-"), url.pathComponents.count > 1 { url.deleteLastPathComponent() }
        return url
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

/// Starts drags out of the archive table.
///
/// SwiftUI's `Table` can only put data or existing file URLs on the drag pasteboard, and Finder
/// accepts neither for files that do not exist yet. So when the table is about to start its own
/// drag (it asks for the row's item provider), an AppKit dragging session with
/// `NSFilePromiseProvider`s is started instead – one promise per selected row.
@MainActor
final class ArchiveDragSource: NSObject, NSDraggingSource, NSFilePromiseProviderDelegate {
    /// Returns the drag items for the given row indexes of the table (nil = not an archive).
    var itemsForRows: ((IndexSet) -> [ArchiveDragItem])?
    weak var window: NSWindow?
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .userInitiated
        return q
    }()

    /// Called by the table for the row under the mouse. Starts an AppKit dragging session
    /// with file promises instead of SwiftUI's own drag. Returns false if no drag was started.
    ///
    /// SwiftUI asks for the item provider on the mouse-down already, before anything is
    /// dragged. A session started right then does not always see the mouse-up of a quick
    /// click, keeps waiting and swallows the next click elsewhere in the window (1.0.4/1.0.5:
    /// the sidebar did not react after a click in an archive). So wait here, like AppKit views
    /// do in mouseDown, until the mouse is really dragged – or released, then it was a click.
    func beginDrag(row: Int) -> Bool {
        guard let window, let down = NSApp.currentEvent, down.window === window else { return false }
        let event = down   // the session is started from the mouse-down, as AppKit expects
        switch down.type {
        case .leftMouseDragged:
            break
        case .leftMouseDown:
            let start = down.locationInWindow
            while true {
                guard let next = window.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) else { return false }
                if next.type == .leftMouseUp {
                    // A click: hand the mouse-up back to the table.
                    NSApp.postEvent(next, atStart: true)
                    return false
                }
                let p = next.locationInWindow
                if abs(p.x - start.x) > 3 || abs(p.y - start.y) > 3 { break }
            }
        default:
            return false
        }
        guard let table = tableView(at: down.locationInWindow, in: window) else { return false }

        // Drag the whole selection if the row is part of it, else only this row.
        let rows = table.selectedRowIndexes.contains(row) ? table.selectedRowIndexes : IndexSet(integer: row)
        guard let items = itemsForRows?(rows), !items.isEmpty else { return false }
        let origin = table.convert(event.locationInWindow, from: nil)
        let draggingItems = items.enumerated().map { index, item in
            let type: UTType = item.isFolder ? .folder
                : (UTType(filenameExtension: (item.name as NSString).pathExtension) ?? .data)
            let provider = NSFilePromiseProvider(fileType: type.identifier, delegate: self)
            provider.userInfo = item
            let dragging = NSDraggingItem(pasteboardWriter: provider)
            let icon = NSWorkspace.shared.icon(for: type)
            let offset = CGFloat(min(index, 4)) * 4
            dragging.setDraggingFrame(NSRect(x: origin.x - 16 + offset, y: origin.y - 16 + offset, width: 32, height: 32), contents: icon)
            return dragging
        }
        table.beginDraggingSession(with: draggingItems, event: event, source: self)
        return true
    }

    private func tableView(at point: NSPoint, in window: NSWindow) -> NSTableView? {
        var view = window.contentView?.hitTest(point)
        while let v = view {
            if let table = v as? NSTableView { return table }
            view = v.superview
        }
        return nil
    }

    // MARK: NSDraggingSource

    nonisolated func draggingSession(_ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext) -> NSDragOperation {
        .copy
    }

    /// The dragging session takes the mouse-up, but the table is still tracking the mouse-down
    /// that started the drag and would take the next click's mouse-up instead. Give it one.
    nonisolated func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        Task { @MainActor in
            guard let window = self.window,
                  let up = NSEvent.mouseEvent(with: .leftMouseUp, location: window.mouseLocationOutsideOfEventStream,
                                              modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                              windowNumber: window.windowNumber, context: nil, eventNumber: 0,
                                              clickCount: 1, pressure: 0) else { return }
            NSApp.postEvent(up, atStart: true)
        }
    }

    // MARK: NSFilePromiseProviderDelegate

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, fileNameForType fileType: String) -> String {
        (filePromiseProvider.userInfo as? ArchiveDragItem)?.name ?? "file"
    }

    nonisolated func operationQueue(for filePromiseProvider: NSFilePromiseProvider) -> OperationQueue {
        queue
    }

    nonisolated func filePromiseProvider(_ filePromiseProvider: NSFilePromiseProvider, writePromiseTo url: URL,
                                         completionHandler: @escaping (Error?) -> Void) {
        do {
            guard let item = filePromiseProvider.userInfo as? ArchiveDragItem else { throw CocoaError(.fileReadUnknown) }
            let extracted = try item.extract()
            defer { try? FileManager.default.removeItem(at: item.temporaryFolder(of: extracted)) }
            try FileManager.default.moveItem(at: extracted, to: url)
            completionHandler(nil)
        } catch {
            completionHandler(error)
        }
    }
}
