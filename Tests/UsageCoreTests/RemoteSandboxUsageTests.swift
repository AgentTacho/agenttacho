import Foundation
import Testing
@testable import UsageCore

/// A temporary home with a local repository and harvested sandbox folders
/// below `~/agent-sessions/harvest/<machine>/<sandbox>/agents/<harness>`,
/// read through the real sources and the refresh coordinator (spec 051).
/// All names are invented (spec 051 FR-013).
struct HarvestFixture {
    static let now = isoDate("2026-10-13T12:00:00Z")
    static let claudeEntry = "~/agent-sessions/harvest/*/*/agents/claude"
    static let codexEntry = "~/agent-sessions/harvest/*/*/agents/codex"
    static let openCodeEntry = "~/agent-sessions/harvest/*/*/agents/opencode"

    let home: URL
    /// The local repository `~/code/agenttacho`, standardized.
    let repo: String
    let resolver: ProjectResolver

    init(_ name: String) throws {
        try requireInventedRemotePathsAbsent()
        home = try makeTempDirectory("remote-sandbox-\(name)")
        let repoURL = home.appendingPathComponent("code/agenttacho")
        try FileManager.default.createDirectory(at: repoURL.appendingPathComponent(".git"), withIntermediateDirectories: true)
        repo = (repoURL.path as NSString).standardizingPath
        resolver = ProjectResolver(home: home.path)
    }

    func remove() { try? FileManager.default.removeItem(at: home) }

    /// The folder a harvest writes for one machine and sandbox.
    func harvest(_ machine: String, _ sandbox: String) -> URL {
        home.appendingPathComponent("agent-sessions/harvest/\(machine)/\(sandbox)/agents")
    }

    /// One Claude Code assistant line with a direct request id (a Claude
    /// subscription's own usage).
    static func claudeLine(_ id: String, cwd: String, at timestamp: String = "2026-10-13T09:00:00Z",
                           requestId: String? = nil) -> String {
        """
        {"cwd":"\(cwd)","type":"assistant","timestamp":"\(timestamp)","requestId":"\(requestId ?? "req_011\(id)")","uuid":"\(id)","sessionId":"s-\(id)","message":{"id":"msg_\(id)","model":"claude-opus-4-6","role":"assistant","content":[],"usage":{"input_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":10}}}
        """
    }

