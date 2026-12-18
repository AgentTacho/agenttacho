# Implementation Plan: Subagent Profile Inheritance

**Branch**: `048-subagent-profile-inheritance` | **Date**: 2026-12-17 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `specs/048-subagent-profile-inheritance/spec.md`

## Summary

A Claude Code subagent session file whose own shape lines name no configured directory takes the profile of its parent session file, so its records attribute through the profile step exactly like the parent's instead of falling through to the rule step, where the Vertex kind claims every `req_vrtx_` record. The log index derives the parent from the canonical path, tracks the inherited profile per entry, and reconciles subagent files against their parents at the end of every refresh, re-reading within the same refresh when the parent's profile appeared or changed. The refresh log line gains an "inherited" count. The attributor, the session kinds, the match rules, the configuration and the UI stay unchanged.

## Technical Context

**Language/Version**: Swift (tools version 5.10, as in `Package.swift`), macOS

**Primary Dependencies**: SwiftUI, Foundation; Swift Testing for tests. No new dependency.

**Storage**: the in-memory log index (`LogIndex`) only. `~/.config/agenttacho/config.json` is unchanged; the feature adds no configuration key.

**Testing**: `make test` (UsageCoreTests, DemoModeTests), `make test-release` (shell tests); never `swift build` directly (constitution IV).

**Target Platform**: macOS menu bar app.

**Project Type**: desktop app with a logic library (`UsageCore`) and a thin SwiftUI layer (`Sources/AgentTacho`).

**Performance Goals**: an unchanged subagent file whose parent's profile is unchanged is not read again (extends spec 039's incremental-read property); the reconcile pass re-reads only files whose inherited profile actually differs from their parent's, and a refresh runs it at most three rounds.

**Constraints**: read-only access to agent files (constitution III); nothing of a shape line but the matched directory is kept (spec 037 FR-004, spec 048 FR-005); the parent linkage derives from paths only, never from file content (spec 048 FR-001).

**Scale/Scope**: 92 `subagents` folders in the maintainer's history today, all flat; a few thousand session files per refresh; a handful of accounts and configured Claude Code directories.

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status | How |
|---|---|---|
| I. Issue first, specs recommended | Pass | Spec 048 from brainstorm 48, maintainer's own change. |
| II. Test-first, logic in UsageCore | Pass | Parent derivation (`SessionProfile`), inheritance and reconcile (`LogIndex`) live in UsageCore with tests first; the attributor, the SwiftUI layer and the demo mode are untouched; doc comments cite `spec 048 FR-xxx`. |
| III. Read-only, private by default | Pass | Still only reads what spec 037 already reads; nothing new is kept, logged or displayed (FR-005). No credential or network change, so the README's "Agent session data" row and the website's privacy section stay; the profile sentence in README and `docs/configuration.md` gains one clause about subagent inheritance. |
| IV. One build entry point | Pass | Only `make test` and `make test-release`. |
| V. Screenshots and website | Pass | See the one-liner below; no shot and no site change. |

Post-design re-check: unchanged, no violations, no complexity tracking needed.

## Screenshots and website

No visible UI change: attribution internals and one diagnostic log line only; the demo usage bypasses the attributor (`DemoSources.swift`), so no demo scenario, shot or website copy change.

## Project Structure

### Documentation (this feature)

```text
specs/048-subagent-profile-inheritance/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   └── diagnostic-log.md
└── tasks.md             # /speckit-tasks
```

### Source Code (repository root)

```text
Sources/UsageCore/Logs/
├── SessionProfile.swift        # parentSessionPath(of:) (FR-001): path rule, no content read
├── LogIndex.swift              # ReadJob.inheritedProfile, FileIndexEntry.inheritedProfile,
│                               # effective record profile (FR-002), reconcile pass (FR-003),
│                               # LogIndexStats.filesWithInheritedProfile (FR-004)
└── SessionLogSource.swift      # stats line gains "inherited %ld" (FR-004)
Sources/UsageCore/Config/
└── SessionKind.swift           # doc comment of claudeCodeOtherProvider cites the corrected
                                # gateway premise (spec 048 Background) beside research R9
Sources/AgentTacho/             # unchanged
Tests/UsageCoreTests/
├── LogIndexTests.swift         # inheritance, own-wins, late parent, reconcile, read counts
├── SessionProfileTests.swift   # parentSessionPath cases (FR-001)
└── AttributionTests.swift      # unchanged expectations stay green (FR-006 regression net)
README.md                       # one clause in the Claude Code paragraph
docs/configuration.md           # one sentence in the profile paragraph, new log count
```

