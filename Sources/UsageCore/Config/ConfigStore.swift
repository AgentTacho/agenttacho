import Foundation

/// What the Settings window asks the store to write (spec 050 FR-001,
/// data-model.md "SettingsChange and SettingsResult").
public struct SettingsChange: Equatable, Sendable {
    /// Undone steps that are not in the file yet, oldest first (FR-005).
    public var undos: [UndoStep]
    /// What the window showed before the user's edit.
    public var base: Configuration
    /// What the window shows now.
    public var window: Configuration
    /// `base` is the placeholder configuration (FR-004).
    public var baseIsPlaceholder: Bool
    /// Conflicts found while a hand edit was taken over into the window,
    /// logged by the save that applies them (FR-004).
    public var carriedConflicts: Set<String>

    public init(undos: [UndoStep] = [], base: Configuration, window: Configuration,
                baseIsPlaceholder: Bool = false, carriedConflicts: Set<String> = []) {
        self.undos = undos
        self.base = base
        self.window = window
        self.baseIsPlaceholder = baseIsPlaceholder
        self.carriedConflicts = carriedConflicts
    }
}

/// What applying a `SettingsChange` did.
public struct SettingsResult: Equatable, Sendable {
    /// The file's configuration with the undos merged in: what an undo of
    /// this change goes back to (research R2).
    public let before: Configuration
    /// The configuration in effect now, written or already in the file.
    public let configuration: Configuration
    /// Settings changed in the file and in the window, sorted (FR-003).
    public let conflicts: [String]
    /// Settings an undo left as the file has them, sorted (FR-005).
    public let notReverted: [String]
    /// False when the file already held the result.
    public let written: Bool

    public init(before: Configuration, configuration: Configuration, conflicts: [String], notReverted: [String], written: Bool) {
        self.before = before
        self.configuration = configuration
        self.conflicts = conflicts
        self.notReverted = notReverted
        self.written = written
    }
}

/// When the login item is brought in line with the configuration: once per
/// launch, at the first refresh that runs on the user's configuration. On
/// the placeholder it stays as it is, since that one only stands in for a
/// broken file (spec 050 FR-007).
public struct LoginItemReconciliation: Sendable {
    private var isDone = false

    public init() {}

    /// True exactly once, for the first refresh result (not the early one
    /// from saved values) with a valid file.
    public mutating func isDue(isPreliminary: Bool, isPlaceholder: Bool) -> Bool {
        guard !isDone, !isPreliminary, !isPlaceholder else { return false }
        isDone = true
        return true
    }
}

/// Loads and saves the configuration file, keeping the last valid
/// configuration when the file on disk is broken (FR-033).
public final class ConfigStore: @unchecked Sendable {
    public let fileURL: URL
    private let makeDefaultConfiguration: @Sendable () -> Configuration
    private let lock = NSLock()

    private var lastValid: Configuration?
    private var lastError: ConfigurationError?
    /// The bytes last read successfully or written, so a forced read of an
    /// unchanged file neither decodes it nor hands out its notes again
    /// (spec 050 research R4).
    private var lastBytes: Data?
    private var loadedModificationDate: Date?
    /// The file the date belongs to: a symbolic link may point elsewhere
    /// since (spec 050 FR-001).
    private var loadedPath: String?
    /// True while the default stands in for a file that was already broken
    /// at launch (spec 050 FR-007, research R5).
    private var isPlaceholder = false
    /// True when the last read found nothing at the path.
    private var isMissing = false
    /// Notes of the most recent successful file read, not yet handed out
    /// (spec 012 FR-003).
    private var pendingLoadNotes: [String] = []
    /// The line of a reload that is not handed out yet, kept when another
    /// read follows (spec 050 FR-017).
    private var pendingReloadNote: String?
    /// True from a broken file until the next successful read or write.
    private var wasBroken = false

    public init(fileURL: URL, makeDefault: @escaping @Sendable () -> Configuration = { Configuration.default }) {
        self.fileURL = fileURL
        self.makeDefaultConfiguration = makeDefault
    }