    /// Writes a Claude Code session file below `claudeDirectory/projects`.
    func writeClaudeSession(in claudeDirectory: URL, file: String, lines: [String]) throws {
        let url = claudeDirectory.appendingPathComponent("projects/p/\(file).jsonl")
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((lines.joined(separator: "\n") + "\n").utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Self.now], ofItemAtPath: url.path)
    }

    /// A local Claude Code session in `~/.claude` that ran in the local
    /// repository.
    func writeLocalClaudeSession() throws {
        try writeClaudeSession(in: home.appendingPathComponent(".claude"), file: "local",
                               lines: [Self.claudeLine("local1", cwd: repo)])
    }

    /// A Codex ChatGPT-plan session (two records) in a Codex home, its
    /// working directory replaced by `cwd`.
    func writeCodexSession(in codexHome: URL, cwd: String) throws {
        let dir = codexHome.appendingPathComponent("sessions/2026/10/13")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let text = try String(contentsOf: Fixtures.url("codex/plan-session.jsonl"), encoding: .utf8)
            .replacingOccurrences(of: "/tmp/codex-plan", with: cwd)
        let url = dir.appendingPathComponent("rollout-2026-10-13T10-00-00-plan.jsonl")
        try Data(text.utf8).write(to: url)
        try FileManager.default.setAttributes([.modificationDate: Self.now], ofItemAtPath: url.path)
    }

    /// An OpenCode database with one completed assistant message that ran in
    /// `cwd`.
    @discardableResult
    func writeOpenCodeSession(in dataDirectory: URL, cwd: String, id: String = "msg_oc1") throws -> OpenCodeFixtureDB {
        let db = try OpenCodeFixtureDB(directory: dataDirectory)
        try db.addSession("ses_1", directory: cwd)
        let t = ms("2026-10-13T10:00:00Z")
        try db.putMessage(id: id, updated: t, data: OpenCodeFixtureDB.assistant(created: t, completed: t + 5_000, input: 40, output: 4,
                                                                                cwd: cwd))
        return db
    }

    /// A Claude subscription reading the harvested Claude folders, a Codex
    /// subscription reading the harvested Codex homes, and an OpenCode
    /// account; OpenCode reads the harvested data directories.
    static func configuration(claudeExtra: [String] = [claudeEntry], codexExtra: [String] = [codexEntry],
                              openCode: [String] = [openCodeEntry]) -> Configuration {
        Configuration(openCodeDirectories: openCode, accounts: [
            Account(id: "acc-max", displayName: "Max",
                    kind: .subscription(SubscriptionSettings(credentialDirectory: "", additionalSessionDirectories: claudeExtra))),
            Account(id: "acc-plus", displayName: "Plus",
                    kind: .codexSubscription(CodexSubscriptionSettings(codexHome: "", additionalSessionDirectories: codexExtra))),
            Account(id: "acc-oc", displayName: "OpenCode",
                    kind: .tokenBased(TokenBasedSettings(membership: .ownBudget(BudgetSettings(budgetUSD: 60)), harness: .openCode))),
        ])
    }

    /// A coordinator over the three real session sources of this home, plus
    /// a subscription stand-in so the Claude subscription has an entry.
    func coordinator(_ configuration: Configuration) async throws -> (RefreshCoordinator, URL) {
        let json = String(decoding: try JSONEncoder().encode(configuration), as: UTF8.self)
        let (coordinator, dir) = try makeCoordinator(configJSON: json, name: "remote-sandbox-coord", clock: { Self.now })
        let paths = Paths(home: home)
        let log = DiagnosticLog(fileURL: dir.appendingPathComponent("usage.log"))
        await coordinator.register(try SessionLogSource(paths: paths, log: log, index: LogIndex(projectResolver: resolver)))
        await coordinator.register(try CodexSessionSource(paths: paths, log: log))
        await coordinator.register(try OpenCodeSource(paths: paths, log: log))
        await coordinator.register(StaticSource(name: "subscriptions", output: subscriptionOutput()))
        return (coordinator, dir)
    }

    static func logText(_ dir: URL) throws -> String {
        try String(contentsOf: dir.appendingPathComponent("usage.log"), encoding: .utf8)
    }
}

