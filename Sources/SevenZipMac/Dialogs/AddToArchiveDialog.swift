import AppKit
import SevenZipKit
import SwiftUI

/// The "Add to Archive" dialog, laid out like the one in 7-Zip for Windows.
@MainActor
enum AddToArchiveDialog {
    static func present(sources: [URL], parent: NSWindow?, completion: ((Bool) -> Void)? = nil) {
        guard !sources.isEmpty else { return }
        let dir = sources[0].deletingLastPathComponent()
        let base = sources.count == 1
            ? (sources[0].isDirectoryOnDisk ? sources[0].lastPathComponent : sources[0].deletingPathExtension().lastPathComponent)
            : dir.lastPathComponent
        let format = AppSettings.shared.defaultFormat
        var options = CompressionOptions(archiveURL: dir.appendingPathComponent(base + "." + format.fileExtension))
        options.format = format
        options.level = AppSettings.shared.defaultLevel
        options.excludeMacMetadata = AppSettings.shared.excludeMacMetadata
        if format.isSingleFileOnly && (sources.count > 1 || sources[0].isDirectoryOnDisk) {
            options.format = .sevenZip
            options.archiveURL = dir.appendingPathComponent(base + ".7z")
        }

        PanelPresenter.present(title: L("Add to Archive"), parent: parent) { close in
            AddToArchiveView(sources: sources, options: options) { result in
                close()
                guard let result else { completion?(false); return }
                AppSettings.shared.rememberArchive(result.archiveURL.path)
                Task {
                    let ok = await Ops.compress(sources, options: result, parent: parent)
                    completion?(ok)
                }
            }
        }
    }
}

struct AddToArchiveView: View {
    let sources: [URL]
    @State var options: CompressionOptions
    let finish: (CompressionOptions?) -> Void

    @State private var archivePath = ""
    @State private var password = ""
    @State private var passwordAgain = ""
    @State private var showPassword = false
    @State private var dictionary = ""
    @State private var wordSize = 0
    @State private var solid = ""
    @State private var threads = 0
    @State private var volumes = ""
    /// Set while a preset changes the format, so `formatChanged` does not reset the preset's method etc.
    @State private var presetFormat: ArchiveFormat?
    @ObservedObject private var settings = AppSettings.shared

    init(sources: [URL], options: CompressionOptions, finish: @escaping (CompressionOptions?) -> Void) {
        self.sources = sources
        self._options = State(initialValue: options)
        self.finish = finish
        self._archivePath = State(initialValue: options.archiveURL.path)
    }

    private var onlyOneFile: Bool { sources.count == 1 && !sources[0].isDirectoryOnDisk }
    private var cpuCount: Int { ProcessInfo.processInfo.activeProcessorCount }

    private var availableFormats: [ArchiveFormat] {
        ArchiveFormat.allCases.filter { !$0.isSingleFileOnly || onlyOneFile }
    }

    private var currentMethod: CompressionMethod? { options.method ?? options.format.methods.first }

    private var dictionaryChoices: [String] {
        switch currentMethod {
        case .lzma, .lzma2: return ["64k", "256k", "1m", "2m", "4m", "8m", "16m", "32m", "64m", "128m", "256m", "512m", "1024m", "1536m"]
        case .ppmd: return ["1m", "2m", "4m", "8m", "16m", "32m", "64m", "128m", "256m", "512m", "1024m"]
        case .bzip2: return ["100k", "200k", "300k", "400k", "500k", "600k", "700k", "800k", "900k"]
        default: return []
        }
    }

    private var wordChoices: [Int] {
        switch currentMethod {
        case .lzma, .lzma2: return [8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 273]
        case .ppmd: return [2, 3, 4, 5, 6, 7, 8, 10, 12, 14, 16, 20, 24, 28, 32]
        case .deflate, .deflate64: return [8, 12, 16, 24, 32, 48, 64, 96, 128, 192, 256, 258]
        default: return []
        }
    }

    private let solidChoices = ["off", "1m", "2m", "4m", "8m", "16m", "32m", "64m", "128m", "256m", "512m",
                                "1g", "2g", "4g", "8g", "16g", "32g", "64g", "on"]
    private let volumePresets = ["10M", "100M", "650M - CD", "700M - CD", "4092M - FAT", "4480M - DVD", "8128M - DVD DL", "23040M - BD"]

