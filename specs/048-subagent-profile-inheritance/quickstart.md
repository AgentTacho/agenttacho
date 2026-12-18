# Quickstart: validating spec 048

## Automated

```bash
make test           # UsageCoreTests and DemoModeTests
make test-release   # shell tests
```

Key suites (new or extended):

- `SessionProfileTests`: `parentSessionPath` for a main session file, a flat subagent file, a hypothetically nested one, a `subagents` folder without a session folder, and paths containing `/subagents/` in no segment position (FR-001).
- `LogIndexTests` (fixtures per the existing shape-line builders):
  - a parent naming the work directory plus a subagent file with `req_vrtx_` records and no memory path: both files' records count for the work account, Unassigned empty, the vertex-kind account on another directory counts none (US1 scenarios 1 and 2);
  - a subagent file whose own lines name the lab directory: own wins, and it is not re-read when the parent's profile later changes (US1 scenario 3, FR-003 last sentence, read-count assertion);
  - a subagent file read before its parent in the same refresh: attributed with the parent's profile at refresh end (US2 scenario 1);
  - a parent whose first shape line arrives in an append: subagent records re-attributed in that same refresh (US2 scenario 2);
  - a configuration change moving the parent's profile: subagent re-read with the new profile in the next refresh (US2 scenario 3);
  - a `subagents` folder without a parent file, and a parent naming nothing: rule-step behavior as before (US3);
  - `statsLine`: `profile named %ld, inherited %ld, none %ld` with the three buckets disjoint (SC-004, contracts/diagnostic-log.md).
- `AttributionTests`: all existing expectations unchanged (FR-006 regression net).

## Manual (walkthrough)

1. Build a test home with two profile folders (`~/agent-profiles/work/claude`, `~/agent-profiles/lab/claude`) whose `projects` link to one shared folder; put a parent session file naming the work directory in the shared tree, and a subagent file beside it (`<session-id>/subagents/agent-1.jsonl`) holding `req_vrtx_` records with no memory path in its shape lines.
2. Configure the work account (Claude Code, Other provider kind) on the work directory and a Vertex-kind account on `~/.claude`; refresh.
3. Expect the work account to show the parent's and the subagent's usage, the Vertex account none of it, Unassigned empty, and the log line to read `profile named 1, inherited 1, none 0`.
4. Delete the parent file and refresh: the subagent's records follow the rule step (the Vertex account collects them, per the kinds) and the log line reads `profile named 0, inherited 0, none 1`.
