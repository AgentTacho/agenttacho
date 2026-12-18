---

description: "Task list for subagent profile inheritance"

---

# Tasks: Subagent Profile Inheritance

**Input**: Design documents from `specs/048-subagent-profile-inheritance/`

**Prerequisites**: plan.md (Design), spec.md, research.md, data-model.md, contracts/diagnostic-log.md, quickstart.md

**Tests**: Included. Constitution II requires tests first for logic in UsageCore (Swift Testing, run with `make test`).

**Organization**: Tasks are grouped by user story so each story can be implemented and tested on its own. The branch is fast-forwarded to `main` at `1191c5c2` (PR #17 and #18 merged); all line references below are against that state.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: Can run in parallel (different files, no dependencies)
- **[Story]**: Which user story this task belongs to (US1 to US3)

## Conventions for every task

- Types, fields and file locations follow plan.md "Design" and data-model.md; exact log line text follows contracts/diagnostic-log.md.
- New and changed doc comments cite the requirements they implement, for example `spec 048 FR-002` (constitution II).
- Test first, in the same task: write the test, then the smallest implementation that compiles, then make it pass, before running `make test`.
- Build and test only through the Makefile (`make test`, `make test-release`); never `swift build` (constitution IV).
- No em dash or en dash characters anywhere.
- Fixtures use invented paths and model names only: `~/agent-profiles/work/claude`, `~/agent-profiles/lab/claude`, `proj-alpha`, session ids like `11111111-1111-1111-1111-111111111111`, test homes in a temp directory.
- Fixture shape lines look like Claude Code's, as the existing `LogIndexTests` builders write them: `{"type":"api-request-shape","sessionId":"...","shape":{"system":[{"type":"text","text":"... You have a persistent file-based memory at `<dir>/projects/-Users-tester-proj/memory/` ..."}]}}`. Subagent fixture files live at `<dir>/projects/<project>/<session-id>/subagents/agent-<id>.jsonl` with the parent at `<dir>/projects/<project>/<session-id>.jsonl`.
- A shape line is recognized and searched with byte searches only, never JSON-decoded, and nothing of it but the matched canonical directory is stored (spec 037 FR-004, spec 048 FR-005).
- The attributor (`Attribution`, `SessionKind`, `MatchRule`) is not modified by any task (spec 048 FR-006).

---

## Phase 1: Setup

**Purpose**: Confirm a green baseline.

- [X] T001 Run `make test` and `make test-release` on the unchanged branch and note the passing counts in the task log, so later failures are attributable.

---

## Phase 2: Foundational (Blocking Prerequisites)

**Purpose**: The parent rule every story builds on. The app compiles at the end of this phase.

- [X] T002 [P] Write tests for `parentSessionPath` in `Tests/UsageCoreTests/SessionProfileTests.swift` and add `SessionProfile.parentSessionPath(of:) -> String?` in `Sources/UsageCore/Logs/SessionProfile.swift` per data-model.md's table: nil for a path without a `/subagents/` segment; for `<dir>/<uuid>/subagents/...` (any depth, outermost segment wins) the parent `<dir>/<uuid>.jsonl`; a pure string rule with no filesystem access and no content read (spec 048 FR-001).

**Checkpoint**: `make test` passes with the new derivation tests; no behavior changed yet.

---

## Phase 3: User Story 1 - Subagent usage counts for the profile that ran it (Priority: P1) MVP

**Goal**: A subagent file whose own shape lines name no configured directory attributes through the profile step with its parent's profile.

**Independent Test**: quickstart.md's fixture: parent naming the work directory plus a subagent file with `req_vrtx_` records and no memory path; both files' records count for the work account, the vertex-kind account on another directory counts none, Unassigned is empty.

- [X] T003 [US1] Write tests in `Tests/UsageCoreTests/LogIndexTests.swift` (extending the existing profile fixtures per the conventions above) and implement in `Sources/UsageCore/Logs/LogIndex.swift`:
  - `FileIndexEntry.inheritedProfile: String?` with the data-model.md invariant "profile != nil implies inheritedProfile == nil", stored at merge time with what the file's records were attributed with;
  - `ReadJob.inheritedProfile: String?`, set in phase 1 from `entries[SessionProfile.parentSessionPath(of: file.canonicalPath)]?.profile` (nil for every non-subagent file), per data-model.md `ReadJob.inheritedProfile`;
  - the effective profile of a record in `LogIndex.read`: the own-line profile in effect, else `job.inheritedProfile`, per data-model.md "Effective profile of a record"; the own value wins retroactively (records collected before a first own `.named` detection take that directory, replacing the inherited value they carried; `namedLate` keeps its own-line meaning and never fires for a file that only inherits);
  - scenarios: parent names the work directory, subagent carries `req_vrtx_` records and names none, a vertex-kind account sits on another directory and one on `~/.claude`: all records count for the work account (spec 048 US1 scenarios 1 and 2); a subagent whose own lines name the lab directory keeps it over the parent's work directory (US1 scenario 3); both no-profile forms inherit: a subagent whose shape lines name no configured directory, and one with no shape lines at all (spec 048 FR-002); a subagent whose single shape line names two configured directories still inherits, because an ambiguous line is skipped as if it were not a shape line (spec 048 Edge Cases).
  - `AttributionTests` and every existing `LogIndexTests` expectation stay unchanged (spec 048 FR-006, SC-003).

**Checkpoint**: US1 is fully functional: `make test` passes, the mis-attribution of the diagnosed kind is gone for already-indexed parents.

---

## Phase 4: User Story 2 - A late parent still corrects its subagents in the same refresh (Priority: P2)

**Goal**: The stored inherited profile matches the parent's profile at every refresh's end, whatever order the files were read in.

**Independent Test**: quickstart.md's ordering fixtures: a subagent read before its parent, and a parent whose first shape line arrives in an append, both attribute correctly at that refresh's end.

- [X] T004 [US2] Write tests in `Tests/UsageCoreTests/LogIndexTests.swift` (following the existing `namedLate` test patterns for order control) and implement the reconcile pass in `Sources/UsageCore/Logs/LogIndex.swift` per data-model.md "Reconcile pass": after `update`'s late pass, at most three rounds, each comparing every entry with `profile == nil` and a derived parent against `entries[parent]?.profile` (nil when the parent entry is absent), evicting and re-reading from offset 0 the entries whose stored `inheritedProfile` differs, with `ReadJob.inheritedProfile` set to the desired value; a round that changed nothing ends the loop. Scenarios (spec 048 US2): subagent read before its parent in the same refresh (scenario 1); parent names its first configured directory only in appended lines (scenario 2); a configured-directory change moves the parent's profile, subagent re-read in the next refresh (scenario 3); a subagent file that named a directory itself is never re-read over a parent difference, asserted through a read counter (spec 048 FR-003 last sentence); a second refresh with an unchanged parent and an unchanged subagent reads the subagent file zero times, asserted through the same counter (Performance Goals, SC-002).

**Checkpoint**: US1 and US2 both hold; no stale attribution survives a refresh.

---

## Phase 5: User Story 3 - Without a parent, nothing changes (Priority: P3)

**Goal**: The fallbacks keep today's rule-step behavior.

**Independent Test**: quickstart.md's orphan fixtures: rule-step attribution, no error, Unassigned unchanged.

- [X] T005 [US3] Write tests in `Tests/UsageCoreTests/LogIndexTests.swift` asserting today's behavior with the pieces from T002 and T003 in place: a `subagents` folder whose parent file does not exist (spec 048 US3 scenario 1), and a parent whose shape lines name no configured directory (US3 scenario 2); in both, the subagent's `req_vrtx_` records count for the vertex-kind account and records no rule matches stay Unassigned; `entries[parent]` absence, not presence, drives the outcome. No implementation task: the foundational pieces already provide it.

**Checkpoint**: All three stories hold; the feature is behaviorally complete.

---

## Phase 6: Polish & Cross-Cutting Concerns

**Purpose**: Diagnostics, docs and final validation.

- [X] T006 [P] Write tests in `Tests/UsageCoreTests/LogIndexTests.swift` for the three disjoint buckets (a refresh reading a named, an inherited and a none file counts one each, SC-004) and implement in `Sources/UsageCore/Logs/LogIndex.swift` `LogIndexStats.filesWithInheritedProfile` counted per refresh over the files read, and in `Sources/UsageCore/Logs/SessionLogSource.swift` the stats line `profile named %ld, inherited %ld, none %ld` exactly as contracts/diagnostic-log.md specifies (spec 048 FR-004); update the four existing `statsLine` expectations in `LogIndexTests.swift` (lines around 894, 908, 1841 and 1999 at the branch base) for the inserted segment.
- [X] T007 [P] Add one clause to `README.md`'s Claude Code paragraph after the profile sentence (subagent session files under `<session-id>/subagents/` take the profile of their parent session file when their own lines name none) and one sentence plus the new log count to the profile paragraph in `docs/configuration.md`, per plan.md "Docs".
- [X] T008 [P] Extend the doc comment of `claudeCodeOtherProvider` in `Sources/UsageCore/Config/SessionKind.swift` to name the corrected premise beside research R9: a company gateway can forward Vertex request ids, so the profile step is what separates such a session's records (spec 048 Background; no behavior change, spec 048 FR-006).
- [X] T009 Run the automated part of `quickstart.md`: `make test`, `make test-release`, and a final search for em and en dash characters (U+2014 and U+2013) over the changed files, pattern built from the code points so this file stays free of them; fix anything the run surfaces and note the counts in the task log. The manual walkthrough (fixture home with two profiles) is the maintainer's call to run.

---

## Dependencies & Execution Order

### Phase Dependencies

- **Phase 1**: none.
- **Phase 2**: after Phase 1; T002 blocks every story.
- **Phases 3 to 5**: US1 needs T002; US2 and US3 need T003 (they test the state and the reconcile pass it feeds).
- **Phase 6**: T006 needs T003; T007 and T008 need T003 (they describe final behavior); T009 last.

### User Story Dependencies

- **US1 (P1)**: after T002. MVP.
- **US2 (P2)**: after US1's T003; independently testable.
- **US3 (P3)**: after US1's T003; tests only.

### Parallel Opportunities

- T002 is alone in Phase 2; T006, T007 and T008 touch different files and can run together once T003 is in.

## Parallel Example: Phase 6

```bash
Task: "T006 stats buckets and line in LogIndex.swift, SessionLogSource.swift, LogIndexTests.swift"
Task: "T007 docs clause in README.md and docs/configuration.md"
Task: "T008 comment correction in SessionKind.swift"
```

## Implementation Strategy

### MVP First (User Story 1 only)

1. T001 baseline, T002 parent rule, T003 inheritance.
2. Stop and validate: quickstart.md's US1 fixture attributes parent and subagent to the work account.

### Incremental Delivery

3. T004 reconcile (US2), validate with the ordering fixtures.
4. T005 fallback tests (US3).
5. Phase 6 polish, T009 final validation.

The full pipeline (review gates, PR) continues with `/speckit-implement`, `/speckit-spex-gates-review-code` and `/speckit-spex-submit`.

## Notes

- The branch base was fast-forwarded from `57736c7c` to `1191c5c2` on 2026-12-17 after PR #17 and #18 landed on `main`; the stats line and attribution flow are unchanged by them, and the log line level plumbing (PR #18) already wraps `statsLine` output, so no task touches it.
