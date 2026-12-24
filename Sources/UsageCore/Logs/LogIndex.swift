import Foundation

/// Per-file parse state (data-model.md, FileIndexEntry).
public struct FileIndexEntry: Equatable, Sendable {
    public var canonicalPath: String
    public var size: Int
    public var modificationDate: Date
    /// Bytes consumed up to the last complete line.
    public var parsedOffset: Int
    public var configDirectory: String
    /// Records with `timestamp >= window.start`; the upper bound is applied by the Aggregator.
    public var records: [UsageRecord]
    /// The canonical configuration directory in effect at the end of the
    /// last read, carried to appended lines (spec 037 FR-001); nil when no
    /// shape line named one.
    public var profile: String? = nil
    /// The parent's profile the file's records were attributed with, for a
    /// file below a `subagents` folder whose own lines named no configured
    /// directory; nil when the file is not below one, named a directory
    /// itself, or no parent profile existed (spec 048 FR-002, FR-003).
    /// `profile != nil` implies `inheritedProfile == nil`: own lines win.
    public var inheritedProfile: String? = nil
    /// True once any shape line was seen, named, none or ambiguous (spec 037
    /// data-model "FileIndexEntry"); a newly configured directory may make
    /// a named line ambiguous.
    public var sawShapeLine: Bool = false
    /// Every canonical directory a shape line of the file named, so a
    /// candidate change re-reads the file when any of them changes claimants
    /// (spec 037 FR-001).
    public var namedProfiles: Set<String> = []
    /// True once a shape line named no configured directory, so a new
    /// candidate may name one now (spec 037 FR-001).
    public var sawNoneShapeLine: Bool = false
    /// True once a shape line named several configured directories, so a
    /// removed candidate may leave one named (spec 037 FR-001).
    public var sawAmbiguousShapeLine: Bool = false
    /// True when a condition sat out while the file's records were
    /// attributed, so the next update reads it again from the start; its
    /// records count as attributed until then (spec 038 FR-007, research
    /// R5).
    public var reattribute: Bool = false
}

public struct LogIndexStats: Equatable, Sendable {
    public var filesSeen = 0
    public var filesRead = 0
    public var bytesRead = 0
    public var recordsInWindow = 0
    /// Files read in this refresh whose profile in effect at the end of the
    /// read is named, or nil (spec 037 FR-012).
    public var filesWithProfile = 0
    /// Files read in this refresh whose profile came from their parent
    /// session file (spec 048 FR-004); named, inherited and none are
    /// disjoint buckets over the distinct files read, while `filesRead`
    /// counts reads, so a file the reconcile pass reads again counts once
    /// here and twice there.
    public var filesWithInheritedProfile = 0
    public var filesWithoutProfile = 0
    /// Non-empty complete lines visited in this update, for the bench
    /// (spec 039 FR-002, research R8).
    public var linesVisited = 0

    public init() {}
}

/// What a source's last refresh read, kept for the bench report (spec 039
/// FR-002, research R8).
public struct ScanFigures: Equatable, Sendable {
    /// Session files found, in the window or not.
    public var filesSeen = 0
    /// Files read and parsed.
    public var filesRead = 0
    /// Bytes read from the files read.
    public var bytesRead = 0
    /// Non-empty lines visited in the files read.
    public var linesVisited = 0
    /// The size of every file found: the corpus the refresh ran over.
    public var corpusBytes = 0

    public init(filesSeen: Int = 0, filesRead: Int = 0, bytesRead: Int = 0, linesVisited: Int = 0, corpusBytes: Int = 0) {
        self.filesSeen = filesSeen
        self.filesRead = filesRead
        self.bytesRead = bytesRead
        self.linesVisited = linesVisited
        self.corpusBytes = corpusBytes
    }
}

