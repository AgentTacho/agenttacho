import Foundation

/// `UsageSource` over the Claude Code session logs (FR-012, FR-018, FR-036).
public actor SessionLogSource: WindowSensitiveSource {
    public static let sourceName = "sessionLogs"
    public nonisolated let name = SessionLogSource.sourceName

    public struct ScanFailure: Error, CustomStringConvertible {
        public let description: String
    }

    private let paths: Paths
    private let log: DiagnosticLog?
    private let scanner: LogDirectoryScanner
    private let parser = SessionRecordParser()
    private let builtInPrices: PriceTable
    private let importedPrices: ImportedPriceStore?
    private let index: LogIndex
    private let fileSystem: any DirectoryFileSystem
    /// When a capped wildcard entry is logged (spec 035 FR-005).
    private var capLog = WildcardCapLog()
    /// Slow regex values and given-up rules from the last refresh (spec
    /// 038 FR-007, SC-005).
    private var matchMemory = MatchMemory()
    /// The bench's directory override; nil in the app (spec 039 research
    /// R8).
    private let scanTargets: [ScanTarget]?
    /// What the last refresh read, for the bench (spec 039 FR-002).
    private(set) var lastScanFigures = ScanFigures()
    /// Runs the index update off the actor (spec 039 FR-018).
    private let workers: ScanWorkers
    /// True while a scan is offloaded. The actor is suspended meanwhile
    /// and can take other calls: a `collect` waits for the scan to end, a
    /// reset is deferred, so the index is never touched by two at once
    /// (spec 039 research R7).
    private var scanning = false
    /// The `collect` calls waiting for the running scan, resumed in order
    /// when it ends; each checks `scanning` again before it runs.
    private var scanWaiters: [CheckedContinuation<Void, Never>] = []
    /// A `resetForEarlierWindow()` that arrived during a scan, applied at
    /// the end of that scan's `collect`.
    private var resetPending = false
    /// Checks the sessions' working directories for decision logs (spec 045
    /// FR-001, FR-012).
    private let probe: DecisionLogProbe
    /// The classifier rows read so far (spec 045 FR-003).
    private let classifierIndex: ClassifierLogIndex
    /// Decision logs logged as too large, each once (spec 045 FR-001).
    private var loggedTooLarge = Set<String>()
    /// Sessions logged with a possible double recording, each once (spec
    /// 045 FR-013).
    private var loggedDoubleRecording = Set<SessionKey>()

    /// `importedPrices` supplies the imported layer of the price table; its
    /// current value is read on every refresh (FR-001, FR-021).
    /// `fileSystem` lists folders for wildcard entries (spec 035 FR-004).
    /// `workers` runs the index update off the actor; the index parses its
    /// files on its own workers (spec 039 FR-017, FR-018). `scanTargets`,
    /// set only by the bench, replaces the configuration's directories for
    /// the scan; the profile candidates and the attribution still come from
    /// the configuration (spec 039 research R8). `probe` checks working
    /// directories for decision logs (spec 045 FR-012); `classifierIndex`
    /// holds the classifier rows, injectable for tests of its limits.
    public init(paths: Paths = Paths(), log: DiagnosticLog? = nil, builtInPrices: PriceTable? = nil,
                importedPrices: ImportedPriceStore? = nil,
                scanner: LogDirectoryScanner = LogDirectoryScanner(), index: LogIndex? = nil,
                fileSystem: any DirectoryFileSystem = LocalDirectoryFileSystem(),
                workers: ScanWorkers = .default, scanTargets: [ScanTarget]? = nil,
                probe: DecisionLogProbe = DecisionLogProbe(),
                classifierIndex: ClassifierLogIndex = ClassifierLogIndex()) throws {
        self.paths = paths
        self.log = log
        self.scanner = scanner
        self.builtInPrices = try builtInPrices ?? PriceTable.builtIn()
        self.importedPrices = importedPrices
        // The default index resolves projects against this home folder,
        // so missing directories outside it count as foreign (spec 051
        // FR-004).
        self.index = index ?? LogIndex(projectResolver: ProjectResolver(home: paths.home.path))
        self.fileSystem = fileSystem
        self.workers = workers
        self.scanTargets = scanTargets
        self.probe = probe
        self.classifierIndex = classifierIndex
    }

    /// The Claude Code directories of this refresh: the main directories,
    /// then the additional session directories of every Claude subscription
    /// and token-based Claude Code account with their wildcard matches,
    /// evaluated anew on every call (spec 035 FR-005, FR-008, spec 037
    /// FR-006).
    public nonisolated func resolution(for configuration: Configuration) -> SessionDirectoryResolution {
        SessionDirectoryResolver(paths: paths, fileSystem: fileSystem).resolve(.claudeCode, configuration: configuration)
    }

    /// The paths of `resolution(for:)`, for tests: the main Claude Code
    /// directories of spec 034 FR-008, then the additional ones (spec 035
    /// FR-008). `SessionDirectoryResolver` owns the rules.
    nonisolated func directories(for configuration: Configuration) -> [String] {
        resolution(for: configuration).directories.map(\.path)
    }

    public func collect(context: RefreshContext) async throws -> SourceOutput {
        // One scan at a time (spec 039 research R7): a call that arrives
        // during a scan waits for it and checks again when resumed.
        while scanning {
            await withCheckedContinuation { scanWaiters.append($0) }
        }
        scanning = true
        defer { endScan() }
        let started = Date()
        // The process's CPU seconds of this refresh, for its log line
        // (spec 039 FR-007).
        let cpuStarted = ProcessResources.cpuSeconds()
        let resolution = resolution(for: context.configuration)
        let scan = scanner.scan(targets: scanTargets
            ?? resolution.directories.map { ScanTarget(path: $0.path, isMain: $0.isMain, canonical: $0.canonical) })
        // An additional directory never fails the source or adds a problem:
        // its notes go to the log only (spec 035 FR-008).
        for note in scan.additionalNotes {
            log?.append(source: name, message: note, level: .warning)
        }
        for note in scan.routineNotes {
            log?.append(source: name, message: note, level: .info)
        }
        // `errors` holds main directories only, so this fails only when
        // nothing could be scanned and a main directory reported the error.
        if scan.scannedDirectories == 0, !scan.errors.isEmpty {
            logWildcards(resolution, originLabels: [:], withRecords: [], configuration: context.configuration)
            log?.append(source: name, message: "error: no log directory could be scanned: " + scan.errors.joined(separator: "; "), level: .error)
            throw ScanFailure(description: "no log directory could be scanned: " + scan.errors.joined(separator: "; "))
        }
        let pricer = PriceTable.effective(builtIn: builtInPrices, imported: importedPrices?.current ?? .empty,
                                          overrides: context.configuration.priceOverrides)
        let attributor = Attributor(configuration: context.configuration, paths: paths,
                                    additionalDirectories: resolution.additionalByAccount,
                                    profileAdditionalDirectories: resolution.profileAdditionalByAccount,
                                    matchMemory: matchMemory)
        let profiles = Self.profileCandidates(configuration: context.configuration, resolution: resolution, paths: paths)
        // The update runs on a dispatch thread at the refresh's priority
        // while this actor waits suspended, so neither the actor nor the
        // cooperative pool is held (spec 039 FR-018); its parse jobs run at
        // utility, its merge and attribution at the refresh's priority (spec
        // 038 FR-007). The box carries the index there: `scanning`
        // keeps every other use of the index out until the update returns.
        let box = UncheckedSendableBox(index)
        let classifierBox = UncheckedSendableBox(classifierIndex)
        let files = scan.files
        let originLabels = Self.originLabels(of: resolution, paths: paths)
        let window = context.window
        let now = context.now
        let parser = parser
        let probe = probe
        // The classifier step runs in the same offloaded closure, after the
        // index update; the probe's checks run on their own threads (spec
        // 045 plan "Refresh flow").
        let (stats, sessionRecords, classifier) = await workers.offload {
            let stats = box.value.update(files: files, window: window, parser: parser, attributor: attributor, pricer: pricer,
                                         profiles: profiles)
            let sessionRecords = box.value.records(originLabels: originLabels)
            let classifier = Self.classifierStep(sessionRecords: sessionRecords, index: classifierBox.value, probe: probe,
                                                 window: window, pricer: pricer, now: now)
            return (stats, sessionRecords, classifier)
        }
        lastScanFigures = ScanFigures(filesSeen: stats.filesSeen, filesRead: stats.filesRead, bytesRead: stats.bytesRead,
                                      linesVisited: stats.linesVisited, corpusBytes: scan.files.reduce(0) { $0 + $1.size })
        // The index reads the files a sat-out rule touched again next time;
        // the memory keeps that bounded (spec 038 FR-007, SC-005).
        matchMemory = attributor.matchMemory
        for account in attributor.drainSitOutAccounts() {
            let message = Attributor.sitOutLogLine(account: account)
            log?.append(source: name, message: message.text, level: message.level)
        }
        // The wildcard lines follow the index update, which knows the
        // records (spec 051 FR-010).
        logWildcards(resolution, originLabels: originLabels, withRecords: index.directoriesWithRecords,
                     configuration: context.configuration)
        // Appended in place: the session records' buffer is not copied.
        var records = sessionRecords
        records.append(contentsOf: classifier.attribution.records)
        let elapsed = Date().timeIntervalSince(started)
        var message = Self.statsLine(stats, directories: scan.scannedDirectories, elapsed: elapsed,
                                     cpu: ProcessResources.cpuSeconds() - cpuStarted)
        if !scan.errors.isEmpty {
            message += ", scanner errors: " + scan.errors.joined(separator: "; ")
        }
        log?.append(source: name, message: message, level: scan.errors.isEmpty ? .info : .warning)
        for message in classifierLogLines(classifier) {
            log?.append(source: name, message: message.text, level: message.level)
        }
        let notes = index.drainProjectNotes()
        if !notes.isEmpty {
            let message = Self.summarizeProjectNotes(notes)
            log?.append(source: name, message: message.text, level: message.level)
        }
        return .records(records)
    }

    /// One line per wildcard entry, so a user can tell whether it matched
    /// (spec 035 FR-016), with the origin labels of its folders that had
    /// records in the window (spec 051 FR-010), and the cap line when it is
    /// due (spec 035 FR-005).
    private func logWildcards(_ resolution: SessionDirectoryResolution, originLabels: [String: String],
                              withRecords: Set<String>, configuration: Configuration) {
        for report in resolution.wildcards {
            let labels = resolution.directories.lazy
                .filter { $0.origin == .wildcard(entry: report.entry) && withRecords.contains($0.canonical) }
                .compactMap { originLabels[$0.canonical] }
            log?.append(source: name, message: "wildcard \"\(report.entry)\": \(report.matched) folder(s) matched"
                        + OriginLabel.logSuffix(labels), level: .info)
            for message in report.listingMessages {
                log?.append(source: name, message: message.text, level: message.level)
            }
        }
        for message in capLog.messages(for: resolution.wildcards, configuration: configuration) {
            log?.append(source: name, message: message.text, level: message.level)
        }
    }

    /// The origin label of every directory a wildcard entry matched, keyed
    /// by canonical directory; a directory named by several routes takes
    /// the label of the first, as the resolution records it (spec 051
    /// FR-009).
    static func originLabels(of resolution: SessionDirectoryResolution, paths: Paths) -> [String: String] {
        var labels: [String: String] = [:]
        for directory in resolution.directories {
            guard case .wildcard(let entry) = directory.origin,
                  let label = OriginLabel.label(entry: entry, path: directory.path, paths: paths) else { continue }
            labels[directory.canonical] = label
        }
        return labels
    }

    /// What the classifier step of one refresh produced (spec 045 plan
    /// "Refresh flow"). It keeps only what `collect` logs afterwards, not
    /// the probe's report with the bytes it read.
    struct ClassifierStepResult {
        /// Directories whose time-out is logged in this refresh (FR-012).
        var newlyTimedOut: [String]
        var indexStats: ClassifierIndexStats
        var attribution: ClassifierAttributionResult
        /// The canonical directories of this refresh's checks, so what was
        /// logged once is forgotten only when its directory is gone.
        var directories: Set<String> = []
        /// The session keys of this refresh's session records.
        var sessions: Set<SessionKey> = []
    }

    /// The classifier step (spec 045 plan "Refresh flow", steps 2 to 5): the
    /// distinct working directories of the Claude Code session records are
    /// checked by the probe, the index parses what it read, and every
    /// counted row is attributed anew from the current session spans
    /// (FR-001, FR-002, FR-003, FR-006). `sessionRecords` are the session
    /// index's records, all of them session records at or after the window
    /// start. Rows dated after `now` wait in the index until their time
    /// comes.
    static func classifierStep(sessionRecords: [UsageRecord], index: ClassifierLogIndex, probe: DecisionLogProbe,
                               window: DateInterval, pricer: PriceTable, now: Date = .distantFuture) -> ClassifierStepResult {
        var directories = Set<String>()
        var sessions = Set<SessionKey>()
        for record in sessionRecords where record.harness == .claudeCode {
            if let cwd = record.cwd { directories.insert(cwd) }
            if let key = record.sessionKey { sessions.insert(key) }
        }
        // Each directory is claimed by whichever of its spellings' threads
        // gets there first, so the order does not matter (FR-001).
        let report = probe.check(directories: Array(directories), known: index.prepare(for: window), notBefore: window.start)
        let indexStats = index.update(report: report, window: window)
        let attribution = ClassifierAttribution.records(entries: index.sortedEntries, sessionRecords: sessionRecords,
                                                        canonical: report.canonical, pricer: pricer, now: now)
        return ClassifierStepResult(newlyTimedOut: report.newlyTimedOut, indexStats: indexStats, attribution: attribution,
                                    directories: Set(report.canonical.values), sessions: sessions)
    }

    /// The diagnostic lines of the classifier step (spec 045 FR-013, plan
    /// "Diagnostics"): the summary when a decision log was found or a
    /// directory timed out, was busy or skipped; a too-large log once per
    /// file; a possible double recording once per session. Only working
    /// directories, counts and session ids are logged, never row content.
    /// Problem lines are warnings; a healthy summary is info, so a routine
    /// refresh stays out of the Log tab's problems view (design 2026-12-16,
    /// amended 2026-12-18: a per-refresh deferral is healthy too).
    private func classifierLogLines(_ step: ClassifierStepResult) -> [DiagnosticMessage] {
        var lines: [DiagnosticMessage] = []
        let stats = step.indexStats
        // Once per directory until a check of it finishes again (FR-012).
        for directory in step.newlyTimedOut {
            lines.append(DiagnosticMessage(level: .warning,
                                           text: String(format: "decision log check of %@ did not finish within %.0f s; tried again on a later refresh",
                                                        directory, probe.timeout)))
        }
        for path in stats.tooLargePaths where loggedTooLarge.insert(path).inserted {
            lines.append(DiagnosticMessage(level: .warning,
                                           text: "decision log in \((path as NSString).deletingLastPathComponent) skipped: larger than \(DecisionLogProbe.maximumSize / (1024 * 1024)) MB"))
        }
        for path in stats.tooManyRowsPaths where loggedTooLarge.insert(path).inserted {
            lines.append(DiagnosticMessage(level: .warning,
                                           text: "decision log in \((path as NSString).deletingLastPathComponent) skipped: more than \(classifierIndex.maximumRowsPerLog) rows"))
        }
        for path in stats.tooManyModelsPaths where loggedTooLarge.insert(path).inserted {
            lines.append(DiagnosticMessage(level: .warning,
                                           text: "decision log in \((path as NSString).deletingLastPathComponent) skipped: more than \(classifierIndex.maximumModelsPerLog) models"))
        }
        if let summary = Self.classifierSummaryLine(stats, step.attribution) {
            // A healthy check is routine info, so it stays out of the Log
            // tab's problems view; a problem anywhere in it makes it a
            // warning. A deferral by the per-refresh limit is not a
            // problem, only a stuck check is (design 2026-12-16, amended
            // 2026-12-18).
            let healthy = stats.timedOut == 0 && stats.stuck == 0 && stats.skipped == 0 && stats.unreadable == 0
            lines.append(DiagnosticMessage(level: healthy ? .info : .warning, text: summary))
        }
        for key in step.attribution.doubleRecordingSessions.sorted() where loggedDoubleRecording.insert(key).inserted {
            // A session file path stands in for a missing session id; it is
            // no working directory, so it is not logged (FR-013).
            lines.append(DiagnosticMessage(level: .warning,
                                           text: "possible double recording: \(key.loggable) has a session record and a classifier row with the same token counts"))
        }
        // A log is forgotten when its directory is no longer checked, a
        // session when it left the window, so the sets do not grow with
        // every log or session ever seen; a busy or timed-out directory
        // keeps its canonical directory and is not logged again.
        loggedTooLarge = loggedTooLarge.filter { step.directories.contains(($0 as NSString).deletingLastPathComponent) }
        loggedDoubleRecording.formIntersection(step.sessions)
        return lines
    }

    /// The summary line of the classifier step, nil when no decision log
    /// was found and no directory timed out, was busy or skipped (spec 045
    /// FR-013). Rows counted, assigned and unassigned cover every row kept;
    /// lines without usage and malformed lines are those of the bytes read
    /// in this refresh, so a skipped line is reported once. Only when it
    /// happened, the stuck checks are named, so the busy count can be
    /// decomposed into stuck checks and routine deferrals, and the
    /// unreadable logs follow as the line's last segment (design
    /// 2026-12-18).
    static func classifierSummaryLine(_ stats: ClassifierIndexStats, _ attribution: ClassifierAttributionResult) -> String? {
        guard stats.logsFound > 0 || stats.timedOut > 0 || stats.busy > 0 || stats.skipped > 0 || stats.unreadable > 0 else {
            return nil
        }
        let line = String(format: "decision logs read %ld (found %ld, checked %ld, timed out %ld, busy %ld, skipped %ld), rows counted %ld, assigned %ld, unassigned %ld, in new lines: without usage %ld, malformed %ld",
                          stats.logsRead, stats.logsFound, stats.checked, stats.timedOut, stats.busy, stats.skipped,
                          attribution.records.count, attribution.assigned, attribution.unassigned, stats.withoutUsage, stats.malformed)
        // Only when it happened, so the usual line stays as it was.
        var text = stats.stuck > 0 ? line + String(format: ", stuck %ld", stats.stuck) : line
        if stats.unreadable > 0 { text += String(format: ", unreadable %ld", stats.unreadable) }
        return text
    }

    /// The directories a session file's shape lines may name: every
    /// account's main Claude Code directory (a Claude subscription's, a
    /// token-based Claude Code account's, `~/.claude` for an empty field)
    /// and every spelling of the additional directories of this refresh
    /// with their wildcard matches, each with its claimant (spec 037 FR-001,
    /// FR-002, FR-003).
    /// The home folder and `/` are no Claude Code directory (spec 034 FR-008).
    static func profileCandidates(configuration: Configuration, resolution: SessionDirectoryResolution,
                                  paths: Paths) -> SessionProfile.Candidates {
        let homeOrRoot: Set<String> = [Attributor.canonical(paths.home.path), "/"]
        var entries: [SessionProfile.Entry] = []
        for account in configuration.accounts {
            guard let main = account.agentDirectory(for: .claudeCode),
                  !homeOrRoot.contains(Attributor.canonical(paths.expand(main))) else { continue }
            entries.append(SessionProfile.Entry(accountId: account.id, path: main, rank: .main))
        }
        // Every listed or matched spelling, so an alias of a directory read
        // through another spelling is still found (FR-002).
        for item in resolution.profileSpellings {
            entries.append(SessionProfile.Entry(accountId: item.accountId, path: item.path, canonical: item.canonical,
                                                rank: .additional, isWildcardMatch: item.isWildcardMatch))
        }
        return SessionProfile.Candidates(entries: entries, paths: paths)
    }

    /// The log line of a refresh. `%ld` because the counters are `Int`:
    /// `%d` reads 32 bits and turned byte counts above 2 GB negative.
    /// `directories` is the number of directories that existed and were
    /// read, main and additional (spec 035 FR-016). The profile counts are
    /// three disjoint buckets over the distinct files read in this refresh:
    /// how many named a configured directory, how many inherited their
    /// profile from their parent session file, and how many named none, so
    /// a change of Claude Code's file format shows up and the inheritance
    /// stays observable (spec 037 FR-012, spec 048 FR-004,
    /// contracts/diagnostic-log.md). `cpu` is the process's CPU seconds
    /// between the start and the end of the refresh, whatever else the app
    /// did meanwhile (spec 039 FR-007).
    static func statsLine(_ stats: LogIndexStats, directories: Int, elapsed: TimeInterval, cpu: Double? = nil) -> String {
        let line = String(format: "directories read %ld, files seen %ld, re-read %ld (%ld bytes), records since collection start %ld, profile named %ld, inherited %ld, none %ld, %.3f s",
                          directories, stats.filesSeen, stats.filesRead, stats.bytesRead, stats.recordsInWindow,
                          stats.filesWithProfile, stats.filesWithInheritedProfile, stats.filesWithoutProfile, elapsed)
        return cpu.map { line + String(format: ", cpu %.1f s", $0) } ?? line
    }

    /// One line for all project fallbacks of a refresh: deleted scratch
    /// directories are common and must not flood the log. The line is a
    /// warning only when a fallback is one: a deleted directory alone is
    /// routine info, so it stays out of the problems view (design
    /// 2026-12-16, amended 2026-12-18). Warning notes come first among the
    /// shown details, so the reason a line is a warning stays visible; the
    /// order within a level is kept, and the count and the "and N more"
    /// suffix still cover every note (design 2026-12-18).
    static func summarizeProjectNotes(_ notes: [ProjectFallbackNote]) -> DiagnosticMessage {
        let shown = 5
        let ordered = notes.filter { $0.level == .warning } + notes.filter { $0.level != .warning }
        let details = ordered.prefix(shown).map { $0.text.replacingOccurrences(of: "project fallback for ", with: "") }
        var text = "project fallback for \(notes.count) working director\(notes.count == 1 ? "y" : "ies"): "
            + details.joined(separator: "; ")
        if notes.count > shown { text += "; and \(notes.count - shown) more" }
        let level: LogLevel = notes.contains { $0.level == .warning } ? .warning : .info
        return DiagnosticMessage(level: level, text: text)
    }

    /// Drops the index. During a scan the reset waits for the scan's end, so
    /// the running `collect` still returns its records and the next one
    /// reads every file again (spec 039 research R7).
    public func resetForEarlierWindow() {
        guard !scanning else {
            resetPending = true
            return
        }
        resetIndex()
    }

    private func resetIndex() {
        index.reset()
        classifierIndex.reset()
        log?.append(source: name, message: "collection start moved earlier, index reset", level: .info)
    }

    /// Ends a `collect`, after its records, figures and log line were
    /// taken: applies a deferred reset, then lets the waiting calls in.
    private func endScan() {
        if resetPending {
            resetPending = false
            resetIndex()
        }
        scanning = false
        let waiters = scanWaiters
        scanWaiters = []
        for waiter in waiters { waiter.resume() }
    }

    /// True while a scan runs, for the tests of spec 039 FR-018.
    func isScanning() -> Bool { scanning }

    /// The `collect` calls waiting for the running scan, for the tests.
    func waitingCollects() -> Int { scanWaiters.count }
}
