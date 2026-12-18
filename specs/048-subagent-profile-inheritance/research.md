# Research: Subagent Profile Inheritance

## R1: How a subagent file's parent is identified

- **Decision**: Derive the parent from the canonical path: everything before the first `/subagents/` segment is `<dir>/<session-id>`, the parent is `<dir>/<session-id>.jsonl`. A pure string rule, no filesystem access, no content read (spec 048 FR-001).
- **Rationale**: The index keys entries by canonical path and the scanner dedups files reached through several configured directories (`LogDirectoryScanner`, `seen.insert`), so one spelling per file exists. The maintainer's whole history holds 92 `subagents` folders, all directly under a session folder, none nested; the first-segment rule covers hypothetical nesting by mapping any depth to the session's own parent file. A missing parent (partial copy, deleted file, a `subagents` folder directly under a project folder) simply yields a path absent from the index, which is the spec's rule-step fallback. The `.meta.json` files beside the agent files are outside the scanner's `.jsonl` filter.
- **Alternatives considered**: parsing the subagent file's content for a parent session id (reads content, and the agent files carry their own subagent session ids, not the parent's); reading `agent-*.meta.json` (a new undocumented format to parse, against FR-001's "paths only"); linking parent and subagent at scan time in `LogDirectoryScanner` (couples discovery with attribution state the scanner does not have).

## R2: Where the inherited profile enters attribution

- **Decision**: The log index passes the effective profile (own line in effect, else inherited) through the existing per-record `profileDirectory` argument of `Attributor.accountId(for:...)`. The attributor, session kinds, match rules and tie-breakers are untouched (spec 048 FR-006).
- **Rationale**: Spec 048 FR-002 says an inherited profile enters attribution exactly as a named one, and the profile step already implements every rule that needs (main claim, additional claim, several claimants restricting the rule step). Injecting the value where the index already computes the per-record profile keeps the change in one file (`LogIndex.swift`) and leaves the attributor's fingerprint, conditions and time-out accounting unchanged.
- **Alternatives considered**: teaching the attributor about parent files (couples the two steps, changes the fingerprint, re-attributes on every rule change for a property the index can provide); attributing subagent records with the parent's account id directly, bypassing the profile step (breaks the several-claimants rule of spec 037 FR-003 step 1).

## R3: Same-refresh re-attribution when the parent changes

- **Decision**: A reconcile pass after `LogIndex.update`'s late pass: up to three rounds, each comparing every profile-less subagent entry's stored inherited profile against its parent's current entry profile, evicting and re-reading the ones that differ, until a round changes nothing (spec 048 FR-003).
- **Rationale**: Session files are read in scan order, so a subagent file can be read before its parent, and a parent can name its first configured directory only in lines appended after the subagent's last read; the existing `namedLate` pass re-reads the parent, and the reconcile pass then follows. Configured-directory changes (spec 037 FR-001, spec 035 FR-012) re-read the parent through the existing candidate-key rules; the reconcile pass propagates the new profile to the subagents in the same refresh. The loop is bounded: a round only re-reads files whose parent changed in a previous round, so in practice it ends after the first round; three rounds bound even a parent that names late inside a late batch.
- **Alternatives considered**: next-refresh correctness only (fails SC-002: a user comparing the dropdown with the backend's report sees stale numbers); ordering jobs parents-first (helps the common case but covers neither late parents nor config changes, so a reconcile pass is still needed); re-attributing from cached raw lines (raw lines are deliberately not cached, spec 038 research R5).

## R4: Which value a subagent inherits

- **Decision**: The parent's profile in effect at the end of its last read, one value per session file (spec 048 FR-002).
- **Rationale**: One session runs under one configuration directory in practice (spec 048 Assumptions), and the end-of-read value is the one the parent's own appended records take, so parent and subagent files agree. The parent's rare mid-file profile changes (a line naming a second directory) affect only the parent's own earlier records, per spec 037 FR-001's latest-line rule; keeping one inherited value avoids replaying the parent's shape-line history against subagent record timestamps.
- **Alternatives considered**: per-record inheritance by timestamp against the parent's shape-line history (more state, more reads, for a case the spec calls out of scope).

## R5: The refresh log line's profile counts

- **Decision**: Three disjoint buckets: files whose own lines named a configured directory, files whose profile came from the parent, and files with neither; the line reads `profile named %ld, inherited %ld, none %ld` (spec 048 FR-004).
- **Rationale**: Spec 037 FR-012's two buckets exist so a Claude Code file-format change shows up. Counting inherited files under "named" would hide that subagent files never name a directory themselves; counting them under "none" would hide the inheritance. Three buckets keep the format-change detector (when shape lines stop naming directories anywhere, both parents and subagent files fall into "none") and make the inheritance observable in the diagnostic log.
- **Alternatives considered**: a separate log line for inheritance (one more line per refresh for a detail the existing line can carry).