/// In-memory incremental index over session log files (FR-018, research R8).
/// Not thread-safe by itself; `SessionLogSource` (an actor) owns it. Files
/// that need reading are parsed on the bounded workers (spec 039 FR-017);
/// merging is sequential.
public final class LogIndex {
    public private(set) var entries: [String: FileIndexEntry] = [:]
    private var priceTable: PriceTable?
    private var attributionFingerprint: String?
    /// Per canonical directory, the `Attributor.claimKey(forDirectory:)` its
    /// records were attributed with (spec 035 FR-012).
    private var claimKeys: [String: String] = [:]
    /// Window start of the previous update; records before it were pruned.
    private var lastWindowStart: Date?
    /// The profile candidates the entries were read with (spec 037 plan
    /// "Re-read rules in LogIndex").
    private var profileCandidates: SessionProfile.Candidates?
    /// Upper bound on the bytes read and parsed per batch. A full re-read
    /// over a month-long collection window (spec 003 research R2) would
    /// otherwise hold the raw lines of every changed file at once.
    private let batchBytes: Int
    private let projects: ProjectResolver
    /// The threads that read and parse a batch's files (spec 039 FR-017).
    private let workers: ScanWorkers
    /// Test hook, called on the merging thread before each batch's merge.
    var beforeMerge: (() -> Void)?

    public init(batchBytes: Int = 64 * 1024 * 1024, projectResolver: ProjectResolver = ProjectResolver(),
                workers: ScanWorkers = .default) {
        self.batchBytes = max(1, batchBytes)
        self.projects = projectResolver
        self.workers = workers
    }

    /// Fallback notes from project resolution since the last call.
    public func drainProjectNotes() -> [ProjectFallbackNote] {
        projects.drainNotes()
    }

    /// All indexed records, in a stable order (by file path, then timestamp).
    public var records: [UsageRecord] {
        entries.keys.sorted().flatMap { entries[$0]!.records }
    }

    /// `records`, each stamped with the origin label of the directory its
    /// file was read from, keyed by canonical directory; files of other
    /// directories keep no label (spec 051 FR-009). The stored records stay
    /// unlabeled, so a label follows the current configuration.
    public func records(originLabels: [String: String]) -> [UsageRecord] {
        guard !originLabels.isEmpty else { return records }
        return entries.keys.sorted().flatMap { key -> [UsageRecord] in
            let entry = entries[key]!
            guard let label = originLabels[entry.configDirectory] else { return entry.records }
            return entry.records.map { record in
                var labeled = record
                labeled.originLabel = label
                return labeled
            }
        }
    }

    /// The canonical directories whose files hold records in the window,
    /// for the wildcard log lines (spec 051 FR-010).
    public var directoriesWithRecords: Set<String> {
        Set(entries.values.lazy.filter { !$0.records.isEmpty }.map(\.configDirectory))
    }

    public func reset() {
        entries = [:]
        claimKeys = [:]
        lastWindowStart = nil
        profileCandidates = nil
    }

    /// Work item for one file that changed since the last update.
    struct ReadJob {
        let file: ScannedFile
        let offset: Int
        let fresh: Bool
        /// The profile in effect before the first unread line: the entry's
        /// stored profile for appended lines, nil for a fresh read.
        var startProfile: String? = nil
        /// True for a read again after a rule sat out: if the rule times
        /// out again in this file, it is not flagged again, so a record the
        /// rule is always slow on costs no further reads (spec 038 FR-007,
        /// SC-005).
        var retry: Bool = false
        /// True for a retry of a file that grew since: it runs after the
        /// retries of unchanged files, since its appended lines are new
        /// data (spec 038 FR-007).
        var grew: Bool = false
        /// The parent session file's profile at job-build time, from
        /// `entries[parentSessionPath(of: file)]?.profile`; nil for every
        /// file not below a `subagents` folder (spec 048 FR-002,
        /// data-model "ReadJob").
        var inheritedProfile: String? = nil

        /// The processing order: retries of unchanged files, then of grown
        /// files, then everything else.
        var rank: Int { retry ? (grew ? 1 : 0) : 2 }
    }

