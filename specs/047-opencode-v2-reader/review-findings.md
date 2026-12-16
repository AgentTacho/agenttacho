# Deep Review Findings

**Date:** 2026-12-16
**Branch:** 047-opencode-v2-reader
**Rounds:** 2 (round 1: six fixes; round 2: verification and doc cleanup)
**Gate Outcome:** PASS
**Invocation:** quality-gate (autonomous ship pipeline, stage 7 of 8)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 1 | 1 | 0 |
| Important | 6 | 5 | 0 |
| Minor | 13 | 2 | 8 |
| Notable | 6 | - | 6 |
| **Total** | **26** | **8** | **14** |

Four findings were rejected as spec-intended with documented evidence (one Important, three Minor); they count as Found, are resolved by rejection, and appear in the findings below with their rationale. The remaining 14 are 8 Minor issues and 6 Notable observations, none of which block the gate.

**Agents completed:** 5/5 internal (correctness, architecture, security, production readiness, test quality), plus CodeRabbit (2 runs) and Codex (1 run). Goal Alignment: skipped (no PR found for this branch). Copilot: skipped (CLI not installed).
**Stage 1 spec compliance:** 100% (10 of 10 FRs, 7 of 7 edge cases, 4 of 4 success criteria), re-verified after the fix loop.

## Findings

### FINDING-1
- **Severity:** Critical
- **Confidence:** 100
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:516-518
- **Category:** correctness (external: codex)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** The shared `parse` gated every row on `message.role == "assistant"`. Real OpenCode 2.x assistant `data` rows carry no `role` key (verified read-only against all four aprofile profile databases on this machine: `json_extract(data, '$.role')` is null for all 16 assistant rows of v2.5.1; top-level keys are `time`, `agent`, `model`, `content`, `finish`, `rawFinish`, `cost`, `tokens`, `snapshot`). Every real 2.x assistant row was parsed as `notUsage`, so the feature would silently count zero 2.x usage, while the synthetic fixtures (which added a `role` key) kept the whole suite green.

**Why this matters:** Violates FR-002 (a completed 2.x assistant message MUST produce exactly one record) and FR-005 (2.x messages MUST count). The feature's core promise fails on every real database.

**How it was resolved:** `parse(_:layout:)` applies the role gate to v1 rows only; 2.x assistant rows are selected by `session_message.type` alone (the SQL filter exists in the rows, live-ids and incomplete re-selection queries). `OpenCode2FixtureDB.assistant` no longer writes a `role` key, so every 2.x test exercises the real shape. A `user` row carrying assistant-shaped data was added to `openCode2UserAndIdleRowsDoNotCount` to pin the SQL gate. The contract and research notes record the verified fact.

### FINDING-2
- **Severity:** Important
- **Confidence:** 95
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:797-815 (`tableKinds`)
- **Category:** security (internal agent, independently reproduced by the orchestrator)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** The table-kind check read `SELECT ... FROM pragma_table_list`, a table-valued function. SQLite resolves a real schema object before the eponymous function, so a crafted `opencode.db` containing an ordinary table named `pragma_table_list` controlled what `tableKinds` returns: the agent's probe (and the orchestrator's independent CLI check) made views named `message` and `session` pass as ordinary tables. The spec 015 FR-008 ordinary-table gate and the spec 047 FR-001 layout detection were attacker-controlled.

**Why this matters:** The contract's "views and virtual tables never pass" was false against a crafted file. Impact bounded by `sqlite3_drop_modules` and `trusted_schema=OFF` (no module code, no unsafe functions), but the hardening invariant did not hold.

**How it was resolved:** `tableKinds` uses the `PRAGMA table_list` statement form, which cannot be shadowed by a schema object. The new hardening test `shadowedPragmaTableListDoesNotFeedTheTableCheck` crafts the shadow table plus views, asserts the refusal, and includes a control proving the TVF form is shadowed (so the test is not vacuous).