    /// The last valid configuration, or the default when nothing was loaded yet.
    public var current: Configuration {
        lock.lock(); defer { lock.unlock() }
        return lastValid ?? Configuration.default
    }

    /// The configuration in effect, and whether it only stands in for a
    /// file that was broken at launch and has not been read successfully
    /// since (spec 050 FR-007, "placeholder configuration").
    public struct State: Equatable, Sendable {
        public var configuration: Configuration
        public var isPlaceholder: Bool

        public init(configuration: Configuration, isPlaceholder: Bool) {
            self.configuration = configuration
            self.isPlaceholder = isPlaceholder
        }
    }

    /// `current` together with the placeholder flag, read under one lock
    /// (spec 050 research R5).
    public var state: State {
        lock.lock(); defer { lock.unlock() }
        return State(configuration: lastValid ?? Configuration.default, isPlaceholder: isPlaceholder)
    }

    /// Returns the last valid configuration plus the error of the most recent
    /// failed read, if any. Re-reads the file only when its modification date
    /// changed or the last read failed (spec 050 FR-006). Creates the default
    /// file when none exists (FR-034).
    public func load() -> (Configuration, ConfigurationError?) {
        lock.lock(); defer { lock.unlock() }
        return loadLocked()
    }

    /// Applies `change` to the configuration on disk and saves the result,
    /// in one step under the store's lock: a hand edit made since the last
    /// read is kept, and a broken file, or one gone missing after a load,
    /// is never written over (its read error is thrown). Before any load a
    /// missing file is created with the default first, as `load()` does.
    /// Returns the saved configuration, or nil when `change` leaves it as it
    /// is and nothing is written (spec 027 FR-010, FR-011). `change` runs
    /// under the lock and must not call into the store.
    public func update(_ change: (Configuration) -> Configuration) throws -> Configuration? {
        lock.lock(); defer { lock.unlock() }
        let (config, error) = loadLocked(force: true)
        if let error { throw error }
        let updated = change(config)
        guard updated != config else { return nil }
        try updated.validate()
        try write(updated)
        return updated
    }

    /// Applies a change made in the Settings window to the configuration in
    /// the file at this moment, in one step under the store's lock (spec 050
    /// FR-001, data-model.md "File states"):
    /// - a broken file is never written, its read error is thrown (FR-006);
    /// - a file deleted since a valid one was read or written, or whose
    ///   default could not be written, is written again from the last valid
    ///   configuration; after the placeholder it is refused;
    /// - waiting undos are reverted first, the file's changes winning
    ///   (FR-005), then the window's change is merged in, the window winning
    ///   (FR-003);
    /// - the result must pass the checks for saving (spec 038 FR-008) and
    ///   may not leave a directory field newly blank on a shared default
    ///   (spec 034 FR-006a).
    public func applySettings(_ change: SettingsChange) throws -> SettingsResult {
        lock.lock(); defer { lock.unlock() }
        let (file, error) = loadLocked(force: true)
        if let error, !isMissing || isPlaceholder { throw error }

        var before = file
        var notReverted = Set<String>()
        for step in change.undos {
            let reverted = ConfigurationMerge.merge(base: step.after, window: step.before, file: before, policy: .fileWins)
            before = reverted.configuration
            notReverted.formUnion(reverted.conflicts)
        }
        var (base, window) = (change.base, change.window)
        if change.baseIsPlaceholder {
            (base, window) = ConfigurationMerge.droppingPlaceholder(base: base, window: window)
        }
        let merged = ConfigurationMerge.merge(base: base, window: window, file: before, policy: .windowWins)
        let result = merged.configuration
        let conflicts = change.carriedConflicts.union(merged.conflicts).sorted()

        let writes = isMissing || !ConfigurationMerge.isSame(result, file)
        if writes {
            try result.checkNoNewSharedDefault(comparedTo: [file] + change.undos.map(\.before))
            try result.validateForSaving()
            try write(result)
        } else {
            // The same in the file; the window may know unstored values.
            lastValid = result
        }
        return SettingsResult(before: before, configuration: result, conflicts: conflicts, notReverted: notReverted.sorted(), written: writes)
    }

