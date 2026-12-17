import Foundation

/// The color role of one rendered log line (design 2026-12-16): the app
/// maps each role to a color, like `BarTone`; the decision which level gets
/// which role is made here, without AppKit or SwiftUI types.
public enum LogLineTone: Equatable, Sendable {
    /// No color: info lines and legacy lines without a level.
    case neutral
    /// The system orange: warnings.
    case warning
    /// The system red: errors.
    case error
}

/// The Log tab's texts (design 2026-12-16): the header over the list, the
/// empty-state message and each line's color role. Pure text and roles, so
/// it is tested here; the tab in `AgentTacho` only renders them.
public struct LogTabPresentation: Equatable, Sendable {
    /// The number of lines the tab reads from the log file.
    public let lineLimit: Int

    public init(lineLimit: Int) {
        self.lineLimit = lineLimit
    }

    /// The header over the list. `problems` counts the warning and error
    /// lines among the `total` lines read.
    public func header(total: Int, problems: Int, showsAll: Bool, path: String) -> String {
        guard total > 0 else { return "No log entries yet." }
        if showsAll { return "Newest \(total) lines of \(path)" }
        return "\(problems) warnings and errors of \(total) lines of \(path)"
    }

    /// The message shown when the list is empty. Empty when the log itself
    /// has no lines, so no message sits over an empty log.
    public func emptyMessage(hasLines: Bool, showsAll: Bool) -> String {
        guard hasLines else { return "" }
        return showsAll ? "No log entries to show." : "No warnings or errors in the last \(lineLimit) lines."
    }

    /// The color role of one line: errors red, warnings orange, info and
    /// legacy lines without a level neutral.
    public func tone(of line: LogLine) -> LogLineTone {
        switch line.level {
        case .error: .error
        case .warning: .warning
        case .info, nil: .neutral
        }
    }
}
