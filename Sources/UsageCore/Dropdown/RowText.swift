import Foundation

/// The texts of a window row or a budget's amount line besides its bar
/// (spec 025 FR-006, FR-008, FR-019): the reset text with its tooltip and
/// the row's one accessibility label. Both come from the same choice of
/// reset text, so what the row shows and what VoiceOver reads cannot
/// disagree; the view only renders them (constitution II).
public struct RowText: Equatable, Sendable {
    /// "resets in 2h 26m" or "resets 17:20" in the section's time format,
    /// "not started" for a window without a reset time, nil for a window
    /// that reset since the observation (spec 010 FR-016) or is unavailable.
    public let reset: String?
    /// The other time form of `reset` (FR-019); nil without a reset time.
    public let resetTooltip: String?
    /// The window or budget, the percent (for a budget the amount and
    /// budget), the reset text and the pace summary, also when no note
    /// shows (FR-006).
    public let accessibilityLabel: String

    init(reset: String?, resetTooltip: String?, accessibilityLabel: String) {
        self.reset = reset
        self.resetTooltip = resetTooltip
        self.accessibilityLabel = accessibilityLabel
    }

    /// A limit window row. `percent` is the rounded percent, nil for an
    /// unavailable window. `resetsAt` is the reset time at the snapshot time;
    /// `observedWithReset` tells a window that reset since the observation
    /// (no reset text) from one observed without a reset time ("not
    /// started", FR-008). A reached Codex limit adds "Limit reached" (FR-007).
    /// The label ends with the row's menu bar state from `isHeadline`,
    /// `isShownDuringOverride` and `isInMenuBar`, which is false for an
    /// account hidden from the menu bar: see `menuBarState` (spec 027
    /// FR-003, spec 046 FR-005). The percent reads in `direction`: "30%
    /// left" or "4% over the limit" in direction remaining (spec 030
    /// FR-009, FR-012).
    public static func window(name: String, percent: Int?, direction: DisplayDirection, resetsAt: Date?, observedWithReset: Bool,
                              limitReached: Bool, bar: RowBar?, times: TimeText, isHeadline: Bool = false,
                              isShownDuringOverride: Bool? = nil, isInMenuBar: Bool = true) -> RowText {
        let headline = menuBarState(isHeadline: isHeadline, isShownDuringOverride: isShownDuringOverride, isInMenuBar: isInMenuBar)
        guard let percent else {
            return RowText(reset: nil, resetTooltip: nil, accessibilityLabel: "\(name), unavailable" + headline)
        }
        let reset = resetsAt.map(times.reset) ?? (observedWithReset ? nil : "not started")
        var parts = [name, DirectedPercent(usedPercent: percent, direction: direction).accessibilityText(.window)]
        if let reset { parts.append(reset) }
        if let summary = bar?.accessibilitySummary(times: times) { parts.append(summary) }
        if limitReached { parts.append("Limit reached") }
        return RowText(reset: reset, resetTooltip: resetsAt.map(times.resetTooltip),
                       accessibilityLabel: parts.joined(separator: ", ") + headline)
    }

    /// The end of a subscription window row's label (spec 027 FR-003, spec
    /// 046 FR-005): during an override the shown row is "temporarily shown
    /// in menu bar" and the preferred row "preferred in menu bar", which
    /// tells the saved preference from the shown window; otherwise the
    /// headline row is "shown in menu bar". An account hidden from the
    /// menu bar shows no row there, so its preferred row only names the
    /// preference and its shown row nothing; the section header explains
    /// a temporary switch (spec 046 edge cases).
    private static func menuBarState(isHeadline: Bool, isShownDuringOverride: Bool?, isInMenuBar: Bool) -> String {
        guard isInMenuBar else { return isHeadline ? ", preferred in menu bar" : "" }
        switch isShownDuringOverride {
        case true?: return ", temporarily shown in menu bar"
        case false?: return isHeadline ? ", preferred in menu bar" : ""
        case nil: return isHeadline ? ", shown in menu bar" : ""
        }
    }

    /// The VoiceOver action of a subscription window row (spec 027 FR-003
    /// as amended by spec 046 FR-005), from the same state as the label's
    /// `menuBarState`: "Show in menu bar" when choosing the row shows it in
    /// the menu bar, "Prefer in menu bar" during an override, where the
    /// choice only changes the preference, and for an account hidden from
    /// the menu bar.
    public static func windowAction(isShownDuringOverride: Bool?, isInMenuBar: Bool) -> String {
        isShownDuringOverride == nil && isInMenuBar ? "Show in menu bar" : "Prefer in menu bar"
    }

    /// A budget's amount line (FR-006, FR-009): the budget's name, `amount`
    /// ("1,596 of $300/month"), the reset text and the pace summary.
    public static func budget(name: String, amount: String, resetsAt: Date, bar: RowBar, times: TimeText) -> RowText {
        let reset = times.reset(resetsAt)
        let parts = [name, amount, reset] + [bar.accessibilitySummary(times: times)].compactMap { $0 }
        return RowText(reset: reset, resetTooltip: times.resetTooltip(resetsAt), accessibilityLabel: parts.joined(separator: ", "))
    }
}