    private struct ReadResult {
        var parsed: [(record: RawUsageRecord, rawLine: Data, profile: String?)] = []
        var consumed = 0
        var total = 0
        /// Non-empty complete lines visited (spec 039 FR-002).
        var lines = 0
        /// The profile in effect at the end of the read.
        var profile: String?
        var sawShapeLine = false
        var namedProfiles: Set<String> = []
        var sawNoneShapeLine = false
        var sawAmbiguousShapeLine = false
        /// True when the read named a profile for the first time in a file
        /// read before without one: its earlier records must be attributed
        /// again (spec 037 FR-001).
        var namedLate = false
    }

    /// `profiles` are the configured Claude Code directories a session
    /// file's shape lines may name (spec 037 FR-001); with none, no file
    /// gets a profile and attribution is unchanged.
    public func update(files: [ScannedFile], window: DateInterval, parser: SessionRecordParser,
                       attributor: Attributor, pricer: PriceTable,
                       profiles: SessionProfile.Candidates = .empty) -> LogIndexStats {
        var stats = LogIndexStats()
        stats.filesSeen = files.count

        // Attribution rules changed: raw lines are not kept, so start over.
        if let previous = attributionFingerprint, previous != attributor.fingerprint {
            entries = [:]
        }
        attributionFingerprint = attributor.fingerprint

        // The additional claims on a directory changed (a wildcard match
        // appeared, disappeared or left the cap, or a list was edited), or a
        // file is now reached through another directory: only those files
        // are read again, never the whole index (spec 035 FR-012, research
        // R5).
        var keys: [String: String] = [:]
        var directoryOfFile: [String: String] = [:]
        for file in files {
            directoryOfFile[file.canonicalPath] = file.configDirectory
            if keys[file.configDirectory] == nil {
                keys[file.configDirectory] = attributor.claimKey(forDirectory: file.configDirectory)
            }
        }
        for (key, entry) in entries {
            if let directory = directoryOfFile[key], directory != entry.configDirectory
                || claimKeys[entry.configDirectory] != keys[entry.configDirectory] {
                entries[key] = nil
            }
        }
        claimKeys = keys

        // The profile candidates changed: only files whose profiles could
        // change are read again (spec 037 FR-001, plan "Re-read rules in
        // LogIndex"):
        // - a named profile that left the candidates or changed claimants;
        // - an inherited profile whose directory changed claimants, so the
        //   entry is re-read and takes the new claimant like a named one
        //   (spec 048 FR-002, US2 scenario 3);
        // - a new spelling, when a shape line named none, which it may
        //   name now;
        // - a newly configured spelling (main directory or literal entry),
        //   when the file has any shape line, which may now name two;
        // - a removed spelling, when a shape line named several, which may
        //   name one now, or named that spelling's directory, which it may
        //   no longer name.
        // Files without shape lines keep their records, and a wildcard match
        // that appears or disappears re-reads only the files it can affect
        // (spec 035 FR-012). A new wildcard match that also appears in a
        // line already named stays unnoticed until the file changes.
        if let previous = profileCandidates, previous.key != profiles.key {
            let grew = !profiles.spellings.isSubset(of: previous.spellings)
            let configuredGrew = !profiles.configuredSpellings.isSubset(of: previous.configuredSpellings)
            let removed = previous.spellings.subtracting(profiles.spellings)
            let shrank = !removed.isEmpty
            // Directories that lost a spelling: a line that named one through
            // it may name none now.
            let lostSpelling = Set(removed.map(\.canonical))
            for (key, entry) in entries {
                let claimChanged = entry.namedProfiles.contains {
                    profiles.claimKey(forDirectory: $0) != previous.claimKey(forDirectory: $0)
                }
                let inheritedClaimChanged = entry.inheritedProfile.map { inherited in
                    profiles.claimKey(forDirectory: inherited) != previous.claimKey(forDirectory: inherited)
                } ?? false
                if claimChanged
                    || inheritedClaimChanged
                    || (grew && entry.sawNoneShapeLine)
                    || (configuredGrew && entry.sawShapeLine)
                    || (shrank && entry.sawAmbiguousShapeLine)
                    || !entry.namedProfiles.isDisjoint(with: lostSpelling) {
                    entries[key] = nil
                }
            }
        }
        profileCandidates = profiles

        // Window start moved earlier (alignment account or fallback changed
        // between refreshes, or a monthly group widened the collection
        // window): records before the old start were pruned and unchanged
        // files would not be re-read, so start over (FR-023).
        if let previous = lastWindowStart, window.start < previous {
            entries = [:]
        }
        lastWindowStart = window.start

        // Prices changed: re-price what is already indexed (US2 scenario 3).
        if let previous = priceTable, previous != pricer {
            for key in entries.keys {
                entries[key]!.records = entries[key]!.records.map { record in
                    var r = record
                    r.costUSD = pricer.cost(model: record.model, input: record.inputTokens, output: record.outputTokens,
                                            cacheWrite5m: record.cacheWrite5mTokens, cacheWrite1h: record.cacheWrite1hTokens,
                                            cacheRead: record.cacheReadTokens)
                    return r
                }
            }
        }
        priceTable = pricer

        let present = Set(files.map(\.canonicalPath))
        for key in entries.keys where !present.contains(key) {
            entries[key] = nil
        }

        // Phase 1: decide per file.
        var jobs: [ReadJob] = []
        for file in files {
            if file.modificationDate < window.start {
                entries[file.canonicalPath] = nil
                continue
            }
            let existing = entries[file.canonicalPath]
            if let entry = existing, entry.size == file.size, entry.modificationDate == file.modificationDate, !entry.reattribute {
                continue
            }
            let existingOffset = existing?.parsedOffset ?? 0
            // A file read while a condition sat out is read from the start
            // (spec 038 research R5). That read is the retry of the records
            // the condition sat out on, also when lines were appended since,
            // so a time-out in it gives the condition up and an actively
            // written file settles like the others; a file that was
            // replaced (shorter than its parsed offset) is new data (spec
            // 038 FR-007, SC-005).
            let flagged = existing?.reattribute == true
            let retry = flagged && file.size >= existingOffset
            let grew = existing?.size != file.size || existing?.modificationDate != file.modificationDate
            let inherited = SessionProfile.parentSessionPath(of: file.canonicalPath)
                .flatMap { entries[$0]?.profile }
            // The inherited profile moved since the last read (its parent
            // entry vanished, was reset or was invalidated above): the whole
            // file is read from the start, so no record keeps the old
            // parent's account (spec 048 FR-002, FR-003). A file whose own
            // lines named a directory is exempt (FR-003 last sentence), and
            // the reconcile pass still follows the parent's profile at this
            // refresh's end.
            let inheritedChanged = existing?.profile == nil && existing?.inheritedProfile != inherited
            let fresh = existing == nil || file.size < existingOffset || flagged || inheritedChanged
            jobs.append(ReadJob(file: file, offset: fresh ? 0 : existingOffset, fresh: fresh,
                                startProfile: fresh ? nil : entries[file.canonicalPath]?.profile, retry: retry,
                                grew: retry && grew, inheritedProfile: inherited))
        }

        // Retries of unchanged files first, then of grown files, then new
        // or changed data, each in scan order: a time-out in appended or new
        // data then cannot make the condition sit out for an unchanged
        // file's retry, and a retry that times out gives the condition up,
        // so the retries settle (spec 038 FR-007, SC-005).
        jobs = (0...2).flatMap { rank in jobs.filter { $0.rank == rank } }

        // Phases 2 and 3 run per batch of at most `batchBytes` unread bytes,
        // so peak memory is bounded by one batch, not by every changed file.
        var readPaths = Set<String>()
        var late: [ReadJob] = []
        for batch in Self.batches(of: jobs, maxBytes: batchBytes) {
            late += readAndMerge(batch, parser: parser, attributor: attributor, pricer: pricer, profiles: profiles, stats: &stats)
            readPaths.formUnion(batch.map(\.file.canonicalPath))
        }
        // A file whose first profile arrived in this read is read again
        // from the start, so its earlier records take that profile (spec
        // 037 FR-001).
        if !late.isEmpty {
            for batch in Self.batches(of: late, maxBytes: batchBytes) {
                _ = readAndMerge(batch, parser: parser, attributor: attributor, pricer: pricer, profiles: profiles, stats: &stats)
            }
        }
        // A subagent entry whose stored inherited profile differs from its
        // parent's profile in effect now is read again from the start, so
        // no stale attribution survives the refresh whatever order the
        // files were read in (spec 048 FR-003, research R3). The parent's
        // profile first appearing in this refresh and a configured
        // directory change that moved it are covered alike, and a missing
        // parent yields the desired nil, the rule step. Files whose own
        // lines named a directory never enter the comparison. A round that
        // changed nothing ends the loop; one round always suffices in
        // practice, since a re-read never touches a parent entry and stores
        // exactly the desired value, so the bound only guards a future
        // change to that invariant (data-model "Reconcile pass").
        for _ in 0..<3 {
            var reread: [ReadJob] = []
            for file in files {
                guard let entry = entries[file.canonicalPath], entry.profile == nil,
                      let parent = SessionProfile.parentSessionPath(of: file.canonicalPath) else { continue }
                let desired = entries[parent]?.profile
                guard desired != entry.inheritedProfile else { continue }
                entries[file.canonicalPath] = nil
                reread.append(ReadJob(file: file, offset: 0, fresh: true, inheritedProfile: desired))
            }
            if reread.isEmpty { break }
            readPaths.formUnion(reread.map(\.file.canonicalPath))
            for batch in Self.batches(of: reread, maxBytes: batchBytes) {
                _ = readAndMerge(batch, parser: parser, attributor: attributor, pricer: pricer, profiles: profiles, stats: &stats)
            }
        }
        // The three profile buckets are disjoint: a file whose own lines
        // named a directory counts as named, one whose profile came from
        // its parent as inherited, and one with neither as none (spec 048
        // FR-004).
        for path in readPaths {
            let entry = entries[path]
            if entry?.profile != nil {
                stats.filesWithProfile += 1
            } else if entry?.inheritedProfile != nil {
                stats.filesWithInheritedProfile += 1
            } else {
                stats.filesWithoutProfile += 1
            }
        }

        // Prune and count.
        for key in entries.keys {
            entries[key]!.records.removeAll { $0.timestamp < window.start }
            stats.recordsInWindow += entries[key]!.records.count
        }
        return stats
    }

