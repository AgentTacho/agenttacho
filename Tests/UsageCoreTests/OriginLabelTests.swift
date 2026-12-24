import Foundation
import Testing
@testable import UsageCore

/// The origin label of a wildcard match (spec 051 FR-009,
/// contracts/project-matching.md "Origin labels", research R6).
@Suite struct OriginLabelTests {
    static let paths = Paths(home: URL(fileURLWithPath: "/Users/tester"))
    let harvest = "/Users/tester/agent-sessions/harvest"

    @Test func twoStarLevelsGiveMachineAndSandbox() {
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/*/*/agents/claude",
                                  path: harvest + "/hostA/main/agents/claude", paths: Self.paths) == "hostA/main")
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/*/*/agents/codex",
                                  path: harvest + "/hostB/review/agents/codex", paths: Self.paths) == "hostB/review")
    }

    /// A `*` that matched part of a folder name gives the whole folder name.
    @Test func partialStarGivesTheWholeFolderName() {
        #expect(OriginLabel.label(entry: "~/.claude-*", path: "/Users/tester/.claude-lab", paths: Self.paths) == ".claude-lab")
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/host*/sandbox-*/agents/claude",
                                  path: harvest + "/hostA/sandbox-1/agents/claude", paths: Self.paths) == "hostA/sandbox-1")
    }

    /// The entry is normalized like the expander does it: `~`, `.`, `..`
    /// and repeated slashes.
    @Test func entryIsNormalizedLikeTheExpander() {
        #expect(OriginLabel.label(entry: "~/agent-sessions//harvest/./*/x/../*/agents/claude/",
                                  path: harvest + "/hostA/main/agents/claude", paths: Self.paths) == "hostA/main")
        #expect(OriginLabel.label(entry: "/Users/tester/agent-sessions/harvest/*/*/agents/claude",
                                  path: harvest + "/hostA/main/agents/claude", paths: Self.paths) == "hostA/main")
    }

    @Test func literalEntryHasNoLabel() {
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/hostA/main/agents/claude",
                                  path: harvest + "/hostA/main/agents/claude", paths: Self.paths) == nil)
    }

    @Test func mismatchedComponentCountsHaveNoLabel() {
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/*/*/agents/claude",
                                  path: harvest + "/hostA/agents/claude", paths: Self.paths) == nil)
        #expect(OriginLabel.label(entry: "~/agent-sessions/harvest/*/*/agents/claude",
                                  path: harvest + "/hostA/main/extra/agents/claude", paths: Self.paths) == nil)
    }

    /// spec 051 FR-010: sorted, distinct, at most 10, then the rest counted.
    @Test func logSuffixNamesAtMostTenSortedLabels() {
        #expect(OriginLabel.logSuffix([String]()) == "")
        #expect(OriginLabel.logSuffix(["hostB/main", "hostA/main", "hostA/main"]) == ", origins: hostA/main, hostB/main")
        let twelve = (0..<12).map { "box-\(String(format: "%02d", $0))" }.reversed()
        #expect(OriginLabel.logSuffix(twelve)
                == ", origins: box-00, box-01, box-02, box-03, box-04, box-05, box-06, box-07, box-08, box-09 (+2 more)")
    }
}

