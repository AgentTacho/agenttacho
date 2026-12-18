# Deep Review Findings

**Date:** 2026-12-17
**Branch:** 048-subagent-profile-inheritance
**Rounds:** 1
**Gate Outcome:** PASS
**Invocation:** quality-gate (after_implement hook of /speckit-implement)
**Stage 1 spec compliance:** 100% (6/6 FRs, 2/2 US3 scenarios, 5/5 edge cases, 4/4 success criteria)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 4 | 3 | 0 (1 resolved as no-change with reason) |
| Minor | 4 | 4 | 0 |
| Notable | 4 | 0 (informational) | 4 |
| **Total** | **12** | **7** | **4 Notable** |

**Agents completed:** 5/6 (Goal Alignment skipped, no PR yet)
**External tools:** CodeRabbit completed (2 rounds, 4 findings total), Codex completed (5 findings), Copilot skipped (CLI not installed)

## Findings

### FINDING-1
- **Severity:** Important
- **Confidence:** 70-92 (merged)
- **File:** Sources/UsageCore/Logs/LogIndex.swift:251-261
- **Category:** correctness
- **Source:** correctness-agent (also reported by: security-agent, CodeRabbit, Codex)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** The reconcile pass compares only the inherited directory *string* (`desired != entry.inheritedProfile`). When the claimants of that directory change (an additional-directory claim moves between accounts, a wildcard match appears or disappears) without the directory value changing, the parent is re-read and moves to the new claimant, but a subagent that only inherits has empty `namedProfiles` and none of the candidate-change conditions fire for it: its records keep the old account indefinitely.

**Why this matters:** US2 scenario 3 names "a directory moved between accounts" as a change that must propagate, and FR-002 says an inherited profile enters attribution exactly as a named one; a named profile is re-determined on claimant changes. A session's usage could split across accounts (SC-001 violation). The gap only bites when the inherited directory has no main claimant, because a main-directory move resets the index through the attribution fingerprint.

**How it was resolved:** The candidates-change invalidation gained `inheritedClaimChanged`: an entry whose stored `inheritedProfile` directory changed claimants (`profiles.claimKey(forDirectory:)` vs `previous.claimKey(forDirectory:)`, nil when the directory left the candidates) is evicted and re-read; the reconcile pass then follows the parent's restored profile within the same refresh. Test: `claimantChangeMovesTheInheritedProfileWithIt` (filesRead == 3 and both accounts flip; without the fix the subagent keeps the old account and the test fails).

**External tool analysis (CodeRabbit):**
> Add the inherited profile to the invalidation test. Subagent entries then restart from a fresh read. The reconcile pass sets the correct value afterwards. Add a test that moves the claim of the parent's directory from one account to another while a subagent inherits it.

### FINDING-2
- **Severity:** Important
- **Confidence:** 85
- **File:** Sources/UsageCore/Logs/LogIndex.swift:322-336
- **Category:** correctness
- **Source:** Codex (external)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** When a parent disappears in the same refresh that its subagent grows, the appended job derives `inheritedProfile` nil (the parent entry was pruned before phase 1) and the merge stores nil for the whole entry while the old records keep the vanished parent's account. The reconcile pass then finds nil == nil and never re-reads: the old records keep the old account forever.

**Why this matters:** The quickstart's manual walkthrough (delete the parent, refresh) expects the subagent's records to follow the rule step. A stale inherited value at job time must never mix with appended records (FR-002, FR-003).

**How it was resolved:** Phase 1 computes `inheritedChanged = existing?.profile == nil && existing?.inheritedProfile != inherited` and makes the read fresh when it is true, so the whole file is re-attributed from offset 0. Unchanged files still skip before this (the reconcile pass remains their handler), and own-named files are exempt (FR-003 last sentence). Tests: `grownSubagentLosesTheVanishedParentsAttribution` (fresh-read path) and `vanishedParentTakesTheSubagentBackToTheRuleStep` (reconcile path, quickstart manual step 4 as an automated test).

### FINDING-3
- **Severity:** Important
- **Confidence:** 85
- **File:** Tests/UsageCoreTests/LogIndexTests.swift (LogIndexSubagentProfileTests)
- **Category:** test-quality
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** Every FR-003 scenario moved the desired value from nil to a directory; the opposite direction (stored profile non-nil, parent gone or profileless) had no test, so a regression like `guard let desired` would leave stale attribution with no failing test.

