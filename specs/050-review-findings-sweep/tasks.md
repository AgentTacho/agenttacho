# Tasks: Settings and Reminders Are Never Lost Silently

**Input**: Design documents from `specs/050-review-findings-sweep/`

**Prerequisites**: plan.md, spec.md, research.md, data-model.md, contracts/settings-merge.md, contracts/log-lines.md

**Tests**: required (constitution II). Each task writes its tests first, sees them fail, then implements, so `make test` passes after every task.

**Rules for every task**: doc comments cite `spec 050 FR-xxx`; no em dash or en dash; build and test only with `make`; logic in `UsageCore`. One local commit per task or per closely related pair, Conventional Commits, no push.

## Phase 1: Setup

- [X] T001 Run `make test` on the untouched branch and note the number of tests as the baseline in the commit message of the first task (no file change; if it fails, stop and report)

## Phase 2: Foundational

These parts of the store are used by all three stories.

- [X] T002 Read the file reliably in `Sources/UsageCore/Config/ConfigStore.swift` (FR-001 link rule, FR-006 re-read, research R4): `loadLocked(force:)` with `lastBytes`, no date shortcut after a failed read, reads and writes through a symbolic link's target, a link without a target is a broken file. `update` uses the forced read. Tests in `Tests/UsageCoreTests/ConfigStoreTests.swift`: permissions fixed without a new date, link target edited, save keeps the link, dangling link at launch creates nothing, a forced read of unchanged bytes hands out no load notes again and neither does the `load()` after it
- [X] T003 Add the placeholder state to `Sources/UsageCore/Config/ConfigStore.swift` (FR-007, research R5, data-model.md `ConfigStore.isPlaceholder` and `ConfigStore.state`). Tests in `Tests/UsageCoreTests/ConfigStoreTests.swift`: broken at launch sets it, the first valid read clears it, a missing file at first launch does not set it, broken at launch and then deleted keeps it. Correct the log text of the `makeDefault` closure in `Sources/AgentTacho/App.swift`, which says "no configuration file" for a broken one too

**Checkpoint**: the store reports what it runs on.

## Phase 3: User Story 1 - Settings survive (Priority: P1)

**Goal**: a Settings change never removes a hand edit and never writes a broken file.

**Independent Test**: edit the file and Settings in the described orders and compare the file (quickstart 1 to 6).

- [X] T004 [P] [US1] Read the five switches leniently in `Sources/UsageCore/Config/Configuration.swift` through one shared decoder that `decodeAdaptiveRefresh` uses too (FR-008, contracts/log-lines.md). Tests in `Tests/UsageCoreTests/ConfigurationTests.swift`: string, number, object and null for each key give the default and one note, a missing key gives no note, `startAtLogin` stays strict; change the existing tests that expect a decoding error for these keys
- [X] T005 [US1] Create `Sources/UsageCore/Config/ConfigurationMerge.swift` with `UndoStep`, the comparison of stored forms, the field list, the single-setting table, the entry merge and the list order rules of contracts/settings-merge.md (FR-001 to FR-003; data-model.md `ConfigurationMerge.merge`, `ConfigurationMerge.changedNames`). Tests in new `Tests/UsageCoreTests/ConfigurationMergeTests.swift`: every table row for both policies, all pairs of two different single settings (SC-001), entries added, removed and changed on each side, repeated ids, headline choice always from the file, prices keyed by canonical model, a "Directory only" account with a kept condition against a decoded file, a refused OpenCode entry, a refused additional directory and a blank condition in the window each count as changed, and a `Mirror` check that every stored property of `Configuration` is covered (the stored names `showResetCountdownValue`, `dropdownThemeValue` and `seasonalAnimationsValue` map to their keys)
- [X] T006 [US1] Add the saved order and the placeholder rule to `Sources/UsageCore/Config/ConfigurationMerge.swift`, with the relative order comparison in `Sources/UsageCore/Config/Arrangement.swift` (FR-002, FR-004, FR-005, research R3; data-model.md `ConfigurationMerge.droppingPlaceholder`). Tests in `Tests/UsageCoreTests/ConfigurationMergeTests.swift`: hand reorder plus an account added, moved or removed in the window keeps the hand order, also when nothing is stored and the file gained an account; a reorder in the window wins and is a conflict; `merge(after, before, after, fileWins) == before` for a removed group and a removed account including positions; placeholder account edited in the window never appears in the result
- [X] T007 [P] [US1] Create `Sources/UsageCore/Config/ConfigurationLogText.swift` with the save line (moved from `App.saveConfiguration`, extended by the direction), the conflict, not-reverted and reload lines, and the name list cap of contracts/log-lines.md (FR-003, FR-005, FR-017, FR-018, FR-021). Tests in new `Tests/UsageCoreTests/ConfigurationLogTextTests.swift`: exact texts, sorting, cap at 20 names, no values
- [X] T008 [US1] Add `applySettings(_:)` with `SettingsChange` and `SettingsResult` to `Sources/UsageCore/Config/ConfigStore.swift` (FR-001, FR-003, FR-005, FR-006; data-model.md table of file states). Tests in `Tests/UsageCoreTests/ConfigStoreTests.swift`: US1 scenarios 1, 3, 4, 5 and 8, every row of the file state table, byte equality of a broken file (SC-002), an invalid combination and an invalid pattern write nothing, a shared default directory already in the file or in an undo's `before` is accepted, a new one is refused, a refused OpenCode entry, a refused additional directory and a blank condition each throw today's message and leave the file unchanged, an unchanged result writes nothing, a kept in-memory condition survives a formatting-only hand edit without a conflict and with an exact undo
- [X] T009 [US1] Create `Sources/UsageCore/Config/SettingsSession.swift` (FR-004, FR-005; data-model.md `SettingsSession` transitions, `UndoStep`). It uses `settingsCandidate(applied:undoTarget:)`, so the existing arrangement tests stay tests of live code. Tests in new `Tests/UsageCoreTests/SettingsSessionTests.swift`: no logged conflict after an undo or after the user changed the value back, no retry while a delayed apply is pending, a pending refused entry survives a take-over, take-over without and with a pending edit, a conflict found during take-over is logged by the next save only, two undos before one save, an edit on top of an undo, undo after a merged hand edit, the first valid configuration after the placeholder, and the behaviors of spec 008 FR-004a and FR-014 that `SettingsView` handles today (reorder back to the default stores nothing, undo registers no new step)
- [X] T010 [US1] Bind `Sources/AgentTacho/SettingsView.swift` to `SettingsSession` and make `saveConfiguration` in `Sources/AgentTacho/App.swift` call `applySettings` (FR-001 to FR-006): remove the merge logic from the view, register undo from the returned step, keep one `ConfigStore.State` in `AppModel` (research R5), retry a refused change after a published refresh result when the session says so (research R6), handle an unwritten result as data-model.md says, log the lines of T007, hand out load notes right after a save or a headline click. Check with `make app` and `make app-demo`
- [X] T011 [US1] Reconcile the login item only when the configuration is not the placeholder, at the first such snapshot, in `Sources/AgentTacho/App.swift` (FR-007), with the decision as a small tested function next to the store in `Sources/UsageCore/Config/ConfigStore.swift` and tests in `Tests/UsageCoreTests/ConfigStoreTests.swift`

