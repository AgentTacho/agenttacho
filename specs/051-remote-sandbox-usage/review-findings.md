# Deep Review Findings

**Date:** 2026-12-24
**Branch:** 051-remote-sandbox-usage
**Rounds:** 2
**Gate Outcome:** PASS
**Invocation:** quality-gate (ship pipeline)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 1 | 1 | 0 |
| Minor | 24 | 14 | 10 |
| Notable | 8 | - | 8 |
| **Total** | **33** | **15** | **18** |

Four further reports were checked and dismissed (see "Dismissed").

**Agents completed:** 5/5 internal (correctness, architecture and idioms, security, production readiness, test quality), plus one re-review agent per fix round, plus 2 external tools (CodeRabbit, Codex).
**Skipped:** Goal Alignment (no pull request for the branch), Copilot (disabled in `deep-review-config.yml`).

## Spec compliance (stage 1)

| Requirement | Implementation | Status |
|---|---|---|
| FR-001 multi-level `*`, one cap | `WildcardExpander` (spec 035), `WildcardExpanderTests.capCountsTheFinalMatchesOfTwoStarLevels` | Met |
| FR-002 attribution and pricing unchanged | sources unchanged in attribution; `harvestedSessionsKeepTheirAttribution` | Met |
| FR-003 no cross-folder dedup | unchanged; `theSameSessionFileInTwoFoldersCountsTwice` | Met |
| FR-004 foreign working directory | `ProjectResolver.resolve`, `isInsideHome`, `comparable` | Met |
| FR-005 match by deepest name, repositories only | `ForeignProjectMatcher.apply`, `decide` | Met |
| FR-006 no per-directory note, summary and ambiguity lines | `ProjectResolver` (no note for `.foreign`), `ForeignProjectMatcher.messages` | Met |
| FR-007 same-refresh local set, re-match on change, totals unchanged | `RefreshCoordinator` before `aggregate`; memo reset on name change | Met |
| FR-008 all harnesses and breakdowns | one pass over all records in the coordinator | Met |
| FR-009 origin label | `OriginLabel.label`; stamped in `LogIndex.records(originLabels:)`, `CodexSessionSource`, `OpenCodeSource` | Met |
| FR-010 label only in the log, 10 then `+N more` | `OriginLabel.logSuffix` in all three wildcard lines | Met |
| FR-011 read only, names only | no new I/O; matcher is pure | Met |
| FR-012 README and configuration docs | README "How it works" and "Breakdowns", `docs/configuration.md` "Sessions from other machines" | Met |
| FR-013 invented names | tests and docs use `hostA/main`, `/sandbox/agenttacho` | Met |

Edge cases 17 of 17 and success criteria 6 of 6 are met (SC-006 by reading: no UI file changed). The spec has no Constants section. Score: 100%.

## Findings

### FINDING-1
- **Severity:** Important
- **Confidence:** 70
- **File:** Tests/UsageCoreTests/ProjectResolverForeignTests.swift, Tests/UsageCoreTests/RemoteSandboxUsageTests.swift
- **Category:** test-quality
- **Source:** test-quality agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** the resolver and end-to-end tests send the invented paths `/sandbox/...` and `/home/dev/...` through the real file system and expect them to be foreign. They are foreign only while those paths are absent on the test machine.

**Why this matters:** on a host that has `/sandbox/agenttacho` (an OpenShell sandbox, the setup this feature targets) the tests fail with misleading assertions or see a second local repository.

**How it was resolved:** a shared precondition `requireInventedRemotePathsAbsent()` fails with a clear message when `/sandbox` or `/home/dev` exists. The resolver tests that use those paths and `HarvestFixture.init` call it. The names stay invented (FR-013).

### FINDING-2
- **Severity:** Minor
- **File:** Sources/UsageCore/Snapshot/RefreshCoordinator.swift (matcher call)
- **Category:** production-readiness
- **Source:** production agent; follow-up from the round 1 re-review
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** a refresh whose record source fails has only part of the records, yet the matcher wrote a summary line from those partial numbers, and the next healthy refresh wrote another one.

