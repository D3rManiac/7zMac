import Foundation

/// One snapshot of the progress line 7-Zip prints with `-bsp1`,
/// e.g. ` 42% 3 + Photos/IMG_0001.jpg` or ` 87% - docs/readme.txt`.
public struct ProgressSnapshot: Equatable {
    public var percent: Int
    public var filesDone: Int?
    public var currentFile: String?

    public init(percent: Int, filesDone: Int? = nil, currentFile: String? = nil) {
        self.percent = percent
        self.filesDone = filesDone
        self.currentFile = currentFile
    }
}

public enum ProgressParser {
    private static let regex = try! NSRegularExpression(
        pattern: #"^\s*(\d{1,3})%(?:\s+(\d+))?(?:\s+[+\-=.TURDA]\s+(.*))?\s*$"#
    )

    public static func parse(_ line: String) -> ProgressSnapshot? {
        let ns = line as NSString
        guard let m = regex.firstMatch(in: line, range: NSRange(location: 0, length: ns.length)) else {
            return nil
        }
        func group(_ i: Int) -> String? {
            let r = m.range(at: i)
            return r.location == NSNotFound ? nil : ns.substring(with: r)
        }
        guard let pct = group(1).flatMap(Int.init) else { return nil }
        let file = group(3)?.trimmingCharacters(in: .whitespaces)
        return ProgressSnapshot(
            percent: min(pct, 100),
            filesDone: group(2).flatMap(Int.init),
            currentFile: (file?.isEmpty ?? true) ? nil : file
        )
    }
}
