# Feature Specification: Usage from Remote Sandboxes in One View

**Feature Branch**: `051-remote-sandbox-usage`

**Created**: 2026-12-24

**Status**: Draft

**Input**: User description: "Brainstorm 52 (remote sandbox usage): AgentTacho's breakdowns per model, project and harness include sessions that ran in OpenShell sandboxes on another machine, delivered as files by an external harvest tool, as if they had run on this Mac."

## Context

Sessions run on this Mac and in OpenShell sandboxes on a remote host. The plan limit bars already include remote usage, because they come from the provider's service for the login. Everything AgentTacho derives from session logs does not: token and cost estimates, token-based accounts, group and profile attribution, and the per-project breakdown.

Getting the session files out of a sandbox is the job of an external harvest tool (out of scope here). It copies each sandbox's agent folders to this Mac, one folder per machine and sandbox, keeps session logs add-only (so Claude Code's 30 day pruning and sandbox deletion do not erase them), excludes credential files and snapshots OpenCode's database. Spec 035 already lets every account list additional session directories with `*` wildcards, read-only.

What is missing is that a harvested session counts for the right project. A session's working directory names a path on the machine where it ran (`/sandbox/agenttacho/src`). That path does not exist on this Mac, so today AgentTacho cannot find its repository and shows it as a project of its own, next to the local `agenttacho`. The per-project breakdown then no longer says where tokens go, which is the failure this feature must avoid.

## Clarifications

### Session 2026-12-24

- Q: Which local projects may a foreign working directory be matched to, repositories only or also plain folders that a session ran in outside any repository? → A: Repositories only. A plain-folder project (a session started in `~`, `/tmp` or a folder without git) is never a match target, which keeps common folder names from pulling remote sessions into unrelated rows.
- Q: Should every foreign working directory still write its own "project fallback ... directory not found" line to the diagnostic log, as a missing local directory does today? → A: No. Foreign working directories write no per-directory fallback note; a refresh that sees foreign working directories writes one summary line (the first after launch, then only when its numbers change) with the number of foreign directories, how many matched a local project, and how many kept their own project.
- Q: Should a record that reaches AgentTacho through two harvested folders count once? → A: No, records in different folders count separately as today; the docs ask harvests to keep one folder per sandbox (review-spec finding I2, user decision).
- Q: Is a working directory inside the user's home folder path ever foreign, for example on a remote Mac with the same user name? → A: No. Inside the home folder the existing rules apply unchanged (a missing folder there is a deleted local folder). Same-path remote homes are a documented limitation.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Harvested sandbox sessions join the local project (Priority: P1)

The user works on the same repository on this Mac and in a sandbox on a remote host. A harvest tool copies the sandbox's Claude Code folder to `~/agent-sessions/harvest/hostA/main/agents/claude`, and the user's Claude subscription lists `~/agent-sessions/harvest/*/*/agents/claude` as an additional session directory. In the account's per-project breakdown, the sandbox sessions count in the same `agenttacho` row as the local sessions, not in a separate row.

**Why this priority**: This is the reason for the feature. Without it, remote sessions appear but split every shared project in two.

**Independent Test**: Create a local repository folder named `agenttacho` with a local session in it, and a harvested session folder whose sessions ran in `/sandbox/agenttacho` and `/sandbox/agenttacho/src`. After a refresh, the project breakdown has one `agenttacho` row whose tokens are the sum of all three sessions.

**Acceptance Scenarios**:

1. **Given** a local session in the repository `~/code/agenttacho` and a harvested session whose working directory is `/sandbox/agenttacho`, **When** usage refreshes, **Then** both count for the project `~/code/agenttacho`.
2. **Given** a harvested session whose working directory is `/sandbox/agenttacho/src/deep`, **When** usage refreshes, **Then** it counts for the local project `agenttacho` (the deepest folder name of the path that names any local project decides).
3. **Given** harvested sessions in `/sandbox/experiments` and `/sandbox/experiments/src` with no local counterpart, **When** usage refreshes, **Then** each working directory keeps its own project exactly as today (two rows, `experiments` and `src`; a documented limitation for repositories that exist only remotely).
4. **Given** a foreign working directory whose deepest folder name that names any local project names two different local repositories, **When** usage refreshes, **Then** the sessions keep their own project (no guess, shallower names are not tried) and the diagnostic log notes the ambiguous name once.
5. **Given** the foreign working directory `/sandbox/agenttacho/src` where `src` names two local repositories and `agenttacho` names one, **When** usage refreshes, **Then** the sessions keep their own project, because `src` is the deciding name and it is ambiguous.
6. **Given** AgentTacho launches with both the local and the harvested sessions already on disk, **When** the first refresh completes, **Then** it already shows one `agenttacho` row (no refresh with split rows first).

