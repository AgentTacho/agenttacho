# Deep Review Findings

**Date:** 2026-12-22
**Branch:** 050-review-findings-sweep
**Rounds:** 2 fix rounds, each re-reviewed
**Gate Outcome:** PASS
**Invocation:** quality-gate (autonomous ship pipeline, oversight `never`)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 1 | 1 | 0 |
| Minor | 16 | 16 | 0 |
| Notable | 3 | 2 acted on | 1 |
| **Total** | **20** | **19** | **1** |

**Agents completed:** 5/5 internal (correctness, architecture and idioms, security, production readiness, test quality), one after the other, plus a fresh agent that re-reviewed both fix rounds and took a second look at the data loss paths.
**Agents skipped:** Goal Alignment (no pull request exists for this branch). CodeRabbit, Codex and Copilot (`--no-external`: no code left this Mac). cc-review was not detected; the built-in review ran.

Three of the 16 Minor findings were flaws of the first fix round, found by the re-review.

## Findings

### FINDING-1
- **Severity:** Important
- **Confidence:** 88
- **File:** Sources/UsageCore/Notifications/ThresholdTracker.swift:274, Tests/UsageCoreTests/ThresholdTrackerTests.swift
- **Category:** test-quality
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** no test failed when a Claude window end that is earlier by up to 120 seconds was treated as a new baseline. The jitter test stayed between two thresholds and never read the notes.

**Why this matters:** Claude reset times jitter by a minute. A regression would silently drop a threshold crossed on such a refresh (FR-012) and repeat the "window moved earlier" line (FR-021).

**How it was resolved:** `claudeEndEarlierWithinTheToleranceIsTheSameWindow` crosses a threshold at -60 s and -120 s, and -121 s records a new baseline. It fails with the mutated comparison.

### FINDING-2
- **Severity:** Minor
- **Confidence:** 78
- **File:** Sources/UsageCore/Notifications/CredentialAlertTracker.swift (configurationPass)
- **Category:** correctness (FR-019)
- **Source:** correctness-agent
- **Round found:** 1
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** any save during the first refresh logged "result from before the directory change", although no directory had changed.

**Why this matters:** the log gave a wrong reason for a missing notification, which is what User Story 3 is about.

**How it was resolved:** the reason is logged only when a directory did change. Round 1 also silenced a real directory change before the first result; round 2 compares with the configuration before the save (FINDING-15). Test: `aSaveBeforeTheFirstResultNamesOnlyADirectoryChange`.

### FINDING-3
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/UsageCore/Config/RecordSources.swift
- **Category:** correctness (FR-010)
- **Source:** correctness-agent
- **Round found:** 1
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** listing the OpenCode directory that is always read, or an account's own directory as an additional one, counted as a change of the records that count.

**Why this matters:** FR-010 compares directories as they take effect. The error was on the safe side: "↑" from recent use was unavailable for 15 minutes without a reason.

**How it was resolved:** the default OpenCode directory is always part of the comparison, and an additional directory equal to the account's own is left out. The attribution code confirms that such an entry never decides a record. Two cases in `otherChangesDoNotDiffer`.

### FINDING-4
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/AgentTacho/NotificationPresenter.swift
- **Category:** architecture (FR-022)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** the line `not sent (switch off): ...` was worded in the app target, next to the same text in the core.

**Why this matters:** FR-022 requires tested core logic to decide the wording.

**How it was resolved:** `PendingNotificationQueue.DropReason.logMessage(for:)` words both uses, with a test per reason.

### FINDING-5
- **Severity:** Minor
- **Confidence:** 78
- **File:** Sources/UsageCore/Config/ConfigStore.swift, Sources/UsageCore/Config/SettingsSession.swift
- **Category:** architecture (duplication)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** taking back the waiting undos was written twice, in the store and in the window's session.

**Why this matters:** if one copy changed, an undo followed by an edit would produce false differences or conflicts.

**How it was resolved:** both call `ConfigurationMerge.reverting`.

### FINDING-6
- **Severity:** Minor
- **Confidence:** 85
- **File:** Sources/UsageCore/Config/Arrangement.swift
- **Category:** architecture (leftover)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** `settingsCandidate(applied:undoTarget:)` described the state of the old Settings view, and its optional parameter no longer had an effect.

**Why this matters:** a reader had to work out a state model that is gone.

**How it was resolved:** removed; `SettingsSession.candidate` calls `reconcilingArrangement(previous: shown)`.

### FINDING-7
- **Severity:** Minor
- **Confidence:** 85
- **File:** Sources/UsageCore/Config/ConfigurationMerge.swift, SettingsSession.swift, ConfigStore.swift, ConfigurationLogText.swift
- **Category:** architecture (API surface)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** the merge and the session's inner state were public although the app target does not use them.

**Why this matters:** a public merge invites the user interface to combine configurations itself, against FR-022.

**How it was resolved:** they are internal now. The app sees only what it calls.

### FINDING-8
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/AgentTacho/NotificationPresenter.swift (onReminderOutcome)
- **Category:** architecture (comment accuracy)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** the comment named one reminder without an outcome of its own, but there are two.

