import XCTest
@testable import SevenZipKit

final class ListingParserTests: XCTestCase {
    let sample = """

    7-Zip (z) 26.06 (arm64) : Copyright (c) 1999-2026 Igor Pavlov : 2026-11-06

    Listing archive: big.7z

    --
    Path = big.7z
    Type = 7z
    Physical Size = 60003837
    Headers Size = 122
    Method = LZMA2:26
    Solid = -
    Blocks = 1

    ----------
    Path = docs
    Folder = +
    Size = 0
    Packed Size = 0
    Modified = 2026-12-09 11:29:43.6281012
    Attributes = D drwxr-xr-x
    Encrypted = -

    Path = docs/readme = first.txt
    Folder = -
    Size = 6
    Packed Size = 4
    Modified = 2026-12-09 11:29:43
    Attributes = A -rw-r--r--
    Encrypted = +
    CRC = 363A3020
    Method = LZMA2:26 7zAES:19

    Path = photos/2026/ümlaut.jpg
    Folder = -
    Size = 100
    Packed Size = 90
    Modified = 2026-12-09 11:29:43
    Attributes = A -rw-r--r--

    """

    func testProperties() {
        let l = ArchiveListingParser.parse(sample)
        XCTAssertEqual(l.type, "7z")
        XCTAssertEqual(l.physicalSize, 60003837)
        XCTAssertEqual(l.method, "LZMA2:26")
        XCTAssertFalse(l.isSolid)
    }

    func testEntries() {
        let l = ArchiveListingParser.parse(sample)
        XCTAssertEqual(l.entries.count, 3)
        XCTAssertTrue(l.entries[0].isFolder)
        XCTAssertEqual(l.entries[1].path, "docs/readme = first.txt")
        XCTAssertEqual(l.entries[1].size, 6)
        XCTAssertTrue(l.entries[1].isEncrypted)
        XCTAssertEqual(l.entries[1].crc, "363A3020")
        XCTAssertNotNil(l.entries[1].modified)
        XCTAssertTrue(l.hasEncryptedEntries)
    }

    func testBareListing() {
        let bare = "Path = a.txt\nFolder = -\nSize = 3\n\nPath = b/c.txt\nSize = 4\n"
        let l = ArchiveListingParser.parse(bare)
        XCTAssertEqual(l.entries.map(\.path), ["a.txt", "b/c.txt"])
    }

    func testTreeCreatesImplicitFolders() {
        let tree = ArchiveTree(entries: ArchiveListingParser.parse(sample).entries)
        XCTAssertEqual(tree.root.sortedChildren.map(\.name), ["docs", "photos"])
        let photos = tree.node(at: "photos")
        XCTAssertNotNil(photos)
        XCTAssertTrue(photos!.isFolder)
        XCTAssertEqual(photos!.totalSize, 100)
        XCTAssertEqual(tree.node(at: "photos/2026")?.children.count, 1)
        XCTAssertEqual(tree.root.fileCount, 2)
        XCTAssertEqual(tree.root.folderCount, 3)
    }

    func testDateParsing() {
        let d = ArchiveListingParser.parseDate("2026-12-09 11:29:43.5")
        let c = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: d!)
        XCTAssertEqual(c.year, 2026); XCTAssertEqual(c.hour, 11); XCTAssertEqual(c.second, 43)
    }

    func testUTCDateParsing() {
        // Output of `-slmu`: UTC with trailing "Z" (used for creation dates on extract).
        let d = ArchiveListingParser.parseDate("2019-03-01 08:00:00.2500000Z")
        XCTAssertEqual(d?.timeIntervalSince1970 ?? 0, 1_551_427_200.25, accuracy: 0.001)
        XCTAssertNil(ArchiveListingParser.parseDate("Z"))
    }
}

final class TerminalAndProgressTests: XCTestCase {
    func testBackspaceEmulation() {
        var t = TerminalLineBuffer()
        _ = t.feed("  0%\u{8}\u{8}\u{8}\u{8}    \u{8}\u{8}\u{8}\u{8} 13% + big.bin")
        XCTAssertEqual(t.currentLine, " 13% + big.bin")
        let done = t.feed("\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}              \u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}\u{8}Everything is Ok\n")
        XCTAssertEqual(done, ["Everything is Ok"])
    }

    func testProgressParsing() {
        XCTAssertEqual(ProgressParser.parse(" 13% + big.bin"), ProgressSnapshot(percent: 13, filesDone: nil, currentFile: "big.bin"))
        XCTAssertEqual(ProgressParser.parse(" 45% 12 - dir/file name.txt"), ProgressSnapshot(percent: 45, filesDone: 12, currentFile: "dir/file name.txt"))
        XCTAssertEqual(ProgressParser.parse("  0%"), ProgressSnapshot(percent: 0))
        XCTAssertNil(ProgressParser.parse("Everything is Ok"))
    }

    func testUTF8Decoder() {
        var d = UTF8ChunkDecoder()
        let bytes = Array("aü".utf8) // 61 C3 BC
        XCTAssertEqual(d.decode(Data(bytes[0..<2])), "a")
        XCTAssertEqual(d.decode(Data(bytes[2...])), "ü")
    }
}

final class OptionsTests: XCTestCase {
    func testSevenZipSwitches() {
        var o = CompressionOptions(archiveURL: URL(fileURLWithPath: "/tmp/a.7z"))
        o.level = .ultra
        o.password = "secret"
        o.encryptFileNames = true
        o.volumeSize = "100m"
        let s = o.switches()
        XCTAssertTrue(s.contains("-t7z"))
        XCTAssertTrue(s.contains("-mx=9"))
        XCTAssertTrue(s.contains("-p"))
        XCTAssertTrue(s.contains("-mhe=on"))
        XCTAssertTrue(s.contains("-v100m"))
        XCTAssertFalse(s.contains { $0.contains("secret") }, "password must never be on the command line")
    }

    func testFormatDetection() {
        XCTAssertEqual(ArchiveFormat.from(fileName: "x.tar.gz"), .tarGz)
        XCTAssertEqual(ArchiveFormat.from(fileName: "x.TGZ"), .tarGz)
        XCTAssertEqual(ArchiveFormat.from(fileName: "x.7z"), .sevenZip)
        XCTAssertNil(ArchiveFormat.from(fileName: "x.rar"))
    }

    func testSplitParameters() {
        XCTAssertEqual(CompressionOptions.splitParameters(#"-mqs=on  -x!"a b.txt""#), ["-mqs=on", "-x!a b.txt"])
    }

    func testExtractArguments() {
        var e = ExtractionOptions(destination: URL(fileURLWithPath: "/tmp/out"))
        e.overwrite = .skip
        let a = e.arguments(archive: URL(fileURLWithPath: "/tmp/a.zip"), items: ["x/*.txt"])
        XCTAssertEqual(a.first, "x")
        XCTAssertTrue(a.contains("-o/tmp/out"))
        XCTAssertTrue(a.contains("-aos"))
        XCTAssertTrue(a.contains("-spd"))
        XCTAssertEqual(a.last, "x/*.txt")
    }
}
