import Combine
import Sparkle
import SwiftUI

/// Automatic updates via Sparkle. The feed URL and the public EdDSA key are in Info.plist
/// (SUFeedURL, SUPublicEDKey). Updates are checked at every start, once a day while running, and on request.
@MainActor
final class Updater: ObservableObject {
    static let shared = Updater()

    private static let log = UpdateLog()
    private let controller = SPUStandardUpdaterController(startingUpdater: true, updaterDelegate: Updater.log, userDriverDelegate: nil)
    @Published private(set) var canCheck = false
    private var cancellable: AnyCancellable?

    private init() {
        cancellable = controller.updater.publisher(for: \.canCheckForUpdates)
            .sink { [weak self] in self?.canCheck = $0 }
        // Sparkle's own schedule only checks once a day and never on the very first launch.
        // Look for an update at every start as well (silent unless there is one).
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            guard let updater = self?.controller.updater, updater.automaticallyChecksForUpdates else { return }
            updater.checkForUpdatesInBackground()
        }
    }

    var automaticChecks: Bool {
        get { controller.updater.automaticallyChecksForUpdates }
        set { objectWillChange.send(); controller.updater.automaticallyChecksForUpdates = newValue }
    }

    func checkForUpdates() { controller.checkForUpdates(nil) }
}

/// Writes what the updater does to the system log (Console.app, filter "7zMac update").
private final class UpdateLog: NSObject, SPUUpdaterDelegate {
    func updater(_ updater: SPUUpdater, didFinishLoading appcast: SUAppcast) {
        NSLog("7zMac update: feed loaded, %d item(s)", appcast.items.count)
    }

    func updater(_ updater: SPUUpdater, didFindValidUpdate item: SUAppcastItem) {
        NSLog("7zMac update: found %@ (%@)", item.displayVersionString, item.versionString)
    }

    func updaterDidNotFindUpdate(_ updater: SPUUpdater, error: Error) {
        NSLog("7zMac update: no update – %@", error.localizedDescription)
    }

    func updater(_ updater: SPUUpdater, didAbortWithError error: Error) {
        NSLog("7zMac update: aborted – %@", String(describing: error))
    }
}
