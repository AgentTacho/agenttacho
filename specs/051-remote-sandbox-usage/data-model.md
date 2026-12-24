# Data Model: Usage from Remote Sandboxes in One View

## Project (changed)

| Field | Type | Notes |
|---|---|---|
| rootPath | String | identity, unchanged |
| name | String | last folder of `rootPath`, unchanged |
| kind | Project.Kind | NEW: `repository`, `folder` or `foreign`; not part of `==` or `hash` |

Rules: `repository` when the resolver found a `.git` folder or readable `.git` file (bare clones included, named `x.git`); `foreign` per FR-004; `folder` otherwise. Default for `init(rootPath:)` is `folder`.

## UsageRecord (changed)

| Field | Type | Notes |
|---|---|---|
| project | Project? | may be replaced by the matcher with a local repository project for the aggregate of one refresh |
| originLabel | String? | NEW: label of the wildcard match the record was read from (FR-009); nil for main and literal directories and classifier rows without a session folder |

## ForeignProjectMatcher (new, UsageCore)

State kept between refreshes:

| Field | Type | Notes |
|---|---|---|
| localNames | [String: Set<String>] | repository name to root paths, from non-foreign records of the last run |
| decisions | [String: Decision] | per foreign root path; cleared when `localNames` changes |
| lastSummary | Summary? | numbers of the last written summary line |
| ambiguityCounts | [String: Int] | per ambiguous name, the count last written |

`Decision`: `.match(Project)`, `.own`, `.ambiguous(name, count)`.

Transition per refresh: build `localNames` from records whose project kind is `repository` (records with foreign projects never contribute); if changed, clear `decisions`; decide each distinct foreign root not yet decided; rewrite `record.project` for `.match`; emit log messages.

## OriginLabel (new, UsageCore)

Pure function: (wildcard entry, matched path, paths) to `String?`. Example: `~/agent-sessions/harvest/*/*/agents/claude` with `/Users/u/agent-sessions/harvest/hostA/main/agents/claude` gives `hostA/main`.
