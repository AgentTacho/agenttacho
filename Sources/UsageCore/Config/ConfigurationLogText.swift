import Foundation

/// The `config` lines of the diagnostic log about Settings, Undo and hand
/// edits (spec 050 contracts/log-lines.md). They name keys, ids and models,
/// never a setting's value other than the display direction (FR-021).
public enum ConfigurationLogText {
    /// A save from Settings (FR-018). `refresh` is the refresh it causes,
    /// nil when it only changes what is shown.
    static func saved(_ config: Configuration, refresh: RefreshTrigger?) -> String {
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
    static func conflicts(_ names: some Collection<String>) -> String? {
        list(names).map { "changed in the file and in settings, kept the settings value: \($0)" }
    }

    /// The settings an undo left as the file has them (FR-005); nil without
    /// one.
    static func notReverted(_ names: some Collection<String>) -> String? {
        list(names).map { "not reverted by undo, changed in the file since: \($0)" }
    }

    /// The lines of an applied change, in order. What an undo kept is told
    /// even when the file already held the result; the conflicts and the
    /// save only when it was written (FR-003, FR-005, FR-018).
    public static func lines(for result: SettingsResult, refresh: RefreshTrigger?) -> [String] {
        let saved = result.written ? [conflicts(result.conflicts), saved(result.configuration, refresh: refresh)] : []
        return ([notReverted(result.notReverted)] + saved).compactMap { $0 }
    }

    /// A change that could not be applied and is lost with the Settings
    /// window (spec 050, edge case "The file is broken when the Settings
    /// window closes"). It names the kind of problem only, since a message
    /// can hold a setting's value (FR-021).
    public static func droppedWithWindow(_ error: any Error) -> String {
        "settings change not applied, dropped with the window: "
            + ((error as? ConfigurationError).map { "\($0.kind)" } ?? "write failed")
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
