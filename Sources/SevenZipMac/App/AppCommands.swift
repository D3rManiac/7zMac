import AppKit
import SevenZipKit
import SwiftUI

/// The menu bar: File, Edit, View, Favorites, Tools, Help – like the 7-Zip File Manager.
struct AppCommands: Commands {
    @FocusedObject private var model: BrowserModel?
    @Environment(\.openWindow) private var openWindow
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var updater = Updater.shared

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button(L("About 7zMac")) { AboutPanel.show() }
            Button(L("Check for Updates…")) { updater.checkForUpdates() }
                .disabled(!updater.canCheck)
        }

        CommandGroup(replacing: .newItem) {
            Button(L("New Window")) { openWindow(id: "browser", value: FileManager.default.homeDirectoryForCurrentUser.path) }
                .keyboardShortcut("n")
            Button(L("Open Archive…")) { openArchivePanel() }
                .keyboardShortcut("o")
            Menu(L("Open Recent")) {
                ForEach(settings.recentArchives.filter { FileManager.default.fileExists(atPath: $0) }, id: \.self) { path in
                    Button((path as NSString).lastPathComponent) { OpenRouter.shared.open([URL(fileURLWithPath: path)]) }
                }
                Divider()
                Button(L("Clear Menu")) {
                    settings.recentArchives = []
                    NSDocumentController.shared.clearRecentDocuments(nil)
                }
            }
            .disabled(settings.recentArchives.isEmpty)
        }

        CommandGroup(after: .newItem) {
            Divider()
            Button(L("Open")) { model?.openSelection() }
                .keyboardShortcut(.downArrow, modifiers: .command)
                .disabled(model?.selection.isEmpty ?? true)
            Button(L("Open Inside")) { model?.openSelection(inside: true) }
                .keyboardShortcut(.pageDown, modifiers: .command)
                .disabled(model?.selection.isEmpty ?? true)
            Button(L("Open Outside")) { model?.openSelection(outside: true) }
                .keyboardShortcut(.return, modifiers: [.command, .shift])
                .disabled(model?.selection.isEmpty ?? true)
            Divider()
            Button(L("Rename…")) { model?.renameAction() }
                .keyboardShortcut("r", modifiers: [.command, .shift])
                .disabled(model?.selection.count != 1)
            Button(L("Copy To…")) { model?.copyAction(move: false) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF5FunctionKey)!)), modifiers: [])
                .disabled(model?.selection.isEmpty ?? true)
            Button(L("Move To…")) { model?.copyAction(move: true) }
                .keyboardShortcut(KeyEquivalent(Character(UnicodeScalar(NSF6FunctionKey)!)), modifiers: [])
                .disabled(model?.selection.isEmpty ?? true)
            Button(L("Delete")) { model?.deleteAction() }
                .keyboardShortcut(.delete, modifiers: .command)
                .disabled(model?.selection.isEmpty ?? true)
            Divider()
            Button(L("Split File…")) { model?.splitAction() }.disabled(model?.isInArchive ?? true)
            Button(L("Combine Files…")) { model?.combineAction() }.disabled(model?.isInArchive ?? true)
            Divider()
            Button(L("Properties")) { model?.infoAction() }
                .keyboardShortcut("i")
            Menu(L("CRC SHA")) {
                ForEach(Ops.HashAlgorithm.allCases) { alg in
                    Button(alg.displayName) { model?.hashAction(alg) }
                }
            }
            .disabled(model?.selection.isEmpty ?? true)
            Divider()
            Button(L("Create Folder…")) { model?.newFolderAction() }
                .keyboardShortcut("n", modifiers: [.command, .shift])
            Button(L("Create File…")) { model?.newFileAction() }
                .disabled(model?.isInArchive ?? true)
            Divider()
            Button(L("Show in Finder")) { model?.revealInFinder() }
                .keyboardShortcut("r", modifiers: [.command, .option])
        }

        CommandGroup(after: .pasteboard) {
            Divider()
            Button(L("Deselect All")) { model?.deselectAll() }
                .keyboardShortcut("a", modifiers: [.command, .shift])
            Button(L("Invert Selection")) { model?.invertSelection() }
                .keyboardShortcut("i", modifiers: [.command, .shift])
            Button(L("Select…")) { model?.selectByMask(select: true) }
                .keyboardShortcut("=", modifiers: .command)
            Button(L("Deselect…")) { model?.selectByMask(select: false) }
                .keyboardShortcut("-", modifiers: .command)
            Divider()
            Button(L("Copy Path")) { model?.copyPathAction() }
                .keyboardShortcut("c", modifiers: [.command, .option])
        }

        CommandGroup(before: .toolbar) {
            Button(L("Refresh")) { model?.refreshKeepingSelection() }
                .keyboardShortcut("r")
            Button(L("Up One Level")) { model?.goUp() }
                .keyboardShortcut(.upArrow, modifiers: .command)
            Button(L("Back")) { model?.goBack() }
                .keyboardShortcut("[")
            Button(L("Forward")) { model?.goForward() }
                .keyboardShortcut("]")
            Button(L("Go to Path…")) { model?.isEditingPath = true }
                .keyboardShortcut("g", modifiers: [.command, .shift])
            Divider()
            Toggle(L("Show Hidden Files"), isOn: $settings.showHiddenFiles)
                .keyboardShortcut(".", modifiers: [.command, .shift])
            Toggle(L("Show Toolbar Labels"), isOn: $settings.showToolbarLabels)
            Divider()
        }

        CommandMenu(L("Favorites")) {
            Button(L("Add Folder to Favorites")) { model?.addCurrentToFavorites() }
                .keyboardShortcut("d")
                .disabled(model?.currentFolderURL == nil)
            Divider()
            ForEach(Array(settings.favorites.enumerated()), id: \.offset) { index, path in
                if index < 9 {
                    Button(path) { model?.navigate(toPath: path) }
                        .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: [.command, .option])
                } else {
                    Button(path) { model?.navigate(toPath: path) }
                }
            }
            if !settings.favorites.isEmpty {
                Divider()
                Button(L("Clear Favorites")) { settings.favorites = [] }
            }
        }

        CommandMenu(L("Tools")) {
            Button(L("Add to Archive…")) { model?.addAction() }
                .keyboardShortcut("a", modifiers: [.command, .option])
            Button(L("Extract…")) { model?.extractAction() }
                .keyboardShortcut("e", modifiers: [.command, .option])
            Button(L("Test")) { model?.testAction() }
                .keyboardShortcut("t", modifiers: [.command, .option])
            Divider()
            Button(L("Benchmark")) { openWindow(id: "benchmark") }
                .keyboardShortcut("b", modifiers: [.command, .option])
        }

        CommandGroup(replacing: .help) {
            Button(L("7-Zip Command Line Manual")) { openManual() }
            Button(L("7-Zip Website")) { NSWorkspace.shared.open(URL(string: "https://www.7-zip.org/")!) }
        }
    }

    private func openArchivePanel() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.treatsFilePackagesAsDirectories = false
        guard panel.runModal() == .OK else { return }
        if let model, let first = panel.urls.first {
            // First archive in the current window (after unlocking), the others in new windows.
            Task { await model.openArchive(first, explicit: true) }
            OpenRouter.shared.open(Array(panel.urls.dropFirst()))
        } else {
            OpenRouter.shared.open(panel.urls)
        }
    }

    private func openManual() {
        if let url = Bundle.main.url(forResource: "start", withExtension: "htm", subdirectory: "7-Zip/MANUAL") {
            NSWorkspace.shared.open(url)
        } else {
            NSWorkspace.shared.open(URL(string: "https://www.7-zip.org/faq.html")!)
        }
    }
}

enum AboutPanel {
    static func show() {
        let credits = NSMutableAttributedString(
            string: L("A graphical file manager for 7-Zip on macOS, modelled after the 7-Zip File Manager for Windows.")
                + "\n\n" + L("Uses:") + " " + SevenZip.banner
                + "\n\n" + L("7-Zip is free software by Igor Pavlov, licensed under the GNU LGPL. 7zMac is an unofficial project and not affiliated with 7-Zip."),
            attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.labelColor])
        NSApp.orderFrontStandardAboutPanel(options: [
            .credits: credits,
            .applicationName: "7zMac",
        ])
        NSApp.activate(ignoringOtherApps: true)
    }
}
