import Foundation
import Testing
@testable import UsageCore

/// The foreign project matcher (spec 051 FR-005 to FR-008, SC-001, SC-002,
/// SC-004; contracts/project-matching.md "ForeignProjectMatcher").
@Suite struct ForeignProjectMatcherTests {
    private static let day1 = Date(timeIntervalSince1970: 1_798_000_000)
    private static let day2 = day1.addingTimeInterval(86_400)

    private func record(_ id: String, _ project: Project?, account: String? = "acc-max", at timestamp: Date = day1,
                        tokens: Int = 100, harness: Harness = .claudeCode) -> UsageRecord {
        UsageRecord(messageId: id, timestamp: timestamp, model: "claude-sonnet-5-5", canonicalModel: "claude-sonnet-5-5",
                    requestId: "req-\(id)", accountId: account, inputTokens: tokens, outputTokens: tokens,
                    cacheWrite5mTokens: 0, cacheWrite1hTokens: 0, cacheReadTokens: 0, costUSD: Decimal(tokens) / 1000,
                    project: project, harness: harness)
    }

    private func repo(_ path: String) -> Project { Project(rootPath: path, kind: .repository) }
    private func folder(_ path: String) -> Project { Project(rootPath: path, kind: .folder) }
    private func foreign(_ path: String) -> Project { Project(rootPath: path, kind: .foreign) }

    private func rootPath(_ records: [UsageRecord], _ id: String) -> String? {
        records.first { $0.messageId == id }?.project?.rootPath
    }

    // MARK: US1 scenarios

    /// US1 scenarios 1 and 2: the repository root and a folder below it.
    @Test func foreignDirectoriesJoinTheLocalRepositoryByFolderName() {
        var records = [
            record("local", repo("/Users/u/code/agenttacho")),
            record("root", foreign("/sandbox/agenttacho")),
            record("deep", foreign("/sandbox/agenttacho/src/deep")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "root") == "/Users/u/code/agenttacho")
        #expect(rootPath(records, "deep") == "/Users/u/code/agenttacho")
        #expect(records.first { $0.messageId == "deep" }?.project?.name == "agenttacho")
        #expect(records.first { $0.messageId == "deep" }?.project?.kind == .repository)
    }

    /// US1 scenario 3: remote-only repositories keep one project per
    /// working directory.
    @Test func remoteOnlyRepositoriesKeepTheirOwnProject() {
        var records = [
            record("local", repo("/Users/u/code/agenttacho")),
            record("a", foreign("/sandbox/experiments")),
            record("b", foreign("/sandbox/experiments/src")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "a") == "/sandbox/experiments")
        #expect(rootPath(records, "b") == "/sandbox/experiments/src")
        #expect(records.first { $0.messageId == "b" }?.project?.kind == .foreign)
    }

