# Brainstorm: OpenCode 2.x reader

**Date:** 2026-12-16
**Status:** active
**Issue:** https://github.com/AgentTacho/agenttacho/issues/15

## Problem Framing

OpenCode 2.x (seen with v2.4.4 and v2.5.1) replaced the layout of `opencode.db`. The `message` and `session` tables are gone; sessions now live in `session_v2`, messages in `session_message` and message parts in `session_part`. AgentTacho's OpenCode reader (spec 006, `OpenCodeSource`) only knows the old layout, so OpenCode usage no longer counts toward budgets, which breaks the promise of spec 006 User Story 1 (OpenCode on `google-vertex` counts toward the Vertex budget).

The stopgap on `main` (`8c933ada`, issue #15) only makes an empty 2.x database quiet and reports one with messages as "not supported yet". It reads nothing.

On the maintainer's Mac the default database is empty, but the real OpenCode usage sits in four aprofile profiles (`glm`, `work`, `gpt`, `muse`), each with its own 2.x `opencode.db` holding 3 to 36 messages written on 2026-12-16. AgentTacho does not read these folders today.

**Success:** OpenCode 2.x usage counts again, message by message, priced and attributed exactly like v1 usage and in the right budget windows, from the default directory and from configured extra (wildcard) directories, next to databases that still use the v1 layout.

**Non-goals:** reading OpenCode's own cost; discovering aprofile folders automatically; reading message content from `session_part`.

**Anti-goals (a failure even if it technically works):** counting a session's whole usage at one moment, which breaks budget windows, pace and burn rate; weakening the read-only safety of spec 015 FR-008; showing two OpenCode sources in the log or Settings for one harness.

## What 2.x stores (recon, 2026-12-16)

Read from the `glm` profile, key names and types only, no content:

- `session_message.type` is `user`, `assistant` or `idle`. Assistant `data` keys: `agent`, `content`, `cost`, `finish`, `model` (`id`, `providerID`, `variant`), `native`, `rawFinish`, `snapshot`, `time` (`created`, `firstToken`, `streamed`, `completed`), `tokens` (`input`, `output`, `reasoning`, `cache.read`, `cache.write`).
- `session_part.type` is `text` or `reasoning`: message content, not needed for usage.
- `session_v2` holds `directory` (not null), per-session totals (`cost`, `tokens_*`), `model`, `agent`, `fork_session_id`, `fork_boundary` and timestamps.
- Providers seen in the profiles: `opencode`, `enmaas`.

Compared with v1, the `tokens` object and `time.completed` are unchanged. Model and provider moved from the flat `modelID` and `providerID` into `model.id` and `model.providerID`, and the session folder now comes from `session_v2.directory` instead of `session.directory`.

## Approaches Considered

### A: Teach the existing reader the 2.x layout

Each database is checked for its layout (v1 or 2.x) with the existing table-kind check. A 2.x database is read from its assistant rows in `session_message`, joined to `session_v2` for the session folder, and parsed into the same usage record as v1.

- Pros: smallest change, because the per-message data barely changed. Keeps one source and all shared machinery: incremental reads on `time_updated`, pruning of deleted messages, the unchanged-file shortcut for wildcard matches (spec 035 FR-005), the read-only hardening (spec 015 FR-008), attribution and pricing. v1 and 2.x databases coexist, which matters when profiles run different OpenCode versions.
- Cons: the reader carries two layouts until v1 databases disappear; tests need fixtures for both.

### B: A separate 2.x source next to the v1 source

- Pros: clean separation; the v1 reader stays untouched.
- Cons: duplicates the incremental-read and safety machinery, and the log, the dropdown footer and Settings would show two OpenCode sources for one harness.

### C: Count from the per-session totals in `session_v2`

- Pros: one simple query, no message JSON.
- Cons: no per-message times, so a session crossing a budget window's start counts wholly in one window, and pace and burn rate go wrong; a model or provider switch inside a session is invisible.

### Dropped

- Calling OpenCode's own CLI to export usage: slow, depends on the CLI being installed, and AgentTacho only reads files.
- Discovering aprofile profile folders automatically (my call): the spec 035 wildcard OpenCode directory already covers them with one Settings entry, and discovery would tie AgentTacho to another tool's folder layout.

## Decision

Approach A: teach the existing `OpenCodeSource` to read the 2.x layout next to v1, chosen by the maintainer on 2026-12-16.

## Key Requirements

- Per database, detect the v1 or 2.x layout with the existing table-kind check (spec 015 FR-008) and read accordingly. Both layouts can be read in the same refresh.
- A completed 2.x assistant message becomes one usage record with: completion time from `time.completed`, the same token mapping as v1, `model.id` as the model, `model.providerID` as the provider hint, the session folder from `session_v2.directory`, and the session id.
- Same behavior as v1 for incremental reads, deleted messages, the unchanged-file shortcut, stale-on-error, pricing from AgentTacho's own table (OpenCode's `cost` ignored, spec 006 US1 scenario 4) and attribution.
- An empty 2.x database reads as zero records; the stopgap's "not supported yet" report goes away.
- From the idea inbox (`opencode-completion-dependency`): a message seen without `time.completed` is selected again on later refreshes until it completes, so counting no longer depends on OpenCode bumping `time_updated` on completion.
- Profiles are read through the existing spec 035 wildcard OpenCode directories, for example `~/.local/share/aprofile/profiles/opencode/*/data/opencode` (my call, see Dropped).
- No visible UI change and no screenshot change expected (my call: the reader only feeds existing views).
- Logic in UsageCore with tests first, using 2.x fixture databases (constitution II).

## Open Questions

- From the idea inbox (`opencode-update-invariant`): can `time_updated` be earlier than `time.completed` in 2.x? Verify against OpenCode's source, or keep the one-hour read margin as a documented choice.
- Do forked sessions (`fork_session_id`, `fork_boundary`) copy their parent's messages, which would count twice like the copied parent burst in forked Codex files?
- Does 2.x `tokens.output` exclude reasoning as v1 did (v1 adds `reasoning` to output when building the record)?
- What do `model.variant`, `native` and the `idle` messages mean for usage, if anything?
- Providers `opencode` and `enmaas` need an account mapping and prices; does that belong here or to account matching (spec 037)?
- Should Settings suggest the aprofile wildcard path when it finds profile databases?