/// spec 051 US1 scenario 6, SC-001, FR-007, FR-008, FR-011, SC-005.
@Suite struct RemoteSandboxUsageTests {
    @Test func harvestedSessionsJoinTheLocalProjectOnTheFirstRefresh() async throws {
        let f = try HarvestFixture("us1")
        defer { f.remove() }
        try f.writeLocalClaudeSession()
        let hostA = f.harvest("hostA", "main")
        try f.writeClaudeSession(in: hostA.appendingPathComponent("claude"), file: "remote", lines: [
            HarvestFixture.claudeLine("remote1", cwd: "/sandbox/agenttacho"),
            HarvestFixture.claudeLine("remote2", cwd: "/sandbox/agenttacho/src", at: "2026-10-13T09:30:00Z"),
        ])
        try f.writeCodexSession(in: hostA.appendingPathComponent("codex"), cwd: "/sandbox/agenttacho/src")
        try f.writeOpenCodeSession(in: hostA.appendingPathComponent("opencode"), cwd: "/sandbox/agenttacho")

        let (coordinator, dir) = try await f.coordinator(HarvestFixture.configuration())
        defer { try? FileManager.default.removeItem(at: dir) }
        let snapshot = await coordinator.refreshAndWait()

        // One agenttacho row with all three Claude Code sessions (US1
        // scenario 6, SC-001).
        let claude = try #require(snapshot.subscriptions["acc-max"]).breakdown
        #expect(claude.perProject.count == 1)
        #expect(claude.perProject.first?.project?.rootPath == f.repo)
        #expect(claude.perProject.first?.displayName == "agenttacho")
        #expect(claude.perProject.first?.totalTokens == 3 * 110)
        #expect(claude.totalTokens == 3 * 110)

        // Codex and OpenCode sessions join the same local project (FR-008).
        let codex = try #require(snapshot.codexPlanTokens["acc-plus"]).breakdown
        #expect(!codex.isEmpty)
        #expect(codex.perProject.map { $0.project?.rootPath } == [f.repo])
        let openCode = try #require(snapshot.tokenAccounts["acc-oc"]).breakdown
        #expect(openCode.perProject.map { $0.project?.rootPath } == [f.repo])
        #expect(openCode.totalTokens == 44)

        // No per-directory fallback note, one summary line (FR-006).
        let log = try HarvestFixture.logText(dir)
        #expect(!log.contains("project fallback"))
        #expect(log.contains("[projects] foreign working directories: 2, matched 2, own project 0"))

        // The Claude Code resolver walked each distinct working directory
        // once; matching and a second refresh add no lookup (FR-011,
        // SC-004, SC-005: matching compares names only).
        #expect(f.resolver.lookups == 3)
        let again = await coordinator.refreshAndWait()
        #expect(f.resolver.lookups == 3)
        #expect(again.subscriptions["acc-max"]?.breakdown.perProject.map { $0.project?.rootPath } == [f.repo])
        // The summary is not written again with unchanged numbers.
        let lines = try HarvestFixture.logText(dir).components(separatedBy: "\n").filter { $0.contains("[projects]") }
        #expect(lines.count == 1)
    }

    /// Edge cases "local project first appears" and "local project
    /// disappears", end to end: the harvested session joins the repository
    /// in the refresh in which its first local session appears and goes back
    /// in the refresh in which the last one is gone; the account total never
    /// changes with the move (FR-007, SC-002).
    @Test func harvestedSessionsFollowALocalProjectAsItComesAndGoes() async throws {
        let f = try HarvestFixture("us1-comes-and-goes")
        defer { f.remove() }
        try f.writeClaudeSession(in: f.harvest("hostA", "main").appendingPathComponent("claude"), file: "remote",
                                 lines: [HarvestFixture.claudeLine("remote1", cwd: "/sandbox/agenttacho")])
        let (coordinator, dir) = try await f.coordinator(HarvestFixture.configuration())
        defer { try? FileManager.default.removeItem(at: dir) }
        func rows(_ snapshot: UsageSnapshot) -> [String?] {
            snapshot.subscriptions["acc-max"]?.breakdown.perProject.map { $0.project?.rootPath } ?? []
        }

        let before = await coordinator.refreshAndWait()
        #expect(rows(before) == ["/sandbox/agenttacho"])
        #expect(before.subscriptions["acc-max"]?.breakdown.totalTokens == 110)

        try f.writeLocalClaudeSession()
        let joined = await coordinator.refreshAndWait()
        #expect(rows(joined) == [f.repo])
        #expect(joined.subscriptions["acc-max"]?.breakdown.perProject.first?.totalTokens == 2 * 110)
        #expect(joined.subscriptions["acc-max"]?.breakdown.totalTokens == 2 * 110)

        try FileManager.default.removeItem(at: f.home.appendingPathComponent(".claude/projects/p/local.jsonl"))
        let gone = await coordinator.refreshAndWait()
        #expect(rows(gone) == ["/sandbox/agenttacho"])
        #expect(gone.subscriptions["acc-max"]?.breakdown.totalTokens == 110)
    }

