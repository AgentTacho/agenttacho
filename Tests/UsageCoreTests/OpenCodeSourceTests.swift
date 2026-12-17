import Foundation
import SQLite3
import Testing
@testable import UsageCore

/// The SQLite plumbing shared by the OpenCode fixtures: opens a database
/// in the given journal mode, applies the schema, and releases the
/// connection on deinit. Test-only: AgentTacho itself never writes to an
/// OpenCode database.
class OpenCodeFixtureConnection {
    struct FixtureError: Error, CustomStringConvertible {
        let message: String
        var description: String { message }
    }

    let url: URL
    private var db: OpaquePointer?

    /// `journalMode` is `WAL` like OpenCode itself, or `DELETE` where a test
    /// needs a writer lock that blocks readers.
    init(directory: URL, journalMode: String, schema: [String]) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("opencode.db")
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK else {
            throw FixtureError(message: "cannot create \(url.path)")
        }
        try exec("PRAGMA journal_mode=\(journalMode)")
        try exec("PRAGMA wal_autocheckpoint=0")
        for statement in schema { try exec(statement) }
    }

    deinit { sqlite3_close(db) }

    func exec(_ sql: String) throws {
        var error: UnsafeMutablePointer<CChar>?
        guard sqlite3_exec(db, sql, nil, nil, &error) == SQLITE_OK else {
            let message = error.map { String(cString: $0) } ?? "unknown"
            sqlite3_free(error)
            throw FixtureError(message: "\(sql): \(message)")
        }
    }

    func run(_ sql: String, _ values: [Any]) throws {
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK else { throw FixtureError(message: "prepare \(sql)") }
        defer { sqlite3_finalize(stmt) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        for (i, value) in values.enumerated() {
            if let text = value as? String {
                sqlite3_bind_text(stmt, Int32(i + 1), text, -1, transient)
            } else if let number = value as? Int64 {
                sqlite3_bind_int64(stmt, Int32(i + 1), number)
            }
        }
        guard sqlite3_step(stmt) == SQLITE_DONE else { throw FixtureError(message: "step \(sql)") }
    }
}

/// A writable OpenCode database with the `session` and `message` columns
/// AgentTacho reads (contracts/harness-formats.md). Test-only: AgentTacho
/// itself never writes to an OpenCode database.
final class OpenCodeFixtureDB: OpenCodeFixtureConnection {
    init(directory: URL, journalMode: String = "DELETE") throws {
        try super.init(directory: directory, journalMode: journalMode, schema: [
            "CREATE TABLE session (id text PRIMARY KEY, directory text NOT NULL)",
            """
            CREATE TABLE message (id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL,
                                  time_updated integer NOT NULL, data text NOT NULL)
            """,
        ])
    }

    func addSession(_ id: String, directory: String) throws {
        try run("INSERT OR REPLACE INTO session (id, directory) VALUES (?1, ?2)", [id, directory])
    }

    /// Inserts or replaces a message row.
    func putMessage(id: String, session: String = "ses_1", updated: Int64, data: String) throws {
        try run("INSERT OR REPLACE INTO message (id, session_id, time_created, time_updated, data) VALUES (?1, ?2, ?3, ?3, ?4)",
                [id, session, updated, data])
    }

    /// The JSON of an assistant message as OpenCode stores it.
    static func assistant(provider: String = "google-vertex", model: String = "claude-opus-4-6@default",
                          created: Int64, completed: Int64?, input: Int = 0, output: Int = 0, reasoning: Int = 0,
                          cacheRead: Int = 0, cacheWrite: Int = 0, cwd: String? = "/tmp/oc-project",
                          cost: Double = 99, error: Bool = false) -> String {
        var time: [String: Any] = ["created": created]
        if let completed { time["completed"] = completed }
        var object: [String: Any] = [
            "role": "assistant", "providerID": provider, "modelID": model, "time": time, "cost": cost,
            "tokens": ["total": input + output + reasoning + cacheRead + cacheWrite, "input": input, "output": output,
                       "reasoning": reasoning, "cache": ["read": cacheRead, "write": cacheWrite]],
            "mode": "build", "agent": "build", "parentID": "msg_parent",
        ]
        if let cwd { object["path"] = ["cwd": cwd, "root": cwd] }
        if error { object["error"] = ["name": "APIError", "data": ["message": "overloaded"]] }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    static func user(created: Int64) -> String {
        "{\"role\":\"user\",\"time\":{\"created\":\(created)},\"agent\":\"build\"}"
    }
}

/// A writable OpenCode 2.x database with the `session_v2` and
/// `session_message` tables AgentTacho reads (spec 047,
/// contracts/opencode-2x-database.md). Test-only: AgentTacho itself never
/// writes to an OpenCode database. `session_part` exists but is never read
/// (spec 047 FR-008).
final class OpenCode2FixtureDB: OpenCodeFixtureConnection {
    private var nextSeq: Int64 = 0

    init(directory: URL, journalMode: String = "DELETE") throws {
        try super.init(directory: directory, journalMode: journalMode,
                       schema: [OpenCode2Schema.sessionV2, OpenCode2Schema.sessionMessage, OpenCode2Schema.sessionPart])
    }

    /// Inserts or replaces a session row whose `directory` is an invented
    /// path (spec 035 FR-014).
    func addSession(_ id: String, directory: String, updated: Int64 = ms("2026-10-12T10:00:00Z")) throws {
        try run("INSERT OR REPLACE INTO session_v2 (id, project_id, slug, directory, version, time_created, time_updated) "
                + "VALUES (?1, 'prj_1', 'first', ?2, '2.5.1', ?3, ?3)", [id, directory, updated])
    }

    /// Inserts or replaces a message row of any `type` (spec 047 FR-008).
    func putMessage(id: String, session: String = "ses_1", type: String = "assistant", updated: Int64, data: String) throws {
        nextSeq += 1
        try run("INSERT OR REPLACE INTO session_message (id, session_id, type, seq, time_created, time_updated, data) "
                + "VALUES (?1, ?2, ?3, ?4, ?5, ?5, ?6)", [id, session, type, nextSeq, updated, data])
    }

    /// The JSON of a 2.x assistant message: the v1 shape without the `role`
    /// key, which real 2.x rows carry none of (verified against the four
    /// profile databases; the row's `type` selects them, spec 047 FR-008),
    /// and with the model id and provider id nested in `model` instead of
    /// the flat keys (contracts/opencode-2x-database.md, spec 047 FR-002).
    /// Timestamps count milliseconds (research.md).
    static func assistant(provider: String = "google-vertex", model: String = "claude-opus-4-6@default",
                          created: Int64, completed: Int64?, input: Int = 0, output: Int = 0, reasoning: Int = 0,
                          cacheRead: Int = 0, cacheWrite: Int = 0, cwd: String? = "/tmp/oc-project",
                          cost: Double = 99, error: Bool = false) -> String {
        var time: [String: Any] = ["created": created]
        if let completed { time["completed"] = completed }
        var object: [String: Any] = [
            "model": ["id": model, "providerID": provider], "time": time, "cost": cost,
            "tokens": ["total": input + output + reasoning + cacheRead + cacheWrite, "input": input, "output": output,
                       "reasoning": reasoning, "cache": ["read": cacheRead, "write": cacheWrite]],
            "mode": "build", "agent": "build", "parentID": "msg_parent",
        ]
        if let cwd { object["path"] = ["cwd": cwd, "root": cwd] }
        if error { object["error"] = ["name": "APIError", "data": ["message": "overloaded"]] }
        let data = try! JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    /// The JSON of a `user` row (spec 047 FR-008): never counted.
    static func user(created: Int64) -> String {
        "{\"role\":\"user\",\"time\":{\"created\":\(created)},\"agent\":\"build\"}"
    }

    /// The JSON of an `idle` row (spec 047 FR-008): never counted.
    static func idle(created: Int64) -> String {
        "{\"role\":\"idle\",\"time\":{\"created\":\(created)},\"agent\":\"build\"}"
    }
}

/// One synthetic OpenCode message, inserted into a v1 and a 2.x fixture
/// with the same meaning (spec 047 FR-009, SC-001): invented paths, models
/// and token counts (spec 035 FR-014).
struct SyntheticMessage {
    var id: String
    var session: String
    /// The session's directory: nil inserts no session row, so the message
    /// has no session folder (spec 047 edge case).
    var sessionDirectory: String?
    var created: Int64
    var completed: Int64?
    var input: Int
    var output: Int
    var reasoning: Int
    var cacheRead: Int
    var cacheWrite: Int
    var provider: String
    var model: String
    var cwd: String?

    init(id: String, session: String = "ses_1", sessionDirectory: String? = "/tmp/oc-session-one",
         created: Int64, completed: Int64?, input: Int = 0, output: Int = 0, reasoning: Int = 0,
         cacheRead: Int = 0, cacheWrite: Int = 0, provider: String = "google-vertex",
         model: String = "claude-opus-4-6@default", cwd: String? = "/tmp/oc-project") {
        self.id = id
        self.session = session
        self.sessionDirectory = sessionDirectory
        self.created = created
        self.completed = completed
        self.input = input
        self.output = output
        self.reasoning = reasoning
        self.cacheRead = cacheRead
        self.cacheWrite = cacheWrite
        self.provider = provider
        self.model = model
        self.cwd = cwd
    }
}

extension OpenCodeFixtureDB {
    /// Inserts a synthetic message with the v1 JSON shape (spec 047 FR-009).
    func put(_ message: SyntheticMessage, updated: Int64) throws {
        if let directory = message.sessionDirectory { try addSession(message.session, directory: directory) }
        try putMessage(id: message.id, session: message.session, updated: updated,
                       data: OpenCodeFixtureDB.assistant(provider: message.provider, model: message.model,
                                                          created: message.created, completed: message.completed,
                                                          input: message.input, output: message.output,
                                                          reasoning: message.reasoning, cacheRead: message.cacheRead,
                                                          cacheWrite: message.cacheWrite, cwd: message.cwd))
    }
}

extension OpenCode2FixtureDB {
    /// Inserts a synthetic message with the 2.x JSON shape
    /// (contracts/opencode-2x-database.md, spec 047 FR-002).
    func put(_ message: SyntheticMessage, updated: Int64) throws {
        if let directory = message.sessionDirectory { try addSession(message.session, directory: directory) }
        try putMessage(id: message.id, session: message.session, updated: updated,
                       data: OpenCode2FixtureDB.assistant(provider: message.provider, model: message.model,
                                                          created: message.created, completed: message.completed,
                                                          input: message.input, output: message.output,
                                                          reasoning: message.reasoning, cacheRead: message.cacheRead,
                                                          cacheWrite: message.cacheWrite, cwd: message.cwd))
    }
}

/// An OpenCode fixture database of either layout, for the tests that run
/// one scenario against v1 and 2.x (spec 047 FR-004, FR-009).
final class EitherLayoutFixture {
    enum Variant {
        case v1(OpenCodeFixtureDB)
        case twoX(OpenCode2FixtureDB)

        var table: String {
            switch self {
            case .v1: "message"
            case .twoX: "session_message"
            }
        }
    }

    let variant: Variant

    init(directory: URL, twoX: Bool) throws {
        variant = twoX ? .twoX(try OpenCode2FixtureDB(directory: directory)) : .v1(try OpenCodeFixtureDB(directory: directory))
    }

    func addSession(_ id: String, directory: String) throws {
        switch variant {
        case .v1(let db): try db.addSession(id, directory: directory)
        case .twoX(let db): try db.addSession(id, directory: directory)
        }
    }

    func putMessage(id: String, updated: Int64, data: String) throws {
        switch variant {
        case .v1(let db): try db.putMessage(id: id, updated: updated, data: data)
        case .twoX(let db): try db.putMessage(id: id, updated: updated, data: data)
        }
    }

    func exec(_ sql: String) throws {
        switch variant {
        case .v1(let db): try db.exec(sql)
        case .twoX(let db): try db.exec(sql)
        }
    }

    func deleteMessage(id: String) throws {
        try exec("DELETE FROM \(variant.table) WHERE id = '\(id)'")
    }

    /// The assistant JSON of the layout (spec 047 FR-002: the 2.x shape
    /// nests the model object, the v1 shape keeps the flat keys).
    func assistant(created: Int64, completed: Int64?, input: Int = 0, output: Int = 0) -> String {
        switch variant {
        case .v1: OpenCodeFixtureDB.assistant(created: created, completed: completed, input: input, output: output)
        case .twoX: OpenCode2FixtureDB.assistant(created: created, completed: completed, input: input, output: output)
        }
    }
}

/// Milliseconds since 1970 for an ISO date.
func ms(_ text: String) -> Int64 { Int64(isoDate(text).timeIntervalSince1970 * 1000) }

@Suite struct OpenCodeSourceTests {
    let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))
    let now = isoDate("2026-10-13T12:00:00Z")