**Structure Decision**: existing layout; the derivation fits `SessionProfile.swift` and the index state fits `LogIndex.swift`, no new file or target.

## Design

### Parent derivation (FR-001; research R1)

`SessionProfile.parentSessionPath(of:) -> String?` takes a canonical path and returns nil unless the path contains a `/subagents/` segment; the parent is the `<session-id>.jsonl` beside the first (outermost) such segment: everything before the first `/subagents/` is `<dir>/<session-id>`, the parent is `<dir>/<session-id>.jsonl`. A pure string operation: no filesystem access, so a missing parent is simply never found in the index. Entries are keyed by canonical path and the scanner dedups shared `projects` trees, so a file reachable through several configured directories has one spelling. The `.meta.json` files beside the agent files are skipped by the scanner's `.jsonl` filter and never reach the index.

### Effective profile of a record (FR-002; research R2, R4)

`ReadJob` gains `inheritedProfile: String?`, set in phase 1 from the parent entry's `profile` (`entries[parentSessionPath]?.profile`), nil for every file that is not below a `subagents` folder. In `LogIndex.read`, a record's profile is the own-line profile in effect, else the inherited value: `current` keeps tracking only own-line detections exactly as today, and the collected record takes `current ?? job.inheritedProfile`. The backfill and re-read when a first own directory appears late keep their own-line meaning: a subagent file that only inherits sets no `first`, so it never triggers `namedLate`, and when an own directory does appear after records were collected, those records take that directory (own wins retroactively, spec 037 FR-001), replacing the inherited value they carried. `FileIndexEntry.profile` keeps its meaning (own lines only) and gains `inheritedProfile: String?`: what the file's records were attributed with, nil when the file named a directory itself or has no parent profile. The attributor is unchanged: `accountId(for:...)` receives the effective value through the existing `profileDirectory` argument, so an inherited profile claims main and additional directories and restricts the rule step exactly as a named one (spec 037 FR-003 step 1).

### Reconcile pass (FR-003; research R3)

After the late pass of `update` (which already re-reads parents that named their first profile late), a bounded loop runs at most three rounds:

1. For every entry `E` with `E.profile == nil` (own lines named nothing) and a derived parent `P`, the desired value is `entries[P]?.profile` (nil when the parent entry is absent: pruned, missing or reset).
2. When the desired value differs from `E.inheritedProfile`, `E` is evicted and re-read from offset 0 with `inheritedProfile` set to the desired value, in the same refresh.
3. A round that changed no entry ends the loop.

Files whose own lines named a directory never enter the comparison (spec 048 FR-003 last sentence), so they are never re-read over a parent difference. The existing candidate-key re-read rules evict and re-read parents whose profile a configuration change can move; the reconcile pass then follows the parent's new profile in the same refresh, which extends spec 037 FR-001's re-determination rule to inherited profiles. The attribution fingerprint is unchanged (no new rule input), and a rule change still resets the whole index.

### Diagnostics (FR-004; contracts/diagnostic-log.md)

`LogIndexStats` gains `filesWithInheritedProfile`, counted per refresh over the files read: a file whose own lines named a directory counts as named, one whose profile came from the parent counts as inherited, and one with neither counts as none; the three buckets are disjoint. `SessionLogSource.statsLine` prints `profile named %ld, inherited %ld, none %ld`. The "none" count keeps its format-change meaning from spec 037 FR-012: when Claude Code's shape lines stop naming directories anywhere, parents and subagent files both fall into "none" and the count rises.

### Docs

`README.md`'s Claude Code paragraph gains one clause after the profile sentence: subagent session files under `<session-id>/subagents/` take the profile of their parent session file when their own lines name none. `docs/configuration.md`'s profile paragraph gains the same sentence and the new log count. `SessionKind.swift`'s `claudeCodeOtherProvider` comment keeps its research R9 citation and names the corrected premise with a pointer to spec 048's Background. No website change.

## Complexity Tracking

None.
