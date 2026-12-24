# Contract: Foreign project matching and origin labels

Internal `UsageCore` contract; no user-facing API beyond the diagnostic log.

## ProjectResolver

`init(fileManager: FileManager = .default, home: String = NSHomeDirectory())`

`project(forCwd:)` returns:

| Working directory | Result | Note |
|---|---|---|
| exists, inside a repository | `Project(root, .repository)` | as today |
| exists, no repository | `Project(cwd, .folder)` | as today |
| missing, inside home, repository around it | `Project(root, .repository)` | as today |
| missing, inside home, no repository | `Project(cwd, .folder)` | fallback note as today |
| missing, outside home, no repository | `Project(cwd, .foreign)` | no note |

"Inside home": standardized path equals the home folder or starts with home + `/`.

## ForeignProjectMatcher

`mutating func apply(_ records: inout [UsageRecord]) -> [DiagnosticMessage]`

1. Local names: for every record whose `project?.kind == .repository`, add `project.rootPath` under `project.name`.
2. For each distinct foreign root (record `project?.kind == .foreign`), walk its folder names deepest to shallowest; the first name present in local names decides: one root path gives `.match`, two or more give `.ambiguous`; none gives `.own`.
3. Records with `.match` get the local repository's project; others keep theirs. Counts per account and day are unchanged.
4. Messages: summary and ambiguity lines per research R7.

Properties (tests): idempotent on repeated runs with the same input; no file system access; decisions reused while local names are unchanged; a foreign project never becomes a match target.

## Origin labels

`OriginLabel.label(entry: String, path: String, paths: Paths) -> String?`: nil when the entry has no `*` or the component counts differ; otherwise the path components at the entry's `*` positions joined by `/`.

Wildcard entry log lines (all three sources) append `, origins: l1, l2 (+N more)` when labels had records in the window, at most 10 names, sorted.