    struct Setup {
        let home: URL
        let dataDir: URL
        let db: OpenCodeFixtureDB
        let source: OpenCodeSource
        let logURL: URL
    }

    func setup(_ name: String) throws -> Setup {
        let home = try makeTempDirectory("opencode-\(name)")
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let db = try OpenCodeFixtureDB(directory: dataDir)
        try db.addSession("ses_1", directory: "/tmp/session-dir")
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        return Setup(home: home, dataDir: dataDir, db: db, source: source, logURL: logURL)
    }

    func vertexConfig() -> Configuration {
        Configuration(accounts: [
            // OpenCode usage needs an OpenCode account (spec 037 FR-008).
            Account(id: "acc-vertex", displayName: "Vertex",
                    kind: .tokenBased(TokenBasedSettings(membership: .ownBudget(BudgetSettings(budgetUSD: 60)), harness: .openCode))),
        ])
    }

    func collect(_ source: OpenCodeSource, _ configuration: Configuration = Configuration()) async throws -> RecordBatch {
        let output = try await source.collect(context: RefreshContext(configuration: configuration, window: window, now: now))
        guard case .recordBatch(let batch) = output else {
            Issue.record("expected a record batch")
            return RecordBatch()
        }
        return batch
    }

    @Test func onlyCompletedAssistantMessagesCount() async throws {
        let s = try setup("completed")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "msg_user", updated: t, data: OpenCodeFixtureDB.user(created: t))
        try s.db.putMessage(id: "msg_open", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: nil, input: 5))
        try s.db.putMessage(id: "msg_done", updated: t + 2,
                            data: OpenCodeFixtureDB.assistant(created: t, completed: t + 5_000, input: 3, output: 22, reasoning: 7,
                                                              cacheRead: 17_008, cacheWrite: 22))
        let batch = try await collect(s.source)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        #expect(batch.records.count == 1)
        let r = try #require(batch.records.first)
        #expect(r.messageId == "msg_done")
        #expect(r.harness == .openCode)
        #expect(r.timestamp == Date(timeIntervalSince1970: TimeInterval(t + 5_000) / 1000))
        #expect(r.inputTokens == 3)
        #expect(r.outputTokens == 29)
        #expect(r.reasoningTokens == 7)
        #expect(r.cacheReadTokens == 17_008)
        #expect(r.cacheWrite5mTokens == 22)
        #expect(r.cacheWrite1hTokens == 0)
        #expect(r.requestId == "")
        #expect(r.model == "claude-opus-4-6@default")
        #expect(r.canonicalModel == "claude-opus-4-6")
    }

    /// FR-019: OpenCode's own cost is ignored.
    @Test func costComesFromThePriceTable() async throws {
        let s = try setup("cost")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m1", updated: t,
                            data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1, input: 1_000, output: 2_000, reasoning: 500,
                                                              cacheRead: 3_000, cacheWrite: 400, cost: 123.45))
        let batch = try await collect(s.source)
        let expected = try PriceTable.builtIn().cost(model: "claude-opus-4-6", input: 1_000, output: 2_500, cacheWrite5m: 400,
                                                     cacheWrite1h: 0, cacheRead: 3_000)
        #expect(expected != nil)
        #expect(batch.records.first?.costUSD == expected)
    }

    /// FR-019, FR-004: a price override added later re-prices the stored
    /// messages without reading rows again.
    @Test func priceOverrideRepricesStoredMessages() async throws {
        let s = try setup("reprice")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m1", updated: t,
                            data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1_000, output: 2_000))
        var configuration = vertexConfig()
        let before = try await collect(s.source, configuration)
        let override = PriceEntry(model: "claude-opus-4-6", inputPerMTok: 1, outputPerMTok: 1, cacheWrite5mPerMTok: 1,
                                  cacheWrite1hPerMTok: 1, cacheReadPerMTok: 1)
        configuration.priceOverrides = [override]
        let after = try await collect(s.source, configuration)
        #expect(await s.source.lastRowsRead == 0)
        #expect(after.records.first?.costUSD == PriceTable.cost(input: 1_000, output: 2_000, cacheWrite5m: 0, cacheWrite1h: 0,
                                                                cacheRead: 0, price: override))
        #expect(after.records.first?.costUSD != before.records.first?.costUSD)
    }

    /// OpenCode runs in WAL mode: rows that are committed but not yet
    /// checkpointed are read, and an open write transaction neither blocks
    /// the refresh nor makes it stale (FR-005, SC-004).
    @Test func walDatabaseWithOpenWriterIsRead() async throws {
        let home = try makeTempDirectory("opencode-wal")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCodeFixtureDB(directory: home.appendingPathComponent(".local/share/opencode"), journalMode: "WAL")
        try db.addSession("ses_1", directory: "/tmp/session-dir")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let first = try await collect(source)
        #expect(first.records.map(\.messageId) == ["m1"])

        try db.exec("BEGIN IMMEDIATE")
        try db.putMessage(id: "m2", updated: t + 10, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 10, input: 20))
        let during = try await collect(source)
        #expect(during.staleHarnesses.isEmpty)
        #expect(during.issues.isEmpty)
        #expect(during.records.map(\.messageId) == ["m1"])
        try db.exec("COMMIT")

        let after = try await collect(source)
        #expect(after.records.map(\.messageId) == ["m1", "m2"])
    }

    /// With OpenCode not running (no WAL file), reading creates no `-wal` or
    /// `-shm` side files in OpenCode's directory (contracts/harness-formats.md).
    @Test func readingAClosedWalDatabaseCreatesNoSideFiles() async throws {
        let home = try makeTempDirectory("opencode-closed")
        defer { try? FileManager.default.removeItem(at: home) }
        let dir = home.appendingPathComponent(".local/share/opencode")
        let t = ms("2026-10-12T10:00:00Z")
        do {
            // Closing the last writer checkpoints and removes the WAL files.
            let db = try OpenCodeFixtureDB(directory: dir, journalMode: "WAL")
            try db.addSession("ses_1", directory: "/tmp/session-dir")
            try db.putMessage(id: "m1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 10))
            try db.exec("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        let wal = dir.appendingPathComponent("opencode.db-wal").path
        let shm = dir.appendingPathComponent("opencode.db-shm").path
        // The checkpoint moved every row into the main file; remove what the
        // fixture writer left behind, as after OpenCode quits.
        try? FileManager.default.removeItem(atPath: wal)
        try? FileManager.default.removeItem(atPath: shm)
        #expect(OpenCodeSource.isWalDatabase(path: dir.appendingPathComponent("opencode.db").path))
        #expect(OpenCodeSource.openTarget(path: dir.appendingPathComponent("opencode.db").path).hasSuffix("?immutable=1"))

        let source = try OpenCodeSource(paths: Paths(home: home))
        let result = try await collect(source)
        #expect(result.records.map(\.messageId) == ["m1"])
        #expect(!FileManager.default.fileExists(atPath: wal))
        #expect(!FileManager.default.fileExists(atPath: shm))
    }

    /// The first read starts near the window start, not at the beginning of
    /// the history; rows around the boundary still count by completion time.
    @Test func firstReadSkipsHistoryBeforeTheWindow() async throws {
        let s = try setup("first-read")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let start = ms("2026-10-12T00:00:00Z")
        let old = start - 2 * OpenCodeSource.readMarginMilliseconds
        try s.db.putMessage(id: "old", updated: old, data: OpenCodeFixtureDB.assistant(created: old, completed: old, input: 1))
        try s.db.putMessage(id: "before", updated: start - 1, data: OpenCodeFixtureDB.assistant(created: start - 1, completed: start - 1, input: 2))
        try s.db.putMessage(id: "at", updated: start, data: OpenCodeFixtureDB.assistant(created: start, completed: start, input: 3))
        try s.db.putMessage(id: "after", updated: start + 1, data: OpenCodeFixtureDB.assistant(created: start, completed: start + 1, input: 4))
        let batch = try await collect(s.source)
        // The old row lies outside the read margin and is never handed over.
        #expect(await s.source.lastRowsRead == 3)
        #expect(batch.records.map(\.messageId) == ["at", "after"])
    }

    /// A row with out-of-range token values is clamped, not trapped on.
    @Test func hugeTokenValuesDoNotTrap() async throws {
        let s = try setup("huge")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        let data = """
        {"role":"assistant","providerID":"google-vertex","modelID":"claude-opus-4-6","time":{"created":\(t),"completed":\(t)},"tokens":{"input":1e300,"output":-1,"reasoning":1e19,"cache":{"read":1,"write":0}}}
        """
        try s.db.putMessage(id: "huge", updated: t, data: data)
        let batch = try await collect(s.source)
        #expect(batch.records.count == 1)
        #expect(batch.records.first?.cacheReadTokens == 1)
    }

    /// Edge case "Harness removed": a deleted database takes its records with it.
    @Test func removedDatabaseStopsCounting() async throws {
        let s = try setup("removed")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 10))
        #expect(try await collect(s.source).records.count == 1)
        try FileManager.default.removeItem(at: s.dataDir)
        let batch = try await collect(s.source)
        #expect(batch.records.isEmpty)
        #expect(batch.issues.isEmpty)
    }

    @Test func cwdFallsBackToSessionDirectory() async throws {
        let s = try setup("cwd")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "with", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1, cwd: "/tmp/own-cwd"))
        try s.db.putMessage(id: "without", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1, cwd: nil))
        let batch = try await collect(s.source)
        let byId = Dictionary(uniqueKeysWithValues: batch.records.map { ($0.messageId, $0) })
        #expect(byId["with"]?.project?.rootPath == "/tmp/own-cwd")
        #expect(byId["without"]?.project?.rootPath == "/tmp/session-dir")
    }

    /// FR-010: a cwd inside a git repository resolves to the repository.
    @Test func cwdInsideGitRepositoryResolvesToProject() async throws {
        let s = try setup("git")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let repo = s.home.appendingPathComponent("work/myrepo")
        try FileManager.default.createDirectory(at: repo.appendingPathComponent(".git"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: repo.appendingPathComponent("src"), withIntermediateDirectories: true)
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m", updated: t,
                            data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1, cwd: repo.appendingPathComponent("src").path))
        let batch = try await collect(s.source)
        #expect(batch.records.first?.project?.rootPath == repo.path)
        #expect(batch.records.first?.project?.name == "myrepo")
    }

    @Test func providerHintAndSessionIdComeFromTheRow() async throws {
        let s = try setup("hint")
        defer { try? FileManager.default.removeItem(at: s.home) }
        try s.db.addSession("ses_other", directory: "/tmp/other")
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "v", updated: t, data: OpenCodeFixtureDB.assistant(provider: "google-vertex", created: t, completed: t, input: 1))
        try s.db.putMessage(id: "l", session: "ses_other", updated: t + 1,
                            data: OpenCodeFixtureDB.assistant(provider: "litellm", created: t, completed: t, input: 1))
        _ = try await collect(s.source, vertexConfig())
        let raws = await s.source.rawRecords
        #expect(raws["v"]?.providerHint == "google-vertex")
        #expect(raws["v"]?.sessionId == "ses_1")
        #expect(raws["l"]?.providerHint == "litellm")
        #expect(raws["l"]?.sessionId == "ses_other")
        #expect(raws["l"]?.harness == .openCode)
    }

    @Test func vertexProviderIsAttributedToTheVertexAccount() async throws {
        let s = try setup("attribution")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "v", updated: t, data: OpenCodeFixtureDB.assistant(provider: "google-vertex", created: t, completed: t, input: 1))
        try s.db.putMessage(id: "l", updated: t + 1, data: OpenCodeFixtureDB.assistant(provider: "litellm", created: t, completed: t, input: 1))
        let batch = try await collect(s.source, vertexConfig())
        let byId = Dictionary(uniqueKeysWithValues: batch.records.map { ($0.messageId, $0) })
        #expect(byId["v"]?.accountId == "acc-vertex")
        #expect(byId["l"] != nil)
        #expect(byId["l"]?.accountId == nil)
    }

    @Test func updatedMessageReplacesItsRecord() async throws {
        let s = try setup("update")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: nil, input: 10))
        #expect(try await collect(s.source).records.isEmpty)
        try s.db.putMessage(id: "m", updated: t + 10, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 9, input: 10, output: 5))
        let second = try await collect(s.source)
        #expect(second.records.count == 1)
        #expect(second.records.first?.outputTokens == 5)
        try s.db.putMessage(id: "m", updated: t + 20, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 9, input: 10, output: 8))
        let third = try await collect(s.source)
        #expect(third.records.count == 1)
        #expect(third.records.first?.outputTokens == 8)
    }

    /// FR-004: after the first read only changed rows are read.
    @Test func unchangedDatabaseReadsNoRows() async throws {
        let s = try setup("watermark")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        for i in 0..<3 {
            try s.db.putMessage(id: "m\(i)", updated: t + Int64(i), data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        }
        #expect(try await collect(s.source).records.count == 3)
        #expect(await s.source.lastRowsRead == 3)
        #expect(try await collect(s.source).records.count == 3)
        #expect(await s.source.lastRowsRead == 0)
        try s.db.putMessage(id: "m3", updated: t + 10, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.count == 4)
        #expect(await s.source.lastRowsRead == 1)
    }

    /// A row committed later in the same millisecond as the watermark is
    /// still read; rows already read at the watermark are not counted again.
    @Test func rowInTheWatermarkMillisecondIsNotMissed() async throws {
        let s = try setup("same-ms")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "a", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.count == 1)
        try s.db.putMessage(id: "b", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.count == 2)
        #expect(await s.source.lastRowsRead == 1)
        #expect(try await collect(s.source).records.count == 2)
        #expect(await s.source.lastRowsRead == 0)
    }

    /// Deleted messages (for example with their session) stop counting.
    @Test func deletedMessageStopsCounting() async throws {
        let s = try setup("deleted")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "keep", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        try s.db.putMessage(id: "gone", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.count == 2)
        try s.db.exec("DELETE FROM message WHERE id = 'gone'")
        #expect(try await collect(s.source).records.map(\.messageId) == ["keep"])
    }

    /// FR-005, SC-004: a locked database keeps the previous records, stale.
    @Test func lockedDatabaseReturnsPreviousRecordsAsStale() async throws {
        let s = try setup("locked")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "m", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 4))
        #expect(try await collect(s.source).records.count == 1)

        try s.db.putMessage(id: "m2", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 4))
        try s.db.exec("BEGIN EXCLUSIVE")
        let locked = try await collect(s.source)
        #expect(locked.records.map(\.messageId) == ["m"])
        #expect(locked.staleHarnesses == [.openCode])
        #expect(locked.issues.count == 1)
        #expect(locked.issues.first?.contains("OpenCode") == true)
        try s.db.exec("COMMIT")

        let after = try await collect(s.source)
        #expect(after.records.count == 2)
        #expect(after.issues.isEmpty)
        #expect(after.staleHarnesses.isEmpty)
    }

    @Test func missingDatabaseYieldsNothing() async throws {
        let home = try makeTempDirectory("opencode-missing")
        defer { try? FileManager.default.removeItem(at: home) }
        let source = try OpenCodeSource(paths: Paths(home: home))
        let batch = try await collect(source)
        #expect(batch.records.isEmpty)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
    }

    @Test func erroredMessageCountsAndZeroTokenMessageDoesNot() async throws {
        let s = try setup("errors")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "err", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 12, error: true))
        try s.db.putMessage(id: "zero", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: t))
        let batch = try await collect(s.source)
        #expect(batch.records.map(\.messageId) == ["err"])
        #expect(batch.records.first?.inputTokens == 12)
    }

    @Test func recordsBeforeTheWindowArePruned() async throws {
        let s = try setup("prune")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let old = ms("2026-10-01T10:00:00Z")
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "old", updated: t, data: OpenCodeFixtureDB.assistant(created: old, completed: old, input: 1))
        try s.db.putMessage(id: "new", updated: t + 1, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.map(\.messageId) == ["new"])
    }

    /// Adding an account changes the attributor fingerprint: stored records
    /// are re-attributed without reading rows again.
    @Test func fingerprintChangeReattributesWithoutRereading() async throws {
        let s = try setup("fingerprint")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "v", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        #expect(try await collect(s.source).records.first?.accountId == nil)
        let second = try await collect(s.source, vertexConfig())
        #expect(await s.source.lastRowsRead == 0)
        #expect(second.records.first?.accountId == "acc-vertex")
    }

    /// spec 038 FR-006, research R5: after a time-out the next refresh
    /// re-attributes the stored records without reading rows again, and
    /// each refresh logs the sat-out account once.
    @Test func timeOutReattributesNextRefreshWithoutRereading() async throws {
        let s = try setup("sit-out")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "v", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        var configuration = vertexConfig()
        configuration.accounts.append(Account(id: "acc-slow", displayName: "Slow", kind: .tokenBased(TokenBasedSettings(
            membership: .ownBudget(BudgetSettings(budgetUSD: 60)), harness: .openCode,
            sessionKind: .openCodeVertex, condition: MatchCondition(field: .anywhere, operator: .regex, text: "(.+)+QQQ$")))))
        let line = #"[opencode] account "Slow": condition took longer than 50 ms on one record and was skipped for the rest of this refresh"#

        let first = try await collect(s.source, configuration)
        #expect(first.records.count == 1)
        // The sat-out message goes through the remaining accounts (FR-007).
        #expect(first.records.first?.accountId == "acc-vertex")
        #expect(await s.source.reattributeNext)
        #expect(try String(contentsOf: s.logURL, encoding: .utf8).components(separatedBy: line).count - 1 == 1)

        // The retry skips the value the rule ran out of time on (the match
        // memory): no time-out, nothing more to retry (SC-004).
        _ = try await collect(s.source, configuration)
        #expect(await s.source.lastRowsRead == 0)
        #expect(try String(contentsOf: s.logURL, encoding: .utf8).components(separatedBy: line).count - 1 == 1)
        #expect(await s.source.reattributeNext == false)

        let third = try await collect(s.source, configuration)
        #expect(await s.source.lastRowsRead == 0)
        #expect(third.records.count == 1)
        #expect(third.records.first?.accountId == "acc-vertex")
        #expect(try String(contentsOf: s.logURL, encoding: .utf8).components(separatedBy: line).count - 1 == 1)
    }

    /// spec 038 FR-007, SC-005: the retries of every database run before
    /// any database's new rows, as in `LogIndex`, so a database that gets a
    /// new slow message before every refresh cannot make the condition sit
    /// out for another database's retries: the retry times out, the
    /// condition is given up, and the retries settle.
    @Test func retriesOfEveryDatabaseRunBeforeNewRows() async throws {
        let s = try setup("sit-out-two")
        defer { try? FileManager.default.removeItem(at: s.home) }
        let other = try OpenCodeFixtureDB(directory: s.home.appendingPathComponent("oc-b"))
        try other.addSession("ses_1", directory: "/tmp/session-dir")
        let t = ms("2026-10-12T10:00:00Z")
        try s.db.putMessage(id: "a1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        try other.putMessage(id: "b1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 2))
        var configuration = vertexConfig()
        configuration.openCodeDirectories = ["~/oc-b"]
        configuration.accounts.append(Account(id: "acc-slow", displayName: "Slow", kind: .tokenBased(TokenBasedSettings(
            membership: .ownBudget(BudgetSettings(budgetUSD: 60)), harness: .openCode,
            sessionKind: .openCodeVertex, condition: MatchCondition(field: .anywhere, operator: .regex, text: "(.+)+QQQ$")))))

        let first = try await collect(s.source, configuration)
        #expect(first.records.count == 2)
        #expect(await s.source.reattributeNext)
        // Each refresh brings a new slow message into the first database.
        for refresh in 2...3 {
            let at = t + Int64(refresh)
            try s.db.putMessage(id: "a\(refresh)", updated: at,
                                data: OpenCodeFixtureDB.assistant(created: at, completed: at, input: refresh + 10))
            let batch = try await collect(s.source, configuration)
            #expect(batch.records.count == refresh + 1)
            #expect(await s.source.reattributeNext == false)
        }
    }
}

