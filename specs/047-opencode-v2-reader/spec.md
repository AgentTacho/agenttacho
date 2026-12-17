# Feature Specification: OpenCode 2.x Reader

**Feature Branch** `047-opencode-v2-reader`

**Created** 2026-12-16

**Status** Draft

**Input** [Brainstorm 47](../../brainstorm/47-opencode-v2-reader.md)

## Clarifications

### Session 2026-12-16

- Q: When one database contains both layouts' ordinary tables (`message` and `session` next to `session_v2` and `session_message`), which layout wins? → A: The v1 check runs first: a database with ordinary `message` and `session` tables reads as v1 even when 2.x tables are also present, matching the stopgap's detection order.
- Q: Does the re-selection of messages without a completion time (FR-004) change v1 reading too, or only 2.x? → A: Both layouts share the rule; the dependency on a `time_updated` bump on completion exists in v1 as well.
- Q: What does the log say for an empty 2.x database once the stopgap's "nothing to read yet" and "not supported yet" lines go away? → A: The same per-database lines as an empty v1 database (zero records in window), with no layout mention.
- Q: If verification against OpenCode's source shows that a forked session copies its parent's message rows with new ids, does this feature deduplicate them? → A: No; every stored row counts once by id, a dedup rule would be its own change, and the verification result is recorded in the plan.
- Q: May the fixture databases be copies of the maintainer's real profile databases? → A: No; fixtures are synthetic, with invented paths, models and token counts (spec 035 FR-014, constitution III), mirroring only the shape found in the recon.

## User Scenarios & Testing

### User Story 1 - OpenCode 2.x usage counts toward the right budget again (Priority: P1)

The developer upgrades OpenCode to 2.x, and its messages stop counting: the refresh reports the database as unsupported and the budget silently loses a whole harness. After the update, 2.x messages count again, message by message, priced from AgentTacho's own price table and attributed exactly like v1 usage, so the budget percent, the bar and the threshold notifications reflect both harnesses with no extra setup.

**Why this priority** This restores the core promise of spec 006 User Story 1 for 2.x databases: OpenCode on `google-vertex` counts toward the Vertex budget.

**Independent Test** With a Vertex token-based account and a 2.x fixture database whose completed assistant messages carry `google-vertex` inside the current window, confirm the account's spend equals priced Claude Code usage plus priced OpenCode usage, with the per-harness split listing both.

1. **Given** a 2.x database with three completed assistant messages in the current window, **when** the refresh runs, **then** each message becomes exactly one usage record with its completion time, tokens, model and provider, and none of the three is counted twice.
2. **Given** the same messages, **when** the breakdown is expanded, **then** OpenCode usage appears in the per-harness split, the per-model rows and the per-project rows exactly as v1 usage does, using the session folder from `session_v2.directory`.
3. **Given** a 2.x message with a provider that matches no configured account (for example `enmaas`), **when** the refresh runs, **then** its tokens appear under Unassigned and count toward no account (spec 006 FR-015).
4. **Given** OpenCode records its own cost for a 2.x message, **when** the refresh runs, **then** AgentTacho ignores that value and prices the message from its own price table, overrides and imports (spec 006 FR-019, US1 scenario 4).

### User Story 2 - Databases of both layouts coexist in one refresh (Priority: P2)

The developer runs profiles that stay on OpenCode 1.x next to profiles on 2.x. Each database is read according to its own layout in the same refresh, without one version making another fail, and the incremental machinery (changed rows, deleted messages, unchanged wildcard matches, stale-on-error) keeps working for both.

**Why this priority** Mixed versions are the normal state during a migration; a reader that picks one layout globally would silently drop the other side's usage.

**Independent Test** Point the OpenCode source at a directory list with a v1 fixture database, a 2.x fixture database with messages and an empty 2.x database. Confirm all three are handled in one refresh and the union of records is correct.

1. **Given** a v1 database and a 2.x database with messages, **when** the refresh runs, **then** records from both appear, each produced by its own layout, and no database reports an error for its layout.
2. **Given** an empty 2.x database, **when** the refresh runs, **then** it reads as zero records, produces no error and no dropdown problem, exactly like an empty v1 database.
3. **Given** the incremental state of an earlier refresh, **when** messages are deleted from a 2.x database, **then** their records disappear from the next refresh like deleted v1 messages.
4. **Given** a database that cannot be opened or that the hardened read-only open refuses, **when** the refresh runs, **then** the source follows the existing stale-on-error rules (spec 006 FR-005) without affecting other databases or harnesses.

