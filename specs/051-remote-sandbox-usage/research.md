# Research: Usage from Remote Sandboxes in One View

## R1: Multi-level wildcards already work

- **Decision**: no change to `WildcardExpander`. It walks every component that contains `*`, keeps at most `levelBudget` candidates per level, and caps final matches at 100 (spec 035 FR-005). FR-001 is covered by a test with two `*` levels.
- **Rationale**: `WildcardExpander.expand` iterates `components[firstWildcard...]` and lists each `*` component; its doc comment already names `~/Library/*/*/sessions`.
- **Alternatives**: a special "harvest root" setting was rejected (spec FR-001: no new kind of entry).

## R2: Where foreign working directories are detected

- **Decision**: in `ProjectResolver.resolve`, after the nearest-existing-ancestor walk. A working directory is foreign when it is missing, no `.git` is found up to `/`, and its standardized path is not the home folder or below it (whole components). The resolver returns `Project(rootPath: cwd, kind: .foreign)` and writes no fallback note. The home folder is injected (sources pass `paths.home.path`; default `NSHomeDirectory()`), so tests use a temporary home. When the nearest existing ancestor cannot be searched, the directory is not foreign and keeps today's warning.
- **Rationale**: the resolver already does the existence walk and caches per `cwd`; detection costs no extra lookup (SC-004).
- **Alternatives**: deciding foreignness from the folder the session was read from (harvested or not) was rejected: a literal additional directory can be local, and a harvested folder could hold local paths.

## R3: Repository versus plain folder

- **Decision**: add `Project.Kind` (`repository`, `folder`, `foreign`) to `Project`. `==` and `hash` keep using `rootPath` only, so breakdown grouping and existing tests are unchanged. `.repository` when a `.git` folder or a readable `.git` file was found; `.folder` for every other existing or home-internal fallback.
- **Rationale**: the matcher needs to know which projects are match targets (clarification Q1) without touching the disk again.
- **Alternatives**: a separate set of repository root paths beside `Project` was rejected because the three sources would each have to return it.

## R4: Where matching runs

- **Decision**: a pure `ForeignProjectMatcher` called in `RefreshCoordinator.performRefresh` on the gathered `records` (all sources, classifier records included) right before `aggregator.aggregate`. The coordinator keeps the matcher (its memo and its log state) between refreshes.
- **Rationale**: records store their project at index time per source (`LogIndex` merge, Codex and OpenCode sources each with their own resolver). Only the coordinator sees all three, which FR-005 and FR-007 require (same-refresh set across harnesses). Rewriting `record.project` on the gathered array leaves each source's cache untouched, so a change of the local set is reflected in the same refresh and reverted when the set changes back.
- **Alternatives**: a shared resolver across sources was rejected: it would still assign at index time, before the full local set is known.

## R5: Memo and SC-004

- **Decision**: the matcher keeps `localNames: [String: Set<String>]` (name to repository root paths) from the last run and a memo `[foreignRoot: Decision]`. When the new local name map equals the previous one, decisions are reused; otherwise the memo is cleared. Each foreign root is decided at most once per local-set change. No file system call.
- **Rationale**: SC-004 asks for no added lookups and one decision per foreign directory per set change; `ProjectResolver.lookups` proves the first.

## R6: Origin label

- **Decision**: `OriginLabel.label(entry:path:paths:)` splits the normalized entry and the matched path into components (same normalization as `WildcardExpander`) and joins, in order, the path components at the positions where the entry has `*`. Each source maps a directory with `Origin.wildcard(entry:)` to its label (OpenCode's `Location` gains the entry; it also gets a per-entry wildcard line, which it lacks today) and stamps `UsageRecord.originLabel` on the records it read there; main and literal directories give nil. The first route that named a directory wins, as `SessionDirectory.origin` already records (configuration order).
- **Rationale**: no new configuration, and the label is stable across refreshes.
- **Naming**: `UsageRecord.origin` already exists (`RecordOrigin`: session file or classifier row), so the new field is `originLabel`.

## R7: Log lines

- **Decision**:
  - Matcher summary (source name `projects`, level info): `foreign working directories: <n>, matched <m>, own project <k>`, written when n > 0 and it is the first such line since launch or the numbers changed.
  - Ambiguity note (info): `foreign project name "<name>" names <count> local repositories; sessions keep their own project`, tracked per name, written again only when the count changes.
  - Wildcard entry lines: the existing per-entry lines of the three sources gain `, origins: <a>, <b> (+N more)` with at most 10 labels that had records in the window.
- **Rationale**: FR-006, FR-010; consistent with spec 035 FR-016 lines.

## R8: Deduplication across folders

- **Decision**: none (spec FR-003, user decision on review finding I2). Docs ask harvests to keep one folder per sandbox.
