import Foundation
import Testing
@testable import UsageCore

/// Spec 050 FR-004 to FR-006, data-model.md "SettingsSession": the Settings
/// window against a real store and a file in a temporary folder.
@Suite struct SettingsSessionTests {
    typealias Order = ArrangementReconcileTests

    /// A window, its store and its file; the closures stand for the view.
    final class Window {
        let dir: URL
        let file: URL
        let store: ConfigStore
        var session: SettingsSession
        var steps: [UndoStep] = []

        /// Nil `config` starts on a broken file.
        init(_ config: Configuration? = ConfigurationMergeTests.base()) throws {
            dir = try makeTempDirectory("session")
            file = dir.appendingPathComponent("config.json")
            store = ConfigStore(fileURL: file, makeDefault: { ConfigStore.makeDefault(hasDefaultCredentials: true) })
            if let config {
                try store.save(config)
            } else {
                try Data("{ broken".utf8).write(to: file)
            }
            _ = store.load()
            session = SettingsSession(state: store.state)
        }

        deinit { try? FileManager.default.removeItem(at: dir) }

        func edit(_ change: (inout Configuration) -> Void) { change(&session.draft) }

        @discardableResult
        func apply() throws -> SettingsResult? {
            guard let change = session.change() else { return nil }
            let result = try store.applySettings(change)
            if let step = session.saved(result) { steps.append(step) }
            return result
        }

        func undo() { if let step = steps.popLast() { session.undo(step) } }

        func editByHand(_ change: (inout Configuration) -> Void) throws {
            var config = try onDisk()
            change(&config)
            try JSONEncoder().encode(config).write(to: file)
        }

