import Foundation
import UsageCore

/// What a scenario shows once it has played, computed by the app's own
/// logic (spec 024 FR-016, data-model "Coverage").
public struct CoverageReport: Sendable {
    /// Bar levels after the last frame.
    public let levels: Set<BarLevel>
    /// `↗` and `↑` markers in the bar after the last frame.
    public let markers: Set<String>
    /// Pace markers at launch, before the scripted threshold changes (spec 046 FR-011).
    public let initialMarkers: Set<String>
    /// Pace states of the dropdown's rows after the last frame, as their
    /// bar ticks and notes show them (spec 025 FR-002): `onPace`, `behind`,
    /// `ahead`.
    public let paceStates: Set<String>
    /// Names of budget owners and ids of token accounts marked incomplete.
    public let incompleteOwners: [String]
    /// Harnesses with usage in any breakdown.
    public let harnesses: Set<Harness>
    /// Rows that call for attention after the last frame, the ones with an
    /// orange note (spec 025 FR-004, FR-035).
    public let attentionRows: [BurnWindowKey]
    /// Names of groups with exactly one member, shown without a member line
    /// (spec 025 FR-010).
    public let singleMemberGroups: [String]
    /// Display names of accounts and names of groups whose times read
    /// absolute (spec 025 FR-021).
    public let absoluteTimeOwners: [String]
    /// Threshold crossings from the launch refresh to the last frame, as
    /// `<display name>@<threshold>`, in order.
    public let crossings: [String]
    /// Each group's member lines and member tables by group name, as the
    /// budget section shows them (spec 026 FR-007).
    public let memberDisplays: [String: MemberDisplay]
    /// The tag of each bar entry that shows one, by entry id (spec 027
    /// FR-008, FR-015).
    public let barTags: [String: String]
    /// The value of each bar entry by entry id ("58%"), so the coverage
    /// test can check the value under a tag (spec 027 FR-015).
    public let barValues: [String: String]
    /// The name of each Claude and Codex subscription's headline row, the
    /// row with the `●`, by account id (spec 027 FR-002, FR-015).
    public let headlineRows: [String: String]
    /// Temporarily shown windows whose preferred row keeps the dot (spec 046 FR-011).
    public let headlineOverrides: [String: String]
    /// The names of the rows each Claude section shows, in order, by
    /// account id: one per window the latest values contain (spec 040
    /// FR-006, FR-020).
    public let claudeRows: [String: [String]]
    /// The band of each dropdown section in dropdown order, Unassigned last
    /// when shown, as the dropdown draws them (spec 028 FR-012).
    public let sectionStripes: [BandStyle]
    /// Dropdown rows (windows and budgets) whose level is critical from
    /// their owner's thresholds while their rounded used percent is below
    /// 100, the threshold-driven red (spec 030 FR-020).
    public let thresholdCriticalRows: [BurnWindowKey]
    /// Bar entries at the critical level without a real limit, by entry id
    /// (spec 030 FR-004, FR-020).
    public let thresholdCriticalEntries: [String]
    /// True when a subscription account shows a free limit reset with an
    /// expiry after the last frame (spec 033 FR-021).
    public let resetTicketsWithExpiry: Bool
    /// True when a subscription account shows a free limit reset without
    /// expiry after the last frame (spec 033 FR-021).
    public let resetTicketsWithoutExpiry: Bool
    /// Each section of an own budget without an amount after the last
    /// frame, by account id, from the dropdown's presentation (spec 041
    /// FR-022, spec 043 FR-023).
    public let noLimitSections: [String: NoLimitSectionCoverage]
    /// Each section of a group without an amount after the last frame, by
    /// group id, from the dropdown's presentation and member lines (spec
    /// 044 FR-024).
    public let noLimitGroupSections: [String: NoLimitGroupSectionCoverage]
    /// The snapshot after the last frame.
    public let snapshot: UsageSnapshot
}

/// What the section of an own budget without an amount shows: its resolved
/// headline measure, its headline and value line, built by
/// `NoLimitPresentation` as in the dropdown (spec 041 FR-022, spec 043
/// FR-023).
public struct NoLimitSectionCoverage: Equatable, Sendable {
    public let measure: HeadlineMeasure?
    public let headline: String?
    public let valueLine: String?
    public let notes: [SectionNote]
}