**Why this matters:** the comment is the contract between the presenter and the tracker.

**How it was resolved:** it names the replaced and the `.dropQueued` reminder, and says that one drained with the switch off does report an outcome (FINDING-16).

### FINDING-9
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/UsageCore/Config/SharedDefaultDirectory.swift (checkNoNewSharedDefault)
- **Category:** architecture (comment accuracy)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** the comment described the comparison with the window's state; the only caller compares with the file.

**Why this matters:** following it would bring back the comparison FR-006 replaced.

**How it was resolved:** the comment names the file and the states waiting undos go back to.

### FINDING-10
- **Severity:** Minor
- **Confidence:** 72
- **File:** specs/016-adaptive-refresh/spec.md (FR-001)
- **Category:** architecture (documentation consistency)
- **Source:** architecture-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** spec 016 still said that other switches make the file invalid, against the note this branch added to spec 012.

**Why this matters:** the two specs contradicted each other.

**How it was resolved:** a note points to FR-008 of this spec.

### FINDING-11
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/AgentTacho/SettingsView.swift (onDisappear)
- **Category:** production-readiness (observability)
- **Source:** production-readiness-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** a change refused at the moment the window closed was dropped without a visible message and without a log line. With a broken file this is new in this branch, because the save used to overwrite the file.

**Why this matters:** the loss itself is decided in the spec's edge cases, but it was silent.

**How it was resolved:** one log line, `settings change not applied, dropped with the window: <kind of problem>`. It names the kind only, since a message can hold a setting's value (FR-021). The line is in contracts/log-lines.md; the spec does not ask for it, so the maintainer may want to confirm it.

### FINDING-12
- **Severity:** Minor
- **Confidence:** 85
- **File:** Tests/UsageCoreTests/ConfigStoreTests.swift (code: ConfigStore.loadLocked)
- **Category:** test-quality (FR-006)
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** no test covered a file that becomes unreadable after a valid read while its date stays the same.

**Why this matters:** without the guard, the next refresh would stop reporting a file that is still unreadable.

**How it was resolved:** `aFileThatBecameUnreadableStaysAnErrorWithoutANewDate`; it fails without the guard.

### FINDING-13
- **Severity:** Minor
- **Confidence:** 82
- **File:** Tests/UsageCoreTests/ConfigStoreTests.swift (code: ConfigStore.locate)
- **Category:** test-quality (FR-006, FR-007)
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** no test covered a folder that cannot be searched, which must count as a broken file and not as a missing one.

**Why this matters:** as a missing file it would change the login item and drop reminder records.

**How it was resolved:** `aFileThatCannotBeLookedUpIsBrokenNotMissing`; it fails when the case is treated as missing.

### FINDING-14
- **Severity:** Minor
- **Confidence:** 80
- **File:** Tests/UsageCoreTests/ConfigurationMergeTests.swift, ConfigStoreTests.swift
- **Category:** test-quality (SC-001)
- **Source:** test-quality-agent
- **Round found:** 1
- **Resolution:** fixed (round 1)

**What is wrong:** the pair test of SC-001 left out accounts, groups, manual prices and the saved order, and never went through a file.

**Why this matters:** these four hold most of the work done by hand.

**How it was resolved:** the pair test covers all 21 top-level settings, and `everySettingChangedByHandSurvivesASettingsChange` changes each one by hand in a real file. A test also shows that an edit refused for an invalid pattern in the file is applied after its correction (FR-006).

### FINDING-15
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/UsageCore/Notifications/CredentialAlertTracker.swift
- **Category:** correctness (FR-019)
- **Source:** re-review of round 1
- **Round found:** 2
- **Resolution:** fixed (round 2)

**What is wrong:** the first fix of FINDING-2 also silenced a real directory change made before the first result.

**Why this matters:** FR-019 requires one line per change.

**How it was resolved:** `configurationChanged` takes the configuration before the save and names a directory only when it differs.

### FINDING-16
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/AgentTacho/NotificationPresenter.swift (onReminderOutcome)
- **Category:** architecture (comment accuracy)
- **Source:** re-review of round 1
- **Round found:** 2
- **Resolution:** fixed (round 2)

**What is wrong:** the comment rewritten in round 1 was too broad: a reminder drained with the switch off does report an outcome.

**Why this matters:** a reader could remove the call that records the step (FR-014).

**How it was resolved:** the sentence is limited to `.dropQueued`.

### FINDING-17
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/UsageCoreTests/ArrangementReconcileTests.swift, SettingsSessionTests.swift
- **Category:** test-quality
- **Source:** re-review of round 1
- **Round found:** 2
- **Resolution:** fixed (round 2)

**What is wrong:** after FINDING-6 the undo cases of the placement tests supplied the baseline they were meant to check.

**Why this matters:** they could no longer fail for a wrong baseline.

**How it was resolved:** the cases moved to `SettingsSessionTests` and run through a store and a file. They fail when the session judges against the undone state.

## Notable Observations