        /// A refresh: the store reads, the app hands its state over.
        func refresh() {
            // A second write within the date's precision is still an edit.
            try? FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSinceNow: Double.random(in: 10...1000))], ofItemAtPath: file.path)
            _ = store.load()
            session.takeOver(store.state)
        }

        func onDisk() throws -> Configuration {
            try JSONDecoder().decode(Configuration.self, from: Data(contentsOf: file))
        }
    }

    // MARK: Taking over a hand edit

    @Test func withoutAPendingEditTheWindowShowsTheFile() throws {
        let window = try Window()
        try window.editByHand { $0.refreshIntervalSeconds = 900 }
        window.refresh()
        #expect(window.session.draft.refreshIntervalSeconds == 900)
        #expect(window.session.applied == window.session.draft)
        #expect(!window.session.hasChanges)
        #expect(window.session.change() == nil)
    }

    /// US1 scenario 2: the hand-edited value is shown and kept.
    @Test func aPendingEditKeepsTheHandEdit() throws {
        let window = try Window()
        window.edit { $0.accounts[2].displayName = "In Settings" }
        try window.editByHand {
            $0.levelColor = .pill
            $0.accounts[0].displayName = "By hand"
        }
        window.refresh()
        #expect(window.session.draft.levelColor == .pill)
        #expect(window.session.draft.accounts.map(\.displayName) == ["By hand", "Member one", "In Settings"])
        let result = try #require(try window.apply())
        #expect(result.conflicts.isEmpty)
        let saved = try window.onDisk()
        #expect(saved.levelColor == .pill)
        #expect(saved.accounts.map(\.displayName) == ["By hand", "Member one", "In Settings"])
    }

    /// FR-004: logged once, by the save that applies it.
    @Test func aConflictFoundWhileTakingOverIsNamedByTheNextSaveOnly() throws {
        let window = try Window()
        window.edit { $0.levelColor = .pill }
        try window.editByHand { $0.levelColor = .off }
        window.refresh()
        #expect(window.session.draft.levelColor == .pill)
        #expect(try window.apply()?.conflicts == ["levelColor"])
        #expect(try window.onDisk().levelColor == .pill)
        window.edit { $0.refreshIntervalSeconds = 600 }
        #expect(try window.apply()?.conflicts == [])
    }

    /// A list with a repeated model is one setting, and entry by entry
    /// again once the repetition is gone: the conflict is still named.
    @Test func aConflictOfARepeatedModelIsStillNamedOnceTheListIsUnique() throws {
        var base = ConfigurationMergeTests.base()
        base.priceOverrides = [ConfigurationMergeTests.price("opus", 1), ConfigurationMergeTests.price("opus", 2)]
        let window = try Window(base)
        window.edit { $0.priceOverrides.remove(at: 1) }
        try window.editByHand { $0.priceOverrides = [ConfigurationMergeTests.price("opus", 3)] }
        window.refresh()
        #expect(try window.apply()?.conflicts == ["priceOverrides"])
        #expect(try window.onDisk().priceOverrides.map(\.inputPerMTok) == [1])
    }

    /// Closing the window gives up an edit that could not be applied (spec
    /// 050 edge case).
    @Test func discardingForgetsARefusedEditAndAWaitingUndo() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.undo()
        window.edit { $0.levelColor = .pill }
        window.session.discardEdits()
        #expect(!window.session.hasChanges)
        #expect(window.session.change() == nil)
        #expect(window.session.draft.refreshIntervalSeconds == 600)
        #expect(window.session.draft.levelColor == .text)
    }

    @Test func noConflictIsNamedOnceTheValueIsChangedBack() throws {
        let window = try Window()
        window.edit { $0.levelColor = .pill }
        try window.editByHand { $0.levelColor = .off }
        window.refresh()
        window.edit {
            $0.levelColor = .off
            $0.refreshIntervalSeconds = 600
        }
        #expect(try window.apply()?.conflicts == [])
        // Changed back with nothing else to write: forgotten too.
        window.edit { $0.levelColor = .pill }
        try window.editByHand { $0.levelColor = .text }
        window.refresh()
        window.edit { $0.levelColor = .text }
        #expect(window.session.change() == nil)
        #expect(window.session.carriedConflicts.isEmpty)
    }

    @Test func noConflictIsNamedAfterAnUndo() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.edit { $0.levelColor = .pill }
        try window.editByHand { $0.levelColor = .off }
        window.refresh()
        #expect(window.session.carriedConflicts == ["levelColor"])
        window.undo()
        let result = try #require(try window.apply())
        #expect(result.conflicts.isEmpty)
        #expect(result.notReverted.isEmpty)
        let saved = try window.onDisk()
        #expect(saved.levelColor == .off)
        #expect(saved.refreshIntervalSeconds == 300)
    }

    /// Input the checks refuse is neither lost nor applied by a take-over.
    @Test func aPendingRefusedEntrySurvivesATakeOver() throws {
        let window = try Window()
        window.edit { $0.openCodeDirectories = ["lab/*/opencode"] }
        #expect(throws: ConfigurationError.self) { try window.apply() }
        try window.editByHand { $0.levelColor = .pill }
        window.refresh()
        #expect(window.session.draft.openCodeDirectories == ["lab/*/opencode"])
        #expect(window.session.draft.levelColor == .pill)
        #expect(throws: ConfigurationError.self) { try window.apply() }
    }

    /// Spec 027 FR-010: a headline click while an edit waits is no edit of
    /// the window and no undo step.
    @Test func aHeadlineClickIsTakenOver() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        _ = try window.store.update { $0.settingHeadline(.claude(.fiveHour), accountId: "max") }
        window.session.takeOver(window.store.state)
        #expect(window.session.draft.account(id: "max")?.kind.subscription?.headlineWindow == .claude(.fiveHour))
        let result = try #require(try window.apply())
        #expect(result.conflicts.isEmpty)
        window.undo()
        try window.apply()
        let saved = try window.onDisk()
        #expect(saved.refreshIntervalSeconds == 300)
        #expect(saved.account(id: "max")?.kind.subscription?.headlineWindow == .claude(.fiveHour))
    }

    // MARK: Broken file

    /// FR-006: the edit waits and is applied once the file is valid again.
    @Test func aWaitingEditIsAppliedAfterTheRepair() throws {
        let window = try Window()
        let valid = try Data(contentsOf: window.file)
        window.edit { $0.refreshIntervalSeconds = 600 }
        try Data("{ broken".utf8).write(to: window.file)
        #expect(throws: ConfigurationError.self) { try window.apply() }
        window.refresh()
        #expect(window.session.hasChanges)
        #expect(throws: ConfigurationError.self) { try window.apply() }
        try valid.write(to: window.file)
        window.refresh()
        #expect(try window.apply()?.written == true)
        #expect(try window.onDisk().refreshIntervalSeconds == 600)
    }

    /// FR-006: the same for a save refused for another reason than a broken
    /// file, here a pattern in the file that is not valid (spec 038 FR-008).
    @Test func anEditRefusedForThePatternInTheFileIsAppliedAfterItsCorrection() throws {
        let window = try Window()
        func pattern(_ text: String) throws {
            try window.editByHand {
                $0.accounts[1].kind = .tokenBased(TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeVertex,
                                                                     condition: MatchCondition(field: .model, operator: .regex, text: text)))
            }
        }
        try pattern("gw-[")
        window.refresh()
        #expect(!window.session.hasChanges)
        window.edit { $0.refreshIntervalSeconds = 600 }
        let error = #expect(throws: ConfigurationError.self) { try window.apply() }
        #expect(error?.kind == .condition)
        #expect(try window.onDisk().refreshIntervalSeconds == 300)

        try pattern("gw-[0-9]")
        window.refresh()
        #expect(window.session.retriesAfterRefresh(problemShown: true, applyPending: false))
        #expect(try window.apply()?.written == true)
        let saved = try window.onDisk()
        #expect(saved.refreshIntervalSeconds == 600)
        #expect(saved.accounts[1].kind.tokenBased?.condition?.text == "gw-[0-9]")
    }

    /// FR-006: a waiting undo is applied by its own rule.
    @Test func aWaitingUndoKeepsWhatWasChangedByHandSince() throws {
        let window = try Window()
        window.edit {
            $0.refreshIntervalSeconds = 600
            $0.levelColor = .pill
        }
        try window.apply()
        let written = try window.onDisk()
        window.undo()
        try Data("{ broken".utf8).write(to: window.file)
        #expect(throws: ConfigurationError.self) { try window.apply() }
        var repaired = written
        repaired.levelColor = .off
        try JSONEncoder().encode(repaired).write(to: window.file)
        window.refresh()
        #expect(window.session.draft.levelColor == .off)
        let result = try #require(try window.apply())
        #expect(result.notReverted == ["levelColor"])
        #expect(result.conflicts.isEmpty)
        #expect(try window.onDisk().refreshIntervalSeconds == 300)
        #expect(window.steps.isEmpty)
    }

    /// FR-004: whichever read comes first, a refresh or the save itself,
    /// the placeholder account never ends up in the user's file.
    @Test(arguments: [true, false])
    func theFirstValidConfigurationDropsEditsOfThePlaceholder(refreshFirst: Bool) throws {
        let window = try Window(nil)
        #expect(window.session.appliedIsPlaceholder)
        window.edit {
            $0.accounts[0].displayName = "Edited"
            $0.refreshIntervalSeconds = 600
        }
        #expect(throws: ConfigurationError.self) { try window.apply() }
        let own = ConfigurationMergeTests.base()
        try JSONEncoder().encode(own).write(to: window.file)
        if refreshFirst {
            window.refresh()
            #expect(!window.session.appliedIsPlaceholder)
            #expect(window.session.draft.accounts == own.accounts)
        }
        let result = try #require(try window.apply())
        #expect(result.conflicts.isEmpty)
        let expected = ConfigurationMergeTests.changed(own) { $0.refreshIntervalSeconds = 600 }
        #expect(try window.onDisk() == expected)
        #expect(window.session.draft == expected)
        #expect(!window.session.appliedIsPlaceholder)
    }

    @Test func aRefusedChangeIsRetriedOnlyWithoutAPendingEdit() throws {
        let session = try Window().session
        #expect(session.retriesAfterRefresh(problemShown: true, applyPending: false))
        #expect(!session.retriesAfterRefresh(problemShown: true, applyPending: true))
        #expect(!session.retriesAfterRefresh(problemShown: false, applyPending: false))
        #expect(!session.retriesAfterRefresh(problemShown: false, applyPending: true))
    }

    // MARK: Undo

    @Test func anUndoRegistersNoNewStep() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        #expect(window.steps.count == 1)
        window.undo()
        #expect(window.session.draft == window.session.shown)
        try window.apply()
        #expect(window.steps.isEmpty)
        #expect(try window.onDisk() == ConfigurationMergeTests.base())
    }

    @Test func twoUndosBeforeOneSaveBothCount() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.edit {
            $0.refreshIntervalSeconds = 900
            $0.levelColor = .pill
        }
        try window.apply()
        window.undo()
        #expect(window.session.draft.refreshIntervalSeconds == 600)
        window.undo()
        #expect(window.session.draft == ConfigurationMergeTests.base())
        try window.apply()
        #expect(try window.onDisk() == ConfigurationMergeTests.base())
    }

    /// An edit within the delay after an undo: both reach the file, and the
    /// edit can be undone back to the restored state.
    @Test func anEditOnTopOfAnUndo() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.undo()
        window.edit { $0.levelColor = .pill }
        try window.apply()
        #expect(try window.onDisk() == ConfigurationMergeTests.changed(ConfigurationMergeTests.base()) { $0.levelColor = .pill })
        #expect(window.steps.count == 1)
        window.undo()
        try window.apply()
        #expect(try window.onDisk() == ConfigurationMergeTests.base())
    }

    /// An undo edited straight back to the applied state writes nothing but
    /// can itself be undone.
    @Test func anUndoEditedBackStillHasItsStep() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.undo()
        window.edit { $0.refreshIntervalSeconds = 600 }
        #expect(try window.apply()?.written == false)
        #expect(window.steps.count == 1)
        window.undo()
        try window.apply()
        #expect(try window.onDisk().refreshIntervalSeconds == 300)
    }

    /// A hand edit merged in by the same save is no part of the undo.
    @Test func undoAfterAMergedHandEdit() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.editByHand { $0.levelColor = .pill }
        try window.apply()
        #expect(window.session.draft.levelColor == .pill)
        window.undo()
        try window.apply()
        #expect(try window.onDisk() == ConfigurationMergeTests.changed(ConfigurationMergeTests.base()) { $0.levelColor = .pill })
    }

    @Test func undoDropsAnEditThatWasNotApplied() throws {
        let window = try Window()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        window.edit { $0.levelColor = .pill }
        window.undo()
        #expect(window.session.draft == ConfigurationMergeTests.base())
    }

    // MARK: Order (spec 008 FR-004a, FR-014, spec 009 FR-012)

    /// A reorder that ends at the default order again stores nothing, and
    /// the draft drops its copy.
    @Test func aReorderBackToTheDefaultStoresNothing() throws {
        let window = try Window(Order.config())
        window.edit { $0.arrangement = $0.defaultArrangement }
        #expect(window.session.change() == nil)
        #expect(window.session.draft.arrangement == nil)
        #expect(window.session.draft == window.session.applied)
    }

    /// Undo after a hand edit elsewhere still restores the order exactly.
    @Test func undoRestoresARemovedGroupWithItsPosition() throws {
        let before = Order.config(arrangement: Order.arrangement(["a:a", "g:g", "a:b", "g:h"], members: ["g": ["m2", "m1"]]))
        let window = try Window(before)
        window.edit { $0 = $0.removingGroup(id: "g", destination: .ownBudgets) }
        try window.apply()
        #expect(Order.order(try window.onDisk()) == ["a:a", "a:m2", "a:m1", "a:b", "g:h"])
        // A hand edit elsewhere in between.
        try window.editByHand { $0.refreshIntervalSeconds = 600 }
        window.refresh()
        window.undo()
        #expect(Order.order(window.session.draft) == ["a:a", "g:g", "a:b", "g:h"])
        let result = try #require(try window.apply())
        #expect(result.notReverted.isEmpty)
        #expect(try window.onDisk() == ConfigurationMergeTests.changed(before) { $0.refreshIntervalSeconds = 600 })
    }

    /// Spec 008 FR-014: an edit made before an undo is written is judged
    /// against the restored order, not against the undone one. Undone
    /// change: b moved from its own budget into g.
    @Test func anEditOnTopOfAnUndoKeepsTheRestoredOrder() throws {
        let edits: [((inout Configuration) -> Void, [String])] = [
            ({ $0.refreshIntervalSeconds = 600 }, ["a:b", "a:a", "g:g", "g:h"]),
            ({ $0 = $0.removingAccount(id: "a") }, ["a:b", "g:g", "g:h"]),
        ]
        for (edit, order) in edits {
            let window = try Window(Order.config(arrangement: Order.arrangement(["a:b", "a:a", "g:g", "g:h"])))
            window.edit { $0 = $0.movingAccountToGroup(accountId: "b", groupId: "g") }
            try window.apply()
            #expect(Order.order(try window.onDisk()) == ["a:a", "g:g", "g:h"])
            window.undo()
            window.edit(edit)
            try window.apply()
            #expect(Order.order(try window.onDisk()) == order)
        }
    }

    /// Spec 009 FR-012: the same for a removed group, which comes back with
    /// its position, its member order and its members' shown-in-bar
    /// settings, wherever the members had gone.
    @Test(arguments: [GroupRemovalDestination.ownBudgets, .group(id: "h")])
    func anEditOnTopOfAnUndoKeepsTheRestoredGroup(destination: GroupRemovalDestination) throws {
        var before = Order.config(arrangement: Order.arrangement(["a:a", "g:g", "a:b", "g:h"], members: ["g": ["m2", "m1"]]))
        before.accounts[1].kind = .tokenBased(TokenBasedSettings(membership: .group(id: "g", shownInBar: true)))
        let edits: [((inout Configuration) -> Void, [String])] = [
            ({ $0.refreshIntervalSeconds = 600 }, ["a:a", "g:g", "a:b", "g:h"]),
            ({ $0 = $0.removingAccount(id: "b") }, ["a:a", "g:g", "g:h"]),
        ]
        for (edit, order) in edits {
            let window = try Window(before)
            window.edit { $0 = $0.removingGroup(id: "g", destination: destination) }
            try window.apply()
            #expect(try window.onDisk().group(id: "g") == nil)
            window.undo()
            window.edit(edit)
            try window.apply()
            let saved = try window.onDisk()
            #expect(saved.group(id: "g") == before.group(id: "g"))
            #expect(Order.order(saved) == order)
            #expect(Order.members(saved, "g") == ["m2", "m1"])
            #expect(saved.account(id: "m1")?.kind.tokenBased?.membership == .group(id: "g", shownInBar: true))
            #expect(saved.account(id: "m2")?.kind.tokenBased?.membership == .group(id: "g", shownInBar: false))
        }
    }

    /// Spec 009 FR-012: and for a group without members.
    @Test func anEditOnTopOfAnUndoKeepsTheRestoredEmptyGroup() throws {
        let window = try Window(Order.config(arrangement: Order.arrangement(["g:h", "a:a", "g:g", "a:b", "a:n1"]))
            .movingAccountToOwnBudget(accountId: "n1"))
        window.edit { $0 = $0.removingGroup(id: "h", destination: .ownBudgets) }
        try window.apply()
        #expect(Order.order(try window.onDisk()) == ["a:a", "g:g", "a:b", "a:n1"])
        window.undo()
        window.edit { $0.refreshIntervalSeconds = 600 }
        try window.apply()
        #expect(Order.order(try window.onDisk()) == ["g:h", "a:a", "g:g", "a:b", "a:n1"])
        #expect(Order.members(try window.onDisk(), "h") == [])
    }

    /// An account added in the window and one added by hand, taken over
    /// before the save: both are kept, the window's last.
    @Test func anAddedAccountIsPlacedAfterATakeOver() throws {
        let window = try Window(Order.config(arrangement: Order.arrangement(["a:a", "g:g", "a:b", "g:h"])))
        window.edit { $0.accounts.append(Order.newSubscription("new")) }
        try window.editByHand {
            $0.accounts.append(Order.newSubscription("hand"))
            $0.arrangement = Order.arrangement(["g:h", "a:hand", "a:a", "g:g", "a:b"])
        }
        window.refresh()
        let result = try #require(try window.apply())
        #expect(result.conflicts.isEmpty)
        #expect(Order.order(try window.onDisk()) == ["g:h", "a:hand", "a:a", "g:g", "a:b", "a:new"])
    }
}
