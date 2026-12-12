import Foundation

/// Text and deadline for a visible subscription countdown (spec 046 FR-006 to FR-008).
struct ResetCountdown: Equatable, Sendable {
    let text: String
    let accessibilityText: String
    let resetsAt: Date

    init?(resetsAt: Date, now: Date) {
        let seconds = resetsAt.timeIntervalSince(now)
        guard seconds > 0, let minutes = Int(exactly: ceil(seconds / 60)) else { return nil }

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
}
