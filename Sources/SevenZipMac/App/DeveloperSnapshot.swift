import AppKit
import SevenZipKit

/// Developer aid for documentation screenshots and UI checks without screen-recording rights:
///
///     SEVENZIPMAC_OPEN=/path/to/archive.7z SEVENZIPMAC_SNAPSHOT=/tmp/shot.png \
///         build/7zMac.app/Contents/MacOS/SevenZipMac
///
/// opens the path, waits a moment and writes every visible window of the app as PNG
/// (`shot.png`, `shot-1.png`, …). Does nothing unless the variables are set.
@MainActor
enum DeveloperSnapshot {
    private static var scriptedPasswords: [String]? = ProcessInfo.processInfo.environment["SEVENZIPMAC_TEST_PASSWORDS"]
        .map { $0.components(separatedBy: ",") }

    /// For automated tests: `SEVENZIPMAC_TEST_PASSWORDS=wrong,right` answers the password
    /// prompts in this order (`<cancel>` = press Cancel). nil = no script, show the real prompt.
    static func scriptedPasswordAnswer() -> String?? {
        guard var list = scriptedPasswords, !list.isEmpty else { return nil }
        let answer = list.removeFirst()
        scriptedPasswords = list
        return .some(answer == "<cancel>" ? nil : answer)
    }

