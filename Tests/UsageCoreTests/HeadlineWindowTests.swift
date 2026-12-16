import Foundation
import Testing
@testable import UsageCore

/// spec 027 FR-005, FR-006, FR-008, research R3, R5: the headline window of
/// a Claude subscription, resolved from the choice and the latest values.
@Suite struct ClaudeHeadlineWindowTests {
    static let now = isoDate("2026-10-14T15:00:00Z")
    static let hour: TimeInterval = 3600

    static func status(five: Double? = 58, seven: Double? = 70, models: [ClaudeLimit] = [],
                       fiveResetsIn: TimeInterval = 2.5 * hour) -> SubscriptionStatus {
        let plan = [five.map { ClaudeLimit.fiveHour($0, resetsAt: now.addingTimeInterval(fiveResetsIn)) },
                    seven.map { ClaudeLimit.sevenDay($0, resetsAt: now.addingTimeInterval(3 * 24 * hour)) }]
        return SubscriptionStatus(windows: plan.compactMap { $0 } + models, fetchedAt: now)
    }

    static let fable = ClaudeLimit.model("Fable", 31, resetsAt: now.addingTimeInterval(3 * 24 * hour))

    static func resolve(_ status: SubscriptionStatus?, _ choice: HeadlineChoice?) -> ResolvedHeadline {
        HeadlineWindow.claude(accountId: "acc-max", status: status, choice: choice, now: now)
    }

    /// The presentation of a signed-in account with `status`, at the
    /// default thresholds (spec 046 FR-001 to FR-004).
    static func presentation(_ status: SubscriptionStatus?, _ choice: HeadlineChoice?) -> SubscriptionHeadline? {
        HeadlineWindow.claudePresentation(accountId: "acc-max", entry: SubscriptionEntry(status: status, state: .ok),
                                          choice: choice, thresholds: [], now: now)
    }

    /// The percent the bar entry and the section header draw for `choice`
    /// (spec 046 FR-004). No window here reaches the default warning
    /// threshold, so the shown window is the resolved headline; nil when it
    /// is another window or there is no presentation.
    static func shownPercent(_ status: SubscriptionStatus?, _ choice: HeadlineChoice?) -> Int? {
        guard let presentation = presentation(status, choice), presentation.shown == resolve(status, choice) else { return nil }
        return presentation.percent
    }

    @Test(arguments: [nil, HeadlineChoice.claude(.sevenDay)])
    func defaultIsTheSevenDayWindow(choice: HeadlineChoice?) {
        let status = Self.status()
        let headline = Self.resolve(status, choice)
        #expect(headline.claudeWindow == .sevenDay)
        #expect(headline.codexName == nil)
        #expect(headline.isDefault)
        #expect(Self.shownPercent(status, choice) == 70)
        #expect(headline.tag == nil)
        #expect(headline.rowName == "7-day")
        #expect(headline.accessibilityName == "7-day window")
        #expect(headline.pace == status.window(.sevenDay).flatMap { status.pace(of: $0, now: Self.now) })
        #expect(headline.burnKey == .claude("acc-max", .sevenDay))
    }

    /// A chosen model limit whose reset passed shows 0% with its tag and
    /// stays the headline (edge case, spec 010 FR-016).
    @Test func resetModelLimitShowsZeroWithTag() {
        let passed = ClaudeLimit.model("Fable", 31, resetsAt: Self.now.addingTimeInterval(-Self.hour))
        let status = Self.status(models: [passed])
        let headline = Self.resolve(status, .claude(.model("Fable")))
        #expect(headline.claudeWindow == .model("Fable"))
        #expect(!headline.isDefault)
        #expect(Self.shownPercent(status, .claude(.model("Fable"))) == 0)
        #expect(headline.tag == "Fable")
    }

    @Test func fiveHourWindow() {
        let status = Self.status()
        let headline = Self.resolve(status, .claude(.fiveHour))
        #expect(headline.claudeWindow == .fiveHour)
        #expect(!headline.isDefault)
        #expect(Self.shownPercent(status, .claude(.fiveHour)) == 58)
        #expect(headline.tag == "5h")
        #expect(headline.rowName == "5-hour")
        #expect(headline.accessibilityName == "5-hour window")
        #expect(headline.pace == status.window(.fiveHour).flatMap { status.pace(of: $0, now: Self.now) })
        #expect(headline.pace != nil)
        #expect(headline.burnKey == .claude("acc-max", .fiveHour))
    }

    /// spec 040 FR-010 (replaces spec 027 US3 scenario 4): a chosen 5-hour
    /// window the values do not contain falls back to the default window,
    /// without a tag.
    @Test func absentFiveHourFallsBackToTheDefault() {
        for status in [Self.status(five: nil), nil] {
            let headline = Self.resolve(status, .claude(.fiveHour))
            #expect(headline.claudeWindow == .sevenDay)
            #expect(headline.isDefault)
            #expect(Self.shownPercent(status, .claude(.fiveHour)) == (status == nil ? nil : 70))
            #expect(headline.tag == nil)
            #expect(headline.rowName == "7-day")
        }
    }

    /// Without values the default window resolves without pace or tag, and
    /// there is no presentation, so the bar and the header draw no percent.
    @Test func defaultWithoutValues() {
        let headline = Self.resolve(nil, nil)
        #expect(headline.claudeWindow == .sevenDay)
        #expect(headline.isDefault)
        #expect(headline.pace == nil)
        #expect(Self.presentation(nil, nil) == nil)
        #expect(headline.tag == nil)
        #expect(Self.resolve(nil, .claude(.model("Fable"))).isDefault)
    }

    @Test func modelLimit() {
        let status = Self.status(models: [Self.fable])
        let headline = Self.resolve(status, .claude(.model("Fable")))
        #expect(headline.claudeWindow == .model("Fable"))
        #expect(!headline.isDefault)
        #expect(Self.shownPercent(status, .claude(.model("Fable"))) == 31)
        #expect(headline.tag == "Fable")
        #expect(headline.rowName == "Fable")
        #expect(headline.accessibilityName == "Fable weekly limit")
        #expect(headline.pace == status.window(.model("Fable")).flatMap { status.pace(of: $0, now: Self.now) })
        #expect(headline.burnKey == .claude("acc-max", .model("Fable")))
    }

