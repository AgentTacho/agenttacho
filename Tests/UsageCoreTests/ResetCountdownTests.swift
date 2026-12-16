import Foundation
import Testing
@testable import UsageCore

/// Spec 046 FR-006 to FR-009: formatting and expiration use a supplied
/// clock and the same subscription snapshot throughout.
@Suite struct ResetCountdownTests {
    typealias F = RunOutMarkerBarLayoutTests
    static let now = F.now
    static let deadline = now.addingTimeInterval(2 * 3600 + 14 * 60)

    @Test(arguments: [
        (TimeInterval(1), "↻1m", "resets in 1 minute"),
        (TimeInterval(47 * 60 - 1), "↻47m", "resets in 47 minutes"),
        (TimeInterval(60 * 60), "↻1h", "resets in 1 hour"),
        (TimeInterval(2 * 3600 + 14 * 60), "↻2h 14m", "resets in 2 hours 14 minutes"),
        (TimeInterval(3 * 86400), "↻3d", "resets in 3 days"),
        (TimeInterval(3 * 86400 + 4 * 3600), "↻3d 4h", "resets in 3 days 4 hours")
    ])
    func formatsDuration(seconds: TimeInterval, text: String, spoken: String) throws {
        let reset = Self.now.addingTimeInterval(seconds)
        let countdown = try #require(ResetCountdown(resetsAt: reset, now: Self.now))
        #expect(countdown.text == text)
        #expect(countdown.accessibilityText == spoken)
        #expect(ResetCountdown(resetsAt: reset, now: reset) == nil)
    }

    private static func snapshot(five: Double, seven: Double = 40, stale: Bool = false,
                                 fiveResetsAt: Date = deadline) -> UsageSnapshot {
        var snapshot = UsageSnapshot(generatedAt: now, window: F.window, windowSource: .fallback)
        let status = SubscriptionStatus(windows: [.fiveHour(five, resetsAt: fiveResetsAt), .sevenDay(seven, resetsAt: F.window.end)],
                                        fetchedAt: now)
        snapshot.subscriptions["sub"] = SubscriptionEntry(status: status, state: stale ? .stale(lastGoodAt: now, error: "offline") : .ok)
        return snapshot
    }