    /// US1 scenario 4: the deciding name names two repositories, so the
    /// sessions keep their own project and shallower names are not tried.
    @Test func ambiguousDeepestNameKeepsTheOwnProject() {
        var records = [
            record("l1", repo("/Users/u/code/agenttacho")),
            record("l2", repo("/Users/u/forks/agenttacho")),
            record("l3", repo("/Users/u/code/sandbox")),
            record("f", foreign("/sandbox/agenttacho")),
        ]
        var matcher = ForeignProjectMatcher()
        let messages = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/sandbox/agenttacho")
        #expect(messages.contains {
            $0.text == "foreign project name \"agenttacho\" names 2 local repositories; sessions keep their own project"
        })
    }

    /// US1 scenario 5: `src` is the deepest name with a local project and it
    /// is ambiguous; `agenttacho` above it is not tried.
    @Test func ambiguousSrcDecidesEvenWhenAShallowerNameIsUnique() {
        var records = [
            record("l1", repo("/Users/u/code/agenttacho")),
            record("l2", repo("/Users/u/a/src")),
            record("l3", repo("/Users/u/b/src")),
            record("f", foreign("/sandbox/agenttacho/src")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/sandbox/agenttacho/src")
    }

    /// A unique common name decides (spec 051 edge cases, `src`).
    @Test func uniqueCommonNameDecides() {
        var records = [
            record("l1", repo("/Users/u/code/agenttacho")),
            record("l2", repo("/Users/u/a/src")),
            record("f", foreign("/sandbox/agenttacho/src")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/Users/u/a/src")
    }

    // MARK: Targets

    /// Plain folders are never match targets (clarification Q1).
    @Test func plainFolderProjectsAreNeverTargets() {
        var records = [
            record("l", folder("/Users/u/scratch/agenttacho")),
            record("f", foreign("/sandbox/agenttacho")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/sandbox/agenttacho")
    }

    /// A plain folder named like the repository does not make the name
    /// ambiguous: only repositories count.
    @Test func plainFolderBesideTheRepositoryDoesNotMakeItAmbiguous() {
        var records = [
            record("l1", folder("/Users/u/scratch/agenttacho")),
            record("l2", repo("/Users/u/code/agenttacho")),
            record("f", foreign("/sandbox/agenttacho")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/Users/u/code/agenttacho")
    }

    /// A foreign project never becomes a target, even when another foreign
    /// path carries its name (FR-005).
    @Test func foreignProjectsNeverBecomeTargets() {
        var records = [
            record("a", foreign("/home/dev/agenttacho")),
            record("b", foreign("/sandbox/agenttacho/src")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "a") == "/home/dev/agenttacho")
        #expect(rootPath(records, "b") == "/sandbox/agenttacho/src")
    }

    /// Records without a project and local records are left alone.
    @Test func recordsWithoutProjectStayUnknown() {
        var records = [
            record("l", repo("/Users/u/code/agenttacho")),
            record("none", nil),
        ]
        var matcher = ForeignProjectMatcher()
        let messages = matcher.apply(&records)
        #expect(records.first { $0.messageId == "none" }?.project == nil)
        #expect(rootPath(records, "l") == "/Users/u/code/agenttacho")
        #expect(messages.isEmpty)
    }

    // MARK: Totals

    /// SC-002: totals per account and day do not change.
    @Test func totalsPerAccountAndDayAreUnchanged() {
        let before = [
            record("l1", repo("/Users/u/code/agenttacho"), account: "a", tokens: 10),
            record("l2", repo("/Users/u/code/other"), account: "b", at: Self.day2, tokens: 20),
            record("f1", foreign("/sandbox/agenttacho"), account: "a", tokens: 30),
            record("f2", foreign("/sandbox/agenttacho/src"), account: "b", at: Self.day2, tokens: 40, harness: .codex),
            record("f3", foreign("/sandbox/experiments"), account: nil, tokens: 50, harness: .openCode),
        ]
        var after = before
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&after)

        struct Key: Hashable { let account: String?; let day: Date }
        func totals(_ records: [UsageRecord]) -> [Key: Int] {
            records.reduce(into: [:]) { $0[Key(account: $1.accountId, day: $1.timestamp), default: 0] += $1.totalTokens }
        }
        #expect(totals(before) == totals(after))
        #expect(after.count == before.count)
        #expect(after.map(\.messageId) == before.map(\.messageId))
        // Only the project changed (FR-007): one row for agenttacho.
        let perProject = after.reduce(into: [String: Int]()) { $0[$1.project!.rootPath, default: 0] += $1.totalTokens }
        #expect(perProject["/Users/u/code/agenttacho"] == 2 * (10 + 30 + 40))
    }

    // MARK: Name rules (FR-005, edge cases)

    /// Names compare exactly, case included (FR-005).
    @Test func namesCompareCaseSensitively() {
        var records = [
            record("local", repo("/Users/u/code/agenttacho")),
            record("f", foreign("/sandbox/AgentTacho")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/sandbox/AgentTacho")
        #expect(records.first { $0.messageId == "f" }?.project?.kind == .foreign)
    }

    /// A local repository named like the top-level remote folder takes every
    /// remote session without a deeper match (edge case "sandbox").
    @Test func aRepositoryNamedSandboxTakesSessionsWithoutADeeperMatch() {
        var records = [
            record("local", repo("/Users/u/code/sandbox")),
            record("other", repo("/Users/u/code/agenttacho")),
            record("f", foreign("/sandbox/experiments/src")),
            record("deeper", foreign("/sandbox/agenttacho/src")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/Users/u/code/sandbox")
        #expect(rootPath(records, "deeper") == "/Users/u/code/agenttacho")
    }

    /// A bare clone keeps its `.git` suffixed name, so it is no match for
    /// the folder name without the suffix (edge case "bare clone").
    @Test func aBareCloneDoesNotMatchTheNameWithoutItsSuffix() {
        var records = [
            record("local", repo("/Users/u/src/project.git")),
            record("f", foreign("/sandbox/project")),
        ]
        var matcher = ForeignProjectMatcher()
        _ = matcher.apply(&records)
        #expect(rootPath(records, "f") == "/sandbox/project")
    }

    // MARK: Memo (SC-004)

    /// One decision per foreign directory per change of local names: 200
    /// foreign directories and 50 local repositories.
    @Test func decisionsAreReusedWhileLocalNamesAreUnchanged() {
        let locals = (0..<50).map { record("l\($0)", repo("/Users/u/code/repo\($0)")) }
        let foreigns = (0..<200).map { record("f\($0)", foreign("/sandbox/repo\($0 % 60)/dir\($0)")) }
        var matcher = ForeignProjectMatcher()

        var first = locals + foreigns
        _ = matcher.apply(&first)
        #expect(matcher.decisionCount == 200)
        // repo0 to repo49 exist locally; repo50 to repo59 do not.
        #expect(rootPath(first, "f0") == "/Users/u/code/repo0")
        #expect(rootPath(first, "f55") == "/sandbox/repo55/dir55")

        var second = locals + foreigns
        _ = matcher.apply(&second)
        #expect(matcher.decisionCount == 200)
        #expect(second == first)

        // Idempotent on the rewritten records, too.
        var again = first
        _ = matcher.apply(&again)
        #expect(again == first)
        #expect(matcher.decisionCount == 200)
    }

    /// A change of local names re-decides in the same call (FR-007): a new
    /// local repository pulls its foreign sessions in, a vanished one lets
    /// them go back to their own project.
    @Test func aChangeOfLocalNamesReDecidesInTheSameCall() {
        let foreigns = [record("f", foreign("/sandbox/experiments/src"))]
        var matcher = ForeignProjectMatcher()

        var first = foreigns
        _ = matcher.apply(&first)
        #expect(rootPath(first, "f") == "/sandbox/experiments/src")
        #expect(matcher.decisionCount == 1)

        var second = foreigns + [record("l", repo("/Users/u/code/experiments"))]
        _ = matcher.apply(&second)
        #expect(rootPath(second, "f") == "/Users/u/code/experiments")
        #expect(matcher.decisionCount == 2)

        var third = foreigns
        _ = matcher.apply(&third)
        #expect(rootPath(third, "f") == "/sandbox/experiments/src")
        #expect(matcher.decisionCount == 3)
    }

    /// A local repository that moves to another root under the same name
    /// changes the local set too: the foreign sessions follow the new root
    /// (FR-007).
    @Test func aRepositoryMovedUnderTheSameNameIsFollowed() {
        let foreigns = [record("f", foreign("/sandbox/agenttacho"))]
        var matcher = ForeignProjectMatcher()

        var first = foreigns + [record("l", repo("/Users/u/code/agenttacho"))]
        _ = matcher.apply(&first)
        #expect(rootPath(first, "f") == "/Users/u/code/agenttacho")

        var second = foreigns + [record("l", repo("/Users/u/forks/agenttacho"))]
        _ = matcher.apply(&second)
        #expect(rootPath(second, "f") == "/Users/u/forks/agenttacho")
        #expect(matcher.decisionCount == 2)
    }

    /// Without `writeLog` the memo is kept, no line is returned, and the
    /// log state is untouched: the next run with the earlier numbers writes
    /// nothing (FR-006, SC-004).
    @Test func applyWithoutWriteLogKeepsTheMemoButNotTheLogState() {
        let local = record("l", repo("/Users/u/code/agenttacho"))
        let foreigns = [record("f1", foreign("/sandbox/agenttacho")), record("f2", foreign("/sandbox/experiments"))]
        var matcher = ForeignProjectMatcher()

        var full = [local] + foreigns
        #expect(matcher.apply(&full).count == 1)
        #expect(matcher.decisionCount == 2)

        // Two incomplete runs in a row: decided once for their name set.
        var partial = foreigns
        #expect(matcher.apply(&partial, writeLog: false).isEmpty)
        #expect(rootPath(partial, "f1") == "/sandbox/agenttacho")
        var partialAgain = foreigns
        #expect(matcher.apply(&partialAgain, writeLog: false).isEmpty)
        #expect(matcher.decisionCount == 4)

        // Complete again with the numbers of the last written line.
        var again = [local] + foreigns
        #expect(matcher.apply(&again).isEmpty)
        #expect(rootPath(again, "f1") == "/Users/u/code/agenttacho")
    }

    // MARK: Log lines (research R7)

    @Test func summaryLineIsWrittenFirstAndOnlyWhenItsNumbersChange() {
        let base = [
            record("l", repo("/Users/u/code/agenttacho")),
            record("f1", foreign("/sandbox/agenttacho")),
            record("f2", foreign("/sandbox/agenttacho/src")),
            record("f3", foreign("/sandbox/experiments")),
        ]
        var matcher = ForeignProjectMatcher()

        var first = base
        let m1 = matcher.apply(&first)
        #expect(m1 == [DiagnosticMessage(level: .info, text: "foreign working directories: 3, matched 2, own project 1")])

        var second = base
        #expect(matcher.apply(&second).isEmpty)

        var third = base + [record("f4", foreign("/sandbox/tools"))]
        #expect(matcher.apply(&third) == [DiagnosticMessage(level: .info, text: "foreign working directories: 4, matched 2, own project 2")])
    }

    @Test func noSummaryWithoutForeignDirectories() {
        var records = [record("l", repo("/Users/u/code/agenttacho"))]
        var matcher = ForeignProjectMatcher()
        #expect(matcher.apply(&records).isEmpty)
    }

    @Test func ambiguityNoteIsTrackedPerNameAndRepeatedOnlyWhenItsCountChanges() {
        let two = [
            record("l1", repo("/Users/u/code/agenttacho")),
            record("l2", repo("/Users/u/forks/agenttacho")),
            record("f", foreign("/sandbox/agenttacho")),
        ]
        var matcher = ForeignProjectMatcher()

        var first = two
        let m1 = matcher.apply(&first)
        #expect(m1 == [
            DiagnosticMessage(level: .info, text: "foreign working directories: 1, matched 0, own project 1"),
            DiagnosticMessage(level: .info, text: "foreign project name \"agenttacho\" names 2 local repositories; sessions keep their own project"),
        ])

        var second = two
        #expect(matcher.apply(&second).isEmpty)

        // A third repository with the same name: the count changes, the
        // summary does not.
        var third = two + [record("l3", repo("/Users/u/old/agenttacho"))]
        #expect(matcher.apply(&third) == [
            DiagnosticMessage(level: .info, text: "foreign project name \"agenttacho\" names 3 local repositories; sessions keep their own project"),
        ])
    }
}
