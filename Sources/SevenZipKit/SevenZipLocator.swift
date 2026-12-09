import Foundation

/// Finds the `7zz` console executable that does the actual work.
///
/// Search order:
/// 1. a path the user configured in the settings,
/// 2. the copy bundled inside the app (`Contents/MacOS/7zz`),
/// 3. well-known Homebrew / MacPorts locations,
/// 4. every directory in `$PATH`.
public enum SevenZipLocator {
    public static let executableNames = ["7zz", "7zzs", "7z"]

    public static let wellKnownDirectories = [
        "/opt/homebrew/bin",
        "/usr/local/bin",
        "/opt/local/bin",
    ]

    public static func candidates(customPath: String?) -> [URL] {
        var result: [URL] = []
        if let customPath, !customPath.isEmpty {
            result.append(URL(fileURLWithPath: (customPath as NSString).expandingTildeInPath))
        }
        if let bundled = Bundle.main.url(forAuxiliaryExecutable: "7zz") {
            result.append(bundled)
        }
        if let exe = Bundle.main.executableURL {
            result.append(exe.deletingLastPathComponent().appendingPathComponent("7zz"))
        }
        var dirs = wellKnownDirectories
        if let path = ProcessInfo.processInfo.environment["PATH"] {
            dirs += path.split(separator: ":").map(String.init)
        }
        for dir in dirs {
            for name in executableNames {
                result.append(URL(fileURLWithPath: dir).appendingPathComponent(name))
            }
        }
        return result
    }

    public static func find(customPath: String? = nil) -> URL? {
        let fm = FileManager.default
        for url in candidates(customPath: customPath) where fm.isExecutableFile(atPath: url.path) {
            return url.resolvingSymlinksInPath()
        }
        return nil
    }

    /// Runs `7zz` without arguments and returns the first banner line,
    /// e.g. `7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-11-06`.
    public static func versionBanner(of executable: URL) -> String? {
        let process = Process()
        process.executableURL = executable
        process.arguments = []
        process.environment = SevenZipProcess.environment
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = FileHandle.nullDevice
        process.standardInput = FileHandle.nullDevice
        do { try process.run() } catch { return nil }
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let text = String(decoding: data, as: UTF8.self)
        return text.split(separator: "\n").map { $0.trimmingCharacters(in: .whitespaces) }
            .first { $0.hasPrefix("7-Zip") || $0.hasPrefix("p7zip") }
    }

    /// Extracts just the version number (`26.06`) from a banner line.
    public static func version(fromBanner banner: String) -> String? {
        let parts = banner.split(separator: " ")
        return parts.first { part in
            part.contains(".") && part.first?.isNumber == true
        }.map(String.init)
    }
}