### NOTABLE-1 (open)
- **File:** Sources/UsageCore/Config/ConfigStore.swift (applySettings), Sources/AgentTacho/SettingsView.swift
- **Category:** correctness
- **Source:** correctness-agent
- **Description:** a refused edit that waits is also applied when the user moves the broken file away: the next refresh writes a new `config.json` from the last valid configuration.
- **Rationale:** FR-006 names "the first refresh at which the file is valid", while the edge case for a missing file lets a Settings change write it. The spec does not decide this combination. Nothing is lost, since the moved copy is untouched. Captured in `brainstorm/idea-inbox.md`.

### NOTABLE-2 (acted on)
- **File:** Sources/UsageCore/Config/ConfigStore.swift (save)
- **Category:** architecture
- **Source:** architecture-agent
- **Description:** the public `save` replaces whatever the file holds and is the one way around FR-001 and FR-006. Only the demo and tests use it, and its comment says so now.

### NOTABLE-3 (acted on)
- **File:** Sources/AgentTacho/App.swift (saveConfiguration)
- **Category:** test-quality
- **Source:** test-quality-agent
- **Description:** which log lines an applied change leaves was decided in the app target. `ConfigurationLogText.lines(for:refresh:)` decides it now, with a test for each combination.

## Changed Test Expectations

Every expectation this branch changed in an existing test is required by the spec:

| Test | Change | Required by |
|---|---|---|
| `nonBooleanShowLevelSymbolsIsADecodingError` | reads as off with a note | FR-008 |
| `claudeEarlierEndIsIgnored` | is a new baseline | FR-012 |
| reminder tests | the helper reports the system's acceptance | FR-014 |
| `drainChecksTheSwitchAndTheExpiry` | the reason has a type, the text is the same | FR-014 |
| calls with `budgetPricesChanged` | parameter renamed, same values | FR-010 |

## Post-Fix Spec Coverage

The fix rounds removed code, so every requirement was checked again after them.

| Requirement | Implementation | Status |
|---|---|---|
| FR-001 | `ConfigStore.applySettings`, `locate`, `write` | ok |
| FR-002, FR-003 | `ConfigurationMerge.merge`, `mergeEntries`, `mergeArrangement`, `ConfigurationLogText.lines` | ok |
| FR-004 | `SettingsSession.takeOver`, `ConfigurationMerge.droppingPlaceholder` | ok |
| FR-005 | `ConfigurationMerge.reverting`, `SettingsSession.undo`, `saved` | ok |
| FR-006 | `ConfigStore.loadLocked`, `failedLocked`, `SettingsSession.retriesAfterRefresh` | ok |
| FR-007 | `LoginItemReconciliation`, `ResetTicketExpiryTracker.observe` (`isPlaceholder`) | ok |
| FR-008 | `Configuration.decodeSwitch` | ok |
| FR-009 | docs/configuration.md | ok |
| FR-010, FR-011 | `RecordSources`, `RefreshCoordinator`, `ObservationLog.updated` | ok |
| FR-012, FR-013, FR-020 | `ThresholdTracker.evaluate`, `noteIgnoredCodexWindow` | ok |
| FR-014, FR-015 | `ResetTicketExpiryTracker.record`, `configurationChanged`, `NotificationPresenter` | ok |
| FR-016 | `RefreshCoordinator` (`noDataLine`) | ok |
| FR-017, FR-018 | `ConfigStore.takeLoadNotes`, `ConfigurationLogText.reloaded`, `saved` | ok |
| FR-019 | `CredentialAlertTracker.takeNotes` | ok |
| FR-021 | once-only markers in each tracker, `ConfigurationLogText` | ok |
| FR-022 | `UsageCore` decides, the app target calls it | ok |
| FR-023 | notes in the eleven amended specs | ok |

## Test Suite Results

| Run | Result |
|---|---|
| Before the review | `make test` passed |
| After fix round 1 | `make test` passed (3,069 + 71 + 79 + 10 tests), `make app` and `make app-demo` built |
| After fix round 2, final code | 3,070 + 71 + 79 tests passed; 1 of the 10 wall-clock tests failed, so `make test` exited with an error |
| `make test-release` | 267 passed |
| `make app`, `make app-demo` | both built from the final code |

**The wall-clock tests** (`ClassifierStepTimingTests`, `MatchRuntimeTests`) passed or failed from run to run while other programs kept the load average between 8 and 13. In the last full run the classifier step took 53.7 ms against a limit of 50 ms. This branch does not touch the code they measure. As a control the same two suites ran alternately on an unchanged export of `main` and on the branch: `main` failed 1 of 4 runs (61.1 ms), the branch 1 of 3 (51.8 ms). No limit was changed. A run on an idle Mac is still due.

**Four `RefreshCoordinatorTests`** ran into their 5 second wait in one full run under the same load. The suite then passed alone and in both later full runs.

**Mutation checks:** the tests of FINDING-1, 12, 13 and 17 were run against code with the named mistake and failed as expected.

## Not Verified

- How SwiftUI orders the `onChange` and `onDisappear` callbacks at runtime, and whether it keeps the window's state after closing, was checked by reading only. The app was not started.
- The notification prompt, its answer and an error from the system were not produced with the real Notification Center.
- The login item was not changed on a real system.