### User Story 3 - Profile databases are read through the existing wildcard directories (Priority: P3)

The developer keeps OpenCode usage in aprofile profiles such as `~/.local/share/aprofile/profiles/opencode/*/data/opencode`, each with its own 2.x database. One wildcard OpenCode directory entry covers them all, with no discovery logic and no new Settings UI.

**Why this priority** This is where the real usage lives during the transition, but it works entirely through the existing Settings entry, so it lands with the reader change and nothing else.

**Independent Test** Add `~/agent-sessions/opencode/*/data/opencode` (invented example, spec 035 FR-014) as an OpenCode additional directory, confirm every matched profile database is read under the existing spec 035 rules, including the cap of 100 matches and the unchanged-file shortcut.

1. **Given** four profile folders each with a 2.x database, **when** the wildcard entry is configured, **then** all four databases are read and their records are attributed through the session folders each database reports.
2. **Given** the wildcard entry matches more than 100 folders, **when** the refresh runs, **then** the first 100 in name order are read and the log reports the skipped rest as today (spec 035 FR-005).
3. **Given** an unchanged profile database between two refreshes, **when** the unchanged-file shortcut applies, **then** the database is not opened again and the log keeps its per-database summary line (spec 035 FR-005).

### Edge Cases

- A message row seen without a completion time (still streaming) produces no record and is examined again on every later refresh until it completes, in both layouts; once completed it produces exactly one record overall.
- `session_message.type` values other than `assistant`, for example `user` or `idle`, produce no usage record, like non-assistant v1 messages.
- A 2.x message whose `session_id` has no row in `session_v2` still counts, with no session folder, matching the v1 rule for a message whose `session` row is missing.
- Every assistant message row counts exactly once, identified by its message id. A forked session (`fork_session_id`) needs no special handling unless verification shows that OpenCode copies its parent's rows into the fork with new ids; the plan records what verification found.
- A database that is neither v1 nor 2.x, for example one where `message` and `session_v2` are both absent or not ordinary tables, fails the read as today: stale values, a diagnostic log line, no effect on other sources (spec 006 FR-005, spec 015 FR-008).
- A database that changes its layout between two refreshes, for example an OpenCode upgrade migrating a v1 database in place, is read as new: its watermark and accumulated messages reset, its records are rebuilt from what the new layout holds by the same rules as a first read, and messages the migration did not carry over stop counting.
- Whether `time_updated` can precede `time.completed` in 2.x does not change the reading rule: the existing one-hour re-read margin covers a completion that OpenCode writes without bumping `time_updated`, and the incomplete-message rule (FR-004) covers the rest.

## Requirements

### Functional Requirements

