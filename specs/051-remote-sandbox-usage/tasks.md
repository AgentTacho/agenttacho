# Tasks: Usage from Remote Sandboxes in One View

**Input**: Design documents from `/specs/051-remote-sandbox-usage/`
**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/project-matching.md, quickstart.md

**Tests**: required (constitution II: test-first, logic in UsageCore). Each test task is written before its implementation and must fail first.

## Format: `[ID] [P?] [Story] Description`

- **[P]**: can run in parallel (different files, no dependency on an incomplete task)
- **[Story]**: US1, US2, US3 from spec.md

## Path Conventions

Swift package: `Sources/UsageCore/...`, `Tests/UsageCoreTests/...`. Build and test only with `make test` and `make test-release`.

---

## Phase 1: Setup

- [X] T001 Confirm the baseline is green with `make test` before any change, and note the test count in the commit message of T002

---

## Phase 2: Foundational (Project kind)

**Purpose**: the matcher (US1) and the foreign detection both need `Project.Kind`.

- [X] T002 Write failing tests for `Project.Kind` in `Tests/UsageCoreTests/ProjectResolverForeignTests.swift`: a working directory inside a repository resolves to kind `.repository` (git folder, worktree `.git` file, bare clone named `x.git`); an existing folder without repository to `.folder`; `Project(rootPath:)` defaults to `.folder`; two projects with the same `rootPath` and different kinds are equal and hash equally (data-model.md `Project.kind`)
- [X] T003 Add `Project.Kind` (`repository`, `folder`, `foreign`) and the `kind` field with `==`/`hash` on `rootPath` only, and set `.repository` wherever the resolver returns a git root, in `Sources/UsageCore/Logs/ProjectResolver.swift` (data-model.md `Project.kind`; spec 051 FR-005); make T002 pass

**Checkpoint**: `make test` green; no behavior change.

---

## Phase 3: User Story 1 - Harvested sandbox sessions join the local project (P1) 🎯 MVP

**Goal**: foreign working directories count for the local repository named by their deepest matching folder name.

**Independent Test**: spec US1 independent test, automated in `Tests/UsageCoreTests/RemoteSandboxUsageTests.swift`.

### Tests for User Story 1

- [X] T004 [P] [US1] Failing tests for foreign detection in `Tests/UsageCoreTests/ProjectResolverForeignTests.swift` with an injected temporary home: `/sandbox/agenttacho/src` is `.foreign` with no fallback note; a missing folder inside home keeps today's `.folder` result and note; `/Users/<home>x/...` (prefix without separator) is outside home; a deleted worktree inside home still resolves to its repository; the resolver's `lookups` count does not grow for repeated foreign lookups; a missing path outside home whose nearest existing ancestor cannot be searched keeps today's warning and kind `.folder` (not foreign) (contracts/project-matching.md "ProjectResolver"; spec FR-004, FR-006)
- [X] T005 [P] [US1] Failing tests for `ForeignProjectMatcher` in `Tests/UsageCoreTests/ForeignProjectMatcherTests.swift`: US1 scenarios 1 to 5 (match at repo root, match below it, own project for remote-only repos, ambiguous deepest name keeps own project and does not try shallower names, `src` ambiguous case); plain-folder projects are never targets; a foreign project never becomes a target; totals per account and day are unchanged; repeated `apply` with unchanged local names reuses decisions (assert on `decisionCount`: one decision per foreign directory per change of local names, fixture of 200 foreign directories and 50 local repositories, SC-004); a change of local names re-decides in the same call; summary line written first time and only when numbers change; ambiguity note per name only when its count changes (contracts/project-matching.md "ForeignProjectMatcher"; data-model.md `ForeignProjectMatcher.localNames`, `ForeignProjectMatcher.decisions`, `ForeignProjectMatcher.lastSummary`, `ForeignProjectMatcher.ambiguityCounts`; spec FR-005 to FR-008, SC-001, SC-002, SC-004)

### Implementation for User Story 1

