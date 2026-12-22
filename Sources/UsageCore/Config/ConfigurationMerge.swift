import Foundation

/// One change the Settings window applied: the configuration in the file
/// right before the write, and the one written. Undo merges the way back
/// into the file (spec 050 FR-005, research R2).
public struct UndoStep: Equatable, Sendable {
    public let before: Configuration
    public let after: Configuration

    init(before: Configuration, after: Configuration) {
        self.before = before
        self.after = after
    }
}

/// Combines what the Settings window changed with what the file holds, one
/// top-level setting at a time, and accounts, groups and manual prices entry
/// by entry (spec 050 FR-001 to FR-005, contracts/settings-merge.md).
///
/// Values are the same when their stored forms are: some, such as the
/// condition of a Directory only account, live only in memory and are kept
/// (research R1).
enum ConfigurationMerge {
    /// Who wins a setting changed on both sides.
    enum Policy: Equatable, Sendable {
        /// A change made in Settings (FR-003).
        case windowWins
        /// Undo, which never removes a change it did not make (FR-005).
        case fileWins
    }

    struct Result: Equatable, Sendable {
        var configuration: Configuration
        /// Names of the settings and entries changed on both sides to
        /// different values, sorted (contracts/log-lines.md "Names").
        var conflicts: [String]

        init(configuration: Configuration, conflicts: [String]) {
            self.configuration = configuration
            self.conflicts = conflicts
        }
    }

    /// Applies the change from `base` to `window` on top of `file`.
    static func merge(base: Configuration, window: Configuration, file: Configuration, policy: Policy) -> Result {
        // The headline choice is the dropdown's: always the file's and never
        // a difference (FR-002, spec 027 FR-010).
        let base = base.keepingHeadlineChoices(of: file)
        let window = window.keepingHeadlineChoices(of: file)
        var result = file
        var conflicts = Set<String>()

        for field in fields {
            switch decide(windowIsFile: field.isSame(window, file), windowIsBase: field.isSame(window, base),
                          fileIsBase: field.isSame(file, base), policy: policy) {
            case .file: break
            case .window: field.copy(window, &result)
            case .conflict(let windowWins):
                conflicts.insert(field.key)
                if windowWins { field.copy(window, &result) }
            }
        }
        result.accounts = mergeEntries(\.accounts, by: accountEntries, base: base, window: window, file: file, policy: policy, conflicts: &conflicts)
        result.groups = mergeEntries(\.groups, by: groupEntries, base: base, window: window, file: file, policy: policy, conflicts: &conflicts)
        result.priceOverrides = mergeEntries(\.priceOverrides, by: priceEntries, base: base, window: window, file: file, policy: policy, conflicts: &conflicts)
        result = mergeArrangement(into: result, base: base, window: window, file: file, policy: policy, conflicts: &conflicts)
        return Result(configuration: result, conflicts: conflicts.sorted())
    }

    /// Takes `undos` back on top of `file`, oldest first; the conflicts are
    /// what the file kept (FR-005). The store and the window both use it, so
    /// what the window shows is what an undo writes.
    static func reverting(_ undos: [UndoStep], in file: Configuration) -> Result {
        var configuration = file
        var conflicts = Set<String>()
        for step in undos {
            let reverted = merge(base: step.after, window: step.before, file: configuration, policy: .fileWins)
            configuration = reverted.configuration
            conflicts.formUnion(reverted.conflicts)
        }
        return Result(configuration: configuration, conflicts: conflicts.sorted())
    }

    /// The names of the settings and entries whose stored forms differ,
    /// headline choices aside.
    static func changedNames(from old: Configuration, to new: Configuration) -> Set<String> {
        let new = new.keepingHeadlineChoices(of: old)
        var names = Set(fields.filter { !$0.isSame(old, new) }.map(\.key))
        names.formUnion(changedEntries(\.accounts, by: accountEntries, from: old, to: new))
        names.formUnion(changedEntries(\.groups, by: groupEntries, from: old, to: new))
        names.formUnion(changedEntries(\.priceOverrides, by: priceEntries, from: old, to: new))
        if old.arrangement != new.arrangement { names.insert(arrangementKey) }
        return names
    }

