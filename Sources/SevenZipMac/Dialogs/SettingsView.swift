import AppKit
import SevenZipKit
import SwiftUI

/// Tools ▸ Options (⌘,).
struct SettingsView: View {
    @ObservedObject private var settings = AppSettings.shared
    @ObservedObject private var updater = Updater.shared
    @State private var banner = SevenZip.banner
    @State private var foundPath = SevenZip.executable?.path ?? ""

    var body: some View {
        TabView {
            general.tabItem { Label(L("General"), systemImage: "gearshape") }
            compression.tabItem { Label(L("Archives"), systemImage: "archivebox") }
            sevenZip.tabItem { Label("7-Zip", systemImage: "terminal") }
            finder.tabItem { Label("Finder", systemImage: "folder") }
        }
        .frame(width: 560, height: 500)
    }

    private var general: some View {
        Form {
            Toggle(L("Show hidden files"), isOn: $settings.showHiddenFiles)
            Toggle(L("Double-click opens archives inside 7zMac"), isOn: $settings.openArchivesInside)
            Toggle(L("Ask before moving files to the Trash"), isOn: $settings.confirmDelete)
            Toggle(L("Show toolbar labels"), isOn: $settings.showToolbarLabels)
            Section(L("Default app")) {
                Text(L("Open .7z, .zip, .rar, .tar and other archives with 7zMac when you double-click them in Finder. macOS asks you to confirm."))
                    .font(.callout).foregroundStyle(.secondary)
                Button(L("Use 7zMac for archives")) { DefaultApp.setForArchives() }
            }
            Section(L("Updates")) {
                Toggle(L("Check for updates automatically"), isOn: Binding(
                    get: { updater.automaticChecks }, set: { updater.automaticChecks = $0 }))
                Button(L("Check for Updates…")) { updater.checkForUpdates() }
                    .disabled(!updater.canCheck)
            }
        }
        .formStyle(.grouped)
    }

    private var compression: some View {
        Form {
            Section(L("New archives")) {
                Picker(L("Default format"), selection: $settings.defaultFormat) {
                    ForEach(ArchiveFormat.allCases.filter { !$0.isSingleFileOnly }) { Text($0.displayName).tag($0) }
                }
                Picker(L("Default compression level"), selection: $settings.defaultLevel) {
                    ForEach(CompressionLevel.allCases) { Text("\($0.rawValue) - " + L($0.englishName)).tag($0) }
                }
                Toggle(L("Exclude macOS metadata (.DS_Store, ._*)"), isOn: $settings.excludeMacMetadata)
            }
            Section(L("Extracting")) {
                Picker(L("When files already exist"), selection: $settings.defaultOverwrite) {
                    Text(L("Ask before overwrite")).tag(OverwriteMode.ask)
                    Text(L("Overwrite without prompt")).tag(OverwriteMode.overwrite)
                    Text(L("Skip existing files")).tag(OverwriteMode.skip)
                    Text(L("Auto rename")).tag(OverwriteMode.renameNew)
                }
                Toggle(L("Open destination folder after extracting"), isOn: $settings.revealAfterExtract)
            }
        }
        .formStyle(.grouped)
    }

    private var sevenZip: some View {
        Form {
            Section(L("7-Zip program in use")) {
                Text(banner).font(.callout).textSelection(.enabled)
                Text(foundPath.isEmpty ? L("not found") : foundPath)
                    .font(.system(.callout, design: .monospaced)).foregroundStyle(.secondary).textSelection(.enabled)
            }
            Section(L("Custom 7zz path (optional)")) {
                HStack {
                    TextField("", text: $settings.customSevenZipPath, prompt: Text("/opt/homebrew/bin/7zz"))
                    Button(L("Choose…")) { choose() }
                }
                Text(L("Leave empty to use the 7zz bundled with the app (or Homebrew's)."))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: settings.customSevenZipPath) { _, _ in
            banner = SevenZip.banner
            foundPath = SevenZip.executable?.path ?? ""
        }
    }

    private var finder: some View {
        Form {
            Section(L("Finder integration")) {
                Text(L("Right-click files in Finder and choose Quick Actions or Services to use \"7zMac: Extract Here\", \"7zMac: Add to Archive…\" and more."))
                    .fixedSize(horizontal: false, vertical: true)
                Text(L("If the entries are missing: move 7zMac to the Applications folder, start it once, then enable the entries in System Settings ▸ Keyboard ▸ Keyboard Shortcuts ▸ Services ▸ Files and Folders."))
                    .font(.callout).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button(L("Refresh Services")) {
                        NSUpdateDynamicServices()
                        let p = Process()
                        p.executableURL = URL(fileURLWithPath: "/System/Library/CoreServices/pbs")
                        p.arguments = ["-update"]
                        try? p.run()
                    }
                    Button(L("Open Keyboard Settings")) {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.Keyboard-Settings.extension")!)
                    }
                }
            }
        }
        .formStyle(.grouped)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.directoryURL = URL(fileURLWithPath: "/opt/homebrew/bin")
        if panel.runModal() == .OK, let url = panel.url { settings.customSevenZipPath = url.path }
    }
}
