import Foundation

/// Why a refresh runs. Decides, through `EndpointPolicy`, whether the
/// refresh may call the usage endpoint.
public enum RefreshTrigger: String, Sendable, CaseIterable {
    case scheduled, launch, wake, manual, settings, retry, local
    /// The single quick retry 30 s after a transport failure (spec 010
    /// FR-004, FR-008, research R2).
    case quickRetry
    /// The refresh when the dropdown opens (spec 016 FR-012) and the one
    /// when the user returns from idle (spec 016 FR-011). Both are spaced
    /// by `EndpointPolicy.passiveSpacing` and ignore the adaptive pace
    /// (research R6).
    case dropdownOpen, idleReturn

    /// While a refresh runs, one pending trigger is kept: the one with the
    /// highest rank.
    public var rank: Int {
        switch self {
        case .scheduled, .retry, .quickRetry: return 2
        case .launch, .wake, .manual, .settings, .dropdownOpen, .idleReturn: return 1
        case .local: return 0
        }
    }
}

/// Result of one usage endpoint request for an account.
public enum FetchOutcome: Equatable, Sendable {
    case success
    case rateLimited(retryAfter: TimeInterval?)
    case otherError

    public var isRateLimited: Bool {
        if case .rateLimited = self { return true }
        return false
    }

    /// One outcome for all accounts of a refresh: any rate limit wins (with
    /// the longest known wait), all successes are a success, anything else
    /// is an other error. Nil when no request was made.
    public static func combined(_ outcomes: [FetchOutcome]) -> FetchOutcome? {
        guard !outcomes.isEmpty else { return nil }
        var limited = false
        var longest: TimeInterval?
        for case .rateLimited(let wait) in outcomes {
            limited = true
            if let wait { longest = max(longest ?? wait, wait) }
        }
        if limited { return .rateLimited(retryAfter: longest) }
        return outcomes.allSatisfy { $0 == .success } ? .success : .otherError
    }
}

/// Decides whether a refresh calls the usage endpoint or reuses the last
/// network result, and tracks rate-limit blocks and the single retry
/// (docs/superpowers/specs/2026-10-13-endpoint-call-policy-design.md).
/// A plain value with no clock of its own: callers pass `now`.
public struct EndpointPolicy: Equatable, Sendable {
    public enum Decision: Equatable, Sendable {
        case fetch
        /// `retryAt` asks the caller to schedule one retry at that time.
        case reuse(reason: String, retryAt: Date?)
        /// A manual refresh inside the spacing after a no-answer failure:
        /// fetch only the accounts whose last request got no answer, the
        /// others keep their last result. `retryAt` is the settings
        /// follow-up a merged settings edit still needs (spec 021 FR-003,
        /// FR-003a, FR-003c).
        case fetchNoAnswer(retryAt: Date?)
    }

    /// Minimum time between endpoint calls for `manual`, `wake` and
    /// `settings` (spec 016 FR-011, FR-012).
    public static let minimumSpacing: TimeInterval = 60
    /// Minimum time between endpoint calls for `dropdownOpen` and
    /// `idleReturn`, which the user does not ask for: bursts of them drew
    /// 429s from the usage service (log 2026-12-14 to 2026-12-19).
    public static let passiveSpacing: TimeInterval = 180

    /// The minimum time since the last call before `trigger` may call the
    /// endpoint; nil for triggers without a spacing.
    public static func spacing(for trigger: RefreshTrigger) -> TimeInterval? {
        switch trigger {
        case .manual, .wake, .settings: return minimumSpacing
        case .dropdownOpen, .idleReturn: return passiveSpacing
        case .scheduled, .launch, .retry, .local, .quickRetry: return nil
        }
    }
    /// First backoff after a 429 without `Retry-After` or with a wait of 0;
    /// doubles per consecutive 429.
    public static let defaultBackoff: TimeInterval = 60

    /// Caps the backoff; the coordinator updates it from the configuration.
    public var refreshInterval: TimeInterval
    public private(set) var lastAttemptAt: Date?
    public private(set) var lastOutcome: FetchOutcome?
    public private(set) var blockedUntil: Date?
    public private(set) var consecutiveRateLimits = 0
    public private(set) var retryUsed = false

    public init(refreshInterval: TimeInterval) {
        self.refreshInterval = refreshInterval
    }

    /// `noAnswerRetry` is true for a manual refresh (also one merged into
    /// another pending trigger) while at least one account's last request
    /// got no answer: the spacing and the "already fresh" reuse then give
    /// way to `.fetchNoAnswer`. A rate-limit block still wins, and other
    /// triggers keep today's rules (spec 021 FR-003 to FR-005).
    public mutating func decide(_ trigger: RefreshTrigger, now: Date, noAnswerRetry: Bool = false) -> Decision {
        if trigger == .scheduled { retryUsed = false }
        if trigger == .local { return .reuse(reason: "local change", retryAt: nil) }
        guard let last = lastAttemptAt else { return .fetch }
        if let until = blockedUntil {
            if now < last {
                // The clock moved backwards; never stay blocked because of it.
                blockedUntil = nil
            } else if now < until {
                var retryAt: Date?
                if trigger == .scheduled && !retryUsed {
                    retryUsed = true
                    retryAt = until
                }
                return .reuse(reason: "rate limited until \(until.formatted(date: .omitted, time: .shortened))", retryAt: retryAt)
            }
        }
        // The quick retry fetches unless a rate-limit block is active: no
        // spacing and no "already fresh" reuse (spec 010 FR-007, FR-008).
        if trigger == .quickRetry { return .fetch }
        if trigger == .retry, let outcome = lastOutcome, !outcome.isRateLimited {
            // A click merged into the retry still asks the no-answer
            // accounts (spec 021 FR-003a).
            return noAnswerRetry ? .fetchNoAnswer(retryAt: nil) : .reuse(reason: "already fresh", retryAt: nil)
        }
        let elapsed = now.timeIntervalSince(last)
        if let spacing = Self.spacing(for: trigger), elapsed < spacing {
            // A spaced subscription edit still needs fresh data: ask for a
            // follow-up as soon as the spacing allows a fetch.
            let followUp = trigger == .settings ? last.addingTimeInterval(Self.minimumSpacing) : nil
            if noAnswerRetry { return .fetchNoAnswer(retryAt: followUp) }
            return .reuse(reason: "last fetch \(Int(elapsed)) s ago", retryAt: followUp)
        }
        return .fetch
    }

    /// Records the outcome of a fetch. Returns the time of the single retry
    /// to schedule, or nil.
    public mutating func record(_ outcome: FetchOutcome, now: Date) -> Date? {
        lastAttemptAt = now
        lastOutcome = outcome
        switch outcome {
        case .success:
            blockedUntil = nil
            consecutiveRateLimits = 0
            return nil
        case .otherError:
            return nil
        case .rateLimited(let retryAfter):
            let cap = max(refreshInterval, Self.defaultBackoff)
            let backoff = min(Self.defaultBackoff * pow(2, Double(consecutiveRateLimits)), cap)
            consecutiveRateLimits += 1
            // A wait of 0 counts as absent: the usage service sends
            // `Retry-After: 0` with its 429s, and a retry right away was
            // refused again every time (observed 2026-12-06 to 2026-12-11).
            let wait = retryAfter.flatMap { $0 > 0 ? $0 : nil } ?? backoff
            let until = now.addingTimeInterval(wait)
            blockedUntil = until
            guard !retryUsed else { return nil }
            retryUsed = true
            return until
        }
    }
}
