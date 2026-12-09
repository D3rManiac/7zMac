import Foundation

/// 7-Zip draws its progress indicator by printing text, then backspaces,
/// then new text over it – just like on a real terminal. This tiny terminal
/// emulator replays those control characters so we can read the line that
/// is currently "on screen" (the progress) and collect the finished lines
/// (the log) separately.
public struct TerminalLineBuffer {
    private var chars: [Character] = []
    private var cursor = 0

    public init() {}

    /// Feeds text into the buffer. Returns every line that was completed by a newline.
    public mutating func feed(_ text: String) -> [String] {
        var finished: [String] = []
        for ch in text {
            switch ch {
            case "\u{8}": // backspace
                if cursor > 0 { cursor -= 1 }
            case "\r":
                cursor = 0
            case "\n", "\r\n":
                finished.append(currentLine)
                chars.removeAll(keepingCapacity: true)
                cursor = 0
            default:
                if cursor < chars.count {
                    chars[cursor] = ch
                } else {
                    chars.append(ch)
                }
                cursor += 1
            }
        }
        return finished
    }

    /// The (unfinished) line currently visible, without trailing blanks.
    public var currentLine: String {
        var s = String(chars)
        while s.last == " " { s.removeLast() }
        return s
    }
}

/// Decodes UTF-8 coming in arbitrary chunks without breaking multi-byte
/// characters that are split across two chunks.
public struct UTF8ChunkDecoder {
    private var pending = Data()

    public init() {}

    public mutating func decode(_ data: Data) -> String {
        pending.append(data)
        guard !pending.isEmpty else { return "" }
        let bytes = [UInt8](pending)
        // Find how many trailing bytes belong to an incomplete sequence.
        var cut = bytes.count
        var i = bytes.count - 1
        var lookback = 0
        while i >= 0 && lookback < 4 {
            let b = bytes[i]
            if b & 0b1100_0000 == 0b1000_0000 { // continuation byte
                i -= 1
                lookback += 1
                continue
            }
            let needed: Int
            if b & 0b1000_0000 == 0 { needed = 1 }
            else if b & 0b1110_0000 == 0b1100_0000 { needed = 2 }
            else if b & 0b1111_0000 == 0b1110_0000 { needed = 3 }
            else if b & 0b1111_1000 == 0b1111_0000 { needed = 4 }
            else { needed = 1 }
            let available = bytes.count - i
            if available < needed { cut = i }
            break
        }
        let complete = Data(bytes[0..<cut])
        pending = Data(bytes[cut...])
        return String(decoding: complete, as: UTF8.self)
    }

    public mutating func flush() -> String {
        defer { pending.removeAll() }
        return String(decoding: pending, as: UTF8.self)
    }
}