**Checkpoint**: User Story 1 works on its own.

## Phase 4: User Story 2 - Notifications and markers are right (Priority: P2)

**Goal**: no false "↑" from settings changes, no silenced login, no lost reminder.

**Independent Test**: feed the trackers the described sequences and compare events, records and rates.

- [X] T012 [P] [US2] Create `Sources/UsageCore/Config/RecordSources.swift` (FR-010, research R7; data-model.md `RecordSources`). Tests in new `Tests/UsageCoreTests/RecordSourcesTests.swift`: each listed change differs; names, icons, thresholds, live limits, intervals, budgets, list order and an empty field against the default directory and a token-based account's custom marker do not
- [X] T013 [US2] Discard all budgets' observations when `RecordSources` changed in `Sources/UsageCore/Snapshot/RefreshCoordinator.swift`, and rename the parameter in `Sources/UsageCore/Pace/ObservationLog.swift` to say it covers prices and sources (FR-010, FR-011, SC-004). `Tests/UsageCoreTests/BarLayoutTests.swift` uses the parameter too. Tests in `Tests/UsageCoreTests/RefreshCoordinatorTests.swift` and `Tests/UsageCoreTests/ObservationLogTests.swift`: a new directory that raises spend gives no recent rate, plan windows keep their observations, the first refresh after launch discards nothing, a failing record source in the refresh of the change
- [X] T014 [P] [US2] Re-baseline earlier Claude windows and note ignored Codex windows in `Sources/UsageCore/Notifications/ThresholdTracker.swift` with `takeNotes()` (FR-012, FR-013, FR-020, research R8, R10). Tests in `Tests/UsageCoreTests/ThresholdTrackerTests.swift`: US2 scenarios 2 and 3, within the tolerance nothing happens, switching back notifies as a reset, alternating Codex ends give one note, also after toggling live limits, budgets unchanged; adapt the existing test that ignores an older Claude window
- [X] T015 [US2] Record reminder steps on their outcome in `Sources/UsageCore/Notifications/ResetTicketExpiryTracker.swift` and `Sources/UsageCore/Notifications/ResetTicketExpiry.swift`, and let `Sources/UsageCore/Notifications/PendingNotificationQueue.swift` drop a reminder; in the same task report outcomes from `Sources/AgentTacho/NotificationPresenter.swift` through `onReminderOutcome` and pass the placeholder state in `Sources/AgentTacho/App.swift`, because the event switch there is exhaustive (signatures in data-model.md; FR-007, FR-014, FR-015, research R9; data-model.md `ResetTicketExpiryTracker.delivered`, `ResetTicketExpiryTracker.attempted`, `ResetTicketExpiryTracker.waiting`). Tests in `Tests/UsageCoreTests/ResetTicketExpiryTrackerTests.swift` and `Tests/UsageCoreTests/PendingNotificationQueueTests.swift`, with `Tests/UsageCoreTests/ResetTicketNoTokenTests.swift` adapted: every row of the event table, US2 scenarios 4 to 6 with a second tracker on the same store as the relaunch, the 24-hour outcome (accepted and failed) leaves no waiting 3-day step, switch off and on while waiting, the placeholder keeps records
- [X] T016 [US2] Log the threshold tracker's notes in `Sources/AgentTacho/App.swift` (FR-020) and review `Sources/AgentTacho/NotificationPresenter.swift` for every path of a reminder: each ends in exactly one outcome and writes at most one "queued" and one "not sent" line (FR-014, FR-015). Check with `make app` and `make app-demo`

