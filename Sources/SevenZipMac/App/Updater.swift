import Combine
import Sparkle
import SwiftUI

/// Automatic updates via Sparkle. The feed URL and the public EdDSA key are in Info.plist
/// (SUFeedURL, SUPublicEDKey). Updates are checked at most once a day and on request.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: nil, userDriverDelegate: nil)
    @Published private(set) var canCheck = false
    private var cancellable: AnyCancellable?

    private init() {
        cancellable = controller.updater.publisher(for: \.canCheckForUpdates)
            .sink { [weak self] in self?.canCheck = $0 }
    }

    var automaticChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { objectWillChange.send(); controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() { controller.checkForUpdates(nil) }
}
