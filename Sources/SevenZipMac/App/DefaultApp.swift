import AppKit
import UniformTypeIdentifiers

/// Makes 7zMac the default app for the archive types it declares in Info.plist.
@MainActor
enum DefaultApp {
    static func setForArchives() {
        let documentTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        let identifiers = documentTypes.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        // Only concrete types macOS knows: unknown identifiers (e.g. deb, rpm without an app that
        // declares them) and the abstract "public.archive" can not get a default app.
        let types = Array(Set(identifiers)).sorted().compactMap { UTType($0) }
            .filter { $0.isDeclared && !$0.isDynamic && $0.preferredFilenameExtension != nil }
        guard !types.isEmpty else { return }
        Task {
            var done = 0
            var lastError: Error?
            for type in types {
                do {
                    try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
                    done += 1
                } catch {
                    lastError = error
                }
            }
            if done == 0, let lastError {
                showError(L("Default app"), lastError.localizedDescription)
            } else {
                let alert = NSAlert()
                alert.messageText = L("Default app")
                alert.informativeText = LF("7zMac now opens %d archive types (7z, zip, rar, tar …) when you double-click them in Finder.", done)
                alert.addButton(withTitle: L("OK"))
                alert.runModal()
            }
        }
    }
}
