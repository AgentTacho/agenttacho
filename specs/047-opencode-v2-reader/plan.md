# Implementation Plan: OpenCode 2.x Reader

**Branch** `047-opencode-v2-reader`

**Date** 2026-12-16

**Spec** [spec.md](spec.md)

## Summary

Teach the existing `OpenCodeSource` to read the OpenCode 2.x database layout (`session_v2`, `session_message`) next to the v1 layout (`message`, `session`), detected per database in one refresh. Each completed 2.x assistant message becomes the same usage record as v1 through the unchanged pricing and attribution machinery. The stopgap's "not supported yet" report goes away, and messages without a completion time are re-selected until they complete, in both layouts.

## Global Constraints

The hardened read-only open (spec 015 FR-008), the incremental machinery (watermark, one-hour margin, deleted-message pruning), the unchanged-file shortcut for wildcard matches (spec 035 FR-005), stale-on-error (spec 006 FR-005), pricing from AgentTacho's own table (spec 006 FR-019) and attribution (spec 006 FR-012, FR-015) MUST keep their behavior. One OpenCode source remains in the log, dropdown footer and Settings. `session_part` is never read, and OpenCode's credential files are never opened.

## Technical Context

| Area | Project choice |
| --- | --- |
| Language and platform | Swift with the SQLite3 C API through the existing reader, on the repository's supported macOS versions |
| Logic | `Sources/UsageCore/Logs/OpenCodeSource.swift` only; no UI layer changes |
| Data | `opencode.db` in the v1 and 2.x layouts, ms timestamps, existing data directory configuration |
| Verification | `make test` and `make test-release`, Swift Testing with synthetic fixture databases |
| Scope | The OpenCode source. Pricing, matching, accounts, views and Settings are untouched. |

## Constitution Check

- I. The spec and tests stay in the feature worktree for review; AI assistance is attributed at commit time.
- II. Tests first in `UsageCore`; doc comments cite spec 047 requirement ids alongside the ones they supersede.
- III. The reader only opens the database files it already opens, read-only, never credentials. Fixtures are synthetic, with invented paths, models and token counts (spec 035 FR-014). The README privacy wording stays true for both layouts.
- IV. All builds and tests go through the Makefile.
- V. No visible UI change (see below); the README wording update rides along with the app pull request.

## Project Structure

- `Sources/UsageCore/Logs/OpenCodeSource.swift` holds the layout detection, the per-layout row query, the shared `MessageData` parsing, the incomplete-message tracking and the per-database layout memory in `DatabaseState`.
- `Tests/UsageCoreTests/OpenCodeSourceTests.swift` extends the stopgap's `OpenCode2Schema` and `makeOpenCode2Database` fixtures and rewrites the stopgap's tests into the FR-005 behavior.
- `README.md` updates the OpenCode bullet in "How it works" to describe both layouts and their ordinary-table checks. The "Agent session data" privacy row already says "only from ordinary tables" and stays as is; `docs/configuration.md` and `docs/accounts-and-budgets.md` describe accounts and matching, not the database layout, and stay as is.

## Design

1. **Layout detection (FR-001).** Keep the stopgap's table-kind probe as the single detection point: v1 wins when `message` and `session` are ordinary tables (checked first, matching today's order); 2.x is detected when `message` is absent and `session_v2` and `session_message` are ordinary tables. Store the detected layout in `DatabaseState` so a later read can compare and reset on a change (FR-003). A database matching neither layout fails as today.
2. **Row selection (FR-002, FR-008).** Read 2.x rows with `SELECT m.id, m.session_id, m.time_updated, m.data, s.directory FROM session_message m LEFT JOIN session_v2 s ON s.id = m.session_id` plus the `type` column, selecting only `type = 'assistant'` rows and reusing the v1 watermark, `idsAtWatermark` and `liveSince` machinery unchanged. The `data` JSON keys are the same as v1 except `model.id` and `model.providerID` replace the flat `modelID` and `providerID`, so `MessageData` gains an optional nested `model` object and keeps the flat keys for v1 rows.
3. **Incomplete messages (FR-004).** A selected row whose `data` has no `time.completed` produces no record and its id joins a per-database set of incomplete ids that every later refresh re-selects by id, whatever the watermark, until the row completes; a deleted incomplete row leaves the set. Once completed, the normal exactly-once accounting applies, in both layouts. This replaces the current reliance on a `time_updated` bump for completion (the one-hour read margin matters only until the first read sets the watermark) and is a deliberate v1 behavior change covered by new tests.
4. **Layout change reset (FR-003).** When a database's detected layout differs from the one stored in its state, discard the whole per-database state (watermark, `idsAtWatermark`, accumulated messages, incomplete ids, wildcard stamp) and read it as new, so an in-place OpenCode upgrade that rewrites ids or `time_updated` values loses nothing a first read would find.
5. **Stopgap removal (FR-005).** The empty-2.x quiet skip and the "not supported yet" failure become the normal read path: an empty 2.x database reads zero records with the same log lines as an empty v1 database, and a 2.x database with messages counts. Rewrite the stopgap's tests accordingly and keep its view/virtual-table hardening tests unchanged.
6. **Fixtures (FR-009).** Extend `OpenCode2Schema`'s builder with data-bearing assistant rows (time, tokens with reasoning and cache, model with id and providerID), `user` and `idle` rows, a session without a matching `session_v2` row, and equivalent v1 fixtures so the SC-001 equivalence, mixed-refresh, empty, incomplete, deleted, layout-change and refusal cases all have synthetic databases to run against.
7. **Docs (FR-010).** Update the README OpenCode bullet to name both layouts' ordinary tables and the per-database detection. Check the website privacy section; it names no tables and needs no change (verified in [research.md](research.md)).

## Screenshots and website

No visible UI change: the reader only feeds existing views, so no screenshot, demo scenario or website copy changes. The README wording update is documentation, not a visible change.

## Post-design constitution check

The design keeps every existing boundary: the read-only hardened open, the Makefile entry points, the single OpenCode source, and the unchanged pricing and attribution paths. Every behavioral decision (detection order, reset rule, incomplete tracking) is testable in `UsageCore` against synthetic fixtures. No constitution violation needs justification, so the complexity table stays empty.
