import Foundation

/// Text and deadline for a visible subscription countdown (spec 046 FR-006 to FR-008).
struct ResetCountdown: Equatable, Sendable {
    let text: String
    let accessibilityText: String
    let resetsAt: Date

    init?(resetsAt: Date, now: Date) {
        guard let minutes = Self.roundedMinutes(until: resetsAt, now: now) else { return nil }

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
    /// rounded-up minute count (FR-007) drops. With 61 seconds left that is
    /// one second later, when `2m` becomes `1m`; in the final minute it is
    /// the reset itself. The tick stays on the countdown's own minute
    /// boundaries above a day too, where the text shows whole hours. Nil
    /// once the reset has passed. The tick is always after `now` and at
    /// most a minute later: for a finite but absurdly far reset a `Date`
    /// cannot hold the boundary exactly, so a boundary that rounds to
    /// `now` or before falls back to the reset or a minute from now,
    /// whichever comes first, and the countdown never re-arms without a
    /// pause.
    static func nextTick(resetsAt: Date, now: Date) -> Date? {
        guard let minutes = roundedMinutes(until: resetsAt, now: now) else { return nil }
        let latest = now.addingTimeInterval(60)
        let boundary = resetsAt.addingTimeInterval(-Double(minutes - 1) * 60)
        return boundary > now ? min(boundary, latest) : min(resetsAt, latest)
    }

    /// The wait rounded up to whole minutes (FR-007); nil unless positive.
    private static func roundedMinutes(until resetsAt: Date, now: Date) -> Int? {
        let seconds = resetsAt.timeIntervalSince(now)
        guard seconds > 0 else { return nil }
        return Int(exactly: ceil(seconds / 60))
    }
}
