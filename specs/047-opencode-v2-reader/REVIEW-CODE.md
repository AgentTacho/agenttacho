# Code Review: OpenCode 2.x Reader

Spec requirement coverage is 10 of 10 (FR-001 to FR-010, all edge cases and success criteria), re-verified after the fix loop. The implementation, evidence and every finding are recorded in [Deep Review Findings](review-findings.md).

| Severity | Found | Fixed | Remaining |
| --- | ---: | ---: | ---: |
| Critical | 1 | 1 | 0 |
| Important | 6 | 5 | 0 |
| Minor | 13 | 2 | 8 |
| Notable | 6 | - | 6 |

One Important and three Minor findings were resolved by rejection as spec-intended with documented evidence, so they are not remaining work; the one Important rejection is recorded below as a spec-evolution candidate.

## Deep Review Report

**Gate: PASS** (after fix round 1 plus round 2 verification; 0 Critical, 0 Important remaining). Invocation: quality-gate from the autonomous ship pipeline.

**Review agents:** correctness, architecture, security, production readiness and test quality each ran in an isolated context against the spec and the uncommitted change, followed by CodeRabbit (2 runs), Codex (1 run) and a fix-round verification pass. Goal Alignment was skipped (no pull request exists for this branch). Copilot was skipped (CLI not installed). cc-review delegation was not available; the built-in review ran.

**Key fixes applied (round 1):**

1. **Critical: real 2.x rows carry no `role` key.** The shared parse dropped every real 2.x assistant message because it gated on a JSON key that only v1 rows have (verified against all 16 assistant rows of the four local v2.5.1 profile databases). The gate now applies to v1 rows only, the 2.x fixtures mirror the real shape, and the contract and research notes state the verified fact. (codex, verified by the orchestrator)
2. **Important: `pragma_table_list` shadowing.** A table of that name in an untrusted file controlled the ordinary-table check; `tableKinds` now uses the unshadowable `PRAGMA table_list` statement form, with a hardening test and a control proving the old form was shadowed. (security agent, independently reproduced)
3. **Important: special files hang the first open.** A FIFO as `opencode.db` blocked the refresh forever; `readRows` now refuses non-regular files before anything opens them, following the stale-on-error rules. (production readiness agent)
4. **Important: deletion proxy narrower than provable.** The live-id query now covers the re-read margin band, so a deleted no-bump completion inside the band stops counting, with a new parameterized test for both layouts. (correctness agent, also codex)
5. **Important: vacuous equivalence assertion.** The no-session-row message is now pinned with a record count and `#require`, so an inner-join regression can no longer pass silently. (test quality agent)
6. **Important: README privacy row.** The "Agent session data" row now names both layouts' ordinary-table checks, completing FR-010 alongside the already-updated "How it works" bullet; the website's privacy section names no OpenCode tables, so no site change is required. (architecture agent)

**Round 2 (verification):** all six fixes verified against the spec and the state machine; two Minor documentation slips were corrected (a wrong symbol name in the contract and research note, and 23 bare spec citations disambiguated to the full "spec 047 FR-XXX" form).

**Spec-evolution candidate (rejected finding):** a database holding both layouts' ordinary tables reads as v1, per the spec's clarification, but the upstream `anomalyco/opencode` v2.5.1 migration retains the v1 tables, so a database that ran it would drop its new 2.x messages. The code follows the spec; the upstream evidence is recorded in research.md's deep review addendum for the maintainer to decide on.

**Test suite:** `make test` passed after each round, and `make test-release` passed with 267 tests. Codex's sandbox failures running the same targets are environmental (its read-only sandbox blocks mktemp).

**Remaining:** 8 Minor findings and 6 Notable observations, none blocking; see [Deep Review Findings](review-findings.md).
