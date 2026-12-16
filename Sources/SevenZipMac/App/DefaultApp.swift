import AppKit
import UniformTypeIdentifiers

/// Makes 7zMac the default app for the archive types it declares in Info.plist.
@MainActor
enum DefaultApp {
    static func setForArchives() {
        let documentTypes = Bundle.main.object(forInfoDictionaryKey: "CFBundleDocumentTypes") as? [[String: Any]] ?? []
        let identifiers = documentTypes.flatMap { $0["LSItemContentTypes"] as? [String] ?? [] }
        let types = Array(Set(identifiers)).sorted().compactMap { UTType($0) }
        guard !types.isEmpty else { return }
        Task {
            var lastError: Error?
            for type in types {
                do {
                    try await NSWorkspace.shared.setDefaultApplication(at: Bundle.main.bundleURL, toOpen: type)
                } catch {
                    lastError = error
                }
            }
            if let lastError { showError(L("Default app"), lastError.localizedDescription) }
        }
    }
}
