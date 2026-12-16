import Foundation

/// Styling of a bar entry (spec 001 FR-003).
public enum BarLevel: Hashable, Sendable {
    case normal
    /// At or above the entry's warning threshold.
    case warning
    /// At or above the owner's critical threshold, or at a real limit
    /// (spec 030 FR-002, FR-003).
    case critical
}

/// One `<icon> <value>` entry of the menu bar (spec 001 FR-002, spec 004
/// FR-004). Rendering lives in the app; this is the pure layout.
public struct BarItem: Equatable, Sendable, Identifiable {
    /// Account or group id; `"<groupId>/<accountId>"` for a group member.
    public let id: String
    /// Catalog reference of the icon, for example `"brands:claude"`.
    public let icon: String
    /// The entry's name, for accessibility text and logs (FR-004).
    public let name: String
    /// A percent, reset countdown (spec 046 FR-006), unavailable value or
    /// loading placeholder. Remaining mode changes the percent except for
    /// a member's share (spec 030 FR-009, FR-013).
    public let value: String
    public let level: BarLevel
    public let stale: Bool
    /// The entry's bar window or budget runs out before its reset at the
    /// current pace (spec 011 FR-012, FR-013). Only for a normal level and
    /// values that are not stale; never for a group member's share.
    public let runOutMarker: Bool
    /// The entry's bar window or budget burns at least twice as fast as its
    /// remaining time allows, so the marker is "↑" instead of "↗" (spec 017
    /// FR-008). Only together with `runOutMarker`.
    public let burnsFast: Bool
    /// The critical level comes from a real limit (spec 030 FR-003): a used
    /// value at or above 100% or a reached Codex limit. The accessibility text then says "over
    /// limit" instead of "critical" (FR-004). Only with `level == .critical`.
    public let overLimit: Bool
    /// The headline window's tag ("5h", "wk", "Fable"), drawn after the
    /// icon (spec 027 FR-008, FR-009). A default window also has a tag when
    /// it wins an override or shows a countdown (spec 046 FR-004).
    public let tag: String?
    /// The headline window named in full ("5-hour window"), for the
    /// accessibility text; set only together with `tag` (spec 027 FR-009).
    public let windowName: String?
    /// `value` in words for the accessibility text ("30% left", "15% over
    /// budget"); equal to `value` in direction used (spec 030 FR-009, FR-012).
    public let accessibilityValue: String
    /// The marker drawn after the value: "↗" or "↑", "↘" or "↓" in direction
    /// remaining; nil without `runOutMarker` (spec 030 FR-011). The item
    /// carries it, so every presentation follows the direction.
    public let runOutGlyph: String?
    /// Spec 046 FR-008: nil unless a reset countdown is currently drawn.
    /// Only an entry at a real limit (`overLimit`) shows one (FR-006, see
    /// `SubscriptionHeadline.countdown`). The accessibility text takes its
    /// level words from `level` and `overLimit`, never from this date.
    public let countdownResetsAt: Date?

    public init(id: String, icon: String, name: String, value: String, level: BarLevel, stale: Bool, runOutMarker: Bool = false,
                burnsFast: Bool = false, overLimit: Bool = false, tag: String? = nil, windowName: String? = nil,
                accessibilityValue: String? = nil, direction: DisplayDirection = .used, countdownResetsAt: Date? = nil) {
        self.id = id
        self.icon = icon
        self.name = name
        self.value = value
        self.level = level
        self.stale = stale
        self.runOutMarker = runOutMarker
        self.burnsFast = burnsFast
        self.overLimit = overLimit
        self.tag = tag
        self.windowName = windowName
        self.accessibilityValue = accessibilityValue ?? value
        self.runOutGlyph = runOutMarker ? RunOutGlyph.text(burnsFast: burnsFast, direction: direction) : nil
        self.countdownResetsAt = countdownResetsAt
    }

    /// Appended to the accessibility description of an entry with the
    /// marker (spec 011 FR-015); a fast entry names the fast burn instead
    /// (spec 017 FR-011).
    public var accessibilitySuffix: String {
        guard runOutMarker else { return "" }
        return burnsFast ? ", burning fast, projected to run out well before reset" : ", projected to run out before reset"
    }
}

/// Which entries the bar shows, in which order, with which values and
/// levels (spec 004 research R6).
public enum BarLayout {
    public static let defaultWarningThreshold = 80

