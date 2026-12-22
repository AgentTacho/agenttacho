import Foundation

/// Pure detection of free limit resets about to expire (spec 033 FR-014,
/// FR-016, FR-017, data-model "ResetTicketExpiryTracker"). Fed every
/// snapshot, the configuration and the current time; returns the
/// notifications that fall due.
///
/// Per account, the usable tickets are grouped by expiry time; tickets
/// without expiry never notify. A group inside the 3-day range gets the
/// 3-day step, one inside the 24-hour range the 24-hour step; a group first
/// seen inside the 24-hour range gets only that one. Each step is attempted
/// at most once per run and recorded as delivered once the system accepted
/// it (`record`), so a reminder that never reached the system is tried
/// again after the next launch (spec 050 FR-014, FR-015, data-model.md
/// "ResetTicketExpiryTracker"). The record is kept in a
/// `ResetTicketNoticeStore` until the expiry time passes or the account is
/// removed. With the switch off a step that falls due is suppressed and
/// counts as delivered, and so do the steps still waiting for an outcome.
public struct ResetTicketExpiryTracker {
    private let store: ResetTicketNoticeStore
    /// Accepted by the system, or settled by the switch; persisted.
    private var delivered: Set<ResetTicketNoticeKey>
    /// Steps emitted in this run, in memory only.
    private var attempted: Set<ResetTicketNoticeKey> = []
    /// Emitted alerts without an outcome yet, oldest first.
    private var waiting: [ResetTicketExpiryAlert] = []
    /// The login each account read its tickets from: the Claude Code
    /// directory, or the Codex home with live limits on.
    private var identities: [String: String] = [:]
    /// Set when an account's login changed in the settings: tickets of
    /// snapshots from refreshes that started before this time belong to the
    /// previous login and do not notify (spec 033 FR-014, as spec 014
    /// FR-004 does for credential notifications).
    private var notBefore: [String: Date] = [:]

    /// Loads the record once (spec 033 FR-016).
    public init(store: ResetTicketNoticeStore) {
        self.store = store
        self.delivered = store.load()
    }

    /// Records a configuration saved from the settings window at `now`: an
    /// account whose login is new or changed ignores the tickets of
    /// refreshes that started before `now`. With the switch off, the steps
    /// waiting for permission are settled at once (spec 050 FR-014).
    public mutating func configurationChanged(_ configuration: Configuration, now: Date = Date()) -> [ResetTicketExpiryEvent] {
        let current = Self.identities(configuration)
        for (id, identity) in current where identities[id] != identity {
            notBefore[id] = now
        }
        identities = current
        notBefore = notBefore.filter { current[$0.key] != nil }
        return saving { $0.settlingWaiting(unless: configuration.notifyFreeResetExpiry) }
    }

    /// Records what became of a delivered alert (spec 050 FR-014): accepted
    /// or switched off counts as delivered, together with the longer steps
    /// of the same expiry time; a failed one is only no longer waiting.
    public mutating func record(_ outcome: ResetTicketOutcome, for alert: ResetTicketExpiryAlert) {
        waiting.removeAll { Self.key(of: $0) == Self.key(of: alert) }
        guard outcome != .failed else { return }
        saving { $0.delivered.formUnion(Self.settledKeys(of: alert)) }
    }

    /// The events for one snapshot at `now`. Preliminary snapshots (saved
    /// values at launch) are skipped. On the placeholder configuration
    /// (`isPlaceholder`) the user's accounts are missing, so no record is
    /// dropped for that (spec 050 FR-007).
    public mutating func observe(snapshot: UsageSnapshot, configuration: Configuration, isPlaceholder: Bool,
                                 now: Date) -> [ResetTicketExpiryEvent] {
        guard !snapshot.isPreliminary else { return [] }
        return saving { $0.events(snapshot: snapshot, configuration: configuration, isPlaceholder: isPlaceholder, now: now) }
    }

