import Foundation
import Testing
@testable import UsageCore

/// Spec 050 FR-001 to FR-005, contracts/settings-merge.md: combining what
/// the Settings window changed with what the file holds.
@Suite struct ConfigurationMergeTests {
    typealias Merge = ConfigurationMerge

    /// A configuration with every kind of entry, as decoded from a file.
    static func base() -> Configuration {
        var c = Configuration()
        c.accounts = [
            Account(id: "max", displayName: "Max", kind: .subscription(SubscriptionSettings(credentialDirectory: "~/.a", thresholds: [80]))),
            Account(id: "m1", displayName: "Member one", kind: .tokenBased(TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeVertex))),
            Account(id: "own", displayName: "Own", kind: .tokenBased(TokenBasedSettings(membership: .ownBudget(BudgetSettings(budgetUSD: 5))))),
        ]
        c.groups = [BudgetGroup(id: "g", name: "Vertex", budgetUSD: 10), BudgetGroup(id: "h", name: "Other", budgetUSD: 20)]
        c.priceOverrides = [price("opus", 4), price("sonnet", 3)]
        return c
    }

    static func price(_ model: String, _ input: Decimal) -> PriceEntry {
        PriceEntry(model: model, inputPerMTok: input, outputPerMTok: 20, cacheWrite5mPerMTok: 5, cacheWrite1hPerMTok: 8, cacheReadPerMTok: Decimal(string: "0.2")!)
    }

    static func stored(_ config: Configuration) throws -> Configuration {
        try JSONDecoder().decode(Configuration.self, from: JSONEncoder().encode(config))
    }

    /// One top-level setting with two values that differ from the base and
    /// from each other where the type allows it.
    struct Setting: Sendable, CustomTestStringConvertible {
        let key: String
        let one: @Sendable (inout Configuration) -> Void
        /// Nil for a switch, which has only one other value.
        let two: (@Sendable (inout Configuration) -> Void)?
        var testDescription: String { key }

        init(_ key: String, _ one: @escaping @Sendable (inout Configuration) -> Void,
             _ two: (@Sendable (inout Configuration) -> Void)? = nil) {
            self.key = key
            self.one = one
            self.two = two
        }
    }

    static let settings: [Setting] = [
        Setting("version", { $0.version = 2 }, { $0.version = 3 }),
        Setting("refreshIntervalSeconds", { $0.refreshIntervalSeconds = 600 }, { $0.refreshIntervalSeconds = 900 }),
        Setting("openCodeDirectories", { $0.openCodeDirectories = ["~/one"] }, { $0.openCodeDirectories = ["~/two"] }),
        Setting("weekFallback", { $0.weekFallback.hour = 5 }, { $0.weekFallback.weekday = 4 }),
        Setting("alignmentAccountId", { $0.alignmentAccountId = "max" }, { $0.alignmentAccountId = "other" }),
        Setting("startAtLogin", { $0.startAtLogin = true }),
        Setting("levelColor", { $0.levelColor = .pill }, { $0.levelColor = LevelColorStyle.allCases.first { $0 != .pill && $0 != .text }! }),
        Setting("showLevelSymbols", { $0.showLevelSymbols = true }),
        Setting("showResetCountdown", { $0.showResetCountdown = false }),
        Setting("showsRunOutMarker", { $0.showsRunOutMarker = false }),
        Setting("notifySignInProblems", { $0.notifySignInProblems = false }),
        Setting("notifyFreeResetExpiry", { $0.notifyFreeResetExpiry = false }),
        Setting("checksForUpdates", { $0.checksForUpdates = false }),
        Setting("adaptiveRefresh", { $0.adaptiveRefresh = false }),
        Setting("displayDirection", { $0.displayDirection = .remaining }),
        Setting("dropdownTheme", { $0.dropdownTheme = .dark }, { $0.dropdownTheme = .light }),
        Setting("seasonalAnimations", { $0.seasonalAnimations = false }),
    ]

    static func changed(_ config: Configuration, _ change: (inout Configuration) -> Void) -> Configuration {
        var copy = config
        change(&copy)
        return copy
    }

    // MARK: Coverage

    /// A new stored property cannot be forgotten: each one is a single
    /// setting, or one of the lists with rules of their own.
    @Test func everyStoredPropertyIsCovered() {
        let keys = ["showResetCountdownValue": "showResetCountdown", "dropdownThemeValue": "dropdownTheme",
                    "seasonalAnimationsValue": "seasonalAnimations"]
        let properties = Mirror(reflecting: Configuration()).children.compactMap(\.label).map { keys[$0] ?? $0 }
        let covered = Merge.fields.map(\.key) + ["accounts", "groups", "priceOverrides", "arrangement"]
        #expect(Set(properties) == Set(covered))
        #expect(covered.count == Set(covered).count)
        #expect(Self.settings.map(\.key).sorted() == Merge.fields.map(\.key).sorted())
    }

    // MARK: Single settings

    @Test(arguments: settings, [Merge.Policy.windowWins, .fileWins])
    func theTableOfSingleSettings(setting: Setting, policy: Merge.Policy) {
        let base = Self.base(), changed = Self.changed(base, setting.one)
        #expect(changed != base)
        #expect(Merge.merge(base: base, window: base, file: base, policy: policy) == .init(configuration: base, conflicts: []))
        #expect(Merge.merge(base: base, window: base, file: changed, policy: policy) == .init(configuration: changed, conflicts: []))
        #expect(Merge.merge(base: base, window: changed, file: base, policy: policy) == .init(configuration: changed, conflicts: []))
        #expect(Merge.merge(base: base, window: changed, file: changed, policy: policy) == .init(configuration: changed, conflicts: []))
        #expect(Merge.changedNames(from: base, to: changed) == [setting.key])
        guard let two = setting.two else { return }
        let other = Self.changed(base, two)
        let result = Merge.merge(base: base, window: changed, file: other, policy: policy)
        #expect(result.configuration == (policy == .windowWins ? changed : other))
        #expect(result.conflicts == [setting.key])
    }

    /// SC-001: a hand edit of one setting and a window change of another
    /// are both in the result, for every pair.
    @Test func everyPairOfDifferentSettingsIsKept() {
        let base = Self.base()
        for inFile in Self.settings {
            for inWindow in Self.settings where inWindow.key != inFile.key {
                let both = Self.changed(Self.changed(base, inFile.one), inWindow.one)
                for policy in [Merge.Policy.windowWins, .fileWins] {
                    let result = Merge.merge(base: base, window: Self.changed(base, inWindow.one), file: Self.changed(base, inFile.one), policy: policy)
                    #expect(result == .init(configuration: both, conflicts: []), "\(inFile.key) in the file, \(inWindow.key) in the window")
                }
            }
        }
    }

    // MARK: Entries

    @Test(arguments: [Merge.Policy.windowWins, .fileWins])
    func changesToDifferentEntriesAreBothKept(policy: Merge.Policy) {
        let base = Self.base()
        let file = Self.changed(base) {
            $0.accounts[0].displayName = "By hand"
            $0.accounts.append(Account(id: "new", displayName: "New", kind: .tokenBased(TokenBasedSettings(groupId: "h"))))
            $0.groups[1].name = "By hand"
            $0.priceOverrides[0].inputPerMTok = 9
        }
        let window = Self.changed(base) {
            $0.accounts[2].displayName = "In Settings"
            $0.groups[0].name = "In Settings"
            $0.priceOverrides.remove(at: 1)
            $0.priceOverrides.append(Self.price("haiku", 1))
        }
        let result = Merge.merge(base: base, window: window, file: file, policy: policy)
        #expect(result.conflicts.isEmpty)
        #expect(result.configuration.accounts.map(\.displayName) == ["By hand", "Member one", "In Settings", "New"])
        #expect(result.configuration.groups.map(\.name) == ["In Settings", "By hand"])
        #expect(result.configuration.priceOverrides.map(\.model) == ["opus", "haiku"])
        #expect(result.configuration.priceOverrides[0].inputPerMTok == 9)
    }

    /// Spec 050 edge case: the Settings side wins as a whole, also when one
    /// side removed the entry; Undo keeps the file's.
    @Test func removedOnOneSideAndEditedOnTheOther() {
        let base = Self.base()
        let edited = Self.changed(base) { $0.accounts[2].displayName = "Edited" }
        let removed = Self.changed(base) { $0.accounts.remove(at: 2) }

        let deletedInSettings = Merge.merge(base: base, window: removed, file: edited, policy: .windowWins)
        #expect(deletedInSettings == .init(configuration: removed, conflicts: ["account own"]))
        let editedInSettings = Merge.merge(base: base, window: edited, file: removed, policy: .windowWins)
        #expect(editedInSettings == .init(configuration: edited, conflicts: ["account own"]))

        #expect(Merge.merge(base: base, window: removed, file: edited, policy: .fileWins) == .init(configuration: edited, conflicts: ["account own"]))
        #expect(Merge.merge(base: base, window: edited, file: removed, policy: .fileWins) == .init(configuration: removed, conflicts: ["account own"]))
        #expect(Merge.merge(base: base, window: removed, file: removed, policy: .windowWins) == .init(configuration: removed, conflicts: []))
    }

    @Test func conflictsOfEveryListAreNamedAndSorted() {
        let base = Self.base()
        func side(_ name: String, _ amount: Decimal) -> Configuration {
            Self.changed(base) {
                $0.accounts[0].displayName = name
                $0.groups[1].name = name
                $0.priceOverrides[1].inputPerMTok = amount
                $0.refreshIntervalSeconds = 1000 + name.count
            }
        }
        let window = side("Settings", 7)
        let result = Merge.merge(base: base, window: window, file: side("Hand", 8), policy: .windowWins)
        #expect(result == .init(configuration: window, conflicts: ["account max", "group h", "price sonnet", "refreshIntervalSeconds"]))
    }

    /// Added on both sides under the same id with different content.
    @Test func theSameNewEntryOnBothSides() {
        let base = Self.base()
        func adding(_ name: String) -> Configuration { Self.changed(base) { $0.groups.append(BudgetGroup(id: "x", name: name, budgetUSD: 1)) } }
        #expect(Merge.merge(base: base, window: adding("W"), file: adding("F"), policy: .windowWins)
                == .init(configuration: adding("W"), conflicts: ["group x"]))
        #expect(Merge.merge(base: base, window: adding("S"), file: adding("S"), policy: .windowWins)
                == .init(configuration: adding("S"), conflicts: []))
    }

    /// Settings matches prices by canonical model, and so does the merge
    /// (research R1).
    @Test func pricesAreMatchedByCanonicalModel() {
        let base = Self.changed(Self.base()) { $0.priceOverrides = [Self.price("claude-opus-4-5", 4)] }
        let file = Self.changed(base) { $0.priceOverrides[0] = Self.price("claude-opus-4-5-20251101", 4) }
        let window = Self.changed(base) { $0.priceOverrides[0].inputPerMTok = 6 }
        let result = Merge.merge(base: base, window: window, file: file, policy: .windowWins)
        #expect(result == .init(configuration: window, conflicts: ["price claude-opus-4-5"]))
    }

    /// A repeated id or model makes the whole list one setting (FR-002).
    @Test func aListWithARepeatedModelIsOneSetting() {
        let base = Self.base()
        let file = Self.changed(base) { $0.priceOverrides.append(Self.price("opus@20260101", 9)) }
        let window = Self.changed(base) { $0.priceOverrides[1].inputPerMTok = 6 }
        #expect(Merge.merge(base: base, window: base, file: file, policy: .windowWins) == .init(configuration: file, conflicts: []))
        #expect(Merge.merge(base: base, window: window, file: file, policy: .windowWins) == .init(configuration: window, conflicts: ["priceOverrides"]))
        #expect(Merge.merge(base: base, window: window, file: file, policy: .fileWins) == .init(configuration: file, conflicts: ["priceOverrides"]))
        #expect(Merge.changedNames(from: base, to: file) == ["priceOverrides"])
    }

    @Test func listsWithRepeatedIdsAreOneSetting() {
        let base = Self.base()
        let window = Self.changed(base) {
            $0.accounts.append($0.accounts[0])
            $0.groups.append($0.groups[0])
        }
        let file = Self.changed(base) {
            $0.accounts[1].displayName = "By hand"
            $0.groups[1].name = "By hand"
        }
        let result = Merge.merge(base: base, window: window, file: file, policy: .windowWins)
        #expect(result == .init(configuration: window, conflicts: ["accounts", "groups"]))
        #expect(Merge.merge(base: base, window: base, file: file, policy: .windowWins).configuration == file)
    }

    // MARK: Headline choice

    /// Spec 027 FR-010: always the file's, and never a conflict, also when
    /// the account changed on both sides and for Undo.
    @Test(arguments: [Merge.Policy.windowWins, .fileWins])
    func theHeadlineChoiceAlwaysComesFromTheFile(policy: Merge.Policy) {
        let base = Self.base().settingHeadline(.claude(.fiveHour), accountId: "max")
        let file = Self.base()
        #expect(Merge.merge(base: base, window: base, file: file, policy: policy) == .init(configuration: file, conflicts: []))

        let window = Self.changed(base) { $0.accounts[0].displayName = "Renamed" }
        let expected = Self.changed(file) { $0.accounts[0].displayName = "Renamed" }
        #expect(Merge.merge(base: base, window: window, file: file, policy: policy) == .init(configuration: expected, conflicts: []))
        #expect(Merge.changedNames(from: base, to: file).isEmpty)
    }

    // MARK: Stored forms

    /// A value kept only in memory is no change (research R1): the
    /// condition a Directory only account keeps, against a decoded file.
    @Test func anUnstoredConditionIsNoChangeAndIsKept() throws {
        var settings = TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeDirectoryOnly,
                                          condition: MatchCondition(field: .model, operator: .contains, text: "glm"))
        settings.additionalSessionDirectories = ["  "]
        let window = Self.changed(Self.base()) { $0.accounts[1].kind = .tokenBased(settings) }
        let file = try Self.stored(window)
        #expect(file != window)
        #expect(Merge.changedNames(from: file, to: window).isEmpty)
        #expect(Merge.isSame(file, window))
        for policy in [Merge.Policy.windowWins, .fileWins] {
            #expect(Merge.merge(base: file, window: window, file: file, policy: policy) == .init(configuration: window, conflicts: []))
            #expect(Merge.merge(base: window, window: window, file: file, policy: policy) == .init(configuration: window, conflicts: []))
            let edited = Self.changed(file) { $0.accounts[1].displayName = "By hand" }
            #expect(Merge.merge(base: window, window: window, file: edited, policy: policy) == .init(configuration: edited, conflicts: []))
        }
    }

    /// Input the checks for saving refuse counts as changed, so they see it
    /// although decoding would drop it (research R1).
    @Test func refusedInputCountsAsChanged() {
        let base = Self.base()
        let inputs: [(String, (inout Configuration) -> Void)] = [
            ("openCodeDirectories", { $0.openCodeDirectories = ["relative/*/x"] }),
            ("account max", { $0.accounts[0].kind.additionalSessionDirectories = ["~/*/claude"] }),
            ("account m1", {
                $0.accounts[1].kind = .tokenBased(TokenBasedSettings(groupId: "g", sessionKind: .claudeCodeVertex,
                                                                     condition: MatchCondition(field: .model, operator: .contains, text: " ")))
            }),
        ]
        for (name, change) in inputs {
            let window = Self.changed(base, change)
            #expect(Merge.changedNames(from: base, to: window) == [name])
            let file = Self.changed(base) { $0.refreshIntervalSeconds = 600 }
            let expected = Self.changed(window) { $0.refreshIntervalSeconds = 600 }
            #expect(Merge.merge(base: base, window: window, file: file, policy: .windowWins) == .init(configuration: expected, conflicts: []))
        }
    }

    // MARK: List order

    @Test func anUnchangedFileOrderTakesTheWindowsOrder() {
        let base = Self.base()
        let window = Self.changed(base) { $0.accounts.swapAt(0, 2) }
        #expect(Merge.merge(base: base, window: window, file: base, policy: .windowWins).configuration.accounts.map(\.id) == ["own", "m1", "max"])
    }

    @Test func aHandReorderedListIsKeptWithTheWindowsAdditionLast() {
        let base = Self.base()
        let file = Self.changed(base) { $0.accounts.swapAt(0, 2) }
        let window = Self.changed(base) { $0.accounts.insert(ArrangementReconcileTests.newSubscription("new"), at: 0) }
        let result = Merge.merge(base: base, window: window, file: file, policy: .windowWins)
        #expect(result.configuration.accounts.map(\.id) == ["own", "m1", "max", "new"])
        #expect(result.conflicts.isEmpty)
    }

    /// Entries present on both sides in another order: the window's order
    /// wins for a Settings change, the file's for Undo.
    @Test func aListReorderedInTheWindow() {
        let base = Self.base()
        let file = Self.changed(base) { $0.groups.insert(BudgetGroup(id: "x", name: "X", budgetUSD: 1), at: 0) }
        let window = Self.changed(base) { $0.groups.swapAt(0, 1) }
        #expect(Merge.merge(base: base, window: window, file: file, policy: .windowWins).configuration.groups.map(\.id) == ["h", "g", "x"])
        #expect(Merge.merge(base: base, window: window, file: file, policy: .fileWins).configuration.groups.map(\.id) == ["x", "g", "h"])
    }

    // MARK: Properties (contracts/settings-merge.md)

    @Test(arguments: [Merge.Policy.windowWins, .fileWins])
    func neutralInputs(policy: Merge.Policy) throws {
        let base = Self.base()
        let other = Self.changed(base) {
            $0.levelColor = .pill
            $0.accounts.remove(at: 1)
            $0.accounts[0].icon = "solid:robot"
            $0.groups.append(BudgetGroup(id: "x", name: "X", budgetUSD: nil))
            $0.priceOverrides = []
        }
        #expect(Merge.merge(base: base, window: other, file: base, policy: policy) == .init(configuration: other, conflicts: []))
        #expect(Merge.merge(base: base, window: base, file: other, policy: policy) == .init(configuration: other, conflicts: []))
        #expect(Merge.merge(base: base, window: other, file: try Self.stored(base), policy: policy).configuration == other)
        #expect(Merge.merge(base: base, window: base, file: try Self.stored(other), policy: policy).configuration == other)
    }
}
