import Foundation
import Testing
@testable import Seasonal

/// The decision of one opening (spec 049 FR-001, FR-012, FR-013, FR-015 to
/// FR-017, FR-021, FR-024).
@Suite struct SeasonDecisionTests {
    let calendar = SeasonCalendarTests.calendar("Europe/Berlin")

    func date(_ month: Int, _ day: Int, year: Int? = nil) -> Date {
        SeasonCalendarTests.date(year ?? (month == 1 ? 2027 : 2026), month, day, in: calendar)
    }

    func decide(_ date: Date, enabled: Bool = true, preview: PreviewMode? = nil, isDemoBuild: Bool = false,
                greetedYear: Int? = nil, reduceMotion: Bool = false) -> Decision {
        SeasonDecision.decide(date: date, calendar: calendar, enabled: enabled, preview: preview,
                              isDemoBuild: isDemoBuild, greetedYear: greetedYear, reduceMotion: reduceMotion)
    }

    @Test func calendarEffects() {
        let snow = decide(date(12, 28))
        #expect(snow.effect == .snow)
        #expect(snow.source == .calendar)
        #expect(snow.logMessage == "effect snow (calendar)")
        #expect(snow.storeGreetingYear == nil)

        let santa = decide(date(12, 24))
        #expect(santa.effect == .santa)
        #expect(santa.logMessage == "effect santa (calendar)")

        let newYear = decide(date(1, 1))
        #expect(newYear.effect == .newYear)
        #expect(newYear.storeGreetingYear == 2027)
        #expect(newYear.greetingYear == 2027)
        #expect(newYear.logMessage == "effect newyear (calendar)")
    }

    @Test func greetingAlreadyShown() {
        let decision = decide(date(1, 1), greetedYear: 2027)
        #expect(decision.effect == .none)
        #expect(decision.storeGreetingYear == nil)
        #expect(decision.logMessage == "effect none: greeting already shown for 2027")
        // An older stored year does not block the new one.
        #expect(decide(date(1, 1), greetedYear: 2026).effect == .newYear)
    }

    @Test func toggleOff() {
        let inWindow = decide(date(1, 1), enabled: false)
        #expect(inWindow.effect == .none)
        #expect(inWindow.storeGreetingYear == nil)
        #expect(inWindow.logMessage == "effect none: seasonal animations off")

        let withPreview = decide(date(7, 1), enabled: false, preview: .snow)
        #expect(withPreview.effect == .none)
        #expect(withPreview.logMessage == "effect none: seasonal animations off")

        let outside = decide(date(7, 1), enabled: false)
        #expect(outside.effect == .none)
        #expect(outside.logMessage == nil)
    }

    @Test(arguments: [PreviewMode.snow, .santa, .newYear])
    func previewForcesTheEffect(preview: PreviewMode) {
        let decision = decide(date(7, 1), preview: preview)
        #expect(decision.effect == preview.season)
        #expect(decision.source == .preview)
        #expect(decision.storeGreetingYear == nil)
        #expect(decision.logMessage == "effect \(preview.season.rawValue) (preview)")
    }

    @Test func newYearPreviewIgnoresAndKeepsTheStoredYear() {
        let decision = decide(date(1, 1), preview: .newYear, greetedYear: 2027)
        #expect(decision.effect == .newYear)
        #expect(decision.storeGreetingYear == nil)
        // A preview overrides the calendar on Jan 1 too.
        #expect(decide(date(1, 1), preview: .snow).effect == .snow)
    }

    @Test func previewOnAnotherDateOverridesTheCalendar() {
        #expect(decide(date(12, 24), preview: .snow).effect == .snow)
    }

    @Test func demoBuild() {
        let calendarDay = decide(date(12, 24), isDemoBuild: true)
        #expect(calendarDay.effect == .none)
        #expect(calendarDay.logMessage == nil)

        let offInWindow = decide(date(12, 24), enabled: false, isDemoBuild: true)
        #expect(offInWindow.effect == .none)
        #expect(offInWindow.logMessage == nil)

        let preview = decide(date(7, 1), preview: .newYear, isDemoBuild: true, greetedYear: 2026)
        #expect(preview.effect == .newYear)
        #expect(preview.source == .preview)
        #expect(preview.storeGreetingYear == nil)
        #expect(preview.logMessage == "effect newyear (preview)")

        let previewOff = decide(date(7, 1), enabled: false, preview: .snow, isDemoBuild: true)
        #expect(previewOff.effect == .none)
        #expect(previewOff.logMessage == "effect none: seasonal animations off")
    }

    @Test func reducedMotion() {
        let decision = decide(date(12, 30), reduceMotion: true)
        #expect(decision.effect == .snow)
        #expect(decision.reducedMotion)
        #expect(decision.logMessage == "effect snow (calendar), reduced motion")

        let preview = decide(date(7, 1), preview: .santa, reduceMotion: true)
        #expect(preview.logMessage == "effect santa (preview), reduced motion")
        #expect(!decide(date(12, 30)).reducedMotion)
    }

    @Test func outsideTheWindows() {
        let decision = decide(date(12, 23))
        #expect(decision.effect == .none)
        #expect(decision.source == nil)
        #expect(decision.logMessage == nil)
        #expect(decide(date(1, 2)).logMessage == nil)
    }

    @Test func greetingYear() {
        #expect(decide(date(1, 1)).greetingYear == 2027)
        #expect(decide(date(12, 20), preview: .newYear).greetingYear == 2027)
        #expect(decide(date(7, 1, year: 2027), preview: .newYear).greetingYear == 2027)
    }
}
