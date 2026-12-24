# Review Guide: Usage from Remote Sandboxes in One View

**Generated**: 2026-12-24 | **Spec**: [spec.md](spec.md)

## Why This Change

Sessions also run in OpenShell sandboxes on a remote host. An external harvest tool copies their session folders to this Mac, and spec 035 already lets an account read such folders as additional session directories. Their working directories, though, name paths on the remote machine (`/sandbox/agenttacho/src`) that do not exist here, so AgentTacho cannot find the repository and shows each one as a project of its own. Every repository worked on in both places is split into two or more rows, and the per-project breakdown stops saying where the tokens go.

## What Changes

A harvested session whose working directory is foreign (missing on this Mac, no repository found, outside the home folder) now counts for the local repository whose folder name appears in its path, so a repository shows as one row with local and remote usage summed. Foreign working directories no longer write one "project fallback ... directory not found" line each; a refresh writes one summary line instead, plus a note per ambiguous name. Records read through a wildcard entry carry an origin label (for example `hostA/main`) that only the diagnostic log shows. Totals per account and per day do not change, and nothing visible in the dropdown, Settings or notifications changes. README and `docs/configuration.md` describe how to feed sessions from other machines. No breaking change and no new setting.

## How It Works

- **Project kinds** (`ProjectResolver.swift`): `Project` gains `kind` (`repository`, `folder`, `foreign`). Equality and hashing stay on `rootPath`, so grouping and existing comparisons are unchanged. The resolver gets an injectable home folder and returns `.foreign` without a fallback note when its existing ancestor walk found no repository, the directory is missing and it lies outside home by whole path components. No extra file system call.
- **Matcher** (new `ForeignProjectMatcher.swift`): a pure struct run once per refresh in `RefreshCoordinator`, on the records of all sources (classifier records included) right before `aggregator.aggregate`. It collects repository names from non-foreign records, walks each foreign root's folder names from deepest to shallowest, and the first name that names any local repository decides: exactly one match moves the record, two or more keep it in its own project and log the ambiguity. It keeps a memo per foreign root and clears it only when the name-to-roots map changes. Rewriting happens on the coordinator's gathered array, so the sources' caches keep the original project and a vanished local repository releases its matched records in the same refresh.
- **Origin labels** (new `OriginLabel.swift`, `UsageRecord.originLabel`): the folder names at the entry's `*` positions, joined by `/`. Claude Code (`LogIndex`, `SessionLogSource`), Codex and OpenCode stamp them per directory; the per-entry wildcard log lines gain `, origins: ...` (at most 10 names).
- **Wildcards**: multi-level `*` entries already expand in `WildcardExpander`; the plan adds a test for the cap with two levels and changes code only if it fails.

## When It Applies

**Applies when**:
- A session's recorded working directory is missing on this Mac, has no repository above it and lies outside the home folder, for every harness (Claude Code, Codex, OpenCode) and in every account, group and Unassigned breakdown.
- A session folder was reached through a wildcard entry (origin label).

**Does not apply when**:
- The working directory is inside the home folder: a missing one there is a deleted local folder, as today (a remote Mac with the same home path is a documented limitation).
- The working directory exists on this Mac, or a repository is found around it.
- The only same-named local project is a plain folder without git: plain folders are never match targets.
- Records reach AgentTacho through two harvested folders: no cross-folder deduplication; the docs ask for one folder per sandbox.
- Explicit project mapping, a per-machine view or filter, and the harvest tool itself are out of scope.

## Key Decisions

1. **Match by folder name, deepest name that names any local repository decides.** Alternatives: explicit mapping in Settings (deferred until name matching proves insufficient), trying shallower names after an ambiguous deeper one (rejected, it guesses). Accepted cost: a common name such as `src`, or a local repository named `sandbox`, can attract remote sessions; documented.
2. **Only repositories are targets.** A plain folder such as `~/scratch/agenttacho` would otherwise pull remote sessions into an unrelated row.
3. **Foreignness is decided from the path, not from where the file was read.** A literal additional directory can be local, and a harvested folder can contain local paths.
4. **Matching runs in `RefreshCoordinator`, not in the sources.** Only the coordinator sees all three harnesses in the same refresh, which the first-refresh guarantee (US1 scenario 6) needs; a shared resolver would still assign projects before the full local set is known.
5. **`Project` equality ignores `kind`.** Keeps the breakdown grouping and the existing tests stable; `kind` is read only by the matcher.
6. **The label field is `originLabel`,** because `UsageRecord.origin` already means session file or classifier row.
7. **No cross-folder deduplication** (user decision): restored backups under a new sandbox name count twice, and the docs say so.

## Areas Needing Attention

- **Existing fallback-note tests.** Several tests in `LogIndexTests` use `/nonexistent/...` and two in `ProjectResolverTests` use temporary folders under `/var/folders`, all outside the home folder. With the new rule these become foreign and lose their note, so the tests need missing paths inside an injected home (or a resolver built with that home). Check that they were adapted and not weakened.
- **Search permission case.** A missing directory outside home whose nearest existing ancestor cannot be searched is not known to be missing. Check whether it still writes today's warning or silently becomes foreign.
- **Home folder source.** The resolver defaults to `NSHomeDirectory()` while the rest of the code uses `Paths.home`. Check that they agree, and that tests with `Paths(home:)` get the same home in the resolver.
- **OpenCode wildcard line.** Claude Code and Codex already log one line per wildcard entry; OpenCode logs only listing and cap messages, and its `Location` knows only `isWildcardMatch`, not the entry. The origins suffix there needs a new line and the entry on the location.
- **Claude Code wildcard line timing.** `SessionLogSource` writes its wildcard line before the records are known; naming the labels that had records means writing it after the index update.
- **Memo correctness.** Decisions must be recomputed when a name's set of root paths changes, not only when names appear or disappear.
- **Totals invariance.** The matcher must only replace `project`; any filtering or duplication would break SC-002.
- **Accepted risks of name matching:** common names (`src`), a local repository named `sandbox`, `home` or `dev`, deleted or unmounted local folders outside home that now match by name. All documented, none guarded in code.

## Open Questions

- How the search permission case should be classified (keep the warning or treat as foreign) is not stated in the spec or plan.
- SC-004 asks for "at most one match per foreign directory per change of the local set, verified in tests"; the matcher contract exposes no counter to assert this on.

## Review Checklist

- [ ] Key decisions are justified
- [ ] Breaking changes are documented with migration guidance
- [ ] Scope matches the stated boundaries
- [ ] Success criteria are achievable
- [ ] No unstated assumptions
- [ ] Docs, tests and log examples use invented names and paths only (FR-013)
- [ ] README "Security and privacy" stays true without a wording change (no website change needed)
- [ ] Account and daily totals are identical with and without matching (SC-002)

---

<!-- Code phase sections are appended below this line by the phase-manager command -->