- [X] T006 [US1] Detect foreign working directories in `Sources/UsageCore/Logs/ProjectResolver.swift`: add `home` to `init` (default `NSHomeDirectory()`, standardized), return `Project(rootPath: cwd, kind: .foreign)` without a note when the walk found no repository, the cwd is missing, it is outside home by whole components, and the nearest existing ancestor is searchable (`isExecutableFile`); otherwise keep today's note and warning (research R2; spec FR-004, FR-006). Pass `paths.home.path` where `LogIndex`, `CodexSessionSource` and `OpenCodeSource` build their resolvers. Update the existing tests that expect a fallback note for missing paths outside home (`LogIndexTests`: `sourceLogsProjectFallbacksAsOneSummaryLine`, `unreadableGitFileKeepsTheProjectFallbackLineAWarning`, `warningReasonStaysVisibleAmongTruncatedDetails`; `ProjectResolverTests`: `missingDirectoryAndUnreadableGitFileFallBackWithANote`, `searchPermissionFailureKeepsTheFallbackWarning`) to use missing paths inside an injected home; make T004 pass
- [X] T007 [US1] Implement `ForeignProjectMatcher` in `Sources/UsageCore/Logs/ForeignProjectMatcher.swift` as a struct with `mutating func apply(_ records: inout [UsageRecord]) -> [DiagnosticMessage]` and `public private(set) var decisionCount: Int`, the memo and the log lines of research R7 (data-model.md `ForeignProjectMatcher.localNames`, `ForeignProjectMatcher.decisions`, `ForeignProjectMatcher.lastSummary`, `ForeignProjectMatcher.ambiguityCounts`; data-model.md `UsageRecord.project`); doc comments cite spec 051 FR numbers; make T005 pass
- [X] T008 [US1] Call the matcher in `Sources/UsageCore/Snapshot/RefreshCoordinator.swift` on the gathered `records` right before `aggregator.aggregate`, keep the matcher as coordinator state across refreshes, and append its messages to the log under the source name `projects` (research R4; spec FR-007)
- [X] T009 [US1] End-to-end test in `Tests/UsageCoreTests/RemoteSandboxUsageTests.swift`: a temporary home with a local repository `~/code/agenttacho` holding a Claude Code session, and a harvested folder `~/agent-sessions/harvest/hostA/main/agents/claude/projects/...` with sessions whose `cwd` is `/sandbox/agenttacho` and `/sandbox/agenttacho/src`, listed through `~/agent-sessions/harvest/*/*/agents/claude`; after the first refresh the per-project breakdown has one `agenttacho` row with the sum of all three sessions (US1 scenario 6, SC-001); also a Codex session and an OpenCode session with a foreign `cwd` join the same row (FR-008); the matcher does no file system access and the refresh opens no connection and runs no process (FR-011, SC-005, by construction plus a resolver `lookups` assertion)

**Checkpoint**: US1 complete and testable on its own.

---

## Phase 4: User Story 2 - Several machines and sandboxes through one entry (P2)

**Goal**: confirm two `*` levels, appearing and disappearing sandbox folders and the cap with nested wildcards.

**Independent Test**: spec US2 independent test.

- [X] T010 [P] [US2] Tests in `Tests/UsageCoreTests/RemoteSandboxUsageTests.swift`: the entry `~/agent-sessions/harvest/*/*/agents/claude` reads `hostA/main`, `hostA/review` and `hostB/main`; a fourth folder counts at the next refresh without a configuration change; a removed folder stops counting; the same session file in two folders counts twice; a harvested session whose request id names another account counts for that account, not for the account listing the folder (spec FR-001, FR-002, FR-003, US2 scenarios 1 to 3)
- [X] T011 [P] [US2] Test in `Tests/UsageCoreTests/WildcardExpanderTests.swift` (or the existing expander test file) that a two-level entry with more than 100 final matches reads the first 100 in path order and reports the full match count (spec FR-001 cap rule); fix `Sources/UsageCore/Logs/WildcardExpander.swift` only if the test fails

**Checkpoint**: US1 and US2 both pass.

---

## Phase 5: User Story 3 - Records remember where they came from (P3)

**Goal**: origin labels on records from wildcard matches, named in the wildcard log lines.

**Independent Test**: spec US3 independent test.

### Tests for User Story 3

