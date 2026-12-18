# Feature Specification: Subagent Profile Inheritance

**Feature Branch**: `048-subagent-profile-inheritance`

**Created**: 2026-12-17

**Status**: Draft

**Input**: Brainstorm `brainstorm/48-subagent-profile-inheritance.md`: "A subagent session file whose own `api-request-shape` lines name no configured directory takes the profile of its parent session file, so its records attribute like the parent's instead of falling through to the rule step. Amends spec 037 (FR-001, acceptance scenario 6) and corrects the gateway premise of spec 038 research R9."

## Background

Spec 037 determines the configuration directory a Claude Code session ran under from the `api-request-shape` lines of its session file: with auto-memory on, the request's system prompt names `<configuration directory>/projects/<project>/memory/`, and the file's records attribute through the profile step (spec 037 FR-003 step 1) to the account owning that directory, whatever their request ids.

Claude Code keeps subagent sessions in `<session-id>/subagents/agent-*.jsonl` beside the main session file `<session-id>.jsonl`. Subagent files carry their own shape lines, but a subagent's system prompt has no auto-memory section, so its lines never name a configuration directory. Verified on 2026-12-17 over the maintainer's history: 92 `subagents` folders, all flat; the example worktree session `4c63284a` holds 1,128 `req_vrtx_` records in the parent (whose 4 shape lines all name the work directory) and 3,897 `req_vrtx_` records across its 32 subagent files, none of whose 39 shape lines names a directory. The `work/projects/` paths inside subagent files sit in ordinary tool-result lines, which detection rightly ignores.

Without a named directory, a subagent's records fall through to the rule step (spec 037 FR-003 step 2), where the Vertex kind matches every record whose request id starts with `req_vrtx_` (spec 038 FR-002), whatever profile ran the session. That collided with a wrong premise of spec 038's research R9, which assumed company gateway records carry no Anthropic request id: the EnMaaS gateway forwards Vertex request ids. The result was that about 73 percent of the Red Hat work usage was collected by "Claude Code via Vertex", an account whose Claude Code directory did not even exist. A configuration workaround (switching the EnMaaS account to the Vertex kind with a model condition) hides the symptom but leaves the kind's meaning broken and any `req_vrtx_` record whose model fails the condition Unassigned.

This spec amends spec 037: FR-001 gains a fallback for subagent files, FR-003 step 1 treats an inherited profile like a named one, FR-012's log line gains a count, and acceptance scenario 6 becomes "own lines first, parent as fallback". It changes no session kind, match rule or tie-breaker of spec 038; it records the corrected gateway fact as research.