/// spec 047 FR-001, FR-002, FR-005, FR-007, FR-008, FR-009: reading the
/// OpenCode 2.x layout next to the v1 layout.
@Suite struct OpenCode2ReadTests {
    let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))
    let now = isoDate("2026-10-13T12:00:00Z")

    func collect(_ source: OpenCodeSource, _ configuration: Configuration = Configuration()) async throws -> RecordBatch {
        let output = try await source.collect(context: RefreshContext(configuration: configuration, window: window, now: now))
        guard case .recordBatch(let batch) = output else {
            Issue.record("expected a record batch")
            return RecordBatch()
        }
        return batch
    }

    func vertexConfig() -> Configuration {
        Configuration(accounts: [
            // OpenCode usage needs an OpenCode account (spec 037 FR-008).
            Account(id: "acc-vertex", displayName: "Vertex",
                    kind: .tokenBased(TokenBasedSettings(membership: .ownBudget(BudgetSettings(budgetUSD: 60)), harness: .openCode))),
        ])
    }

    /// SC-001: a 2.x fixture whose messages are equivalent to a v1 fixture
    /// produces the same records: same count, completion times, token totals
    /// (reasoning inside output, spec 006 FR-008b), models, provider hints
    /// and session folders.
    @Test func openCode2MessagesProduceTheSameRecordsAsV1() async throws {
        let t = ms("2026-10-12T10:00:00Z")
        let messages = [
            SyntheticMessage(id: "msg_a", created: t, completed: t + 1_000, input: 3, output: 22, reasoning: 7,
                             cacheRead: 17_008, cacheWrite: 22),
            SyntheticMessage(id: "msg_b", session: "ses_2", sessionDirectory: "/tmp/oc-session-two",
                             created: t + 2_000, completed: t + 6_000, input: 1_000, output: 2_000, reasoning: 500,
                             cacheRead: 3_000, cacheWrite: 400, cwd: nil),
            // No session row: the message still counts, with no session
            // folder (spec 047 edge case).
            SyntheticMessage(id: "msg_c", session: "ses_gone", sessionDirectory: nil,
                             created: t + 3_000, completed: t + 7_000, input: 9, output: 8, cwd: nil),
        ]
        var batches: [RecordBatch] = []
        var raws: [[String: RawUsageRecord]] = []
        for (name, v1) in [("opencode-equiv-v1", true), ("opencode-equiv-2x", false)] {
            let home = try makeTempDirectory(name)
            defer { try? FileManager.default.removeItem(at: home) }
            let dataDir = home.appendingPathComponent(".local/share/opencode")
            if v1 {
                let db = try OpenCodeFixtureDB(directory: dataDir)
                for (i, message) in messages.enumerated() { try db.put(message, updated: t + Int64(i)) }
            } else {
                let db = try OpenCode2FixtureDB(directory: dataDir)
                for (i, message) in messages.enumerated() { try db.put(message, updated: t + Int64(i)) }
            }
            let source = try OpenCodeSource(paths: Paths(home: home))
            batches.append(try await collect(source, vertexConfig()))
            raws.append(await source.rawRecords)
        }
        #expect(batches[0].records.count == 3)
        #expect(batches[1].records.count == 3)
        #expect(batches[0].records == batches[1].records)
        #expect(raws[0] == raws[1])

        let byId = Dictionary(uniqueKeysWithValues: batches[1].records.map { ($0.messageId, $0) })
        let a = try #require(byId["msg_a"])
        #expect(a.harness == .openCode)
        #expect(a.timestamp == Date(timeIntervalSince1970: TimeInterval(t + 1_000) / 1000))
        #expect(a.inputTokens == 3)
        #expect(a.outputTokens == 29)
        #expect(a.reasoningTokens == 7)
        #expect(a.cacheReadTokens == 17_008)
        #expect(a.cacheWrite5mTokens == 22)
        #expect(a.model == "claude-opus-4-6@default")
        #expect(a.canonicalModel == "claude-opus-4-6")
        #expect(a.project?.rootPath == "/tmp/oc-project")
        // The session folder comes from `session_v2.directory` (FR-002).
        #expect(byId["msg_b"]?.project?.rootPath == "/tmp/oc-session-two")
        // The message without a session row still counts, with no session
        // folder (spec 047 edge case).
        let c = try #require(byId["msg_c"])
        #expect(c.project == nil)
        #expect(c.inputTokens == 9)
        // The provider hint comes from `model.providerID` (FR-002).
        #expect(raws[1]["msg_a"]?.providerHint == "google-vertex")
        #expect(raws[1]["msg_a"]?.sessionId == "ses_1")
    }

    /// FR-008: `session_message.type` values other than `assistant` produce
    /// no usage record, like non-assistant v1 messages. A `user` row that
    /// carries assistant-shaped data counts neither: the row's type, not
    /// its data, selects it.
    @Test func openCode2UserAndIdleRowsDoNotCount() async throws {
        let home = try makeTempDirectory("opencode-2x-types")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m_assistant", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 5))
        try db.putMessage(id: "m_user", type: "user", updated: t + 1, data: OpenCode2FixtureDB.user(created: t))
        try db.putMessage(id: "m_idle", type: "idle", updated: t + 2, data: OpenCode2FixtureDB.idle(created: t))
        try db.putMessage(id: "m_mismatch", type: "user", updated: t + 3,
                          data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 7))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m_assistant"])
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
    }

    /// FR-001, FR-008: `session_part` is never read. A part row carrying
    /// assistant-shaped data changes nothing: no extra record, no extra
    /// row read, no token of it in the message's record.
    @Test func sessionPartRowsAreNeverRead() async throws {
        let home = try makeTempDirectory("opencode-2x-session-part")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m1", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 10))
        try db.run("INSERT INTO session_part (message_id, session_id, ordinal, type, time_created, time_updated, data) "
                   + "VALUES (?1, ?2, ?3, 'text', ?4, ?4, ?5)",
                   ["m1", "ses_1", Int64(1), t, OpenCode2FixtureDB.assistant(created: t, completed: t, input: 99, output: 99)])
        let source = try OpenCodeSource(paths: Paths(home: home))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m1"])
        #expect(batch.records.first?.inputTokens == 10)
        #expect(await source.lastRowsRead == 1)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
    }

    /// OpenCode runs in WAL mode in both layouts: rows that are committed
    /// but not yet checkpointed are read, and an open write transaction
    /// neither blocks the refresh nor makes it stale (FR-005, SC-004).
    @Test func walModeTwoXDatabaseWithOpenWriterIsRead() async throws {
        let home = try makeTempDirectory("opencode-2x-wal")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"), journalMode: "WAL")
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m1", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let first = try await collect(source)
        #expect(first.records.map(\.messageId) == ["m1"])

        try db.exec("BEGIN IMMEDIATE")
        try db.putMessage(id: "m2", updated: t + 10, data: OpenCode2FixtureDB.assistant(created: t, completed: t + 10, input: 20))
        let during = try await collect(source)
        #expect(during.staleHarnesses.isEmpty)
        #expect(during.issues.isEmpty)
        #expect(during.records.map(\.messageId) == ["m1"])
        try db.exec("COMMIT")

        let after = try await collect(source)
        #expect(after.records.map(\.messageId) == ["m1", "m2"])
    }

    /// FR-007: pricing and attribution keep the v1 rules: OpenCode's own
    /// `cost` is ignored (spec 006 FR-019) and a provider matching no
    /// account lands under Unassigned (spec 006 FR-015).
    @Test func openCode2CostIsIgnoredAndUnknownProviderIsUnassigned() async throws {
        let home = try makeTempDirectory("opencode-2x-unassigned")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m_enmaas", updated: t,
                          data: OpenCode2FixtureDB.assistant(provider: "enmaas", created: t, completed: t, input: 1_000, cost: 123.45))
        try db.putMessage(id: "m_vertex", updated: t + 1,
                          data: OpenCode2FixtureDB.assistant(provider: "google-vertex", created: t, completed: t, input: 1_000, cost: 123.45))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let batch = try await collect(source, vertexConfig())
        let byId = Dictionary(uniqueKeysWithValues: batch.records.map { ($0.messageId, $0) })
        #expect(byId["m_enmaas"]?.accountId == nil)
        #expect(byId["m_vertex"]?.accountId == "acc-vertex")
        let expected = try PriceTable.builtIn().cost(model: "claude-opus-4-6", input: 1_000, output: 0, cacheWrite5m: 0,
                                                     cacheWrite1h: 0, cacheRead: 0)
        #expect(expected != nil)
        #expect(byId["m_enmaas"]?.costUSD == expected)
    }

    /// FR-001: the v1 check runs first, so a database holding both layouts'
    /// ordinary tables reads as v1 and its `session_message` rows are not
    /// read.
    @Test func openCode2TablesDoNotWinOverV1Tables() async throws {
        let home = try makeTempDirectory("opencode-both-layouts")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let db = try OpenCodeFixtureDB(directory: dataDir)
        try db.exec(OpenCode2Schema.sessionV2)
        try db.exec(OpenCode2Schema.sessionMessage)
        try db.exec(OpenCode2Schema.sessionPart)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m_v1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 4))
        let data2x = OpenCode2FixtureDB.assistant(created: t, completed: t, input: 8).replacingOccurrences(of: "'", with: "''")
        try db.exec("INSERT INTO session_message (id, session_id, type, seq, time_created, time_updated, data) "
                    + "VALUES ('m_2x', 'ses_1', 'assistant', 1, \(t), \(t), '\(data2x)')")
        let source = try OpenCodeSource(paths: Paths(home: home))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m_v1"])
        #expect(await source.lastRowsRead == 1)
    }

    /// FR-005: an empty 2.x database reads zero records with no error and
    /// the same log lines as an empty v1 database, with no layout mention.
    @Test func emptyOpenCode2DatabaseReadsZeroRecords() async throws {
        let home = try makeTempDirectory("opencode-2x-empty")
        defer { try? FileManager.default.removeItem(at: home) }
        let url = try makeOpenCode2Database(in: home.appendingPathComponent(".local/share/opencode"))
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        let batch = try await collect(source)
        #expect(batch.records.isEmpty)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.components(separatedBy: "[opencode] \(url.path): 0 record(s) in window, 0 row(s) read").count - 1 == 1)
        #expect(!text.contains("2.x"))
        #expect(!text.contains("not supported"))
        #expect(!text.contains(": error:"))
    }

    /// FR-005: the stopgap's "not supported yet" failure is gone: a 2.x
    /// database with messages counts, with no issue and not stale.
    @Test func openCode2MessagesAreCounted() async throws {
        let home = try makeTempDirectory("opencode-2x-messages")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m1", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 4))
        try db.putMessage(id: "m2", updated: t + 1, data: OpenCode2FixtureDB.assistant(created: t, completed: t + 1, input: 6))
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m1", "m2"])
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        #expect(try String(contentsOf: logURL, encoding: .utf8).contains("2 record(s) in window, 2 row(s) read"))
    }

    /// FR-003, spec edge case: a database that changes its layout between
    /// refreshes is read as new, so messages the migration did not carry
    /// over stop counting.
    @Test func layoutSwapToAnEmptyDatabaseLosesTheOldRecords() async throws {
        let home = try makeTempDirectory("opencode-2x-swap")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let t = ms("2026-10-12T10:00:00Z")
        do {
            let v1 = try OpenCodeFixtureDB(directory: dataDir)
            try v1.addSession("ses_1", directory: "/tmp/oc-session-one")
            try v1.putMessage(id: "m_v1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 4))
        }
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.map(\.messageId) == ["m_v1"])

        try FileManager.default.removeItem(at: dataDir.appendingPathComponent("opencode.db"))
        try makeOpenCode2Database(in: dataDir)
        let batch = try await collect(source)
        #expect(batch.records.isEmpty)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
    }

    /// FR-003: a database whose layout changed since its last read is read
    /// as new: the watermark resets, so an in-place upgrade that carries
    /// rows with older `time_updated` values loses nothing a first read
    /// would find.
    @Test func layoutChangeToTwoXResetsTheIncrementalState() async throws {
        let home = try makeTempDirectory("opencode-layout-reset-2x")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let t = ms("2026-10-12T10:00:00Z")
        let later = ms("2026-10-12T14:00:00Z")
        do {
            let v1 = try OpenCodeFixtureDB(directory: dataDir)
            try v1.addSession("ses_1", directory: "/tmp/oc-session-one")
            try v1.putMessage(id: "m_v1", updated: later,
                              data: OpenCodeFixtureDB.assistant(created: later, completed: later, input: 4))
        }
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.map(\.messageId) == ["m_v1"])

        try FileManager.default.removeItem(at: dataDir.appendingPathComponent("opencode.db"))
        let two = try OpenCode2FixtureDB(directory: dataDir)
        try two.addSession("ses_1", directory: "/tmp/oc-session-one")
        try two.putMessage(id: "m_2x", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 6))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m_2x"])
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        #expect(await source.lastRowsRead == 1)
    }

    /// FR-003: the same in the other direction, a 2.x database whose file
    /// becomes a v1 one.
    @Test func layoutChangeToV1ResetsTheIncrementalState() async throws {
        let home = try makeTempDirectory("opencode-layout-reset-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let t = ms("2026-10-12T10:00:00Z")
        let later = ms("2026-10-12T14:00:00Z")
        do {
            let two = try OpenCode2FixtureDB(directory: dataDir)
            try two.addSession("ses_1", directory: "/tmp/oc-session-one")
            try two.putMessage(id: "m_2x", updated: later,
                               data: OpenCode2FixtureDB.assistant(created: later, completed: later, input: 4))
        }
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.map(\.messageId) == ["m_2x"])

        try FileManager.default.removeItem(at: dataDir.appendingPathComponent("opencode.db"))
        let v1 = try OpenCodeFixtureDB(directory: dataDir)
        try v1.addSession("ses_1", directory: "/tmp/oc-session-one")
        try v1.putMessage(id: "m_v1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 6))
        let batch = try await collect(source)
        #expect(batch.records.map(\.messageId) == ["m_v1"])
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        #expect(await source.lastRowsRead == 1)
    }

    /// FR-003: messages deleted from a 2.x database disappear from the next
    /// refresh, like deleted v1 messages.
    @Test func deletedOpenCode2MessagesStopCounting() async throws {
        let home = try makeTempDirectory("opencode-2x-deleted")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m_keep", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 1))
        try db.putMessage(id: "m_gone", updated: t + 1, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 1))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.count == 2)
        try db.exec("DELETE FROM session_message WHERE id = 'm_gone'")
        #expect(try await collect(source).records.map(\.messageId) == ["m_keep"])
    }

    /// SC-002: one refresh over a v1 database with messages, a 2.x
    /// database with messages and an empty 2.x database yields the union
    /// with no error, and the empty one logs like an empty v1 database.
    @Test func mixedRefreshReadsBothLayoutsAndAnEmptyTwoX() async throws {
        let home = try makeTempDirectory("opencode-mixed")
        defer { try? FileManager.default.removeItem(at: home) }
        let t = ms("2026-10-12T10:00:00Z")
        let v1 = try OpenCodeFixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try v1.addSession("ses_1", directory: "/tmp/oc-session-one")
        try v1.putMessage(id: "m_v1", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        let two = try OpenCode2FixtureDB(directory: home.appendingPathComponent("oc-2x"))
        try two.addSession("ses_1", directory: "/tmp/oc-session-two")
        try two.putMessage(id: "m_2x", updated: t, data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 2))
        try makeOpenCode2Database(in: home.appendingPathComponent("oc-empty"))

        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        var configuration = Configuration()
        configuration.openCodeDirectories = ["~/oc-2x", "~/oc-empty"]
        let batch = try await collect(source, configuration)
        #expect(batch.records.map(\.messageId).sorted() == ["m_2x", "m_v1"])
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        let emptyLine = "[opencode] \(home.path)/oc-empty/opencode.db: 0 record(s) in window, 0 row(s) read"
        #expect(text.components(separatedBy: emptyLine).count - 1 == 1)
        #expect(!text.contains("not supported"))
    }

    /// FR-004, SC-003: a message that appears without a completion time
    /// produces no record and is re-examined on every later refresh until
    /// it completes, whatever the watermark; once completed it counts
    /// exactly once, without any other database change or a `time_updated`
    /// bump.
    @Test(arguments: [false, true]) func incompleteMessageCountsOnceCompleted(twoX: Bool) async throws {
        let home = try makeTempDirectory(twoX ? "opencode-incomplete-2x" : "opencode-incomplete-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try EitherLayoutFixture(directory: home.appendingPathComponent(".local/share/opencode"), twoX: twoX)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m", updated: t, data: db.assistant(created: t, completed: nil, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.isEmpty)

        // Completes with the same `time_updated`: only the re-selection by
        // id finds it.
        try db.putMessage(id: "m", updated: t, data: db.assistant(created: t, completed: t + 500, input: 10, output: 5))
        let second = try await collect(source)
        #expect(second.records.map(\.messageId) == ["m"])
        #expect(second.records.first?.outputTokens == 5)
        #expect(await source.lastRowsRead == 1)

        // It never counts twice.
        let third = try await collect(source)
        #expect(third.records.map(\.messageId) == ["m"])
        #expect(await source.lastRowsRead == 0)
    }

    /// FR-004: counting no longer depends on the harness bumping
    /// `time_updated` when a message completes: a v1 message whose
    /// `time_updated` lies more than the one-hour re-read margin below the
    /// watermark still counts once it completes.
    @Test func v1IncompleteMessageCountsAfterTheMargin() async throws {
        let home = try makeTempDirectory("opencode-incomplete-margin")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCodeFixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        let later = t + 2 * OpenCodeSource.readMarginMilliseconds
        try db.putMessage(id: "m_open", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: nil, input: 10))
        try db.putMessage(id: "m_bump", updated: later,
                          data: OpenCodeFixtureDB.assistant(created: later, completed: later, input: 1))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let first = try await collect(source)
        #expect(first.records.map(\.messageId) == ["m_bump"])

        // `m_open` completes without a bump: its `time_updated` stays below
        // the watermark, outside the re-read margin.
        try db.putMessage(id: "m_open", updated: t,
                          data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 10, output: 5))
        let second = try await collect(source)
        #expect(second.records.map(\.messageId).sorted() == ["m_bump", "m_open"])
        #expect(await source.lastRowsRead == 1)

        let third = try await collect(source)
        #expect(third.records.map(\.messageId).sorted() == ["m_bump", "m_open"])
        #expect(await source.lastRowsRead == 0)
    }

    /// FR-004: an incomplete row deleted before it completes leaves the
    /// incomplete set: it never counts and nothing is re-read for it.
    @Test(arguments: [false, true]) func deletedIncompleteRowLeavesTheSet(twoX: Bool) async throws {
        let home = try makeTempDirectory(twoX ? "opencode-incomplete-deleted-2x" : "opencode-incomplete-deleted-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try EitherLayoutFixture(directory: home.appendingPathComponent(".local/share/opencode"), twoX: twoX)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m_open", updated: t, data: db.assistant(created: t, completed: nil, input: 10))
        try db.putMessage(id: "m_done", updated: t + 1, data: db.assistant(created: t, completed: t, input: 2))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.map(\.messageId) == ["m_done"])

        try db.deleteMessage(id: "m_open")
        let second = try await collect(source)
        #expect(second.records.map(\.messageId) == ["m_done"])
        #expect(second.issues.isEmpty)
        #expect(second.staleHarnesses.isEmpty)
        #expect(await source.lastRowsRead == 0)
        let third = try await collect(source)
        #expect(third.records.map(\.messageId) == ["m_done"])
        #expect(await source.lastRowsRead == 0)
    }

    /// FR-003 with FR-004: an in-place upgrade that carries a streaming
    /// message into the new layout keeps it tracked: the incomplete set is
    /// rebuilt by the reset, not shadowed by the old layout's set, so the
    /// message counts when it completes without a `time_updated` bump.
    @Test func layoutChangeKeepsACarriedStreamingMessageTracked() async throws {
        let home = try makeTempDirectory("opencode-layout-streaming")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let t = ms("2026-10-12T10:00:00Z")
        do {
            let v1 = try OpenCodeFixtureDB(directory: dataDir)
            try v1.addSession("ses_1", directory: "/tmp/oc-session-one")
            try v1.putMessage(id: "m", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: nil, input: 10))
        }
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.isEmpty)

        // The upgrade carries the still-streaming message into the 2.x
        // layout, rewriting its `time_updated`.
        try FileManager.default.removeItem(at: dataDir.appendingPathComponent("opencode.db"))
        let two = try OpenCode2FixtureDB(directory: dataDir)
        try two.addSession("ses_1", directory: "/tmp/oc-session-one")
        try two.putMessage(id: "m", updated: t + 5_000, data: OpenCode2FixtureDB.assistant(created: t, completed: nil, input: 10))
        #expect(try await collect(source).records.isEmpty)

        try two.putMessage(id: "m", updated: t + 5_000,
                           data: OpenCode2FixtureDB.assistant(created: t, completed: t + 6_000, input: 10, output: 5))
        let third = try await collect(source)
        #expect(third.records.map(\.messageId) == ["m"])
    }

    /// FR-004: a completion without a `time_updated` bump counts once and
    /// keeps counting: the deletion proxy only prunes records whose row
    /// its live-id query covered, so a row last updated before the window
    /// start is not mistaken for a deleted one.
    @Test(arguments: [false, true]) func noBumpCompletionAcrossTheWindowStartStaysCounted(twoX: Bool) async throws {
        let home = try makeTempDirectory(twoX ? "opencode-nobump-2x" : "opencode-nobump-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try EitherLayoutFixture(directory: home.appendingPathComponent(".local/share/opencode"), twoX: twoX)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        // The row appears shortly before the window start, inside the
        // re-read margin, and completes inside the window without its
        // `time_updated` being bumped.
        let streaming = ms("2026-10-11T23:30:00Z")
        let completed = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m", updated: streaming, data: db.assistant(created: streaming, completed: nil, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.isEmpty)

        try db.putMessage(id: "m", updated: streaming,
                          data: db.assistant(created: streaming, completed: completed, input: 10, output: 5))
        let second = try await collect(source)
        #expect(second.records.map(\.messageId) == ["m"])

        let third = try await collect(source)
        #expect(third.records.map(\.messageId) == ["m"])
        #expect(await source.lastRowsRead == 0)
    }

    /// FR-003 with FR-004: a no-bump completion inside the re-read margin
    /// band stops counting once its row is deleted. The live-id query
    /// covers the band, so the row's absence proves the deletion; only a
    /// record below the band keeps counting, because its absence proves
    /// nothing.
    @Test(arguments: [false, true]) func deletedNoBumpCompletionInTheMarginBandStopsCounting(twoX: Bool) async throws {
        let home = try makeTempDirectory(twoX ? "opencode-nobump-deleted-2x" : "opencode-nobump-deleted-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try EitherLayoutFixture(directory: home.appendingPathComponent(".local/share/opencode"), twoX: twoX)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        // The row appears inside the re-read margin before the window
        // start and completes inside the window without its
        // `time_updated` being bumped.
        let streaming = ms("2026-10-11T23:30:00Z")
        let completed = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m", updated: streaming, data: db.assistant(created: streaming, completed: nil, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.isEmpty)

        try db.putMessage(id: "m", updated: streaming,
                          data: db.assistant(created: streaming, completed: completed, input: 10, output: 5))
        let second = try await collect(source)
        #expect(second.records.map(\.messageId) == ["m"])

        try db.deleteMessage(id: "m")
        let third = try await collect(source)
        #expect(third.records.isEmpty)
        #expect(third.issues.isEmpty)
        #expect(third.staleHarnesses.isEmpty)
    }

    /// FR-004 on a rolling window: a tracked no-bump completion whose row
    /// falls below the live-id band keeps counting, because its absence
    /// from the band proves nothing. The band moves with the window start,
    /// so a later window is what makes the row below-band, and the record
    /// stays even after the row is deleted.
    @Test(arguments: [false, true]) func belowBandNoBumpCompletionKeepsCounting(twoX: Bool) async throws {
        let home = try makeTempDirectory(twoX ? "opencode-belowband-2x" : "opencode-belowband-v1")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try EitherLayoutFixture(directory: home.appendingPathComponent(".local/share/opencode"), twoX: twoX)
        try db.addSession("ses_1", directory: "/tmp/oc-session-one")
        // The row appears before the first window's start, inside its
        // re-read margin, and completes inside the second window without
        // its `time_updated` being bumped.
        let streaming = ms("2026-10-11T23:30:00Z")
        let completed = ms("2026-10-13T03:00:00Z")
        try db.putMessage(id: "m", updated: streaming, data: db.assistant(created: streaming, completed: nil, input: 10))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source).records.isEmpty)

        try db.putMessage(id: "m", updated: streaming,
                          data: db.assistant(created: streaming, completed: completed, input: 10, output: 5))
        #expect(try await collect(source).records.map(\.messageId) == ["m"])

        // The window rolls forward past the row's `time_updated`: the
        // live-id band now starts after the row was last updated, so only
        // the below-band protection keeps the record.
        let later = DateInterval(start: isoDate("2026-10-13T02:00:00Z"), end: window.end)
        func collectInLaterWindow() async throws -> RecordBatch {
            let output = try await source.collect(context: RefreshContext(configuration: Configuration(), window: later, now: now))
            guard case .recordBatch(let batch) = output else {
                Issue.record("expected a record batch")
                return RecordBatch()
            }
            return batch
        }
        #expect(try await collectInLaterWindow().records.map(\.messageId) == ["m"])
        #expect(try await collectInLaterWindow().records.map(\.messageId) == ["m"])

        // Deleting the below-band row changes nothing: its absence from
        // the band proves nothing, so the record keeps counting. The
        // collects must succeed: a failed read would also keep the
        // record, so issues and stale markers are asserted empty.
        try db.deleteMessage(id: "m")
        let afterDeletion = try await collectInLaterWindow()
        #expect(afterDeletion.records.map(\.messageId) == ["m"])
        #expect(afterDeletion.issues.isEmpty)
        #expect(afterDeletion.staleHarnesses.isEmpty)
    }

    /// FR-006, SC-004: profile databases matched through a wildcard entry
    /// are all read in one refresh, each attributing through its own
    /// `session_v2.directory`, and an unchanged match is not opened again
    /// (spec 035 FR-005). The cap of 100 matches and the canonical-path
    /// deduplication stay as their existing spec 035 tests cover them.
    @Test func wildcardMatchedOpenCode2ProfilesAreReadAndSkippedWhenUnchanged() async throws {
        let home = try makeTempDirectory("opencode-2x-wildcard")
        defer { try? FileManager.default.removeItem(at: home) }
        let entry = "~/profiles/opencode/*/data/opencode"
        let profiles = ["alpha", "bravo", "charlie", "delta"]
        let dbs = try profiles.map { profile -> OpenCode2FixtureDB in
            let db = try OpenCode2FixtureDB(directory: home.appendingPathComponent("profiles/opencode/\(profile)/data/opencode"))
            try db.addSession("ses_1", directory: "/tmp/oc-profile-\(profile)")
            let t = ms("2026-10-12T10:00:00Z")
            try db.putMessage(id: "m_\(profile)", updated: t,
                              data: OpenCode2FixtureDB.assistant(created: t, completed: t, input: 3, output: 5, cwd: nil))
            return db
        }
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        var configuration = Configuration()
        configuration.openCodeDirectories = [entry]
        let first = try await collect(source, configuration)
        #expect(first.records.map(\.messageId).sorted() == profiles.map { "m_\($0)" }.sorted())
        #expect(first.issues.isEmpty)
        #expect(first.staleHarnesses.isEmpty)
        #expect(await source.lastRowsRead == 4)
        // Each profile attributes through its own session folder (FR-002).
        let byId = Dictionary(uniqueKeysWithValues: first.records.map { ($0.messageId, $0) })
        #expect(byId["m_alpha"]?.project?.rootPath == "/tmp/oc-profile-alpha")
        #expect(byId["m_delta"]?.project?.rootPath == "/tmp/oc-profile-delta")

        // The unchanged matches are not opened again (spec 035 FR-005).
        let second = try await collect(source, configuration)
        #expect(second.records.count == 4)
        #expect(await source.lastRowsRead == 0)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        for profile in profiles {
            let path = home.appendingPathComponent("profiles/opencode/\(profile)/data/opencode/opencode.db").path
            #expect(text.components(separatedBy: "[opencode] \(path): 1 record(s) in window, unchanged").count - 1 == 1)
        }
    }
}

