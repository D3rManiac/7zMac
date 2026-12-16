import AppKit
import SevenZipKit
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Localization

/// Looks up a UI string in `Localizable.strings` (English is the key itself).
func L(_ key: String) -> String {
    NSLocalizedString(key, comment: "")
}

/// Localized format string, e.g. `LF("%d object(s) selected", 3)`.
func LF(_ key: String, _ args: CVarArg...) -> String {
    String(format: NSLocalizedString(key, comment: ""), arguments: args)
}

// MARK: - Formatting

enum Fmt {
    static let sizeFormatter: ByteCountFormatter = {
        let f = ByteCountFormatter()
        f.countStyle = .file
        f.allowsNonnumericFormatting = false
        return f
    }()

    static let numberFormatter: NumberFormatter = {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return f
    }()

    static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateStyle = .short
        f.timeStyle = .short
        return f
    }()

    /// "1.2 MB"
    static func size(_ bytes: UInt64?) -> String {
        guard let bytes else { return "" }
        return sizeFormatter.string(fromByteCount: Int64(clamping: bytes))
    }

    /// "1,234,567" – exact byte count like in the Windows file manager.
    static func bytes(_ bytes: UInt64?) -> String {
        guard let bytes else { return "" }
        return numberFormatter.string(from: NSNumber(value: bytes)) ?? "\(bytes)"
    }

    static func date(_ date: Date?) -> String {
        guard let date else { return "" }
        return dateFormatter.string(from: date)
    }

    /// "89 %" (localized spacing and sign).
    static func percent(_ fraction: Double) -> String {
        fraction.formatted(.percent.precision(.fractionLength(0)))
    }

    static func duration(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite, seconds >= 0 else { return "--:--:--" }
        let s = Int(seconds.rounded())
        return String(format: "%02d:%02d:%02d", s / 3600, (s / 60) % 60, s % 60)
    }
}

// MARK: - 7zz access

enum SevenZip {
    /// The `7zz` executable to use, or nil if none was found.
    static var executable: URL? {
        SevenZipLocator.find(customPath: AppSettings.shared.customSevenZipPath)
    }

    static var bannerCache: String?
    static var banner: String {
        if let bannerCache { return bannerCache }
        guard let exe = executable else { return L("7-Zip (7zz) was not found") }
        let b = SevenZipLocator.versionBanner(of: exe) ?? exe.path
        bannerCache = b
        return b
    }

    /// Shows an explanatory alert when 7zz is missing. Returns the executable otherwise.
    @MainActor
    static func requireExecutable() -> URL? {
        if let exe = executable { return exe }
        let alert = NSAlert()
        alert.messageText = L("7-Zip (7zz) was not found")
        alert.informativeText = L("7zMac needs the 7-Zip command line program \"7zz\". It is normally bundled with the app. You can also install it with Homebrew (brew install sevenzip) or choose it in Settings.")
        alert.addButton(withTitle: L("OK"))
        alert.runModal()
        return nil
    }
}

// MARK: - File type helpers

enum FileKinds {
    /// Extensions 7-Zip can open as archives (used to decide what "open" means).
    static let archiveExtensions: Set<String> = [
        "7z", "zip", "rar", "tar", "gz", "tgz", "bz2", "tbz", "tbz2", "xz", "txz", "lzma", "zst", "tzst",
        "z", "taz", "cab", "arj", "lzh", "lha", "iso", "img", "wim", "swm", "esd", "cpio", "rpm", "deb",
        "udeb", "ar", "a", "lib", "xar", "pkg", "chm", "msi", "msp", "jar", "war", "ear", "apk", "xpi",
        "ipa", "nupkg", "vhd", "vhdx", "vmdk", "vdi", "qcow", "qcow2", "squashfs", "cramfs", "fat", "ntfs",
        "hfs", "hfsx", "apfs", "mbr", "gpt", "udf", "dmg", "sfx", "nsis", "ihex", "b64", "lz", "lz4",
        "001", "zipx", "epub", "cbz", "cbr", "cb7", "appx", "msix",
    ]

    static func isArchive(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        if archiveExtensions.contains(ext) { return true }
        // split archives: name.7z.001, name.zip.002 …
        if ext.count == 3, ext.allSatisfy(\.isNumber) { return true }
        return false
    }

    static func isArchiveName(_ name: String) -> Bool {
        isArchive(URL(fileURLWithPath: name))
    }

    private static var iconCache: [String: NSImage] = [:]

    /// Icon for a path inside an archive (by extension).
    static func icon(forName name: String, isFolder: Bool) -> NSImage {
        let ext = isFolder ? "/folder" : (name as NSString).pathExtension.lowercased()
        if let cached = iconCache[ext] { return cached }
        let image: NSImage
        if isFolder {
            image = NSWorkspace.shared.icon(for: .folder)
        } else if let type = UTType(filenameExtension: ext) {
            image = NSWorkspace.shared.icon(for: type)
        } else {
            image = NSWorkspace.shared.icon(for: .data)
        }
        iconCache[ext] = image
        return image
    }

    static func icon(forFile url: URL) -> NSImage {
        NSWorkspace.shared.icon(forFile: url.path)
    }
}

// MARK: - Misc helpers

