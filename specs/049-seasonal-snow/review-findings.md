# Deep Review Findings

**Date:** 2026-12-20
**Branch:** 049-seasonal-snow
**Rounds:** 3 fix rounds plus a final verification pass
**Gate Outcome:** PASS
**Invocation:** quality-gate (autonomous ship pipeline, oversight `never`)

## Summary

| Severity | Found | Fixed | Remaining |
|----------|-------|-------|-----------|
| Critical | 0 | 0 | 0 |
| Important | 8 | 8 | 0 |
| Minor | 21 | 19 | 1 (plus 1 rejected) |
| Notable | 5 | 1 acted on | 4 |
| **Total** | **34** | **27** | **5** |

**Agents completed:** 5/5 internal (correctness, architecture and idioms, security, production readiness, test quality), plus CodeRabbit (3 runs), Codex (4 runs) and two fresh fix-round verification agents.
**Agents skipped:** Goal Alignment (no pull request exists for this branch), Copilot (disabled in config and CLI not installed). cc-review delegation was not available; the built-in review ran.
**External tool notes:** the CodeRabbit CLI has no `--files` option, so the first run used `--base main --committed`. Its findings on spec artifacts (`specs/049-seasonal-snow/quickstart.md`) and on files outside this feature (`Sources/AgentTacho/SettingsSidebar.swift`, changed on main since the branch point) were excluded. Codex's sandbox cannot run `make test`; the orchestrator ran the suites.

Duplicates were merged: the frames-dictionary growth was reported by production readiness, correctness and Codex (one Minor finding); the yield-based greeting tests by the round 1 verification agent, Codex and CodeRabbit (one Important finding); the prune at close by Codex, CodeRabbit and the round 2 verification agent (one Important finding).

## Findings

### FINDING-1
- **Severity:** Important
- **Confidence:** 90
- **File:** Sources/Seasonal/SnowField.swift (step, landing)
- **Category:** external (correctness)
- **Source:** codex (round 0)
- **Round found:** 0
- **Resolution:** fixed (rounds 1 to 3)

**What is wrong:** every flake rested on the first snow catcher edge it reached. Section stripes alternate plain and tinted, so with two or more sections the second section's tinted band spans the full panel width with closed ends, and no flake ever fell below it.

**Why this matters:** FR-003 requires snow over the whole panel. With several accounts, snow fell only over the top section and nothing below the first tinted band ever collected a pile.

**How it was resolved:** each spawned flake now carries a rest depth. 40% rest on the first edge they reach (so edges near the top still collect snow); the others draw a depth spread over 1.5 panel heights, fall in front of every edge above it and rest on the first edge at or below it, and a third of those never rest. Round 1 first tried a 50% roll per edge, which Codex showed compounds over stacked edges (1 in 64 past six bands); round 2 replaced it with the depth, and round 3 added the first-edge share after Codex showed a uniform depth starves the top edges. Tests: `flakesFallPastStackedFullWidthBands` (six full-width bands and a track, every one collects snow, flakes still fall below the lowest after 60 s), `flakeRestsOnlyFromItsRestDepth`, and the spawn test checks both kinds of flakes.

### FINDING-2
- **Severity:** Important
- **Confidence:** 80
- **File:** Sources/Seasonal/SnowField.swift (spawn)
- **Category:** external (correctness)
- **Source:** codex (round 0), round 1 verification agent, codex (round 1)
- **Round found:** 0
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** the first flakes of an opening started up to a panel height above the top edge, so on a 640 pt dropdown all of them could still be out of view after 0.5 s; and on the first opening after launch a 1 pt tall first frame used up the first seed.

**Why this matters:** SC-001 requires falling snow within 0.5 s of opening.

**How it was resolved:** the first seed now spreads flakes from 40 pt above the top edge down to the panel's bottom, so snow shows at once, and it waits until the panel is at least 60 pt tall, as the fireworks already did. Tests: `flakesStartOverThePanelAndFall`, `firstSeedWaitsForTheRealPanelHeight`.

