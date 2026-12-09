import AppKit
import SevenZipKit
import SwiftUI

@main
struct SevenZipMacApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup(id: "browser", for: String.self) { $path in
            BrowserWindow(initialPath: path)
        }
        .defaultSize(width: 1100, height: 640)
        // Opening files is handled by OpenRouter – SwiftUI must not create extra windows for it.
        .handlesExternalEvents(matching: [])
        .commands { AppCommands() }

        Window(L("Benchmark"), id: "benchmark") {
            BenchmarkView()
        }
        .defaultSize(width: 720, height: 460)
        .handlesExternalEvents(matching: [])

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationWillFinishLaunching(_ notification: Notification) {
        // Don't restore the windows of the previous session.
        UserDefaults.standard.register(defaults: ["NSQuitAlwaysKeepsWindows": false])
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Files that arrive until now were the reason the app was started (Finder double-click …).
        DispatchQueue.main.async { MainActor.assumeIsolated { OpenRouter.shared.isLaunching = false } }
        NSApp.servicesProvider = FinderServices.shared
        NSUpdateDynamicServices()
        _ = EditWatcher.shared
        DeveloperSnapshot.startIfRequested()
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        MainActor.assumeIsolated {
            OpenRouter.shared.open(urls)
        }
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func applicationWillTerminate(_ notification: Notification) {
        // Remove temp files of opened nested archives / edited files.
        let tmp = FileManager.default.temporaryDirectory.appendingPathComponent("7zMac", isDirectory: true)
        try? FileManager.default.removeItem(at: tmp)
    }
}

/// Opens files from Finder (double-click, "Open With", Dock, Services, ⌘O).
///
/// An archive is listed – and unlocked with its password if necessary – *before* any window
/// is shown. Only when that worked, a window appears, directly showing the archive.
/// If the user cancels the password prompt, nothing is shown at all (and if the app was
/// started just for this file, it quits again).
@MainActor
final class OpenRouter {
    static let shared = OpenRouter()
    private static let tokenPrefix = "open:"

    static func isToken(_ value: String) -> Bool { value.hasPrefix(tokenPrefix) }

    /// True until `applicationDidFinishLaunching` has run.
    var isLaunching = true
    /// Finder started the app to open documents.
    private var launchedWithDocuments = false
    /// `openWindow` action of SwiftUI, captured from the first window.
    var openWindow: ((String) -> Void)?

    private var queue: [URL] = []
    private var isProcessing = false
    private var receivedDocuments = false
    /// Unlocked locations waiting for a window.
    private var ready: [BrowserLocation] = []
    /// Locations handed to new windows (claimed by `BrowserWindow.init`).
    private var prepared: [String: BrowserLocation] = [:]
    /// An untouched plain window that may be reused for the next file.
    private weak var pristine: BrowserModel?
    /// The window SwiftUI creates automatically at launch – kept invisible while we unlock the file.
    private var hiddenLaunchWindow: NSWindow?
    private var launchWindowSeen = false

    // MARK: Windows

    func claim(_ value: String?) -> BrowserLocation? {
        guard let value, Self.isToken(value) else { return nil }
        return prepared.removeValue(forKey: value)
    }

    func windowAppeared(_ model: BrowserModel, window: NSWindow, isPlainWindow: Bool) {
        guard isPlainWindow else { return }
        if launchedWithDocuments && !launchWindowSeen {
            // The automatic launch window: invisible until the archive is open.
            hide(window)
        }
        launchWindowSeen = true
        pristine = model
        deliverReady()
        finishLaunchIfIdle()
    }

    // MARK: Opening

    func open(_ urls: [URL]) {
        receivedDocuments = true
        if isLaunching && !urls.isEmpty {
            launchedWithDocuments = true
            // The automatic launch window may already exist – hide it until the file is open.
            if let model = pristine, model.isPristine, let window = model.window, hiddenLaunchWindow == nil {
                hide(window)
            }
        }
        queue += urls
        processQueue()
    }

    private func processQueue() {
        guard !isProcessing, !queue.isEmpty else { return }
        isProcessing = true
        let url = queue.removeFirst()
        Task { @MainActor in
            if let location = await self.prepare(url) {
                self.ready.append(location)
                self.deliverReady()
            }
            self.isProcessing = false
            if self.queue.isEmpty {
                self.finishLaunchIfIdle()
            } else {
                self.processQueue()
            }
        }
    }

    /// Lists the archive (asking for the password if needed). nil = cancelled or failed.
    private func prepare(_ url: URL) async -> BrowserLocation? {
        if url.isDirectoryOnDisk && !url.isPackageOnDisk {
            return .fileSystem(url)
        }
        NSApp.activate(ignoringOtherApps: true)
        switch await Ops.list(url, displayName: url.lastPathComponent, password: nil) {
        case let .success(listed):
            NSDocumentController.shared.noteNewRecentDocumentURL(url)
            let session = ArchiveSession(fileURL: url, displayPath: url.path, parent: nil, listed: listed, temporaryFolder: nil)
            return .archive(session, folder: "")
        case let .failure(error):
            if case let .notAnArchive(message) = error {
                showError(LF("Can not open file \"%@\" as archive", url.lastPathComponent), message)
            }
            return nil
        }
    }

    private func deliverReady() {
        while !ready.isEmpty {
            if let model = pristine, model.isPristine, let window = model.window,
               window.isVisible || window === hiddenLaunchWindow {
                pristine = nil
                model.navigate(to: ready.removeFirst(), recordHistory: false)
                reveal(window)
            } else if let openWindow {
                let token = Self.tokenPrefix + UUID().uuidString
                prepared[token] = ready.removeFirst()
                openWindow(token)
            } else {
                return // no window yet – the first one picks it up in windowAppeared
            }
        }
    }

    private func hide(_ window: NSWindow) {
        window.alphaValue = 0
        window.ignoresMouseEvents = true
        hiddenLaunchWindow = window
    }

    private func reveal(_ window: NSWindow) {
        if window === hiddenLaunchWindow {
            hiddenLaunchWindow = nil
            window.alphaValue = 1
            window.ignoresMouseEvents = false
        }
        window.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    /// Nothing could be opened (password cancelled, not an archive): drop the invisible launch
    /// window, and quit if the app was only started for this file.
    private func finishLaunchIfIdle() {
        guard receivedDocuments, !isProcessing, queue.isEmpty, ready.isEmpty,
              let hidden = hiddenLaunchWindow else { return }
        hiddenLaunchWindow = nil
        hidden.close()
        DispatchQueue.main.async {
            let visible = NSApp.windows.contains { $0.isVisible && $0.alphaValue > 0 && !($0 is NSPanel) }
            if !visible { NSApp.terminate(nil) }
        }
    }
}