**How it was resolved:** `vanishedParentTakesTheSubagentBackToTheRuleStep` covers the direction: delete the parent between refreshes, subagent unchanged, reconcile re-reads (filesRead == 1), records back on the vertex account, entry stores nil, the subagent counts in the "none" bucket.

### FINDING-4
- **Severity:** Important (merged from production-readiness Minor and Codex P2)
- **Confidence:** 92
- **File:** Sources/UsageCore/Logs/LogIndex.swift:308-336
- **Category:** production-readiness
- **Source:** production-readiness-agent (also reported by: Codex)
- **Round found:** 1
- **Resolution:** no change needed (design decision, spec-sanctioned)

**What is wrong (as reported):** On the first refresh that reads a subagent together with its parent, the subagent is read and attributed twice (its job is built before the parent's read lands). The discarded first read costs parse work on every launch refresh, and its provisional rule-step attribution can run a condition that would never see the record once inherited; a condition timing out there skips that rule for other files in that refresh.

**Why no change:** The provisional read is the spec's own US2 mechanism ("whenever the parent's profile becomes known... the subagent files... are read and attributed again within the same refresh"), and the parents-first ordering was considered and rejected in research R3 ("helps the common case but covers neither late parents nor config changes, so a reconcile pass is still needed"). The reconcile pass guarantees the end-of-refresh state (SC-002) and the incremental-read property holds in steady state (Performance Goals). The timeout concern is an instance of the transient spec 038 FR-007 already accepts: files attributed while a rule sat out are re-read next refresh. A two-wave read split would deviate from the approved plan's phase structure for a cold-start cost only; captured as NOTABLE-1 for future brainstorming.

### FINDING-5
- **Severity:** Minor
- **Confidence:** 80-90 (merged)
- **File:** Sources/UsageCore/Logs/LogIndex.swift (reconcile comment)
- **Category:** architecture
- **Source:** correctness-agent (Notable) and architecture-agent (Minor)
- **Round found:** 1
- **Resolution:** fixed (round 1)

The comment claimed "three rounds bound a parent that names late inside a late batch", but rounds 2 and 3 are unreachable: the pass starts after the late pass, and a parent is never itself below a `subagents` folder, so one round always converges. The comment now states the real invariant and that the bound only guards a future change to it (the data model pins "up to 3 rounds").

### FINDING-6
- **Severity:** Minor
- **Confidence:** 75-85 (merged)
- **File:** Sources/UsageCore/Logs/LogIndex.swift:52-56, Sources/UsageCore/Logs/SessionLogSource.swift:330-336
- **Category:** architecture / production-readiness
- **Source:** architecture-agent, production-readiness-agent (also reported by: Codex)
- **Round found:** 1
- **Resolution:** fixed (round 1)

The comment said the three buckets' "sum is the files read", but `filesRead` counts reads while the buckets count distinct paths: a reconcile re-read makes the two diverge. The comments now say "over the distinct files read" and spell out the divergence. The data model's wording ("files read in the refresh", meaning distinct files) matches the code.

### FINDING-7
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/UsageCoreTests/LogIndexTests.swift (LogIndexSubagentProfileTests)
- **Category:** test-quality
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

The spec's shared-projects edge case (one physical tree reached through several configured directories, parent lookup stable whichever directory the scan reached first) had no test; every suite test scanned one directory. `sharedProjectsTreeKeepsTheParentLookupStable` scans two roots sharing one `projects` tree in both orders and asserts one entry per file, the inherited attribution and the inherited bucket count.

### FINDING-8
- **Severity:** Minor
- **Confidence:** 72
- **File:** Tests/UsageCoreTests/LogIndexTests.swift (LogIndexSubagentProfileTests)
- **Category:** test-quality
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

The suite embedded the privacy marker into every subagent shape line but never asserted its absence. `subagentInheritsTheParentsProfile` now mirrors spec 037's `shapeLineTextIsNotKept` reflection assertions, which also cover the new `inheritedProfile` field (FR-005).

### Rejected findings (verified against the spec, no change)

- **Scan-boundary parent search** (Codex P3, CodeRabbit round 2): a configured directory containing a `/subagents/` segment (for example `/Volumes/subagents/team/.claude`) makes the outermost-segment rule derive a nonexistent parent. FR-001 mandates exactly the outermost-segment pure path rule, and the spec's assumptions say a layout that stops matching "leaves the rule step deciding; nothing breaks". Changing the rule would contradict the spec's core derivation decision.
- **Out-of-window parent** (CodeRabbit round 2): an active subagent whose parent predates the window loses the inherited profile. The spec's edge case list says verbatim: "A parent file that predates the collection window and is therefore not read has no profile to inherit; its subagent files follow the rule step. In practice the parent of an active session is written as long as its subagents are."
- **Retain the cached entry on a failed reconcile re-read** (CodeRabbit round 2): an unreadable file during the reconcile re-read yields an empty read (spec 039 research R3) and the records drop for one refresh. This is the pre-existing behavior of every fresh read in the index, and it self-heals next refresh through the size mismatch; the alternative would keep records on a stale wrong account until the retry.

## Notable Observations

### NOTABLE-1
- **File:** Sources/UsageCore/Logs/LogIndex.swift:308-336
- **Category:** production-readiness
- **Source:** FINDING-4
- **Description:** Reading parents before same-refresh subagents (two waves) would drop the launch-refresh double read of subagent files (roughly three quarters of a session's data volume in the spec's example) and avoid provisional rule-step attribution.
- **Rationale:** The reconcile pass would stay as the safety net; only the cold-start path changes. Worth a brainstorm if launch refresh time shows up in the spec 039 bench numbers.

### NOTABLE-2
- **File:** Sources/UsageCore/Logs/LogIndex.swift:348-379
- **Category:** production-readiness
- **Source:** CodeRabbit round 2
- **Description:** A transient read failure during a fresh (re)read drops a file's records for one refresh; they return when the next refresh sees the size mismatch.
- **Rationale:** Pre-existing index behavior, now also reached through the reconcile re-read. A "retain last good entry on failure" policy would be a cross-cutting change to the read pipeline.

### NOTABLE-3
- **File:** Tests/UsageCoreTests/LogIndexTests.swift:2117-2187
- **Category:** architecture
- **Source:** architecture-agent
- **Description:** The new suite's fixture helpers mirror LogIndexProfileTests' helpers, which mirrors LogIndexTests': per-suite self-contained fixtures are the file's established convention.
- **Rationale:** A shared helper extension would serve all three suites if the fixture format ever changes; a separate refactor, not a defect.

### NOTABLE-4
- **File:** Tests/UsageCoreTests/LogIndexTests.swift:2210
- **Category:** test-quality
- **Source:** test-quality-agent
- **Description:** In `subagentInheritsTheParentsProfile`, the a2 record could reach the work account through the rule step alone; a1 is the assertion that discriminates inheritance. A comment now says so.

## Test Suite Results

| Round | Test Command | Exit Code | Failures | Status |
|-------|-------------|-----------|----------|--------|
| 1 | make test | 0 | 0 | passed (2925 tests, plus 79 and 10 in the app targets) |
| 1 | make test-release | 0 | 0 | passed (267 shell tests) |

Two runs of the full suite during the fix loop each showed one timing flake (`rowsOfAHungDirectoryKeepCounting` with its 0.2 s probe timeout under parallel scheduling, and the `ClassifierStepTimingTests` / `MatchRuntimeTests` timing assertions under a load average of 6 to 10 on the shared machine). Both measure pre-existing code paths the change cannot reach, and both passed on immediate re-runs. Neither is a regression.

## Post-Fix Spec Coverage

| Requirement | Implementation | Status |
|-------------|---------------|--------|
| FR-001 | SessionProfile.parentSessionPath (pure outermost-segment path rule) | ✓ |
| FR-002 | LogIndex.read effective profile, merge-time storage, attributor unchanged | ✓ |
| FR-003 | Reconcile pass + claimant-change invalidation + fresh-on-inherited-change | ✓ |
| FR-004 | LogIndexStats.filesWithInheritedProfile, stats line segment | ✓ |
| FR-005 | Path-derived linkage only; marker reflection assertions | ✓ |
| FR-006 | Attributor, kinds, rules, tie-breakers unchanged; pre-existing suites green | ✓ |

All spec requirements verified after the fix loop. No code was removed; every deleted line has a successor implementing the same requirement.
