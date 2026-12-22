# Data Model: Settings and Reminders Are Never Lost Silently

No stored format changes. All types below are in `UsageCore`.

## ConfigurationMerge

Pure functions over `Configuration`.

| Name | Shape | Meaning |
|---|---|---|
| `Policy` | `.windowWins`, `.fileWins` | who wins a conflict: Settings changes (FR-003), Undo (FR-005) |
| `Result` | `configuration`, `conflicts: [String]` | names as in contracts/log-lines.md, sorted, without duplicates |
| `merge(base:window:file:policy:)` | returns `Result` | contracts/settings-merge.md |
| `droppingPlaceholder(base:window:)` | returns both without the placeholder's accounts, groups and references to them | FR-004 |
| `changedNames(from:to:)` | `Set<String>` | names of the settings and entries that differ |
| `fields` | list of (key, equality, copy) | every stored property except accounts, groups, priceOverrides and arrangement |

## UndoStep

`before: Configuration`, `after: Configuration` (research R2).

## SettingsSession

The state of one Settings window.

| Field | Meaning |
|---|---|
| `draft` | what the controls edit; the only field the view writes |
| `applied` | the window's starting point (spec, Terms) |
| `appliedIsPlaceholder` | the starting point is the placeholder configuration |
| `undos: [UndoStep]` | reverted steps that are not written yet, oldest first |
| `carriedConflicts: Set<String>` | conflicts found while taking over a hand edit, logged by the next save (FR-004) |

Derived: `shown` (the starting point with all `undos` merged in), `candidate` (`draft` reconciled against `shown`), `hasChanges` (`candidate != shown` or `undos` not empty).

Transitions:

| Event | Effect |
|---|---|
| `takeOver(state)` with another configuration | rebase `draft` from the old `shown` to the new one; the placeholder rule applies when the starting point was the placeholder; collect conflicts |
| `undo(step)` | append the step, `draft = shown`, dropping an edit that was not applied |
| `change()` | the `SettingsChange` for the store, nil when nothing changed (then a leftover default order in `draft` is dropped, spec 008 FR-004a) |
| `saved(result)` | `applied` and `draft` become the written configuration, `undos` and `carriedConflicts` empty; returns an `UndoStep` when `result.before != result.configuration` |

## SettingsChange and SettingsResult

`SettingsChange`: `undos`, `base` (= `shown`), `window` (= `candidate`), `baseIsPlaceholder`, `carriedConflicts`.

`SettingsResult`: `before` (the file with the undos merged in), `configuration` (written or unchanged), `conflicts`, `notReverted`, `written: Bool`.

## ConfigStore (changed)

| State | Meaning |
|---|---|
| `lastBytes: Data?` | the bytes last read successfully or written |
| `isPlaceholder: Bool` | research R5 |
| `state` | `ConfigStore.State(configuration, isPlaceholder)` read under one lock |
| `applySettings(_:)` | forced read, undos, merge, checks for saving, shared default check against the file and the undos' `before`, write; throws `ConfigurationError` |

File states: `missing` (nothing at the path), `broken` (unreadable, undecodable, invalid, or a link without a target), `valid`.

| File | `applySettings` | `update` (headline) | `load` |
|---|---|---|---|
| valid | merge and write | as today | as today |
| broken | throws the read error | throws | keeps the last valid configuration or the placeholder |
| missing, a valid file was read or written in this run | merges with the last valid configuration and writes | throws, as today | keeps it, error |
| missing after the placeholder | throws | throws | keeps the placeholder, error |
| missing, nothing loaded yet | creates the default first | as today | creates the default |

## RecordSources

`openCodeDirectories: [String]`, `accounts: [String: Source]`; `Source` holds type, harness, main directory, additional directories, session kind, condition, custom marker (research R7). `Equatable`.

## ResetTicketExpiryTracker (changed)

| Set | Stored | Content |
|---|---|---|
| `delivered` | yes | accepted, or settled by the switch |
| `attempted` | no | steps emitted in this run |
| `waiting` | no | alerts emitted without an outcome |

`ResetTicketOutcome`: `accepted`, `failed`, `switchedOff`.

| Event | delivered | attempted | waiting |
|---|---|---|---|
| step due, switch on | | + | + |
| step due, switch off | + | | |
| outcome accepted or switchedOff | + (step and longer ones) | | - |
| outcome failed | | | - |
| switch seen off | + all waiting | | cleared, one `dropQueued` event each |
| expiry passed | - | - | - |
| account removed, not on the placeholder | - | - | - |

## Trackers' notes

`ThresholdTracker.takeNotes()` and `CredentialAlertTracker.takeNotes()` return and clear the lines of contracts/log-lines.md. Extra state: per Codex key the recorded end already noted; per credential episode and per ignored-result fence one "noted" flag.