### FINDING-3
- **Severity:** Important
- **Confidence:** 75
- **File:** Sources/AgentTacho/DropdownView.swift (greeting row slot), Sources/Seasonal/SnowCatcher.swift (SnowViewportModifier)
- **Category:** external (correctness)
- **Source:** codex (round 0)
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the greeting row is the first element of the scrolled sections. A long dropdown closed while scrolled down keeps its offset, so the first Jan 1 opening inserted the greeting above the visible area while the year was already stored as greeted.

**Why this matters:** FR-011 and FR-012: the one-time greeting could be missed and never replayed.

**How it was resolved:** `snowViewport()` now wraps the sections' scroll view in a `ScrollViewReader` and scrolls the greeting row (`SeasonalGreetingRow.scrollID`) to the top when it appears. No call site changed (macOS 14 has no `ScrollPosition` API, and moving the row out of the scroll view would have broken the SC-007 line budget). See FINDING-29 for the remaining trade-off.

### FINDING-4
- **Severity:** Important
- **Confidence:** 90
- **File:** Sources/Seasonal/SeasonalController.swift (pileHeights), Sources/Seasonal/SnowCatcher.swift (SnowPileView)
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the Reduce Motion pile layer was computed twice: `SnowPileView` built it inline and never called the controller's reduced branch, which (with `SeasonalScene.staticLayer(for:)`) was dead in production and only reached by a test.

**Why this matters:** the FR-021 test checked a path the app never drew, and the two paths already differed.

**How it was resolved:** one function, `SeasonalController.pileHeights(for:width:clearance:)`, returns the static layer under Reduce Motion and the pile otherwise; `SnowPileView` always calls it. The scene path and `SnowPiles.staticLayer(for:)` were removed; `SnowPiles.staticLayer(width:clearance:)` replaces it. The test now opens the same day twice and proves the static layer wins over a real pile that stays in memory.

### FINDING-5
- **Severity:** Important
- **Confidence:** 85
- **File:** Tests/SeasonalTests/SeasonalControllerTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** FR-007, US1 scenarios 5 and 6 and SC-005 were tested only on the bare `SnowPiles` struct, never through the controller's open and close.

**Why this matters:** deleting the `startDay` call in `begin` or clearing piles in `end()` left every test green.

**How it was resolved:** `pilesPersistAcrossOpeningsAndResetAtMidnight` runs 16 openings on Dec 27, landing flakes in each, asserts the pile never shrinks and never exceeds the cap, then opens after midnight and expects bare edges.

### FINDING-6
- **Severity:** Important
- **Confidence:** 80
- **File:** Sources/Seasonal/SeasonalController.swift (scheduleGreeting), Tests/SeasonalTests/SeasonalControllerTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (rounds 1 and 2)

**What is wrong:** the greeting's hidden, fading, shown sequence, `running` turning false and the task's cancellation were never exercised; the real `Task.sleep` made them untestable.

**Why this matters:** US2 scenario 1, FR-015 and FR-020 depend on that sequence and on the cancellation.

**How it was resolved:** the sleep is injected (internal initializer parameter, `Task.sleep` by default). `greetingFadesInAfterTheShowAndStopsRunning` records the phase and seconds of each wait and awaits the task's value; `toggleOffOrCloseStopsThePendingGreeting` covers the toggle, the close and an immediate reopening (see FINDING-7 and FINDING-8).

### FINDING-7
- **Severity:** Important
- **Confidence:** 80
- **File:** Tests/SeasonalTests/SeasonalControllerTests.swift
- **Category:** test-quality
- **Source:** round 1 verification agent, codex (round 1), coderabbit (round 1)
- **Round found:** 1
- **Resolution:** fixed (round 2)

**What is wrong:** the first version of the new greeting tests counted 20 `Task.yield()` calls and assumed the greeting task had run, so the fade test could fail under load and the cancellation test could pass before the task resumed.

