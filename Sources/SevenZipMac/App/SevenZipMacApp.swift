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
        .commands { AppCommands() }

        Window(L("Benchmark"), id: "benchmark") {
            BenchmarkView()
        }
        .defaultSize(width: 720, height: 460)

        Settings {
            SettingsView()
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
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

/// Routes "open this archive" requests (Finder double-click, Open With, Dock drop)
/// to a browser window: reuses an untouched window or opens a new one.
@MainActor
final class OpenRouter: ObservableObject {
    static let shared = OpenRouter()

    var openWindow: ((String) -> Void)?
    private var pending: [URL] = []
    private weak var pristine: BrowserModel?

    func registerPristine(_ model: BrowserModel) {
        if !pending.isEmpty {
            let first = pending.removeFirst()
            model.navigate(toPath: first.path)
            flush()
        } else {
            pristine = model
        }
    }

    func open(_ urls: [URL]) {
        pending += urls
        flush()
    }

    private func flush() {
        while !pending.isEmpty {
            let url = pending.removeFirst()
            if let model = pristine, model.isPristine {
                pristine = nil
                model.navigate(toPath: url.path)
                model.window?.makeKeyAndOrderFront(nil)
            } else if let openWindow {
                openWindow(url.path)
            } else {
                pending.insert(url, at: 0)
                return
            }
        }
    }
}
