import Foundation

/// What decides which usage records count for which account (spec 050
/// FR-010, research R7). When it differs between two refreshes, a budget's
/// spend can jump without any use, so the coordinator discards the burn rate
/// observations of all budgets: a record can move between any two accounts.
/// Names, icons, thresholds, live limits, intervals and the budgets
/// themselves are left out on purpose; a budget's amount, period and members
/// have a check of their own (spec 017 FR-003).
struct RecordSources: Equatable, Sendable {
    /// One account's part, with every directory as it takes effect, so an
    /// empty field equals the default one.
    struct Source: Equatable, Sendable {
        let type: String
        let harness: Harness
        /// The Claude Code directory or the Codex home; nil for OpenCode.
        let directory: String?
        let additionalDirectories: Set<String>
        /// Token-based accounts only.
        let sessionKind: SessionKind?
        let condition: MatchCondition?
        /// Subscription accounts only: a token-based account has none.
        let customMarker: String?
    }

    let openCodeDirectories: Set<String>
    /// By id: attribution does not depend on the order of the list.
    let accounts: [String: Source]

    init(_ configuration: Configuration, paths: Paths = Paths()) {
        // The default directory is always read, listed or not.
        openCodeDirectories = Self.effective([Paths.defaultOpenCodeDirectory] + configuration.openCodeDirectories, paths: paths)
        accounts = Dictionary(configuration.accounts.map { account in
            let settings = account.kind.tokenBased
            let directory = account.agentDirectory(for: account.harness).map(paths.expand)
            return (account.id, Source(type: account.kind.typeName, harness: account.harness,
                                       directory: directory,
                                       // The account's own directory claims its records already.
                                       additionalDirectories: Self.effective(account.kind.additionalSessionDirectories, paths: paths)
                                           .subtracting(directory.map { [$0] } ?? []),
                                       sessionKind: settings?.sessionKind, condition: settings?.effectiveCondition,
                                       customMarker: settings == nil ? account.customMarker.flatMap { $0.isEmpty ? nil : $0 } : nil))
        }, uniquingKeysWith: { first, _ in first })
    }

    private static func effective(_ entries: [String], paths: Paths) -> Set<String> {
        Set(entries.compactMap { AccountDirectory.trimmed($0).map(paths.expand) })
    }
}