    /// The conflicts whose setting or entry still differs between the two
    /// (FR-004). A list is named as a whole while an id or model repeats in
    /// it and by its entries otherwise, so either name stands for the other.
    static func stillChanged(_ conflicts: Set<String>, from old: Configuration, to new: Configuration) -> Set<String> {
        let changed = changedNames(from: old, to: new)
        let lists = [(accountEntries.key, accountEntries.name("")), (groupEntries.key, groupEntries.name("")), (priceEntries.key, priceEntries.name(""))]
        return conflicts.filter { name in
            changed.contains(name) || lists.contains { key, prefix in
                name == key ? changed.contains { $0.hasPrefix(prefix) } : name.hasPrefix(prefix) && changed.contains(key)
            }
        }
    }

    /// True when both would be written to the file as the same bytes.
    static func isSame(_ lhs: Configuration, _ rhs: Configuration) -> Bool {
        lhs == rhs || stored(lhs) == stored(rhs)
    }

    /// `config`, just read from the file, with every account that is stored
    /// the same as in `known` taken from there, so a value kept only in
    /// memory survives an edit of the file (research R1).
    static func keepingUnstoredValues(of known: Configuration, in config: Configuration) -> Configuration {
        var copy = config
        copy.accounts = config.accounts.map { account in
            guard let other = known.account(id: account.id), stored(other) == stored(account) else { return account }
            return other
        }
        return copy
    }

    // MARK: Decision table

    private enum Decision {
        case window
        case file
        case conflict(windowWins: Bool)
    }

    /// The table of contracts/settings-merge.md "Single settings". A value
    /// equal on both sides is taken from the window, which may know more
    /// than the file stores.
    private static func decide(windowIsFile: Bool, windowIsBase: Bool, fileIsBase: Bool, policy: Policy) -> Decision {
        if windowIsFile { return .window }
        if windowIsBase { return .file }
        if fileIsBase { return .window }
        return .conflict(windowWins: policy == .windowWins)
    }

    // MARK: Single settings

    /// One top-level setting that is compared and copied as a whole.
    struct Field: Sendable {
        /// The key in the file.
        let key: String
        let isSame: @Sendable (Configuration, Configuration) -> Bool
        let copy: @Sendable (_ source: Configuration, _ target: inout Configuration) -> Void

        init<Value: Equatable>(_ key: String, get: @escaping @Sendable (Configuration) -> Value,
                               set: @escaping @Sendable (inout Configuration, Value) -> Void) {
            self.key = key
            isSame = { get($0) == get($1) }
            copy = { source, target in set(&target, get(source)) }
        }
    }

    /// Every stored property except `accounts`, `groups`, `priceOverrides`
    /// and `arrangement`, which have rules of their own. A test compares
    /// the list with the properties of `Configuration`.
    static let fields: [Field] = [
        Field("version", get: { $0.version }, set: { $0.version = $1 }),
        Field("refreshIntervalSeconds", get: { $0.refreshIntervalSeconds }, set: { $0.refreshIntervalSeconds = $1 }),
        Field("openCodeDirectories", get: { $0.openCodeDirectories }, set: { $0.openCodeDirectories = $1 }),
        Field("weekFallback", get: { $0.weekFallback }, set: { $0.weekFallback = $1 }),
        Field("alignmentAccountId", get: { $0.alignmentAccountId }, set: { $0.alignmentAccountId = $1 }),
        Field("startAtLogin", get: { $0.startAtLogin }, set: { $0.startAtLogin = $1 }),
        Field("levelColor", get: { $0.levelColor }, set: { $0.levelColor = $1 }),
        Field("showLevelSymbols", get: { $0.showLevelSymbols }, set: { $0.showLevelSymbols = $1 }),
        Field("showResetCountdown", get: { $0.showResetCountdown }, set: { $0.showResetCountdown = $1 }),
        Field("showsRunOutMarker", get: { $0.showsRunOutMarker }, set: { $0.showsRunOutMarker = $1 }),
        Field("notifySignInProblems", get: { $0.notifySignInProblems }, set: { $0.notifySignInProblems = $1 }),
        Field("notifyFreeResetExpiry", get: { $0.notifyFreeResetExpiry }, set: { $0.notifyFreeResetExpiry = $1 }),
        Field("checksForUpdates", get: { $0.checksForUpdates }, set: { $0.checksForUpdates = $1 }),
        Field("adaptiveRefresh", get: { $0.adaptiveRefresh }, set: { $0.adaptiveRefresh = $1 }),
        Field("displayDirection", get: { $0.displayDirection }, set: { $0.displayDirection = $1 }),
        Field("dropdownTheme", get: { $0.dropdownTheme }, set: { $0.dropdownTheme = $1 }),
        Field("seasonalAnimations", get: { $0.seasonalAnimations }, set: { $0.seasonalAnimations = $1 }),
    ]

