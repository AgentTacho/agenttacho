import Foundation

/// Moves records of foreign working directories (sessions that ran on
/// another machine, spec 051 FR-004) to the local repository their deepest
/// matching folder name names (spec 051 FR-005 to FR-008).
///
/// Pure: it compares folder names of the records' projects with the names
/// of local repository projects in the same records and never touches the
/// file system (spec 051 FR-007, FR-011, SC-004). The coordinator keeps one
/// matcher across refreshes, so decisions are reused while the set of local
/// repository names stays the same (spec 051 research R5).
public struct ForeignProjectMatcher {
    /// What a foreign working directory counts for (data-model.md
    /// `ForeignProjectMatcher.decisions`).
    enum Decision: Equatable {
        /// The one local repository its deciding folder name names.
        case match(Project)
        /// No folder name names a local repository: it keeps its own project.
        case own
        /// The deciding folder name names `count` local repositories: it
        /// keeps its own project (spec 051 FR-006).
        case ambiguous(name: String, count: Int)
    }

    /// The numbers of the summary line (data-model.md
    /// `ForeignProjectMatcher.lastSummary`).
    struct Summary: Equatable {
        var foreign: Int
        var matched: Int
        var own: Int
    }

    /// Local repository name to the root paths of the repositories with
    /// that name, from the last run (data-model.md
    /// `ForeignProjectMatcher.localNames`).
    private var localNames: [String: Set<String>] = [:]
    /// Per foreign root path, the decision under `localNames`; cleared when
    /// they change (data-model.md `ForeignProjectMatcher.decisions`).
    private var decisions: [String: Decision] = [:]
    /// The numbers of the last written summary line, nil before the first
    /// (spec 051 FR-006).
    private var lastSummary: Summary?
    /// Per ambiguous name, the count of local repositories last written
    /// (spec 051 FR-006).
    private var ambiguityCounts: [String: Int] = [:]
    /// Decisions taken since creation; at most one per foreign directory per
    /// change of the local names (spec 051 SC-004).
    private(set) var decisionCount = 0

    public init() {}

    /// Rewrites the project of every record whose foreign working directory
    /// matches exactly one local repository, and returns the diagnostic
    /// lines of this run (spec 051 FR-005 to FR-007, research R7). Only
    /// `project` changes, so totals per account and day stay the same
    /// (spec 051 FR-007, SC-002). Without `writeLog` the memo is kept but
    /// no line is returned and the log state stays as it was, for a refresh
    /// whose records are incomplete (spec 051 FR-006, SC-004).
    public mutating func apply(_ records: inout [UsageRecord], writeLog: Bool = true) -> [DiagnosticMessage] {
        // Local repositories of this refresh, across all harnesses and
        // accounts; plain folders and foreign projects never count (spec
        // 051 FR-005, clarification Q1).
        var names: [String: Set<String>] = [:]
        for record in records {
            guard let project = record.project, project.kind == .repository else { continue }
            names[project.name, default: []].insert(project.rootPath)
        }
        if names != localNames {
            localNames = names
            decisions = [:]
        }

        var foreignRoots: Set<String> = []
        for index in records.indices {
            guard let project = records[index].project, project.kind == .foreign else { continue }
            foreignRoots.insert(project.rootPath)
            let decision = decide(project.rootPath)
            if case .match(let local) = decision {
                records[index].project = local
            }
        }
        return writeLog ? messages(for: foreignRoots) : []
    }

    /// The memoized decision for one foreign root path: the deepest folder
    /// name that names any local repository decides; shallower names are
    /// not tried (spec 051 FR-005, FR-006).
    private mutating func decide(_ rootPath: String) -> Decision {
        if let known = decisions[rootPath] { return known }
        decisionCount += 1
        var decision = Decision.own
        for name in rootPath.split(separator: "/").reversed() {
            guard let roots = localNames[String(name)] else { continue }
            if roots.count == 1, let root = roots.first {
                decision = .match(Project(rootPath: root, kind: .repository))
            } else {
                decision = .ambiguous(name: String(name), count: roots.count)
            }
            break
        }
        decisions[rootPath] = decision
        return decision
    }

    /// The summary line, written the first time foreign directories are seen
    /// and again when its numbers change, then one note per ambiguous name
    /// whose count changed (spec 051 FR-006, research R7).
    private mutating func messages(for foreignRoots: Set<String>) -> [DiagnosticMessage] {
        guard !foreignRoots.isEmpty else { return [] }
        var matched = 0
        var ambiguous: [String: Int] = [:]
        for root in foreignRoots {
            switch decisions[root] {
            case .match?: matched += 1
            case .ambiguous(let name, let count)?: ambiguous[name] = count
            case .own?, nil: break
            }
        }
        var result: [DiagnosticMessage] = []
        let summary = Summary(foreign: foreignRoots.count, matched: matched, own: foreignRoots.count - matched)
        if summary != lastSummary {
            lastSummary = summary
            result.append(DiagnosticMessage(level: .info, text:
                "foreign working directories: \(summary.foreign), matched \(summary.matched), own project \(summary.own)"))
        }
        for name in ambiguous.keys.sorted() where ambiguityCounts[name] != ambiguous[name] {
            let count = ambiguous[name]!
            ambiguityCounts[name] = count
            result.append(DiagnosticMessage(level: .info, text:
                "foreign project name \"\(name)\" names \(count) local repositories; sessions keep their own project"))
        }
        return result
    }
}
