import AppKit

/// File ▸ Split file… / Combine files… (plain byte splitting into name.001, name.002, …).
@MainActor
enum SplitCombine {
    static let presets = ["10M", "100M", "650M", "700M", "1000M", "4092M", "4480M"]

    static func parseSize(_ s: String) -> UInt64? {
        let t = s.trimmingCharacters(in: .whitespaces).uppercased()
        guard let last = t.last else { return nil }
        let mult: UInt64
        var number = t
        switch last {
        case "K": mult = 1 << 10; number.removeLast()
        case "M": mult = 1 << 20; number.removeLast()
        case "G": mult = 1 << 30; number.removeLast()
        case "B": mult = 1; number.removeLast()
        default: mult = 1
        }
        guard let n = UInt64(number.trimmingCharacters(in: .whitespaces)), n > 0 else { return nil }
        return n * mult
    }

    static func split(_ url: URL, parent: NSWindow?, done: @escaping () -> Void) {
        guard let text = askText(L("Split File"),
                                 message: LF("Split \"%@\" into volumes of size (e.g. 100M, 4092M, 1G):", url.lastPathComponent),
                                 defaultValue: "100M", ok: L("Split")),
              let volume = parseSize(text) else { return }
        let total = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { UInt64($0) } ?? 0
        let op = ArchiveOperation(title: L("Split File"), subject: url.lastPathComponent)
        op.totalBytes = total
        runBlocking(op: op, parent: parent, done: done) { progress, isCancelled in
            guard let input = try? FileHandle(forReadingFrom: url) else { throw CocoaError(.fileReadUnknown) }
            defer { try? input.close() }
            var index = 1
            var written: UInt64 = 0
            while written < total || (total == 0 && index == 1) {
                if isCancelled() { return }
                let out = URL(fileURLWithPath: url.path + String(format: ".%03d", index))
                FileManager.default.createFile(atPath: out.path, contents: nil)
                let handle = try FileHandle(forWritingTo: out)
                var inVolume: UInt64 = 0
                while inVolume < volume {
                    if isCancelled() { break }
                    let chunk = input.readData(ofLength: Int(min(4 << 20, volume - inVolume)))
                    if chunk.isEmpty { break }
                    handle.write(chunk)
                    inVolume += UInt64(chunk.count)
                    written += UInt64(chunk.count)
                    progress(total > 0 ? Double(written) / Double(total) * 100 : 100, out.lastPathComponent)
                }
                try handle.close()
                index += 1
                if inVolume == 0 { try? FileManager.default.removeItem(at: out); break }
            }
        }
    }

    static func combine(_ first: URL, parent: NSWindow?, done: @escaping () -> Void) {
        let ext = first.pathExtension
        guard ext.count == 3, ext.allSatisfy(\.isNumber) else {
            showError(L("Combine Files"), L("Select the first part of a split file (name.001)."), window: parent)
            return
        }
        let base = first.deletingPathExtension()
        var parts: [URL] = []
        var i = Int(ext) ?? 1
        while true {
            let part = URL(fileURLWithPath: base.path + String(format: ".%03d", i))
            guard FileManager.default.fileExists(atPath: part.path) else { break }
            parts.append(part)
            i += 1
        }
        guard !parts.isEmpty else { return }
        let target = uniqueURL(base)
        let total = parts.reduce(UInt64(0)) { $0 + UInt64((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        guard confirm(L("Combine Files"),
                      LF("Combine %d parts into \"%@\"?", parts.count, target.lastPathComponent), ok: L("Combine")) else { return }
        let op = ArchiveOperation(title: L("Combine Files"), subject: target.lastPathComponent)
        op.totalBytes = total
        runBlocking(op: op, parent: parent, done: done) { progress, isCancelled in
            FileManager.default.createFile(atPath: target.path, contents: nil)
            let out = try FileHandle(forWritingTo: target)
            defer { try? out.close() }
            var written: UInt64 = 0
            for part in parts {
                let input = try FileHandle(forReadingFrom: part)
                defer { try? input.close() }
                while true {
                    if isCancelled() { return }
                    let chunk = input.readData(ofLength: 4 << 20)
                    if chunk.isEmpty { break }
                    out.write(chunk)
                    written += UInt64(chunk.count)
                    progress(total > 0 ? Double(written) / Double(total) * 100 : 100, part.lastPathComponent)
                }
            }
        }
    }

    /// Runs file work on a background thread with a progress window.
    private static func runBlocking(op: ArchiveOperation, parent: NSWindow?, done: @escaping () -> Void,
                                    work: @escaping (_ progress: @escaping (Double, String) -> Void, _ isCancelled: @escaping () -> Bool) throws -> Void) {
        let flag = CancelFlag()
        op.cancelHandler = { flag.set() }
        let window = PanelPresenter.present(title: op.title, parent: parent, asSheet: false) { _ in
            ProgressDialogView(operation: op)
        }
        DispatchQueue.global(qos: .userInitiated).async {
            var failure: Error?
            do {
                try work({ pct, file in
                    DispatchQueue.main.async {
                        op.percent = pct
                        op.currentFile = file
                    }
                }, { flag.isSet })
            } catch {
                failure = error
            }
            DispatchQueue.main.async {
                op.finish()
                window.orderOut(nil)
                window.close()
                if let failure { showError(op.title, failure.localizedDescription) }
                done()
            }
        }
    }
}

private final class CancelFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var value = false
    func set() { lock.lock(); value = true; lock.unlock() }
    var isSet: Bool { lock.lock(); defer { lock.unlock() }; return value }
}
