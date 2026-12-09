import AppKit
import SevenZipKit

/// Files opened from inside an archive are extracted to a temp folder.
/// When such a file is changed in another app, we offer to put it back into
/// the archive – like the Windows 7-Zip File Manager does.
@MainActor
final class EditWatcher {
    static let shared = EditWatcher()

    private struct Entry {
        let file: URL
        let innerPath: String
        let session: ArchiveSession
        var modified: Date?
    }

    private var entries: [Entry] = []
    private var isChecking = false

    private init() {
        NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { EditWatcher.shared.check() }
        }
    }

    func watch(file: URL, innerPath: String, session: ArchiveSession) {
        let date = (try? file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate
        entries.append(Entry(file: file, innerPath: innerPath, session: session, modified: date))
    }

    func check() {
        guard !isChecking else { return }
        isChecking = true
        defer { isChecking = false }
        for i in entries.indices {
            let e = entries[i]
            guard let now = (try? e.file.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate,
                  let before = e.modified, now > before else { continue }
            entries[i].modified = now
            if e.session.isReadOnly {
                showError(L("File was modified"),
                          LF("\"%@\" was changed, but the archive \"%@\" can not be updated.", e.file.lastPathComponent, e.session.displayName))
                continue
            }
            let ok = confirm(L("File was modified"),
                             LF("\"%@\" was modified in another program. Do you want to update it in the archive \"%@\"?",
                                e.file.lastPathComponent, e.session.displayName),
                             ok: L("Update"))
            if ok {
                let folder = (e.innerPath as NSString).deletingLastPathComponent
                let file = e.file
                let session = e.session
                Task { _ = await Ops.add([file], to: folder, in: session, parent: nil) }
            }
        }
    }
}