### FINDING-3
- **Severity:** Important
- **Confidence:** 75
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:574-578, 662-664
- **Category:** production-readiness (internal agent)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** `isWalDatabase` opens the database path with a plain blocking `open`. A FIFO or other special file planted as `opencode.db` (the wildcard entries read copied, untrusted sandbox folders) hangs the first open forever; no timeout exists in the refresh. Pre-existing path, but this feature routes up to 100 wildcard matches through it every refresh.

**Why this matters:** A one-line crafted file defeats the whole app's refresh loop (spec 006 FR-005 degradation never happens; every harness freezes at its last snapshot).

**How it was resolved:** `readRows` refuses a non-regular file with a "not a regular file" `SQLiteError` before anything opens it; `stat` follows symlinks so in-folder links to regular files keep working. The error flows into the existing failed-read path (issue plus stale). Test: `specialFileInPlaceOfTheDatabaseIsRefused` (mkfifo, helper assertion, read refusal).

### FINDING-4
- **Severity:** Important
- **Confidence:** 70
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:327-333, 357-358
- **Category:** correctness (internal agent; also reported by codex)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** The deletion proxy's live-id query started at `windowStartMs` while the rows query re-reads from `windowStartMs - readMarginMilliseconds`. A no-bump completion inside the margin band was kept counting even after its row was deleted, although the deletion was provable (an alive row would always appear in a live query at the rows query's own lower bound).

**Why this matters:** FR-003 says messages deleted since the last read MUST disappear, without qualifying the no-bump case; the previous cut-off was stricter than provability demands.