    private mutating func events(snapshot: UsageSnapshot, configuration: Configuration, isPlaceholder: Bool,
                                 now: Date) -> [ResetTicketExpiryEvent] {
        let notify = configuration.notifyFreeResetExpiry
        var events = settlingWaiting(unless: notify)
        let current = Self.identities(configuration)
        identities = current
        notBefore = notBefore.filter { current[$0.key] != nil }
        // Codex accounts with live limits off read no tickets (spec 033
        // FR-001); their record stays until the account is removed.
        let live = Set(current.keys)
        let accounts = configuration.subscriptionAccounts.map { ($0, snapshot.subscriptions[$0.id]?.resetTickets ?? []) }
            + configuration.codexSubscriptionAccounts.map { ($0, live.contains($0.id) ? snapshot.codexLimits[$0.id]?.resetTickets ?? [] : []) }
        for (account, allTickets) in accounts {
            var tickets = allTickets
            if let fence = notBefore[account.id] {
                if snapshot.generatedAt < fence {
                    tickets = []
                } else {
                    notBefore[account.id] = nil
                }
            }
            for (expiresAt, count) in tickets.groupedByExpiry(at: now).sorted(by: { $0.key < $1.key }) {
                guard let step = Self.step(remaining: expiresAt.timeIntervalSince(now)) else { continue }
                let key = ResetTicketNoticeKey(accountId: account.id, expiresAt: expiresAt, step: step)
                guard !delivered.contains(key), !attempted.contains(key) else { continue }
                let alert = ResetTicketExpiryAlert(accountId: account.id, accountName: account.displayName, step: step,
                                                   expiresAt: key.expiresAt, count: count)
                // The 24-hour step also settles the 3-day one (data-model).
                let settled = Self.settledKeys(of: alert)
                if notify {
                    attempted.formUnion(settled)
                    waiting.removeAll { settled.contains(Self.key(of: $0)) }
                    waiting.append(alert)
                    events.append(.deliver(alert))
                } else {
                    delivered.formUnion(settled)
                    events.append(.suppressed(alert))
                }
            }
        }
        // Forget passed expiry times and removed accounts (spec 033 FR-016).
        let ids = Set(accounts.map(\.0.id))
        func keeps(_ key: ResetTicketNoticeKey) -> Bool {
            key.expiresAt > now && (isPlaceholder || ids.contains(key.accountId))
        }
        delivered = delivered.filter(keeps)
        attempted = attempted.filter(keeps)
        waiting.removeAll { !keeps(Self.key(of: $0)) }
        return events
    }

    /// With the switch off, every waiting step counts as delivered and
    /// leaves the queue (spec 050 FR-014, spec 033 FR-017).
    private mutating func settlingWaiting(unless notify: Bool) -> [ResetTicketExpiryEvent] {
        guard !notify else { return [] }
        defer { waiting = [] }
        for alert in waiting { delivered.formUnion(Self.settledKeys(of: alert)) }
        return waiting.map(ResetTicketExpiryEvent.dropQueued)
    }

    /// Runs `change` and stores the record when it changed.
    @discardableResult
    private mutating func saving<Result>(_ change: (inout ResetTicketExpiryTracker) -> Result) -> Result {
        let before = delivered
        let result = change(&self)
        if delivered != before { store.save(delivered) }
        return result
    }

    private static func key(of alert: ResetTicketExpiryAlert) -> ResetTicketNoticeKey {
        ResetTicketNoticeKey(accountId: alert.accountId, expiresAt: alert.expiresAt, step: alert.step)
    }

    /// The alert's step and every longer one of the same expiry time: a
    /// 3-day reminder after the 24-hour one would be wrong.
    private static func settledKeys(of alert: ResetTicketExpiryAlert) -> Set<ResetTicketNoticeKey> {
        Set(ResetTicketExpiryStep.allCases.filter { $0.leadTime >= alert.step.leadTime }.map {
            ResetTicketNoticeKey(accountId: alert.accountId, expiresAt: alert.expiresAt, step: $0)
        })
    }

    /// The login per account that reads tickets: Claude subscription
    /// accounts by their Claude Code directory, Codex subscription accounts
    /// with live limits on by their Codex home.
    private static func identities(_ configuration: Configuration) -> [String: String] {
        var result: [String: String] = [:]
        for account in configuration.accounts where result[account.id] == nil {
            if let settings = account.kind.subscription {
                result[account.id] = "claude|\(settings.credentialDirectory)"
            } else if let settings = account.kind.codexSubscription, settings.liveLimits {
                result[account.id] = "codex|\(settings.codexHome)"
            }
        }
        return result
    }

    /// The step whose range `remaining` lies in, the shortest one first: a
    /// range holds the times less than its lead time before the expiry
    /// (spec 033 FR-014); nil from 3 days on.
    static func step(remaining: TimeInterval) -> ResetTicketExpiryStep? {
        if remaining < ResetTicketExpiryStep.oneDay.leadTime { return .oneDay }
        if remaining < ResetTicketExpiryStep.threeDays.leadTime { return .threeDays }
        return nil
    }
}