- **FR-001** Every OpenCode database MUST be opened with the existing hardened read-only open (spec 015 FR-008), and its layout, v1 or 2.x, MUST be detected per database with the existing table-kind check: v1 requires the ordinary tables `message` and `session`, 2.x requires the ordinary tables `session_v2` and `session_message`, and the v1 check runs first, so a database holding both layouts' tables reads as v1. Databases with different layouts MUST be readable in the same refresh, and `session_part` MUST never be read.
- **FR-002** A completed assistant message in a 2.x database MUST produce exactly one usage record (spec 006 FR-009) carrying: the completion time from `time.completed`; the token mapping of spec 006 FR-008b (reasoning added to output, cache read and cache write carried separately); the model from `model.id`, normalized by the existing rules (spec 006 FR-020a); the provider hint from `model.providerID`; the session folder from `session_v2.directory`, joined like the v1 `session.directory`; the session id; and the OpenCode harness marker.
- **FR-003** Reads MUST stay incremental in both layouts: rows changed since the last read MUST be selected by `time_updated` with the existing watermark and one-hour margin, a database whose detected layout changed since its last read MUST be read as new (its watermark and accumulated messages reset, so an in-place upgrade that rewrites ids or `time_updated` values loses nothing a first read would find), messages deleted since the last read MUST disappear from the accumulated state, the unchanged-file shortcut for wildcard matches MUST apply per database file (spec 035 FR-005), and a failed read MUST keep stale values under the existing rules (spec 006 FR-005).
- **FR-004** A message row without a completion time MUST produce no record and MUST be selected again on later refreshes until it completes, in both layouts, so counting MUST NOT depend on the harness bumping `time_updated` when a message completes. A message MUST produce exactly one record over its lifetime, never one per refresh.
- **FR-005** An empty 2.x database MUST read as zero records with no error and no dropdown problem, like an empty v1 database, and its per-database log lines MUST match an empty v1 database's, with no layout mention. The stopgap's "not supported yet" report MUST go away: a 2.x database with messages MUST never fail the read for being 2.x, and its messages MUST count.
- **FR-006** Usage from profile folders MUST be readable through the existing OpenCode data directories on General > Sources, including `*` wildcard entries, under the existing spec 035 rules (FR-004 to FR-006, FR-013): matching, the cap of 100, reading each matched database once by canonical path. AgentTacho MUST NOT discover aprofile folders by itself, and the OpenCode source MUST remain one source in the log, the dropdown footer and Settings; no second OpenCode source may appear.
- **FR-007** Pricing and attribution MUST stay exactly the v1 rules: OpenCode's own `cost` values MUST be ignored (spec 006 FR-019), cache writes priced at the model's cache-write price (spec 006 FR-020b), provider hints matched by the existing rules (spec 006 FR-012), records matching no account MUST land under Unassigned (spec 006 FR-015), and account matching MUST change nothing here (spec 037).
- **FR-008** Only assistant messages MUST count. `session_message.type` values `user` and `idle` MUST produce no usage record, and message content or parts MUST NOT be read from `session_part`.
- **FR-009** Tests MUST cover both layouts with synthetic fixture databases (constitution II, spec 035 FR-014): a 2.x fixture whose messages are equivalent to a v1 fixture MUST produce the same records; a mixed refresh over v1, 2.x and empty databases; an incomplete message completing later without any other change; deleted messages; a database that changes its layout between refreshes (FR-003); and the refused or unreadable database cases of spec 006 FR-005 and spec 015 FR-008.
- **FR-010** The README's OpenCode description (the "How it works" bullet and the "Agent session data" privacy row) and any docs section describing the OpenCode database MUST describe both layouts and their ordinary-table checks. The website's privacy section MUST be checked for the same wording and changed only if it names the v1 tables (constitution III).

### Key Entities

- **Database layout** A per-database property, v1 or 2.x, detected from table kinds at every read; one OpenCode source reads both.
- **Usage record** The unchanged record of spec 006 FR-007, now fed from either layout with the same fields and attribution.
- **Incremental state** The per-database watermark and accumulated messages of the existing reader, kept per database file and reset when the database's layout changes between reads.

## Success Criteria

### Measurable Outcomes

- **SC-001** A 2.x fixture database and an equivalent v1 fixture database produce the same records: same count, completion times, token totals (reasoning inside output), models, provider hints and session folders.
- **SC-002** One refresh over a v1 database with messages, a 2.x database with messages and an empty 2.x database yields the union of the two non-empty sets, no error, and no line anywhere saying OpenCode 2.x is not supported.
- **SC-003** A message that appears without a completion time and completes later, with no other database change, counts exactly once after its completion, in both layouts.
- **SC-004** Four profile fixture databases matched by one wildcard entry are all read in one refresh, each attributing its records through its own session folders, and an unchanged one is not opened on the next refresh.

## Assumptions

- The existing one-hour re-read margin stays; planning verifies against OpenCode's source that `session_message.time_updated` counts milliseconds like the v1 column and whether it can precede `time.completed`, and the margin plus FR-004 covers either ordering answer.
- Forked sessions count their own rows only, because nothing suggests OpenCode copies parent rows into forks; the plan records what verification found, and any dedup rule would need its own spec change.
- No visible UI change: the reader only feeds existing views, so no screenshot or website copy changes and the plan records "No visible UI change" (constitution V).
- Settings does not suggest the aprofile wildcard path; users who want profiles add the entry themselves (brainstorm, dropped).
- Providers `opencode` and `enmaas` need no new mapping here; they follow the existing provider-hint rules and land on a matching Other-provider account or Unassigned.
