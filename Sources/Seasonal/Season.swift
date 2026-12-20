import Foundation

/// The seasonal effect of one dropdown opening (spec 049 FR-001). `santa`
/// includes the snow. The raw value is the effect's name in the
/// diagnostics log (FR-024), spelled like the matching `seasonalPreview`
/// value.
enum Season: String, Sendable, Equatable {
    case none
    case snow
    case santa
    case newYear = "newyear"

    /// True for the effects that let snow fall (spec 049 FR-003, FR-009).
    var hasSnow: Bool { self == .snow || self == .santa }
}

/// The season windows in the local calendar (spec 049 FR-001): Santa with
/// snow on Dec 24 to 26, snow alone on Dec 27 to 31, New Year on Jan 1.
enum SeasonCalendar {
    static func season(for date: Date, calendar: Calendar) -> Season {
        let parts = calendar.dateComponents([.month, .day], from: date)
        guard let month = parts.month, let day = parts.day else { return .none }
        switch (month, day) {
        case (12, 24...26): return .santa
        case (12, 27...31): return .snow
        case (1, 1): return .newYear
        default: return .none
        }
    }
}

/// The hidden `seasonalPreview` setting (spec 049 FR-016): `snow`, `santa`
/// or `newyear`; every other value, `off` included, is no preview.
enum PreviewMode: String, Sendable, Equatable {
    case snow
    case santa
    case newYear = "newyear"

    /// Parses a stored value; nil for nil, `off` and unknown values (spec 049
    /// FR-016).
    init?(value: String?) {
        guard let value, let mode = PreviewMode(rawValue: value) else { return nil }
        self = mode
    }

    /// The effect the preview forces (spec 049 FR-016).
    var season: Season {
        switch self {
        case .snow: .snow
        case .santa: .santa
        case .newYear: .newYear
        }
    }
}

/// Where an opening's effect came from, for the log line (spec 049 FR-024).
enum SeasonSource: String, Sendable, Equatable {
    case calendar
    case preview
}

/// The decision taken once per opening (spec 049 FR-002).
struct Decision: Sendable, Equatable {
    /// The effect to show (spec 049 FR-001, FR-013, FR-015 to FR-017).
    var effect: Season
    /// The source of the effect, nil when there is none.
    var source: SeasonSource?
    /// True when Reduce Motion is on for this opening (spec 049 FR-021).
    var reducedMotion: Bool
    /// The year the greeting names: the date's year, or the next year in
    /// December, so a preview before New Year shows the coming year (spec 049
    /// FR-011).
    var greetingYear: Int
    /// The year to store as greeted, set only for a calendar New Year that
    /// was not greeted yet (spec 049 FR-012, FR-013, FR-015).
    var storeGreetingYear: Int?
    /// The diagnostics line, nil when the opening must not log (spec 049
    /// FR-024).
    var logMessage: String?
}

/// The pure season decision of one opening (spec 049 plan D1).
enum SeasonDecision {
    /// Decides the effect in this order: the demo build without a preview
    /// shows nothing and logs nothing (spec 049 FR-017); the toggle off shows nothing
    /// (FR-015, FR-016); a preview wins over the calendar (FR-016) and never
    /// touches the greeting year (FR-013); otherwise the calendar decides,
    /// with a New Year already greeted turning into none (FR-012).
    static func decide(date: Date, calendar: Calendar, enabled: Bool, preview: PreviewMode?,
                              isDemoBuild: Bool, greetedYear: Int?, reduceMotion: Bool) -> Decision {
        let parts = calendar.dateComponents([.year, .month], from: date)
        let year = parts.year ?? 0
        let greetingYear = parts.month == 12 ? year + 1 : year
        let calendarSeason = SeasonCalendar.season(for: date, calendar: calendar)
        var decision = Decision(effect: .none, source: nil, reducedMotion: reduceMotion,
                                greetingYear: greetingYear, storeGreetingYear: nil, logMessage: nil)

        if isDemoBuild && preview == nil { return decision }
        guard enabled else {
            if preview != nil || calendarSeason != .none {
                decision.logMessage = "effect none: seasonal animations off"
            }
            return decision
        }
        if let preview {
            decision.effect = preview.season
            decision.source = .preview
        } else {
            switch calendarSeason {
            case .none:
                return decision
            case .newYear where greetedYear == year:
                decision.logMessage = "effect none: greeting already shown for \(year)"
                return decision
            case .newYear:
                decision.effect = .newYear
                decision.storeGreetingYear = year
            default:
                decision.effect = calendarSeason
            }
            decision.source = .calendar
        }
        var message = "effect \(decision.effect.rawValue) (\(decision.source?.rawValue ?? ""))"
        if reduceMotion { message += ", reduced motion" }
        decision.logMessage = message
        return decision
    }
}
