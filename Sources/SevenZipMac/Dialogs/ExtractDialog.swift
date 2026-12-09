import AppKit
import SevenZipKit
import SwiftUI

/// The "Extract" dialog (Extract to / Path mode / Overwrite mode / Password).
@MainActor
enum ExtractDialog {
    /// For one or more archive files on disk.
    static func presentForFiles(_ archives: [URL], parent: NSWindow?, completion: (() -> Void)? = nil) {
        guard let first = archives.first else { return }
        let multiple = archives.count > 1
        let suggestion = multiple ? first.deletingLastPathComponent()
                                  : first.deletingLastPathComponent().appendingPathComponent(first.archiveBaseName)
        present(archives: archives, suggestedDestination: suggestion, multiple: multiple, knownPassword: nil,
                parent: parent) { options, perArchiveFolder in
            Task {
                for archive in archives {
                    var opts = options
                    if multiple && perArchiveFolder {
                        opts.destination = options.destination.appendingPathComponent(archive.archiveBaseName)
                    }
                    await Ops.extract(archive, options: opts, parent: parent)
                }
                completion?()
            }
        }
    }

    static func present(archives: [URL], suggestedDestination: URL, multiple: Bool, knownPassword: String?,
                        parent: NSWindow?, onOK: @escaping (ExtractionOptions, Bool) -> Void) {
        let title = multiple ? LF("Extract %d archives", archives.count) : L("Extract") + ": " + archives[0].lastPathComponent
        PanelPresenter.present(title: title, parent: parent) { close in
            ExtractView(destination: suggestedDestination.path, multiple: multiple,
                        hasKnownPassword: knownPassword != nil) { result in
                close()
                if let (options, perFolder) = result { onOK(options, perFolder) }
            }
        }
    }
}

struct ExtractView: View {
    @State var destination: String
    let multiple: Bool
    let hasKnownPassword: Bool
    let finish: ((ExtractionOptions, Bool)?) -> Void

    @State private var pathMode: ExtractPathMode = .full
    @State private var overwrite: OverwriteMode = AppSettings.shared.defaultOverwrite
    @State private var eliminateRoot = false
    @State private var password = ""
    @State private var showPassword = false
    @State private var perArchiveFolder = true
    @State private var reveal = AppSettings.shared.revealAfterExtract

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Extract to:"))
                HStack {
                    TextField("", text: $destination).textFieldStyle(.roundedBorder)
                    Button("…") { choose() }
                }
                if multiple {
                    Toggle(L("Extract each archive into its own subfolder"), isOn: $perArchiveFolder)
                }
            }

            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(L("Path mode:"))
                    Picker("", selection: $pathMode) {
                        Text(L("Full pathnames")).tag(ExtractPathMode.full)
                        Text(L("No pathnames")).tag(ExtractPathMode.none)
                        Text(L("Absolute pathnames")).tag(ExtractPathMode.absolute)
                    }.labelsHidden()
                    Toggle(L("Eliminate duplication of root folder"), isOn: $eliminateRoot)

                    Text(L("Overwrite mode:")).padding(.top, 6)
                    Picker("", selection: $overwrite) {
                        Text(L("Ask before overwrite")).tag(OverwriteMode.ask)
                        Text(L("Overwrite without prompt")).tag(OverwriteMode.overwrite)
                        Text(L("Skip existing files")).tag(OverwriteMode.skip)
                        Text(L("Auto rename")).tag(OverwriteMode.renameNew)
                        Text(L("Auto rename existing files")).tag(OverwriteMode.renameExisting)
                    }.labelsHidden()
                }
                .frame(width: 260, alignment: .leading)

                VStack(alignment: .leading, spacing: 8) {
                    GroupBox(L("Password")) {
                        VStack(alignment: .leading, spacing: 6) {
                            if showPassword {
                                TextField("", text: $password).textFieldStyle(.roundedBorder)
                            } else {
                                SecureField("", text: $password).textFieldStyle(.roundedBorder)
                            }
                            Toggle(L("Show password"), isOn: $showPassword)
                            if hasKnownPassword {
                                Text(L("The password entered when opening the archive is used."))
                                    .font(.caption).foregroundStyle(.secondary)
                            } else {
                                Text(L("Only needed for encrypted archives. You will be asked if necessary."))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(4)
                    }
                    Toggle(L("Open destination folder afterwards"), isOn: $reveal)
                }
                .frame(width: 260, alignment: .leading)
            }

            HStack {
                Spacer()
                Button(L("Cancel")) { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(L("OK")) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(destination.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = L("Choose")
        panel.directoryURL = URL(fileURLWithPath: destination).deletingLastPathComponent()
        if panel.runModal() == .OK, let url = panel.url { destination = url.path }
    }

    private func submit() {
        let path = (destination.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        var options = ExtractionOptions(destination: URL(fileURLWithPath: path, isDirectory: true))
        options.pathMode = pathMode
        options.overwrite = overwrite
        options.eliminateRootDuplication = eliminateRoot
        options.password = password
        if reveal != AppSettings.shared.revealAfterExtract { AppSettings.shared.revealAfterExtract = reveal }
        finish((options, perArchiveFolder))
    }
}
