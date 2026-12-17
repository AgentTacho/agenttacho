import AppKit
import SwiftUI
import UsageCore

// MARK: - Log tab

/// The newest lines of the diagnostic log, scrolled to the end and reloaded
/// after every refresh. `DiagnosticLog.tail` reads only the end of the file,
/// so this stays cheap even when the log is at its size cap. The log itself
/// can still be opened in Console or shown in Finder.
struct LogSettingsTab: View {
    let model: AppModel

    /// Lines shown; the file can hold many more.
    private static let lineLimit = 500

    /// The tab's texts and color roles, tested in UsageCore
    /// (design 2026-12-16).
    private static let presentation = LogTabPresentation(lineLimit: Self.lineLimit)

    @State private var lines: [String] = []
    @State private var showsAllLines = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(headerText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Spacer()
                Toggle("Show all lines", isOn: $showsAllLines)
                    .toggleStyle(.checkbox)
                Button("Reload") { reload() }
                Button("Show in Finder") {
                    NSWorkspace.shared.activateFileViewerSelecting([model.log.fileURL])
                }
                .disabled(lines.isEmpty)
                Button("Open in Console") { model.openLog() }
            }
            .controlSize(.small)

            if visible.isEmpty {
                Text(emptyText)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollViewReader { proxy in
                    ScrollView([.vertical, .horizontal]) {
                        VStack(alignment: .leading, spacing: 0) {
                            Text(attributedLines)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .fixedSize()
                                .padding(8)
                            Color.clear.frame(height: 1).id(Self.endMarker)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .clipShape(RoundedRectangle(cornerRadius: 6))
                    .overlay(RoundedRectangle(cornerRadius: 6).stroke(.separator))
                    .onChange(of: lines) { _, _ in proxy.scrollTo(Self.endMarker, anchor: .bottomLeading) }
                    .onAppear { proxy.scrollTo(Self.endMarker, anchor: .bottomLeading) }
                }
            }
        }
        .onAppear { reload() }
        // Every refresh writes its summary to the log.
        .onChange(of: model.snapshot?.generatedAt) { _, _ in reload() }
    }

    private var entries: [LogLine] { lines.map(LogLine.init(raw:)) }

    private var visible: [LogLine] {
        (showsAllLines ? LogFilter.all : .problems).apply(to: entries)
    }

    private var headerText: String {
        Self.presentation.header(total: lines.count, problems: entries.filter(\.isProblem).count,
                                 showsAll: showsAllLines, path: displayPath)
    }

    private var emptyText: String {
        Self.presentation.emptyMessage(hasLines: !lines.isEmpty, showsAll: showsAllLines)
    }

    /// One attributed text so selection spans the lines and the horizontal
    /// scrolling stays. The level word in each line carries the severity for
    /// readers who cannot see the color (design 2026-12-16).
    private var attributedLines: AttributedString {
        var result = AttributedString()
        for line in visible {
            var piece = AttributedString(line.raw + "\n")
            switch Self.presentation.tone(of: line) {
            case .error: piece.foregroundColor = .red
            case .warning: piece.foregroundColor = .orange
            case .neutral: break
            }
            result.append(piece)
        }
        return result
    }

    private static let endMarker = "log-end"

    private var displayPath: String {
        (model.log.fileURL.path as NSString).abbreviatingWithTildeInPath
    }

    private func reload() {
        lines = model.log.tail(lines: Self.lineLimit)
    }
}