    /// Splits `jobs` into consecutive batches whose unread bytes stay within
    /// `maxBytes`; a single larger file forms its own batch.
    static func batches(of jobs: [ReadJob], maxBytes: Int) -> [ArraySlice<ReadJob>] {
        var result: [ArraySlice<ReadJob>] = []
        var start = jobs.startIndex
        var bytes = 0
        for i in jobs.indices {
            let size = max(0, jobs[i].file.size - jobs[i].offset)
            if i > start && bytes + size > maxBytes {
                result.append(jobs[start..<i])
                start = i
                bytes = 0
            }
            bytes += size
        }
        if start < jobs.endIndex {
            result.append(jobs[start..<jobs.endIndex])
        }
        return result
    }

    /// Returns the jobs whose file named its first profile late and must be
    /// read again from the start.
    private func readAndMerge(_ jobs: ArraySlice<ReadJob>, parser: SessionRecordParser, attributor: Attributor,
                              pricer: PriceTable, profiles: SessionProfile.Candidates, stats: inout LogIndexStats) -> [ReadJob] {
        let jobs = Array(jobs)
        // Phase 2: read and parse changed files on the workers. Shape lines
        // are detected in file order, so each record takes the profile of
        // the latest shape line before it; records before the first one
        // take the first (spec 037 FR-001). Nothing of a shape line but
        // the matched directory is kept (FR-004).
        // The files are read and parsed on the bounded workers, the file
        // with the most unread bytes first (spec 039 FR-017); each job
        // writes only its own slot.
        var results = [ReadResult?](repeating: nil, count: jobs.count)
        results.withUnsafeMutableBufferPointer { buffer in
            let slots = buffer
            workers.forEach(jobs: jobs.count, weight: { max(0, jobs[$0].file.size - jobs[$0].offset) }) { i in
                slots[i] = Self.read(jobs[i], parser: parser, profiles: profiles)
            }
        }

        // Phase 3: merge sequentially (attribution, pricing, dedupe).
        beforeMerge?()
        var late: [ReadJob] = []
        for (i, job) in jobs.enumerated() {
            let result = results[i] ?? ReadResult()
            let file = job.file
            // Every read counts, a first read that named its profile late
            // too, as its bytes do.
            stats.linesVisited += result.lines
            if result.namedLate {
                // Read again from the start with the profile (FR-001). The
                // bytes of this read count too; the file counts once, with
                // the second read.
                stats.bytesRead += result.total
                entries[file.canonicalPath] = nil
                late.append(ReadJob(file: file, offset: 0, fresh: true))
                continue
            }
            var entry = job.fresh
                ? FileIndexEntry(canonicalPath: file.canonicalPath, size: 0, modificationDate: file.modificationDate,
                                 parsedOffset: 0, configDirectory: file.configDirectory, records: [])
                : entries[file.canonicalPath]!
            stats.filesRead += 1
            stats.bytesRead += result.total
            if !result.parsed.isEmpty {
                let deduped = SessionRecordParser.dedupe(result.parsed.map(\.record))
                var rawByKey: [String: Data] = [:]
                var profileByKey: [String: String] = [:]
                for (raw, line, profile) in result.parsed {
                    rawByKey[Self.key(raw)] = line
                    profileByKey[Self.key(raw)] = profile
                }
                var merged: [String: UsageRecord] = [:]
                for existing in entry.records { merged[Self.key(existing)] = existing }
                // One `String` instance per distinct session key and working
                // directory of this merge, so the records of one file share
                // their storage (spec 045 research R2 "Memory").
                var shared: [String: String] = [:]
                func share(_ value: String?) -> String? {
                    guard let value else { return nil }
                    if let existing = shared[value] { return existing }
                    shared[value] = value
                    return value
                }
                // A rule that sits out, or times out, while this file is
                // attributed may have decided some of its records
                // differently: read the file again next time; a retry whose
                // own record timed out again is not read again until the
                // rules change (spec 038 FR-007, SC-005).
                let tracked = attributor.tracking(retry: job.retry) {
                    for raw in deduped {
                        let rawLine = rawByKey[Self.key(raw)].map { String(decoding: $0, as: UTF8.self) } ?? ""
                        let accountId = attributor.accountId(for: raw, rawLine: rawLine, fileConfigDirectory: file.configDirectory,
                                                             profileDirectory: profileByKey[Self.key(raw)])
                        // The session key is the session id, or the file
                        // without one (spec 045 FR-005, clarification Q1).
                        var record = UsageRecord(raw: raw, canonicalModel: PriceTable.canonicalModel(raw.model),
                                                 accountId: accountId, costUSD: pricer.cost(of: raw),
                                                 project: projects.project(forCwd: raw.cwd),
                                                 sessionKey: raw.sessionId.flatMap(share).map(SessionKey.id)
                                                     ?? share(file.canonicalPath).map(SessionKey.file))
                        record.cwd = share(raw.cwd)
                        merged[Self.key(raw)] = record
                    }
                }
                if tracked.reattribute { entry.reattribute = true }
                entry.records = merged.values.sorted { $0.timestamp < $1.timestamp }
            }
            entry.parsedOffset = job.offset + result.consumed
            entry.size = job.offset + result.total
            entry.modificationDate = file.modificationDate
            entry.configDirectory = file.configDirectory
            entry.profile = result.profile
            // What the file's records were attributed with: the own
            // profile when its lines named one, else the inherited value;
            // a file that named a directory itself stores nil (own lines
            // win, spec 048 FR-002, FR-003).
            entry.inheritedProfile = entry.profile == nil ? job.inheritedProfile : nil
            entry.sawShapeLine = entry.sawShapeLine || result.sawShapeLine
            entry.namedProfiles.formUnion(result.namedProfiles)
            entry.sawNoneShapeLine = entry.sawNoneShapeLine || result.sawNoneShapeLine
            entry.sawAmbiguousShapeLine = entry.sawAmbiguousShapeLine || result.sawAmbiguousShapeLine
            entries[file.canonicalPath] = entry
        }
        return late
    }