    /// A refresh whose record source fails holds only part of the records:
    /// it writes no summary line from them, and the next healthy refresh
    /// with the earlier numbers writes none either (FR-006).
    @Test func aFailedRefreshWritesNoSummaryFromItsPartialRecords() async throws {
        func record(_ id: String, _ project: Project) -> UsageRecord {
            UsageRecord(messageId: id, timestamp: HarvestFixture.now.addingTimeInterval(-3600), model: "claude-opus-4-6",
                        canonicalModel: "claude-opus-4-6", requestId: "req_011\(id)", accountId: nil, inputTokens: 100,
                        outputTokens: 10, cacheWrite5mTokens: 0, cacheWrite1hTokens: 0, cacheReadTokens: 0, costUSD: nil,
                        project: project)
        }
        let local = FakeLogSource()
        local.records = [record("local", Project(rootPath: "/Users/u/code/agenttacho", kind: .repository))]
        let remote = StaticSource(name: "harvested", output: .records([
            record("r1", Project(rootPath: "/sandbox/agenttacho", kind: .foreign)),
            record("r2", Project(rootPath: "/sandbox/experiments", kind: .foreign)),
        ]))
        let (coordinator, dir) = try makeCoordinator(name: "remote-sandbox-failed", clock: { HarvestFixture.now })
        defer { try? FileManager.default.removeItem(at: dir) }
        await coordinator.register(local)
        await coordinator.register(remote)
        func projectLines() throws -> [String] {
            try HarvestFixture.logText(dir).components(separatedBy: "\n").filter { $0.contains("[projects]") }
        }

        _ = await coordinator.refreshAndWait()
        #expect(try projectLines().count == 1)
        #expect(try projectLines().last?.contains("foreign working directories: 2, matched 1, own project 1") == true)

        // The local source fails: the remaining records alone would give
        // "matched 0, own project 2".
        local.fail = true
        _ = await coordinator.refreshAndWait()
        #expect(try projectLines().count == 1)

        // Healthy again with the earlier numbers: nothing new to write.
        local.fail = false
        _ = await coordinator.refreshAndWait()
        #expect(try projectLines().count == 1)
    }

    /// US1 scenario 3 end to end: a remote-only repository keeps one row per
    /// working directory.
    @Test func remoteOnlyRepositoryKeepsItsOwnRows() async throws {
        let f = try HarvestFixture("us1-remote-only")
        defer { f.remove() }
        try f.writeLocalClaudeSession()
        try f.writeClaudeSession(in: f.harvest("hostA", "main").appendingPathComponent("claude"), file: "remote", lines: [
            HarvestFixture.claudeLine("r1", cwd: "/sandbox/experiments"),
            HarvestFixture.claudeLine("r2", cwd: "/sandbox/experiments/src", at: "2026-10-13T09:30:00Z"),
        ])

        let (coordinator, dir) = try await f.coordinator(HarvestFixture.configuration())
        defer { try? FileManager.default.removeItem(at: dir) }
        let snapshot = await coordinator.refreshAndWait()

        let roots = Set(snapshot.subscriptions["acc-max"]?.breakdown.perProject.compactMap { $0.project?.rootPath } ?? [])
        #expect(roots == [f.repo, "/sandbox/experiments", "/sandbox/experiments/src"])
        #expect(try HarvestFixture.logText(dir).contains("[projects] foreign working directories: 2, matched 0, own project 2"))
    }
}

/// spec 051 US2 scenarios 1 to 3, FR-001, FR-002, FR-003, SC-003: several
/// machines and sandboxes through one entry with two `*` levels.
@Suite struct RemoteSandboxFoldersTests {
    private func claudeTokens(_ snapshot: UsageSnapshot) -> Int {
        snapshot.subscriptions["acc-max"]?.breakdown.totalTokens ?? -1
    }

    private func writeSandbox(_ f: HarvestFixture, _ machine: String, _ sandbox: String, id: String) throws {
        try f.writeClaudeSession(in: f.harvest(machine, sandbox).appendingPathComponent("claude"), file: "s-\(id)",
                                 lines: [HarvestFixture.claudeLine(id, cwd: "/sandbox/agenttacho")])
    }