    /// A missing model limit, or one of another case, falls back to the
    /// default window without a tag (FR-006).
    @Test func missingModelLimitFallsBack() {
        for (status, choice) in [(Self.status(), HeadlineChoice.claude(.model("Fable"))),
                                 (Self.status(models: [Self.fable]), .claude(.model("fable")))] {
            let headline = Self.resolve(status, choice)
            #expect(headline.claudeWindow == .sevenDay)
            #expect(headline.isDefault)
            #expect(Self.shownPercent(status, choice) == 70)
            #expect(headline.tag == nil)
            #expect(headline.rowName == "7-day")
        }
    }

    /// A model name longer than 8 characters is cut to 7 plus "…" (FR-008).
    @Test func longModelNamesAreCut() {
        func model(_ name: String) -> ClaudeLimit { .model(name, 1, resetsAt: nil) }
        #expect(HeadlineWindow.tag(claude: model("Fable")) == "Fable")
        #expect(HeadlineWindow.tag(claude: model("Abcdefgh")) == "Abcdefgh")
        #expect(HeadlineWindow.tag(claude: model("Abcdefghi")) == "Abcdefg…")
        #expect(HeadlineWindow.tag(claude: .fiveHour(1, resetsAt: nil)) == "5h")
        #expect(HeadlineWindow.tag(claude: .sevenDay(1, resetsAt: nil)) == "7d")
        let long = ClaudeLimit.model("Opus 4.6 Max", 12, resetsAt: Self.now.addingTimeInterval(Self.hour))
        let headline = Self.resolve(Self.status(models: [long]), .claude(.model("Opus 4.6 Max")))
        #expect(headline.tag == "Opus 4.…")
        #expect(headline.accessibilityName == "Opus 4.6 Max weekly limit")
    }

    /// A window whose reset passed shows 0% and keeps the choice (spec 010
    /// FR-016).
    @Test func resetFiveHourWindowShowsZero() {
        let status = Self.status(five: 58, fiveResetsIn: -60)
        let headline = Self.resolve(status, .claude(.fiveHour))
        #expect(Self.shownPercent(status, .claude(.fiveHour)) == 0)
        #expect(headline.tag == "5h")
        #expect(headline.pace == nil)
    }

    /// What a click on each row stores: the 7-day row clears the choice.
    @Test func choiceForClaudeRows() {
        let status = Self.status(models: [Self.fable])
        #expect(HeadlineWindow.choice(forClaude: .fiveHour, status: status) == .claude(.fiveHour))
        #expect(HeadlineWindow.choice(forClaude: .sevenDay, status: status) == nil)
        #expect(HeadlineWindow.choice(forClaude: .model("Fable"), status: status) == .claude(.model("Fable")))
        #expect(HeadlineWindow.choice(forClaude: .sevenDay, status: nil) == nil)
    }
}

/// spec 027 FR-005, FR-006, FR-008: the headline window of a Codex plan.
@Suite struct CodexHeadlineWindowTests {
    static let now = isoDate("2026-10-14T15:00:00Z")
    static let hour: TimeInterval = 3600

    static func window(_ minutes: Int, _ used: Double, resetsIn: TimeInterval = 2 * hour) -> CodexLimitWindow {
        CodexLimitWindow(lengthMinutes: minutes, usedPercent: used, resetsAt: now.addingTimeInterval(resetsIn))
    }

    static func entry(_ windows: [CodexLimitWindow]) -> CodexLimitsEntry {
        CodexLimitsEntry(observation: CodexLimitObservation(planType: "plus", observedAt: now, origin: .live, windows: windows),
                         state: .live)
    }

    static let plus = entry([window(300, 40), window(10080, 60, resetsIn: 3 * 24 * hour)])

    static func resolve(_ entry: CodexLimitsEntry, _ choice: HeadlineChoice?) -> ResolvedHeadline? {
        HeadlineWindow.codex(accountId: "acc-codex", entry: entry, choice: choice, now: now)
    }

    /// The percent the bar entry and the section header draw for `choice`
    /// (spec 046 FR-004), as `ClaudeHeadlineWindowTests.shownPercent`.
    static func shownPercent(_ entry: CodexLimitsEntry, _ choice: HeadlineChoice?) -> Int? {
        guard let presentation = HeadlineWindow.codexPresentation(accountId: "acc-codex", entry: entry, choice: choice,
                                                                  thresholds: [], now: now),
              presentation.shown == resolve(entry, choice) else { return nil }
        return presentation.percent
    }

    @Test func defaultIsTheLongestWindow() throws {
        let headline = try #require(Self.resolve(Self.plus, nil))
        #expect(headline.claudeWindow == nil)
        #expect(headline.codexName == "weekly")
        #expect(headline.isDefault)
        #expect(Self.shownPercent(Self.plus, nil) == 60)
        #expect(headline.tag == nil)
        #expect(headline.rowName == "weekly")
        #expect(headline.accessibilityName == "weekly window")
        #expect(headline.burnKey == .codex("acc-codex", "weekly"))
    }

    @Test func fiveHourWindow() throws {
        let headline = try #require(Self.resolve(Self.plus, .codexWindow("5-hour")))
        #expect(headline.codexName == "5-hour")
        #expect(!headline.isDefault)
        #expect(Self.shownPercent(Self.plus, .codexWindow("5-hour")) == 40)
        #expect(headline.tag == "5h")
        #expect(headline.rowName == "5-hour")
        #expect(headline.accessibilityName == "5-hour window")
        let fiveHour = try #require(Self.plus.windows(now: Self.now).first)
        #expect(headline.pace == Self.plus.pace(of: fiveHour, now: Self.now))
        #expect(headline.burnKey == .codex("acc-codex", "5-hour"))
    }