**How it was resolved:** round 1 kept the matcher's state only for refreshes without a failed record source. The round 1 re-review noted that this also threw away the memo, so a long failure re-decided every foreign directory on each refresh (SC-004). Round 2 keeps the memo and holds back only the log lines and their state: `apply(_:writeLog:)` with `writeLog: !recordSourceFailed`. Test: `aFailedRefreshWritesNoSummaryFromItsPartialRecords`.

### FINDING-3
- **Severity:** Minor
- **File:** Sources/UsageCore/Logs/ClassifierAttribution.swift:104-110
- **Category:** correctness / architecture
- **Source:** Codex (P3), also architecture agent; comment follow-up from the round 1 re-review
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** a classifier row took the first non-nil origin label of its covering sessions, so a row covered by an unlabeled main-directory session and a labeled harvested one, or by two harvested folders, got an arbitrary label.

**How it was resolved:** a row takes a label only when all covering sessions carry the same one; otherwise, and without a covering session, it has none. The comment states the label rule. Test: `rowTakesTheOriginLabelItsCoveringSessionsAgreeOn`.

### FINDING-4
- **Severity:** Minor
- **File:** Sources/UsageCore/Logs/ProjectResolver.swift (Project, Kind)
- **Category:** architecture
- **Source:** architecture agent
- **Resolution:** fixed (round 1)

`Project`'s `==` and `hash` ignore `kind` without saying why on the type, and `Kind.foreign`/`.folder` did not mention that a missing directory whose absence cannot be determined (no search permission) stays `.folder`. Both doc comments now say it.

### FINDING-5
- **Severity:** Minor
- **File:** Sources/UsageCore/Logs/ForeignProjectMatcher.swift, Sources/UsageCore/Logs/OpenCodeSource.swift
- **Category:** architecture
- **Source:** architecture agent
- **Resolution:** fixed (round 1)

`decisionCount` was public only for tests (now internal, tests use `@testable`), and a local variable carried a `///` doc comment (now `//`).

### FINDING-6 to FINDING-10 (test gaps)
- **Severity:** Minor
- **Category:** test-quality
- **Source:** test-quality agent, CodeRabbit (unverified, same-name move)
- **Resolution:** fixed (round 1)

New tests:
- `namesCompareCaseSensitively`, `aRepositoryNamedSandboxTakesSessionsWithoutADeeperMatch`, `aBareCloneDoesNotMatchTheNameWithoutItsSuffix` (FR-005 and edge cases).
- `aRepositoryMovedUnderTheSameNameIsFollowed` (FR-007 memo invalidation by root, not only by name).
- `privatePrefixSpellingsCompareAsTheSameHome` (FR-004 `/private` spellings).
- `harvestedSessionsFollowALocalProjectAsItComesAndGoes` (edge cases "first appears" and "disappears" through the real sources and the coordinator, totals unchanged).

### FINDING-11 and FINDING-12
- **Severity:** Minor
- **File:** specs/051-remote-sandbox-usage/quickstart.md:14-17
- **Source:** CodeRabbit
- **Resolution:** fixed (round 1)

The by-hand check assumed exactly one foreign directory and did not say that the repository needs a local session in the read window. Both are stated now.

## Remaining (Minor, not fixed)

