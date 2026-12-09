import XCTest
@testable import SevenZipKit

/// Runs the real bundled `vendor/7zip/7zz`. Skipped if it is missing.
final class IntegrationTests: XCTestCase {
    var exe: URL!
    var dir: URL!

    override func setUpWithError() throws {
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        exe = root.appendingPathComponent("vendor/7zip/7zz")
        try XCTSkipUnless(FileManager.default.isExecutableFile(atPath: exe.path), "7zz not available")
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("7zMacTests-\(UUID().uuidString)")
        let src = dir.appendingPathComponent("src/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: src, withIntermediateDirectories: true)
        try Data("hello".utf8).write(to: dir.appendingPathComponent("src/a.txt"))
        try Data(repeating: 7, count: 200_000).write(to: src.appendingPathComponent("ümlaut b.bin"))
    }

    override func tearDownWithError() throws {
        if let dir { try? FileManager.default.removeItem(at: dir) }
    }

    func run(_ args: [String], cwd: URL? = nil, password: String? = nil) -> SevenZipProcess.Result {
        let p = SevenZipProcess(executable: exe, arguments: args, currentDirectory: cwd ?? dir)
        var prompts = 0
        p.onPasswordRequest = {
            prompts += 1
            return password
        }
        let done = expectation(description: "7zz")
        var result: SevenZipProcess.Result!
        p.start { r in
            result = r
            done.fulfill()
        }
        wait(for: [done], timeout: 60)
        return result
    }

    func testEncryptedRoundTripWithPasswordOnStdin() throws {
        var o = CompressionOptions(archiveURL: dir.appendingPathComponent("enc.7z"))
        o.password = "geheim"
        o.encryptFileNames = true
        let add = run(o.commandAndUpdateSwitches + [o.archiveURL.path] + o.switches() + SevenZipArgs.common + ["--", "src"],
                      password: "geheim")
        XCTAssertEqual(add.exitCode, 0, add.errorText)

        // Listing needs the password because the names are encrypted.
        let list = run(["l", "-slt", "-sccUTF-8", "--", o.archiveURL.path], password: "geheim")
        XCTAssertEqual(list.exitCode, 0, list.errorText)
        let listing = ArchiveListingParser.parse(list.outputText)
        XCTAssertEqual(listing.type, "7z")
        XCTAssertTrue(listing.entries.contains { $0.path == "src/sub/ümlaut b.bin" })

        // Wrong password is detected.
        let wrong = run(["l", "-slt", "--", o.archiveURL.path], password: "falsch")
        XCTAssertTrue(wrong.looksLikeWrongPassword)

        // Extract only one item.
        var e = ExtractionOptions(destination: dir.appendingPathComponent("out"))
        e.overwrite = .overwrite
        let x = run(e.arguments(archive: o.archiveURL, items: ["src/a.txt"]), password: "geheim")
        XCTAssertEqual(x.exitCode, 0, x.errorText)
        XCTAssertEqual(try String(contentsOf: dir.appendingPathComponent("out/src/a.txt"), encoding: .utf8), "hello")
        XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("out/src/sub").path))
    }

    func testTarGzPipeline() throws {
        let archive = dir.appendingPathComponent("p.tar.gz")
        var o = CompressionOptions(archiveURL: archive)
        o.format = .tarGz
        let pipe = Pipe()
        let tar = SevenZipProcess(executable: exe,
                                  arguments: ["a", "-so", "-an"] + o.switches(forInnerTar: true) + ["-bsp2", "-y", "--", "src"],
                                  currentDirectory: dir)
        tar.standardOutputPipe = pipe
        let gz = SevenZipProcess(executable: exe, arguments: ["a", archive.path, "-sip.tar"] + o.switches() + ["-y"])
        gz.standardInputPipe = pipe
        let e1 = expectation(description: "gz"), e2 = expectation(description: "tar")
        var r1: SevenZipProcess.Result!, r2: SevenZipProcess.Result!
        gz.start { r1 = $0; e1.fulfill() }
        tar.start { r2 = $0; e2.fulfill() }
        wait(for: [e1, e2], timeout: 60)
        XCTAssertEqual(r1.exitCode, 0, r1.errorText)
        XCTAssertEqual(r2.exitCode, 0, r2.errorText)

        let test = run(["t", archive.path, "-y"])
        XCTAssertEqual(test.exitCode, 0)
        let l = ArchiveListingParser.parse(run(["l", "-slt", archive.path]).outputText)
        XCTAssertEqual(l.type, "gzip")
        XCTAssertEqual(l.entries.first?.path, "p.tar")
    }

    func testAddIntoSubfolderViaSymlinkStaging() throws {
        let archive = dir.appendingPathComponent("z.zip")
        XCTAssertEqual(run(["a", archive.path, "-y", "--", "src"]).exitCode, 0)
        // Same technique as Ops.add(_:to:in:): stage/inner/folder/<symlink>.
        let stage = dir.appendingPathComponent("stage/src/sub", isDirectory: true)
        try FileManager.default.createDirectory(at: stage, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: stage.appendingPathComponent("a-copy.txt"),
                                                   withDestinationURL: dir.appendingPathComponent("src/a.txt"))
        XCTAssertEqual(run(["a", archive.path, "-y", "--", "src"], cwd: dir.appendingPathComponent("stage")).exitCode, 0)
        let l = ArchiveListingParser.parse(run(["l", "-slt", archive.path]).outputText)
        let added = l.entries.first { $0.path == "src/sub/a-copy.txt" }
        XCTAssertEqual(added?.size, 5, "symlink must be followed and stored as a regular file")
        XCTAssertTrue(l.entries.contains { $0.path == "src/sub/ümlaut b.bin" }, "existing entries stay")

        // Rename a folder and delete a file.
        XCTAssertEqual(run(["rn", archive.path, "-y", "-spd", "--", "src/sub", "src/renamed"]).exitCode, 0)
        XCTAssertEqual(run(["d", archive.path, "-y", "-spd", "--", "src/a.txt"]).exitCode, 0)
        let after = ArchiveListingParser.parse(run(["l", "-slt", archive.path]).outputText).entries.map(\.path)
        XCTAssertTrue(after.contains("src/renamed/a-copy.txt"))
        XCTAssertFalse(after.contains("src/a.txt"))
    }

    func testProgressIsReported() throws {
        try Data((0..<8_000_000).map { _ in UInt8.random(in: 0...255) }).write(to: dir.appendingPathComponent("big.bin"))
        let p = SevenZipProcess(executable: exe, arguments: ["a", "big.7z", "-mx=9", "-mmt=1"] + SevenZipArgs.common + ["--", "big.bin"],
                                currentDirectory: dir)
        var snapshots: [ProgressSnapshot] = []
        p.onProgress = { snapshots.append($0) }
        let done = expectation(description: "7zz")
        p.start { _ in done.fulfill() }
        wait(for: [done], timeout: 120)
        XCTAssertFalse(snapshots.isEmpty, "expected progress updates")
    }

    func testVersionBanner() {
        let banner = SevenZipLocator.versionBanner(of: exe)
        XCTAssertNotNil(banner)
        XCTAssertNotNil(banner.flatMap(SevenZipLocator.version(fromBanner:)))
    }
}
