import Foundation
import Testing
@testable import UsageCore

/// The Log tab's texts (design 2026-12-16): header, empty-state message and
/// color roles, all decided in UsageCore so the tab only renders them.
@Suite struct LogTabPresentationTests {
    let presentation = LogTabPresentation(lineLimit: 500)

    @Test func headerCountsWarningsAndErrors() {
        #expect(presentation.header(total: 0, problems: 0, showsAll: false, path: "~/log") == "No log entries yet.")
        #expect(presentation.header(total: 12, problems: 3, showsAll: false, path: "~/log")
                == "3 warnings and errors of 12 lines of ~/log")
        #expect(presentation.header(total: 12, problems: 3, showsAll: true, path: "~/log") == "Newest 12 lines of ~/log")
        #expect(presentation.header(total: 12, problems: 0, showsAll: false, path: "~/log")
                == "0 warnings and errors of 12 lines of ~/log")
    }

    @Test func emptyMessageNamesTheLineLimit() {
        #expect(presentation.emptyMessage(hasLines: false, showsAll: false) == "")
        #expect(presentation.emptyMessage(hasLines: false, showsAll: true) == "")
        #expect(presentation.emptyMessage(hasLines: true, showsAll: false) == "No warnings or errors in the last 500 lines.")
        #expect(presentation.emptyMessage(hasLines: true, showsAll: true) == "No log entries to show.")
        // The limit is interpolated, so a different limit reads in the text.
        #expect(LogTabPresentation(lineLimit: 200).emptyMessage(hasLines: true, showsAll: false)
                == "No warnings or errors in the last 200 lines.")
    }

    @Test func toneFollowsTheLevel() {
        #expect(presentation.tone(of: LogLine(raw: "t ERROR [sessionLogs] boom")) == .error)
        #expect(presentation.tone(of: LogLine(raw: "t WARN [sessionLogs] careful")) == .warning)
        #expect(presentation.tone(of: LogLine(raw: "t INFO [sessionLogs] fine")) == .neutral)
        #expect(presentation.tone(of: LogLine(raw: "t [sessionLogs] legacy")) == .neutral)
    }
}
