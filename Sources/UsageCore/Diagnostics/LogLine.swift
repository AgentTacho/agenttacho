import Foundation

/// One parsed diagnostic line. `level` is nil for lines written before
/// levels existed and for lines that do not parse.
public struct LogLine: Equatable, Sendable {
    public let raw: String
    public let timestamp: String
    public let level: LogLevel?
    public let source: String?
    public let message: String

    public init(raw: String) {
        self.raw = raw
        let parts = raw.split(separator: " ", maxSplits: 2, omittingEmptySubsequences: false)
        guard parts.count == 3 else {
            timestamp = ""
            level = nil
            source = nil
            message = raw
            return
        }
        if let token = LogLevel(fileToken: String(parts[1])) {
            timestamp = String(parts[0])
            level = token
            let parsed = Self.sourceAndMessage(String(parts[2]))
            source = parsed.source
            message = parsed.message
        } else if parts[1].hasPrefix("[") {
            timestamp = String(parts[0])
            level = nil
            let parsed = Self.sourceAndMessage(String(parts[1]) + " " + String(parts[2]))
            source = parsed.source
            message = parsed.message
        } else {
            timestamp = ""
            level = nil
            source = nil
            message = raw
        }
    }

    public var isProblem: Bool { level == .warning || level == .error }

    private static func sourceAndMessage(_ text: String) -> (source: String?, message: String) {
        guard text.hasPrefix("["), let close = text.firstIndex(of: "]") else {
            return (nil, text)
        }
        let source = String(text[text.index(after: text.startIndex)..<close])
        var rest = text[text.index(after: close)...]
        if rest.hasPrefix(" ") { rest = rest.dropFirst() }
        return (source, String(rest))
    }
}

public enum LogFilter: Sendable {
    case problems
    case all

    public func apply(to lines: [LogLine]) -> [LogLine] {
        switch self {
        case .problems: lines.filter(\.isProblem)
        case .all: lines
        }
    }
}
