import Foundation
import Testing
@testable import Seasonal

/// The defaults keys of spec 049 FR-012 and FR-016.
@Suite struct SeasonalStoresTests {
    @Test func userDefaultsStores() throws {
        let suite = "dev.rhuss.agenttacho.seasonal-tests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }

        let store = UserDefaultsGreetingYearStore(defaults: defaults)
        #expect(store.greetedYear == nil)
        store.greetedYear = 2027
        #expect(UserDefaultsGreetingYearStore(defaults: defaults).greetedYear == 2027)
        #expect(defaults.integer(forKey: "seasonalGreetingYear") == 2027)
        store.greetedYear = nil
        #expect(store.greetedYear == nil)

        let preview = UserDefaultsPreviewSource(defaults: defaults)
        #expect(preview.preview == nil)
        defaults.set("santa", forKey: "seasonalPreview")
        #expect(preview.preview == .santa)
        defaults.set("newyear", forKey: "seasonalPreview")
        #expect(preview.preview == .newYear)
        defaults.set("off", forKey: "seasonalPreview")
        #expect(preview.preview == nil)
        defaults.set("rabbit", forKey: "seasonalPreview")
        #expect(preview.preview == nil)
    }
}