    /// Reads the file when needed (spec 050 research R4). Without `force`
    /// an unchanged modification date is enough to keep the configuration,
    /// but only after a successful read. With `force` the bytes are always
    /// read; bytes that are known already change nothing but the date.
    private func loadLocked(force: Bool = false) -> (Configuration, ConfigurationError?) {
        let url: URL
        switch locate() {
        case .missing: return missingLocked()
        case .broken(let error): return failedLocked(error)
        case .file(let target): url = target
        }

        let modificationDate = Self.modificationDate(of: url)
        // Attribute round trips through the file system can lose sub-microsecond
        // precision, so compare with a small tolerance instead of exact equality.
        if !force, lastError == nil, let lastValid, loadedPath == url.path,
           let loaded = loadedModificationDate, let current = modificationDate,
           abs(loaded.timeIntervalSinceReferenceDate - current.timeIntervalSinceReferenceDate) < 0.0001 {
            return (lastValid, nil)
        }

        do {
            let data = try Data(contentsOf: url)
            if force, lastError == nil, let lastValid, data == lastBytes {
                loadedModificationDate = modificationDate
                loadedPath = url.path
                return (lastValid, nil)
            }
            let notes = ConfigurationLoadNotes()
            let decoder = JSONDecoder()
            decoder.userInfo[ConfigurationLoadNotes.userInfoKey] = notes
            var config = try decoder.decode(Configuration.self, from: data)
            try config.validate()
            if let lastValid {
                config = ConfigurationMerge.keepingUnstoredValues(of: lastValid, in: config)
            }
            // Another content in effect, or valid again after a broken file;
            // the first load is no reload (spec 050 FR-017).
            if let lastValid, wasBroken || !ConfigurationMerge.isSame(config, lastValid) {
                pendingReloadNote = ConfigurationLogText.reloaded(config)
            }
            // Kept only when the whole file decodes and validates (spec 012 FR-003).
            pendingLoadNotes = notes.notes
            accept(config, bytes: data, date: modificationDate, path: url.path)
            return (config, nil)
        } catch let error as ConfigurationError {
            return failedLocked(error)
        } catch let error as DecodingError {
            return failedLocked(ConfigurationError(kind: .decoding, message: "Configuration file could not be decoded: \(Self.describe(error))"))
        } catch {
            return failedLocked(ConfigurationError(kind: .io, message: "Configuration file could not be read: \(error.localizedDescription)"))
        }
    }

    /// Nothing at the path: the default is created before any load, and
    /// afterwards the last valid configuration is kept (FR-034).
    private func missingLocked() -> (Configuration, ConfigurationError?) {
        isMissing = true
        if let lastValid {
            lastError = ConfigurationError(kind: .io, message: "Configuration file \(fileURL.path) is missing; keeping the last valid configuration.")
            return (lastValid, lastError)
        }
        let config = makeDefaultConfiguration()
        lastValid = config
        do {
            try write(config)
        } catch let error as ConfigurationError {
            lastError = error
        } catch {
            lastError = ConfigurationError(kind: .io, message: "Could not write default configuration: \(error.localizedDescription)")
        }
        return (config, lastError)
    }

    /// A broken file: the last valid configuration stays in effect, or the
    /// placeholder when there is none (spec 050 FR-006, FR-007).
    private func failedLocked(_ error: ConfigurationError) -> (Configuration, ConfigurationError?) {
        lastError = error
        isMissing = false
        wasBroken = true
        if let lastValid { return (lastValid, error) }
        let config = makeDefaultConfiguration()
        lastValid = config
        isPlaceholder = true
        return (config, error)
    }

    /// Takes over what the file holds after a successful read or write.
    private func accept(_ config: Configuration, bytes: Data, date: Date?, path: String) {
        lastValid = config
        lastError = nil
        lastBytes = bytes
        loadedModificationDate = date
        loadedPath = path
        isPlaceholder = false
        isMissing = false
        wasBroken = false
    }

    /// What is at the configuration path (spec 050 data-model.md "File
    /// states").
    private enum Location {
        case missing
        case broken(ConfigurationError)
        /// The file itself, or the target of a symbolic link.
        case file(URL)
    }