    @Test func oneEntryFollowsSandboxFoldersAsTheyComeAndGo() async throws {
        let f = try HarvestFixture("us2-folders")
        defer { f.remove() }
        try writeSandbox(f, "hostA", "main", id: "a1")
        try writeSandbox(f, "hostA", "review", id: "a2")
        try writeSandbox(f, "hostB", "main", id: "b1")

        let (coordinator, dir) = try await f.coordinator(HarvestFixture.configuration())
        defer { try? FileManager.default.removeItem(at: dir) }
        // US2 scenario 1: all three folders count.
        #expect(claudeTokens(await coordinator.refreshAndWait()) == 3 * 110)

        // US2 scenario 2: a new sandbox folder counts at the next refresh,
        // without a configuration change (SC-003).
        try writeSandbox(f, "hostB", "review", id: "b2")
        #expect(claudeTokens(await coordinator.refreshAndWait()) == 4 * 110)

        // US2 scenario 3: a removed folder stops counting.
        try FileManager.default.removeItem(at: f.harvest("hostA", "review"))
        #expect(claudeTokens(await coordinator.refreshAndWait()) == 3 * 110)
    }

    /// FR-003: records in different folders count separately, so a session
    /// file copied into two harvested folders counts twice.
    @Test func theSameSessionFileInTwoFoldersCountsTwice() async throws {
        let f = try HarvestFixture("us2-twice")
        defer { f.remove() }
        try writeSandbox(f, "hostA", "main", id: "same")
        try writeSandbox(f, "hostA", "restored", id: "same")

        let (coordinator, dir) = try await f.coordinator(HarvestFixture.configuration())
        defer { try? FileManager.default.removeItem(at: dir) }
        #expect(claudeTokens(await coordinator.refreshAndWait()) == 2 * 110)
    }

    /// FR-002: listing a harvested folder on an account does not force its
    /// sessions onto that account; a Vertex request id counts for the
    /// Vertex account.
    @Test func harvestedSessionsKeepTheirAttribution() async throws {
        let f = try HarvestFixture("us2-attribution")
        defer { f.remove() }
        try f.writeClaudeSession(in: f.harvest("hostA", "main").appendingPathComponent("claude"), file: "mixed", lines: [
            HarvestFixture.claudeLine("own", cwd: "/sandbox/agenttacho"),
            HarvestFixture.claudeLine("vx", cwd: "/sandbox/agenttacho", at: "2026-10-13T09:10:00Z", requestId: "req_vrtx_011vx"),
        ])
        var configuration = HarvestFixture.configuration()
        configuration.accounts.append(Account(id: "acc-vertex", displayName: "Vertex",
                                              kind: .tokenBased(TokenBasedSettings(membership: .ownBudget(BudgetSettings(budgetUSD: 50)),
                                                                                   sessionKind: .claudeCodeVertex))))

        let (coordinator, dir) = try await f.coordinator(configuration)
        defer { try? FileManager.default.removeItem(at: dir) }
        let snapshot = await coordinator.refreshAndWait()
        #expect(claudeTokens(snapshot) == 110)
        #expect(snapshot.tokenAccounts["acc-vertex"]?.breakdown.totalTokens == 110)
    }
}

/// spec 051 US3, FR-009, FR-010: records remember the wildcard match they
/// were read from, and the wildcard log lines name those origins.
@Suite struct RemoteSandboxOriginTests {
    static let window = DateInterval(start: isoDate("2026-10-12T00:00:00Z"), end: isoDate("2026-10-19T00:00:00Z"))

    private func context(_ configuration: Configuration) -> RefreshContext {
        RefreshContext(configuration: configuration, window: Self.window, now: HarvestFixture.now)
    }

    private func claudeRecords(_ f: HarvestFixture, _ configuration: Configuration, log: URL) async throws -> [UsageRecord] {
        let source = try SessionLogSource(paths: Paths(home: f.home), log: DiagnosticLog(fileURL: log))
        guard case .records(let records) = try await source.collect(context: context(configuration)) else { return [] }
        return records
    }