**Checkpoint**: User Story 2 works on its own.

## Phase 5: User Story 3 - The log can answer "why?" (Priority: P3)

**Goal**: one line for each silent decision, none that repeats.

**Independent Test**: produce each situation once and look for exactly one line.

- [X] T017 [US3] Log a "no data" line for every configured group and own budget without values in `Sources/UsageCore/Snapshot/RefreshCoordinator.swift` (FR-016, research R11). Tests in `Tests/UsageCoreTests/RefreshCoordinatorTests.swift`: failing source at the first refresh, amount removed, amount entered and period switched while the source fails, exactly one line per owner in the normal case, none for the members of a group
- [X] T018 [US3] Add the reload note to `Sources/UsageCore/Config/ConfigStore.swift` (FR-017, FR-021). Tests in `Tests/UsageCoreTests/ConfigStoreTests.swift`: refresh, Settings change and headline click each hand it out once; none for the first load, own writes and a formatting-only edit; one for the first valid read after a broken file, none after a deleted file came back identical
- [X] T019 [P] [US3] Collect notes for silent decisions in `Sources/UsageCore/Notifications/CredentialAlertTracker.swift` (FR-019, FR-021, contracts/log-lines.md). Tests in `Tests/UsageCoreTests/CredentialAlertTrackerTests.swift`: failing baseline, expired inside the delay, result ignored after a directory change, each once over many snapshots, a working sign-in gives none, no credential data in the text
- [X] T020 [US3] Log the credential tracker's notes in `Sources/AgentTacho/App.swift`, after a snapshot and after a saved configuration (FR-019)

**Checkpoint**: all stories work.

## Phase 6: Polish

- [ ] T021 [P] Describe the five keys, the rule for wrong types and editing by hand while Settings is used in `docs/configuration.md` (FR-009)
- [ ] T022 [P] Add amendment notes that point to spec 050 in `specs/008-menu-bar-arrangement/spec.md`, `specs/011-pace-forecast/spec.md` (FR-014), `specs/012-colored-bar-levels/spec.md`, `specs/014-credential-notifications/spec.md`, `specs/015-fix-soon-batch/spec.md`, `specs/017-burn-rate-escalation/spec.md`, `specs/027-headline-window-switch/spec.md`, `specs/033-free-reset-tickets/spec.md`, `specs/043-unified-token-accounts/spec.md` (refresh log edge case), `specs/044-no-limit-groups/spec.md` and `specs/046-severe-window-countdown/spec.md` (FR-009), in the style of the existing "(Amended by ...)" notes (FR-023)
- [ ] T023 [P] Remove the nine findings of this batch from `brainstorm/idea-inbox.md`: settings-pending-edit-overwrites-hand-edit, lenient-run-out-marker-key, budget-discard-on-config-edits, older-window-suppression-log, expiry-record-emitted-vs-posted, no-limit-log-line-during-failure, log-config-reloads, log-direction-on-settings-save, log-silent-tracker-transitions
- [ ] T024 Run `make test`, `make test-release`, `make app` and `make app-demo`, check the changed files for em and en dashes, and record the results in the commit message (SC-008: no existing test of Settings, bar or dropdown behavior was weakened; list every changed expectation and its requirement)

## Dependencies

- T001 before everything. T002 before T003. Both before User Story 1.
- User Story 1: T005 before T006; T005, T006 and T007 before T008; T008 before T009; T009 before T010; T003 before T011.
- User Story 2: T012 before T013; T003 before T015; T014 and T015 before T016.
- User Story 3: T002 before T018; T019 before T020. T017 follows T013 (same file).
- Polish after the stories.

## Parallel Example

T004, T007, T012, T014 and T019 touch different files and need only Phase 2. In this run they are done one after another, because every task ends with a full `make test`.

## Implementation Strategy

User Story 1 alone is a useful release: it stops the data loss. User Stories 2 and 3 add to it without changing it.