    /// An observation keeps one window per name (spec 007 FR-009), and the
    /// headline row is the last window of its name, like `barWindow` and
    /// the burn inputs, so only one row is marked.
    @Test func oneRowPerNameIsMarked() throws {
        let entry = Self.entry([Self.window(300, 10), Self.window(310, 45), Self.window(10080, 60)])
        let headline = try #require(Self.resolve(entry, .codexWindow("5-hour")))
        #expect(Self.shownPercent(entry, .codexWindow("5-hour")) == 10)
        let windows = entry.windows(now: Self.now)
        #expect(windows.count == 2)
        #expect(HeadlineWindow.codexHeadlineIndex(headline, windows: windows) == 0)
        let fallback = try #require(Self.resolve(entry, nil))
        #expect(HeadlineWindow.codexHeadlineIndex(fallback, windows: windows) == 1)
        // Rows with one name: the last one carries the marker.
        let rows = [Self.window(300, 10), Self.window(310, 45), Self.window(10080, 60)]
        #expect(HeadlineWindow.codexHeadlineIndex(headline, windows: rows) == 1)
        #expect(HeadlineWindow.codexHeadlineIndex(ClaudeHeadlineWindowTests.resolve(nil, nil), windows: rows) == nil)
    }

    @Test func tags() {
        #expect(HeadlineWindow.tag(codexName: "5-hour") == "5h")
        #expect(HeadlineWindow.tag(codexName: "2-hour") == "2h")
        #expect(HeadlineWindow.tag(codexName: "30-day") == "30d")
        #expect(HeadlineWindow.tag(codexName: "weekly") == "wk")
    }

    /// A weekly window that is not the longest carries the "wk" tag.
    @Test func weeklyWindowThatIsNotTheLongest() throws {
        let entry = Self.entry([Self.window(10080, 60), Self.window(43200, 20)])
        let headline = try #require(Self.resolve(entry, .codexWindow("weekly")))
        #expect(headline.tag == "wk")
        #expect(headline.accessibilityName == "weekly window")
        #expect(try #require(Self.resolve(entry, nil)).rowName == "30-day")
    }

    /// A chosen window that is the longest one is the default, without tag.
    @Test func chosenLongestWindowIsTheDefault() throws {
        let headline = try #require(Self.resolve(Self.plus, .codexWindow("weekly")))
        #expect(headline.isDefault)
        #expect(headline.tag == nil)
    }

    /// A chosen window the plan no longer reports falls back to the longest.
    @Test func missingWindowFallsBack() throws {
        let entry = Self.entry([Self.window(10080, 60)])
        let headline = try #require(Self.resolve(entry, .codexWindow("5-hour")))
        #expect(headline.isDefault)
        #expect(headline.codexName == "weekly")
        #expect(Self.shownPercent(entry, .codexWindow("5-hour")) == 60)
        #expect(headline.tag == nil)
    }

    @Test func noWindowsGivesNil() {
        #expect(Self.resolve(CodexLimitsEntry(observation: nil, state: .unavailable(reason: "offline")), .codexWindow("5-hour")) == nil)
        #expect(Self.resolve(Self.entry([]), nil) == nil)
    }

    /// What a click on each row stores: the longest window clears it.
    @Test func choiceForCodexRows() {
        #expect(HeadlineWindow.choice(forCodex: "weekly", entry: Self.plus, now: Self.now) == nil)
        #expect(HeadlineWindow.choice(forCodex: "5-hour", entry: Self.plus, now: Self.now) == .codexWindow("5-hour"))
    }

    /// A stored 5-hour choice on a plan that now reports only its 5-hour
    /// window: that window is the default, without tag, and a click on its
    /// row clears the choice (edge cases: the chosen window becomes the
    /// longest; a plan with one window).
    @Test func chosenWindowBecomesTheOnlyOne() throws {
        let entry = Self.entry([Self.window(300, 40)])
        let headline = try #require(Self.resolve(entry, .codexWindow("5-hour")))
        #expect(headline.isDefault)
        #expect(headline.tag == nil)
        #expect(headline.rowName == "5-hour")
        #expect(HeadlineWindow.choice(forCodex: "5-hour", entry: entry, now: Self.now) == nil)
    }
}

/// Spec 046 FR-004, FR-006, FR-008: the section headers built the way the
/// dropdown builds them (`SubscriptionSection` and `CodexPlanSection` in
/// DropdownView.swift: the presentation and its header at the presentation
/// time, the countdown setting gated by the account's bar visibility) name
/// and style the same window as the bar entry `BarLayout` draws at that
/// time, with the countdown on and off.
@Suite struct DropdownHeaderAgreementTests {
    typealias F = RunOutMarkerBarLayoutTests
    typealias T = ThresholdLevelBarLayoutTests

    /// A presentation time ten minutes after the snapshot time, as while a
    /// countdown is visible.
    static let shownAt = F.now.addingTimeInterval(10 * 60)

    static func config(_ thresholds: [Int], countdown: Bool, direction: DisplayDirection = .used,
                       claude: HeadlineChoice? = nil, codex: HeadlineChoice? = nil) -> Configuration {
        var c = T.config(thresholds, claude: claude).settingHeadline(codex, accountId: "codex")
        c.showResetCountdown = countdown
        c.displayDirection = direction
        return c
    }

    static func snapshot(sub: SubscriptionEntry? = nil, codex: CodexLimitsEntry? = nil) -> UsageSnapshot {
        var s = UsageSnapshot(generatedAt: F.now, window: F.window, windowSource: .fallback)
        s.subscriptions["sub"] = sub
        s.codexLimits["codex"] = codex
        return s
    }

    /// The Claude header with the arguments of `SubscriptionSection`.
    static func claudeHeader(_ snapshot: UsageSnapshot, _ configuration: Configuration, now: Date) -> HeadlineHeader? {
        guard let account = configuration.account(id: "sub"), let settings = account.kind.subscription else { return nil }
        let headline = HeadlineWindow.claudePresentation(accountId: account.id, entry: snapshot.subscriptions[account.id],
                                                         choice: settings.headlineWindow, thresholds: settings.thresholds, now: now)
        return headline?.header(direction: configuration.displayDirection,
                                showResetCountdown: configuration.showsResetCountdown(for: account), now: now)
    }