    private func codexRecords(_ f: HarvestFixture, _ configuration: Configuration, log: URL) async throws -> [UsageRecord] {
        let source = try CodexSessionSource(paths: Paths(home: f.home), log: DiagnosticLog(fileURL: log))
        guard case .recordBatch(let batch) = try await source.collect(context: context(configuration)) else { return [] }
        return batch.records
    }

    private func openCodeRecords(_ f: HarvestFixture, _ configuration: Configuration, log: URL) async throws -> [UsageRecord] {
        let source = try OpenCodeSource(paths: Paths(home: f.home), log: DiagnosticLog(fileURL: log))
        guard case .recordBatch(let batch) = try await source.collect(context: context(configuration)) else { return [] }
        return batch.records
    }

    /// The log line of one wildcard entry.
    private func wildcardLine(_ log: URL, _ entry: String) throws -> String? {
        try String(contentsOf: log, encoding: .utf8).components(separatedBy: "\n").last { $0.contains("wildcard \"\(entry)\": ") }
    }

    /// Two harvested sandboxes, a main directory and a literal additional
    /// directory, for all three harnesses.
    private func writeAll(_ f: HarvestFixture) throws {
        for machine in ["hostA", "hostB"] {
            let agents = f.harvest(machine, "main")
            try f.writeClaudeSession(in: agents.appendingPathComponent("claude"), file: "remote",
                                     lines: [HarvestFixture.claudeLine("c-\(machine)", cwd: "/sandbox/\(machine)-proj")])
            try f.writeCodexSession(in: agents.appendingPathComponent("codex"), cwd: "/sandbox/\(machine)-proj")
            try f.writeOpenCodeSession(in: agents.appendingPathComponent("opencode"), cwd: "/sandbox/\(machine)-proj", id: "msg_\(machine)")
        }
        try f.writeLocalClaudeSession()
        try f.writeClaudeSession(in: f.home.appendingPathComponent("agent-sessions/literal/claude"), file: "literal",
                                 lines: [HarvestFixture.claudeLine("c-literal", cwd: "/sandbox/literal-proj")])
        try f.writeCodexSession(in: f.home.appendingPathComponent(".codex"), cwd: "/sandbox/main-proj")
        try f.writeOpenCodeSession(in: f.home.appendingPathComponent(".local/share/opencode"), cwd: "/sandbox/main-proj", id: "msg_main")
    }

    private func label(_ records: [UsageRecord], project: String) -> [String?] {
        records.filter { $0.project?.rootPath == project }.map(\.originLabel)
    }

    @Test func recordsOfWildcardMatchesCarryTheirOriginLabel() async throws {
        let f = try HarvestFixture("us3-labels")
        defer { f.remove() }
        try writeAll(f)
        let configuration = HarvestFixture.configuration(
            claudeExtra: [HarvestFixture.claudeEntry, "~/agent-sessions/literal/claude"])
        let log = f.home.appendingPathComponent("usage.log")

        let claude = try await claudeRecords(f, configuration, log: log)
        #expect(claude.first { $0.messageId == "msg_c-hostA" }?.originLabel == "hostA/main")
        #expect(claude.first { $0.messageId == "msg_c-hostB" }?.originLabel == "hostB/main")
        #expect(claude.first { $0.messageId == "msg_local1" }.map { $0.originLabel == nil } == true)
        #expect(claude.first { $0.messageId == "msg_c-literal" }.map { $0.originLabel == nil } == true)

        let codex = try await codexRecords(f, configuration, log: log)
        #expect(!label(codex, project: "/sandbox/hostA-proj").isEmpty)
        #expect(label(codex, project: "/sandbox/hostA-proj").allSatisfy { $0 == "hostA/main" })
        #expect(label(codex, project: "/sandbox/hostB-proj").allSatisfy { $0 == "hostB/main" })
        #expect(!label(codex, project: "/sandbox/main-proj").isEmpty)
        #expect(label(codex, project: "/sandbox/main-proj").allSatisfy { $0 == nil })

        let openCode = try await openCodeRecords(f, configuration, log: log)
        #expect(openCode.first { $0.messageId == "msg_hostA" }?.originLabel == "hostA/main")
        #expect(openCode.first { $0.messageId == "msg_hostB" }?.originLabel == "hostB/main")
        #expect(openCode.first { $0.messageId == "msg_main" }.map { $0.originLabel == nil } == true)

        // Each source's wildcard line names the origins with records (FR-010).
        for entry in [HarvestFixture.claudeEntry, HarvestFixture.codexEntry, HarvestFixture.openCodeEntry] {
            let line = try #require(try wildcardLine(log, entry))
            #expect(line.hasSuffix(", origins: hostA/main, hostB/main"))
        }
        let openCodeLine = try #require(try wildcardLine(log, HarvestFixture.openCodeEntry))
        #expect(openCodeLine.contains("wildcard \"\(HarvestFixture.openCodeEntry)\": 2 folder(s) matched, origins: "))
    }

