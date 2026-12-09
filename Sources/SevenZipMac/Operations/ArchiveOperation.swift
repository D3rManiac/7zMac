import AppKit
import SevenZipKit
import SwiftUI

/// The state of one long-running job (compress, extract, test, …) shown in a progress window.
@MainActor
final class ArchiveOperation: ObservableObject {
    enum State { case running, paused, finished, cancelled }

    let title: String
    let subject: String
    @Published var percent: Double = 0
    @Published var currentFile = ""
    @Published var filesDone: Int?
    @Published var state: State = .running
    @Published var elapsed: TimeInterval = 0
    /// Total amount of data that will be processed (if known) – for speed/remaining time.
    @Published var totalBytes: UInt64?

    private let startDate = Date()
    private var timer: Timer?
    private var pausedAt: Date?
    private var pausedTotal: TimeInterval = 0

    var processes: [SevenZipProcess] = []
    /// For jobs that are not 7zz processes (split / combine).
    var cancelHandler: (() -> Void)?
    private(set) var isCancelled = false

    init(title: String, subject: String) {
        self.title = title
        self.subject = subject
        timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.tick() }
        }
    }

    private func tick() {
        guard state == .running else { return }
        elapsed = Date().timeIntervalSince(startDate) - pausedTotal
    }

    var processedBytes: UInt64? {
        totalBytes.map { UInt64(Double($0) * percent / 100) }
    }

    var speed: Double? {
        guard let processed = processedBytes, elapsed > 0.5 else { return nil }
        return Double(processed) / elapsed
    }

    var remaining: TimeInterval? {
        guard percent > 1, elapsed > 1 else { return nil }
        return elapsed * (100 - percent) / percent
    }

    func apply(_ snapshot: ProgressSnapshot) {
        percent = Double(snapshot.percent)
        if let f = snapshot.filesDone { filesDone = f }
        if let file = snapshot.currentFile { currentFile = file }
    }

    func togglePause() {
        if state == .paused {
            processes.forEach { $0.resume() }
            if let pausedAt { pausedTotal += Date().timeIntervalSince(pausedAt) }
            pausedAt = nil
            state = .running
        } else if state == .running {
            processes.forEach { $0.pause() }
            pausedAt = Date()
            state = .paused
        }
    }

    func cancel() {
        isCancelled = true
        processes.forEach { $0.cancel() }
        cancelHandler?()
        state = .cancelled
    }

    func finish() {
        timer?.invalidate()
        timer = nil
        if state != .cancelled { state = .finished }
    }
}

/// The progress window, modelled after the Windows 7-Zip progress dialog.
struct ProgressDialogView: View {
    @ObservedObject var operation: ArchiveOperation

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(operation.subject)
                .font(.headline)
                .lineLimit(1)
                .truncationMode(.middle)

            Grid(alignment: .leading, horizontalSpacing: 12, verticalSpacing: 4) {
                GridRow {
                    Text(L("Elapsed time:")).foregroundStyle(.secondary)
                    Text(Fmt.duration(operation.elapsed)).monospacedDigit()
                    Text(L("Total size:")).foregroundStyle(.secondary)
                    Text(Fmt.size(operation.totalBytes)).monospacedDigit()
                }
                GridRow {
                    Text(L("Remaining time:")).foregroundStyle(.secondary)
                    Text(operation.remaining.map(Fmt.duration) ?? "").monospacedDigit()
                    Text(L("Speed:")).foregroundStyle(.secondary)
                    Text(operation.speed.map { Fmt.size(UInt64($0)) + "/s" } ?? "").monospacedDigit()
                }
                GridRow {
                    Text(L("Files:")).foregroundStyle(.secondary)
                    Text(operation.filesDone.map { "\($0)" } ?? "").monospacedDigit()
                    Text(L("Processed:")).foregroundStyle(.secondary)
                    Text(Fmt.size(operation.processedBytes)).monospacedDigit()
                }
            }
            .font(.callout)

            Text(operation.currentFile.isEmpty ? " " : operation.currentFile)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: .infinity, alignment: .leading)

            ProgressView(value: operation.percent, total: 100)

            HStack {
                Text("\(Int(operation.percent))%").monospacedDigit().foregroundStyle(.secondary)
                Spacer()
                Button(operation.state == .paused ? L("Continue") : L("Pause")) {
                    operation.togglePause()
                }
                .disabled(operation.processes.isEmpty)
                Button(L("Cancel")) { operation.cancel() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 480)
    }
}

/// Shows the operation's problems (errors and warnings) after it finished.
struct ProblemsView: View {
    let headline: String
    let lines: [String]
    let close: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(headline, systemImage: "exclamationmark.triangle.fill")
                .font(.headline)
                .foregroundStyle(.orange)
            ScrollView {
                Text(lines.joined(separator: "\n"))
                    .font(.system(.callout, design: .monospaced))
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(8)
            }
            .background(Color(nsColor: .textBackgroundColor))
            .border(Color(nsColor: .separatorColor))
            HStack {
                Button(L("Copy")) {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(lines.joined(separator: "\n"), forType: .string)
                }
                Spacer()
                Button(L("Close"), action: close).keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 560, height: 340)
    }
}