/// spec 006 FR-003, FR-006, US4.
@Suite struct OpenCodeLocationTests {
    let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))
    let now = isoDate("2026-10-13T12:00:00Z")

    func collect(_ source: OpenCodeSource, _ configuration: Configuration) async throws -> RecordBatch {
        let output = try await source.collect(context: RefreshContext(configuration: configuration, window: window, now: now))
        guard case .recordBatch(let batch) = output else { return RecordBatch() }
        return batch
    }

    @Test func missingConfiguredDirectoryIsAnIssue() async throws {
        let home = try makeTempDirectory("opencode-missing-extra")
        defer { try? FileManager.default.removeItem(at: home) }
        let db = try OpenCodeFixtureDB(directory: home.appendingPathComponent(".local/share/opencode"))
        try db.addSession("ses_1", directory: "/tmp/x")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        let source = try OpenCodeSource(paths: Paths(home: home))
        var configuration = Configuration()
        configuration.openCodeDirectories = ["~/no-such-opencode"]
        let batch = try await collect(source, configuration)
        #expect(batch.records.count == 1)
        #expect(batch.issues.count == 1)
        #expect(batch.issues.first?.contains("OpenCode") == true)
        #expect(batch.issues.first?.contains("no-such-opencode") == true)
        #expect(batch.staleHarnesses.isEmpty)
    }

    @Test func twoPathsToTheSameDatabaseAreReadOnce() async throws {
        let home = try makeTempDirectory("opencode-twice")
        defer { try? FileManager.default.removeItem(at: home) }
        let dataDir = home.appendingPathComponent(".local/share/opencode")
        let db = try OpenCodeFixtureDB(directory: dataDir)
        try db.addSession("ses_1", directory: "/tmp/x")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "m", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t, input: 1))
        try FileManager.default.createSymbolicLink(at: home.appendingPathComponent("oc-link"), withDestinationURL: dataDir)
        let source = try OpenCodeSource(paths: Paths(home: home))
        var configuration = Configuration()
        configuration.openCodeDirectories = ["~/oc-link", "~/.local/share/opencode/"]
        let batch = try await collect(source, configuration)
        #expect(batch.issues.isEmpty)
        #expect(batch.records.count == 1)
        #expect(await source.lastRowsRead == 1)
    }

    /// FR-022: one diagnostic line per location, with counts or the reason.
    @Test func logNamesEveryLocation() async throws {
        let home = try makeTempDirectory("opencode-log")
        defer { try? FileManager.default.removeItem(at: home) }
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        var configuration = Configuration()
        configuration.openCodeDirectories = ["~/no-such-opencode"]
        _ = try await collect(source, configuration)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.contains("INFO [opencode] \(home.path)/.local/share/opencode: skipped, OpenCode not installed"))
        #expect(text.contains("ERROR [opencode] \(home.path)/no-such-opencode: error: data directory not found"))
    }

    /// A default data directory without a database is skipped quietly at
    /// info level, so it stays out of the problems view (design 2026-12-16).
    @Test func defaultDirectoryWithoutADatabaseLogsInfo() async throws {
        let home = try makeTempDirectory("opencode-no-db")
        defer { try? FileManager.default.removeItem(at: home) }
        try FileManager.default.createDirectory(at: home.appendingPathComponent(".local/share/opencode"),
                                                withIntermediateDirectories: true)
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        _ = try await collect(source, Configuration())
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.contains("INFO [opencode] \(home.path)/.local/share/opencode: skipped, no opencode.db"))
    }
}