    // MARK: Entries

    /// How the entries of one list are told apart and named.
    private struct EntryList<Entry: Encodable> {
        /// The key in the file, the name of the list as one setting.
        let key: String
        /// The word before the id of a named entry.
        let label: String
        let id: (Entry) -> String

        func name(_ id: String) -> String { "\(label) \(id)" }
    }

    private static let accountEntries = EntryList<Account>(key: "accounts", label: "account") { $0.id }
    private static let groupEntries = EntryList<BudgetGroup>(key: "groups", label: "group") { $0.id }
    /// By canonical model, as Settings matches them (research R1).
    private static let priceEntries = EntryList<PriceEntry>(key: "priceOverrides", label: "price") { PriceTable.canonicalModel($0.model) }

    /// A list by id, each entry with its stored form; nil when an id
    /// repeats.
    private struct Indexed<Entry: Encodable> {
        let ids: [String]
        let entries: [String: Entry]
        let forms: [String: Data]

        init?(_ list: [Entry], by kind: EntryList<Entry>) {
            ids = list.map(kind.id)
            guard Set(ids).count == ids.count else { return nil }
            entries = Dictionary(uniqueKeysWithValues: zip(ids, list))
            forms = entries.mapValues(ConfigurationMerge.stored)
        }
    }

    private static func mergeEntries<Entry: Encodable>(_ path: KeyPath<Configuration, [Entry]>, by kind: EntryList<Entry>,
                                                       base: Configuration, window: Configuration, file: Configuration,
                                                       policy: Policy, conflicts: inout Set<String>) -> [Entry] {
        let lists = (base: base[keyPath: path], window: window[keyPath: path], file: file[keyPath: path])
        guard let b = Indexed(lists.base, by: kind), let w = Indexed(lists.window, by: kind), let f = Indexed(lists.file, by: kind) else {
            // A repeated id or model: the whole list is one setting (FR-002).
            let forms = (base: stored(lists.base), window: stored(lists.window), file: stored(lists.file))
            switch decide(windowIsFile: forms.window == forms.file, windowIsBase: forms.window == forms.base,
                          fileIsBase: forms.file == forms.base, policy: policy) {
            case .window: return lists.window
            case .file: return lists.file
            case .conflict(let windowWins):
                conflicts.insert(kind.key)
                return windowWins ? lists.window : lists.file
            }
        }
        // "Absent" is a value: nil forms compare like any other.
        var kept: [String: Entry] = [:]
        for id in Set(b.ids).union(w.ids).union(f.ids) {
            switch decide(windowIsFile: w.forms[id] == f.forms[id], windowIsBase: w.forms[id] == b.forms[id],
                          fileIsBase: f.forms[id] == b.forms[id], policy: policy) {
            case .window: kept[id] = w.entries[id]
            case .file: kept[id] = f.entries[id]
            case .conflict(let windowWins):
                conflicts.insert(kind.name(id))
                kept[id] = windowWins ? w.entries[id] : f.entries[id]
            }
        }
        // contracts/settings-merge.md "List order".
        let takesWindow = f.ids == b.ids || (policy == .windowWins && !b.ids.hasSameRelativeOrder(as: w.ids))
        let (first, second) = takesWindow ? (w.ids, f.ids) : (f.ids, w.ids)
        let known = Set(first)
        return (first + second.filter { !known.contains($0) }).compactMap { kept[$0] }
    }

