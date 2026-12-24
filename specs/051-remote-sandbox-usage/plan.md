# Implementation Plan: Usage from Remote Sandboxes in One View

**Branch**: `051-remote-sandbox-usage` | **Date**: 2026-12-24 | **Spec**: [spec.md](spec.md)

**Input**: Feature specification from `/specs/051-remote-sandbox-usage/spec.md`

## Summary

Harvested sandbox folders already count through spec 035's additional session directories, and multi-level `*` entries already expand (the expander walks every `*` level). What is new:

1. `ProjectResolver` tells three kinds of project apart: a **repository** (git root found), a plain **folder**, and a **foreign** working directory (missing on this Mac, no repository found, outside the home folder). Foreign directories write no per-directory fallback note.
2. A pure **foreign project matcher** in `UsageCore` runs once per refresh in `RefreshCoordinator`, after the records of all sources are gathered and before aggregation. It collects the names of repository projects of non-foreign records and moves each foreign record to the local repository its deepest matching folder name names, when that name names exactly one. It memoizes per foreign directory and is recomputed only when the set of local repository names changes, and it writes one summary line plus per-name ambiguity notes.
3. Records read from a folder that a wildcard entry matched carry an **origin label** (the folder names the entry's `*` segments matched, joined with `/`), set by the three session sources from `SessionDirectory.Origin.wildcard(entry:)`. The existing per-entry wildcard log lines name the labels with records. Nothing in the UI shows it.
4. README and `docs/configuration.md` describe feeding sessions from other machines and the matching rule.

## Technical Context

**Language/Version**: Swift 5.9 (Swift Package, macOS 14+)

**Primary Dependencies**: Foundation only (no new dependency)

**Storage**: N/A (records are rebuilt from session files; no persisted record store)

**Testing**: XCTest in `Tests/UsageCoreTests`, run through `make test` and `make test-release` (constitution IV)

**Target Platform**: macOS 14 or newer, Apple Silicon

**Project Type**: desktop app (menu bar) with logic in the `UsageCore` library

**Performance Goals**: matching adds no file system access (SC-004); work is linear in distinct foreign working directories, memoized across refreshes

**Constraints**: read-only, no tool runs, no network (constitution III, FR-011); totals per account and day unchanged by matching (FR-007, SC-002)

**Scale/Scope**: tens of harvested sandbox folders, hundreds of distinct foreign working directories, tens of local repositories

## Constitution Check

*GATE: Must pass before Phase 0 research. Re-check after Phase 1 design.*

| Principle | Status |
|---|---|
| I. Issue first, specs recommended | Pass: maintainer's own feature with spec 051 from brainstorm 52. |
| II. Test-first, logic in UsageCore | Pass: resolver kinds, matcher, origin labels and log lines live in `UsageCore` with tests written first; `Sources/AgentTacho` is not touched. |
| III. Read-only, private by default | Pass: no new file, credential, tool or network access; matching compares folder names already in records. The README "Security and privacy" text stays true; no wording change is planned there, so the website privacy section needs no change. Docs and tests use invented names (FR-013). |
| IV. One build entry point | Pass: `make test`, `make test-release` only. |
| V. Screenshots and website follow the UI | Pass: no visible UI change (below). |

Post-design re-check: unchanged, all pass.

## Screenshots and website

No visible UI change: the dropdown, Settings and notifications look the same; only which project row a remote record counts in changes, and the demo build has no foreign records.

## Project Structure

### Documentation (this feature)

```text
specs/051-remote-sandbox-usage/
├── plan.md
├── research.md
├── data-model.md
├── quickstart.md
├── contracts/
│   └── project-matching.md
└── tasks.md            (speckit-tasks)
```

### Source Code (repository root)

```text
Sources/UsageCore/Logs/
├── ProjectResolver.swift        Project.kind; foreign detection; no note for foreign
├── ForeignProjectMatcher.swift  NEW: pure matcher with memo and log lines
├── OriginLabel.swift            NEW: label from wildcard entry and matched path
├── UsageRecord.swift            UsageRecord.originLabel
├── LogIndex.swift               set originLabel per file's directory
├── SessionLogSource.swift       pass labels; wildcard line names labels
├── CodexSessionSource.swift     set originLabel per home; wildcard line names labels
└── OpenCodeSource.swift         set originLabel per location; wildcard line names labels
Sources/UsageCore/Snapshot/
└── RefreshCoordinator.swift     run matcher before aggregate; keep its memo

Tests/UsageCoreTests/
├── ProjectResolverForeignTests.swift
├── ForeignProjectMatcherTests.swift
├── OriginLabelTests.swift
└── RemoteSandboxUsageTests.swift   (end to end over a temporary home with harvested folders)

README.md, docs/configuration.md
```

**Structure Decision**: existing single Swift package; all logic in `UsageCore` (constitution II).

## Complexity Tracking

No violations to justify.