---

### User Story 2 - Several machines and sandboxes through one entry (Priority: P2)

The user has sandboxes on two remote hosts. Harvest folders appear and disappear as sandboxes are created and deleted. One additional session directory entry with a `*` for the machine and one for the sandbox covers all of them, now and later, without a Settings change.

**Why this priority**: It is what makes the setup maintenance-free, but spec 035 already provides most of it; this story confirms it holds for two wildcard levels and harvested layouts.

**Independent Test**: An entry `~/agent-sessions/harvest/*/*/agents/claude` with three matching folders under two machine folders; add a fourth folder and refresh; remove one and refresh.

**Acceptance Scenarios**:

1. **Given** the entry `~/agent-sessions/harvest/*/*/agents/claude` and the folders `harvest/hostA/main`, `harvest/hostA/review` and `harvest/hostB/main`, **When** usage refreshes, **Then** sessions from all three count.
2. **Given** a new sandbox folder appears between two refreshes, **When** the next refresh runs, **Then** its sessions count without any Settings change.
3. **Given** a sandbox folder disappears between two refreshes, **When** the next refresh runs, **Then** its sessions stop counting, as for any removed session directory (spec 035 FR-005).

---

### User Story 3 - Records remember where they came from (Priority: P3)

Every record read from a folder matched by a wildcard entry carries an origin label derived from the matched folder names (for example `hostA/main`), so a later version can show or filter usage per machine. In this feature the label is visible only in the diagnostic log.

**Why this priority**: The user agreed to keep the machine of origin with each record. It makes the diagnostic log show which machines and sandboxes fed a refresh, which is the only way to check the harvest setup without a new UI, and it gives a later per-machine view a defined label. Nothing in the dropdown or Settings changes.

**Independent Test**: Read two harvested folders `harvest/hostA/main` and `harvest/hostB/main` through one entry; the records of each carry `hostA/main` and `hostB/main`; local records carry no label; the refresh's diagnostic summary for the entry names both labels.

**Acceptance Scenarios**:

1. **Given** a record read from `~/agent-sessions/harvest/hostA/main/agents/claude` through the entry `~/agent-sessions/harvest/*/*/agents/claude`, **When** it is indexed, **Then** its origin label is `hostA/main`.
2. **Given** a record read from a main directory or a literal additional directory, **When** it is indexed, **Then** it has no origin label.

---

### Edge Cases

- A working directory that does not exist on this Mac but lies inside the user's home folder (a deleted local worktree under `<repo>/.claude/worktrees`) keeps today's behavior: it still belongs to the repository around it, and it is never treated as foreign.
- A harvested session with no working directory counts as "Unknown", as today.
- A remote machine whose home folder has the same path as this Mac's (`/Users/<same name>/...`): its missing working directories count as deleted local folders, not as foreign (documented limitation).
- A local session started in a plain folder named like a foreign repository folder (for example `~/scratch/agenttacho` without git): it is not a match target, so the foreign sessions match only the repository.
- A local project that first appears after foreign sessions were indexed (the user starts working on it locally): the foreign sessions join it in the same refresh in which it first appears.
- A local project that disappears from the index (its last local session ages out of the read window): foreign sessions that matched it go back to their own project in the same refresh; numbers never count twice.
- A foreign working directory whose deepest matching folder name is a common name (`src`) that happens to equal a local project's name: the deepest name that names any local repository decides, so `/sandbox/agenttacho/src` goes to a local repository named `src` if exactly one exists, and keeps its own project if several do. This is accepted and documented; an explicit mapping is out of scope.
- A local repository named like a top-level remote folder (`sandbox`, `home`, `dev`): every remote session without a deeper match goes into it, since all OpenShell working directories start with `/sandbox`. Accepted and documented next to the common-name case.
- More than 100 folders matched by one entry: spec 035's cap and log line apply; with several `*` levels the intermediate levels are walked in name order and expansion stops once 100 final folders matched.
- A working directory recorded by a remote session that happens to exist on this Mac (`/tmp/agenttacho`): it is not foreign and resolves by today's rules, usually to a plain-folder project of its own.
- A local folder outside the home folder that was deleted or is not mounted (`/tmp/x`, `/Volumes/Drive/repo`): it now counts as foreign, writes no per-directory fallback note and may match a local repository by name. Accepted, since such sessions already lost their repository.
- A local repository that is a bare clone is named after its folder (`project.git`), so a foreign `/sandbox/project` does not match it.
- Two wildcard entries match the same folder (`harvest/*/*/agents/claude` and `harvest/hostA/*/agents/claude`): the folder is read once (spec 035) and its label comes from the first of those entries in configuration order.
- A harvested Codex home or OpenCode data directory: the same project rule applies to its sessions' working directories; the folders are read exactly as spec 035 reads them.
- Sandbox names reused after a recreate: the harvest adds new session files next to the old ones in the same folder, so each file is read once.
- A sandbox recreated under a different name and restored from the old backup: its restored session files reach a second harvest folder and count twice (FR-003, documented).