    /// The Codex header with the arguments of `CodexPlanSection`.
    static func codexHeader(_ snapshot: UsageSnapshot, _ configuration: Configuration, now: Date) -> HeadlineHeader? {
        guard let account = configuration.account(id: "codex"), let settings = account.kind.codexSubscription else { return nil }
        let headline = snapshot.codexLimits[account.id].flatMap {
            HeadlineWindow.codexPresentation(accountId: account.id, entry: $0, choice: settings.headlineWindow,
                                             thresholds: settings.thresholds, now: now)
        }
        return headline?.header(direction: configuration.displayDirection,
                                showResetCountdown: configuration.showsResetCountdown(for: account), now: now)
    }

    static func bar(_ snapshot: UsageSnapshot, _ configuration: Configuration, now: Date, id: String) -> BarItem? {
        BarLayout.segments(snapshot: snapshot, configuration: configuration, now: now).first { $0.id == id }
    }

    /// Both surfaces show `tag` at `level`; the header shows `percent`, and
    /// the bar either the same percent or, with `countdown`, the countdown
    /// in its place (FR-006).
    static func expectAgreement(_ header: HeadlineHeader?, _ item: BarItem?, tag: String?, percent: String, level: BarLevel,
                                countdown: Bool, sourceLocation: SourceLocation = #_sourceLocation) {
        #expect(header != nil, sourceLocation: sourceLocation)
        #expect(item != nil, sourceLocation: sourceLocation)
        #expect(header?.tag == tag, sourceLocation: sourceLocation)
        #expect(item?.tag == tag, sourceLocation: sourceLocation)
        #expect(header?.level == level, sourceLocation: sourceLocation)
        #expect(item?.level == level, sourceLocation: sourceLocation)
        #expect(header?.value == percent, sourceLocation: sourceLocation)
        if countdown {
            #expect(item?.value.hasPrefix("↻") == true, sourceLocation: sourceLocation)
            #expect(item?.countdownResetsAt != nil, sourceLocation: sourceLocation)
        } else {
            #expect(item?.value == percent, sourceLocation: sourceLocation)
            #expect(item?.countdownResetsAt == nil, sourceLocation: sourceLocation)
        }
    }

    /// A real limit on the 5-hour window and on the default 7-day window, a
    /// threshold override and a calm account. The default window's tag
    /// shows only with its countdown (FR-004).
    @Test(arguments: [true, false])
    func claudeHeaderMatchesTheBar(countdown: Bool) {
        let config = Self.config([80, 90], countdown: countdown)
        let cases: [(SubscriptionEntry, String?, String, BarLevel, Bool)] = [
            (F.sub(seven: 40, five: 100), "5h", "100%", .critical, countdown),
            (F.sub(seven: 100, five: 40), countdown ? "7d" : nil, "100%", .critical, countdown),
            (F.sub(seven: 40, five: 85), "5h", "85%", .warning, false),
            (F.sub(seven: 40, five: 10), nil, "40%", .normal, false),
        ]
        for (sub, tag, percent, level, hasCountdown) in cases {
            let snapshot = Self.snapshot(sub: sub)
            Self.expectAgreement(Self.claudeHeader(snapshot, config, now: Self.shownAt),
                                 Self.bar(snapshot, config, now: Self.shownAt, id: "sub"),
                                 tag: tag, percent: percent, level: level, countdown: hasCountdown)
        }
        // A chosen window keeps its tag in both.
        let chosen = Self.config([80, 90], countdown: countdown, claude: .claude(.fiveHour))
        let snapshot = Self.snapshot(sub: F.sub(seven: 40, five: 30))
        Self.expectAgreement(Self.claudeHeader(snapshot, chosen, now: Self.shownAt),
                             Self.bar(snapshot, chosen, now: Self.shownAt, id: "sub"),
                             tag: "5h", percent: "30%", level: .normal, countdown: false)
    }

    /// The same for a Codex plan: a reached 5-hour window below 100%, a
    /// full default weekly window, a threshold override, a warning on the
    /// default window and a chosen window.
    @Test(arguments: [true, false])
    func codexHeaderMatchesTheBar(countdown: Bool) {
        let config = Self.config([80, 90], countdown: countdown)
        let cases: [(CodexLimitsEntry, String?, String, BarLevel, Bool)] = [
            (F.codex(five: 32, weekly: 60, fiveReached: true), "5h", "32%", .critical, countdown),
            (F.codex(five: 10, weekly: 100), countdown ? "wk" : nil, "100%", .critical, countdown),
            (F.codex(five: 85, weekly: 40), "5h", "85%", .warning, false),
            (F.codex(five: 10, weekly: 85), nil, "85%", .warning, false),
        ]
        for (entry, tag, percent, level, hasCountdown) in cases {
            let snapshot = Self.snapshot(codex: entry)
            Self.expectAgreement(Self.codexHeader(snapshot, config, now: Self.shownAt),
                                 Self.bar(snapshot, config, now: Self.shownAt, id: "codex"),
                                 tag: tag, percent: percent, level: level, countdown: hasCountdown)
        }
        let chosen = Self.config([80, 90], countdown: countdown, codex: .codexWindow("5-hour"))
        let snapshot = Self.snapshot(codex: F.codex(five: 30, weekly: 40))
        Self.expectAgreement(Self.codexHeader(snapshot, chosen, now: Self.shownAt),
                             Self.bar(snapshot, chosen, now: Self.shownAt, id: "codex"),
                             tag: "5h", percent: "30%", level: .normal, countdown: false)
    }

