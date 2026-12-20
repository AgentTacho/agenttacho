import Foundation
import Testing
@testable import Seasonal

/// The season windows of spec 049 FR-001, in the calendar's own time zone.
@Suite struct SeasonCalendarTests {
    static func calendar(_ zone: String) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: zone)!
        return calendar
    }

    static func date(_ year: Int, _ month: Int, _ day: Int, hour: Int = 12, in calendar: Calendar) -> Date {
        calendar.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
    }

    @Test(arguments: [
        (12, 23, Season.none),
        (12, 24, Season.santa),
        (12, 25, Season.santa),
        (12, 26, Season.santa),
        (12, 27, Season.snow),
        (12, 31, Season.snow),
        (1, 1, Season.newYear),
        (1, 2, Season.none),
        (7, 15, Season.none),
    ])
    func windows(month: Int, day: Int, expected: Season) {
        let calendar = Self.calendar("Europe/Berlin")
        let year = month == 1 ? 2027 : 2026
        let date = Self.date(year, month, day, in: calendar)
        #expect(SeasonCalendar.season(for: date, calendar: calendar) == expected)
    }

    @Test func followsTheCalendarsTimeZone() {
        // Dec 31 23:30 in UTC is already Jan 1 00:30 in Berlin.
        let utc = Self.calendar("UTC")
        let date = utc.date(from: DateComponents(year: 2026, month: 12, day: 31, hour: 23, minute: 30))!
        #expect(SeasonCalendar.season(for: date, calendar: utc) == .snow)
        #expect(SeasonCalendar.season(for: date, calendar: Self.calendar("Europe/Berlin")) == .newYear)
    }

    @Test func previewModeParsing() {
        #expect(PreviewMode(value: "snow") == .snow)
        #expect(PreviewMode(value: "santa") == .santa)
        #expect(PreviewMode(value: "newyear") == .newYear)
        #expect(PreviewMode(value: "off") == nil)
        #expect(PreviewMode(value: "Snow") == nil)
        #expect(PreviewMode(value: "") == nil)
        #expect(PreviewMode(value: nil) == nil)
        #expect(PreviewMode.santa.season == .santa)
        #expect(PreviewMode.newYear.season == .newYear)
    }
}
