import Foundation

/// Runs one `7zz` command, streams its output, reports progress, answers
/// password prompts and supports cancel / pause.
///
/// All callbacks are delivered on the main queue.
public final class SevenZipProcess {
    public struct Result {
        public var exitCode: Int32
        /// Finished stdout lines (progress redraws removed).
        public var output: [String]
        /// Finished stderr lines.
        public var errors: [String]
        public var wasCancelled: Bool

        public init(exitCode: Int32, output: [String], errors: [String], wasCancelled: Bool) {
            self.exitCode = exitCode
            self.output = output
            self.errors = errors
            self.wasCancelled = wasCancelled
        }

        public var succeeded: Bool { exitCode == 0 && !wasCancelled }
        /// 7-Zip exit code 1 = "Warning (Non fatal error(s))".
        public var hasWarnings: Bool { exitCode == 1 }

        public var outputText: String { output.joined(separator: "\n") }
        public var errorText: String { errors.joined(separator: "\n") }

        /// Human readable error/warning lines collected from both streams.
        public var problemLines: [String] {
            let keywords = ["ERROR", "WARNING", "Wrong password", "Cannot", "Can not", "Unsupported",
                            "Data Error", "CRC Failed", "Headers Error", "Unexpected end", "Is not archive",
                            "There are some data after the end", "No more files", "Not implemented"]
            let all = errors + output
            let hits = all.filter { line in keywords.contains { line.localizedCaseInsensitiveContains($0) } }
            return hits.isEmpty ? errors.filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty } : hits
        }

