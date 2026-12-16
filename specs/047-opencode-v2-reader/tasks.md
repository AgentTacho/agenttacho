# Tasks: OpenCode 2.x Reader

## Setup and foundations

Use the existing `UsageCore` targets. The stopgap's fixture builders (`OpenCode2Schema`, `makeOpenCode2Database` in `Tests/UsageCoreTests/OpenCodeSourceTests.swift`) are the starting point; every task writes its failing tests first and leaves `make test` runnable (constitution II, plan.md Design 6).

- [x] T001 [P] Extend the 2.x fixture builder in `Tests/UsageCoreTests/OpenCodeSourceTests.swift`: data-bearing assistant rows (the v1 assistant JSON shape with `role`, `time.completed`, `tokens` with input, output, reasoning, `cache.read`, `cache.write`, plus the nested `model.id` and `model.providerID` in place of the flat keys), `user` and `idle` rows, a session row whose `directory` is an invented path, an assistant row whose `session_id` has no `session_v2` row, and an equivalent v1 fixture builder that produces the same records from the old `message`/`session` tables. Keep the view and virtual-table hardening fixtures unchanged. Timestamps count milliseconds (research.md).

## User Story 1 - OpenCode 2.x usage counts toward the right budget again

- [x] T002 [US1] Write failing reader tests, then implement the 2.x read in `Sources/UsageCore/Logs/OpenCodeSource.swift` (FR-001, FR-002, FR-005, FR-008, FR-009): layout detection with the existing table-kind check (v1 first, so both-tables reads as v1; 2.x when `session_v2` and `session_message` are ordinary tables and `message` is absent); the row query `session_message` LEFT JOIN `session_v2` selecting only `type = 'assistant'` rows by `time_updated` with the shared watermark; `MessageData` gains the nested `model` object (`id`, `providerID`) next to the flat v1 keys; the session folder comes from `session_v2.directory`; a missing session row keeps the message with no folder. The stopgap's quiet skip and "not supported yet" failure are replaced by the normal read path, so a 2.x database with messages counts and an empty one reads zero records. Verify against the T001 equivalence: the same records as the v1 fixture (SC-001), reasoning added to output, cache read and write carried separately, OpenCode's `cost` ignored, provider `enmaas` landing Unassigned (FR-007).

Independent test: a refresh over the 2.x fixture produces exactly the same records as the equivalent v1 fixture, and no log line says OpenCode 2.x is not supported (SC-001, SC-002 partial).

## User Story 2 - Databases of both layouts coexist in one refresh

- [x] T003 [US2] Write failing tests, then implement the layout memory and reset in `Sources/UsageCore/Logs/OpenCodeSource.swift` (FR-003, FR-009): `DatabaseState` stores the detected layout per database file; when a later read detects a different layout, the whole per-database state resets (watermark, ids at the watermark, accumulated messages, incomplete ids, wildcard stamp) and the database is read as new (an in-place OpenCode upgrade loses nothing a first read would find). Deleted 2.x messages disappear from the accumulated state like v1. A mixed refresh over a v1 database, a 2.x database with messages and an empty 2.x database yields the union with no error and v1-like log lines for the empty one (SC-002). Keep the stale-on-error rules and the hardened-open refusal tests passing unchanged.
- [x] T004 [US2] Write failing tests, then implement incomplete-message tracking in `Sources/UsageCore/Logs/OpenCodeSource.swift` (FR-004, FR-009, SC-003): a selected row whose `data` lacks `time.completed` produces no record and its id joins a per-database incomplete set that every later refresh re-selects by id, whatever the watermark, until the row completes (a deleted incomplete row leaves the set), in both layouts; once completed, the message produces exactly one record. Test a message that completes without any other database change, one that completes after the one-hour margin in v1, proving counting no longer depends on a `time_updated` bump on completion, and an incomplete row deleted before it completes.

Independent test: one refresh reads v1, 2.x and empty databases together; a streaming message counts exactly once after it completes with no file change (SC-002, SC-003).

## User Story 3 - Profile databases are read through the existing wildcard directories

- [x] T005 [US3] Write failing tests in `Tests/UsageCoreTests/OpenCodeSourceTests.swift` for wildcard-matched 2.x profile databases (FR-006, SC-004): four matched profile fixture folders are all read in one refresh, each attributing through its own `session_v2.directory`; an unchanged match is not opened again (spec 035 FR-005 stamp shortcut) and keeps its summary log line; the cap of 100 matches and the canonical-path deduplication keep their existing behavior. Fix any 2.x-specific gap found; no Settings or source-list change is expected.

Independent test: add a wildcard entry matching four fixture profile folders; all four count, and the unchanged one is skipped on the next refresh (SC-004).

## Cross-cutting work

- [x] T006 [P] Update the README OpenCode bullet in `README.md` ("How it works") to describe both layouts' ordinary tables and the per-database detection (FR-010). Confirm the "Agent session data" privacy row and the website's privacy section name no v1 tables and stay unchanged; record the check in the pull request description.
- [x] T007 Run `make test` and `make test-release` from the app worktree, then the quickstart checks in `specs/047-opencode-v2-reader/quickstart.md` that need no live OpenCode. Record what was run.
  - Ran: `make test` (2884 tests in 309 suites, plus the 79 and 10 test runs, all passing) and `make test-release` (267 release-script tests passed, 0 failed), both from the app worktree with exit 0.
  - Quickstart check 1 covered by both runs; check 5 verified: the README "How it works" OpenCode bullet names the v1 tables `message`/`session` and the 2.x tables `session_v2`/`session_message`, the per-file detection and the reads-as-v1 rule.
  - Quickstart checks 2 to 4 need live OpenCode 2.x profiles and were not run; their behavior is covered by the synthetic tests (`mixedRefreshReadsBothLayoutsAndAnEmptyTwoX`, `incompleteMessageCountsOnceCompleted` and friends).

## Dependencies and interfaces

- T001 provides every fixture the later tasks test against. T002 builds the read path on it; T003 and T004 extend the same file and depend on T002; T005 depends on T002 and exercises T003's state handling. T006 is independent of the code tasks and can run in parallel from T002 on. T007 runs last.
- `DatabaseState` gains the detected `layout` and the incomplete id set beside the existing watermark, `idsAtWatermark`, accumulated messages and wildcard stamp. A layout change resets all of them (FR-003).
- The 2.x row query reuses the v1 row shape (`id`, `session_id`, `time_updated`, `data`, `directory`) plus the `type` column, so `MessageData.parse` stays the single JSON entry point; only the nested `model` object is new (contracts/opencode-2x-database.md).
- No public interface of `OpenCodeSource` changes; `collect(context:)` keeps its contract (spec 006 FR-001 to FR-005, spec 015 FR-008).