extension URL {
    var isDirectoryOnDisk: Bool {
        (try? resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
    }

    var isPackageOnDisk: Bool {
        (try? resourceValues(forKeys: [.isPackageKey]).isPackage) ?? false
    }

    /// The archive name without archive extensions: "Photos.tar.gz" -> "Photos".
    var archiveBaseName: String {
        var name = lastPathComponent
        let lower = name.lowercased()
        for compound in [".tar.gz", ".tar.xz", ".tar.bz2", ".tar.zst"] where lower.hasSuffix(compound) {
            return String(name.dropLast(compound.count))
        }
        // split volumes: name.7z.001
        let ext = (name as NSString).pathExtension
        if ext.count == 3, ext.allSatisfy(\.isNumber) {
            name = (name as NSString).deletingPathExtension
        }
        let base = (name as NSString).deletingPathExtension
        return base.isEmpty ? name : base
    }
}

/// Returns a URL that does not exist yet by appending " 2", " 3", … to the name.
func uniqueURL(_ url: URL) -> URL {
    let fm = FileManager.default
    guard fm.fileExists(atPath: url.path) else { return url }
    let dir = url.deletingLastPathComponent()
    let ext = url.pathExtension
    let base = url.deletingPathExtension().lastPathComponent
    var i = 2
    while true {
        let name = ext.isEmpty ? "\(base) \(i)" : "\(base) \(i).\(ext)"
        let candidate = dir.appendingPathComponent(name)
        if !fm.fileExists(atPath: candidate.path) { return candidate }
        i += 1
    }
}

/// Creates a fresh temporary directory owned by the app.
func makeTemporaryDirectory(_ prefix: String = "work") -> URL? {
    let base = FileManager.default.temporaryDirectory.appendingPathComponent("7zMac", isDirectory: true)
    let dir = base.appendingPathComponent("\(prefix)-\(UUID().uuidString.prefix(8))", isDirectory: true)
    do {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    } catch {
        return nil
    }
}

@MainActor
func showError(_ title: String, _ message: String, window: NSWindow? = nil) {
    let alert = NSAlert()
    alert.alertStyle = .warning
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: L("OK"))
    if let window {
        alert.beginSheetModal(for: window)
    } else {
        alert.runModal()
    }
}

@MainActor
func confirm(_ title: String, _ message: String, ok: String, destructive: Bool = false) -> Bool {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: ok)
    alert.addButton(withTitle: L("Cancel"))
    if destructive { alert.buttons.first?.hasDestructiveAction = true }
    return alert.runModal() == .alertFirstButtonReturn
}

/// Asks for a single line of text (rename, new folder, …).
@MainActor
func askText(_ title: String, message: String = "", defaultValue: String, ok: String) -> String? {
    let alert = NSAlert()
    alert.messageText = title
    alert.informativeText = message
    alert.addButton(withTitle: ok)
    alert.addButton(withTitle: L("Cancel"))
    let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 320, height: 24))
    field.stringValue = defaultValue
    alert.accessoryView = field
    alert.window.initialFirstResponder = field
    // Select the name without extension, like Finder does.
    DispatchQueue.main.async {
        field.selectText(nil)
        if let editor = field.currentEditor() {
            let base = (defaultValue as NSString).deletingPathExtension
            editor.selectedRange = NSRange(location: 0, length: (base as NSString).length)
        }
    }
    guard alert.runModal() == .alertFirstButtonReturn else { return nil }
    let value = field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
    return value.isEmpty ? nil : value
}

/// Modal password prompt used whenever 7-Zip asks for one.
@MainActor
func askPassword(for name: String, wrongBefore: Bool = false) -> String? {
    if let scripted = DeveloperSnapshot.scriptedPasswordAnswer() { return scripted }
    let alert = NSAlert()
    alert.messageText = L("Enter password")
    alert.informativeText = (wrongBefore ? L("The password was wrong. Please try again.") + "\n\n" : "") + name
    alert.addButton(withTitle: L("OK"))
    alert.addButton(withTitle: L("Cancel"))

    let stack = NSStackView()
    stack.orientation = .vertical
    stack.alignment = .leading
    stack.frame = NSRect(x: 0, y: 0, width: 300, height: 52)
    let secure = NSSecureTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    let plain = NSTextField(frame: NSRect(x: 0, y: 0, width: 300, height: 24))
    plain.isHidden = true
    let show = NSButton(checkboxWithTitle: L("Show password"), target: nil, action: nil)
    let toggler = PasswordToggle(secure: secure, plain: plain)
    show.target = toggler
    show.action = #selector(PasswordToggle.toggle(_:))
    stack.addArrangedSubview(secure)
    stack.addArrangedSubview(plain)
    stack.addArrangedSubview(show)
    for v in [secure, plain] { v.widthAnchor.constraint(equalToConstant: 300).isActive = true }
    alert.accessoryView = stack
    alert.window.initialFirstResponder = secure
    let response = withExtendedLifetime(toggler) { alert.runModal() }
    guard response == .alertFirstButtonReturn else { return nil }
    return show.state == .on ? plain.stringValue : secure.stringValue
}

private final class PasswordToggle: NSObject {
    let secure: NSSecureTextField
    let plain: NSTextField
    init(secure: NSSecureTextField, plain: NSTextField) {
        self.secure = secure
        self.plain = plain
    }
    @objc func toggle(_ sender: NSButton) {
        if sender.state == .on {
            plain.stringValue = secure.stringValue
            secure.isHidden = true
            plain.isHidden = false
        } else {
            secure.stringValue = plain.stringValue
            plain.isHidden = true
            secure.isHidden = false
        }
    }
}