        public var looksLikeWrongPassword: Bool {
            (output + errors).contains { $0.localizedCaseInsensitiveContains("Wrong password") }
        }
    }

    /// Environment for every 7zz invocation: force UTF-8 so file names with
    /// umlauts etc. survive even when the app was started from Finder.
    public static var environment: [String: String] {
        var env = ProcessInfo.processInfo.environment
        env["LC_ALL"] = "en_US.UTF-8"
        env["LANG"] = "en_US.UTF-8"
        return env
    }

    public let executable: URL
    public let arguments: [String]
    public var currentDirectory: URL?
    /// Connect stdout to this pipe instead of capturing it (for `-so` pipelines).
    public var standardOutputPipe: Pipe?
    /// Read stdin from this pipe instead of using it for password answers (for `-si`).
    public var standardInputPipe: Pipe?

    public var onProgress: ((ProgressSnapshot) -> Void)?
    public var onLine: ((String) -> Void)?
    /// Asked whenever 7-Zip prompts for a password. Return `nil` to cancel.
    public var onPasswordRequest: (() -> String?)?

    private let process = Process()
    private let queue = DispatchQueue(label: "SevenZipProcess")
    private var outDecoder = UTF8ChunkDecoder()
    private var errDecoder = UTF8ChunkDecoder()
    private var outTerminal = TerminalLineBuffer()
    private var errTerminal = TerminalLineBuffer()
    private var promptTail = ""
    private var outputLines: [String] = []
    private var errorLines: [String] = []
    private var cancelled = false
    private var inputHandle: FileHandle?
    private var lastProgress: ProgressSnapshot?

    public private(set) var isRunning = false
    public private(set) var isPaused = false

    public init(executable: URL, arguments: [String], currentDirectory: URL? = nil) {
        self.executable = executable
        self.arguments = arguments
        self.currentDirectory = currentDirectory
    }

    public var processIdentifier: Int32 { process.processIdentifier }

    /// Starts the process. `completion` is called on the main queue.
    public func start(completion: @escaping (Result) -> Void) {
        process.executableURL = executable
        process.arguments = arguments
        process.environment = Self.environment
        if let currentDirectory { process.currentDirectoryURL = currentDirectory }

        let group = DispatchGroup()

        if let standardInputPipe {
            process.standardInput = standardInputPipe
        } else {
            let inPipe = Pipe()
            process.standardInput = inPipe
            inputHandle = inPipe.fileHandleForWriting
        }

        if let standardOutputPipe {
            process.standardOutput = standardOutputPipe
        } else {
            let outPipe = Pipe()
            process.standardOutput = outPipe
            group.enter()
            outPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
                let data = h.availableData
                if data.isEmpty {
                    h.readabilityHandler = nil
                    group.leave()
                    return
                }
                self?.queue.sync { self?.consume(data, isError: false) }
            }
        }

        let errPipe = Pipe()
        process.standardError = errPipe
        group.enter()
        errPipe.fileHandleForReading.readabilityHandler = { [weak self] h in
            let data = h.availableData
            if data.isEmpty {
                h.readabilityHandler = nil
                group.leave()
                return
            }
            self?.queue.sync { self?.consume(data, isError: true) }
        }

        group.enter()
        process.terminationHandler = { _ in group.leave() }

        do {
            try process.run()
            isRunning = true
        } catch {
            let result = Result(exitCode: -1, output: [], errors: ["Could not start 7-Zip: \(error.localizedDescription)"],
                                wasCancelled: false)
            DispatchQueue.main.async { completion(result) }
            return
        }

        group.notify(queue: queue) { [weak self] in
            guard let self else { return }
            self.finishStreams()
            try? self.inputHandle?.close()
            let result = Result(exitCode: self.process.terminationStatus,
                                output: self.outputLines,
                                errors: self.errorLines,
                                wasCancelled: self.cancelled)
            DispatchQueue.main.async {
                self.isRunning = false
                completion(result)
            }
        }
    }

    public func run() async -> Result {
        await withCheckedContinuation { cont in
            DispatchQueue.main.async {
                self.start { cont.resume(returning: $0) }
            }
        }
    }

    // MARK: - Control

    public func cancel() {
        guard isRunning else { return }
        cancelled = true
        if isPaused { resume() }
        // While 7zz waits for a password it ignores SIGINT – end of input stops it at once.
        try? inputHandle?.close()
        inputHandle = nil
        kill(process.processIdentifier, SIGINT)
        let pid = process.processIdentifier
        DispatchQueue.global().asyncAfter(deadline: .now() + 4) { [weak self] in
            if self?.process.isRunning == true { kill(pid, SIGKILL) }
        }
    }

    public func pause() {
        guard isRunning, !isPaused else { return }
        kill(process.processIdentifier, SIGSTOP)
        isPaused = true
    }

    public func resume() {
        guard isRunning, isPaused else { return }
        kill(process.processIdentifier, SIGCONT)
        isPaused = false
    }

    // MARK: - Output handling (runs on `queue`)

    private func consume(_ data: Data, isError: Bool) {
        let text = isError ? errDecoder.decode(data) : outDecoder.decode(data)
        guard !text.isEmpty else { return }
        let finished: [String]
        let current: String
        if isError {
            finished = errTerminal.feed(text)
            current = errTerminal.currentLine
        } else {
            finished = outTerminal.feed(text)
            current = outTerminal.currentLine
        }
        for line in finished {
            if isError { errorLines.append(line) } else { outputLines.append(line) }
            if let onLine {
                DispatchQueue.main.async { onLine(line) }
            }
        }
        if let snap = ProgressParser.parse(current), snap != lastProgress {
            lastProgress = snap
            if let onProgress { DispatchQueue.main.async { onProgress(snap) } }
        }
        detectPasswordPrompt(in: text)
    }

    private func finishStreams() {
        for line in outTerminal.feed(outDecoder.flush() + "\n") where !line.isEmpty { outputLines.append(line) }
        for line in errTerminal.feed(errDecoder.flush() + "\n") where !line.isEmpty { errorLines.append(line) }
    }

    private func detectPasswordPrompt(in text: String) {
        guard standardInputPipe == nil else { return }
        promptTail += text
        while let r = promptTail.range(of: "password:", options: .caseInsensitive) {
            promptTail = String(promptTail[r.upperBound...])
            requestPassword()
        }
        if promptTail.count > 40 { promptTail = String(promptTail.suffix(20)) }
    }

    private func requestPassword() {
        DispatchQueue.main.async { [weak self] in
            guard let self, self.isRunning else { return }
            if let pw = self.onPasswordRequest?() {
                let data = Data((pw + "\n").utf8)
                try? self.inputHandle?.write(contentsOf: data)
            } else {
                self.cancel()
            }
        }
    }
}

// State is confined to `queue` / the main queue; see above.
extension SevenZipProcess: @unchecked Sendable {}