    /// The budget owner whose dropdown row the screenshot capture crops as
    /// the `budget` shot: the first owner (groups, then own budgets) at
    /// warning or critical level, otherwise the first owner; nil without a
    /// budget (spec 024 FR-019). Its row carries the accessibility
    /// identifiers the capture script looks for.
    public static func shotBudgetOwner(snapshot: UsageSnapshot?, configuration: Configuration) -> BudgetOwner? {
        let owners = configuration.budgetOwners
        let attention = owners.first { owner in
            let entry = owner.kind == .group ? snapshot?.groups[owner.id] : snapshot?.accountBudgets[owner.id]
            return LevelThresholds(owner.budget.thresholds).level(usedPercent: entry?.percent) != .normal
        }
        return attention ?? owners.first
    }

    /// The Claude subscription accounts whose dropdown sections the
    /// screenshot capture crops as the `glance` and `same-provider` shots:
    /// the first two in arrangement order, fewer when fewer exist (spec 031
    /// FR-010a). The first gets the section and details identifiers, the
    /// second the second section identifier, so each identifies one element.
    public static func shotClaudeAccountIds(configuration: Configuration) -> [String] {
        let ids = configuration.arrangedEntries.compactMap { arranged -> String? in
            guard case .account(let account) = arranged, account.kind.isSubscription else { return nil }
            return account.id
        }
        return Array(ids.prefix(2))
    }

    /// The own budget without an amount whose dropdown section the
    /// screenshot capture crops as the `no-limit` shot: the first in
    /// arrangement order, nil without one (spec 043 FR-023, spec 041, card
    /// pair with spec 033).
    public static func shotNoLimitAccountId(configuration: Configuration) -> String? {
        configuration.arrangedEntries.lazy.compactMap { arranged -> String? in
            guard case .account(let account) = arranged, account.kind.tokenBased?.noLimit != nil else { return nil }
            return account.id
        }.first
    }

    /// The bar entries in arrangement order (spec 008 FR-002): every entry
    /// shown in bar, a Claude or Codex subscription account (spec 007
    /// FR-012), an account with its own budget, or a group; after a group's
    /// position its members shown in bar, in member order. A hidden group's
    /// shown members take its position (spec 004 FR-019). Unassigned never
    /// appears. With no stored arrangement this is the spec 004 FR-020 order.
    public static func segments(snapshot: UsageSnapshot?, configuration: Configuration, now: Date? = nil) -> [BarItem] {
        var result: [BarItem] = []
        let showsMarker = configuration.showsRunOutMarker
        // Values, words and markers follow the direction; levels never do
        // (spec 030 FR-009, FR-014).
        let direction = configuration.displayDirection
        let now = now ?? snapshot?.generatedAt
        let showResetCountdown = configuration.showResetCountdown
        for arranged in configuration.arrangedEntries {
            switch arranged {
            case .account(let account):
                switch account.kind {
                case .subscription(let settings):
                    guard settings.shownInBar else { continue }
                    result.append(subscriptionItem(account, settings: settings, snapshot: snapshot, showsMarker: showsMarker,
                                                   direction: direction, showResetCountdown: showResetCountdown, now: now))
                case .tokenBased(let settings):
                    guard let budget = settings.ownBudget, budget.shownInBar else { continue }
                    // An own budget is shown like a group (spec 004 FR-011).
                    result.append(budgetItem(id: account.id, key: .accountBudget(account.id), icon: account.icon,
                                             name: account.displayName, entry: snapshot?.accountBudgets[account.id],
                                             thresholds: budget.thresholds, snapshot: snapshot, showsMarker: showsMarker,
                                             direction: direction))
                case .codexSubscription(let settings):
                    guard settings.shownInBar else { continue }
                    result.append(codexItem(account, settings: settings, snapshot: snapshot, showsMarker: showsMarker,
                                            direction: direction, showResetCountdown: showResetCountdown, now: now))
                }
            case .group(let group, let members):
                // A group without an amount has no limit: neither it nor a
                // member's share is in the bar; their shown-in-bar settings
                // are kept (spec 044 FR-003, FR-004).
                guard group.hasAmount else { continue }
                let entry = snapshot?.groups[group.id]
                if group.shownInBar {
                    result.append(budgetItem(id: group.id, key: .group(group.id), icon: group.icon, name: group.name,
                                             entry: entry, thresholds: group.thresholds,
                                             snapshot: snapshot, showsMarker: showsMarker, direction: direction))
                }
                for member in members where member.kind.tokenBased?.memberShownInBar == true {
                    result.append(memberItem(member, group: group, entry: entry))
                }
            }
        }
        return result
    }