    /// Spec 030 FR-005 with spec 046 FR-004: a threshold level on the default window,
    /// a real limit without thresholds, and a chosen window that is kept or
    /// overridden give the header the tag and level of the bar entry.
    @Test func thresholdLevelsAndChosenWindowsMatchTheBar() {
        let claudeCases: [(SubscriptionEntry, [Int], HeadlineChoice?, String?, String, BarLevel, Bool)] = [
            (F.sub(seven: 91), [80, 90], nil, nil, "91%", .critical, false),
            (F.sub(seven: 85), [80, 90], nil, nil, "85%", .warning, false),
            (F.sub(seven: 100), [], nil, nil, "100%", .critical, true),
            // The full 7-day window overrides the chosen 5-hour window.
            (F.sub(seven: 100, five: 40), [80, 90], .claude(.fiveHour), "7d", "100%", .critical, true),
            (F.sub(seven: 30, five: 85), [80, 90], .claude(.fiveHour), "5h", "85%", .warning, false),
        ]
        for (sub, thresholds, choice, tag, percent, level, overLimit) in claudeCases {
            let config = Self.config(thresholds, countdown: false, claude: choice)
            let snapshot = Self.snapshot(sub: sub)
            let item = Self.bar(snapshot, config, now: Self.shownAt, id: "sub")
            Self.expectAgreement(Self.claudeHeader(snapshot, config, now: Self.shownAt), item,
                                 tag: tag, percent: percent, level: level, countdown: false)
            #expect(item?.overLimit == overLimit)
        }
        let codexCases: [(CodexLimitsEntry, [Int], HeadlineChoice?, String?, String, BarLevel, Bool)] = [
            (F.codex(five: 10, weekly: 60), [50, 55], nil, nil, "60%", .critical, false),
            // The weekly window at a warning overrides the calm chosen 5-hour window.
            (F.codex(five: 30, weekly: 85), [80, 90], .codexWindow("5-hour"), "wk", "85%", .warning, false),
        ]
        for (entry, thresholds, choice, tag, percent, level, overLimit) in codexCases {
            let config = Self.config(thresholds, countdown: false, codex: choice)
            let snapshot = Self.snapshot(codex: entry)
            let item = Self.bar(snapshot, config, now: Self.shownAt, id: "codex")
            Self.expectAgreement(Self.codexHeader(snapshot, config, now: Self.shownAt), item,
                                 tag: tag, percent: percent, level: level, countdown: false)
            #expect(item?.overLimit == overLimit)
        }
    }

    /// Spec 040 FR-009, FR-010: without a 7-day window the 5-hour window is
    /// the default, and a chosen window the values lack falls back to the
    /// default; both show without a tag.
    @Test func defaultWindowFallbacksMatchTheBar() {
        let fiveOnly = SubscriptionEntry(status: SubscriptionStatus(windows: [.fiveHour(58, resetsAt: F.now.addingTimeInterval(2.5 * 3600))],
                                                                    fetchedAt: F.now), state: .ok)
        let config = Self.config([80, 90], countdown: false)
        Self.expectAgreement(Self.claudeHeader(Self.snapshot(sub: fiveOnly), config, now: Self.shownAt),
                             Self.bar(Self.snapshot(sub: fiveOnly), config, now: Self.shownAt, id: "sub"),
                             tag: nil, percent: "58%", level: .normal, countdown: false)
        let noFive = SubscriptionEntry(status: SubscriptionStatus(windows: [.sevenDay(100, resetsAt: F.window.end)], fetchedAt: F.now),
                                       state: .ok)
        let chosen = Self.config([80, 90], countdown: false, claude: .claude(.fiveHour))
        Self.expectAgreement(Self.claudeHeader(Self.snapshot(sub: noFive), chosen, now: Self.shownAt),
                             Self.bar(Self.snapshot(sub: noFive), chosen, now: Self.shownAt, id: "sub"),
                             tag: nil, percent: "100%", level: .critical, countdown: false)
    }

    /// Spec 027 FR-008, spec 040 FR-009: no header before the first values,
    /// for an account that is not signed in, for an entry without a status
    /// and for a Claude status without a plan window; none for a Codex plan
    /// without an effective window.
    @Test func noValuesGiveNoHeader() {
        let config = Self.config([80, 90], countdown: true)
        let onlyModel = SubscriptionEntry(status: SubscriptionStatus(windows: [.model("Fable", 15, resetsAt: F.window.end)], fetchedAt: F.now),
                                          state: .ok)
        let subs: [SubscriptionEntry?] = [nil, F.sub(seven: 40, state: .notSignedIn),
                                          SubscriptionEntry(status: nil, state: .stale(lastGoodAt: nil, error: "x")), onlyModel]
        for sub in subs {
            #expect(Self.claudeHeader(Self.snapshot(sub: sub), config, now: Self.shownAt) == nil)
        }
        let plans: [CodexLimitsEntry?] = [nil, CodexLimitsEntry(observation: nil, state: .unavailable(reason: "offline"))]
        for codex in plans {
            #expect(Self.codexHeader(Self.snapshot(codex: codex), config, now: Self.shownAt) == nil)
        }
    }

    /// FR-008: a reset between the snapshot time and the presentation time
    /// ends the override in the header and the bar together, without a new
    /// snapshot.
    @Test(arguments: [true, false])
    func aResetAfterTheSnapshotEndsTheOverrideInBoth(countdown: Bool) {
        let afterReset = F.now.addingTimeInterval(3 * 3600)
        let config = Self.config([80, 90], countdown: countdown)
        let snapshot = Self.snapshot(sub: F.sub(seven: 40, five: 100), codex: F.codex(five: 100, weekly: 40, fiveReached: true))
        Self.expectAgreement(Self.claudeHeader(snapshot, config, now: afterReset), Self.bar(snapshot, config, now: afterReset, id: "sub"),
                             tag: nil, percent: "40%", level: .normal, countdown: false)
        Self.expectAgreement(Self.codexHeader(snapshot, config, now: afterReset), Self.bar(snapshot, config, now: afterReset, id: "codex"),
                             tag: nil, percent: "40%", level: .normal, countdown: false)
    }

    /// Spec 030 FR-009 with FR-006: in direction remaining the header shows
    /// what is left while the bar shows the countdown, under the same tag.
    @Test func remainingDirectionKeepsTheTagWithTheCountdown() {
        let config = Self.config([80, 90], countdown: true, direction: .remaining)
        let snapshot = Self.snapshot(sub: F.sub(seven: 100, five: 40), codex: F.codex(five: 32, weekly: 60, fiveReached: true))
        Self.expectAgreement(Self.claudeHeader(snapshot, config, now: Self.shownAt), Self.bar(snapshot, config, now: Self.shownAt, id: "sub"),
                             tag: "7d", percent: "0%", level: .critical, countdown: true)
        Self.expectAgreement(Self.codexHeader(snapshot, config, now: Self.shownAt),
                             Self.bar(snapshot, config, now: Self.shownAt, id: "codex"),
                             tag: "5h", percent: "68%", level: .critical, countdown: true)
    }