| # | Finding | File | Why it stays |
|---|---|---|---|
| R1 | A cwd first resolved as a plain folder stays `.folder` after `git init` until restart, so it is no match target | ProjectResolver.swift (cache) | The per-cwd cache predates this spec; invalidating it costs lookups that SC-004 rules out. Heals on restart. (correctness agent, Codex P2, CodeRabbit unverified) |
| R2 | When a reset moves the collection start later, records of the wider first scan still name local repositories | RefreshCoordinator.swift | FR-005 counts sessions "read in the same refresh"; monthly groups read further back anyway. (Codex P2) |
| R3 | A deleted directory spelled `/users/alice/...` on a case-insensitive volume counts as foreign | ProjectResolver.swift `isInsideHome` | Claude Code records the canonical spelling; rare. (Codex P3) |
| R4 | The wildcard line is built three times, and OpenCode writes its listing and cap lines before the summary line | SessionLogSource, CodexSessionSource, OpenCodeSource | Refactor beyond this spec; content is correct in all three. (architecture agent) |
| R5 | `ProjectResolver(home:)` and `LogIndex(projectResolver:)` default to the process home | ProjectResolver.swift:81, LogIndex.swift:115 | Every production path passes `paths.home`; making it required touches 22 test sites. (architecture agent) |
| R6 | Labeled records are copied twice per refresh in `LogIndex.records(originLabels:)` | LogIndex.swift | Runs off the actor; cost is small at the 100-folder cap. (production agent) |
| R7 | Summary and ambiguity state are not reset when foreign directories disappear for a refresh | ForeignProjectMatcher.swift | Matches FR-006 literally ("only when its numbers change"). (correctness agent) |
| R8 | SC-004 lookup equality is measured at small size; the 200/50 fixture runs on the matcher alone | tests | The matcher holds no file system handle; the end-to-end test checks lookups stay flat across refreshes. (test-quality agent) |
| R9 | First-entry label rule and the "had records" filter are tested for Claude Code only | RemoteSandboxUsageTests.swift | Codex and OpenCode have a happy-path label test. (test-quality agent) |
| R10 | The `/home/dev` precondition probes autofs once more | ProjectResolverForeignTests.swift | No behavior change on a normal Mac. (re-review agent) |

## Notable Observations

- **NOTABLE-1** (correctness, production): `decisions` and `ambiguityCounts` keep entries for foreign roots that left the window until the local name set changes; bounded by the distinct directories seen since launch.
- **NOTABLE-2** (production): OpenCode now writes one wildcard line per entry per refresh, as the other two harnesses already did.
- **NOTABLE-3** (architecture): origin labels are stamped on record copies every refresh; a later per-machine view may want them attached to the folder instead.
- **NOTABLE-4** (architecture): the Claude Code wildcard lines now follow the index update instead of the scanner notes.
- **NOTABLE-5** (security): the decision log probe (spec 045) also looks in harvested sessions' working directories when such a path exists on this Mac.
- **NOTABLE-6** (security): harvested sessions whose cwd exists inside a local repository outside home make that repository a match target (FR-005 as written).
- **NOTABLE-7** (security): `DiagnosticLog.singleLine` escapes control and line separator characters but not bidi format characters, which origin labels can now carry.
- **NOTABLE-8** (security): resolution still stats the recorded cwd of harvested sessions, as today's rules do (FR-007 allows it).

## Dismissed

- **Log injection through ambiguous names and origin labels** (security agent, first pass): `DiagnosticLog.append` passes every message through `singleLine`, which escapes newlines and control characters.
- **Doc comments cite `research Rn` and `data-model`** (architecture agent): the established convention across `Sources/`.
- **Rewritten records reused across refreshes; Codex log call without `level`; inaccessible folder outside home turns foreign** (CodeRabbit, unverified): the coordinator builds `records` from fresh source output each refresh, `append` has a default level, and `unsearchableAncestorOutsideHomeKeepsTheWarningAndFolderKind` covers the last case.

## Post-Fix Spec Coverage

No fix removed code that implements a requirement. All spec requirements verified after the fix loop.

## Test Suite Results

| Round | Test Command | Exit Code | Failures | Status |
|-------|-------------|-----------|----------|--------|
| before | make test | 0 | 0 | passed |
| 1 | make test | 0 | 0 | passed (3,119 functional tests) |
| 2 | make test | 0 | 0 | passed (3,120 functional tests plus 160 in the other suites) |
| final | make test-release | 0 | 0 | passed (281 release script tests) |

Round 2 changed three small spots (`apply(_:writeLog:)`, its call in the coordinator, one comment); they were checked by hand against the round 1 re-review's findings and are covered by `applyWithoutWriteLogKeepsTheMemoButNotTheLogState` and `aFailedRefreshWritesNoSummaryFromItsPartialRecords`.