- [X] T015 [US3] First add `originLabel: String?` to `UsageRecord` in `Sources/UsageCore/Logs/UsageRecord.swift` with a default of nil in `init` (data-model.md `UsageRecord.originLabel`), so the US3 tests compile and fail on behavior
- [X] T012 [P] [US3] Failing tests in `Tests/UsageCoreTests/OriginLabelTests.swift` for `OriginLabel.label(entry:path:paths:)`: `~/agent-sessions/harvest/*/*/agents/claude` with `.../harvest/hostA/main/agents/claude` gives `hostA/main`; a partial `*` (`~/.claude-*`) gives the whole folder name; a literal entry gives nil; mismatched component counts give nil (contracts/project-matching.md "Origin labels"; spec FR-009)
- [X] T013 [P] [US3] Failing tests in `Tests/UsageCoreTests/RemoteSandboxUsageTests.swift`: records from `hostA/main` and `hostB/main` carry those labels for Claude Code, Codex and OpenCode; records from main and literal directories carry nil; a folder matched by two wildcard entries takes the label of the first entry in configuration order; each source's wildcard log line ends with `, origins: hostA/main, hostB/main`, at most 10 names then `(+N more)` (data-model.md `UsageRecord.originLabel`; spec FR-009, FR-010)

### Implementation for User Story 3

- [X] T014 [US3] Add `OriginLabel` in `Sources/UsageCore/Logs/OriginLabel.swift` using the same normalization as `WildcardExpander` (research R6); make T012 pass
- [X] T016 [US3] Stamp `originLabel` on Claude Code records per session directory in `Sources/UsageCore/Logs/LogIndex.swift` and `Sources/UsageCore/Logs/SessionLogSource.swift`, and add the origins suffix to the wildcard line in `SessionLogSource.swift`, moving that line after the index merge so it knows which labels had records; classifier records read for a session from a wildcard-matched folder take that session's label (spec FR-009, FR-010)
- [X] T017 [US3] Stamp `originLabel` per home and add the origins suffix to the wildcard line in `Sources/UsageCore/Logs/CodexSessionSource.swift` (spec FR-009, FR-010)
- [X] T018 [US3] In `Sources/UsageCore/Logs/OpenCodeSource.swift`, extend `Location` with the matching wildcard entry (or its label) instead of only `isWildcardMatch`, stamp `originLabel` per location, and add a new per-entry line `wildcard "<entry>": N folder(s) matched, origins: ...` (OpenCode has none today) (spec FR-009, FR-010); make T013 pass

**Checkpoint**: all stories pass.

---

## Phase 6: Polish & Cross-Cutting Concerns

- [X] T019 [P] Document feeding sessions from other machines in `docs/configuration.md`: a tool copies each sandbox's agent folders into one folder per machine and sandbox, listed with `*` per level; matching by deepest folder name to local repositories; ambiguous, common-name (`src`) and top-level-name (`sandbox`) cases; bare clones; remote-only repositories split per working directory; one folder per sandbox because records in different folders count separately; the new log lines (spec FR-003, FR-012, FR-013)
- [X] T020 [P] Update `README.md` data sources and the per-project breakdown paragraph with a short version of T019 and a link to `docs/configuration.md`; check that "Security and privacy" stays true without a wording change (spec FR-011, FR-012; constitution III)
- [X] T021 Scan the diff for real machine, tool or user names and em or en dashes (`rg -n "trurl|corgi|\x{2014}|\x{2013}"` over changed files) and fix any hit (spec FR-013)
- [X] T022 Run `make test` and `make test-release`; all green
- [X] T023 Walk through `specs/051-remote-sandbox-usage/quickstart.md` "Automated" and confirm the four new suites ran

---

## Dependencies & Execution Order

### Phase Dependencies

- Setup (T001) before everything.
- Foundational (T002, T003) blocks US1 and US3 (both touch `Project`/records).
- US1 (T004 to T009) before US2 T010 (shares the end-to-end test file and fixture helpers).
- US3 (T012 to T018) depends only on Foundational; it can run after or beside US1 except for the shared test file `RemoteSandboxUsageTests.swift` (serialize edits to it).
- Polish after all stories.

### User Story Dependencies

- US1: independent after Foundational (MVP).
- US2: uses US1's fixture helpers; behavior already exists.
- US3: independent of US1 logic.

### Within Each User Story

Tests first and failing, then implementation, then the checkpoint `make test`.

### Parallel Opportunities

- T004 and T005 (different test files).
- T010 and T011.
- T012 and T013 (different files).
- T019 and T020.

## Implementation Strategy

MVP is US1 (T001 to T009): it removes the split project rows, which is the reason for the feature. US2 adds confidence for the multi-machine layout, US3 adds the origin label for the log and later views. Each phase ends green.