    static func startIfRequested() {
        let env = ProcessInfo.processInfo.environment
        if let path = env["SEVENZIPMAC_OPEN"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                OpenRouter.shared.open([URL(fileURLWithPath: path)])
            }
        }
        if let show = env["SEVENZIPMAC_SHOW"], let path = env["SEVENZIPMAC_SHOW_PATH"] {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) {
                let url = URL(fileURLWithPath: path)
                switch show {
                case "add": AddToArchiveDialog.present(sources: [url], parent: nil)
                case "extract": ExtractDialog.presentForFiles([url], parent: nil)
                case "properties": PropertiesWindow.showFiles([url])
                default: break
                }
            }
        }
        if let archive = env["SEVENZIPMAC_EXTRACT"], let dest = env["SEVENZIPMAC_EXTRACT_TO"] {
            // Extract like the Extract dialog does, then quit: SEVENZIPMAC_EXTRACT_SPE=1 removes a
            // duplicate root folder, SEVENZIPMAC_EXTRACT_FLAT=1 extracts without paths.
            Task {
                var x = ExtractionOptions(destination: URL(fileURLWithPath: dest))
                x.eliminateRootDuplication = env["SEVENZIPMAC_EXTRACT_SPE"] == "1"
                if env["SEVENZIPMAC_EXTRACT_FLAT"] == "1" { x.pathMode = .none }
                let items = env["SEVENZIPMAC_EXTRACT_ITEMS"].map { $0.components(separatedBy: ",") } ?? []
                _ = await Ops.extract(URL(fileURLWithPath: archive), options: x, items: items,
                                      stripPrefix: env["SEVENZIPMAC_EXTRACT_STRIP"] ?? "", parent: nil, quiet: true)
                NSApp.terminate(nil)
            }
        }
        if let dir = env["SEVENZIPMAC_SELFTEST"] {
            Task { await selfTest(URL(fileURLWithPath: dir)) }
        }
        guard let out = env["SEVENZIPMAC_SNAPSHOT"] else { return }
        let delay = Double(env["SEVENZIPMAC_SNAPSHOT_DELAY"] ?? "") ?? 3
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            capture(to: out)
            if env["SEVENZIPMAC_SNAPSHOT_QUIT"] == "1" { NSApp.terminate(nil) }
        }
    }

    /// Exercises the real Ops code paths: compress `dir/src` in several formats, test, extract,
    /// and compare. Writes `dir/selftest.txt` and quits.
    static func selfTest(_ dir: URL) async {
        var report: [String] = []
        let src = dir.appendingPathComponent("src")
        let fm = FileManager.default
        func fileList(_ root: URL) -> [String] {
            let e = fm.enumerator(at: root, includingPropertiesForKeys: nil)
            var r: [String] = []
            while let u = e?.nextObject() as? URL {
                r.append(String(u.path.dropFirst(root.path.count)))
            }
            return r.sorted()
        }
        let expected = fileList(src)
        for format in [ArchiveFormat.sevenZip, .zip, .tarGz, .tarXz] {
            var o = CompressionOptions(archiveURL: dir.appendingPathComponent("out." + format.fileExtension))
            o.format = format
            if format.supportsPassword { o.password = format == .zip ? "pw-zip" : "pw-ü"; o.encryptFileNames = format == .sevenZip }
            let packed = await Ops.compress([src], options: o, parent: nil)
            let tested = await Ops.test(o.archiveURL, knownPassword: format == .zip ? "pw-zip" : (format.supportsPassword ? "pw-ü" : nil), parent: nil) != nil
                || !format.supportsPassword
            let dest = dir.appendingPathComponent("x-" + format.fileExtension)
            var x = ExtractionOptions(destination: dest)
            x.overwrite = .overwrite
            if format.supportsPassword { x.password = format == .zip ? "pw-zip" : "pw-ü" }
            var (ok, _) = await Ops.extract(o.archiveURL, options: x, parent: nil, quiet: true)
            var got = fileList(dest.appendingPathComponent("src"))
            if format.isTarPipeline {
                // tar.gz contains one .tar – extract that one, too.
                let tar = dest.appendingPathComponent("out.tar")
                var x2 = ExtractionOptions(destination: dest)
                x2.overwrite = .overwrite
                ok = await Ops.extract(tar, options: x2, parent: nil, quiet: true).ok && ok
                got = fileList(dest.appendingPathComponent("src"))
            }
            report.append("\(format.displayName): packed=\(packed) tested=\(tested) extracted=\(ok) identical=\(got == expected)")
        }
        // Listing + session operations on the 7z archive.
        let a7z = dir.appendingPathComponent("out.7z")
        if case let .success(listed) = await Ops.list(a7z, displayName: "out.7z", password: "pw-ü") {
            let session = ArchiveSession(fileURL: a7z, displayPath: a7z.path, parent: nil, listed: listed, temporaryFolder: nil)
            report.append("list: entries=\(listed.listing.entries.count) headersEncrypted=\(listed.headersEncrypted) readOnly=\(session.isReadOnly)")
            let added = await Ops.add([dir.appendingPathComponent("extra.txt")], to: "src/sub", in: session, parent: nil)
            let renamed = await Ops.rename("src/a.txt", to: "src/renamed.txt", in: session, parent: nil)
            let folder = await Ops.createFolder(named: "Neuer Ordner", in: "src", session: session, parent: nil)
            if case let .success(again) = await Ops.list(a7z, displayName: "out.7z", password: "pw-ü") {
                let paths = Set(again.listing.entries.map(\.path))
                report.append("add=\(added) \(paths.contains("src/sub/extra.txt")) rename=\(renamed) \(paths.contains("src/renamed.txt")) mkdir=\(folder) \(paths.contains("src/Neuer Ordner")) stillEncrypted=\(again.headersEncrypted)")
                session.reload(again)
                let deleted = await Ops.delete(["src/sub"], in: session, parent: nil)
                if case let .success(third) = await Ops.list(a7z, displayName: "out.7z", password: "pw-ü") {
                    report.append("delete=\(deleted) \(!third.listing.entries.contains { $0.path.hasPrefix("src/sub") })")
                }
            }
            // Extract a sub folder with prefix stripping into a destination that already has a file.
            let dest = dir.appendingPathComponent("strip")
            var x = ExtractionOptions(destination: dest)
            x.overwrite = .renameNew
            try? fm.createDirectory(at: dest, withIntermediateDirectories: true)
            try? Data("old".utf8).write(to: dest.appendingPathComponent("renamed.txt"))
            let (ok, _) = await Ops.extract(a7z, options: x, items: ["src/renamed.txt"], stripPrefix: "src",
                                            knownPassword: "pw-ü", parent: nil, quiet: true)
            report.append("stripPrefix=\(ok) \(fileList(dest))")
        } else {
            report.append("list FAILED")
        }
        try? report.joined(separator: "\n").write(to: dir.appendingPathComponent("selftest.txt"), atomically: true, encoding: .utf8)
        NSApp.terminate(nil)
    }

    static func capture(to path: String) {
        let windows = NSApp.windows.filter { $0.isVisible && $0.contentView != nil && $0.frame.width > 50 }
        for (i, window) in windows.enumerated() {
            guard let view = window.contentView?.superview ?? window.contentView,
                  let rep = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { continue }
            view.cacheDisplay(in: view.bounds, to: rep)
            guard let png = rep.representation(using: .png, properties: [:]) else { continue }
            let target = i == 0 ? path : (path as NSString).deletingPathExtension + "-\(i).png"
            try? png.write(to: URL(fileURLWithPath: target))
        }
    }
}
