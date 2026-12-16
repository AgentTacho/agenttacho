import Foundation

/// Text and deadline for a visible subscription countdown (spec 046 FR-006 to FR-008).
struct ResetCountdown: Equatable, Sendable {
    let text: String
    let accessibilityText: String
    let resetsAt: Date

    init?(resetsAt: Date, now: Date) {
        guard let minutes = Self.roundedMinutes(until: resetsAt, now: now) else { return nil }
        // Align with TimeText.relative: same totalMinutes, same visible units,
        // so the menu bar countdown and the dropdown "resets in" always show
        // the same number for the same reset time (spec 025 FR-017).
        if minutes < 1 {
            text = "↻<1m"
            accessibilityText = "resets in less than a minute"
            self.resetsAt = resetsAt
            return
        }
        let units: [(count: Int, symbol: String, name: String)]
        if minutes >= 24 * 60 {
            units = [(minutes / (24 * 60), "d", "day"), (minutes / 60 % 24, "h", "hour")]
        } else {
            units = [(minutes / 60, "h", "hour"), (minutes % 60, "m", "minute")]
        }
        let visible = units.filter { $0.count > 0 }
        text = "↻" + visible.map { "\($0.count)\($0.symbol)" }.joined(separator: " ")
        accessibilityText = "resets in " + visible.map {
            "\($0.count) \($0.name)\($0.count == 1 ? "" : "s")"
        }.joined(separator: " ")
        self.resetsAt = resetsAt
    }

    /// Spec 046 FR-008: the countdown's next minute tick, the instant its
    /// displayed time drops. With 61 seconds left that is one second later
    /// when `2m` would become `1m` under the old ceil logic, but now with
    /// floor alignment the display stays `1m` and the tick is the reset
    /// itself. In the final minute it is the reset. The tick stays on the
    /// countdown's own minute boundaries above a day too, where the text
    /// shows whole hours. Nil once the reset has passed. The tick is always
    /// after `now` and at most a minute later: for a finite but absurdly
    /// far reset a `Date` cannot hold the boundary exactly, so a boundary
    /// that rounds to `now` or before falls back to the reset or a minute
    /// from now, whichever comes first, and the countdown never re-arms
    /// without a pause.
    static func nextTick(resetsAt: Date, now: Date) -> Date? {
        guard let minutes = roundedMinutes(until: resetsAt, now: now) else {
            // Passed reset: no tick.
            return nil
        }
        if minutes < 1 {
            // "<1m" until the reset.
            return min(resetsAt, now.addingTimeInterval(60))
        }
        let seconds = resetsAt.timeIntervalSince(now)
        let remainder = seconds.truncatingRemainder(dividingBy: 60)
        let latest = now.addingTimeInterval(60)
        // Floor display changes at the minute boundary. When seconds is an
        // exact multiple of 60 the current minute is still shown but the
        // next change is immediate (epsilon), since the lower bound is the
        // end of the current interval. Otherwise it is the remainder.
        let wait: TimeInterval = remainder == 0 ? 0.001 : remainder
        let tick = now.addingTimeInterval(wait)
        return tick > now ? min(tick, min(resetsAt, latest)) : min(resetsAt, latest)
    }

    /// The wait rounded down to whole minutes, aligned with
    /// `TimeText.relative` (spec 025 FR-017): `floor(seconds/60)`, so the
    /// menu bar countdown and the dropdown "resets in" always show the same
    /// number for the same reset time. Nil only when the reset has passed;
    /// 0 is kept as "<1m" by the caller, never "0m".
    private static func roundedMinutes(until resetsAt: Date, now: Date) -> Int? {
        let seconds = resetsAt.timeIntervalSince(now)
        guard seconds > 0, seconds.isFinite else { return nil }
        let totalMinutes = Int(min(seconds / 60, Double(Int32.max)).rounded(.down))
        guard totalMinutes >= 1 else { return 0 }
        return totalMinutes
    }
}