/// The tables of an OpenCode 2.x database (v2.5.1, issue #15), without
/// indexes and foreign keys.
enum OpenCode2Schema {
    static let sessionV2 = """
    CREATE TABLE session_v2 (id text PRIMARY KEY, project_id text NOT NULL, workspace_id text, parent_id text,
        fork_session_id text, fork_boundary text, slug text NOT NULL, directory text NOT NULL, path text, title text,
        version text NOT NULL, share_url text, summary_additions integer, summary_deletions integer, summary_files integer,
        summary_diffs text, metadata text, cost real DEFAULT 0 NOT NULL, tokens_input integer DEFAULT 0 NOT NULL,
        tokens_output integer DEFAULT 0 NOT NULL, tokens_reasoning integer DEFAULT 0 NOT NULL,
        tokens_cache_read integer DEFAULT 0 NOT NULL, tokens_cache_write integer DEFAULT 0 NOT NULL, revert text,
        permission text, agent text, model text, time_created integer NOT NULL, time_updated integer NOT NULL,
        time_busy integer, time_idle integer, time_viewed integer, idle_outcome text, time_compacting integer,
        time_archived integer, time_suspended integer, resume_attempts integer DEFAULT 0 NOT NULL)
    """
    static let sessionMessage = """
    CREATE TABLE session_message (id text PRIMARY KEY, session_id text NOT NULL, type text NOT NULL, seq integer NOT NULL,
        time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL)
    """
    static let sessionPart = """
    CREATE TABLE session_part (message_id text NOT NULL, session_id text NOT NULL, ordinal integer NOT NULL, type text NOT NULL,
        call_id text, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL,
        PRIMARY KEY(message_id, ordinal))
    """
}

