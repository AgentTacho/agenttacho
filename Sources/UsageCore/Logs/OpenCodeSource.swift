import Foundation
import SQLite3

/// `UsageSource` over OpenCode's local database (spec 006 FR-001 to FR-010,
/// research R6). Reads `<dataDir>/opencode.db` read-only for the default
/// data directory and every configured extra one. Each database is read in
/// its own layout, v1 or 2.x, detected per database with the table-kind
/// check (spec 047 FR-001).
///
/// Each completed assistant message is one record, keyed by message id, so a
/// later update replaces its record (FR-009). After the first read only rows
/// with a newer `time_updated` are read, except tracked rows without a
/// completion time, which are re-selected until they complete (FR-004). A
/// busy, locked or unreadable database never throws: its previous records
/// are kept and reported stale (FR-005).
public actor OpenCodeSource: WindowSensitiveSource {
    public static let sourceName = "opencode"
    public nonisolated let name = OpenCodeSource.sourceName
    /// The database file inside an OpenCode data directory.
    public static let databaseFileName = "opencode.db"
    /// Upper bound for waiting on a lock held by OpenCode (plan Global Constraints).
    static let busyTimeoutMilliseconds: Int32 = 250
    /// Rows updated up to this long before the window start are still read,
    /// in case a row's update time trails its completion time.
    static let readMarginMilliseconds: Int64 = 3_600_000

    /// One stored message: the raw record and its JSON for custom markers.
    struct StoredMessage {
        var raw: RawUsageRecord
        var line: String
        var record: UsageRecord
        /// The row's `time_updated` (ms since 1970): the deletion proxy
        /// only prunes records whose row its live-id query covered
        /// (spec 047 FR-004).
        var rowTimeUpdated: Int64
        /// Set when a condition sat out or timed out while the record was
        /// attributed: the next refresh attributes it again, once more
        /// unless the time-out happened on this message (spec 038 FR-007,
        /// SC-005).
        var reattribute = false
    }

    /// Per-database state, keyed by the canonical database path.
    struct DatabaseState {
        /// Highest `time_updated` read so far (ms since 1970). Rows at the
        /// watermark are read again, minus the ids already read at it, so a
        /// row committed later in the same millisecond is not missed.
        var watermark: Int64 = 0
        var idsAtWatermark: Set<String> = []
        var messages: [String: StoredMessage] = [:]
        /// The layout detected at the last read (spec 047 FR-003): nil
        /// before the first read; a change between reads resets the whole
        /// state, so the database is read as new.
        var layout: Layout?
        /// Message ids of rows seen without a completion time: re-selected
        /// by id on every later refresh, whatever the watermark, until the
        /// row completes or disappears (spec 047 FR-004).
        var incompleteIds: Set<String> = []
        /// Size and modification date of the database and its `-wal` file
        /// at the last read of a wildcard match; an unchanged match is not
        /// opened again (spec 035 FR-005).
        var stamp: [FileStamp?]?
    }

    struct FileStamp: Equatable {
        let size: Int
        let modified: Date
    }

    /// The database and, when present, its `-wal` file can be read.
    static func isReadable(database path: String) -> Bool {
        let fm = FileManager.default
        let wal = path + "-wal"
        return fm.isReadableFile(atPath: path) && (!fm.fileExists(atPath: wal) || fm.isReadableFile(atPath: wal))
    }

    static func stamp(of dbPath: String) -> [FileStamp?] {
        [dbPath, dbPath + "-wal"].map { path in
            guard let attributes = try? FileManager.default.attributesOfItem(atPath: path),
                  let size = attributes[.size] as? Int, let modified = attributes[.modificationDate] as? Date else { return nil }
            return FileStamp(size: size, modified: modified)
        }
    }

    private let paths: Paths
    private let log: DiagnosticLog?
    private let builtInPrices: PriceTable
    private let importedPrices: ImportedPriceStore?
    private let projects: ProjectResolver
    private let fileSystem: any DirectoryFileSystem
    /// When a capped wildcard entry is logged (spec 035 FR-005).
    private var capLog = WildcardCapLog()

    private var databases: [String: DatabaseState] = [:]
    private var attributionFingerprint: String?
    /// Slow regex values and given-up rules from the last refresh (spec
    /// 038 FR-007, SC-005).
    private var matchMemory = MatchMemory()
    /// True when a stored message waits to be attributed again after a
    /// condition sat out (spec 038 FR-007).
    var reattributeNext: Bool {
        databases.values.contains { $0.messages.values.contains { $0.reattribute } }
    }
    private var priceTable: PriceTable?
    private var lastWindowStart: Date?

    /// Rows read from all databases by the last `collect` (for tests and the log).
    public private(set) var lastRowsRead = 0

    /// `importedPrices` supplies the imported layer of the price table; its
    /// current value is read on every refresh, as for `SessionLogSource`.
    public init(paths: Paths = Paths(), log: DiagnosticLog? = nil, builtInPrices: PriceTable? = nil,
                importedPrices: ImportedPriceStore? = nil, projectResolver: ProjectResolver? = nil,
                fileSystem: any DirectoryFileSystem = LocalDirectoryFileSystem()) throws {
        self.paths = paths
        self.log = log
        self.builtInPrices = try builtInPrices ?? PriceTable.builtIn()
        self.importedPrices = importedPrices
        // Missing directories outside this home folder count as foreign
        // (spec 051 FR-004).
        self.projects = projectResolver ?? ProjectResolver(home: paths.home.path)
        self.fileSystem = fileSystem
    }

    /// A configured data directory: expanded path, whether it is the
    /// default location (skipped silently when missing, FR-002), and the
    /// wildcard entry that matched it (skipped silently without an
    /// `opencode.db`, spec 035 FR-013) with the origin label of the match
    /// (spec 051 FR-009).
    public struct Location: Equatable, Sendable {
        public let directory: String
        public let isDefault: Bool
        /// The entry whose `*` matched this directory first in
        /// configuration order; nil for the default and literal entries.
        public let wildcardEntry: String?
        /// The folder names the entry's `*` segments matched (spec 051
        /// FR-009); nil unless a wildcard entry matched.
        public let originLabel: String?
        public var isWildcardMatch: Bool { wildcardEntry != nil }

        public init(directory: String, isDefault: Bool, wildcardEntry: String? = nil, originLabel: String? = nil) {
            self.directory = directory
            self.isDefault = isDefault
            self.wildcardEntry = wildcardEntry
            self.originLabel = originLabel
        }
    }

    /// The default directory plus configured extra directories, expanded and
    /// deduplicated by path (FR-003). An entry with `*` adds the folders it
    /// matches at this moment, in path order, at most 100 (spec 035 FR-004,
    /// FR-005, FR-013).
    public nonisolated func directories(for configuration: Configuration) -> [Location] {
        resolve(configuration).locations
    }

    private nonisolated func resolve(_ configuration: Configuration) -> (locations: [Location], wildcards: [WildcardReport]) {
        var index: [String: Int] = [:]
        var canonicalSeen = Set<String>()
        var result: [Location] = []
        var wildcards: [WildcardReport] = []
        let defaultDirectory = paths.expand(Paths.defaultOpenCodeDirectory)
        let expander = WildcardExpander(paths: paths, fileSystem: fileSystem)
        let entries = [Paths.defaultOpenCodeDirectory] + configuration.openCodeDirectories
        // Literal locations first, so a literal entry that a wildcard also
        // matches keeps its spec 006 problem reports wherever it is listed
        // (spec 035 FR-013).
        for dir in entries where !dir.contains("*") {
            let expanded = paths.expand(dir)
            guard index[expanded] == nil else { continue }
            index[expanded] = result.count
            canonicalSeen.insert(fileSystem.canonicalPath(expanded))
            result.append(Location(directory: expanded, isDefault: expanded == defaultDirectory))
        }
        var expansions: [String: WildcardExpansion] = [:]
        for dir in entries where dir.contains("*") && expansions[dir] == nil {
            let expansion = expander.expand(dir)
            expansions[dir] = expansion
            wildcards.append(WildcardReport(expansion))
            // A match that is another spelling of a location already listed
            // adds nothing (spec 035 FR-013: each database read once).
            for (path, canonical) in zip(expansion.paths, expansion.canonicalPaths)
            where index[path] == nil && canonicalSeen.insert(canonical).inserted {
                index[path] = result.count
                result.append(Location(directory: path, isDefault: false, wildcardEntry: dir,
                                       originLabel: OriginLabel.label(entry: dir, path: path, paths: paths)))
            }
        }
        return (result, wildcards)
    }

    /// All stored raw records by message id (for tests).
    var rawRecords: [String: RawUsageRecord] {
        var result: [String: RawUsageRecord] = [:]
        for state in databases.values {
            for (id, message) in state.messages { result[id] = message.raw }
        }
        return result
    }

    public func collect(context: RefreshContext) async throws -> SourceOutput {
        let started = Date()
        let configuration = context.configuration
        let window = context.window
        let pricer = PriceTable.effective(builtIn: builtInPrices, imported: importedPrices?.current ?? .empty,
                                          overrides: configuration.priceOverrides)
        let attributor = Attributor(configuration: configuration, paths: paths, matchMemory: matchMemory)

        // The collection start moved earlier: pruned records would be missing
        // and unchanged rows would not be read again, so start over (FR-023).
        if let previous = lastWindowStart, window.start < previous {
            databases = [:]
        }
        lastWindowStart = window.start

        // Rules or prices changed: re-attribute and re-price what is stored,
        // without reading rows again (as `LogIndex` does).
        let rulesChanged = attributionFingerprint.map { $0 != attributor.fingerprint } ?? false
        let pricesChanged = priceTable.map { $0 != pricer } ?? false
        attributionFingerprint = attributor.fingerprint
        priceTable = pricer

        var issues: [String] = []
        var stale = false
        var rowsRead = 0
        var present = Set<String>()
        /// Per database read, the location that read it, for the origin
        /// labels and the wildcard lines (spec 051 FR-009, FR-010).
        var locationByKey: [String: Location] = [:]

        let resolved = resolve(configuration)
        for report in resolved.wildcards {
            for message in report.listingMessages {
                log?.append(source: name, message: message.text, level: message.level)
            }
        }
        for message in capLog.messages(for: resolved.wildcards, configuration: configuration) {
            log?.append(source: name, message: message.text, level: message.level)
        }

        // Retries first, of every database, as in `LogIndex`: a message a
        // condition sat out on in the last refresh is attributed again
        // before any database's new rows, so a time-out in new rows cannot
        // make the condition sit out for a retry, and a retry that times out
        // gives the condition up (spec 038 FR-007, SC-005). After a rule
        // change every message is attributed again below instead.
        var retried: [String: Set<String>] = [:]
        if !rulesChanged {
            for location in resolved.locations {
                let key = Attributor.canonical((location.directory as NSString).appendingPathComponent(Self.databaseFileName))
                guard retried[key] == nil, var state = databases[key] else { continue }
                var ids = Set<String>()
                for (id, message) in state.messages where message.reattribute {
                    let tracked = attributor.tracking(retry: true) {
                        makeRecord(message.raw, line: message.line, location: location.directory, attributor: attributor, pricer: pricer)
                    }
                    state.messages[id]?.record = tracked.result
                    state.messages[id]?.reattribute = tracked.reattribute
                    ids.insert(id)
                }
                retried[key] = ids
                databases[key] = state
            }
        }

        for location in resolved.locations {
            let dbPath = (location.directory as NSString).appendingPathComponent(Self.databaseFileName)
            var isDirectory: ObjCBool = false
            // A matched folder without a database, or one that vanished
            // during the refresh, adds nothing (spec 035 FR-013).
            if location.isWildcardMatch && !FileManager.default.fileExists(atPath: dbPath) { continue }
            guard FileManager.default.fileExists(atPath: location.directory, isDirectory: &isDirectory), isDirectory.boolValue else {
                if location.isDefault {
                    log?.append(source: name, message: "\(location.directory): skipped, OpenCode not installed", level: .info)
                } else {
                    issues.append("OpenCode: data directory not found: \(location.directory)")
                    log?.append(source: name, message: "\(location.directory): error: data directory not found", level: .error)
                }
                continue
            }
            guard FileManager.default.fileExists(atPath: dbPath) else {
                if location.isDefault {
                    log?.append(source: name, message: "\(location.directory): skipped, no \(Self.databaseFileName)", level: .info)
                } else {
                    issues.append("OpenCode: no \(Self.databaseFileName) in \(location.directory)")
                    log?.append(source: name, message: "\(location.directory): error: no \(Self.databaseFileName)", level: .error)
                }
                continue
            }
            let key = Attributor.canonical(dbPath)
            // A matched folder, often a copy of a sandbox, is read only below
            // itself: an `opencode.db` link that leads elsewhere is skipped
            // (spec 035 FR-006, FR-009).
            if location.isWildcardMatch {
                let folder = Attributor.canonical(location.directory)
                guard key.hasPrefix(folder == "/" ? "/" : folder + "/") else {
                    log?.append(source: name, message: "\(location.directory): skipped, \(Self.databaseFileName) is a link outside the directory", level: .warning)
                    continue
                }
            }
            // Two configured paths to the same database: read it once (FR-003).
            guard present.insert(key).inserted else {
                log?.append(source: name, message: "\(location.directory): skipped, same database as an earlier location", level: .info)
                continue
            }
            locationByKey[key] = location

            var state = databases[key] ?? DatabaseState()
            // Rules or prices changed: every message not retried above is
            // attributed again; after a rule change a sat-out message is
            // new to the new rules, not a retry (spec 038 FR-007).
            let done = retried[key] ?? []
            for (id, message) in state.messages where (rulesChanged || pricesChanged || message.reattribute) && !done.contains(id) {
                let tracked = attributor.tracking(retry: false) {
                    makeRecord(message.raw, line: message.line, location: location.directory, attributor: attributor, pricer: pricer)
                }
                state.messages[id]?.record = tracked.result
                state.messages[id]?.reattribute = tracked.reattribute
            }
            // An unchanged wildcard match is not opened again, so up to 100
            // copied sandbox databases cost one stat each per refresh (spec
            // 035 FR-005). The stamp is taken before reading, so a write
            // during the read is picked up next time. `key` is the resolved
            // path: a link's own size and date never change, and SQLite
            // keeps the `-wal` file next to the real database.
            let stamp = location.isWildcardMatch ? Self.stamp(of: key) : nil
            // A database or `-wal` file that lost its read access keeps its
            // stamp, so it goes through the read below and its error
            // handling (FR-013).
            if let stamp, state.stamp == stamp, Self.isReadable(database: key) {
                state.messages = state.messages.filter { $0.value.raw.timestamp >= window.start }
                log?.append(source: name, message: "\(dbPath): \(state.messages.count) record(s) in window, unchanged", level: .info)
                databases[key] = state
                continue
            }
            state.stamp = nil
            do {
                let windowStartMs = Int64((window.start.timeIntervalSince1970 * 1000).rounded(.down))
                // A row is updated no earlier than it completed, so rows
                // updated before the window start hold no usage inside it:
                // the first read covers the window (with a margin), not the
                // whole history. Records outside the window are pruned below.
                // The live-id query covers the same band the rows query
                // re-reads (window start minus the re-read margin), so a
                // record whose row was last updated inside that band is
                // provably deleted when it is absent from the result
                // (spec 047 FR-003); a record below the band keeps
                // counting, because its absence there proves nothing
                // (spec 047 FR-004).
                let liveSinceMs = state.messages.isEmpty ? nil : windowStartMs - Self.readMarginMilliseconds
                let read = try Self.readRows(path: dbPath, previousLayout: state.layout, watermark: state.watermark,
                                             windowStartMs: windowStartMs, liveSince: liveSinceMs,
                                             incompleteIds: state.incompleteIds)
                if read.layoutChanged {
                    // spec 047 FR-003: the database changed its layout since its
                    // last read: the whole state resets and it is read as
                    // new, so an in-place upgrade that rewrites ids or
                    // `time_updated` values loses nothing a first read
                    // would find.
                    state = DatabaseState()
                    log?.append(source: name, message: "\(dbPath): layout changed to \(read.layout == .v1 ? "v1" : "2.x"), state reset, read as new", level: .info)
                }
                state.layout = read.layout
                // The ids the incomplete query actually looked for: after a
                // layout reset it looked for none, so the subtraction below
                // cannot evict ids the new layout's rows just added (spec 047
                // FR-003, FR-004).
                let queriedIncomplete = state.incompleteIds
                // Messages deleted in OpenCode (for example with their
                // session) stop counting ("Harness removed" edge case). A
                // record whose row was last updated before `liveSince` was
                // never in the live query's range, so its absence there
                // proves nothing: a message that completed without a
                // `time_updated` bump keeps counting (spec 047 FR-004).
                if let live = read.liveIds, let coveredFrom = liveSinceMs {
                    state.messages = state.messages.filter { live.contains($0.key) || $0.value.rowTimeUpdated < coveredFrom }
                }
                // A row is the truth: a record is stored for a completed
                // assistant message, dropped for anything else, and an
                // incomplete row joins the re-examined ids (spec 047 FR-004).
                func store(_ row: Row) {
                    switch Self.parse(row, layout: read.layout) {
                    case .record(let raw):
                        let tracked = attributor.tracking(retry: false) {
                            makeRecord(raw, line: row.data, location: location.directory, attributor: attributor, pricer: pricer)
                        }
                        state.messages[row.id] = StoredMessage(raw: raw, line: row.data, record: tracked.result,
                                                               rowTimeUpdated: row.timeUpdated, reattribute: tracked.reattribute)
                        state.incompleteIds.remove(row.id)
                    case .incomplete:
                        state.messages[row.id] = nil
                        state.incompleteIds.insert(row.id)
                    case .notUsage:
                        state.messages[row.id] = nil
                        state.incompleteIds.remove(row.id)
                    }
                }
                var rowCount = 0
                var processed = Set<String>()
                for row in read.rows {
                    if row.timeUpdated == state.watermark && state.idsAtWatermark.contains(row.id) { continue }
                    processed.insert(row.id)
                    rowCount += 1
                    if row.timeUpdated > state.watermark {
                        state.watermark = row.timeUpdated
                        state.idsAtWatermark = [row.id]
                    } else if row.timeUpdated == state.watermark {
                        state.idsAtWatermark.insert(row.id)
                    }
                    store(row)
                }
                // spec 047 FR-004: the tracked ids are re-examined whatever the
                // watermark, so counting never depends on a `time_updated`
                // bump on completion. A row already processed above is not
                // handled twice.
                for row in read.incompleteRows where !processed.contains(row.id) {
                    rowCount += 1
                    store(row)
                }
                // A deleted incomplete row leaves the set (spec 047 FR-004).
                let foundIncomplete = Set(read.incompleteRows.map(\.id))
                state.incompleteIds.subtract(queriedIncomplete.subtracting(foundIncomplete))
                rowsRead += rowCount
                state.messages = state.messages.filter { $0.value.raw.timestamp >= window.start }
                log?.append(source: name, message: "\(dbPath): \(state.messages.count) record(s) in window, \(rowCount) row(s) read", level: .info)
                state.stamp = stamp
            } catch {
                // FR-005: keep the previous records, marked stale.
                state.messages = state.messages.filter { $0.value.raw.timestamp >= window.start }
                stale = true
                issues.append("OpenCode: \(dbPath): \(error)")
                log?.append(source: name, message: "\(dbPath): error: \(error), keeping \(state.messages.count) previous record(s)", level: .error)
            }
            databases[key] = state
        }
        matchMemory = attributor.matchMemory
        for account in attributor.drainSitOutAccounts() {
            let message = Attributor.sitOutLogLine(account: account)
            log?.append(source: name, message: message.text, level: message.level)
        }
        // A database that disappeared takes its records with it.
        databases = databases.filter { present.contains($0.key) }
        lastRowsRead = rowsRead

        // Records of a wildcard match carry its origin label; the stored
        // records stay unlabeled, so a label follows the current
        // configuration (spec 051 FR-009).
        let records = databases.keys.sorted().flatMap { key in
            let label = locationByKey[key]?.originLabel
            return databases[key]!.messages.values.map { message in
                var record = message.record
                record.originLabel = label
                return record
            }.sorted {
                $0.timestamp != $1.timestamp ? $0.timestamp < $1.timestamp : $0.messageId < $1.messageId
            }
        }
        // One line per wildcard entry with the origins that had records in
        // the window (spec 051 FR-010, as spec 035 FR-016 for the other
        // harnesses).
        for report in resolved.wildcards {
            let labels = locationByKey
                .filter { $0.value.wildcardEntry == report.entry && !(databases[$0.key]?.messages.isEmpty ?? true) }
                .compactMap { $0.value.originLabel }
            log?.append(source: name, message: "wildcard \"\(report.entry)\": \(report.matched) folder(s) matched"
                        + OriginLabel.logSuffix(labels), level: .info)
        }
        let notes = projects.drainNotes()
        if !notes.isEmpty {
            let message = SessionLogSource.summarizeProjectNotes(notes)
            log?.append(source: name, message: message.text, level: message.level)
        }
        log?.append(source: name, message: String(format: "%ld record(s) since collection start, %ld row(s) read, %.3f s",
                                                  records.count, rowsRead, Date().timeIntervalSince(started)), level: .info)
        return .recordBatch(RecordBatch(records: records, issues: issues, staleHarnesses: stale ? [.openCode] : []))
    }

    public func resetForEarlierWindow() {
        databases = [:]
        lastWindowStart = nil
        log?.append(source: name, message: "collection start moved earlier, records reset", level: .info)
    }

    private func makeRecord(_ raw: RawUsageRecord, line: String, location: String, attributor: Attributor, pricer: PriceTable) -> UsageRecord {
        UsageRecord(raw: raw, canonicalModel: PriceTable.canonicalModel(raw.model),
                    accountId: attributor.accountId(for: raw, rawLine: line, fileConfigDirectory: location),
                    costUSD: pricer.cost(of: raw), project: projects.project(forCwd: raw.cwd))
    }

    // MARK: - Rows

    struct Row {
        let id: String
        let sessionId: String
        let timeUpdated: Int64
        let data: String
        let sessionDirectory: String?
    }

    /// The fields used from a message row's `data`
    /// (contracts/harness-formats.md, contracts/opencode-2x-database.md).
    /// Every field is optional so unknown shapes skip the row, not the
    /// read. The 2.x layout carries the model id and provider hint nested
    /// in `model` instead of the flat v1 keys, and its rows have no `role`
    /// key: real 2.x assistant rows are selected by `session_message.type`
    /// alone (spec 047 FR-002, FR-008), so `parse` applies the role gate
    /// to v1 rows only.
    private struct MessageData: Decodable {
        struct Path: Decodable { let cwd: String? }
        struct Time: Decodable { let completed: Double? }
        struct Cache: Decodable { let read: Double?; let write: Double? }
        struct Tokens: Decodable {
            let input: Double?
            let output: Double?
            let reasoning: Double?
            let cache: Cache?
        }
        struct Model: Decodable {
            let id: String?
            let providerID: String?
        }
        let role: String?
        let providerID: String?
        let modelID: String?
        let model: Model?
        let path: Path?
        let time: Time?
        let tokens: Tokens?
    }

    /// What a selected row holds (spec 047 FR-002, FR-004, FR-008).
    enum ParsedRow {
        /// A completed assistant message: exactly one usage record
        /// (spec 047 FR-002, spec 006 FR-009).
        case record(RawUsageRecord)
        /// An assistant message without a completion time: no record, and
        /// its id is re-examined on every later refresh until the row
        /// completes (spec 047 FR-004).
        case incomplete
        /// Anything else: no record and no re-examination (spec 047 FR-008).
        case notUsage
    }

    /// One record for a completed assistant message with tokens, nothing
    /// for other rows, and `incomplete` for an assistant row without a
    /// completion time (spec 047 FR-004). In a v1 database the rows of
    /// every role are selected, so the JSON `role` picks the assistants
    /// (spec 006 FR-009); a 2.x database selects its assistant rows with
    /// `session_message.type` (spec 047 FR-008), and real 2.x `data` has
    /// no `role` key to confirm, so the gate does not apply to it. The
    /// model and provider hint come from the nested `model` object of a
    /// 2.x row or the flat v1 keys (spec 047 FR-002). OpenCode's `cost`
    /// is ignored (FR-019).
    static func parse(_ row: Row, layout: Layout) -> ParsedRow {
        guard let message = try? JSONDecoder().decode(MessageData.self, from: Data(row.data.utf8)) else { return .notUsage }
        if layout == .v1, message.role != "assistant" { return .notUsage }
        guard let completed = message.time?.completed else { return .incomplete }
        guard let tokens = message.tokens else { return .notUsage }
        // `Int(Double)` traps outside Int's range: a corrupt value is clamped,
        // so one bad row cannot crash every refresh.
        func count(_ value: Double?) -> Int {
            guard let value, value.isFinite, value > 0 else { return 0 }
            return value >= Double(CodexSessionParser.maxTokenValue) ? CodexSessionParser.maxTokenValue : Int(value)
        }
        let input = count(tokens.input)
        let output = count(tokens.output)
        let reasoning = count(tokens.reasoning)
        let cacheRead = count(tokens.cache?.read)
        let cacheWrite = count(tokens.cache?.write)
        guard input + output + reasoning + cacheRead + cacheWrite > 0 else { return .notUsage }
        let cwd = message.path?.cwd.flatMap { $0.isEmpty ? nil : $0 } ?? row.sessionDirectory
        // Reasoning is reported apart from output: priced as output (FR-020)
        // and kept for display (FR-008b). Cache writes are 5-minute writes (FR-020b).
        return .record(RawUsageRecord(messageId: row.id, timestamp: Date(timeIntervalSince1970: completed / 1000),
                                      model: message.model?.id ?? message.modelID ?? "", requestId: "",
                                      inputTokens: input, outputTokens: output + reasoning,
                                      cacheWrite5mTokens: cacheWrite, cacheWrite1hTokens: 0, cacheReadTokens: cacheRead,
                                      cwd: cwd, harness: .openCode, providerHint: message.model?.providerID ?? message.providerID,
                                      reasoningTokens: reasoning, sessionId: row.sessionId))
    }

    // MARK: - SQLite (read-only)

    /// The database to open. A WAL-mode database without a WAL file means
    /// OpenCode is not running: it is opened as immutable, so SQLite creates
    /// no `-wal` or `-shm` side files in OpenCode's directory
    /// (contracts/harness-formats.md: AgentTacho never writes there). While
    /// OpenCode runs, the WAL file holds recent writes and the plain path is
    /// opened read-only. Rollback-journal databases are always opened plainly:
    /// readers create no side files there, and immutable would ignore a
    /// writer's lock.
    static func openTarget(path: String, fileManager: FileManager = .default) -> String {
        guard isWalDatabase(path: path), !fileManager.fileExists(atPath: path + "-wal") else { return path }
        return URL(fileURLWithPath: path).absoluteString + "?immutable=1"
    }

    /// SQLite header bytes 18 and 19 (file format write and read versions)
    /// are 2 for a database in WAL mode.
    static func isWalDatabase(path: String) -> Bool {
        guard let handle = FileHandle(forReadingAtPath: path) else { return false }
        defer { try? handle.close() }
        guard let header = try? handle.read(upToCount: 20), header.count == 20 else { return false }
        return header[header.startIndex + 18] == 2 && header[header.startIndex + 19] == 2
    }

    /// Whether the database path is a regular file. A special file in its
    /// place (a FIFO planted in a copied sandbox, a device) is never
    /// opened: opening a FIFO without a writer blocks forever, and no
    /// timeout in the refresh would recover, so the read fails instead
    /// and the source follows the stale-on-error rules (spec 006 FR-005).
    /// `stat` follows symlinks, so a link to a regular file still reads.
    static func isRegularDatabaseFile(_ path: String) -> Bool {
        var info = stat()
        guard stat(path, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFREG
    }

    struct SQLiteError: Error, CustomStringConvertible {
        let code: Int32
        let message: String
        var description: String { "\(message) (SQLite code \(code))" }
    }

    /// The layout of an OpenCode database (spec 047 FR-001): a
    /// per-database property, detected from table kinds at every read. The
    /// v1 check runs first, so a database holding both layouts' ordinary
    /// tables reads as v1.
    enum Layout: Equatable {
        /// `message` and `session` are ordinary tables.
        case v1
        /// `message` is absent, `session_v2` and `session_message` are
        /// ordinary tables (contracts/opencode-2x-database.md).
        case twoX
    }

    /// What one read of a database returned.
    struct ReadResult {
        /// The layout the read used (spec 047 FR-001).
        let layout: Layout
        /// True when the layout differs from the previous read's (spec 047 FR-003):
        /// the caller resets the per-database state, so the database is
        /// read as new.
        let layoutChanged: Bool
        let rows: [Row]
        let liveIds: Set<String>?
        /// Rows of the tracked incomplete ids that still exist (spec 047 FR-004):
        /// returned beside `rows`, including ids `rows` also holds, because
        /// only the caller knows which of those it truly processed.
        let incompleteRows: [Row]
    }

    /// Reads with a fixed `from` watermark and no layout memory: a test
    /// seam for the hardening tests, which check refusals and row shapes,
    /// not incremental state.
    static func readRows(path: String, from watermark: Int64, liveSince: Int64?,
                         connectionHook: ((OpaquePointer) throws -> Void)? = nil) throws -> ReadResult {
        try readRows(path: path, previousLayout: nil, watermark: watermark, windowStartMs: 0,
                     liveSince: liveSince, incompleteIds: [], connectionHook: connectionHook)
    }

    /// Rows with `time_updated` at or past the watermark, oldest first,
    /// and, when `liveSince` is set, the ids of all messages updated since
    /// then (to notice deleted rows). The rows of `incompleteIds` that
    /// still exist are re-selected by id, whatever the watermark, and
    /// returned in `incompleteRows` (spec 047 FR-004): counting must not depend on
    /// the harness bumping `time_updated` when a message completes. Opens
    /// the database read-only with a short busy timeout and never writes
    /// to it. The layout (spec 047 FR-001) is detected per database: v1
    /// rows come from `message` joined to `session`, 2.x rows of type
    /// `assistant` from `session_message` joined to `session_v2` (spec 047
    /// FR-002, FR-008); `session_part` is never read (spec 047 FR-008).
    /// An empty 2.x database reads zero rows like an empty v1 one
    /// (spec 047 FR-005).
    ///
    /// When the detected layout differs from `previousLayout` (spec 047 FR-003),
    /// the read starts from scratch: the watermark is ignored (the rows
    /// are selected as on a first read, from `windowStartMs` minus the
    /// re-read margin), `liveSince` is dropped and `incompleteIds` is not
    /// re-selected, so the caller's reset loses nothing a first read would
    /// find.
    ///
    /// Hardened for untrusted files (spec 015 FR-008, research R4): with
    /// `trusted_schema=OFF`, views, generated columns, defaults and CHECK
    /// constraints in the file cannot call functions that are not marked
    /// innocuous (SQLite refuses with "unsafe use of"), and the layout's
    /// tables must be ordinary tables, not views or virtual tables. All
    /// virtual table modules are removed from the connection first, so no
    /// virtual table in the file can run module code on the file's data,
    /// not even while the table check lists the schema; AgentTacho's
    /// queries use none. `SQLITE_DBCONFIG_DEFENSIVE` is not used:
    /// `sqlite3_db_config` is variadic, which Swift does not import, and it
    /// mainly guards writes, which the read-only connection already
    /// excludes. `connectionHook` runs right after opening, before the
    /// hardening; it is a test seam and `nil` in production.
    static func readRows(path: String, previousLayout: Layout?, watermark: Int64, windowStartMs: Int64,
                         liveSince: Int64?, incompleteIds: Set<String> = [],
                         connectionHook: ((OpaquePointer) throws -> Void)? = nil) throws -> ReadResult {
        // A special file must be refused before anything opens it: the
        // plain `open` behind `FileHandle` blocks forever on a FIFO with
        // no writer (spec 006 FR-005's failed-read path applies instead).
        // SQLite opens the `-wal` and `-shm` siblings of a WAL-format
        // database itself, and the `-journal` sibling of a rollback-journal
        // one when it detects a hot journal, so a special file planted
        // there hangs the read the same way and is refused before any
        // open, too.
        guard isRegularDatabaseFile(path) else {
            throw SQLiteError(code: SQLITE_CANTOPEN, message: "not a regular file: \(path)")
        }
        for sibling in [path + "-wal", path + "-shm", path + "-journal"] {
            guard !FileManager.default.fileExists(atPath: sibling) || isRegularDatabaseFile(sibling) else {
                throw SQLiteError(code: SQLITE_CANTOPEN, message: "not a regular file: \(sibling)")
            }
        }
        var db: OpaquePointer?
        let openCode = sqlite3_open_v2(openTarget(path: path), &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil)
        defer { sqlite3_close_v2(db) }
        guard openCode == SQLITE_OK, let db else {
            throw SQLiteError(code: openCode, message: db.map { String(cString: sqlite3_errmsg($0)) } ?? "cannot open database")
        }
        sqlite3_busy_timeout(db, busyTimeoutMilliseconds)
        try connectionHook?(db)
        let dropCode = sqlite3_drop_modules(db, nil)
        guard dropCode == SQLITE_OK else { throw SQLiteError(code: dropCode, message: String(cString: sqlite3_errmsg(db))) }
        try exec(db, "PRAGMA trusted_schema=OFF")

        // One read transaction, so the table check and both queries see the
        // same snapshot and schema.
        try exec(db, "BEGIN")
        defer { _ = sqlite3_exec(db, "COMMIT", nil, nil, nil) }
        let layout = try detectLayout(db)
        // spec 047 FR-003: a database whose layout changed since its last read is
        // read as new, so its watermark must not hold rows back.
        let layoutChanged = previousLayout != nil && previousLayout != layout
        let readFrom = max(layoutChanged ? 0 : watermark, windowStartMs - readMarginMilliseconds)
        // spec 047 FR-002, FR-008: both layouts share the row shape; 2.x
        // selects only `assistant` rows and joins `session_v2` for the
        // session folder. The column list, join and type filter are shared
        // by the rows query and the incomplete re-selection below, so the
        // two cannot drift apart.
        let rowColumns = "SELECT m.id, m.session_id, m.time_updated, m.data, s.directory "
        let rowFrom: String
        let rowWhere: String
        let liveSql: String
        switch layout {
        case .v1:
            rowFrom = "FROM message m LEFT JOIN session s ON s.id = m.session_id "
            rowWhere = "WHERE "
            liveSql = "SELECT id FROM message WHERE time_updated >= ?1"
        case .twoX:
            rowFrom = "FROM session_message m LEFT JOIN session_v2 s ON s.id = m.session_id "
            rowWhere = "WHERE m.type = 'assistant' AND "
            liveSql = "SELECT id FROM session_message WHERE type = 'assistant' AND time_updated >= ?1"
        }
        let rowsSql = rowColumns + rowFrom + rowWhere + "m.time_updated >= ?1 ORDER BY m.time_updated"
        // The row mapping shared by both queries: column 3 is `data`,
        // column 4 the session directory.
        func makeRow(_ stmt: OpaquePointer?) -> Row? {
            guard let id = text(stmt, 0), let data = text(stmt, 3) else { return nil }
            return Row(id: id, sessionId: text(stmt, 1) ?? "", timeUpdated: sqlite3_column_int64(stmt, 2),
                       data: data, sessionDirectory: text(stmt, 4))
        }
        var rows: [Row] = []
        try forEachRow(db, rowsSql, bind: { try bindInt($0, 1, readFrom) }) { stmt in
            if let row = makeRow(stmt) { rows.append(row) }
        }
        // spec 047 FR-004: the incomplete ids are re-selected by id, whatever the
        // watermark, so counting never depends on the harness bumping
        // `time_updated` when a message completes. A layout change reads as
        // new: the tracked ids belong to the old layout. The ids are read
        // in chunks so their number is not capped by SQLite's parameter
        // limit.
        var incompleteRows: [Row] = []
        if !layoutChanged && !incompleteIds.isEmpty {
            let sortedIds = incompleteIds.sorted()
            let chunkSize = 500
            var start = sortedIds.startIndex
            while start < sortedIds.endIndex {
                let end = min(start + chunkSize, sortedIds.endIndex)
                let chunk = Array(sortedIds[start..<end])
                let placeholders = chunk.indices.map { "?\($0 + 1)" }.joined(separator: ", ")
                let sql = rowColumns + rowFrom + rowWhere + "m.id IN (\(placeholders)) ORDER BY m.time_updated"
                try forEachRow(db, sql, bind: { stmt in
                    for (i, id) in chunk.enumerated() { try bindText(stmt, Int32(i + 1), id) }
                }) { stmt in
                    if let row = makeRow(stmt) { incompleteRows.append(row) }
                }
                start = end
            }
        }
        // A layout change reads as new: nothing of the old state is kept,
        // so there is nothing whose deletion would need noticing (spec 047 FR-003).
        guard let effectiveLiveSince = layoutChanged ? nil : liveSince else {
            return ReadResult(layout: layout, layoutChanged: layoutChanged, rows: rows, liveIds: nil, incompleteRows: incompleteRows)
        }
        var live = Set<String>()
        try forEachRow(db, liveSql, bind: { try bindInt($0, 1, effectiveLiveSince) }) { stmt in
            if let id = text(stmt, 0) { live.insert(id) }
        }
        return ReadResult(layout: layout, layoutChanged: layoutChanged, rows: rows, liveIds: live, incompleteRows: incompleteRows)
    }

    /// Detects the layout (spec 047 FR-001): v1 when `message` and
    /// `session` are ordinary tables, checked first, so a database holding
    /// both layouts' tables reads as v1; 2.x when `message` is absent and
    /// `session_v2` and `session_message` are ordinary tables. A schema
    /// that is neither shape keeps the v1 table check's error, while a
    /// 2.x-shaped schema whose `session_message` fails the check reports
    /// that table's error (spec 015 FR-008, spec 006 FR-005), and
    /// `session_part` is never read (spec 047 FR-008).
    private static func detectLayout(_ db: OpaquePointer) throws -> Layout {
        do {
            try requireTables(db, ["message", "session"])
            return .v1
        } catch {
            let kinds = try tableKinds(db)
            guard kinds["message"] == nil, kinds["session_v2"] == "table" else { throw error }
            try requireTables(db, ["session_message"])
            return .twoX
        }
    }

    /// Throws unless every name in `names` is an ordinary table of the main
    /// schema, not a view or a virtual table (spec 015 FR-008): a virtual
    /// table runs its module's code on data from the file. The kind comes
    /// from SQLite's parsed schema (`table_list`), not from the stored
    /// `CREATE` text, which a crafted file can spell so that a text check
    /// misses it. Table names are case-insensitive in SQLite,
    /// so the lookup is too. Triggers and indexes are not listed, so they
    /// cannot hide a table that shares their name.
    private static func requireTables(_ db: OpaquePointer, _ names: [String]) throws {
        let kinds = try tableKinds(db)
        for name in names.map({ $0.lowercased() }) where kinds[name] != "table" {
            let kind = kinds[name].map { $0 == "view" ? "a view" : "a \($0) table" }
            throw SQLiteError(code: SQLITE_ERROR, message: kind.map { "\(name) is \($0), not an ordinary table" } ?? "no such table: \(name)")
        }
    }

    /// The kind (`table`, `view`, `virtual`, `shadow`) of every table of the
    /// main schema, keyed by its lowercased name, from SQLite's parsed
    /// schema (spec 015 FR-008). The `PRAGMA table_list` statement form is
    /// used because the table-valued function of the same name is shadowed
    /// by an ordinary table named `pragma_table_list` in an untrusted file,
    /// which would control this result and let views pass as tables; a
    /// statement form cannot be shadowed.
    private static func tableKinds(_ db: OpaquePointer) throws -> [String: String] {
        var kinds: [String: String] = [:]
        try forEachRow(db, "PRAGMA table_list") { stmt in
            // Columns: schema, name, type.
            guard text(stmt, 0) == "main", let name = text(stmt, 1), let type = text(stmt, 2) else { return }
            kinds[name.lowercased()] = type
        }
        return kinds
    }

    private static func text(_ stmt: OpaquePointer?, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(stmt, column) else { return nil }
        return String(cString: pointer)
    }

    private static func exec(_ db: OpaquePointer, _ sql: String) throws {
        let code = sqlite3_exec(db, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw SQLiteError(code: code, message: String(cString: sqlite3_errmsg(db))) }
    }

    /// Prepares `sql`, binds with `bind`, calls `row` per result row and
    /// finalizes the statement. A failed prepare, bind or step throws the
    /// SQLite error, so a bind failure cannot silently leave a parameter
    /// unbound and read wrong rows.
    private static func forEachRow(_ db: OpaquePointer, _ sql: String,
                                   bind: (OpaquePointer?) throws -> Void = { _ in },
                                   row: (OpaquePointer?) throws -> Void) throws {
        var stmt: OpaquePointer?
        let prepareCode = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard prepareCode == SQLITE_OK, let stmt else {
            throw SQLiteError(code: prepareCode, message: String(cString: sqlite3_errmsg(db)))
        }
        try bind(stmt)
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return }
            guard step == SQLITE_ROW else {
                throw SQLiteError(code: step, message: String(cString: sqlite3_errmsg(db)))
            }
            try row(stmt)
        }
    }

    /// Binds `value` to parameter `index`, throwing the SQLite error when
    /// the bind fails instead of leaving the parameter unbound.
    private static func bindInt(_ stmt: OpaquePointer?, _ index: Int32, _ value: Int64) throws {
        let code = sqlite3_bind_int64(stmt, index, value)
        guard code == SQLITE_OK else {
            throw SQLiteError(code: code, message: String(cString: sqlite3_errmsg(sqlite3_db_handle(stmt))))
        }
    }

    /// `bindInt`'s text counterpart; the string is copied by SQLite
    /// (`transient`), so it may be released right after the call.
    private static func bindText(_ stmt: OpaquePointer?, _ index: Int32, _ value: String) throws {
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        let code = sqlite3_bind_text(stmt, index, value, -1, transient)
        guard code == SQLITE_OK else {
            throw SQLiteError(code: code, message: String(cString: sqlite3_errmsg(sqlite3_db_handle(stmt))))
        }
    }
}