**Research (2026-12-17, on the maintainer's machine).** All four aprofile profiles symlink their `projects` folder to one shared `~/.claude/projects`, so a session file's location never identifies its profile; only the shape lines of the main session file can. The scanner reads each configured directory's `projects` tree and dedups files by canonical path, so a subagent file and its parent have stable canonical paths across profiles. A subagent file always has exactly one parent candidate, the `<session-id>.jsonl` beside the session folder that holds the `subagents` folder; no deeper nesting exists today. Claude Code writes `<session-id>/subagents/agent-*.meta.json` files beside the agent files; they are not session logs and stay unread.

## Clarifications

### Session 2026-12-17 (brainstorm, agreed with the maintainer)

- Q: Does a subagent file whose own shape lines do name a directory keep it? → A: Yes. Own lines always win; only a file with no named profile inherits (FR-002). This stays forward-compatible with a future Claude Code that puts memory paths into subagent prompts.
- Q: Which value does a subagent inherit? → A: The parent's profile in effect at the end of its last read, the same value the parent's own appended records take (FR-002).
- Q: What happens when the parent file is missing or names no directory itself? → A: Today's behavior: the rule step decides (FR-004).
- Q: Do the session kinds change so a gateway's forwarded Vertex records count as "Other provider"? → A: No. The request id prefix cannot tell a gateway-forwarded Vertex record from a direct Vertex one; the profile step is the only sound separator. After this feature lands, the maintainer may switch the gateway account back to the "Other provider" kind in the configuration; that switch is a configuration edit, not part of this spec.
- Q: Does a shape line that names two configured directories inside a subagent file block inheritance? → A: No. A line that names several directories is skipped as if it were not a shape line (spec 037 FR-001), so the file still has no named profile and inherits (FR-002).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Subagent usage counts for the profile that ran it (Priority: P1)

A user runs Claude Code under their work profile, whose company gateway forwards Vertex request ids (`req_vrtx_`). The session spawns subagents. Before this feature, every subagent record fell through to the rule step and was collected by the account with the Vertex session kind, so the work account showed far less usage than the backend reported and a phantom Vertex account collected the rest. After this feature, the subagent records count for the account owning the work directory, exactly like the parent's own records.

**Why this priority**: It is the diagnosed defect; it restores correct per-account totals without any configuration workaround.

**Independent Test**: Build fixture session files in one shared `projects` tree: a parent file whose shape lines name the work directory and a subagent file with `req_vrtx_` records and no named directory; configure the work account and a Vertex-kind account on another directory; refresh; check that every record, the parent's and the subagent's, counts for the work account and Unassigned is empty.

**Acceptance Scenarios**:

1. **Given** a parent file whose shape lines name `~/agent-profiles/work/claude` and a subagent file with `req_vrtx_` records and no named directory, **When** AgentTacho refreshes, **Then** both files' records count for the account owning `~/agent-profiles/work/claude`, and the Vertex-kind account on another directory counts none of them.
2. **Given** the same files and a Vertex-kind account on `~/.claude`, **When** AgentTacho refreshes, **Then** the subagent records still count for the work account, because the inherited profile decides before any match rule (spec 037 FR-003 step 1).
3. **Given** a subagent file whose own shape lines name `~/agent-profiles/lab/claude` while the parent names `~/agent-profiles/work/claude`, **When** AgentTacho refreshes, **Then** the subagent's records count for the account owning the lab directory: own lines win over the parent (amended spec 037 scenario 6).

---

### User Story 2 - A late parent still corrects its subagents in the same refresh (Priority: P2)

Session files are read in scan order, so a subagent file may be read before its parent in the same refresh, and a parent may name its first configured directory only in lines appended after the subagent files were last read. A user watching the menu bar must never see subagent usage on the wrong account at the end of a refresh: whenever the parent's profile becomes known or changes, the subagent files that were attributed with a different inherited profile are read and attributed again within the same refresh.

**Why this priority**: Without it, the fix would be correct only on the second refresh, and a user comparing the dropdown with the backend's report would still see stale numbers half the time.

**Independent Test**: Build fixtures where the subagent file sorts before the parent and the parent's first shape line appears only after an append; refresh once; check the subagent's records carry the parent's profile in that same refresh's totals.

**Acceptance Scenarios**:

1. **Given** a subagent file read before its parent in the same refresh, **When** the refresh ends, **Then** the subagent's records count for the account the parent's profile names.
2. **Given** a parent that names its first configured directory only in lines appended after its subagent files were read, **When** the refresh that reads those lines ends, **Then** the subagent records read earlier in that refresh are attributed with that directory.
3. **Given** a change to the configured directories (a directory moved between accounts, a new additional directory, a wildcard match that appears or disappears) that changes the parent's profile, **When** the next refresh ends, **Then** the subagent's records are attributed with the parent's new profile, extending spec 037 FR-001's re-determination rule to inherited profiles.

---

### User Story 3 - Without a parent, nothing changes (Priority: P3)

A session folder may sit without its parent file (a partial copy, a deleted parent), and a parent may name no configured directory itself (auto-memory off, or a directory no account has). Such subagent files keep today's behavior: the rule step decides, and records a rule cannot separate stay Unassigned. Nothing crashes, and no record is assigned speculatively.

**Why this priority**: It bounds the feature. Inheritance is a fallback inside the profile step, never a new way to claim records.

**Independent Test**: Delete the parent fixture and refresh; check the subagent's records follow the rule step exactly as before this feature, and Unassigned holds what it held before.

**Acceptance Scenarios**:

1. **Given** a `subagents` folder without a parent file beside it, **When** AgentTacho refreshes, **Then** its records follow the rule step as today, with no error.
2. **Given** a parent whose shape lines name no configured directory, **When** AgentTacho refreshes, **Then** the subagent's records follow the rule step as today.

---

### Edge Cases

- A subagent shape line that names two configured directories is skipped, as spec 037 FR-001 says for every file; the file keeps no named profile and inherits.
- A parent file that predates the collection window and is therefore not read has no profile to inherit; its subagent files follow the rule step. In practice the parent of an active session is written as long as its subagents are.
- The same physical file can be reached through several configured directories that share one `projects` folder; the index keeps one entry per canonical path, so the parent lookup is stable whichever directory the scan reached first.
- Should a future Claude Code nest subagent files deeper, any file below `<session-id>/subagents/` maps to the same parent `<session-id>.jsonl`; no per-level lookup is needed.
- Should a future Claude Code stop naming directories in main session files too, the "named none" count of the refresh log line rises, as spec 037 FR-012 provides; inheritance then yields nothing and the rule step decides.

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: AgentTacho MUST derive the parent of a Claude Code session file from its canonical path: a file below a `subagents` folder belongs to the session file `<session-id>.jsonl` beside the outermost `<session-id>/subagents/` folder on its path, in the same directory. Files not below a `subagents` folder MUST have no parent. The derivation MUST use only the path, never the file's content.
- **FR-002**: A Claude Code session file below a `subagents` folder whose own shape lines name no configured directory MUST take the profile of its parent: the parent's profile in effect at the end of its last read, as spec 037 FR-001 defines it. A directory named by the file's own lines counts only when detection recognizes it because an account configured it (spec 037 FR-001); such a named directory always wins over the parent's, while a path in a shape line that no account configured leaves the file without a named profile, so it inherits. A parent that is missing, unread, or without a profile leaves the file without a profile. An inherited profile MUST enter attribution exactly as a named one (spec 037 FR-003 step 1): it claims the account whose main directory it is, else the account that lists it as an additional session directory, and several claimants at the deciding rank restrict the rule step to them.
- **FR-003**: AgentTacho MUST keep, for every session file below a `subagents` folder that names no configured directory itself, the inherited profile its records were attributed with. When a refresh leaves such a file's stored inherited profile different from its parent's profile in effect at the end of that refresh, the file MUST be read and its records attributed again within the same refresh. The same MUST hold when the parent's profile first appears in that refresh and when a change to the configured directories (spec 037 FR-001, spec 035 FR-012) changes the parent's profile from one refresh on. A file whose own lines named a configured directory keeps that profile and MUST NOT be re-read over a difference with its parent.
- **FR-004**: The refresh log line of the Claude Code source MUST count, beside the files that named a configured directory and those that named none (spec 037 FR-012), the files read in that refresh whose profile came from the parent, so the inheritance is observable in the diagnostic log.
- **FR-005**: AgentTacho MUST NOT read, keep, log or display anything new from the session files: the parent linkage comes from paths, the inherited value is a directory spec 037 FR-001 already detects, and spec 037 FR-004's privacy rule keeps applying to every shape line, in parents and subagent files alike.
- **FR-006**: Main session files, Codex records and OpenCode records MUST be attributed exactly as before: no file outside a `subagents` folder inherits a profile, and no session kind, match rule, condition or tie-breaker changes (spec 038 stays as it is).

### Key Entities

- **FileIndexEntry** (amended): a session file below a `subagents` folder carries the inherited profile its records were attributed with, beside the profile its own lines named. The stored inherited profile is what FR-003's comparison reads; it is nil for every file that is not below a `subagents` folder, that named a directory itself, or whose parent had no profile.
- **Parent session file**: the `<session-id>.jsonl` beside the session folder holding the `subagents` folder; derived per FR-001, never stored in the configuration.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Every usage record of a session, main file and subagent files alike, counts for the account owning the session's configuration directory, and no record of such a session counts for an account whose session kind alone matched its request id.
- **SC-002**: At the end of every refresh, a subagent file's records carry the profile its parent had at that refresh's end, whatever order the files were read in.
- **SC-003**: Files without a parent or without any named directory keep their exact pre-feature attribution; the suite's existing attribution expectations for them stay green unchanged.
- **SC-004**: The diagnostic log line names all three profile counts (named, inherited, none) for the files read in a refresh.

## Assumptions

- Claude Code keeps subagent files under `<session-id>/subagents/`. If the layout changes, inheritance stops matching and the rule step keeps deciding; nothing breaks (FR-006, edge cases).
- One session runs under one configuration directory, so the parent's end-of-read profile is the session's profile; per-record inheritance following the parent's shape-line history is not needed.
- Subagent system prompts keep having no auto-memory section for the Claude Code versions in use; the own-lines-first rule exists for the day that changes.
- No visible UI change: the feature changes attribution internals and one diagnostic log line only; demo scenarios and screenshots are unaffected.
