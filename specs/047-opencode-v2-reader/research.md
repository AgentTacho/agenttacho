# Research: OpenCode 2.x Reader

Verified 2026-12-16 against the maintainer's four aprofile profile databases (read-only queries, key names, types and timestamps only, no content) and the local OpenCode v2.5.1 installation.

## Verified against the real databases

- **`session_message.time_updated` counts milliseconds**, like the v1 column. The `glm` profile holds values around 1797082218511 to 1797414433940, which is the 2026-12 epoch in milliseconds. The stopgap's fixture already writes `ms(...)` values into these columns, so the unit is consistent across code, fixtures and reality.
- **`time_updated` never preceded `time.completed`**: across all four profiles (glm, gpt, muse, work), every completed assistant message satisfies `time_updated >= json_extract(data, '$.time.completed')` (0 violations, 16 completed messages). OpenCode bumps `time_updated` when it completes a message. The one-hour re-read margin plus FR-004 still guard the hypothetical case where it does not, as the spec records.
- **Message types in `session_message.type`**: `assistant`, `user` and `idle` all appear (12 rows each in `glm`). Only `assistant` rows carry the tokens, model and time objects; `idle` and `user` rows produce no records (FR-008).
- **No `role` key in 2.x `data`**: `json_extract(data, '$.role')` is null for all 16 assistant rows across the four profiles (12 in `glm`, 2 in `gpt`, 1 each in `muse` and `work`), so `session_message.type` alone selects the assistant rows and the shared parse applies its `role` gate to v1 rows only. The deep review of 2026-12-16 verified this against the live databases after the first implementation wrongly assumed the v1 key set.
- **No forked sessions exist locally**: all four profiles report `count(fork_session_id) = 0`. Fork copying cannot be observed on real data.
- **Tokens keys**: `tokens.output` and `tokens.reasoning` both carry values greater than zero in the real data (glm: 12 messages with output, 3 with reasoning), confirming the fields exist independently.
- **The default database** `~/.local/share/opencode/opencode.db` exists as an empty 2.x database, and the profile databases hold 1 to 12 assistant messages each, matching the brainstorm's recon.
- **In-place upgrade**: OpenCode 2.x writes the same `opencode.db` file and the v1 `message` and `session` tables are gone from it, so the layout of one file can change between refreshes (FR-003's reset rule covers it).

## Not verifiable from source

- **OpenCode 2.x is not open source**: the public `opencode-ai/opencode` repository ends at release v0.0.55 (2025-06-27) and its `internal/db/migrations` only contain the v1 schema. The v2.5.1 binary on this machine is a Go executable whose embedded migrations are not inspectable through `strings`. The brainstorm's recon (structure of the `tokens` object and `time.completed` unchanged from v1) therefore remains the primary evidence, supported by the checks above.

## Deep review addendum (2026-12-16)

- The paragraph above is outdated: the deep review found the public `anomalyco/opencode` repository, which publishes the `v2.5.1` tag the local binary reports. Its `packages/core/src/database/schema.gen.ts` defines the 2.x tables, and its `packages/core/src/database/v1-migration.bun.ts` imports v1 history into them.
- **The upstream v1 migration retains the legacy tables**: `v1-migration.bun.ts` copies `session` rows into `session_v2` and transforms `message` rows into `session_message` without any `DROP TABLE`, so a database that ran it holds both layouts' ordinary tables. AgentTacho reads such a database as v1, per the spec's clarification (a database with both layouts' tables reads as v1), and new messages written only to `session_message` would not count. None of the four local profile databases holds v1 tables, so no local upgrade ran this path. The deep review records this as a spec-evolution candidate for the maintainer, not a change this feature makes; the schema file confirms the 2.x table and column names, but not the meaning of JSON fields such as `tokens.output`.
- **`tokens.output` excluding reasoning**: cannot be confirmed from 2.x source. Decision: keep the v1 mapping (spec 006 FR-008b: reasoning is added to output when building the record), because the recon found the `tokens` object unchanged and the real data shows the same independent fields as v1. The equivalence test of FR-009 and SC-001 enforces the mapping: a 2.x fixture and an equivalent v1 fixture must produce the same records, so a semantic change would surface as a test failure the moment OpenCode's own writer disagrees.
- **Forked sessions copying parent rows**: no fork exists locally and no 2.x source is available. Decision: count every stored row once by its message id, no dedup (spec edge case and clarification session 2026-12-16). Revisit only if a fork appears in the wild with copied rows.

## Implementation findings

- The stopgap (`8c933ada`) already added the 2.x table-kind detection to `OpenCodeSource.swift` plus `OpenCode2Schema` and `makeOpenCode2Database` in `Tests/UsageCoreTests/OpenCodeSourceTests.swift`. The fixture builder currently writes `session_message` rows with empty `data` and a session whose `directory` is `/tmp/session-dir`; reading real messages needs richer fixture rows (data JSON with `time`, `tokens`, `model`, provider ids; `user` and `idle` rows; a missing session row).
- The v1 row query is `SELECT m.id, m.session_id, m.time_updated, m.data, s.directory FROM message m LEFT JOIN session s ON s.id = m.session_id` (`readRows`). The 2.x equivalent joins `session_message` to `session_v2` the same way and adds `m.type` so only `assistant` rows are selected. The `data` JSON tokens object and `time.completed` are the same as v1, but 2.x rows carry no `role` key (see above), so `session_message.type` selects the assistant rows and the shared `OpenCodeSource.parse` applies its `role` gate to v1 rows only; the provider and model move from the flat JSON keys `modelID` and `providerID` into `model.id` and `model.providerID`, so `MessageData` gains the nested `model` object for 2.x rows.
- `DatabaseState` (watermark, `idsAtWatermark`, accumulated `messages`, wildcard `stamp`) is the natural home for the detected layout: storing it per database lets the reader detect a layout change between reads and reset the state (FR-003).
- FR-004 (re-selecting messages without a completion time) is a behavior change for v1 as well: today a row whose `data` lacks `time.completed` produces no record and is only re-read while the one-hour `liveSince` window covers its `time_updated`. The fix must track incomplete message ids per database and re-examine them on every refresh until they complete, in both layouts.
- The stopgap's two special paths (quiet skip for an empty 2.x database, failed read with "not supported yet" for one with messages) are replaced by the normal read path; their tests are rewritten as the FR-005 behavior (empty reads zero, messages count).
- The README's OpenCode bullet names the v1 tables (`message`, `session`) and needs the FR-010 update; its "Agent session data" privacy row says "only from ordinary tables" and names no tables. The website's privacy section (`agenttacho.github.io`, `src/components/agenttacho/Privacy.astro`, checked 2026-12-16 against the site repository) names no OpenCode tables either, so no site copy changes (FR-010).

## Decisions

| Topic | Decision | Rationale | Alternatives |
|---|---|---|---|
| Approach | Teach `OpenCodeSource` both layouts (brainstorm A) | Smallest change; keeps one source and all shared machinery; v1 and 2.x coexist | Separate 2.x source (rejected: duplicate machinery, two sources in the UI); per-session totals (rejected: breaks windows, pace, burn rate) |
| Timestamp unit | Milliseconds, as v1 | Verified on real profiles | None needed |
| Incremental state reset | Reset on layout change per database file | An in-place upgrade can rewrite ids and `time_updated` values; a stale watermark would silently skip rows | Keep watermark (rejected: loses usage on upgrade) |
| Incomplete messages | Track ids and re-examine every refresh, both layouts | Counting must not depend on a `time_updated` bump on completion | Keep the one-hour window only (rejected: a message completing after an hour without a bump would never count) |
| Tokens mapping | v1 mapping, reasoning added to output | Recon: object unchanged; enforced by the equivalence test | Assume 2.x output includes reasoning (rejected: no evidence, would undercount v1-style rows) |
| Forks | Count rows by id, no dedup | No fork observed, no source; scoped out | Dedup rule (deferred until evidence exists) |
| Fixtures | Synthetic, extending the stopgap's builder | Constitution II and III, spec 035 FR-014; the builder already exists | Copies of real profiles (rejected: real usage data in the repo) |
