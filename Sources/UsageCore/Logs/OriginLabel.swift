import Foundation

/// The origin label of a folder that a wildcard entry matched: the folder
/// names at the entry's `*` positions, joined with `/` (spec 051 FR-009,
/// research R6). For `~/agent-sessions/harvest/*/*/agents/claude` and
/// `~/agent-sessions/harvest/hostA/main/agents/claude` it is `hostA/main`.
public enum OriginLabel {
    /// The most labels a wildcard log line names (spec 051 FR-010).
    public static let shownInLog = 10

    /// nil when the entry has no `*` or the matched path has another number
    /// of folders than the entry. The entry is normalized as
    /// `WildcardExpander` does it, so the positions line up with the path
    /// the expander returned; a `*` that matched part of a folder name gives
    /// the whole folder name (spec 051 FR-009).
    public static func label(entry: String, path: String, paths: Paths) -> String? {
        let normalized = SessionDirectoryEntry.normalized(entry.trimmingCharacters(in: .whitespacesAndNewlines), paths: paths)
        let pattern = SessionDirectoryEntry.components(of: normalized)
        let matched = SessionDirectoryEntry.components(of: path)
        guard pattern.contains(where: { $0.contains("*") }), pattern.count == matched.count else { return nil }
        return zip(pattern, matched).filter { $0.0.contains("*") }.map(\.1).joined(separator: "/")
    }

    /// The suffix of a wildcard log line: `, origins: a, b (+N more)` with
    /// the sorted labels, at most `shownInLog` of them; empty without labels
    /// (spec 051 FR-010, research R7).
    public static func logSuffix<S: Sequence>(_ labels: S) -> String where S.Element == String {
        let sorted = Set(labels).sorted()
        guard !sorted.isEmpty else { return "" }
        let shown = sorted.prefix(shownInLog).joined(separator: ", ")
        let more = sorted.count - min(sorted.count, shownInLog)
        return ", origins: " + shown + (more > 0 ? " (+\(more) more)" : "")
    }
}