    /// Spec 046 FR-008: one shared minute tick across visible countdowns,
    /// at the earliest instant one of them drops a minute, so a countdown
    /// never shows a stale minute. In its final minute a countdown's tick
    /// is its exact reset deadline. Always after `now` and at most a minute
    /// later; nil without a visible countdown.
    public static func nextCountdownUpdate(items: [BarItem], now: Date) -> Date? {
        items.compactMap(\.countdownResetsAt).compactMap { ResetCountdown.nextTick(resetsAt: $0, now: now) }.min()
    }

    /// Spec 046 FR-008: how long to wait for the countdown update at `next`,
    /// read against the wall clock `now`; nil once it is due. A sleep
    /// counts elapsed time, so after a backward clock correction the update
    /// can still lie ahead when the sleep ends. Waiting again keeps the
    /// countdown, its window and its level until the reset has arrived.
    public static func countdownWait(until next: Date, now: Date) -> TimeInterval? {
        let wait = next.timeIntervalSince(now)
        return wait > 0 ? wait : nil
    }

    /// A group member's share: its spend in the group's window as a percent
    /// of the group budget, styled by the group's thresholds with the one
    /// level rule (spec 030 FR-004), with the group's placeholder and stale
    /// state (FR-017, FR-018). Members have no thresholds of their own; a
    /// share at or above 100% is a real limit.
    private static func memberItem(_ member: Account, group: BudgetGroup, entry: GroupEntry?) -> BarItem {
        let id = "\(group.id)/\(member.id)"
        guard let entry else {
            return BarItem(id: id, icon: member.icon, name: member.displayName, value: "…", level: .normal, stale: false)
        }
        guard let percent = entry.memberPercent(member.id) else {
            // The group's values predate this member (FR-018 placeholder).
            return BarItem(id: id, icon: member.icon, name: member.displayName, value: "…", level: .normal, stale: entry.stale)
        }
        let decision = LevelThresholds(group.thresholds).decide(usedPercent: percent)
        return BarItem(id: id, icon: member.icon, name: member.displayName, value: "\(percent)%",
                       level: decision.level, stale: entry.stale, overLimit: decision.overLimit)
    }

    /// The Claude subscription entry, including established placeholders and
    /// stale states (spec 010), with its shown window from spec 046 FR-001 to FR-004.
    private static func subscriptionItem(_ account: Account, settings: SubscriptionSettings, snapshot: UsageSnapshot?,
                                         showsMarker: Bool, direction: DisplayDirection, showResetCountdown: Bool, now: Date?) -> BarItem {
        guard let snapshot, let now, let entry = snapshot.subscriptions[account.id] else {
            return subscriptionPlaceholder(account, value: "…")
        }
        guard let headline = HeadlineWindow.claudePresentation(accountId: account.id, entry: entry,
                                                               choice: settings.headlineWindow, thresholds: settings.thresholds,
                                                               now: now) else {
            return subscriptionPlaceholder(account, value: "--")
        }
        return subscriptionWindowItem(account, headline: headline, stale: entry.state.isStale,
                                      snapshot: snapshot, showsMarker: showsMarker, direction: direction,
                                      countdown: headline.countdown(enabled: showResetCountdown, now: now))
    }

    /// The Codex subscription entry, which follows the shown window's level
    /// even when the provider reports a reached limit below 100% (spec 046 FR-002).
    private static func codexItem(_ account: Account, settings: CodexSubscriptionSettings, snapshot: UsageSnapshot?,
                                  showsMarker: Bool, direction: DisplayDirection, showResetCountdown: Bool, now: Date?) -> BarItem {
        guard let snapshot, let now, let entry = snapshot.codexLimits[account.id] else {
            return subscriptionPlaceholder(account, value: "…")
        }
        guard let headline = HeadlineWindow.codexPresentation(accountId: account.id, entry: entry,
                                                              choice: settings.headlineWindow, thresholds: settings.thresholds,
                                                              now: now) else {
            return subscriptionPlaceholder(account, value: "--")
        }
        return subscriptionWindowItem(account, headline: headline, stale: entry.state.isStale,
                                      snapshot: snapshot, showsMarker: showsMarker, direction: direction,
                                      countdown: headline.countdown(enabled: showResetCountdown, now: now))
    }