/// What the section of a group without an amount shows: its resolved
/// headline measure, its headline and its member lines' trailing texts in
/// member order, built by `NoLimitPresentation`, `MemberDisplay` and
/// `MemberLineText` as in the dropdown (spec 044 FR-024).
public struct NoLimitGroupSectionCoverage: Equatable, Sendable {
    public let measure: HeadlineMeasure?
    public let headline: String?
    public let memberLines: [String]
}

/// Plays a scenario through a `RefreshCoordinator` with the three demo
/// sources and a clock that jumps from frame to frame, the way the demo app
/// does in real time (spec 024 FR-012, FR-016).
public enum ScenarioCoverage {
    /// One refresh at launch, one at each frame's refresh time
    /// (`DemoSetup.frameRefreshDates`), like the app. The configuration lives in a temporary folder
    /// that is removed afterwards.
    public static func evaluate(scenario: Scenario, launch: Date, calendar: Calendar = .autoupdatingCurrent) async throws -> CoverageReport {
        let fm = FileManager.default
        let folder = fm.temporaryDirectory.appendingPathComponent("agenttacho-demo-coverage-" + UUID().uuidString)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? fm.removeItem(at: folder) }

        let store = ConfigStore(fileURL: folder.appendingPathComponent("config.json"))
        try store.save(scenario.configuration)
        let clock = CoverageClock(launch)
        let coordinator = RefreshCoordinator(configStore: store, log: DiagnosticLog(fileURL: folder.appendingPathComponent("usage.log")),
                                             resolver: WindowResolver(), aggregator: Aggregator(), calendar: calendar,
                                             clock: { clock.now() })
        let player = ScenarioPlayer(scenario: scenario, launch: launch)
        let prices = scenario.importedPrices ?? .empty
        for source in DemoSetup.sources(player: player, builtInPrices: try PriceTable.builtIn(), importedPrices: { prices },
                                        calendar: calendar) {
            await coordinator.register(source)
        }

        let configuration = scenario.configuration
        var tracker = ThresholdTracker()
        var snapshot = await coordinator.refreshAndWait(trigger: .launch)
        let initialItems = BarLayout.segments(snapshot: snapshot, configuration: configuration)
        let initialMarkers = Set(initialItems.compactMap(\.runOutGlyph))
        var crossings = tracker.observe(snapshot: snapshot, configuration: configuration)
        for date in DemoSetup.frameRefreshDates(scenario, launch: launch) {
            clock.set(date)
            snapshot = await coordinator.refreshAndWait(trigger: .scheduled)
            crossings += tracker.observe(snapshot: snapshot, configuration: configuration)
        }