    @Test func staleCountdownReturnsToPercentAtTheExactReset() throws {
        let snapshot = Self.snapshot(five: 100, stale: true)
        var config = F.config()
        config.showResetCountdown = true
        let now = Self.now
        let item = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: now).first)
        #expect(item.tag == "5h")
        #expect(item.overLimit)
        #expect(BarLayout.nextCountdownUpdate(items: [item], now: now) == now.addingTimeInterval(60))
        let presentation = try #require(BarPresentation.entries([item], settings: .default).first)
        #expect(presentation.valueText == "~↻2h 14m")
        #expect(presentation.accessibilityText == "Max 5-hour window, over limit, stale, resets in 2 hours 14 minutes")
        let reset = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.deadline).first)
        #expect(reset.value == "40%")
        #expect(reset.tag == nil)
        #expect(reset.level == .normal)
        #expect(BarLayout.nextCountdownUpdate(items: [reset], now: Self.deadline) == nil)
    }

    /// Spec 046 FR-007: a live countdown at a real limit names the window
    /// in full, says "over limit" and reads the wait in words.
    @Test func liveCountdownAnnouncesTheWindowTheLimitAndTheWait() throws {
        let snapshot = Self.snapshot(five: 100)
        var config = F.config()
        config.showResetCountdown = true
        let item = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now).first)
        #expect(!item.stale)
        let presentation = try #require(BarPresentation.entries([item], settings: .default).first)
        #expect(presentation.valueText == "↻2h 14m")
        #expect(presentation.accessibilityText == "Max 5-hour window, over limit, resets in 2 hours 14 minutes")
    }

    /// Spec 046 FR-007, spec 030 FR-004: the countdown's spoken level comes
    /// from the entry's level and real limit, not from the countdown itself.
    @Test(arguments: [
        (BarLevel.critical, true, "Max 5-hour window, over limit, resets in 2 hours 14 minutes"),
        (BarLevel.critical, false, "Max 5-hour window, critical, resets in 2 hours 14 minutes"),
        (BarLevel.warning, false, "Max 5-hour window, warning, resets in 2 hours 14 minutes"),
        (BarLevel.normal, false, "Max 5-hour window, resets in 2 hours 14 minutes")
    ])
    func countdownSpeaksTheEntrysLevel(level: BarLevel, overLimit: Bool, spoken: String) throws {
        let item = BarItem(id: "sub", icon: "", name: "Max", value: "↻2h 14m", level: level, stale: false,
                           overLimit: overLimit, tag: "5h", windowName: "5-hour window",
                           accessibilityValue: "resets in 2 hours 14 minutes", countdownResetsAt: Self.deadline)
        let presentation = try #require(BarPresentation.entries([item], settings: .default).first)
        #expect(presentation.accessibilityText == spoken)
    }

    /// Spec 046 FR-008: one shared tick at the earliest minute change of
    /// any countdown. `early` drops from 2m to 1m first, then `late` from
    /// 5m to 4m, then `early` reaches its exact reset.
    @Test func sharesOneTickAtTheEarliestMinuteChangeAndTheExactReset() {
        let now = Self.now
        let early = now.addingTimeInterval(90)
        let late = now.addingTimeInterval(300)
        let items = [early, late].enumerated().map { index, reset in
            BarItem(id: "\(index)", icon: "", name: "", value: "", level: .critical, stale: false, overLimit: true,
                    countdownResetsAt: reset)
        }
        #expect(BarLayout.nextCountdownUpdate(items: items, now: now) == now.addingTimeInterval(30))
        #expect(BarLayout.nextCountdownUpdate(items: items, now: now.addingTimeInterval(30)) == now.addingTimeInterval(60))
        #expect(BarLayout.nextCountdownUpdate(items: items, now: now.addingTimeInterval(60)) == early)
    }

    /// Spec 046 FR-007, FR-008: the tick falls on the countdown's own minute
    /// boundary, when the rounded-up minute count drops, and on the reset in
    /// the final minute. Above a day the text shows whole hours, but the
    /// minute tick still applies.
    @Test(arguments: [
        (TimeInterval(61), TimeInterval(1)),
        (TimeInterval(60), TimeInterval(60)),
        (TimeInterval(30), TimeInterval(30)),
        (TimeInterval(2 * 3600 + 14 * 60), TimeInterval(60)),
        (TimeInterval(3 * 86400 + 4 * 3600 + 30), TimeInterval(30))
    ])
    func ticksOnTheCountdownsMinuteBoundary(left: TimeInterval, tick: TimeInterval) {
        let reset = Self.now.addingTimeInterval(left)
        let item = BarItem(id: "a", icon: "", name: "", value: "", level: .critical, stale: false, overLimit: true,
                           countdownResetsAt: reset)
        #expect(BarLayout.nextCountdownUpdate(items: [item], now: Self.now) == Self.now.addingTimeInterval(tick))
    }

    /// Spec 046 FR-008: the tick is always after `now` and at most a minute
    /// later, also for a finite but absurdly far reset, such as an
    /// `Int64.max` epoch an upstream source can send. There a `Date` cannot
    /// hold the minute boundary exactly, and a tick at or before `now`
    /// would re-arm the countdown without a pause.
    @Test func farResetStillTicksAfterNowWithinAMinute() {
        let reset = Date(timeIntervalSince1970: Double(Int64.max))
        let item = BarItem(id: "a", icon: "", name: "", value: "", level: .critical, stale: false, overLimit: true,
                           countdownResetsAt: reset)
        for step in 0..<515 {
            let now = Self.now.addingTimeInterval(Double(step * 7))
            let tick = ResetCountdown.nextTick(resetsAt: reset, now: now)
            #expect(tick.map { $0 > now && $0 <= now.addingTimeInterval(60) } == true, "now + \(step * 7) s")
            #expect(BarLayout.nextCountdownUpdate(items: [item], now: now) == tick)
        }
    }

    /// Spec 046 FR-007, FR-008: with 61 seconds left the bar shows `2m` and
    /// redraws one second later as `1m`, not a minute later, then at the
    /// reset, without new usage data.
    @Test func finalMinuteShowsOneMinuteFromItsStart() throws {
        let reset = Self.now.addingTimeInterval(61)
        let snapshot = Self.snapshot(five: 100, fiveResetsAt: reset)
        var config = F.config()
        config.showResetCountdown = true
        let first = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now).first)
        #expect(first.value == "↻2m")
        let tick = try #require(BarLayout.nextCountdownUpdate(items: [first], now: Self.now))
        #expect(tick == Self.now.addingTimeInterval(1))
        let last = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: tick).first)
        #expect(last.value == "↻1m")
        #expect(BarLayout.nextCountdownUpdate(items: [last], now: tick) == reset)
    }

    /// Spec 046 FR-008: each redraw presents at the wall clock, never ahead
    /// of it, and counts the next tick from there. The bar shows `1m` with
    /// the tick at the reset; the clock then goes back five minutes. The
    /// redraw after the wake or the clock change shows the five minutes
    /// left by the wall clock and ticks a minute later, not at the old
    /// deadline. A clock moved past the reset shows the percent at once.
    @Test func clockSetBackShowsTheTimeLeftByTheWallClock() throws {
        let reset = Self.now.addingTimeInterval(30)
        let snapshot = Self.snapshot(five: 100, fiveResetsAt: reset)
        var config = F.config()
        config.showResetCountdown = true
        let item = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now).first)
        #expect(item.value == "↻1m")
        #expect(BarLayout.nextCountdownUpdate(items: [item], now: Self.now) == reset)

        // The sleep ended after 30 seconds, but the clock went back 5 minutes.
        let woke = reset.addingTimeInterval(-300)
        let setBack = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: woke).first)
        #expect(setBack.value == "↻5m")
        #expect(setBack.overLimit)
        #expect(BarLayout.nextCountdownUpdate(items: [setBack], now: woke) == woke.addingTimeInterval(60))

        // The clock went forward past the reset instead.
        let late = reset.addingTimeInterval(120)
        let passed = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: late).first)
        #expect(passed.value == "40%")
        #expect(passed.tag == nil)
        #expect(BarLayout.nextCountdownUpdate(items: [passed], now: late) == nil)
    }

    /// Spec 046 FR-008: a countdown task that starts late, such as the
    /// Settings preview after its draft turns the countdown on 50 seconds
    /// after the last redraw, sleeps only the time left to the tick by the
    /// wall clock, and redraws at once when the tick has passed.
    @Test func lateTaskSleepsOnlyUntilTheTickByTheWallClock() {
        let tick = Self.now.addingTimeInterval(60)
        #expect(BarLayout.countdownDelay(until: tick, now: Self.now) == 60)
        #expect(BarLayout.countdownDelay(until: tick, now: Self.now.addingTimeInterval(50)) == 10)
        #expect(BarLayout.countdownDelay(until: tick, now: Self.now.addingTimeInterval(75)) == 0)
    }

    @Test func realLimitWithLatestResetWinsEvenWhenCountdownIsOff() throws {
        let snapshot = Self.snapshot(five: 104, seven: 100)
        var config = F.config()
        config.showResetCountdown = true
        let on = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now).first)
        #expect(on.tag == "7d")
        #expect(on.value.hasPrefix("↻"))
        config.showResetCountdown = false
        let off = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now).first)
        #expect(off.tag == nil)
        #expect(off.value == "100%")
        #expect(off.overLimit)
        #expect(BarLayout.nextCountdownUpdate(items: [off], now: Self.now) == nil)
    }

    @Test func aKnownResetBeatsAnUnknownResetUntilItsDeadline() throws {
        let now = Self.now
        let reset = now.addingTimeInterval(30)
        let status = SubscriptionStatus(windows: [.fiveHour(110, resetsAt: nil), .sevenDay(100, resetsAt: reset)],
                                        fetchedAt: now)
        let entry = SubscriptionEntry(status: status, state: .ok)
        var snapshot = UsageSnapshot(generatedAt: now, window: F.window, windowSource: .fallback)
        snapshot.subscriptions["sub"] = entry
        var config = F.config()
        config.showResetCountdown = true
        let shown = try #require(HeadlineWindow.claudePresentation(accountId: "sub", entry: entry, choice: nil,
                                                                    thresholds: [], now: now))
        let before = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: now).first)
        #expect(before.tag == "7d")
        #expect(before.value == "↻1m")
        let header = shown.header(direction: .used, showResetCountdown: true, now: now)
        #expect(header?.tag == before.tag)
        #expect(header?.value == "100%")
        #expect(BarLayout.nextCountdownUpdate(items: [before], now: now) == reset)

        let after = try #require(BarLayout.segments(snapshot: snapshot, configuration: config, now: reset).first)
        #expect(after.tag == "5h")
        #expect(after.value == "110%")
        #expect(after.overLimit)
        #expect(after.countdownResetsAt == nil)
    }

    @Test func roundedPercentIsNotARealLimitButCodexReachedFlagIs() throws {
        var snapshot = Self.snapshot(five: 99.5)
        snapshot.codexLimits["codex"] = F.codex(five: 40, weekly: 60, fiveReached: true)
        var config = F.config()
        config.showResetCountdown = true
        let items = BarLayout.segments(snapshot: snapshot, configuration: config, now: Self.now)
        let claude = try #require(items.first { $0.id == "sub" })
        let codex = try #require(items.first { $0.id == "codex" })
        #expect(claude.value == "100%")
        #expect(!claude.overLimit)
        #expect(claude.countdownResetsAt == nil)
        #expect(codex.value == "↻2h 30m")
        #expect(codex.overLimit)
    }
}
