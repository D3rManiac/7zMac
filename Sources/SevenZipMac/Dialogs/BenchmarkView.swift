import AppKit
import SevenZipKit
import SwiftUI

/// Tools ▸ Benchmark – runs `7zz b` and shows its results live.
struct BenchmarkView: View {
    @State private var lines: [String] = []
    @State private var process: SevenZipProcess?
    @State private var dictionary = 25
    @State private var threads = ProcessInfo.processInfo.activeProcessorCount
    @State private var passes = 3

    private let cpu = ProcessInfo.processInfo.activeProcessorCount

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 16) {
                Picker(L("Dictionary size:"), selection: $dictionary) {
                    ForEach([22, 23, 24, 25, 26, 27, 28], id: \.self) { exp in
                        Text("\(1 << (exp - 20)) MB").tag(exp)
                    }
                }.frame(width: 220)
                Picker(L("CPU threads:"), selection: $threads) {
                    ForEach(1...max(1, cpu * 2), id: \.self) { Text("\($0)").tag($0) }
                }.frame(width: 170)
                Picker(L("Passes:"), selection: $passes) {
                    ForEach([1, 2, 3, 5, 10], id: \.self) { Text("\($0)").tag($0) }
                }.frame(width: 130)
                Spacer()
                if process == nil {
                    Button(L("Start")) { start() }.keyboardShortcut(.defaultAction)
                } else {
                    Button(L("Stop")) { process?.cancel() }
                }
            }

            ScrollViewReader { proxy in
                ScrollView([.vertical, .horizontal]) {
                    Text(lines.joined(separator: "\n"))
                        .font(.system(size: 11.5, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(8)
                    Color.clear.frame(height: 1).id("bottom")
                }
                .background(Color(nsColor: .textBackgroundColor))
                .border(Color(nsColor: .separatorColor))
                .onChange(of: lines.count) { _, _ in proxy.scrollTo("bottom") }
            }

            if let total = lines.last(where: { $0.hasPrefix("Tot:") }) {
                Text(L("Total rating:") + " " + (total.split(separator: " ").last.map(String.init) ?? "") + " MIPS")
                    .font(.headline)
            } else if process != nil {
                HStack { ProgressView().controlSize(.small); Text(L("Running…")).foregroundStyle(.secondary) }
            }
        }
        .padding(16)
        .frame(minWidth: 640, minHeight: 380)
        .onDisappear { process?.cancel() }
    }

    private func start() {
        guard let exe = SevenZip.requireExecutable() else { return }
        lines = []
        let p = SevenZipProcess(executable: exe, arguments: ["b", "\(passes)", "-md\(dictionary)", "-mmt\(threads)"])
        p.onLine = { line in lines.append(line) }
        process = p
        p.start { _ in process = nil }
    }
}