    /// An account hidden from the bar has no entry, and its header shows no
    /// countdown tag: the dropdown passes the countdown setting only for an
    /// account shown in the bar. Its level still comes from the shown window.
    @Test func hiddenAccountHeaderTakesNoCountdownTag() throws {
        var config = Self.config([80, 90], countdown: true)
        for index in config.accounts.indices {
            switch config.accounts[index].kind {
            case .subscription(var settings):
                settings.shownInBar = false
                config.accounts[index].kind = .subscription(settings)
            case .codexSubscription(var settings):
                settings.shownInBar = false
                config.accounts[index].kind = .codexSubscription(settings)
            case .tokenBased:
                break
            }
        }
        let snapshot = Self.snapshot(sub: F.sub(seven: 100, five: 40), codex: F.codex(five: 10, weekly: 100))
        #expect(Self.bar(snapshot, config, now: Self.shownAt, id: "sub") == nil)
        #expect(Self.bar(snapshot, config, now: Self.shownAt, id: "codex") == nil)
        let claude = try #require(Self.claudeHeader(snapshot, config, now: Self.shownAt))
        #expect(claude.tag == nil)
        #expect(claude.value == "100%")
        #expect(claude.level == .critical)
        let codex = try #require(Self.codexHeader(snapshot, config, now: Self.shownAt))
        #expect(codex.tag == nil)
        #expect(codex.value == "100%")
        #expect(codex.level == .critical)
    }
}

/// spec 040 FR-009 to FR-011: the headline of a Claude window list.
@Suite struct ClaudeHeadlineWindowListTests {
    static let now = ClaudeHeadlineWindowTests.now
    static let hour: TimeInterval = 3600
    static let reset = now.addingTimeInterval(2.5 * hour)
    static let weekReset = now.addingTimeInterval(3 * 24 * hour)

    static func daily(_ percent: Double = 40) -> ClaudeLimit {
        ClaudeLimit(identity: ClaudeWindow(rawValue: "limit:daily_all"), kind: "daily_all", group: "daily", length: nil, name: "daily",
                    modelName: nil, allowancePercentOfWeekly: nil, utilizationPercent: percent, resetsAt: weekReset)
    }

    static let furtherFable = ClaudeLimit(identity: ClaudeWindow(rawValue: "model:Fable:daily_scoped"), kind: "daily_scoped",
                                          group: "daily", length: nil, name: "Fable daily", modelName: "Fable",
                                          allowancePercentOfWeekly: nil, utilizationPercent: 22, resetsAt: weekReset)

    static func status(_ windows: [ClaudeLimit]) -> SubscriptionStatus {
        SubscriptionStatus(windows: windows, fetchedAt: now)
    }

    static func resolve(_ windows: [ClaudeLimit], _ choice: HeadlineChoice?) -> ResolvedHeadline {
        HeadlineWindow.claude(accountId: "acc-max", status: status(windows), choice: choice, now: now)
    }

    /// The percent the bar entry and the section header draw for `choice`,
    /// as `ClaudeHeadlineWindowTests.shownPercent`.
    static func shownPercent(_ windows: [ClaudeLimit], _ choice: HeadlineChoice?) -> Int? {
        ClaudeHeadlineWindowTests.shownPercent(status(windows), choice)
    }

    /// FR-009: the 7-day window, else the longest with a length, else the
    /// first plan window; none without plan windows.
    @Test func defaultWindow() {
        let seven = Self.resolve([.fiveHour(58, resetsAt: Self.reset), .sevenDay(11, resetsAt: Self.weekReset), Self.daily()], nil)
        #expect(seven.claudeWindow == .sevenDay)
        #expect(seven.isDefault)
        let noSeven: [ClaudeLimit] = [.fiveHour(58, resetsAt: Self.reset), Self.daily(), .model("Fable", 15, resetsAt: Self.weekReset)]
        let five = Self.resolve(noSeven, nil)
        #expect(five.claudeWindow == .fiveHour)
        #expect(five.isDefault)
        #expect(five.tag == nil)
        #expect(Self.shownPercent(noSeven, nil) == 58)
        #expect(five.rowName == "5-hour")
        let noLength: [ClaudeLimit] = [Self.daily(), .model("Fable", 15, resetsAt: Self.weekReset)]
        let daily = Self.resolve(noLength, nil)
        #expect(daily.claudeWindow == Self.daily().identity)
        #expect(daily.isDefault)
        #expect(daily.tag == nil)
        #expect(Self.shownPercent(noLength, nil) == 40)
        let onlyModel: [ClaudeLimit] = [.model("Fable", 15, resetsAt: Self.weekReset)]
        let none = Self.resolve(onlyModel, nil)
        #expect(none.claudeWindow == .sevenDay)
        #expect(ClaudeHeadlineWindowTests.presentation(Self.status(onlyModel), nil) == nil)
        #expect(none.tag == nil)
        #expect(none.pace == nil)
    }

    /// FR-010: a chosen window applies only while present; otherwise the
    /// default does, the choice is only read.
    @Test func chosenWindowAppliesOnlyWhilePresent() {
        let windows: [ClaudeLimit] = [.sevenDay(11, resetsAt: Self.weekReset), .model("Fable", 15, resetsAt: Self.weekReset)]
        for choice in [HeadlineChoice.claude(.fiveHour), .claude(Self.daily().identity), .claude(.model("Opus"))] {
            let headline = Self.resolve(windows, choice)
            #expect(headline.claudeWindow == .sevenDay)
            #expect(headline.isDefault)
            #expect(headline.tag == nil)
            #expect(Self.shownPercent(windows, choice) == 11)
        }
        let back = Self.resolve([.fiveHour(58, resetsAt: Self.reset)] + windows, .claude(.fiveHour))
        #expect(back.claudeWindow == .fiveHour)
        #expect(!back.isDefault)
        #expect(back.tag == "5h")
        #expect(Self.shownPercent([.fiveHour(58, resetsAt: Self.reset)] + windows, .claude(.fiveHour)) == 58)
        #expect(back.pace != nil)
    }