    private static func subscriptionPlaceholder(_ account: Account, value: String) -> BarItem {
        BarItem(id: account.id, icon: account.icon, name: account.displayName, value: value, level: .normal, stale: false)
    }

    /// Both providers use the shown window's own percent, pace, level, and tag
    /// (spec 046 FR-004). Marker visibility follows specs 011 and 017.
    private static func subscriptionWindowItem(_ account: Account, headline: SubscriptionHeadline, stale: Bool,
                                               snapshot: UsageSnapshot, showsMarker: Bool, direction: DisplayDirection,
                                               countdown: ResetCountdown?) -> BarItem {
        let window = headline.shown
        guard let percent = window.percent else { return subscriptionPlaceholder(account, value: "--") }
        let level = headline.level
        let flags = markers(pace: window.pace, key: window.burnKey, snapshot: snapshot, level: level.level, stale: stale,
                            enabled: showsMarker)
        let directed = DirectedPercent(usedPercent: percent, direction: direction)
        let tag = headline.tag(showingCountdown: countdown != nil)
        return BarItem(id: account.id, icon: account.icon, name: account.displayName, value: countdown?.text ?? directed.text,
                       level: level.level, stale: stale, runOutMarker: flags.runOut, burnsFast: flags.fast,
                       overLimit: level.overLimit, tag: tag,
                       windowName: tag != nil ? window.accessibilityName : nil,
                       accessibilityValue: countdown?.accessibilityText ?? directed.accessibilityText(.window),
                       direction: direction, countdownResetsAt: countdown?.resetsAt)
    }

    /// A budget owner's entry: its percent styled by its thresholds (spec 030
    /// FR-002), a real limit at or above 100% (FR-003), "…" until the first
    /// refresh produced its entry. The run-out marker
    /// and the fast burn follow the budget's pace at the snapshot time (spec
    /// 011 FR-012, spec 017 FR-008); `key` names the budget owner's kind,
    /// since a group and an account may share an id.
    private static func budgetItem(id: String, key: BurnWindowKey, icon: String, name: String, entry: GroupEntry?,
                                   thresholds: [Int], snapshot: UsageSnapshot?, showsMarker: Bool,
                                   direction: DisplayDirection) -> BarItem {
        guard let entry else {
            return BarItem(id: id, icon: icon, name: name, value: "…", level: .normal, stale: false)
        }
        let decision = LevelThresholds(thresholds).decide(usedPercent: entry.percent)
        let pace = snapshot.flatMap { entry.pace(now: $0.generatedAt) }
        let flags = snapshot.map { markers(pace: pace, key: key, snapshot: $0, level: decision.level, stale: entry.stale, enabled: showsMarker) }
        let directed = DirectedPercent(usedPercent: entry.percent, direction: direction)
        return BarItem(id: id, icon: icon, name: name, value: directed.text, level: decision.level, stale: entry.stale,
                       runOutMarker: flags?.runOut ?? false, burnsFast: flags?.fast ?? false, overLimit: decision.overLimit,
                       accessibilityValue: directed.accessibilityText(.budget), direction: direction)
    }

    /// The marker rules of spec 011 FR-012 to FR-014 and spec 017 FR-008 to
    /// FR-010: enabled, a normal level, not stale; then "↑" when the bar
    /// window `key` burns fast, otherwise "↗" when spec 011 counts a
    /// run-out. The burn rate is looked up only when the item has a `pace`,
    /// so the item's pace guards (for example no bar percent) also hold for
    /// "↑" (research R8).
    private static func markers(pace: Pace?, key: BurnWindowKey?, snapshot: UsageSnapshot, level: BarLevel, stale: Bool,
                                enabled: Bool) -> (runOut: Bool, fast: Bool) {
        guard enabled, level == .normal, !stale, let pace else { return (false, false) }
        let fast = key.flatMap { snapshot.burnRate(for: $0) }?.burnsFast == true
        return (fast || pace.runOut != nil, fast)
    }
}