**Why this matters:** a flaky test and a vacuous guard test.

**How it was resolved:** the tests take the task handle (`greetingTask`) and await its value; the recording sleeper returns normally even when cancelled, so without the generation guard the cancellation test records two waits and reaches `.shown`.

### FINDING-8
- **Severity:** Minor
- **Confidence:** 70
- **File:** Sources/Seasonal/SeasonalController.swift (scheduleGreeting)
- **Category:** correctness
- **Source:** correctness agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** a normal return from `Task.sleep` was taken as proof the task was not cancelled. A sleep that ended just before `setEnabled(false)` or `closed()` could still set `.fading`, fading the greeting into the row FR-015 had emptied and running an unpaused timeline until close.

**Why this matters:** FR-015 and FR-020.

**How it was resolved:** a generation counter, bumped on open, close and toggle off, is checked after each sleep.

### FINDING-9
- **Severity:** Important
- **Confidence:** 80
- **File:** Sources/Seasonal/SeasonalController.swift (SeasonalScene frames)
- **Category:** external (correctness)
- **Source:** codex (round 2), coderabbit (round 2, unverified), round 2 verification agent (Notable)
- **Round found:** 2
- **Resolution:** fixed (round 3)

**What is wrong:** the round 2 fix for FINDING-10 pruned frames against the marks when the dropdown closed. Frames and marks arrive through separate SwiftUI callbacks, and `closed()` also runs once at first appearance with empty marks, so a live catcher could lose its frame and with it its pile.

**Why this matters:** FR-007 and FR-008.

**How it was resolved:** `SeasonalScene.updateMarks(_:)`, called from the marks' `onPreferenceChange`, drops only the frames of catchers that were marked before and are gone now, the same departure signal the piles already use; a frame that arrives before its first mark stays. Test: `framesLeaveWithTheirCatchers`.

### FINDING-10
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/Seasonal/SnowCatcher.swift (SnowCatcherModifier)
- **Category:** production-readiness
- **Source:** production readiness agent (also reported by: correctness agent, codex)
- **Round found:** 0
- **Resolution:** fixed (rounds 1 to 3)

**What is wrong:** `SeasonalScene.frames` only grew: every catcher identity wrote its frame all year and nothing removed it.

**Why this matters:** a slow leak in a long-lived singleton of a menu bar app that runs for weeks.

**How it was resolved:** every catcher, inert ones included, now reports a mark with `isActive`; `catchers()` skips inert ones; frames leave with their catcher's mark (FINDING-9). Round 1 tried `onDisappear`/`onAppear`, which the round 1 verification agent showed couples piles to MenuBarExtra lifecycle symmetry; it was removed.

