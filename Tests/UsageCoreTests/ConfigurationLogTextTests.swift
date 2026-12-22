import Foundation
import Testing
@testable import UsageCore

/// Spec 050 contracts/log-lines.md: the `config` lines about Settings, hand
/// edits and Undo. They name keys and ids, never values (FR-021).
@Suite struct ConfigurationLogTextTests {
    private func config(_ direction: DisplayDirection = .used) -> Configuration {
        var c = ConfigurationMergeTests.base()
        c.displayDirection = direction
        return c
    }

    /// FR-018: the line names the direction in effect.
    @Test func theSaveLineNamesTheDirection() {
        #expect(ConfigurationLogText.saved(config(), refresh: nil)
                == "saved from settings: 3 account(s), 2 group(s), interval 300 s, display only, direction used")
        #expect(ConfigurationLogText.saved(config(.remaining), refresh: .local)
                == "saved from settings: 3 account(s), 2 group(s), interval 300 s, refresh \(RefreshTrigger.local.rawValue), direction remaining")
    }

    /// FR-017.
    @Test func theReloadLineCountsAccountsAndGroups() {
        #expect(ConfigurationLogText.reloaded(config()) == "configuration reloaded: 3 account(s), 2 group(s)")
    }

    /// FR-003, FR-005: one line, sorted, and none without a name.
    @Test func conflictLinesNameTheSettingsSorted() {
        #expect(ConfigurationLogText.conflicts(["levelColor", "account acc-max", "price opus"])
                == "changed in the file and in settings, kept the settings value: account acc-max, levelColor, price opus")
        #expect(ConfigurationLogText.notReverted(["levelColor", "arrangement"])
                == "not reverted by undo, changed in the file since: arrangement, levelColor")
        #expect(ConfigurationLogText.conflicts([]) == nil)
        #expect(ConfigurationLogText.notReverted([]) == nil)
    }

    /// Which lines an applied change leaves, in order: what an undo kept is
    /// told even when nothing had to be written (FR-005), the conflicts and
    /// the save only when the file changed (FR-003, FR-018).
    @Test func theLinesOfAnAppliedChange() {
        func lines(conflicts: [String] = [], notReverted: [String] = [], written: Bool) -> [String] {
            ConfigurationLogText.lines(for: SettingsResult(before: config(), configuration: config(), conflicts: conflicts,
                                                           notReverted: notReverted, written: written), refresh: .local)
        }
        let saved = ConfigurationLogText.saved(config(), refresh: .local)
        let conflict = "changed in the file and in settings, kept the settings value: levelColor"
        let kept = "not reverted by undo, changed in the file since: displayDirection"
        #expect(lines(written: true) == [saved])
        #expect(lines(conflicts: ["levelColor"], notReverted: ["displayDirection"], written: true) == [kept, conflict, saved])
        #expect(lines(notReverted: ["displayDirection"], written: false) == [kept])
        #expect(lines(written: false).isEmpty)
    }

    /// A refused change that is lost with the window names the kind of
    /// problem only: a message can hold a setting's value (FR-021).
    @Test func theLineOfAChangeLostWithTheWindow() {
        #expect(ConfigurationLogText.droppedWithWindow(ConfigurationError(kind: .sessionDirectoryEntry, message: "~/secret is refused"))
                == "settings change not applied, dropped with the window: sessionDirectoryEntry")
        #expect(ConfigurationLogText.droppedWithWindow(CocoaError(.fileWriteOutOfSpace)) == "settings change not applied, dropped with the window: write failed")
    }

    @Test func atMostTwentyNames() {
        let names = (10..<30).map { "group \($0)" }
        #expect(ConfigurationLogText.conflicts(names)?.hasSuffix("group 28, group 29") == true)
        #expect(ConfigurationLogText.conflicts(names + ["group 30", "group 31"])?.hasSuffix("group 28, group 29 and 2 more") == true)
    }

    /// Ids and models come from the file: a stray long one never lands in
    /// the log whole, but a UUID does.
    @Test func longNamesAreClipped() throws {
        let uuid = "account \(UUID().uuidString)"
        #expect(ConfigurationLogText.conflicts([uuid])?.hasSuffix(uuid) == true)
        let long = try #require(ConfigurationLogText.conflicts(["price " + String(repeating: "x", count: 10_000)]))
        #expect(long.count < 200)
        #expect(long.hasSuffix("..."))
    }
}