/// Writes `opencode.db` in `directory` with `statements`, with `counter`
/// registered for views that call it. Test-only.
@discardableResult
func writeOpenCodeDatabase(in directory: URL, _ statements: [String]) throws -> URL {
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    let url = directory.appendingPathComponent("opencode.db")
    var db: OpaquePointer?
    guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK, let db else {
        throw OpenCodeFixtureDB.FixtureError(message: "cannot create \(url.path)")
    }
    defer { sqlite3_close(db) }
    registerCounter(db, SQLCallCounter())
    for sql in statements {
        guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
            throw OpenCodeFixtureDB.FixtureError(message: "\(sql): \(String(cString: sqlite3_errmsg(db)))")
        }
    }
    return url
}

/// An empty OpenCode 2.x `opencode.db` (schema only, no rows) in
/// `directory` (spec 047 FR-005). Data-bearing rows come from
/// `OpenCode2FixtureDB`.
@discardableResult
func makeOpenCode2Database(in directory: URL) throws -> URL {
    try writeOpenCodeDatabase(in: directory, [OpenCode2Schema.sessionV2, OpenCode2Schema.sessionMessage, OpenCode2Schema.sessionPart])
}

/// Counts calls of the `counter` SQL function the hardening tests register.
final class SQLCallCounter: @unchecked Sendable {
    var calls = 0
}

/// Registers `counter(x)`, which returns `x` and counts its calls. It is
/// neither innocuous nor direct-only, so an untrusted schema must not call
/// it. Deterministic, as generated columns require. The connection keeps
/// `counter` alive until it closes.
@discardableResult
func registerCounter(_ db: OpaquePointer, _ counter: SQLCallCounter) -> Int32 {
    let function: @convention(c) (OpaquePointer?, Int32, UnsafeMutablePointer<OpaquePointer?>?) -> Void = { context, argc, argv in
        if let data = sqlite3_user_data(context) {
            Unmanaged<SQLCallCounter>.fromOpaque(data).takeUnretainedValue().calls += 1
        }
        if argc > 0, let value = argv?[0] { sqlite3_result_value(context, value) } else { sqlite3_result_null(context) }
    }
    let destroy: @convention(c) (UnsafeMutableRawPointer?) -> Void = { data in
        if let data { Unmanaged<SQLCallCounter>.fromOpaque(data).release() }
    }
    return sqlite3_create_function_v2(db, "counter", 1, SQLITE_UTF8 | SQLITE_DETERMINISTIC,
                                      Unmanaged.passRetained(counter).toOpaque(), function, nil, nil, destroy)
}

/// A virtual table module `prob` whose connect counts its calls and fails.
/// SQLite keeps a pointer to the module, so it lives for the whole run.
private let probeModule: UnsafeMutablePointer<sqlite3_module> = {
    let module = UnsafeMutablePointer<sqlite3_module>.allocate(capacity: 1)
    module.initialize(to: sqlite3_module())
    module.pointee.xConnect = { _, aux, _, _, _, _ in
        if let aux { Unmanaged<SQLCallCounter>.fromOpaque(aux).takeUnretainedValue().calls += 1 }
        return SQLITE_ERROR
    }
    return module
}()

/// Registers `prob` on `db`, counting its connects in `counter`.
@discardableResult
func registerProbeModule(_ db: OpaquePointer, _ counter: SQLCallCounter) -> Int32 {
    let destroy: @convention(c) (UnsafeMutableRawPointer?) -> Void = { data in
        if let data { Unmanaged<SQLCallCounter>.fromOpaque(data).release() }
    }
    return sqlite3_create_module_v2(db, "prob", probeModule, Unmanaged.passRetained(counter).toOpaque(), destroy)
}