### FINDING-11
- **Severity:** Minor
- **Confidence:** 85
- **File:** Sources/Seasonal/*.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** about 20 types were public although contracts/seasonal-api.md lets the app use only `seasonalOverlay`, `snowCatcher`, `snowViewport` and `SeasonalGreetingRow`.

**Why this matters:** FR-023's separability boundary was not enforced by the compiler.

**How it was resolved:** everything else is internal; the tests use `@testable import`.

### FINDING-12
- **Severity:** Minor
- **Confidence:** 80
- **File:** Tests/UsageCoreTests/ConfigurationTests.swift, spec.md FR-023 and SC-007
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the `seasonalAnimations` field's test suite lives in UsageCoreTests but was missing from FR-023's removal list.

**Why this matters:** removing the feature by the recipe would break that test target.

**How it was resolved:** FR-023 and SC-007 now name the field "with its test suite in the configuration tests"; the suite stays with the UsageCore code it tests.

### FINDING-13
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/AgentTacho/DropdownView.swift (footer catcher), research.md R7
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the footer's clearance drops to 0 while the sections scroll, without an explanation, and R7 recorded a fixed 10 pt.

**How it was resolved:** the call-site comment (same line) and R7 now state that scrolled text can sit right on the footer's edge.

### FINDING-14
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/AgentTacho/RowBarView.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the bar track's clearance was a literal 3, derived by hand from two constants of the same struct.

**How it was resolved:** `(Self.height - Self.trackHeight) / 2`, still one line.

### FINDING-15
- **Severity:** Minor
- **Confidence:** 75
- **File:** Sources/Seasonal/Fireworks.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** `FireworksShow.plan` and `greetingOpacity` took a `reducedMotion` flag that production always passed as false; the FR-021 rule actually lives in the scene and the controller.

**How it was resolved:** the parameters are gone; `reducedMotionPlansNoShow` tests the rule where it is enforced.

### FINDING-16
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/Seasonal/SeasonalController.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** `SeasonalScene.piles` had no callers.

**How it was resolved:** removed.

### FINDING-17
- **Severity:** Minor
- **Confidence:** 70
- **File:** Sources/Seasonal/Season.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** `Season` had an unused `String` raw value next to a `logName` switch that duplicated it, and `PreviewMode` an unused `CaseIterable`.

**How it was resolved:** `case newYear = "newyear"`, the log uses `rawValue`, `logName` and `CaseIterable` are gone.

### FINDING-18
- **Severity:** Minor
- **Confidence:** 80
- **File:** Sources/Seasonal/SeasonalController.swift (opened)
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** a nested ternary returned `.hidden` from two branches.

**How it was resolved:** `decision.effect == .newYear && decision.reducedMotion ? .shown : .hidden`.

### FINDING-19
- **Severity:** Minor
- **Confidence:** 70
- **File:** Sources/Seasonal/SnowCatcher.swift
- **Category:** architecture
- **Source:** architecture agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** a doc comment cited task T015 instead of a requirement.

**How it was resolved:** it cites FR-005.

### FINDING-20
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/SeasonalTests/SnowFieldTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** FR-006 was only tested 1.5 pt from an open end and only with neighbors at the same height.

**How it was resolved:** `landingBeyondTheSlideOffDistanceRests` (3.5 pt rests) and `endNextToACatcherAtAnotherHeightIsOpen`.

### FINDING-21
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/SeasonalTests/SeasonalControllerTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** FR-012's "a greeting shown without motion counts as started" and US4 scenario 3 (toggle off on Jan 1, on again later that day) had no controller-level test.

**How it was resolved:** `reducedMotionGreetingCountsAsPlayed` and `greetingAfterToggleBackOnPlaysOnce`.

### FINDING-22
- **Severity:** Minor
- **Confidence:** 80
- **File:** Tests/SeasonalTests/SnowPilesTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the Reduce Motion pile test set piles before `opened()`, which cleared them, so it never showed the static layer winning over a real pile.

**How it was resolved:** rewritten with FINDING-4.

### FINDING-23
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/SeasonalTests/FireworksTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the "all gone by 3 s" rule was checked for one seed only.

**How it was resolved:** `showShape` asserts `start + life <= 3` and no sparks at 3 s for 40 seeds.

### FINDING-24
- **Severity:** Minor
- **Confidence:** 70
- **File:** Tests/SeasonalTests/SantaFlightTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the bob was only bounded from above, so a flight without bob passed.

**How it was resolved:** the test also requires a deviation of at least 1.5 pt.

### FINDING-25
- **Severity:** Minor
- **Confidence:** 72
- **File:** Tests/SeasonalTests/SeasonalControllerTests.swift, FireworksTests.swift, SnowFieldTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** several scene effects were never asserted: flakes and spawning after close, the flight and flakes after toggle off, no snow on the New Year, a scrolled-out catcher keeping its pile.

**How it was resolved:** `closedStopsEverything` extended, `toggleOffDropsFlightAndFlakes`, `newYearLetsNoSnowFall`, `scrolledOutCatcherKeepsItsPile`.

### FINDING-26
- **Severity:** Minor
- **Confidence:** 75
- **File:** Tests/UsageCoreTests/ConfigurationTests.swift
- **Category:** test-quality
- **Source:** test quality agent
- **Round found:** 0
- **Resolution:** fixed (round 1)

**What is wrong:** the decoder's "a non-boolean value reads as on and does not fail the configuration" branch was untested.

**How it was resolved:** `nonBooleanValueReadsAsOn` decodes `"no"` and `0`.

### FINDING-27
- **Severity:** Minor
- **Confidence:** 70
- **File:** Tests/SeasonalTests/SnowFieldTests.swift
- **Category:** external (test-quality)
- **Source:** codex (final pass)
- **Round found:** 3
- **Resolution:** fixed (final pass)

**What is wrong:** three new tests indexed arrays after a non-fatal `#expect`, so a regression would trap and abort the test run.

**How it was resolved:** `try #require` before each index.

### FINDING-28
- **Severity:** Minor
- **Confidence:** 60
- **File:** Sources/Seasonal/SeasonalOverlay.swift (onChange of isOpen)
- **Category:** external
- **Source:** coderabbit (round 0, unverified)
- **Round found:** 0
- **Resolution:** rejected

**What is wrong (claimed):** a close path that does not deliver `isOpen = false` would leave the controller open, so the next opening would keep the previous decision.

**Why it was rejected:** `isOpen` is the dropdown's own flag, set false on `didResignKey`, the only close path; the same flag stops the dropdown's 30 s timer. The double notice on the first opening is absorbed because `isOpen` does not change.

**Merged reports.** The round 1 verification agent's deferred-seed finding is part of FINDING-2; the round 1 Codex compounding finding and the round 2 Codex upper-catcher finding are part of FINDING-1; the correctness agent's and Codex's frames findings are part of FINDING-10. Each is counted once in the summary.

## Remaining Findings

### FINDING-29
- **Severity:** Minor
- **Confidence:** 70
- **File:** Sources/Seasonal/SnowCatcher.swift (SnowViewportModifier)
- **Category:** external
- **Source:** codex (rounds 2 and 3, P3)
- **Resolution:** remaining

**What is wrong:** scrolling the greeting into view (FINDING-3) moves a dropdown left scrolled down to the top; the next ordinary opening also starts at the top.

**Why it stays:** this is the price of FR-012's recorded greeting being visible. It happens on one opening a year (or on New Year preview openings), FR-019 is about input, not the retained offset, and restoring the old offset needs an offset API macOS 14 does not offer to a modifier. The walkthrough can judge it by hand with the `newyear` preview.

## Notable Observations

### NOTABLE-1
- **File:** Sources/Seasonal/SnowCatcher.swift (SnowPileView)
- **Category:** production-readiness
- **Source:** production readiness agent
- **Description:** every active catcher runs its own 10 fps timeline and canvas while snow falls, scrolled-out ones included, and redraws its pile whether or not it changed.
- **Rationale:** the cost grows with the number of rows; SC-004 (under 10% of a core, smooth scrolling in a long dropdown) is measured by hand. A per-pile version counter or pausing piles outside the viewport would bound it.

### NOTABLE-2
- **File:** Sources/Seasonal/SantaArtwork+Images.swift
- **Category:** production-readiness
- **Source:** production readiness agent
- **Description:** a failed decode of the gallop frames or the fallback leaves no trace in the diagnostics log.
- **Rationale:** FR-010 wants the sleigh skipped silently for the user, but a broken regenerated artwork file would only be noticed on Dec 24 to 26; one log line on a Santa opening would surface it.

### NOTABLE-3
- **File:** Sources/Seasonal/SeasonalController.swift
- **Category:** architecture
- **Source:** architecture agent
- **Description:** `SeasonalController` and `SeasonalScene` each keep `effect`, `reducedMotion` and `openedAt`, and the log closure is injected by overwriting a property of the shared singleton on every opening.
- **Rationale:** the duplicated state can drift; one owner and a log passed into `opened(...)` would be simpler.

### NOTABLE-4
- **File:** Sources/Seasonal/SeasonalOverlay.swift, Sources/AgentTacho/DropdownView.swift
- **Category:** correctness
- **Source:** correctness agent
- **Description:** the opening's decision, and with it the greeting row, is taken when the panel becomes key, after it was ordered front with its previous layout, so on a greeting opening the panel may grow by 28 pt in its first frame.
- **Rationale:** FR-022 says the dropdown never resizes while open. This is probably a one-frame jump; check by hand with the `newyear` preview and either accept it or soften FR-022 to "after the first frame".

The round 1 verification agent's Notable (frame removal coupled to appear and disappear) was acted on; see FINDING-10.

## Post-Fix Spec Coverage

The fix loop removed code (the duplicate Reduce Motion path, unused API, the per-edge catch roll and the appear/disappear frame handling), so coverage was re-checked:

| Requirement | Implementation | Status |
|-------------|---------------|--------|
| FR-001, FR-002 | Season.swift `SeasonCalendar`, `SeasonDecision`; controller `opened` guard | ✓ |
| FR-003 | SnowField `spawn` (first seed over the panel), rest depth | ✓ |
| FR-004 | `snowCatcher` call sites, `SeasonalScene.catchers()` (active only), `landing` | ✓ |
| FR-005 | `SnowPiles.limit`, `preparePiles` trim, `deposit` | ✓ |
| FR-006 | `openEnd`, `isOpen` | ✓ |
| FR-007 | `SnowPiles.startDay` in `SeasonalScene.begin`; piles in memory | ✓ |
| FR-008 | catcher ids, `preparePiles`, `updateMarks`, viewport resolve | ✓ |
| FR-009, FR-010 | SantaFlight, SantaArtwork, `drawSleigh` | ✓ |
| FR-011 to FR-013 | controller greeting row, `scheduleGreeting`, greeting store; greeting scrolled into view | ✓ |
| FR-014 | `Configuration.seasonalAnimations`, Settings toggle | ✓ |
| FR-015 | `setEnabled(false)` with generation guard | ✓ |
| FR-016, FR-017 | `PreviewMode`, `UserDefaultsPreviewSource`, demo guard in `SeasonDecision` | ✓ |
| FR-018 | capture.sh `-seasonalPreview off`, test_screenshots.sh | ✓ |
| FR-019 | overlays `allowsHitTesting(false)`, `accessibilityHidden` | ✓ |
| FR-020 | timelines paused on `running == false`, task cancelled and generation bumped on close | ✓ |
| FR-021 | `pileHeights(for:width:clearance:)` static layer, no flight, no fireworks, greeting shown | ✓ |
| FR-022 | overlays only; greeting row the one layout change (see NOTABLE-4) | ✓ |
| FR-023 | module plus listed call sites; API narrowed to the contract | ✓ |
| FR-024 | `SeasonDecision` log message, log hookup | ✓ |

All spec requirements verified after the fix loop.

## Test Suite Results

| Round | Test Command | Exit Code | Failures | Status |
|-------|-------------|-----------|----------|--------|
| baseline | make test | 0 | 0 | passed (56 seasonal tests) |
| 1 | make test | 2 | 1 | `ClassifierStepTimingTests` timing test under load (load average 14); rerun passed |
| 1 (rerun) | make test | 0 | 0 | passed (68 seasonal tests) |
| 2 | make test | 0 | 0 | passed (70 seasonal tests) |
| 3 | make test | 0 | 0 | passed |
| 3 | make test-release | 0 | 0 | passed (267 release tests) |
| final | make test | 0 | 0 | passed (2948 + 70 + 79 + 10 tests) |

The one red run was an unrelated classifier timing test on a loaded machine; it passed on the immediate rerun without changes.
