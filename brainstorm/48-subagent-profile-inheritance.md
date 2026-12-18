# Brainstorm: Subagent profile inheritance in AgentTacho

**Date:** 2026-12-17
**Status:** active

## Problem framing

Claude Code subagent files (`<session-id>/subagents/agent-*.jsonl`) carry their own
`api-request-shape` lines, but subagent system prompts have no auto-memory section, so
those lines never name a configuration directory. Their records therefore reach the
attribution rule step with no profile, where the Vertex kind matches every record whose
request id starts with `req_vrtx_`, regardless of which profile ran the session. The
EnMaaS gateway forwards Vertex request ids, so about 73 percent of the Red Hat work
usage was collected by "Claude Code via Vertex", an account whose Claude Code directory
(`~/.local/share/aprofile/profiles/claude/work-vertex`) does not even exist.

A config workaround is already in place (`acc-vertex-claude` removed,
`acc-enmaas-claude` switched to session kind Vertex with a model-startsWith-claude
condition). It fixes the symptom but breaks the kind's meaning, and a `req_vrtx_`
record whose model does not start with `claude` still falls through and stays
Unassigned. The durable fix is profile inheritance from the parent session file.

The diagnosis came from the aprofile session (Corgi pane 733) and was verified against
the AgentTacho sources and the session history on 2026-12-17.

## Findings

### The fall-through, verified in code

- `SessionKind.claudeCodeVertex` matches `requestId.hasPrefix("req_vrtx_")`
  (`Sources/UsageCore/Config/SessionKind.swift:92`). It is a kind check that never
  looks at the file's directory.
- `claudeCodeOtherProvider` requires `!requestId.hasPrefix("req_")`
  (`SessionKind.swift:97`), so `req_vrtx_` records never reach the EnMaaS account's
  kind. The subscription's `directRequestId` rule rejects ids with an infix
  (`Sources/UsageCore/Logs/Attribution.swift:13`). One kind-matching candidate wins
  immediately; the directory tie-breaker runs only between subscriptions
  (`Attribution.swift:296`).
- The profile step needs a named directory from the file's own shape lines:
  `LogDirectoryScanner` enumerates `<dir>/projects/**/*.jsonl` recursively and
  `LogIndex.read` runs `SessionProfile.detect` per file, so each subagent file stands
  alone with `profileDirectory` nil.

### The data

- All four aprofile profiles (private, work, enmaas-glm, muse) symlink `projects` to
  `~/.claude/projects`, so a session file's location never identifies its profile.
- Example: parent `4c63284a-9b5a-4e05-aed6-f3f3220826cc.jsonl` (OpenShell
  gateway-outbound-tether worktree) holds 1,128 `req_vrtx_` records; its 4 shape lines
  all name `profiles/claude/work/projects/`. Its 32 subagent files hold 3,897
  `req_vrtx_` records, and none of their 39 shape lines names a directory. The
  `work/projects/` paths in those files sit in ordinary tool-result lines, which
  detection rightly ignores.
- The whole history holds 92 `subagents` folders, all flat: no subagent file has its
  own `subagents` folder. The parent is always the sibling `<uuid>.jsonl`.
- The scanner dedups shared-history files to one canonical entry (first configured
  root wins `configDirectory`), so canonical paths are stable across profiles and a
  path-derived parent lookup is sound.

### Spec conflicts

- Spec 037 FR-001 defines the profile per session file from its own shape lines, and
  acceptance scenario 6 says a subagent file is matched by the profile its own shape
  lines name. The revision must amend both.
- Spec 038's research R9 assumes company gateway records carry no Anthropic request
  id. The EnMaaS gateway forwards Vertex ids, which is exactly what starved the Other
  provider kind. The premise needs correcting in the same revision.

## Approaches to consider

### A. Parent profile inheritance (chosen)

A subagent file whose own shape lines name no configured directory takes the profile
of its parent session file.

- Pros: targeted at the actual failure; keeps the profile step the single place that
  decides which profile ran a session; restores the kind semantics (Vertex means
  billed through Vertex, Other provider means a gateway without Anthropic ids).
- Cons: introduces the first cross-file dependency in the profile step, so re-read and
  re-attribution rules grow a parent-child edge.

### B. Directory-aware rule step for token-based accounts

Extend the rule step's directory tie-breaker to token-based accounts.

- Rejected: every profile shares one history folder, so the scan directory a file was
  reached through is arbitrary among profiles. Spec 037 exists precisely because the
  directory cannot disambiguate.

### C. Kind semantics change

Redefine the Vertex or Other provider kinds to catch gateway-forwarded Vertex records.

- Rejected: the request id prefix cannot tell an EnMaaS-forwarded Vertex record from a
  real Vertex record. Only the profile step can.

## Current direction (agreed with the maintainer)

Approach A, with these decisions:

- Own lines first. A subagent file whose own shape lines name a directory keeps it;
  only a file with no named profile inherits. This stays forward-compatible with a
  future Claude Code that puts memory paths into subagent prompts.
- The parent is derived from the path: any file under `<uuid>/subagents/` maps to the
  sibling `<uuid>.jsonl`. The flat-corpus observation makes this a one-level lookup
  today, and the folder rule covers future nesting without extra machinery.
- The inherited value is the parent's profile in effect at the end of its last read,
  the same value the parent's own appended records take.
- A subagent entry stores the parent profile it was attributed with. Any later change
  to the parent's profile (the parent is read after its subagents in the same
  refresh, the parent names its first profile late, configured directories change, a
  wildcard match appears or disappears) invalidates the subagent entries and re-reads
  them within the same refresh, extending the existing `namedLate` mechanism across
  files.
- A missing parent file, or a parent with no profile, leaves today's behavior: the
  rule step decides.
- After the fix lands, `acc-enmaas-claude` can return to session kind Other provider
  in the config; that switch is the maintainer's, not the spec's.

## Spec impact and next steps

- A new spec (next free number) that amends spec 037 (FR-001, acceptance scenario 6)
  and corrects spec 038 research R9's premise. It should state the inheritance rule,
  the re-read and re-attribution rules, and the log-line semantics (whether subagent
  files with an inherited profile count as files with a profile).
- Tests: a parent fixture naming the work directory plus a subagent fixture with
  `req_vrtx_` records and no memory path; expected attribution is the account owning
  the work directory, not the vertex-kind account. Re-attribution tests for a parent
  read after its subagents, a parent naming its profile late, and a config edit
  changing the parent's profile. Homes: `Tests/UsageCoreTests/LogIndexTests.swift`,
  `SessionProfileTests.swift`, `AttributionTests.swift`.
- Build and test through the Makefile (`make test`), per the constitution.

## Open questions for the spec

- Does a shape line that names two configured directories (ambiguous) in a subagent
  file count as naming none, so the file still inherits?
- When the parent's own entry was pruned because the parent file predates the window
  start, do active subagent files still inherit, or do they fall to the rule step?
- Do the per-refresh log lines and profile counts (`filesWithProfile`) count subagent
  files with an inherited profile as files with a profile?
- Does the attribution fingerprint need a new component so a parent-profile change
  re-attributes subagent records even when the subagent file itself is unchanged?