/// Spec 015 FR-008, FR-009, SC-004, research R4: the OpenCode database is
/// read with untrusted schema code disabled, and `message` and `session`
/// must be tables, not views.
@Suite struct OpenCodeHardeningTests {
    let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))
    let now = isoDate("2026-10-13T12:00:00Z")

    enum Craft { case messageView, sessionView, generatedData, virtualMessage }

    /// A crafted `opencode.db` in `directory` with one completed assistant
    /// message whose data passes through `counter`.
    func craft(_ kind: Craft, in directory: URL) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("opencode.db")
        var db: OpaquePointer?
        guard sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READWRITE | SQLITE_OPEN_CREATE, nil) == SQLITE_OK, let db else {
            throw OpenCodeFixtureDB.FixtureError(message: "cannot create \(url.path)")
        }
        defer { sqlite3_close(db) }
        registerCounter(db, SQLCallCounter())
        let t = ms("2026-10-12T10:00:00Z")
        let data = OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 3, output: 5)
            .replacingOccurrences(of: "'", with: "''")
        let statements: [String]
        switch kind {
        case .messageView:
            statements = [
                "CREATE TABLE session (id text PRIMARY KEY, directory text NOT NULL)",
                "CREATE TABLE raw (id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL)",
                "CREATE VIEW message AS SELECT id, session_id, time_created, time_updated, counter(data) AS data FROM raw",
                "INSERT INTO raw VALUES ('msg_1', 'ses_1', \(t), \(t), '\(data)')",
            ]
        case .sessionView:
            statements = [
                "CREATE TABLE raw_session (id text PRIMARY KEY, directory text NOT NULL)",
                "CREATE VIEW session AS SELECT id, counter(directory) AS directory FROM raw_session",
                "CREATE TABLE message (id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL)",
                "INSERT INTO raw_session VALUES ('ses_1', '/tmp/session-dir')",
                "INSERT INTO message VALUES ('msg_1', 'ses_1', \(t), \(t), '\(data)')",
            ]
        case .generatedData:
            statements = [
                "CREATE TABLE session (id text PRIMARY KEY, directory text NOT NULL)",
                "CREATE TABLE message (id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, raw text NOT NULL, data text GENERATED ALWAYS AS (counter(raw)) VIRTUAL)",
                "INSERT INTO message (id, session_id, time_created, time_updated, raw) VALUES ('msg_1', 'ses_1', \(t), \(t), '\(data)')",
            ]
        case .virtualMessage:
            statements = [
                "CREATE TABLE session (id text PRIMARY KEY, directory text NOT NULL)",
                "CREATE VIRTUAL TABLE message USING fts5(id, session_id, time_created, time_updated, data)",
                "INSERT INTO message VALUES ('msg_1', 'ses_1', \(t), \(t), '\(data)')",
            ]
        }
        for sql in statements {
            guard sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK else {
                throw OpenCodeFixtureDB.FixtureError(message: "\(sql): \(String(cString: sqlite3_errmsg(db)))")
            }
        }
        return url
    }

    /// Reads through `readRows` with `counter` registered on the reader's
    /// connection; returns the error, if any.
    func readWithCounter(_ url: URL, _ counter: SQLCallCounter) -> Error? {
        do {
            _ = try OpenCodeSource.readRows(path: url.path, from: 0, liveSince: 0) { db in
                guard registerCounter(db, counter) == SQLITE_OK else { throw OpenCodeFixtureDB.FixtureError(message: "register") }
            }
            return nil
        } catch {
            return error
        }
    }

    @Test(arguments: [Craft.messageView, .sessionView])
    func viewsInPlaceOfTheTablesAreRefused(_ kind: Craft) throws {
        let dir = try makeTempDirectory("opencode-view")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(kind, in: dir)
        let counter = SQLCallCounter()
        let error = readWithCounter(url, counter)
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains(kind == .messageView ? "message" : "session"))
        #expect(counter.calls == 0)
    }

    /// A virtual table is listed with type `table` in `sqlite_schema`, but
    /// its module code runs on data from the file, so it is refused too.
    /// The kind comes from the parsed schema, so a stored text spelled to
    /// dodge a text check ("CREATE<TAB>VIRTUAL TABLE", patched into the file
    /// as SQLite refuses to change its schema table) is refused too.
    @Test(arguments: [false, true])
    func virtualTableInPlaceOfMessageIsRefused(oddSpelling: Bool) throws {
        let dir = try makeTempDirectory("opencode-virtual")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(.virtualMessage, in: dir)
        if oddSpelling {
            var bytes = try Data(contentsOf: url)
            let canonical = Data("CREATE VIRTUAL TABLE message".utf8)
            let range = try #require(bytes.range(of: canonical))
            bytes[range.lowerBound + 6] = 0x09
            try bytes.write(to: url)
            #expect(bytes.range(of: canonical) == nil)
        }
        let error = readWithCounter(url, SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("message is a virtual table"))
    }

    /// No module code runs, not even while the table check lists the
    /// schema: the file's `message` uses a module registered on the
    /// reader's connection (patched from `fts5` to `prob`), and its connect
    /// is never called.
    @Test func virtualTableModuleCodeNeverRuns() throws {
        let dir = try makeTempDirectory("opencode-module")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(.virtualMessage, in: dir)
        var bytes = try Data(contentsOf: url)
        let range = try #require(bytes.range(of: Data("USING fts5(".utf8)))
        bytes.replaceSubrange(range, with: Data("USING prob(".utf8))
        try bytes.write(to: url)
        let connects = SQLCallCounter()
        let error: Error?
        do {
            _ = try OpenCodeSource.readRows(path: url.path, from: 0, liveSince: 0) { db in
                guard registerProbeModule(db, connects) == SQLITE_OK else { throw OpenCodeFixtureDB.FixtureError(message: "register") }
            }
            error = nil
        } catch let caught {
            error = caught
        }
        #expect("\(error.map { "\($0)" } ?? "")".contains("message is a virtual table"))
        #expect(connects.calls == 0)
    }

    /// Control case: without the hardening, listing the schema connects the
    /// module, so the test above cannot pass vacuously.
    @Test func listingTheSchemaConnectsTheModuleOnAPlainConnection() throws {
        let dir = try makeTempDirectory("opencode-module-control")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(.virtualMessage, in: dir)
        var bytes = try Data(contentsOf: url)
        let range = try #require(bytes.range(of: Data("USING fts5(".utf8)))
        bytes.replaceSubrange(range, with: Data("USING prob(".utf8))
        try bytes.write(to: url)
        var db: OpaquePointer?
        #expect(sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let connects = SQLCallCounter()
        #expect(registerProbeModule(try #require(db), connects) == SQLITE_OK)
        _ = sqlite3_exec(db, "SELECT name FROM pragma_table_list", nil, nil, nil)
        #expect(connects.calls > 0)
    }

    @Test func generatedColumnCallingAFunctionIsRefused() throws {
        let dir = try makeTempDirectory("opencode-generated")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(.generatedData, in: dir)
        let counter = SQLCallCounter()
        let error = readWithCounter(url, counter)
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("unsafe use of"))
        #expect(counter.calls == 0)
    }

    /// Control case: on a plain connection with `trusted_schema` on, the
    /// same database runs the function, so the tests above cannot pass
    /// vacuously.
    @Test func plainConnectionRunsTheSchemaFunction() throws {
        let dir = try makeTempDirectory("opencode-control")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try craft(.generatedData, in: dir)
        var db: OpaquePointer?
        #expect(sqlite3_open_v2(url.path, &db, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        defer { sqlite3_close(db) }
        let counter = SQLCallCounter()
        #expect(registerCounter(try #require(db), counter) == SQLITE_OK)
        var stmt: OpaquePointer?
        #expect(sqlite3_prepare_v2(db, "SELECT data FROM message", -1, &stmt, nil) == SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        #expect(sqlite3_step(stmt) == SQLITE_ROW)
        #expect(counter.calls > 0)
    }

    /// The source reports a refused database through the existing failed
    /// read path (spec 006 FR-005): an issue and the stale marker.
    @Test func sourceReportsARefusedDatabaseAsAFailedRead() async throws {
        let home = try makeTempDirectory("opencode-refused")
        defer { try? FileManager.default.removeItem(at: home) }
        _ = try craft(.messageView, in: home.appendingPathComponent(".local/share/opencode"))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let output = try await source.collect(context: RefreshContext(configuration: Configuration(), window: window, now: now))
        guard case .recordBatch(let batch) = output else {
            Issue.record("expected a record batch")
            return
        }
        #expect(batch.records.isEmpty)
        #expect(batch.staleHarnesses == [.openCode])
        #expect(batch.issues.count == 1)
        #expect(batch.issues.first?.contains("message") == true)
    }

    /// FR-009: a normal database reads the same rows.
    @Test func normalDatabaseReadsItsRows() throws {
        let dir = try makeTempDirectory("opencode-normal")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fixture = try OpenCodeFixtureDB(directory: dir)
        try fixture.addSession("ses_1", directory: "/tmp/session-dir")
        let t = ms("2026-10-12T10:00:00Z")
        let data = OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 3, output: 5)
        try fixture.putMessage(id: "msg_1", updated: t, data: data)
        try fixture.putMessage(id: "msg_2", updated: t + 5, data: OpenCodeFixtureDB.user(created: t))
        let read = try OpenCodeSource.readRows(path: fixture.url.path, from: 0, liveSince: t)
        #expect(read.rows.map(\.id) == ["msg_1", "msg_2"])
        #expect(read.rows.first?.data == data)
        #expect(read.rows.first?.sessionDirectory == "/tmp/session-dir")
        #expect(read.liveIds == ["msg_1", "msg_2"])
    }

    /// A trigger may share a table's name; the table check must still see
    /// the table (FR-009).
    @Test func triggerNamedLikeATableDoesNotHideIt() throws {
        let dir = try makeTempDirectory("opencode-trigger")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fixture = try OpenCodeFixtureDB(directory: dir)
        try fixture.addSession("ses_1", directory: "/tmp/session-dir")
        try fixture.exec("CREATE TABLE audit (id text)")
        try fixture.exec("CREATE TRIGGER message AFTER INSERT ON message BEGIN INSERT INTO audit VALUES (new.id); END")
        try fixture.exec("CREATE TRIGGER session AFTER INSERT ON session BEGIN INSERT INTO audit VALUES (new.id); END")
        let t = ms("2026-10-12T10:00:00Z")
        try fixture.putMessage(id: "msg_1", updated: t, data: OpenCodeFixtureDB.user(created: t))
        let read = try OpenCodeSource.readRows(path: fixture.url.path, from: 0, liveSince: nil)
        #expect(read.rows.map(\.id) == ["msg_1"])
    }

    enum OpenCode2Craft { case sessionV2View, sessionMessageView, noSessionMessage }

    /// Issue #15: a database counts as OpenCode 2.x only when `session_v2`
    /// is an ordinary table, and `session_message` passes the same table
    /// check as `message` before its rows are counted (FR-008), so no view
    /// function runs and any other schema keeps its table error.
    @Test(arguments: [OpenCode2Craft.sessionV2View, .sessionMessageView, .noSessionMessage])
    func openCode2TablesMustBeOrdinaryTables(_ kind: OpenCode2Craft) throws {
        let dir = try makeTempDirectory("opencode-v2-craft")
        defer { try? FileManager.default.removeItem(at: dir) }
        let statements: [String]
        let expected: String
        switch kind {
        case .sessionV2View:
            statements = ["CREATE TABLE raw (id text)", "INSERT INTO raw VALUES ('ses_1')",
                          "CREATE VIEW session_v2 AS SELECT counter(id) AS id FROM raw", OpenCode2Schema.sessionMessage]
            expected = "no such table: message"
        case .sessionMessageView:
            statements = [OpenCode2Schema.sessionV2, "CREATE TABLE raw (id text)", "INSERT INTO raw VALUES ('msg_1')",
                          "CREATE VIEW session_message AS SELECT counter(id) AS id FROM raw"]
            expected = "session_message is a view, not an ordinary table"
        case .noSessionMessage:
            statements = [OpenCode2Schema.sessionV2]
            expected = "no such table: session_message"
        }
        let url = try writeOpenCodeDatabase(in: dir, statements)
        let counter = SQLCallCounter()
        let error = readWithCounter(url, counter)
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains(expected))
        #expect(counter.calls == 0)
    }

    /// A table named `pragma_table_list` shadows the table-valued function
    /// of the same name, so a check reading the function would take its
    /// kinds from the crafted table and let views pass as ordinary tables.
    /// The `PRAGMA table_list` statement form cannot be shadowed: the
    /// views are refused.
    @Test func shadowedPragmaTableListDoesNotFeedTheTableCheck() throws {
        let dir = try makeTempDirectory("opencode-shadow-pragma")
        defer { try? FileManager.default.removeItem(at: dir) }
        let url = try writeOpenCodeDatabase(in: dir, [
            "CREATE TABLE pragma_table_list (schema, name, type)",
            "INSERT INTO pragma_table_list VALUES ('main', 'message', 'table'), ('main', 'session', 'table')",
            "CREATE TABLE raw (id text, session_id text, time_created integer, time_updated integer, data text)",
            "CREATE VIEW message AS SELECT id, session_id, time_created, time_updated, data FROM raw",
            "CREATE VIEW session AS SELECT id, '/tmp/session-dir' FROM raw",
            "INSERT INTO raw VALUES ('msg_1', 'ses_1', 0, 0, '{}')",
        ])
        // Control: the table-valued function IS shadowed, so the crafted
        // table's rows would have fed the check before the fix.
        var control: OpaquePointer?
        #expect(sqlite3_open_v2(url.path, &control, SQLITE_OPEN_READONLY, nil) == SQLITE_OK)
        defer { sqlite3_close(control) }
        var stmt: OpaquePointer?
        #expect(sqlite3_prepare_v2(control, "SELECT count(*) FROM pragma_table_list WHERE schema = 'main'", -1, &stmt, nil) == SQLITE_OK)
        defer { sqlite3_finalize(stmt) }
        #expect(sqlite3_step(stmt) == SQLITE_ROW)
        #expect(sqlite3_column_int64(stmt, 0) == 2)

        let error = readWithCounter(url, SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("message is a view"))
    }

    /// A special file in place of the database is refused before anything
    /// opens it: opening a FIFO without a writer blocks forever, and no
    /// timeout in the refresh would recover, so the read fails instead
    /// (spec 006 FR-005).
    @Test func specialFileInPlaceOfTheDatabaseIsRefused() throws {
        let dir = try makeTempDirectory("opencode-fifo")
        defer { try? FileManager.default.removeItem(at: dir) }
        let fifo = dir.appendingPathComponent("opencode.db").path
        #expect(mkfifo(fifo, 0o644) == 0)
        #expect(OpenCodeSource.isRegularDatabaseFile(fifo) == false)
        let error = readWithCounter(URL(fileURLWithPath: fifo), SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("not a regular file"))
    }

    /// A special file planted as the `-wal` sibling of a WAL-format
    /// database is refused too: SQLite opens the sibling itself, and
    /// opening a FIFO without a writer blocks forever, which no timeout
    /// in the refresh would recover (spec 006 FR-005's failed-read path
    /// applies).
    @Test func specialFileAsTheWalSiblingIsRefused() throws {
        let dir = try makeTempDirectory("opencode-wal-fifo")
        defer { try? FileManager.default.removeItem(at: dir) }
        // A checkpointed WAL fixture carries the WAL header bytes in its
        // main file, so SQLite, not AgentTacho, would open the `-wal`
        // sibling. The do block closes the fixture first: a clean close
        // removes the writer's own side files, as after OpenCode quits,
        // so the FIFO below is the only `-wal` in place.
        do {
            let fixture = try OpenCodeFixtureDB(directory: dir, journalMode: "WAL")
            try fixture.addSession("ses_1", directory: "/tmp/session-dir")
            try fixture.exec("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        // The close leaves the emptied side files behind; remove them, as
        // after OpenCode quits, so the FIFO below is the only `-wal`.
        let db = dir.appendingPathComponent("opencode.db")
        let wal = dir.appendingPathComponent("opencode.db-wal").path
        try? FileManager.default.removeItem(atPath: wal)
        try? FileManager.default.removeItem(atPath: dir.appendingPathComponent("opencode.db-shm").path)
        #expect(OpenCodeSource.isWalDatabase(path: db.path))
        #expect(mkfifo(wal, 0o644) == 0)
        let error = readWithCounter(db, SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("not a regular file"))
    }

    /// A special file planted as the `-shm` sibling of a WAL-format
    /// database is refused for the same reason: SQLite opens the sibling
    /// itself, and opening a FIFO without a writer blocks forever
    /// (spec 006 FR-005's failed-read path applies).
    @Test func specialFileAsTheShmSiblingIsRefused() throws {
        let dir = try makeTempDirectory("opencode-shm-fifo")
        defer { try? FileManager.default.removeItem(at: dir) }
        do {
            let fixture = try OpenCodeFixtureDB(directory: dir, journalMode: "WAL")
            try fixture.addSession("ses_1", directory: "/tmp/session-dir")
            try fixture.exec("PRAGMA wal_checkpoint(TRUNCATE)")
        }
        // The close leaves the emptied side files behind; remove them, as
        // after OpenCode quits, so the FIFO below is the only `-shm`.
        try? FileManager.default.removeItem(atPath: dir.appendingPathComponent("opencode.db-wal").path)
        let shm = dir.appendingPathComponent("opencode.db-shm").path
        try? FileManager.default.removeItem(atPath: shm)
        #expect(mkfifo(shm, 0o644) == 0)
        let error = readWithCounter(dir.appendingPathComponent("opencode.db"), SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("not a regular file"))
    }

    /// A special file planted as the `-journal` sibling of a
    /// rollback-journal database is refused for the same reason: SQLite
    /// opens the sibling itself during hot-journal detection, and opening
    /// a FIFO without a writer blocks forever (spec 006 FR-005's
    /// failed-read path applies).
    @Test func specialFileAsTheJournalSiblingIsRefused() throws {
        let dir = try makeTempDirectory("opencode-journal-fifo")
        defer { try? FileManager.default.removeItem(at: dir) }
        // The fixture defaults to rollback-journal mode, the database
        // shape whose hot-journal detection opens the `-journal` sibling.
        do {
            let fixture = try OpenCodeFixtureDB(directory: dir)
            try fixture.addSession("ses_1", directory: "/tmp/session-dir")
        }
        let journal = dir.appendingPathComponent("opencode.db-journal").path
        #expect(mkfifo(journal, 0o644) == 0)
        let error = readWithCounter(dir.appendingPathComponent("opencode.db"), SQLCallCounter())
        #expect(error is OpenCodeSource.SQLiteError)
        #expect("\(error.map { "\($0)" } ?? "")".contains("not a regular file"))
    }
}

/// spec 035 FR-005, FR-013, US4: wildcard entries in the OpenCode data
/// directory list.
@Suite struct OpenCodeWildcardTests {
    static let entry = "~/agent-sessions/openshell/*/opencode"
    let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))
    let now = isoDate("2026-10-13T12:00:00Z")

    func database(_ dir: URL, id: String) throws -> OpenCodeFixtureDB {
        let db = try OpenCodeFixtureDB(directory: dir)
        try db.addSession("ses_1", directory: "/tmp/session-dir")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: id, updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 3, output: 5))
        return db
    }

    func collect(_ home: URL, _ directories: [String], logURL: URL) async throws -> RecordBatch {
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        let output = try await source.collect(context: RefreshContext(configuration: Configuration(openCodeDirectories: directories),
                                                                      window: window, now: now))
        guard case .recordBatch(let batch) = output else { return RecordBatch() }
        return batch
    }

    @Test func matchedDatabasesAreReadOnceEach() async throws {
        let home = try makeTempDirectory("opencode-wildcard")
        defer { try? FileManager.default.removeItem(at: home) }
        let base = home.appendingPathComponent("agent-sessions/openshell")
        let dbs = [try database(home.appendingPathComponent(".local/share/opencode"), id: "msg_default"),
                   try database(base.appendingPathComponent("alpha/opencode"), id: "msg_alpha"),
                   try database(base.appendingPathComponent("beta/opencode"), id: "msg_beta")]
        // A matched folder without opencode.db is skipped silently.
        try FileManager.default.createDirectory(at: base.appendingPathComponent("gamma/opencode"), withIntermediateDirectories: true)
        let logURL = home.appendingPathComponent("usage.log")
        let alpha = base.appendingPathComponent("alpha/opencode").path
        let batch = try await collect(home, [alpha, Self.entry], logURL: logURL)
        #expect(batch.issues.isEmpty)
        #expect(batch.staleHarnesses.isEmpty)
        #expect(batch.records.map(\.messageId).sorted() == ["msg_alpha", "msg_beta", "msg_default"])
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(!text.contains("gamma"))
        // Reached through the literal entry and the match, read once.
        #expect(text.components(separatedBy: "\(alpha)/opencode.db: 1 record(s) in window").count - 1 == 1)
        withExtendedLifetime(dbs) {}
        let source = try OpenCodeSource(paths: Paths(home: home))
        let locations = source.directories(for: Configuration(openCodeDirectories: [Self.entry]))
        #expect(locations.map(\.isWildcardMatch) == [false, true, true, true])
        #expect(Array(locations.map(\.directory).dropFirst()) == ["alpha", "beta", "gamma"].map { base.appendingPathComponent("\($0)/opencode").path })
    }

    /// A matched database that cannot be read is handled like the database
    /// of a literal entry: an issue, and the harness is stale.
    @Test func unreadableMatchedDatabaseIsAnIssue() async throws {
        let home = try makeTempDirectory("opencode-wildcard-broken")
        defer { try? FileManager.default.removeItem(at: home) }
        let broken = home.appendingPathComponent("agent-sessions/openshell/delta/opencode")
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("not a database".utf8).write(to: broken.appendingPathComponent("opencode.db"))
        let batch = try await collect(home, [Self.entry], logURL: home.appendingPathComponent("usage.log"))
        #expect(batch.issues.count == 1)
        #expect(batch.issues.first?.contains(broken.path) == true)
        #expect(batch.staleHarnesses == [.openCode])
    }

    func collect(_ source: OpenCodeSource, _ directories: [String]) async throws -> RecordBatch {
        let output = try await source.collect(context: RefreshContext(configuration: Configuration(openCodeDirectories: directories),
                                                                      window: window, now: now))
        guard case .recordBatch(let batch) = output else { return RecordBatch() }
        return batch
    }

    /// A literal entry that a wildcard also matches keeps its spec 006
    /// problem report, wherever it is listed (FR-013).
    @Test func literalAfterWildcardKeepsItsProblemReport() async throws {
        let home = try makeTempDirectory("opencode-wildcard-literal")
        defer { try? FileManager.default.removeItem(at: home) }
        let gamma = home.appendingPathComponent("agent-sessions/openshell/gamma/opencode")
        try FileManager.default.createDirectory(at: gamma, withIntermediateDirectories: true)
        let batch = try await collect(home, [Self.entry, gamma.path], logURL: home.appendingPathComponent("usage.log"))
        #expect(batch.issues == ["OpenCode: no opencode.db in \(gamma.path)"])
        let text = try String(contentsOf: home.appendingPathComponent("usage.log"), encoding: .utf8)
        #expect(text.contains("ERROR [opencode] \(gamma.path): error: no opencode.db"))
        let source = try OpenCodeSource(paths: Paths(home: home))
        let locations = source.directories(for: Configuration(openCodeDirectories: [Self.entry, gamma.path]))
        #expect(locations.map(\.directory) == [home.appendingPathComponent(".local/share/opencode").path, gamma.path])
        #expect(locations.map(\.isWildcardMatch) == [false, false])
    }

    /// FR-005: an unchanged matched database is not opened again; a change
    /// is read at the next refresh.
    @Test func unchangedMatchIsNotOpenedAgain() async throws {
        let home = try makeTempDirectory("opencode-wildcard-unchanged")
        defer { try? FileManager.default.removeItem(at: home) }
        let alpha = home.appendingPathComponent("agent-sessions/openshell/alpha/opencode")
        let db = try database(alpha, id: "msg_alpha")
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        #expect(try await collect(source, [Self.entry]).records.count == 1)
        #expect(await source.lastRowsRead == 1)
        #expect(try await collect(source, [Self.entry]).records.count == 1)
        #expect(await source.lastRowsRead == 0)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.contains("\(alpha.path)/opencode.db: 1 record(s) in window, unchanged"))
        let t = ms("2026-10-12T11:00:00Z")
        try db.putMessage(id: "msg_more", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 1, output: 1))
        #expect(try await collect(source, [Self.entry]).records.count == 2)
        #expect(await source.lastRowsRead == 1)
    }

    /// A matched database that loses its read access after it was read is
    /// handled like an unreadable literal one: an issue, and stale.
    @Test func unchangedButUnreadableMatchIsAnIssue() async throws {
        let home = try makeTempDirectory("opencode-wildcard-revoked")
        let alpha = home.appendingPathComponent("agent-sessions/openshell/alpha/opencode")
        let file = alpha.appendingPathComponent("opencode.db")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
            try? FileManager.default.removeItem(at: home)
        }
        let db = try database(alpha, id: "msg_alpha")
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source, [Self.entry]).issues.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: file.path)
        let batch = try await collect(source, [Self.entry])
        #expect(batch.issues.count == 1)
        #expect(batch.staleHarnesses == [.openCode])
        withExtendedLifetime(db) {}
    }

    /// The same when only the `-wal` file of a WAL database loses its read
    /// access.
    @Test func unchangedMatchWithUnreadableWALIsAnIssue() async throws {
        let home = try makeTempDirectory("opencode-wildcard-revoked-wal")
        let alpha = home.appendingPathComponent("agent-sessions/openshell/alpha/opencode")
        let wal = alpha.appendingPathComponent("opencode.db-wal")
        defer {
            try? FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: wal.path)
            try? FileManager.default.removeItem(at: home)
        }
        let db = try OpenCodeFixtureDB(directory: alpha, journalMode: "WAL")
        try db.addSession("ses_1", directory: "/tmp/session-dir")
        let t = ms("2026-10-12T10:00:00Z")
        try db.putMessage(id: "msg_alpha", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 3, output: 5))
        #expect(FileManager.default.fileExists(atPath: wal.path))
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source, [Self.entry]).issues.isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: wal.path)
        let batch = try await collect(source, [Self.entry])
        #expect(batch.issues.count == 1)
        #expect(batch.staleHarnesses == [.openCode])
        withExtendedLifetime(db) {}
    }

    /// An `opencode.db` link to a database inside the matched folder is
    /// stamped by the real file, so a change behind the link is read.
    @Test func changeBehindAnInFolderLinkIsRead() async throws {
        let home = try makeTempDirectory("opencode-wildcard-inner-link")
        defer { try? FileManager.default.removeItem(at: home) }
        let alpha = home.appendingPathComponent("agent-sessions/openshell/alpha/opencode")
        let db = try database(alpha.appendingPathComponent("data"), id: "msg_alpha")
        try FileManager.default.createSymbolicLink(at: alpha.appendingPathComponent("opencode.db"), withDestinationURL: db.url)
        let source = try OpenCodeSource(paths: Paths(home: home))
        #expect(try await collect(source, [Self.entry]).records.count == 1)
        #expect(try await collect(source, [Self.entry]).records.count == 1)
        #expect(await source.lastRowsRead == 0)
        let t = ms("2026-10-12T11:00:00Z")
        try db.putMessage(id: "msg_more", updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 1_000, input: 1, output: 1))
        #expect(try await collect(source, [Self.entry]).records.count == 2)
    }

    /// FR-006, FR-009: an `opencode.db` link in a matched folder that leads
    /// outside it is not opened.
    @Test func databaseLinkOutsideAMatchIsSkipped() async throws {
        let home = try makeTempDirectory("opencode-wildcard-link")
        defer { try? FileManager.default.removeItem(at: home) }
        let outside = home.appendingPathComponent("outside")
        let db = try database(outside, id: "msg_outside")
        let alpha = home.appendingPathComponent("agent-sessions/openshell/alpha/opencode")
        try FileManager.default.createDirectory(at: alpha, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: alpha.appendingPathComponent("opencode.db"), withDestinationURL: db.url)
        let logURL = home.appendingPathComponent("usage.log")
        let batch = try await collect(home, [Self.entry], logURL: logURL)
        #expect(batch.records.isEmpty)
        #expect(batch.issues.isEmpty)
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.contains("WARN [opencode] \(alpha.path): skipped, opencode.db is a link outside the directory"))
    }

    /// FR-005: the cap line is logged once across refreshes.
    @Test func capLineIsLoggedOnce() async throws {
        let home = try makeTempDirectory("opencode-wildcard-cap")
        defer { try? FileManager.default.removeItem(at: home) }
        for index in 0...100 {
            try FileManager.default.createDirectory(at: home.appendingPathComponent("boxes/box-\(index)"), withIntermediateDirectories: true)
        }
        let logURL = home.appendingPathComponent("usage.log")
        let source = try OpenCodeSource(paths: Paths(home: home), log: DiagnosticLog(fileURL: logURL))
        _ = try await collect(source, ["~/boxes/*"])
        _ = try await collect(source, ["~/boxes/*"])
        let text = try String(contentsOf: logURL, encoding: .utf8)
        #expect(text.components(separatedBy: #"wildcard "~/boxes/*": 101 folders matched, only the first 100 are read"#).count - 1 == 1)
    }
}