        let items = BarLayout.segments(snapshot: snapshot, configuration: configuration)
        // The scenario's effective price table, as the dropdown has it.
        let effectivePrices = PriceTable.effective(builtIn: try PriceTable.builtIn(), imported: prices,
                                                   overrides: configuration.priceOverrides)
        // The markers as the bar draws them.
        let markers = Set(BarPresentation.entries(items, settings: configuration.levelDisplay).compactMap(\.runOutMarker))
        let headlines = subscriptionHeadlines(snapshot, configuration: configuration)
        return CoverageReport(levels: Set(items.map(\.level)), markers: markers, initialMarkers: initialMarkers,
                              paceStates: paceStates(snapshot), incompleteOwners: incomplete(snapshot, configuration: configuration),
                              harnesses: harnesses(snapshot),
                              attentionRows: attentionRows(snapshot),
                              singleMemberGroups: configuration.groups.filter { configuration.members(of: $0.id).count == 1 }.map(\.name),
                              absoluteTimeOwners: absoluteTimeOwners(configuration),
                              crossings: crossings.map { "\($0.entityName)@\($0.threshold)" },
                              memberDisplays: memberDisplays(snapshot, configuration: configuration),
                              barTags: Dictionary(uniqueKeysWithValues: items.compactMap { item in item.tag.map { (item.id, $0) } }),
                              barValues: Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.value) }),
                              headlineRows: headlines.mapValues(\.preferred.rowName),
                              headlineOverrides: headlines.filter { $0.value.isOverride }.mapValues(\.shown.rowName),
                              claudeRows: snapshot.subscriptions.compactMapValues { entry in
                                  entry.status?.effective(now: snapshot.generatedAt).windows.map(\.name)
                              },
                              sectionStripes: SectionBands.stripes(arrangedCount: configuration.arrangedEntries.count,
                                                                   unassignedShown: SectionBands.showsUnassigned(snapshot)),
                              thresholdCriticalRows: thresholdCriticalRows(snapshot, configuration: configuration),
                              thresholdCriticalEntries: items.filter { $0.level == .critical && !$0.overLimit }.map(\.id),
                              resetTicketsWithExpiry: shownTickets(snapshot).contains { $0.expiresAt != nil },
                              resetTicketsWithoutExpiry: shownTickets(snapshot).contains { $0.expiresAt == nil },
                              noLimitSections: noLimitSections(snapshot, configuration: configuration, prices: effectivePrices,
                                                               calendar: calendar),
                              noLimitGroupSections: noLimitGroupSections(snapshot, configuration: configuration, prices: effectivePrices,
                                                                         calendar: calendar),
                              snapshot: snapshot)
    }

    /// The sections of groups without an amount (spec 044 FR-024), built by
    /// the dropdown's own `NoLimitPresentation.make(group:...)` and
    /// `MemberLineText.lines`, in en_US.
    static func noLimitGroupSections(_ snapshot: UsageSnapshot, configuration: Configuration, prices: PriceTable,
                                     calendar: Calendar) -> [String: NoLimitGroupSectionCoverage] {
        var sections: [String: NoLimitGroupSectionCoverage] = [:]
        let locale = Locale(identifier: "en_US")
        for entry in configuration.arrangedEntries {
            guard case .group(let group, let members) = entry,
                  let presentation = NoLimitPresentation.make(
                    group: group, snapshot: snapshot, prices: prices,
                    times: TimeText(format: group.timeFormat, now: snapshot.generatedAt, calendar: calendar, locale: locale),
                    dates: NoteDates(locale: locale, timeZone: calendar.timeZone)) else { continue }
            var lines: [String] = []
            if let measure = presentation.measure, let period = snapshot.noLimitGroups[group.id]?.period {
                lines = MemberLineText.lines(memberIds: members.map(\.id), usage: snapshot.tokenAccounts, rule: .measure(measure),
                                             period: period).map(\.text.text)
            }
            sections[group.id] = NoLimitGroupSectionCoverage(measure: presentation.measure, headline: presentation.headline,
                                                             memberLines: lines)
        }
        return sections
    }

    /// The sections of own budgets without an amount (spec 043 FR-023),
    /// built by the dropdown's own
    /// `NoLimitPresentation.make(account:snapshot:prices:times:dates:)` with
    /// the scenario's effective price table, in en_US (spec 041 FR-022).
    static func noLimitSections(_ snapshot: UsageSnapshot, configuration: Configuration, prices: PriceTable,
                                calendar: Calendar) -> [String: NoLimitSectionCoverage] {
        var sections: [String: NoLimitSectionCoverage] = [:]
        let locale = Locale(identifier: "en_US")
        for account in configuration.tokenBasedAccounts {
            guard let presentation = NoLimitPresentation.make(
                account: account, snapshot: snapshot, prices: prices,
                times: TimeText(format: account.timeFormat, now: snapshot.generatedAt, calendar: calendar, locale: locale),
                dates: NoteDates(locale: locale, timeZone: calendar.timeZone)) else { continue }
            sections[account.id] = NoLimitSectionCoverage(measure: presentation.measure, headline: presentation.headline,
                                                          valueLine: presentation.valueLine,
                                                          notes: presentation.notes)
        }
        return sections
    }

    /// The usable free limit resets of every Claude and Codex subscription
    /// entry at the snapshot's time, as the dropdown shows them (spec 033
    /// FR-008, FR-012).
    static func shownTickets(_ snapshot: UsageSnapshot) -> [ResetTicket] {
        let all = snapshot.subscriptions.values.flatMap(\.resetTickets) + snapshot.codexLimits.values.flatMap(\.resetTickets)
        return all.usable(at: snapshot.generatedAt)
    }

    /// The rows the dropdown draws red below 100%, decided by the same
    /// `RowBar` level as the dropdown: every Claude and Codex window with
    /// its account's thresholds and every budget with its own (spec 030
    /// FR-005, FR-020). A reached Codex limit is a real limit, not a
    /// threshold-driven red.
    static func thresholdCriticalRows(_ snapshot: UsageSnapshot, configuration: Configuration) -> [BurnWindowKey] {
        let now = snapshot.generatedAt
        var rows: [BurnWindowKey] = []
        func window(_ key: BurnWindowKey, used: Double, limitReached: Bool = false, thresholds: [Int]) {
            guard used.isFinite, !limitReached, PercentFormatter.rounded(used) < 100 else { return }
            let bar = RowBar.make(usedPercent: used, limitReached: false, thresholds: thresholds, direction: .used, reading: nil)
            if bar.level == .critical { rows.append(key) }
        }
        func budget(_ key: BurnWindowKey, entry: GroupEntry?, thresholds: [Int]) {
            guard let entry, entry.percent < 100 else { return }
            if RowBar.budget(entry, thresholds: thresholds, direction: .used, reading: nil).level == .critical { rows.append(key) }
        }
        for account in configuration.accounts {
            switch account.kind {
            case .subscription(let settings):
                guard let status = snapshot.subscriptions[account.id]?.status?.effective(now: now) else { continue }
                // Every row the section shows (spec 040 FR-006).
                for limit in status.windows {
                    window(.claude(account.id, limit.identity), used: limit.utilizationPercent, thresholds: settings.thresholds)
                }
            case .codexSubscription(let settings):
                for codex in snapshot.codexLimits[account.id]?.windows(now: now) ?? [] {
                    window(.codex(account.id, codex.name), used: codex.usedPercent, limitReached: codex.limitReached,
                           thresholds: settings.thresholds)
                }
            case .tokenBased(let settings):
                if let own = settings.ownBudget {
                    budget(.accountBudget(account.id), entry: snapshot.accountBudgets[account.id], thresholds: own.thresholds)
                }
            }
        }
        for group in configuration.groups {
            budget(.group(group.id), entry: snapshot.groups[group.id], thresholds: group.thresholds)
        }
        return rows
    }

    /// The subscription sections use the same presentation as the app (spec 046 FR-011).
    private static func subscriptionHeadlines(_ snapshot: UsageSnapshot, configuration: Configuration)
        -> [String: SubscriptionHeadline] {
        var headlines: [String: SubscriptionHeadline] = [:]
        for account in configuration.accounts {
            switch account.kind {
            case .subscription(let settings):
                headlines[account.id] = HeadlineWindow.claudePresentation(accountId: account.id, entry: snapshot.subscriptions[account.id],
                                                                         choice: settings.headlineWindow, thresholds: settings.thresholds,
                                                                         now: snapshot.generatedAt)
            case .codexSubscription(let settings):
                headlines[account.id] = snapshot.codexLimits[account.id].flatMap {
                    HeadlineWindow.codexPresentation(accountId: account.id, entry: $0, choice: settings.headlineWindow,
                                                     thresholds: settings.thresholds, now: snapshot.generatedAt)
                }
            case .tokenBased:
                continue
            }
        }
        return headlines
    }

    /// Every group's member lines and member tables by group name, from the
    /// same rule and the same inputs as the dropdown's budget section: the
    /// arranged members in member order (spec 008 FR-003) with their usage
    /// entries (spec 026 FR-007, idea inbox member-line-rule-in-core).
    static func memberDisplays(_ snapshot: UsageSnapshot, configuration: Configuration) -> [String: MemberDisplay] {
        let groups: [(String, MemberDisplay)] = configuration.arrangedEntries.compactMap { entry in
            guard case .group(let group, let members) = entry else { return nil }
            return (group.name, MemberDisplay.make(memberIds: members.map(\.id), usage: snapshot.tokenAccounts))
        }
        return Dictionary(groups, uniquingKeysWith: { first, _ in first })
    }

    /// The keys whose pace reading calls for attention: the rows that show
    /// an orange bar and note (spec 025 FR-003, FR-004, research R11).
    static func attentionRows(_ snapshot: UsageSnapshot) -> [BurnWindowKey] {
        snapshot.paceKeys.filter { snapshot.paceReading(for: $0)?.callsForAttention == true }
    }

    /// The sections whose times read absolute, by the format that takes
    /// effect: a group member's own value does not count, its group's does
    /// (spec 025 FR-016, FR-021).
    static func absoluteTimeOwners(_ configuration: Configuration) -> [String] {
        configuration.arrangedEntries.compactMap { entry in
            guard configuration.timeFormat(for: entry) == .absolute else { return nil }
            switch entry {
            case .account(let account): return account.displayName
            case .group(let group, _): return group.name
            }
        }
    }

    /// The paces the dropdown shows as bar ticks: every Claude window with
    /// a length (spec 040 FR-007), every Codex window, every budget.
    static func paceStates(_ snapshot: UsageSnapshot) -> Set<String> {
        let now = snapshot.generatedAt
        var paces: [Pace?] = []
        for entry in snapshot.subscriptions.values {
            guard let status = entry.status?.effective(now: now) else { continue }
            paces += status.windows.map { status.pace(of: $0, now: now) }
        }
        for entry in snapshot.codexLimits.values {
            paces += entry.windows(now: now).map { entry.pace(of: $0, now: now) }
        }
        paces += snapshot.groups.values.map { $0.pace(now: now) }
        paces += snapshot.accountBudgets.values.map { $0.pace(now: now) }
        return Set(paces.compactMap { pace in
            switch pace?.status {
            case .onPace?: return "onPace"
            case .ahead?: return "ahead"
            case .behind?: return "behind"
            case nil: return nil
            }
        })
    }

    static func incomplete(_ snapshot: UsageSnapshot, configuration: Configuration) -> [String] {
        let owners = configuration.budgetOwners.filter { owner in
            let entry = owner.kind == .group ? snapshot.groups[owner.id] : snapshot.accountBudgets[owner.id]
            return entry?.incomplete == true
        }.map(\.name)
        let accounts = snapshot.tokenAccounts.filter(\.value.incomplete).keys.sorted()
        return owners + accounts
    }

    /// The usage entries, at launch and in frames, whose harness is not
    /// their account's harness, as `account: harness`: since spec 037 an
    /// account reads one harness only (FR-008, FR-019), so the demo must
    /// not show usage the app would never attribute that way.
    public static func harnessMismatches(_ scenario: Scenario) -> [String] {
        let entries = scenario.usage + scenario.frames.flatMap { $0.usage ?? [] }
        return entries.compactMap { entry in
            guard let account = scenario.configuration.account(id: entry.account), account.harness != entry.harness else { return nil }
            return "\(entry.account): \(entry.harness.rawValue)"
        }
    }

    static func harnesses(_ snapshot: UsageSnapshot) -> Set<Harness> {
        var breakdowns = snapshot.subscriptions.values.map(\.breakdown)
        breakdowns += snapshot.groups.values.map(\.breakdown)
        breakdowns += snapshot.accountBudgets.values.map(\.breakdown)
        breakdowns += snapshot.tokenAccounts.values.map(\.breakdown)
        breakdowns += snapshot.codexPlanTokens.values.map(\.breakdown)
        return Set(breakdowns.flatMap(\.perHarness).filter { $0.totalTokens > 0 }.map(\.harness))
    }
}

/// The coverage run's clock, moved from frame to frame.
private final class CoverageClock: @unchecked Sendable {
    private let lock = NSLock()
    private var current: Date

    init(_ start: Date) {
        current = start
    }

    func now() -> Date {
        lock.lock(); defer { lock.unlock() }
        return current
    }

    func set(_ date: Date) {
        lock.lock(); current = date; lock.unlock()
    }
}