    /// FR-009: a folder matched by two wildcard entries takes the label of
    /// the first of them in configuration order.
    @Test func theFirstMatchingEntryNamesTheLabel() async throws {
        let f = try HarvestFixture("us3-first")
        defer { f.remove() }
        try f.writeClaudeSession(in: f.harvest("hostA", "main").appendingPathComponent("claude"), file: "remote",
                                 lines: [HarvestFixture.claudeLine("c1", cwd: "/sandbox/agenttacho")])
        let narrow = "~/agent-sessions/harvest/hostA/*/agents/claude"
        let log = f.home.appendingPathComponent("usage.log")

        let broadFirst = try await claudeRecords(f, HarvestFixture.configuration(claudeExtra: [HarvestFixture.claudeEntry, narrow]), log: log)
        #expect(broadFirst.first?.originLabel == "hostA/main")
        let narrowFirst = try await claudeRecords(f, HarvestFixture.configuration(claudeExtra: [narrow, HarvestFixture.claudeEntry]), log: log)
        #expect(narrowFirst.first?.originLabel == "main")
    }

    /// FR-010: at most 10 labels, then the number of further ones; folders
    /// without records in the window are not named.
    @Test func originsSuffixNamesAtMostTenLabels() async throws {
        let f = try HarvestFixture("us3-ten")
        defer { f.remove() }
        for index in 0..<12 {
            let box = String(format: "box-%02d", index)
            try f.writeClaudeSession(in: f.harvest("hostA", box).appendingPathComponent("claude"), file: "s",
                                     lines: [HarvestFixture.claudeLine("c\(index)", cwd: "/sandbox/agenttacho")])
        }
        // A sandbox folder whose only session lies before the window.
        try f.writeClaudeSession(in: f.harvest("hostB", "old").appendingPathComponent("claude"), file: "s",
                                 lines: [HarvestFixture.claudeLine("old", cwd: "/sandbox/agenttacho", at: "2026-09-01T09:00:00Z")])
        let log = f.home.appendingPathComponent("usage.log")
        _ = try await claudeRecords(f, HarvestFixture.configuration(), log: log)

        let line = try #require(try wildcardLine(log, HarvestFixture.claudeEntry))
        let expected = (0..<10).map { String(format: "hostA/box-%02d", $0) }.joined(separator: ", ")
        #expect(line.hasSuffix("13 folder(s) matched, origins: \(expected) (+2 more)"))
        #expect(!line.contains("hostB/old"))
    }

    /// Without records from any match, the line keeps today's text.
    @Test func noOriginsSuffixWithoutRecords() async throws {
        let f = try HarvestFixture("us3-none")
        defer { f.remove() }
        try FileManager.default.createDirectory(at: f.harvest("hostA", "main").appendingPathComponent("claude"),
                                                withIntermediateDirectories: true)
        let log = f.home.appendingPathComponent("usage.log")
        _ = try await claudeRecords(f, HarvestFixture.configuration(), log: log)
        let line = try #require(try wildcardLine(log, HarvestFixture.claudeEntry))
        #expect(line.hasSuffix(": 1 folder(s) matched"))
    }
}

