import Foundation
import Testing
@testable import UsageCore

@Suite struct LogLineTests {
    @Test func parsesANewLine() {
        let line = LogLine(raw: "2026-12-16T09:31:35Z WARN [codex] /Users/roland/x: skipped, home not found")
        #expect(line.timestamp == "2026-12-16T09:31:35Z")
        #expect(line.level == .warning)
        #expect(line.source == "codex")
        #expect(line.message == "/Users/roland/x: skipped, home not found")
        #expect(line.isProblem)
    }

    @Test func parsesALegacyLineWithoutALevel() {
        let line = LogLine(raw: "2026-12-16T09:31:35Z [opencode] 0 record(s) in window")
        #expect(line.level == nil)
        #expect(line.source == "opencode")
        #expect(line.message == "0 record(s) in window")
        #expect(!line.isProblem)
    }

    @Test func malformedLineKeepsItsRawText() {
        let line = LogLine(raw: "not a log line")
        #expect(line.level == nil)
        #expect(line.source == nil)
        #expect(line.message == "not a log line")
    }

    @Test func messageMayContainBracketsAndLevelTokens() {
        let line = LogLine(raw: "2026-12-16T09:31:35Z ERROR [sessionLogs] error: no log directory: [a] WARN b")
        #expect(line.level == .error)
        #expect(line.source == "sessionLogs")
        #expect(line.message == "error: no log directory: [a] WARN b")
    }

    @Test func emptyLineDoesNotCrash() {
        let line = LogLine(raw: "")
        #expect(line.raw == "")
        #expect(line.level == nil)
    }

    @Test func problemsFilterKeepsWarningsAndErrors() {
        let lines = [
            LogLine(raw: "t INFO [a] i"),
            LogLine(raw: "t WARN [a] w"),
            LogLine(raw: "t ERROR [a] e"),
            LogLine(raw: "t [a] legacy")
        ]
        #expect(LogFilter.problems.apply(to: lines).map(\.message) == ["w", "e"])
        #expect(LogFilter.all.apply(to: lines).count == 4)
        #expect(LogFilter.problems.apply(to: []).isEmpty)
    }
}
