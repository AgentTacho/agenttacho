# Code Review: Usage from Remote Sandboxes in One View

**Spec:** [spec.md](spec.md) | **Date:** 2026-12-24 | **Compliance: 100%**

| Checked | Met |
|---|---|
| Functional requirements | 13 of 13 |
| Edge cases | 17 of 17 |
| Success criteria | 6 of 6 (SC-005 and SC-006 by reading: no new I/O, no UI file changed) |

Every requirement was implemented before the deep review, and the fixes changed no requirement's behavior. The spec has no Constants section. The code to requirement table and every finding are in [review-findings.md](review-findings.md).

**Beyond the spec:** classifier rows (spec 045) take the origin label of the sessions that cover them when those sessions agree. FR-009 names records read from a folder; a classifier row is read from a decision log, so this is an addition, kept conservative.

## Code Review Guide

Where to look first:

1. `Sources/UsageCore/Logs/ProjectResolver.swift`, `resolve`: the one place that decides `.foreign`. Missing here, no repository up to `/`, the absence determinable, and outside the home folder by whole folder names (with `/private` spellings folded).
2. `Sources/UsageCore/Logs/ForeignProjectMatcher.swift`: local names from `.repository` records only, deepest name decides, memo per name set, summary and ambiguity lines only on change.
3. `Sources/UsageCore/Snapshot/RefreshCoordinator.swift`, the call before `aggregate`: one pass over the records of all harnesses; a refresh with a failed record source matches but writes no lines.
4. `Project` equality by `rootPath` only (`ProjectResolver.swift`): the three harnesses' resolvers may see one root with different kinds; rows must not split.
5. `OriginLabel.swift` and the three wildcard lines (`SessionLogSource.logWildcards`, `CodexSessionSource`, `OpenCodeSource`): labels are stamped on copies, so a label follows the current configuration.

Worth trying by hand, because no test covers it: a real harvested Claude Code folder with sessions in `/sandbox/<repo>` next to local work on the same repository, and Settings > Log after a refresh ([quickstart.md](quickstart.md)).

## Deep Review Report

**Gate: PASS** after 2 fix rounds (0 Critical, 0 Important remaining).

| Severity | Found | Fixed | Remaining |
|---|---:|---:|---:|
| Critical | 0 | 0 | 0 |
| Important | 1 | 1 | 0 |
| Minor | 24 | 14 | 10 |
| Notable | 8 | - | 8 |

**Review agents:** correctness (2 Minor, 1 Notable), architecture and idioms (7 Minor, 3 Notable), security (3 Notable after the log injection reports were checked against `DiagnosticLog.singleLine` and dismissed), production readiness (2 Minor, 2 Notable), test quality (1 Important, 6 Minor), and a fresh re-review agent per fix round (round 1: 3 Minor, all fixed in round 2). Goal Alignment was skipped because the branch has no pull request. **External:** CodeRabbit (2 Minor in quickstart.md, fixed; 5 unverified, of which 3 were refuted, 1 became a test and 1 duplicates a remaining finding) and Codex (2 P2, 2 P3: 1 fixed, 3 remain as Minor). Copilot is disabled in the configuration.

**Key fixes:**

1. **Important:** tests with the invented paths `/sandbox/...` and `/home/dev/...` now require those paths to be absent on the host, so an OpenShell sandbox as test machine fails with a clear precondition instead of misleading assertions.
2. A refresh whose record source failed no longer writes a summary line from its partial records, and keeps the matcher's memo (FR-006, SC-004).
3. A classifier row takes an origin label only when its covering sessions agree on it (FR-009).
4. New tests for case-sensitive names, a repository named `sandbox`, bare clones, a repository moved under the same name, `/private` home spellings, and a local project that appears and disappears end to end with unchanged totals (FR-005, FR-007, SC-002).
5. Doc comments on `Project` equality and on the undeterminable-absence case; quickstart.md no longer assumes one foreign directory.

**Open (Minor):** a working directory cached as a plain folder stays one after `git init` until restart (pre-existing resolver cache, SC-004 rules out revalidation); the wildcard line is built three times with a different order in OpenCode; `ProjectResolver` defaults to the process home. All ten are listed with reasons in [review-findings.md](review-findings.md).

**Tests:** on the final code `make test` passes (3,120 functional tests and the 160 tests of the other suites) and `make test-release` passes (281 release script tests).
