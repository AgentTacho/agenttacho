import Foundation

/// The year for which the New Year greeting last played (spec 049 FR-012).
protocol GreetingYearStore: AnyObject {
    var greetedYear: Int? { get set }
}

/// The hidden setting that forces an effect (spec 049 FR-016).
protocol PreviewSource {
    var preview: PreviewMode? { get }
}

/// The greeting year in the app's own defaults under `seasonalGreetingYear`
/// (spec 049 FR-012, clarification 1). It is not in the configuration file.
final class UserDefaultsGreetingYearStore: GreetingYearStore {
    static let key = "seasonalGreetingYear"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var greetedYear: Int? {
        get { defaults.object(forKey: Self.key) as? Int }
        set {
            if let newValue { defaults.set(newValue, forKey: Self.key) } else { defaults.removeObject(forKey: Self.key) }
        }
    }
}

/// The hidden setting in the app's own defaults under `seasonalPreview`
/// (spec 049 FR-016). A launch argument such as `-seasonalPreview off`
/// overrides the stored value for one launch (FR-018, research R4).
struct UserDefaultsPreviewSource: PreviewSource {
    static let key = "seasonalPreview"
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var preview: PreviewMode? {
        PreviewMode(value: defaults.string(forKey: Self.key))
    }
}

/// An in-memory greeting year, for tests; one instance stands for one
/// defaults domain across app restarts (spec 049 SC-006).
final class InMemoryGreetingYearStore: GreetingYearStore {
    var greetedYear: Int?

    init(greetedYear: Int? = nil) {
        self.greetedYear = greetedYear
    }
}

/// A fixed hidden setting, for tests (spec 049 FR-016).
final class InMemoryPreviewSource: PreviewSource {
    var preview: PreviewMode?

    init(preview: PreviewMode? = nil) {
        self.preview = preview
    }
}
