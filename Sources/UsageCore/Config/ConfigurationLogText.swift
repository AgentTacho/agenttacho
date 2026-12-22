import Foundation

/// The `config` lines of the diagnostic log about Settings, Undo and hand
/// edits (spec 050 contracts/log-lines.md). They name keys, ids and models,
/// never a setting's value other than the display direction (FR-021).
public enum ConfigurationLogText {
    /// A save from Settings (FR-018). `refresh` is the refresh it causes,
    /// nil when it only changes what is shown.
    public static func saved(_ config: Configuration, refresh: RefreshTrigger?) -> String {
        "saved from settings: \(counts(config)), interval \(config.refreshIntervalSeconds) s, "
            + (refresh.map { "refresh \($0.rawValue)" } ?? "display only")
            + ", direction \(config.displayDirection.rawValue)"
    }

    /// A changed, valid file was taken over (FR-017).
    public static func reloaded(_ config: Configuration) -> String {
        "configuration reloaded: \(counts(config))"
    }

    /// The settings a save changed although the file had changed them too
    /// (FR-003, FR-004); nil without one.
    public static func conflicts(_ names: some Collection<String>) -> String? {
        list(names).map { "changed in the file and in settings, kept the settings value: \($0)" }
    }

    /// The settings an undo left as the file has them (FR-005); nil without
    /// one.
    public static func notReverted(_ names: some Collection<String>) -> String? {
        list(names).map { "not reverted by undo, changed in the file since: \($0)" }
    }

    private static func counts(_ config: Configuration) -> String {
        "\(config.accounts.count) account(s), \(config.groups.count) group(s)"
    }

    private static let maximumNames = 20
    /// Longer than a load note's, so the id of an account (a UUID) is whole.
    private static let maximumNameLength = 64

    private static func list(_ names: some Collection<String>) -> String? {
        guard !names.isEmpty else { return nil }
        let shown = names.sorted().prefix(maximumNames).map { Configuration.clipped($0, limit: maximumNameLength) }.joined(separator: ", ")
        return names.count > maximumNames ? "\(shown) and \(names.count - maximumNames) more" : shown
    }
}