    /// US2 scenario 4: an unknown-group window as the headline: its name as
    /// the tag, no pace.
    @Test func unknownGroupWindowAsHeadline() {
        let windows: [ClaudeLimit] = [.sevenDay(11, resetsAt: Self.weekReset), Self.daily()]
        let headline = Self.resolve(windows, .claude(Self.daily().identity))
        #expect(headline.tag == "daily")
        #expect(Self.shownPercent(windows, .claude(Self.daily().identity)) == 40)
        #expect(headline.pace == nil)
        #expect(headline.rowName == "daily")
        #expect(headline.accessibilityName == "daily window")
        #expect(headline.burnKey == .claude("acc-max", Self.daily().identity))
    }

    /// FR-011: tags and accessibility names.
    @Test func tagsAndAccessibilityNames() {
        var longName = Self.daily()
        longName.name = "rolling fortnight"
        #expect(HeadlineWindow.tag(claude: longName) == "rolling…")
        #expect(HeadlineWindow.tag(claude: Self.furtherFable) == "Fable d…")
        let further = Self.resolve([.sevenDay(11, resetsAt: Self.weekReset), .model("Fable", 15, resetsAt: Self.weekReset), Self.furtherFable],
                                   .claude(Self.furtherFable.identity))
        #expect(further.accessibilityName == "Fable daily limit")
        #expect(further.rowName == "Fable daily")
        let model = Self.resolve([.sevenDay(11, resetsAt: Self.weekReset), .model("Fable", 15, resetsAt: Self.weekReset)],
                                 .claude(.model("Fable")))
        #expect(model.accessibilityName == "Fable weekly limit")
        let five = Self.resolve([.fiveHour(58, resetsAt: Self.reset), .sevenDay(11, resetsAt: Self.weekReset)], .claude(.fiveHour))
        #expect(five.accessibilityName == "5-hour window")
        // A model's first limit is named as one also when its name has a colon.
        let colon = Self.resolve([.sevenDay(11, resetsAt: Self.weekReset), .model("Opus: Max", 15, resetsAt: Self.weekReset)],
                                 .claude(.model("Opus: Max")))
        #expect(colon.accessibilityName == "Opus: Max weekly limit")
    }

    /// The model limit row's name tooltip (spec 025 FR-019a, spec 040
    /// FR-006): the weekly limit with its allowance for a model's first
    /// limit, "<name> limit" for a further one, nil for a plan window.
    @Test func modelLimitNameHelp() {
        #expect(ClaudeLimit.model("Fable", 15, resetsAt: Self.weekReset, allowance: 50).nameHelp
            == "Fable weekly limit, 50% of the 7-day limit")
        #expect(ClaudeLimit.model("Fable", 15, resetsAt: Self.weekReset).nameHelp == "Fable weekly limit")
        #expect(ClaudeLimit.model("Opus: Max", 15, resetsAt: Self.weekReset).nameHelp == "Opus: Max weekly limit")
        #expect(Self.furtherFable.nameHelp == "Fable daily limit")
        #expect(ClaudeLimit.sevenDay(11, resetsAt: Self.weekReset).nameHelp == nil)
        #expect(ClaudeLimit.model("Fable", 15, resetsAt: Self.weekReset).isPrimaryModelLimit)
        #expect(!Self.furtherFable.isPrimaryModelLimit)
        #expect(!ClaudeLimit.sevenDay(11, resetsAt: Self.weekReset).isPrimaryModelLimit)
    }

    /// What a click stores: nil for the default row, the identity otherwise.
    @Test func choiceForClaudeRows() {
        let noSeven = Self.status([.fiveHour(58, resetsAt: Self.reset), Self.daily()])
        #expect(HeadlineWindow.choice(forClaude: .fiveHour, status: noSeven) == nil)
        #expect(HeadlineWindow.choice(forClaude: Self.daily().identity, status: noSeven) == .claude(Self.daily().identity))
        let full = Self.status([.fiveHour(58, resetsAt: Self.reset), .sevenDay(11, resetsAt: Self.weekReset)])
        #expect(HeadlineWindow.choice(forClaude: .fiveHour, status: full) == .claude(.fiveHour))
        #expect(HeadlineWindow.choice(forClaude: .sevenDay, status: full) == nil)
    }
}

/// Spec 046 FR-001 to FR-005: a presentation distinguishes the saved
/// preference from the currently shown window.
@Suite struct SubscriptionHeadlineTests {
    typealias F = ClaudeHeadlineWindowTests