## Requirements *(mandatory)*

### Functional Requirements

**Reading harvested folders**

- **FR-001**: Harvested Claude Code directories, Codex homes and OpenCode data directories MUST count through spec 035's additional session directories and OpenCode data directory list without any new kind of entry or setting. An entry MAY contain `*` in more than one folder level (for example `~/agent-sessions/harvest/*/*/agents/claude`); every `*` follows spec 035 FR-004 to FR-006, and the 100-match cap of FR-005 counts the folders the whole entry matches.
- **FR-002**: Sessions from harvested folders MUST follow the existing attribution rules (spec 035 FR-011 and FR-012) and the existing pricing. Listing a harvested folder on an account MUST NOT force its sessions onto that account.
- **FR-003**: Records in different session folders MUST count as today: each folder's session files count separately, and records are deduplicated only within a file. A session file copied into two harvested folders (for example after a sandbox was recreated under a different name and restored from the old backup) counts twice; the documentation (FR-012) MUST say that a harvest has to keep one folder per sandbox and recreate sandboxes under the same name. Cross-folder deduplication is out of scope.

**Projects across machines**

- **FR-004**: A session's working directory is **foreign** when it does not exist on this Mac, no repository is found for it by today's rules, and it lies outside the user's home folder, compared on standardized paths by whole folder names (`/Users/rolandx` is not inside `/Users/roland`) (for example `/sandbox/agenttacho/src`, `/home/dev/agenttacho`, or another user's home on a Mac). Every other working directory MUST resolve to its project exactly as today.
- **FR-005**: A foreign working directory MUST count for a **local project** when one of its folder names equals the name of exactly one local project. A local project is a project resolved to an existing repository on this Mac (a git root found by today's rules) from a working directory that is not foreign, in any session of any harness and account read in the same refresh; a project that is a plain folder without a repository is never a match target, and a foreign session matched to a project never makes it local. The folder names are compared from the deepest to the shallowest; the deepest folder name that names any local project decides: if it names exactly one, the session counts for that project; if it names two or more, FR-006 applies and shallower names are not tried. The comparison is exact (case-sensitive), as project names are shown.
- **FR-006**: A foreign working directory MUST NOT write the per-directory "project fallback ... directory not found" note that a missing local directory writes; instead a refresh MUST write one diagnostic summary line for all harnesses together, naming the number of distinct foreign working directories among all records of the read window, how many matched a local project and how many kept their own project; the line is written when there is at least one foreign working directory and either it is the first such line since launch or its numbers differ from the last written line. A foreign working directory MUST keep today's project (the directory itself, named after its last folder) when none of its folder names names exactly one local project. When the deciding folder name names two or more local projects, the session MUST keep its own project and the diagnostic log MUST note the ambiguous name and the number of matching local projects, tracked per name: once after launch and again only when that number changes.
- **FR-007**: The match MUST use the local projects of the same refresh, gathered across all three harnesses after their normal project resolution, so the first refresh after launch already shows merged rows. When the set changes between refreshes, foreign working directories MUST be matched again in that refresh, so their sessions move to or from a local project. Matching MUST compare names only and MUST NOT touch the file system beyond today's resolution. A record MUST count for exactly one project at any time, and totals per account and per day MUST NOT change because a record moved between projects.
- **FR-008**: The rule MUST apply to all three harnesses (Claude Code, Codex, OpenCode) and to every account, group and Unassigned breakdown, since they all show the same per-project grouping.

**Origin of a record**

- **FR-009**: A record read from a folder that a wildcard entry matched MUST carry an origin label: the folder names that the entry's `*` segments matched, in order, joined with `/` (for `~/agent-sessions/harvest/*/*/agents/claude` matching `~/agent-sessions/harvest/hostA/main/agents/claude`, the label is `hostA/main`). For a `*` that matched part of a folder name, the label uses the whole matched folder name. Records from main directories and literal entries MUST carry no label. A folder matched by several wildcard entries takes its label from the first of them in configuration order.
- **FR-010**: The origin label MUST NOT appear in the dropdown, Settings, notifications or screenshots in this feature. The per-entry diagnostic summary line for wildcard matches (spec 035 FR-016) MUST name the origin labels that had records in that refresh, at most 10 and then the number of further labels.

**Trust surface and documentation**

- **FR-011**: AgentTacho MUST still only read files on this Mac. It MUST NOT run any tool, open a network connection or write to any session folder for this feature. Project matching MUST compare only folder names of the working directories recorded in sessions with project names already in the index; it MUST NOT read harvested source trees or any file outside the session folders it already reads.
- **FR-012**: The README (data sources and project breakdown) and `docs/configuration.md` MUST describe how sessions from another machine are fed in (a tool copies the sandbox's agent folders to a folder on this Mac, listed as an additional session directory with `*` per machine and sandbox), and how their projects are matched to local projects by folder name, including the ambiguous-name, common-name and top-level-folder (`sandbox`) cases and the rule that a harvest keeps one folder per sandbox (FR-003). The README's "Security and privacy" section MUST stay true; if the plan changes its wording, the website's privacy section MUST change the same way in the same round (constitution III).
- **FR-013**: Documentation, tests and log examples MUST use invented paths and names (`~/agent-sessions/harvest/*/*/agents/claude`, `hostA/main`, `/sandbox/agenttacho`), never a real local tool path, account or machine of the maintainer.

### Key Entities

- **Foreign working directory**: a session's recorded working directory that names a place on another machine (FR-004).
- **Local project**: a project the current index resolved to an existing repository on this Mac; its name is the last folder of its root path. Plain-folder projects are not local projects in this sense.
- **Project match**: the decision that a foreign working directory counts for a local project, made from folder names only and renewed when the set of local projects changes.
- **Origin label**: the machine and sandbox part of a harvested folder's path, derived from the wildcard entry that matched it; stored with each record, shown only in the diagnostic log.

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: For a repository worked on both locally and in a harvested sandbox, the per-project breakdown shows exactly one row for it, and its tokens equal the sum of the local and the harvested sessions.
- **SC-002**: Account and daily totals are identical with and without project matching; only the split across project rows changes.
- **SC-003**: Adding a new sandbox folder under an existing wildcard entry makes its usage visible at the next refresh, with zero Settings changes.
- **SC-004**: Project matching adds no file system access: for a fixture of 20 harvested sandbox folders with 200 distinct foreign working directories and 50 local repositories, a refresh that reads no new bytes performs the same number of file system lookups for project resolution as without matching, and matching runs at most once per foreign working directory per change of the local-project set (verified in tests).
- **SC-005**: No new outgoing connection, external process or write to a session folder occurs while reading harvested folders (verifiable from the existing tests and by inspection).
- **SC-006**: No visible UI change: no screenshot or website card changes.

## Assumptions

- The harvest tool exists outside AgentTacho and delivers each sandbox's agent folders to a folder on this Mac, one subfolder per machine and per sandbox, with session logs add-only and without credential files. Its exact location is the user's choice; AgentTacho only reads what an additional session directory entry names.
- Claude Code sessions are usually started at or below a repository root, so the folder names of a working directory contain the repository's folder name. Repositories cloned under a different folder name in the sandbox do not match; an explicit mapping in Settings is out of scope and can follow if this proves common.
- Project names compare exactly as shown today (last folder of the root path); local projects are those AgentTacho already resolves, so no new scanning of the disk is needed. Bare clones keep their `.git` suffixed name and do not match.
- The machine of origin is not shown in the UI in this feature; a per-machine view or filter is a later feature that can build on the stored label.
- Plan limits stay as they are: they come from each account's main directory (spec 035 FR-010) and already include remote usage.
- Out of scope: the harvest tool itself, SSH or any network access from AgentTacho, shared or team views, a machine filter or column, OTLP intake, explicit project mapping rules, keeping history after a harvested folder is deleted, deduplicating records across session folders.