    private func label(_ s: String) -> String {
        switch s {
        case "off": return L("Non-solid")
        case "on": return L("Solid")
        default: return s.uppercased().replacingOccurrences(of: "K", with: " KB").replacingOccurrences(of: "M", with: " MB")
            .replacingOccurrences(of: "G", with: " GB")
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(L("Preset:"))
                Menu(L("Choose…")) {
                    ForEach(CompressionPreset.builtIn) { p in Button(L(p.name)) { apply(p) } }
                    if !settings.presets.isEmpty {
                        Divider()
                        ForEach(settings.presets) { p in Button(p.name) { apply(p) } }
                    }
                    Divider()
                    Button(L("Save Current Settings as Preset…")) { savePreset() }
                    if !settings.presets.isEmpty {
                        Menu(L("Delete Preset")) {
                            ForEach(settings.presets) { p in
                                Button(p.name) { settings.presets.removeAll { $0.name == p.name } }
                            }
                        }
                    }
                }
                .fixedSize()
                Spacer()
            }

            // Archive name
            VStack(alignment: .leading, spacing: 4) {
                Text(L("Archive:"))
                HStack {
                    TextField("", text: $archivePath)
                        .textFieldStyle(.roundedBorder)
                    Menu {
                        ForEach(settings.archiveHistory, id: \.self) { path in
                            Button(path) { archivePath = path }
                        }
                    } label: { Image(systemName: "clock") }
                        .menuStyle(.borderlessButton)
                        .frame(width: 34)
                        .disabled(settings.archiveHistory.isEmpty)
                    Button("…") { chooseArchive() }
                }
            }

            HStack(alignment: .top, spacing: 24) {
                leftColumn.frame(width: 330)
                rightColumn.frame(width: 300)
            }

            HStack {
                Text(LF("%d item(s) selected", sources.count)).foregroundStyle(.secondary).font(.callout)
                Spacer()
                Button(L("Cancel")) { finish(nil) }.keyboardShortcut(.cancelAction)
                Button(L("OK")) { submit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(archivePath.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(20)
        .onChange(of: options.format) { _, newFormat in
            if presetFormat == newFormat { presetFormat = nil; return }
            formatChanged(newFormat)
        }
    }

    private var leftColumn: some View {
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text(L("Archive format:"))
                Picker("", selection: $options.format) {
                    ForEach(availableFormats) { Text($0.displayName).tag($0) }
                }.labelsHidden()
            }
            GridRow {
                Text(L("Compression level:"))
                Picker("", selection: $options.level) {
                    ForEach(CompressionLevel.allCases) { Text(levelName($0)).tag($0) }
                }.labelsHidden().disabled(!options.format.supportsCompressionLevel)
            }
            GridRow {
                Text(L("Compression method:"))
                Picker("", selection: $options.method) {
                    Text(L("Default")).tag(CompressionMethod?.none)
                    ForEach(options.format.methods) { Text($0.rawValue).tag(CompressionMethod?.some($0)) }
                }.labelsHidden().disabled(options.format.methods.count < 2 || options.level == .store)
            }
            GridRow {
                Text(L("Dictionary size:"))
                Picker("", selection: $dictionary) {
                    Text(L("Auto")).tag("")
                    ForEach(dictionaryChoices, id: \.self) { Text(label($0)).tag($0) }
                }.labelsHidden().disabled(dictionaryChoices.isEmpty || options.level == .store)
            }
            GridRow {
                Text(L("Word size:"))
                Picker("", selection: $wordSize) {
                    Text(L("Auto")).tag(0)
                    ForEach(wordChoices, id: \.self) { Text("\($0)").tag($0) }
                }.labelsHidden().disabled(wordChoices.isEmpty || options.level == .store)
            }
            GridRow {
                Text(L("Solid Block size:"))
                Picker("", selection: $solid) {
                    Text(L("Auto")).tag("")
                    ForEach(solidChoices, id: \.self) { Text(label($0)).tag($0) }
                }.labelsHidden().disabled(!options.format.supportsSolid)
            }
            GridRow {
                Text(L("Number of CPU threads:"))
                HStack {
                    Picker("", selection: $threads) {
                        Text(L("Auto")).tag(0)
                        ForEach(1...max(1, cpuCount * 2), id: \.self) { Text("\($0)").tag($0) }
                    }.labelsHidden()
                    Text("/ \(cpuCount)").foregroundStyle(.secondary)
                }
            }
            GridRow {
                Text(L("Split to volumes, bytes:"))
                HStack(spacing: 4) {
                    TextField("", text: $volumes, prompt: Text(L("none")))
                        .textFieldStyle(.roundedBorder)
                    Menu {
                        ForEach(volumePresets, id: \.self) { preset in
                            Button(preset) { volumes = String(preset.split(separator: " ")[0]) }
                        }
                    } label: { Image(systemName: "chevron.down") }
                        .menuStyle(.borderlessButton).frame(width: 30)
                }
                .disabled(options.format.isTarPipeline)
            }
            GridRow {
                Text(L("Parameters:"))
                TextField("", text: $options.extraParameters, prompt: Text("-mqs=on"))
                    .textFieldStyle(.roundedBorder)
            }
        }
    }

    private var rightColumn: some View {
        VStack(alignment: .leading, spacing: 12) {
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
                GridRow {
                    Text(L("Update mode:"))
                    Picker("", selection: $options.updateMode) {
                        Text(L("Add and replace files")).tag(UpdateMode.addAndReplace)
                        Text(L("Update and add files")).tag(UpdateMode.updateAndAdd)
                        Text(L("Freshen existing files")).tag(UpdateMode.freshen)
                        Text(L("Synchronize files")).tag(UpdateMode.synchronize)
                    }.labelsHidden().disabled(!options.format.supportsUpdate)
                }
                GridRow {
                    Text(L("Path mode:"))
                    Picker("", selection: $options.pathMode) {
                        Text(L("Relative pathnames")).tag(PathMode.relative)
                        Text(L("Full pathnames")).tag(PathMode.full)
                        Text(L("Absolute pathnames")).tag(PathMode.absolute)
                    }.labelsHidden()
                }
            }

            GroupBox(L("Options")) {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(L("Exclude macOS metadata (.DS_Store, ._*)"), isOn: $options.excludeMacMetadata)
                    Toggle(L("Store symbolic links as links"), isOn: $options.storeSymlinksAsLinks)
                    Toggle(L("Delete files after compression"), isOn: $options.deleteAfterCompression)
                        .disabled(options.format.isTarPipeline)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }

            GroupBox(L("Encryption")) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("Enter password:")).font(.callout)
                    passwordField($password)
                    Text(L("Reenter password:")).font(.callout)
                    passwordField($passwordAgain).disabled(showPassword)
                    Toggle(L("Show Password"), isOn: $showPassword)
                    HStack {
                        Text(L("Encryption method:")).font(.callout)
                        Picker("", selection: $options.zipEncryption) {
                            Text("AES-256").tag(ZipEncryption.aes256)
                            Text("ZipCrypto").tag(ZipEncryption.zipCrypto)
                        }.labelsHidden().disabled(options.format != .zip)
                    }
                    Toggle(L("Encrypt file names"), isOn: $options.encryptFileNames)
                        .disabled(!options.format.supportsHeaderEncryption)
                }
                .disabled(!options.format.supportsPassword)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(4)
            }
        }
    }

    @ViewBuilder
    private func passwordField(_ binding: Binding<String>) -> some View {
        if showPassword {
            TextField("", text: binding).textFieldStyle(.roundedBorder)
        } else {
            SecureField("", text: binding).textFieldStyle(.roundedBorder)
        }
    }

    private func levelName(_ level: CompressionLevel) -> String {
        "\(level.rawValue) - " + L(level.englishName)
    }

    private func apply(_ p: CompressionPreset) {
        guard let format = ArchiveFormat(rawValue: p.format), availableFormats.contains(format) else {
            showError(L("Add to Archive"), L("This preset can not be used for the selected files."))
            return
        }
        if options.format != format {
            presetFormat = format
            options.format = format
            archivePath = swappedExtension(of: archivePath, to: format)
        }
        options.level = CompressionLevel(rawValue: p.level) ?? .normal
        options.method = p.method.flatMap { CompressionMethod(rawValue: $0) }
        dictionary = p.dictionarySize ?? ""
        wordSize = p.wordSize ?? 0
        solid = p.solidBlockSize ?? ""
        threads = p.threads ?? 0
        options.encryptFileNames = p.encryptFileNames
        options.excludeMacMetadata = p.excludeMacMetadata
        options.extraParameters = p.extraParameters
    }

    private func savePreset() {
        let alert = NSAlert()
        alert.messageText = L("Save Current Settings as Preset…")
        alert.informativeText = L("Name of the preset (passwords are never saved):")
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        alert.accessoryView = field
        alert.addButton(withTitle: L("Save"))
        alert.addButton(withTitle: L("Cancel"))
        alert.window.initialFirstResponder = field
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        let name = field.stringValue.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        let preset = CompressionPreset(
            name: name, format: options.format.rawValue, level: options.level.rawValue,
            method: options.method?.rawValue, dictionarySize: dictionary.isEmpty ? nil : dictionary,
            wordSize: wordSize == 0 ? nil : wordSize, solidBlockSize: solid.isEmpty ? nil : solid,
            threads: threads == 0 ? nil : threads, encryptFileNames: options.encryptFileNames,
            excludeMacMetadata: options.excludeMacMetadata, extraParameters: options.extraParameters)
        settings.presets.removeAll { $0.name == name }
        settings.presets.append(preset)
    }

    private func swappedExtension(of archivePath: String, to format: ArchiveFormat) -> String {
        var path = archivePath
        for f in ArchiveFormat.allCases.sorted(by: { $0.fileExtension.count > $1.fileExtension.count })
        where path.lowercased().hasSuffix("." + f.fileExtension) {
            path = String(path.dropLast(f.fileExtension.count + 1))
            break
        }
        return path + "." + format.fileExtension
    }

    private func formatChanged(_ format: ArchiveFormat) {
        options.method = nil
        dictionary = ""
        wordSize = 0
        // Swap the extension of the archive name.
        var path = archivePath
        for f in ArchiveFormat.allCases.sorted(by: { $0.fileExtension.count > $1.fileExtension.count })
        where path.lowercased().hasSuffix("." + f.fileExtension) {
            path = String(path.dropLast(f.fileExtension.count + 1))
            break
        }
        archivePath = path + "." + format.fileExtension
    }

    private func chooseArchive() {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = (archivePath as NSString).lastPathComponent
        panel.directoryURL = URL(fileURLWithPath: (archivePath as NSString).deletingLastPathComponent)
        panel.canCreateDirectories = true
        if panel.runModal() == .OK, let url = panel.url { archivePath = url.path }
    }

    private func submit() {
        if !options.format.supportsPassword || password.isEmpty {
            options.password = ""
        } else {
            if !showPassword && password != passwordAgain {
                showError(L("Add to Archive"), L("Passwords do not match"))
                return
            }
            if options.format == .zip && !password.unicodeScalars.allSatisfy({ $0.value >= 0x20 && $0.value < 0x7F }) {
                showError(L("Add to Archive"),
                          L("ZIP archives only support passwords made of plain ASCII characters (no umlauts such as ä, ö, ü). Choose another password or use the 7z format."))
                return
            }
            options.password = password
        }
        var path = (archivePath.trimmingCharacters(in: .whitespaces) as NSString).expandingTildeInPath
        if !path.hasPrefix("/") {
            path = sources[0].deletingLastPathComponent().appendingPathComponent(path).path
        }
        options.archiveURL = URL(fileURLWithPath: path)
        let mustReplace = options.format.isTarPipeline || options.format.isSingleFileOnly
        if mustReplace, FileManager.default.fileExists(atPath: path) {
            guard confirm(L("Add to Archive"), LF("\"%@\" already exists. Replace it?", options.archiveURL.lastPathComponent),
                          ok: L("Replace"), destructive: true) else { return }
        }
        options.dictionarySize = dictionary.isEmpty ? nil : dictionary
        options.wordSize = wordSize == 0 ? nil : wordSize
        options.solidBlockSize = solid.isEmpty ? nil : solid
        options.threads = threads == 0 ? nil : threads
        let v = volumes.trimmingCharacters(in: .whitespaces)
        options.volumeSize = v.isEmpty ? nil : v.lowercased()
        finish(options)
    }
}