    @Test func comparesUnroundedUsageAndKeepsThePreference() throws {
        let entry = SubscriptionEntry(status: F.status(five: 84.9, seven: 84.6), state: .ok)
        let result = try #require(HeadlineWindow.claudePresentation(accountId: "a", entry: entry, choice: nil,
                                                                    thresholds: [80, 90], now: F.now))
        #expect(result.preferred.claudeWindow == .sevenDay)
        #expect(result.shown.claudeWindow == .fiveHour)
        #expect(result.isOverride)
        #expect(result.header(direction: .remaining).tag == "5h")
        #expect(result.header(direction: .remaining).value == "15%")
        #expect(result.overrideNote == "Showing 5-hour due to usage")
    }

    /// Spec 046 FR-005: the presentation's preferred row is the `codex`
    /// headline for every choice; an unknown name falls back to the default.
    @Test(arguments: [nil, .codexWindow("5-hour"), .codexWindow("weekly"), .codexWindow("daily")] as [HeadlineChoice?])
    func codexPresentationPrefersTheCodexHeadline(choice: HeadlineChoice?) throws {
        let codex = CodexHeadlineWindowTests.self
        let headline = codex.resolve(codex.plus, choice)
        let result = try #require(HeadlineWindow.codexPresentation(accountId: "acc-codex", entry: codex.plus, choice: choice,
                                                                   thresholds: [], now: codex.now))
        #expect(result.preferred == headline)
        #expect(result.shown == headline)
        #expect(!result.isOverride)
    }

    @Test func duplicateCodexNamesUseTheExistingProviderDeduplication() throws {
        let windows = [
            CodexLimitWindow(lengthMinutes: 300, usedPercent: 55, resetsAt: F.now.addingTimeInterval(F.hour)),
            CodexLimitWindow(lengthMinutes: 300, usedPercent: 99, resetsAt: F.now.addingTimeInterval(F.hour)),
            CodexLimitWindow(lengthMinutes: 10080, usedPercent: 65, resetsAt: nil)
        ]
        let observation = CodexLimitObservation(planType: "plus", observedAt: F.now, origin: .live, windows: windows)
        let entry = CodexLimitsEntry(observation: observation, state: .live)
        let result = try #require(HeadlineWindow.codexPresentation(accountId: "a", entry: entry, choice: .codexWindow("5-hour"),
                                                                   thresholds: [], now: F.now))
        #expect(result.shown.codexName == "5-hour")
        #expect(result.percent == 55)
        #expect(result.shownCodexIndex == 0)
        #expect(!result.isOverride)
    }

    /// Spec 046 FR-002 for Claude: the full 5-hour window is a real limit,
    /// critical and over limit, and overrides the preferred 7-day window. A
    /// Claude real limit is 100% utilization, which also wins the percent
    /// tie-break, so the precedence of a real limit over a threshold-critical
    /// window is discriminated by realLimitOutranksCriticalThresholdForCodex.
    @Test func realLimitOutranksCriticalThresholdForClaude() throws {
        let fable = ClaudeLimit.model("Fable", 95, resetsAt: F.now.addingTimeInterval(3 * 24 * F.hour))
        let entry = SubscriptionEntry(status: F.status(five: 100, seven: 40, models: [fable]), state: .ok)
        let result = try #require(HeadlineWindow.claudePresentation(accountId: "a", entry: entry, choice: nil,
                                                                    thresholds: [80, 90], now: F.now))
        #expect(result.preferred.claudeWindow == .sevenDay)
        #expect(result.shown.claudeWindow == .fiveHour)
        #expect(result.shown.tag == "5h")
        #expect(result.percent == 100)
        #expect(result.level.level == .critical)
        #expect(result.level.overLimit == true)
        #expect(result.isOverride)
    }

    /// Spec 046 FR-002: the reached 5-hour window at 32% wins over a weekly
    /// window at 95%, critical only through the thresholds 80 and 90.
    @Test func realLimitOutranksCriticalThresholdForCodex() throws {
        let windows = [
            CodexLimitWindow(lengthMinutes: 300, usedPercent: 32, resetsAt: F.now.addingTimeInterval(F.hour), limitReached: true),
            CodexLimitWindow(lengthMinutes: 10080, usedPercent: 95, resetsAt: F.now.addingTimeInterval(3 * 24 * F.hour))
        ]
        let entry = CodexLimitsEntry(observation: CodexLimitObservation(planType: "plus", observedAt: F.now, origin: .live,
                                                                        windows: windows), state: .live)
        let result = try #require(HeadlineWindow.codexPresentation(accountId: "a", entry: entry, choice: nil,
                                                                   thresholds: [80, 90], now: F.now))
        #expect(result.preferred.codexName == "weekly")
        #expect(result.shown.codexName == "5-hour")
        #expect(result.shown.tag == "5h")
        #expect(result.percent == 32)
        #expect(result.level.level == .critical)
        #expect(result.level.overLimit == true)
        #expect(result.shownCodexIndex == 0)
        #expect(result.isOverride)
    }

    /// Spec 046 FR-001, FR-002: a model limit counts as a candidate, so a
    /// Fable limit at 95%, critical only through the thresholds 80 and 90,
    /// overrides the calm 5-hour plan window.
    @Test func thresholdCriticalModelLimitOutranksCalmPlanWindows() throws {
        let fable = ClaudeLimit.model("Fable", 95, resetsAt: F.now.addingTimeInterval(3 * 24 * F.hour))
        let entry = SubscriptionEntry(status: F.status(five: 30, seven: nil, models: [fable]), state: .ok)
        let result = try #require(HeadlineWindow.claudePresentation(accountId: "a", entry: entry, choice: nil,
                                                                    thresholds: [80, 90], now: F.now))
        #expect(result.preferred.claudeWindow == .fiveHour)
        #expect(result.shown.claudeWindow == .model("Fable"))
        #expect(result.shown.tag == "Fable")
        #expect(result.percent == 95)
        #expect(result.level.level == .critical)
        #expect(result.level.overLimit == false)
        #expect(result.isOverride)
    }

    /// Spec 046 FR-003: two reached windows at the same percent tie on level
    /// and usage, so the latest reset wins: the 5-hour window resetting in
    /// 2h 30m is shown over the weekly window resetting in 2h.
    @Test func realLimitsAtEqualPercentPreferTheLatestReset() throws {
        let windows = [
            CodexLimitWindow(lengthMinutes: 300, usedPercent: 100, resetsAt: F.now.addingTimeInterval(2.5 * F.hour), limitReached: true),
            CodexLimitWindow(lengthMinutes: 10080, usedPercent: 100, resetsAt: F.now.addingTimeInterval(2 * F.hour), limitReached: true)
        ]
        let entry = CodexLimitsEntry(observation: CodexLimitObservation(planType: "plus", observedAt: F.now, origin: .live,
                                                                        windows: windows), state: .live)
        let result = try #require(HeadlineWindow.codexPresentation(accountId: "a", entry: entry, choice: nil,
                                                                   thresholds: [80, 90], now: F.now))
        #expect(result.preferred.codexName == "weekly")
        #expect(result.shown.codexName == "5-hour")
        #expect(result.percent == 100)
        #expect(result.level.level == .critical)
        #expect(result.level.overLimit == true)
        #expect(result.shownCodexIndex == 0)
        #expect(result.isOverride)
    }
}
