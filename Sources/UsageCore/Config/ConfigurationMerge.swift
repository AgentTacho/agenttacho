import Foundation

/// One change the Settings window applied: the configuration in the file
/// right before the write, and the one written. Undo merges the way back
/// into the file (spec 050 FR-005, research R2).
public struct UndoStep: Equatable, Sendable {
    public let before: Configuration
    public let after: Configuration

    public init(before: Configuration, after: Configuration) {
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
public enum ConfigurationMerge {
    /// Who wins a setting changed on both sides.
    public enum Policy: Equatable, Sendable {
        /// A change made in Settings (FR-003).
        case windowWins
        /// Undo, which never removes a change it did not make (FR-005).
        case fileWins
    }

    public struct Result: Equatable, Sendable {
        public var configuration: Configuration
        /// Names of the settings and entries changed on both sides to
        /// different values, sorted (contracts/log-lines.md "Names").
        public var conflicts: [String]

        public init(configuration: Configuration, conflicts: [String]) {
            self.configuration = configuration
            self.conflicts = conflicts
        }
    }

    /// Applies the change from `base` to `window` on top of `file`.
    public static func merge(base: Configuration, window: Configuration, file: Configuration, policy: Policy) -> Result {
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
        return Result(configuration: result, conflicts: conflicts.sorted())
    }

    /// The names of the settings and entries whose stored forms differ,
    /// headline choices aside.
    public static func changedNames(from old: Configuration, to new: Configuration) -> Set<String> {
        let new = new.keepingHeadlineChoices(of: old)
        var names = Set(fields.filter { !$0.isSame(old, new) }.map(\.key))
        names.formUnion(changedEntries(\.accounts, by: accountEntries, from: old, to: new))
        names.formUnion(changedEntries(\.groups, by: groupEntries, from: old, to: new))
        names.formUnion(changedEntries(\.priceOverrides, by: priceEntries, from: old, to: new))
        return names
    }

    /// True when both would be written to the file as the same bytes.
    public static func isSame(_ lhs: Configuration, _ rhs: Configuration) -> Bool {
        lhs == rhs || stored(lhs) == stored(rhs)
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

extension Array where Element: Hashable {
    /// True when the elements both lists hold follow each other in the same
    /// order (spec 050 FR-002: additions and removals are no reorder).
    func hasSameRelativeOrder(as other: [Element]) -> Bool {
        let mine = Set(self), others = Set(other)
        return filter(others.contains) == other.filter(mine.contains)
    }
}