    private static func changedEntries<Entry: Encodable>(_ path: KeyPath<Configuration, [Entry]>, by kind: EntryList<Entry>,
                                                         from old: Configuration, to new: Configuration) -> Set<String> {
        let lists = (old: old[keyPath: path], new: new[keyPath: path])
        guard let o = Indexed(lists.old, by: kind), let n = Indexed(lists.new, by: kind) else {
            return stored(lists.old) == stored(lists.new) ? [] : [kind.key]
        }
        return Set(Set(o.ids).union(n.ids).filter { o.forms[$0] != n.forms[$0] }.map(kind.name))
    }

    // MARK: Saved order

    private static let arrangementKey = "arrangement"

    /// contracts/settings-merge.md "Saved order of the bar". `merged` still
    /// has the file's order. An order is changed when entries both sides
    /// hold follow each other differently; an added, moved or removed entry
    /// alone is placed into the file's order (FR-002, research R3).
    private static func mergeArrangement(into merged: Configuration, base: Configuration, window: Configuration, file: Configuration,
                                         policy: Policy, conflicts: inout Set<String>) -> Configuration {
        var result = merged
        result.arrangement = window.arrangement
        let (baseOrder, windowOrder, fileOrder) = (base.resolvedArrangement, window.resolvedArrangement, file.resolvedArrangement)
        // Untouched in the file: the window's order as it is, which is what
        // makes Undo exact (FR-005). A Settings change also needs the same
        // entries, since the window's order names only its own.
        if file.arrangement == base.arrangement && (policy == .fileWins || fileOrder == baseOrder) { return result }

        let reordered = !windowOrder.hasSameRelativeOrder(as: baseOrder)
        if reordered && policy == .windowWins {
            // An account the file only gained is no order the window
            // overrides, but the place it was given by hand is (FR-003).
            let changedInFile = file.arrangement != base.arrangement || !fileOrder.hasSameRelativeOrder(as: baseOrder)
            if changedInFile && !result.resolvedArrangement.hasSameRelativeOrder(as: fileOrder) { conflicts.insert(arrangementKey) }
            return result
        }
        // A reorder Undo cannot revert is named (FR-005).
        if reordered && !windowOrder.hasSameRelativeOrder(as: fileOrder) { conflicts.insert(arrangementKey) }
        result.arrangement = file.arrangement
        return result.reconcilingArrangement(previous: file)
    }

    // MARK: Placeholder

    /// Both sides without the accounts and groups that exist only in the
    /// placeholder configuration `base`, and without references to them, so
    /// an edit of a placeholder account never reaches the user's file (spec
    /// 050 FR-004).
    static func droppingPlaceholder(base: Configuration, window: Configuration) -> (base: Configuration, window: Configuration) {
        let accountIds = Set(base.accounts.map(\.id)), groupIds = Set(base.groups.map(\.id))
        func dropping(_ config: Configuration) -> Configuration {
            // An account added in the window keeps the budget of its group.
            var copy = groupIds.reduce(config) { $0.removingGroup(id: $1, destination: .ownBudgets) }
            copy.accounts.removeAll { accountIds.contains($0.id) }
            if let id = copy.alignmentAccountId, accountIds.contains(id) { copy.alignmentAccountId = base.alignmentAccountId }
            if var order = copy.arrangement {
                order.entries.removeAll { ($0.kind == .account ? accountIds : groupIds).contains($0.id) }
                order.members = order.members.filter { !groupIds.contains($0.key) }.mapValues { $0.filter { !accountIds.contains($0) } }
                copy.arrangement = order
            }
            return copy
        }
        return (dropping(base), dropping(window))
    }

    // MARK: Stored forms

    /// The bytes a value is written as, with sorted keys. It is not decoded
    /// again: decoding drops input the checks for saving must refuse
    /// (research R1).
    static func stored(_ value: some Encodable) -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        // Only a value that cannot be written at all, such as an amount that
        // is not a number, gets here; its description tells it apart.
        return (try? encoder.encode(value)) ?? Data(String(reflecting: value).utf8)
    }
}