    private static func key(_ record: RawUsageRecord) -> String {
        record.messageId.isEmpty ? "req:" + record.requestId : "msg:" + record.messageId
    }

    private static func key(_ record: UsageRecord) -> String {
        record.messageId.isEmpty ? "req:" + record.requestId : "msg:" + record.messageId
    }

    /// Reads one changed file's unread bytes once and walks its complete
    /// lines in place (spec 039 FR-012, research R3). Each line is
    /// classified from its top-level `type` (FR-013, research R4): only
    /// assistant lines are copied and decoded, only shape lines are copied
    /// and searched for configured directories (FR-014). A line the
    /// classifier cannot decide is handled as every line was before:
    /// decoded, then searched when it yields no record. Shape lines are
    /// detected in file order, so each record takes the profile of the
    /// latest shape line before it; records before the first one take the
    /// first (spec 037 FR-001). Nothing of a shape line but the matched
    /// directory is kept (FR-004).
    private static func read(_ job: ReadJob, parser: SessionRecordParser, profiles: SessionProfile.Candidates) -> ReadResult {
        let data = readUnreadBytes(path: job.file.canonicalPath, from: job.offset)
        var result = ReadResult(total: data.count)
        var current = job.startProfile
        var first: String?
        func detect(_ line: Data) {
            switch SessionProfile.detect(line: line, candidates: profiles) {
            case .named(let directory):
                result.sawShapeLine = true
                result.namedProfiles.insert(directory)
                current = directory
                if first == nil { first = directory }
            case .none:
                result.sawShapeLine = true
                result.sawNoneShapeLine = true
            case .ambiguous:
                result.sawShapeLine = true
                result.sawAmbiguousShapeLine = true
            case .notShape:
                break
            }
        }
        let consumed = data.withUnsafeBytes { buffer in
            SessionLineReader.forEachLine(in: buffer) { line in
                result.lines += 1
                switch SessionLineClassifier.classify(line) {
                case .assistant:
                    let copy = Data(line)
                    if let record = parser.parse(data: copy) {
                        result.parsed.append((record, copy, current))
                    }
                case .shape:
                    if !profiles.isEmpty { detect(Data(line)) }
                case .undecided:
                    // A usage record line is never a shape line, so only a
                    // line without a record is searched for one.
                    let copy = Data(line)
                    if let record = parser.parse(data: copy) {
                        result.parsed.append((record, copy, current))
                    } else if !profiles.isEmpty {
                        detect(copy)
                    }
                case .other:
                    break
                }
            }
        }
        result.consumed = consumed
        if job.startProfile == nil, let first {
            result.parsed = result.parsed.map { ($0.record, $0.rawLine, $0.profile ?? first) }
            result.namedLate = !job.fresh
        }
        // The effective profile of a record: the own-line profile in
        // effect, else the parent's profile for a file below a `subagents`
        // folder (spec 048 FR-002). The backfill above has already let an
        // own directory win retroactively, so the inherited value only
        // fills records with no own one; `namedLate` keeps its own-line
        // meaning and never fires for a file that only inherits.
        if let inherited = job.inheritedProfile {
            result.parsed = result.parsed.map { ($0.record, $0.rawLine, $0.profile ?? inherited) }
        }
        result.profile = current
        return result
    }

    /// The bytes from `offset` to the end of the file, read once. A file
    /// that cannot be opened or seeked, or has nothing unread, yields no
    /// bytes (spec 039 research R3).
    static func readUnreadBytes(path: String, from offset: Int) -> Data {
        guard let handle = FileHandle(forReadingAtPath: path) else { return Data() }
        defer { try? handle.close() }
        do {
            try handle.seek(toOffset: UInt64(offset))
        } catch {
            return Data()
        }
        return (try? handle.readToEnd()) ?? Data()
    }
}
