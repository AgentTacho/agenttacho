import Foundation

/// One assistant record as read from a session log, before attribution and pricing.
public struct RawUsageRecord: Equatable, Sendable {
    public var messageId: String
    public var timestamp: Date
    public var model: String
    public var requestId: String
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheWrite5mTokens: Int
    public var cacheWrite1hTokens: Int
    public var cacheReadTokens: Int
    /// The session's working directory; nil when the line has none.
    public var cwd: String?
    /// The harness that wrote the record (spec 006 FR-007).
    public var harness: Harness
    /// What the record reveals about who bills it: the OpenCode `providerID`,
    /// or the Codex auth mode `"chatgpt"` / `"apikey"`. Nil for Claude Code,
    /// whose hint is the request id (spec 006 FR-007, FR-012).
    public var providerHint: String?
    /// Reasoning tokens, informational only: already included in
    /// `outputTokens` and never priced on top (spec 006 FR-008, FR-020).
    public var reasoningTokens: Int
    /// The harness session the record belongs to, when known.
    public var sessionId: String?

    public init(messageId: String, timestamp: Date, model: String, requestId: String, inputTokens: Int, outputTokens: Int, cacheWrite5mTokens: Int, cacheWrite1hTokens: Int, cacheReadTokens: Int, cwd: String? = nil,
                harness: Harness = .claudeCode, providerHint: String? = nil, reasoningTokens: Int = 0, sessionId: String? = nil) {
        self.messageId = messageId
        self.timestamp = timestamp
        self.model = model
        self.requestId = requestId
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheWrite5mTokens = cacheWrite5mTokens
        self.cacheWrite1hTokens = cacheWrite1hTokens
        self.cacheReadTokens = cacheReadTokens
        self.cwd = cwd
        self.harness = harness
        self.providerHint = providerHint
        self.reasoningTokens = reasoningTokens
        self.sessionId = sessionId
    }
}

/// The session a Claude Code record belongs to (spec 045 FR-005,
/// clarification Q1): its session id, or the session file's canonical path
/// when the record has none. The two are kept apart so a file path is never
/// logged as a session id (FR-013; review finding of 2026-11-13).
public enum SessionKey: Hashable, Sendable, Comparable, ExpressibleByStringLiteral {
    case id(String)
    case file(String)

    public init(stringLiteral value: String) { self = .id(value) }

    /// The text that identifies the session in a diagnostic line: the id,
    /// never the session file's path (FR-013).
    public var loggable: String {
        switch self {
        case .id(let id): "session \(id)"
        case .file: "a session without id"
        }
    }
}

/// Where a usage record comes from (spec 045 FR-010).
public enum RecordOrigin: Sendable, Equatable {
    /// A record of a session file.
    case session
    /// A classifier row of Claude Code's Auto-mode decision log.
    case classifier
}

/// One priced unit of consumption attributed to an account (data-model.md).
public struct UsageRecord: Equatable, Sendable {
    public var messageId: String
    public var timestamp: Date
    public var model: String
    public var canonicalModel: String
    public var requestId: String
    /// nil means Unassigned (FR-009).
    public var accountId: String?
    public var inputTokens: Int
    public var outputTokens: Int
    public var cacheWrite5mTokens: Int
    public var cacheWrite1hTokens: Int
    public var cacheReadTokens: Int
    /// nil when unpriced (FR-016).
    public var costUSD: Decimal?
    /// nil when the log line has no working directory ("Unknown").
    public var project: Project?
    /// The harness that wrote the record (spec 006 FR-007, FR-021).
    public var harness: Harness
    /// Informational; already included in `outputTokens` (spec 006 FR-008).
    public var reasoningTokens: Int
    /// The Claude Code session id, or the session file's canonical path when
    /// the record has none; nil for other harnesses and classifier records
    /// (spec 045 FR-005, clarification Q1).
    public var sessionKey: SessionKey?
    /// The record's raw working directory, nil when its line has none (spec
    /// 045 FR-001, FR-005).
    public var cwd: String?
    /// Where the record comes from: a session file or a classifier row of a
    /// decision log. Not read by totals, pricing, limits, groups or UI (spec
    /// 045 FR-010).
    public var origin: RecordOrigin
    /// The machine and sandbox part of the folder the record was read from,
    /// when a wildcard entry matched that folder (`hostA/main` for
    /// `~/agent-sessions/harvest/*/*/agents/claude`); nil for main and
    /// literal directories. Shown only in the diagnostic log (spec 051
    /// FR-009, FR-010).
    public var originLabel: String?

    public init(messageId: String, timestamp: Date, model: String, canonicalModel: String, requestId: String, accountId: String?, inputTokens: Int, outputTokens: Int, cacheWrite5mTokens: Int, cacheWrite1hTokens: Int, cacheReadTokens: Int, costUSD: Decimal?, project: Project? = nil,
                harness: Harness = .claudeCode, reasoningTokens: Int = 0, sessionKey: SessionKey? = nil, cwd: String? = nil,
                origin: RecordOrigin = .session, originLabel: String? = nil) {
        self.messageId = messageId
        self.timestamp = timestamp
        self.model = model
        self.canonicalModel = canonicalModel
        self.requestId = requestId
        self.accountId = accountId
        self.inputTokens = inputTokens
        self.outputTokens = outputTokens
        self.cacheWrite5mTokens = cacheWrite5mTokens
        self.cacheWrite1hTokens = cacheWrite1hTokens
        self.cacheReadTokens = cacheReadTokens
        self.costUSD = costUSD
        self.project = project
        self.harness = harness
        self.reasoningTokens = reasoningTokens
        self.sessionKey = sessionKey
        self.cwd = cwd
        self.origin = origin
        self.originLabel = originLabel
    }

    /// Copies the raw record's working directory (spec 045 data-model
    /// "UsageRecord (changed)").
    public init(raw: RawUsageRecord, canonicalModel: String, accountId: String?, costUSD: Decimal?, project: Project? = nil,
                sessionKey: SessionKey? = nil) {
        self.init(messageId: raw.messageId, timestamp: raw.timestamp, model: raw.model, canonicalModel: canonicalModel,
                  requestId: raw.requestId, accountId: accountId,
                  inputTokens: raw.inputTokens, outputTokens: raw.outputTokens,
                  cacheWrite5mTokens: raw.cacheWrite5mTokens, cacheWrite1hTokens: raw.cacheWrite1hTokens,
                  cacheReadTokens: raw.cacheReadTokens, costUSD: costUSD, project: project,
                  harness: raw.harness, reasoningTokens: raw.reasoningTokens, sessionKey: sessionKey, cwd: raw.cwd)
    }

    public var cacheWriteTokens: Int { cacheWrite5mTokens + cacheWrite1hTokens }
    public var totalTokens: Int { inputTokens + outputTokens + cacheWriteTokens + cacheReadTokens }
    public var isPriced: Bool { costUSD != nil }
}