    /// Follows a symbolic link to its target; a link without a target is a
    /// broken file, not a missing one (spec 050, Terms, FR-001).
    private func locate() -> Location {
        let target = linkTarget()
        if FileManager.default.fileExists(atPath: target.path) { return .file(target) }
        var info = stat()
        if lstat(fileURL.path, &info) != 0 {
            // Anything but "no such file" hides whether there is one.
            guard errno == ENOENT || errno == ENOTDIR else {
                let reason = String(cString: strerror(errno))
                return .broken(ConfigurationError(kind: .io, message: "Configuration file could not be read: \(reason)"))
            }
            return .missing
        }
        return .broken(ConfigurationError(kind: .io, message: "Configuration file \(fileURL.path) is a symbolic link whose target does not exist."))
    }

    /// The path behind any chain of symbolic links, or the file's own path.
    /// The parts of a relative link are left to the file system to resolve.
    private func linkTarget() -> URL {
        var path = fileURL.path
        for _ in 0..<32 {
            guard let next = try? FileManager.default.destinationOfSymbolicLink(atPath: path) else { break }
            path = next.hasPrefix("/") ? next : (path as NSString).deletingLastPathComponent + "/" + next
        }
        return URL(fileURLWithPath: path)
    }

    private static func modificationDate(of url: URL) -> Date? {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.modificationDate] as? Date) ?? nil
    }

    /// Returns and clears the notes of the most recent file read, for
    /// example an unknown level color (spec 012 FR-003), after the line that
    /// a changed file was taken over (spec 050 FR-017). Each read's notes
    /// are handed out once.
    public func takeLoadNotes() -> [String] {
        lock.lock(); defer { lock.unlock() }
        defer {
            pendingLoadNotes = []
            pendingReloadNote = nil
        }
        return (pendingReloadNote.map { [$0] } ?? []) + pendingLoadNotes
    }

    /// Validates for saving, which also refuses an invalid regex (spec 038
    /// FR-008), then writes the configuration atomically with the known keys
    /// only.
    public func save(_ config: Configuration) throws {
        try config.validateForSaving()
        lock.lock(); defer { lock.unlock() }
        try write(config)
    }

    /// Writes the configuration atomically and takes it over. Behind a
    /// symbolic link the target is written and the link stays (spec 050
    /// FR-001).
    private func write(_ config: Configuration) throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try encoder.encode(config)
        let target = linkTarget()
        try FileManager.default.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        accept(config, bytes: data, date: Self.modificationDate(of: target), path: target.path)
    }

    /// The FR-034 default: refresh 300 s, Monday 00:00 fallback, and one
    /// subscription account with the Claude icon when the default keychain
    /// item exists (spec 004 FR-002, research R9).
    public static func makeDefault(hasDefaultCredentials: Bool) -> Configuration {
        var config = Configuration()
        if hasDefaultCredentials {
            config.accounts = [
                Account(icon: IconDefaults.subscription, displayName: "Claude Max",
                        kind: .subscription(SubscriptionSettings(credentialDirectory: Paths.defaultClaudeDirectory,
                                                                 shownInBar: true, thresholds: [80, 100])))
            ]
        }
        return config
    }

    private static func describe(_ error: DecodingError) -> String {
        switch error {
        case .typeMismatch(let type, let context):
            return "expected \(type) at \(path(context)): \(context.debugDescription)"
        case .valueNotFound(let type, let context):
            return "missing \(type) at \(path(context))"
        case .keyNotFound(let key, let context):
            return "missing key \"\(key.stringValue)\" at \(path(context))"
        case .dataCorrupted(let context):
            return context.debugDescription.isEmpty ? "invalid JSON" : context.debugDescription
        @unknown default:
            return String(describing: error)
        }
    }

    private static func path(_ context: DecodingError.Context) -> String {
        let p = context.codingPath.map { $0.intValue.map { "[\($0)]" } ?? $0.stringValue }.joined(separator: ".")
        return p.isEmpty ? "root" : p
    }
}
