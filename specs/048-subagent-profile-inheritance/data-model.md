# Data Model: Subagent Profile Inheritance

All changes amend existing entities of spec 037's data model; no configuration key changes.

## SessionProfile.parentSessionPath(of:) (new, UsageCore/Logs/SessionProfile.swift)

| Input (canonical path) | Parent returned |
|---|---|
| `<dir>/<uuid>.jsonl` | nil (not below a `subagents` folder) |
| `<dir>/<uuid>/subagents/agent-<id>.jsonl` | `<dir>/<uuid>.jsonl` |
| `<dir>/<uuid>/subagents/agent-<id>/subagents/agent-<id2>.jsonl` (hypothetical nesting) | `<dir>/<uuid>.jsonl` (outermost segment wins) |
| `<root>/projects/<project>/subagents/agent-<id>.jsonl` (no session folder) | `<root>/projects/<project>.jsonl`, which never exists: no parent in the index |

Pure string rule: everything before the first `/subagents/` is the session folder path, the parent appends `.jsonl`. No filesystem access, no content read (spec 048 FR-001).

## FileIndexEntry (amended, UsageCore/Logs/LogIndex.swift)

| Field | Meaning | Change |
|---|---|---|
| `profile: String?` | The directory the file's own shape lines named, in effect at the end of the last read | Unchanged (spec 037 FR-001) |
| `inheritedProfile: String?` | The parent's profile the file's records were attributed with | New; nil when the file is not below a `subagents` folder, named a configured directory itself, or has no parent profile (spec 048 FR-003, Key Entities) |
| `namedProfiles`, `sawShapeLine`, `sawNoneShapeLine`, `sawAmbiguousShapeLine`, `reattribute` | Own-line and rule state | Unchanged |

Invariant: `profile != nil` implies `inheritedProfile == nil` (own lines win). Both nil means the rule step decided.

## ReadJob (amended)

| Field | Meaning |
|---|---|
| `inheritedProfile: String?` | The parent's profile at job-build time, from `entries[parentSessionPath(of: file)]?.profile`; nil for every non-subagent file |

## Effective profile of a record

```text
own-line profile in effect at the record (spec 037 FR-001)
    ?? ReadJob.inheritedProfile (spec 048 FR-002)
    -> attributor's profileDirectory argument, unchanged interface
```

Own wins retroactively: when a first own directory appears in a read whose earlier records carried the inherited value, those records take the own directory and the file is re-read from offset 0 when that first appearance came after a previous read (`namedLate` keeps its own-line meaning).

## Reconcile pass (state transition)

```text
after update's late pass, up to 3 rounds:
  for E in entries where E.profile == nil and parent(E) exists:
      desired = entries[parent(E)]?.profile     // nil when the parent entry is absent
      if desired != E.inheritedProfile:
          evict E, re-read from 0 with inheritedProfile = desired
  stop when a round changed nothing
```

Files with `profile != nil` never enter the comparison (spec 048 FR-003). A rule-change fingerprint reset clears all entries, so the first refresh afterwards rebuilds parent and subagent state alike.

## LogIndexStats (amended)

| Counter | Counts files read in the refresh whose effective profile |
|---|---|
| `filesWithProfile` | came from their own lines (unchanged) |
| `filesWithInheritedProfile` | came from the parent (new, spec 048 FR-004) |
| `filesWithoutProfile` | came from neither |

The three buckets are disjoint; their sum is the files read. `SessionLogSource.statsLine` prints them as `profile named %ld, inherited %ld, none %ld`.