**How it was resolved:** `liveSinceMs` now uses `windowStartMs - readMarginMilliseconds`, aligning the live band with the rows query. Records below the band keep counting (absence proves nothing, the spec's one-hour assumption). New parameterized test `deletedNoBumpCompletionInTheMarginBandStopsCounting` pins the deletion side; the keep side stays pinned by `noBumpCompletionAcrossTheWindowStartStaysCounted`.

### FINDING-5
- **Severity:** Important
- **Confidence:** 92
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift:835-858
- **Category:** test-quality (internal agent)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** `#expect(byId["msg_c"]?.project == nil)` passes when `msg_c` produced no record at all (`nil == nil`), so the spec edge case "a 2.x message whose `session_id` has no row in `session_v2` still counts" was not actually pinned; a regression to an inner join in both layouts kept the test green.

**How it was resolved:** The test now pins `records.count == 3` for both layouts and `#require`s `msg_c` with its token count.

### FINDING-6
- **Severity:** Important
- **Confidence:** 75
- **File:** README.md:69
- **Category:** architecture (internal agent)
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** FR-010 names both the "How it works" bullet and the "Agent session data" privacy row as the README's OpenCode description that MUST describe both layouts and their ordinary-table checks; only the bullet was updated, the privacy row kept the layout-agnostic "only from ordinary tables".

**How it was resolved:** The privacy row now reads "only from the ordinary tables of its own layout, the v1 tables `message` and `session` or the 2.x tables `session_v2` and `session_message`", satisfying FR-010 under both readings. The website's privacy section was checked: it names no OpenCode tables, so FR-010's site clause requires no site change.

### FINDING-7
- **Severity:** Important
- **Confidence:** 85 (upstream evidence verified)
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:764-765 (`detectLayout`)
- **Category:** external (coderabbit, raised in both rounds)
- **Round found:** 1 (re-raised with upstream evidence in round 2)
- **Resolution:** rejected (spec-mandated precedence); recorded as a spec-evolution candidate

**What is wrong (per the tool):** A database that holds both layouts' ordinary tables reads as v1, so new 2.x messages written only to `session_message` do not count. Round 2 supplied verified upstream evidence: the public `anomalyco/opencode` repository publishes the `v2.5.1` tag, and its `packages/core/src/database/v1-migration.bun.ts` copies v1 history into the 2.x tables without any `DROP TABLE`, so a database that ran that migration holds both layouts' tables.

**Why it is rejected:** Spec 047's clarification session (2026-12-16) decided exactly this case: "a database with ordinary `message` and `session` tables reads as v1 even when 2.x tables are also present, matching the stopgap's detection order", and FR-001 mandates the v1-first check. The code implements the spec; the finding challenges the spec's assumption, not the implementation. None of the four local profile databases holds v1 tables, so no local upgrade ran that path.

**Follow-up:** The deep review addendum in research.md records the upstream facts. If the maintainer wants migrated databases to count their 2.x messages, that is a spec evolution (decide a marker for a completed migration, keep v1 precedence for unmarked mixed files), not a change this review can make against an explicit clarification.

### FINDING-8
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:413-414
- **Category:** security (internal agent)
- **Round found:** 1
- **Resolution:** remaining

SQLite error text can contain attacker-controlled schema names with newlines (verified: a crafted schema row forges log lines). `issues` and the diagnostic log interpolate it unsanitized, allowing multi-line injection into the dropdown problem list and log from an untrusted file. Low impact (local log forging). Suggested fix: single-line the error text in `SQLiteError.description`.

### FINDING-9
- **Severity:** Minor
- **Confidence:** 85
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:703-711
- **Category:** architecture (internal agent)
- **Round found:** 1
- **Resolution:** remaining

The row-shape SQL fragments and the `Row` mapping closure are duplicated between the rows query, the live query and the incomplete re-selection query per layout. A future column or filter change applied to one but not the other would silently produce wrong rows on the incomplete path. Suggested fix: hoist the shared column list and a `row(stmt)` builder.

### FINDING-10
- **Severity:** Minor
- **Confidence:** 85
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift:100-258
- **Category:** architecture (internal agent)
- **Round found:** 1
- **Resolution:** remaining

`OpenCode2FixtureDB` copies `OpenCodeFixtureDB`'s open/exec/run plumbing and the two `put(_ message:)` extensions duplicate each other. Divergence in unasserted plumbing passes the equivalence test silently. Suggested fix: a shared fixture base or free helpers.

### FINDING-11
- **Severity:** Minor
- **Confidence:** 85
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift (14 occurrences)
- **Category:** test-quality (also reported by: architecture)
- **Round found:** 1
- **Resolution:** remaining

`withExtendedLifetime(db) {}` with an empty body is a no-op: the guarantee covers only the empty closure. The tests pass because unoptimized builds keep locals alive to scope end; the idiom misleads readers. Suggested fix: drop the calls (DELETE-journal fixtures commit every insert) or wrap the code that needs the connection.

### FINDING-12
- **Severity:** Minor
- **Confidence:** 88
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift:1100-1122
- **Category:** test-quality (internal agent)
- **Round found:** 1
- **Resolution:** remaining

The chunked incomplete re-selection (chunk size 500) runs exactly one iteration in the whole suite; no test pins the 500/501 boundary, the placeholder numbering or the slice arithmetic. Suggested fix: a test with 501 incomplete rows completing without a bump.

### FINDING-13
- **Severity:** Minor
- **Confidence:** 85
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift
- **Category:** test-quality (internal agent)
- **Round found:** 1
- **Resolution:** remaining

No refresh keeps a message still incomplete across two consecutive same-layout refreshes before it completes, so a regression that clears `incompleteIds` after the first re-selection would pass the suite.

### FINDING-14
- **Severity:** Minor
- **Confidence:** 72
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift
- **Category:** test-quality (internal agent)
- **Round found:** 1
- **Resolution:** remaining

"`session_part` MUST never be read" (FR-001, FR-008) has no test: the fixtures create it as an ordinary empty table, so a reader that starts querying it would go unnoticed. Suggested fix: craft it as a counter-calling view and assert `counter.calls == 0` after a successful read.

### FINDING-15
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift (queryIds)
- **Category:** external (coderabbit, round 2)
- **Round found:** 2
- **Resolution:** remaining

`sqlite3_bind_text` results are unchecked in the incomplete re-selection; a failed bind leaves the parameter NULL, the id is never found, and `collect` removes it from `incompleteIds`, so a later no-bump completion stays uncounted. Only realistic under SQLITE_NOMEM, but throwing on a failed bind would preserve the pending ids through the stale path. Suggested fix: check each bind result and throw.

### FINDING-16
- **Severity:** Minor
- **Confidence:** 85
- **File:** specs/047-opencode-v2-reader/contracts/opencode-2x-database.md:25, research.md:30
- **Category:** verification (internal agent)
- **Round found:** 2
- **Resolution:** fixed (round 2)

Both files named "the shared `MessageData.parse`", which does not exist; the gate lives in `OpenCodeSource.parse(_:layout:)`. Both corrected to `OpenCodeSource.parse`.

### FINDING-17
- **Severity:** Minor
- **Confidence:** 72
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift (23 comment sites)
- **Category:** verification (internal agent)
- **Round found:** 2
- **Resolution:** fixed (round 2)

The file's established convention uses bare `FR-XXX` for spec 006, but the new comments also used bare cites meaning spec 047, so the same token resolved to two different requirements inside one function. All spec 047 citations now use the full "spec 047 FR-XXX" form; spec 006 and spec 015 cites keep their original forms.

### FINDING-18
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:310-320
- **Category:** external (codex)
- **Round found:** 1
- **Resolution:** rejected

"The wildcard stamp shortcut can suppress incomplete re-checks." A genuine completion always writes to the database or its `-wal` file, changing the size or mtime the stamp compares, so the shortcut never blocks a real completion; only a replacement crafted to preserve both size and mtime could, and no spec addresses that. The shortcut is spec 035 FR-005, incorporated by spec 047 FR-003.

### FINDING-19
- **Severity:** Minor
- **Confidence:** 70
- **File:** specs/047-opencode-v2-reader/research.md:7-12
- **Category:** external (codex)
- **Round found:** 1
- **Resolution:** rejected

"The research notes expose the maintainer's profile names, timestamps and message counts." The repo's research-note convention documents exactly this granularity of the maintainer's own machine (spec 037: "39 of 42 main session files"; spec 039: "17,084 assistant lines"), the notes state "key names, types and timestamps only, no content", and profile folder names are not account names, email addresses or employers. Constitution III's publication rule targets README and website surfaces, which stay clean.

### FINDING-20
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:357-358
- **Category:** external (coderabbit, round 2)
- **Round found:** 2
- **Resolution:** rejected

"A cached no-bump record below the live band keeps counting after deletion when the window advances." This is the documented residual band: after FINDING-4's fix, the live query covers the re-read margin; records whose `time_updated` lies below that band keep counting because their absence proves nothing, exactly the tradeoff spec 047's assumptions accept (the one-hour margin plus the incomplete rule). Full existence checks for counted records would be a spec change.

## Notable Observations

### NOTABLE-1
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:54-57, 392-404, 694-712
- **Category:** production-readiness (also reported by: architecture)
- **Description:** `incompleteIds` has no age or size bound; rows that never complete are re-queried in chunks of 500 on every refresh, with each returned row's full `data` JSON fetched and parsed and counted into "row(s) read".
- **Rationale:** Spec-mandated (FR-004) and trivial at realistic counts, but the per-refresh cost grows linearly with abandoned streaming rows and nothing observes the growth. If it ever matters, add an age bound (needs a spec amendment, since FR-004 has none) or log the set size once it exceeds a threshold.

### NOTABLE-2
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:189-432
- **Category:** architecture
- **Description:** `collect` is about 245 lines mixing refresh-level policy with the per-database state machine (watermark, idsAtWatermark, messages, layout, incompleteIds, stamp); the canonical-path construction is spelled twice.
- **Rationale:** The invariants sit across four comment blocks in one loop body. Extracting the per-database read into a named method would make both halves reviewable on their own; matches sibling sources' length, so a direction, not a defect.

### NOTABLE-3
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:337-344
- **Category:** production-readiness
- **Description:** A layout change resets the whole per-database state with no diagnostic log line; the per-database line keeps its generic format.
- **Rationale:** The in-place upgrade is the central migration scenario (FR-003); after a swap, records the migration did not carry silently stop counting. One "layout changed, reading as new" line would make that diagnosable; FR-005's no-layout-mention rule covers only empty databases.

### NOTABLE-4
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift:1245-1282
- **Category:** test-quality
- **Description:** No test puts the same message id into two different databases, although copied or forked wildcard profiles are exactly where duplicated ids plausibly occur; the implementation keys state per database and would count both.
- **Rationale:** A future change to global id keying would silently drop a whole profile's usage without failing any test.

### NOTABLE-5
- **File:** Tests/UsageCoreTests/OpenCodeSourceTests.swift:403-419, 694-703
- **Category:** test-quality
- **Description:** The re-attribution and re-pricing paths are tested only against v1 databases; the SC-001 equivalence test covers the stored records' equality, so the gap is low-risk.

### NOTABLE-6
- **File:** Sources/UsageCore/Logs/OpenCodeSource.swift:703-711
- **Category:** external (coderabbit, unverified)
- **Description:** The v2.5.1 schema indexes `session_message` by session and creation time, not by `time_updated`, so the rows and live queries may scan history as a database grows. The v1 layout shares the pattern (same `WHERE time_updated >= ?` since spec 006). Worth an `EXPLAIN QUERY PLAN` check if profile databases grow large.

## Post-Fix Spec Coverage

| Requirement | Implementation | Status |
|-------------|---------------|--------|
| FR-001 layout detection, v1 first, session_part never read | detectLayout, requireTables, tableKinds (PRAGMA form); `session_part` appears in no query | ✓ |
| FR-002 one record per completed 2.x assistant message | `session_message.type` selection plus `parse(_:layout:)`; equivalence test pins 3 records per layout | ✓ (strengthened by FINDING-1's fix) |
| FR-003 incremental, layout reset, deletions, stamp shortcut, stale-on-error | watermark, layout reset, live-id proxy aligned with the margin band (FINDING-4), unchanged-file shortcut, catch path | ✓ |
| FR-004 incomplete re-selection, no bump dependency | incompleteIds re-selection both layouts; margin-band tests | ✓ (strengthened: real 2.x streaming rows now tracked) |
| FR-005 empty 2.x reads zero, no "not supported" | stopgap paths removed; log-line test | ✓ |
| FR-006 wildcard profiles, one source | unchanged machinery; 2.x wildcard test | ✓ |
| FR-007 pricing and attribution unchanged | cost ignored, provider hints, Unassigned test | ✓ |
| FR-008 only assistant rows count | SQL type gate for 2.x, role gate for v1, mismatch test | ✓ (strengthened by FINDING-1's fix) |
| FR-009 synthetic fixtures, all six categories | all categories present, fixtures synthetic, msg_c pinned | ✓ |
| FR-010 README and docs describe both layouts | bullet updated originally; privacy row amended (FINDING-6); site privacy checked, no v1 tables named | ✓ |

All spec requirements verified after the fix loop; no requirement was dropped (the only removed code, the shared role-gate condition, was replaced by the layout-aware gate whose coverage the tests pin).

## Test Suite Results

| Round | Test Command | Exit Code | Failures | Status |
|-------|-------------|-----------|----------|--------|
| 1 (after fixes) | make test | 0 | 0 | passed |
| 1 (after fixes) | make test-release | 0 | 0 | passed (267 tests) |
| 2 (after doc fixes) | make test | 0 | 0 | passed |

The fix loop also ran the OpenCode-filtered suite (69 tests, all five OpenCode suites passed in every round). One non-standard filtered invocation that unioned 69 other tests into the Makefile's serial timing run saw the two load-sensitive timing tests fail; the standard `make test` passed them in every round, and those suites are untouched by this branch.

Codex's sandbox could not execute the Makefile test targets (mktemp and gitconfig writes were "Operation not permitted" in its read-only sandbox, 0 passed, 267 failed); the same targets pass in the real environment.

## Remaining Findings

No Critical or Important findings remain. The 8 remaining Minor findings (FINDING-8 to FINDING-15 except the fixed 16 and 17) and 6 Notable observations are recorded above for future cleanup; none block verification.
