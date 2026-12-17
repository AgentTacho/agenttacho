import Foundation
import SQLite3

/// `UsageSource` over OpenCode's local database (spec 006 FR-001 to FR-010,
/// research R6). Reads `<dataDir>/opencode.db` read-only for the default
/// data directory and every configured extra one.
///
/// Each completed assistant message is one record, keyed by message id, so a
/// later update replaces its record (FR-009). After the first read only rows
/// with a newer `time_updated` are read (FR-004). A busy, locked or
/// unreadable database never throws: its previous records are kept and
/// reported stale (FR-005).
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
                importedPrices: ImportedPriceStore? = nil, projectResolver: ProjectResolver = ProjectResolver(),
                fileSystem: any DirectoryFileSystem = LocalDirectoryFileSystem()) throws {
        self.paths = paths
        self.log = log
        self.builtInPrices = try builtInPrices ?? PriceTable.builtIn()
        self.importedPrices = importedPrices
        self.projects = projectResolver
        self.fileSystem = fileSystem
    }

    /// A configured data directory: expanded path, whether it is the
    /// default location (skipped silently when missing, FR-002), and
    /// whether a wildcard entry matched it (skipped silently without an
    /// `opencode.db`, spec 035 FR-013).
    public struct Location: Equatable, Sendable {
        public let directory: String
        public let isDefault: Bool
        public let isWildcardMatch: Bool

        public init(directory: String, isDefault: Bool, isWildcardMatch: Bool = false) {
            self.directory = directory
            self.isDefault = isDefault
            self.isWildcardMatch = isWildcardMatch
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
                result.append(Location(directory: path, isDefault: false, isWildcardMatch: true))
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
                let readFrom = max(state.watermark, windowStartMs - Self.readMarginMilliseconds)
                let read = try Self.readRows(path: dbPath, from: readFrom,
                                             liveSince: state.messages.isEmpty ? nil : windowStartMs)
                // Messages deleted in OpenCode (for example with their
                // session) stop counting ("Harness removed" edge case).
                if let live = read.liveIds {
                    state.messages = state.messages.filter { live.contains($0.key) }
                }
                var rowCount = 0
                for row in read.rows {
                    if row.timeUpdated == state.watermark && state.idsAtWatermark.contains(row.id) { continue }
                    rowCount += 1
                    if row.timeUpdated > state.watermark {
                        state.watermark = row.timeUpdated
                        state.idsAtWatermark = [row.id]
                    } else if row.timeUpdated == state.watermark {
                        state.idsAtWatermark.insert(row.id)
                    }
                    guard let raw = Self.parse(row) else {
                        state.messages[row.id] = nil
                        continue
                    }
                    let tracked = attributor.tracking(retry: false) {
                        makeRecord(raw, line: row.data, location: location.directory, attributor: attributor, pricer: pricer)
                    }
                    state.messages[row.id] = StoredMessage(raw: raw, line: row.data, record: tracked.result,
                                                           reattribute: tracked.reattribute)
                }
                rowsRead += rowCount
                state.messages = state.messages.filter { $0.value.raw.timestamp >= window.start }
                log?.append(source: name, message: "\(dbPath): \(state.messages.count) record(s) in window, \(rowCount) row(s) read", level: .info)
                state.stamp = stamp
            } catch let unsupported as OpenCode2Database where unsupported.messageCount == 0 {
                // Issue #15: an OpenCode 2.x database without messages
                // holds no usage yet, so it is not a failed read. One with
                // messages takes the failed read path below.
                state.messages = state.messages.filter { $0.value.raw.timestamp >= window.start }
                log?.append(source: name, message: "\(dbPath): skipped, OpenCode 2.x database, nothing to read yet")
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

        let records = databases.keys.sorted().flatMap { key in
            databases[key]!.messages.values.map(\.record).sorted {
                $0.timestamp != $1.timestamp ? $0.timestamp < $1.timestamp : $0.messageId < $1.messageId
            }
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

    /// The fields used from `message.data` (contracts/harness-formats.md).
    /// Every field is optional so unknown shapes skip the row, not the read.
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
        let role: String?
        let providerID: String?
        let modelID: String?
        let path: Path?
        let time: Time?
        let tokens: Tokens?
    }

    /// One record for a completed assistant message with tokens, nil for
    /// anything else (FR-009). OpenCode's `cost` is ignored (FR-019).
    static func parse(_ row: Row) -> RawUsageRecord? {
        guard let message = try? JSONDecoder().decode(MessageData.self, from: Data(row.data.utf8)),
              message.role == "assistant",
              let completed = message.time?.completed,
              let tokens = message.tokens else { return nil }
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
        guard input + output + reasoning + cacheRead + cacheWrite > 0 else { return nil }
        let cwd = message.path?.cwd.flatMap { $0.isEmpty ? nil : $0 } ?? row.sessionDirectory
        // Reasoning is reported apart from output: priced as output (FR-020)
        // and kept for display (FR-008b). Cache writes are 5-minute writes (FR-020b).
        return RawUsageRecord(messageId: row.id, timestamp: Date(timeIntervalSince1970: completed / 1000),
                              model: message.modelID ?? "", requestId: "",
                              inputTokens: input, outputTokens: output + reasoning,
                              cacheWrite5mTokens: cacheWrite, cacheWrite1hTokens: 0, cacheReadTokens: cacheRead,
                              cwd: cwd, harness: .openCode, providerHint: message.providerID,
                              reasoningTokens: reasoning, sessionId: row.sessionId)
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

    struct SQLiteError: Error, CustomStringConvertible {
        let code: Int32
        let message: String
        var description: String { "\(message) (SQLite code \(code))" }
    }

    /// Rows with `time_updated >= watermark`, oldest first, and, when
    /// `liveSince` is set, the ids of all messages updated since then (to
    /// notice deleted rows). Opens the database read-only with a short busy
    /// timeout and never writes to it. An OpenCode 2.x database throws
    /// `OpenCode2Database` with its message count (issue #15).
    ///
    /// Hardened for untrusted files (spec 015 FR-008, research R4): with
    /// `trusted_schema=OFF`, views, generated columns, defaults and CHECK
    /// constraints in the file cannot call functions that are not marked
    /// innocuous (SQLite refuses with "unsafe use of"), and `message` and
    /// `session` must be ordinary tables, not views or virtual tables. All
    /// virtual table modules are removed from the connection first, so no
    /// virtual table in the file can run module code on the file's data,
    /// not even while the table check lists the schema; AgentTacho's
    /// queries use none. `SQLITE_DBCONFIG_DEFENSIVE` is not used:
    /// `sqlite3_db_config` is variadic, which Swift does not import, and it
    /// mainly guards writes, which the read-only connection already
    /// excludes. `connectionHook` runs right after opening, before the
    /// hardening; it is a test seam and `nil` in production.
    static func readRows(path: String, from watermark: Int64, liveSince: Int64?,
                         connectionHook: ((OpaquePointer) throws -> Void)? = nil) throws -> (rows: [Row], liveIds: Set<String>?) {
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

        let sql = """
        SELECT m.id, m.session_id, m.time_updated, m.data, s.directory
        FROM message m LEFT JOIN session s ON s.id = m.session_id
        WHERE m.time_updated >= ?1
        ORDER BY m.time_updated
        """
        // One read transaction, so the table check and both queries see the
        // same snapshot and schema.
        try exec(db, "BEGIN")
        defer { _ = sqlite3_exec(db, "COMMIT", nil, nil, nil) }
        do {
            try requireTables(db, ["message", "session"])
        } catch {
            // An OpenCode 2.x database is reported apart (issue #15); any
            // other schema keeps the table check's error.
            guard let count = try openCode2MessageCount(db) else { throw error }
            throw OpenCode2Database(messageCount: count)
        }
        var rows: [Row] = []
        try query(db, sql, bind: watermark) { stmt in
            guard let id = text(stmt, 0), let data = text(stmt, 3) else { return }
            rows.append(Row(id: id, sessionId: text(stmt, 1) ?? "", timeUpdated: sqlite3_column_int64(stmt, 2),
                            data: data, sessionDirectory: text(stmt, 4)))
        }
        guard let liveSince else { return (rows, nil) }
        var live = Set<String>()
        try query(db, "SELECT id FROM message WHERE time_updated >= ?1", bind: liveSince) { stmt in
            if let id = text(stmt, 0) { live.insert(id) }
        }
        return (rows, live)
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
    /// schema (spec 015 FR-008).
    private static func tableKinds(_ db: OpaquePointer) throws -> [String: String] {
        var kinds: [String: String] = [:]
        try query(db, "SELECT lower(name), type FROM pragma_table_list WHERE schema = 'main'", bind: nil) { stmt in
            if let name = text(stmt, 0), let type = text(stmt, 1) { kinds[name] = type }
        }
        return kinds
    }

    /// An OpenCode 2.x database (issue #15), which keeps sessions in
    /// `session_v2` and messages in `session_message` and has no `message`
    /// table. AgentTacho does not read it yet.
    struct OpenCode2Database: Error, CustomStringConvertible {
        let messageCount: Int
        var description: String { "OpenCode 2.x database not supported yet, \(messageCount) message(s) not counted" }
    }

    /// The number of `session_message` rows when the database is an
    /// OpenCode 2.x one (issue #15): `message` is absent and `session_v2`
    /// is an ordinary table. Nil for any other database. `session_message`
    /// must pass the same table check as `message` (spec 015 FR-008) before
    /// its rows are counted, so a missing one, a view or a virtual table
    /// throws: such a file is not one OpenCode writes, and reporting it as
    /// empty would hide usage.
    private static func openCode2MessageCount(_ db: OpaquePointer) throws -> Int? {
        let kinds = try tableKinds(db)
        guard kinds["message"] == nil, kinds["session_v2"] == "table" else { return nil }
        try requireTables(db, ["session_message"])
        var count = 0
        try query(db, "SELECT count(*) FROM session_message", bind: nil) { stmt in
            count = Int(sqlite3_column_int64(stmt, 0))
        }
        return count
    }

    private static func text(_ stmt: OpaquePointer?, _ column: Int32) -> String? {
        guard let pointer = sqlite3_column_text(stmt, column) else { return nil }
        return String(cString: pointer)
    }

    private static func exec(_ db: OpaquePointer, _ sql: String) throws {
        let code = sqlite3_exec(db, sql, nil, nil, nil)
        guard code == SQLITE_OK else { throw SQLiteError(code: code, message: String(cString: sqlite3_errmsg(db))) }
    }

    /// Prepares `sql` with one integer parameter (none when `value` is
    /// nil), calls `row` per result row, and finalizes the statement.
    private static func query(_ db: OpaquePointer, _ sql: String, bind value: Int64?, row: (OpaquePointer?) -> Void) throws {
        var stmt: OpaquePointer?
        let prepareCode = sqlite3_prepare_v2(db, sql, -1, &stmt, nil)
        defer { sqlite3_finalize(stmt) }
        guard prepareCode == SQLITE_OK else {
            throw SQLiteError(code: prepareCode, message: String(cString: sqlite3_errmsg(db)))
        }
        if let value { sqlite3_bind_int64(stmt, 1, value) }
        while true {
            let step = sqlite3_step(stmt)
            if step == SQLITE_DONE { return }
            guard step == SQLITE_ROW else {
                throw SQLiteError(code: step, message: String(cString: sqlite3_errmsg(db)))
            }
            row(stmt)
        }
    }
}
