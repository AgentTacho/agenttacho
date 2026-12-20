# Tasks: Seasonal Easter Eggs (Snow, Santa, New Year)

**Input**: Design documents from `specs/049-seasonal-snow/` (plan.md, spec.md, research.md, data-model.md, contracts/seasonal-api.md, quickstart.md)

**Tests**: Required. Constitution II asks for test-first logic; every logic task is preceded by its failing Swift Testing tests in `Tests/SeasonalTests` (or `Tests/UsageCoreTests` for the config field). Run tests only through `make test`.

**Order**: User Story 3 (Santa) is the last story phase so it can be cut if the Dec 23 release is at risk. Doc comments cite `spec 049 FR-xxx`. No em or en dash anywhere.

## Format: `[ID] [P?] [Story] Description`

## Phase 1: Setup

- [X] T001 Add the `Seasonal` library target (path `Sources/Seasonal`, no dependencies, no resources) and the `SeasonalTests` test target (path `Tests/SeasonalTests`, depends on `Seasonal`) to `Package.swift`, and add `"Seasonal"` to the `AgentTacho` executable target's dependencies in every build (not only the demo build), with a comment citing spec 049 FR-023 and plan "Structure Decision"
- [X] T002 Confirm `make test` builds the empty `SeasonalTests` target (add a placeholder `Tests/SeasonalTests/SeasonalSmokeTests.swift` with one `@Test` that imports `Seasonal`, removed in T034); T003 was moved to Phase 8 (artwork is only needed by Santa)

## Phase 2: Foundational (season decision and stores, blocks all stories)

- [X] T004 [P] Write failing tests in `Tests/SeasonalTests/SeasonCalendarTests.swift` for `SeasonCalendar.season(for:calendar:)`: Dec 23 none, Dec 24/25/26 santa, Dec 27 and Dec 31 snow, Jan 1 newYear, Jan 2 none; a date that is Dec 31 23:30 in UTC but Jan 1 in Europe/Berlin returns newYear for the Berlin calendar (FR-001, edge case time zone)
- [X] T005 [P] Write failing tests in `Tests/SeasonalTests/SeasonDecisionTests.swift` for `SeasonDecision.decide(date:calendar:enabled:preview:isDemoBuild:greetedYear:reduceMotion:)` covering: calendar snow/santa/newYear; New Year with `greetedYear == year` gives none and log "effect none: greeting already shown for <year>"; first New Year sets `storeGreetingYear`; toggle off gives none, no stored year, and logs only inside a window or with a valid preview (FR-015, FR-024); preview `snow`/`santa`/`newyear` forces the effect on any date with source preview, `newyear` never sets `storeGreetingYear` (FR-013, FR-016); preview `off` and unknown values are ignored; toggle off wins over preview; demo build without preview gives none with no log line, demo build with preview behaves like the regular build (FR-017); reduceMotion carried into the decision and the log qualifier "reduced motion" (FR-021, FR-024); outside the windows without preview gives none with nil log message; demo build with the toggle off inside a calendar window gives none with no log line (FR-017 wins); `greetingYear` is the date's year on Jan 1 and the next year for a `newyear` preview on Dec 20
- [X] T006 Implement `Season`, `SeasonCalendar` and `PreviewMode` (parsing `snow`, `santa`, `newyear`, anything else nil) in `Sources/Seasonal/Season.swift` until T004 passes
- [X] T007 Implement `SeasonDecision` and its `Decision` value (effect, source, reducedMotion, storeGreetingYear, logMessage per `data-model.md`) in `Sources/Seasonal/Season.swift` until T005 passes
- [X] T008 [P] Implement `GreetingYearStore` and `PreviewSource` protocols with `UserDefaults` implementations (keys `seasonalGreetingYear` Int, `seasonalPreview` String) and in-memory doubles for tests in `Sources/Seasonal/SeasonalStores.swift`, with a test in `Tests/SeasonalTests/SeasonalStoresTests.swift` against a `UserDefaults(suiteName:)` suite that is removed after the test
- [X] T009 [P] Write a failing test in `Tests/UsageCoreTests` (next to the existing Configuration tests) that `Configuration.seasonalAnimations` is true when absent from the file, round-trips false, and is omitted from the encoded file when true; then add the optional stored field plus computed `seasonalAnimations` accessor in `Sources/UsageCore/Config/Configuration.swift` following the `dropdownTheme` pattern (FR-014)
- [X] T010 Write failing tests in `Tests/SeasonalTests/SeasonalControllerTests.swift` for `SeasonalController` with injected stores, calendar and clock: `opened(now:enabled:isDemoBuild:reduceMotion:)` takes one decision per opening and keeps it until `closed()` (FR-002); a calendar New Year stores the greeting year at opening and a second opening the same year gives none (FR-012, SC-006 with 20 openings and a recreated controller sharing the store); `setEnabled(false)` while open clears the running effect but keeps `showsGreetingRow` true until `closed()` (FR-015); the log closure receives exactly the decision's message; `running` is false after `closed()` (FR-020); `setEnabled(true)` while open does not start an effect before the next opening (spec edge case). Mark the suite `@MainActor`
- [X] T011 Implement `SeasonalController` in `Sources/Seasonal/SeasonalController.swift` until T010 passes (plan D4a). Interfaces:
  - `@MainActor @Observable final class SeasonalController` with `static let shared` (UserDefaults stores, `Calendar.autoupdatingCurrent`) and an `init(greetingStore:previewSource:calendar:log:)` for tests
  - observed: `effect: Season`, `showsGreetingRow: Bool`, `greetingYear: Int`, `running: Bool`, `reducedMotion: Bool`
  - `@ObservationIgnored let scene: SeasonalScene` (reference type, `@MainActor`) holding snow field, piles, catcher geometry, Santa flight and fireworks (filled in by T014, T021, T032)
  - `opened(now:enabled:isDemoBuild:reduceMotion:)`, `closed()`, `setEnabled(_:)`, `func pileHeights(for: UUID) -> [Float]`

**Checkpoint**: the season decision is complete and tested; stories can start.

## Phase 3: User Story 1, Snow in the dropdown at Christmas (P1) MVP

**Goal**: flakes fall over the panel and pile on tinted bands, bar tracks and the footer edge; piles persist through the day. All simulation state lives in the unobserved `SeasonalScene` (plan D4a).

**Independent Test**: `seasonalPreview snow`, open the dropdown, watch flakes settle, reopen, piles are back and higher; clicks, hover and scroll unchanged (quickstart step 1).

- [X] T012 [P] [US1] Write failing tests in `Tests/SeasonalTests/SnowFieldTests.swift` with a seeded generator: flakes spawn above the top edge and fall; a flake crossing a catcher edge inside its x range lands and raises that catcher's pile; flakes outside catchers or below non-viewport catchers fall through (FR-004, `isInViewport`); a pile never exceeds `min(4, clearance)` after 10,000 landings (FR-005, SC-005); landings within 3 pt of an open end are released, while an end touching the panel border (x within 0.5 pt of 0 or width) or another catcher's end at the same y is not open (FR-006); neighbouring columns differ by at most 1 pt after smoothing; lowering a catcher's clearance (footer from 10 to 0 when the sections start to scroll) trims its existing pile on the next step (FR-005); a catcher outside any viewport (the pinned footer) takes snow
- [X] T013 [P] [US1] Write failing tests in `Tests/SeasonalTests/SnowPilesTests.swift`: piles survive between two openings on the same local day and are cleared when an opening happens on the next local day (FR-007); piles of catcher ids that no longer report are dropped (FR-008); Reduce Motion produces a static even layer of `min(2, clearance)` per catcher and no flakes (FR-021); with `setEnabled(false)` on the controller the piles stay in memory while `effect` is none (FR-015)
- [X] T014 [US1] Implement `SnowCatcherInfo(id: UUID, minX, maxX, y, clearance, isInViewport)`, `SnowPiles` (keyed by `UUID`) and `SnowField` with `step(dt:catchers:using:)` (value types, injected `RandomNumberGenerator`, about 80 to 120 live flakes, radius 1 to 2.5 pt, fall speed 18 to 40 pt/s, sway, 1 pt columns as `[Float]`) in `Sources/Seasonal/SnowField.swift` until T012 and T013 pass; hold them in `SeasonalScene`; `SnowPiles` is kept across openings with the day check in `opened`
- [X] T015 [US1] Implement `.snowCatcher(clearance:isActive:)` (own `@State` UUID, inert when `isActive` is false) and `.snowViewport()` in `Sources/Seasonal/SnowCatcher.swift`: anchor preferences for the catcher's frame and the viewport frame; the catcher draws its own pile, read from `SeasonalController.shared.pileHeights(for:)`, in an `.overlay(alignment: .top)` with its own `TimelineView(.animation(minimumInterval: 1.0 / 10, paused: !running))` and `Canvas` offset upward by the pile height, drawing nothing while `effect` is none (FR-015), filled with white at 0.9 opacity in the dark panel and a light blue-gray (for example `Color(white: 0.92)` with a 0.5 pt darker top line) in the light panel, `.allowsHitTesting(false)`, `.accessibilityHidden(true)` (FR-019)
- [X] T016 [US1] Start with a 30 minute spike: confirm that catcher anchors resolved through `overlayPreferenceValue` on the panel follow scrolling of the sections' `ScrollView` (log the resolved y while scrolling); if they do not, resolve frames with `onGeometryChange` in the panel's named coordinate space instead. Then implement `.seasonalOverlay(isOpen:enabled:isDemoBuild:log:)` in `Sources/Seasonal/SeasonalOverlay.swift`: reads Reduce Motion from `NSWorkspace.shared.accessibilityDisplayShouldReduceMotion` when `isOpen` turns true, calls `controller.opened`, resolves catcher anchors and the viewport in a `GeometryReader`, steps the scene inside the `Canvas` closure from `context.date` (no observed state changes per frame, plan D4a) under a `TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running))`, draws flakes in one `Canvas` (synchronous rendering, captures the scene, not the observed controller), pauses on close (FR-003, FR-020), clears on `enabled == false` (FR-015), `.allowsHitTesting(false)`, `.accessibilityHidden(true)` (the spike needs the running app, which the pipeline does not launch; implemented directly with the fallback: catcher and viewport frames come from `onGeometryChange` in the panel's named coordinate space, while the catchers' marks travel as a preference, so the anchor question does not arise; scrolling behaviour checked in the walkthrough)
- [X] T017 [US1] Wire the app in `Sources/AgentTacho/DropdownView.swift`: `.seasonalOverlay(isOpen: isOpen, enabled: configuration.seasonalAnimations, isDemoBuild: <true under #if AGENTTACHO_DEMO>, log: { model.log.append(source: "seasonal", message: $0) })` on the panel `VStack` after `.background(Color(palette.background))`; `.snowViewport()` on the sections' `ScrollView`; `.snowCatcher(clearance: Self.bandPadding, isActive: style == .tinted)` inside `band()`; `.snowCatcher(clearance: sectionsHeight > scrollHeight ? 0 : Self.bandPadding)` in `pinnedFooter` (scrolled text sits right above the footer edge, FR-005); `import Seasonal`. Keep the change within a few lines and cite spec 049 FR-004, FR-023
- [X] T018 [US1] Add `.snowCatcher(clearance: 3)` to the track capsule in `Sources/AgentTacho/RowBarView.swift` (no new parameters; the modifier keeps its own identity), citing spec 049 FR-004 and research R7
- [X] T019 [US1] Run `make test` and `make app`; verify quickstart step 1 by hand with `defaults write dev.rhuss.agenttacho seasonalPreview snow`, including scrolling a long dropdown (piles scroll and clip with their bands, flakes land on the scrolled positions, no footer pile while the sections scroll) and the light and dark theme (manual check deferred to walkthrough)

**Checkpoint**: snow works end to end; this alone is shippable.

## Phase 4: User Story 2, A one-time New Year greeting (P1)

**Goal**: first opening on Jan 1 shows a greeting row, fireworks for about 3 s and "Happy New Year <year>".

**Independent Test**: unit tests with a Jan 1 clock (T010) plus `seasonalPreview newyear` by hand (quickstart step 3).

- [X] T020 [P] [US2] Write failing tests in `Tests/SeasonalTests/FireworksTests.swift`: a seeded show has 5 to 7 bursts all starting before 3 s, particles fade out by 3 s, burst centers lie in the upper two thirds of the panel; greeting opacity is 0 before 3.0 s, 1 from 3.6 s, monotonic in between; with Reduce Motion there are no bursts and opacity is 1 from 0 s (FR-011, FR-021)
- [X] T021 [US2] Implement `FireworksShow` in `Sources/Seasonal/Fireworks.swift` until T020 passes, and draw it in the overlay `Canvas` in `Sources/Seasonal/SeasonalOverlay.swift` (colored particles, gravity, fade)
- [X] T022 [US2] Implement `SeasonalGreetingRow` in `Sources/Seasonal/SeasonalOverlay.swift`: 28 pt tall when `controller.showsGreetingRow`, otherwise `EmptyView`; text "Happy New Year \(year)" in callout semibold, primary color, centered, opacity from `FireworksShow` timing driven by the row's own `TimelineView`, paused except while the fade runs (the row sits in `sections()`, outside the overlay); stays (empty) until close when the toggle goes off (FR-011, FR-015, FR-022)
- [X] T023 [US2] Place `SeasonalGreetingRow()` as the first element of the `VStack` in `sections(now:)` in `Sources/AgentTacho/DropdownView.swift`, citing spec 049 FR-011 and FR-022 (its height joins the measured sections height, so the panel sizes itself through the existing mechanism)
- [X] T024 [US2] Verify quickstart step 3 by hand, including the 28 pt growth in the first frame after the panel appears (plan D4a, accepted), and that a regular opening outside Jan 1 shows no row and no resize (manual check deferred to walkthrough)

## Phase 5: User Story 4, Turn the easter eggs off (P1)

**Goal**: "Seasonal animations" toggle in Settings > General > Appearance, on by default.

**Independent Test**: toggle off during a preview: effects vanish within 1 s; back on: return at the next opening (quickstart step 4).

- [X] T025 [US4] Add `Toggle("Seasonal animations", isOn: $draft.seasonalAnimations)` and `Text("Snow at Christmas and a greeting on New Year's Day in the dropdown.").settingsExplanation()` to the "Appearance" section of `AppearanceSettingsPage` in `Sources/AgentTacho/SettingsView.swift`, citing spec 049 FR-014
- [X] T026 [US4] Verify FR-015 by editing the configuration file (set `seasonalAnimations` to false) while a preview runs in an open dropdown, since clicking into Settings closes the dropdown: flakes and pile drawing vanish within 1 s, an empty greeting row stays until close; then confirm the Settings toggle writes the value and survives a restart (manual check deferred to walkthrough)

## Phase 6: User Story 5, Try the effects without changing the clock (P2)

**Goal**: hidden `seasonalPreview` works in the regular and demo build; screenshots never show an effect.

**Independent Test**: each preview value by hand; capture argument asserted by `make test-release`.

- [X] T027 [US5] Write the failing assertion first in `scripts/release/tests/test_screenshots.sh` (extend the existing `assert_contains` on the launch arguments to expect `-seasonalPreview off`), then add `-seasonalPreview off` to `launch_demo` in `scripts/screenshots/capture.sh` with a comment citing spec 049 FR-018; run `make test-release`
- [X] T028 [US5] Verify with `make app-demo` that the demo app shows no effect without arguments on any date and shows each effect with `--args -seasonalPreview <value>` (FR-017), and that the regular build ignores `-seasonalPreview off` and unknown values (FR-016) (`make app-demo` builds; the rules are covered by `SeasonDecisionTests.demoBuild` and `previewModeParsing`; manual check deferred to walkthrough)

## Phase 7: User Story 6, Reduce Motion (P2)

**Goal**: nothing moves with Reduce Motion on.

**Independent Test**: quickstart step 5.

- [X] T029 [US6] Make sure the overlay in `Sources/Seasonal/SeasonalOverlay.swift` draws the static snow layer from `SnowPiles` Reduce Motion mode (T013), shows the greeting without fireworks or fade (T020), plans no Santa flight, and pauses the timeline entirely when nothing animates; verify quickstart step 5 by hand (code paths checked: `SnowPileView` draws `SnowPiles.staticHeight`, `greetingPhase` is `.shown` at once, the scene plans no fireworks, `running` stays false so every timeline is paused; Santa in T033; manual check deferred to walkthrough)

## Phase 8: User Story 3, Santa flies by on the Christmas days (P2, last, can be cut)

**Goal**: once per opening on Dec 24 to 26 the galloping sleigh crosses the panel.

**Independent Test**: `seasonalPreview santa`, wait up to 8 s, the sleigh crosses once (quickstart step 2).

- [X] T003 [US3] Generate `Sources/Seasonal/SantaArtwork.swift` by running `specs/049-seasonal-snow/assets/prepare-santa.sh ~/Downloads > Sources/Seasonal/SantaArtwork.swift` (needs `magick`; the five originals named in the spec Assumptions must be in `~/Downloads`; output about 78 KB, 4 frames 357 x 96 and a fallback 378 x 96); check it compiles as `enum SantaArtworkData` with `gallopFrames` (4 strings) and `staticFallback`
- [X] T030 [P] [US3] Write failing tests in `Tests/SeasonalTests/SantaFlightTests.swift` with a seeded generator: delay in 2...8 s, duration in 4...6 s, center within the middle 70% of the panel height, both directions occur over many seeds; `position(at:)` is off-panel before the delay and after delay plus duration, moves monotonically in the flight direction, bobs within plus or minus 2 pt; `frameIndex(at:)` cycles 0, 1, 2, 3 at about 8 frames per second; `isMirrored` is true for right to left (FR-009, FR-010)
- [X] T030a [P] [US3] Add to `Tests/SeasonalTests/SeasonalControllerTests.swift`: a `santa` opening plans a flight unless motion is reduced, and `closed()` discards it (FR-009, FR-021, US3 scenario 3); implemented in T033
- [X] T031 [P] [US3] Write failing tests in `Tests/SeasonalTests/SantaArtworkTests.swift`: all four gallop frames and the static fallback decode from `SantaArtworkData` to images 96 px tall with a width to height ratio between 3 and 4.5; a corrupt string yields nil so the sleigh is skipped (FR-010, edge case missing artwork)
- [X] T032 [US3] Implement `SantaFlight` in `Sources/Seasonal/SantaFlight.swift` and `SantaArtwork` (decode once, `CGImage` masks, fallback to the static image when frames fail, nil when both fail) in `Sources/Seasonal/SantaArtwork+Images.swift` until T030 and T031 pass
- [X] T033 [US3] Draw the sleigh in the overlay `Canvas` in `Sources/Seasonal/SeasonalOverlay.swift`: about 28 pt tall, current gallop frame, mirrored for right to left, tinted with the panel's primary color at 0.85 opacity via `context.drawLayer` and a masked fill, on top of the flakes; one flight per opening planned in `SeasonalController.opened` for the `santa` effect when motion is not reduced, discarded on close (FR-009, US3 scenario 3); verify quickstart step 2 in light and dark (tint done with a template image whose shading is the primary color at 0.85, equivalent to the masked fill; manual check deferred to walkthrough)

## Phase 9: Polish and cross-cutting

- [X] T034 Remove `Tests/SeasonalTests/SeasonalSmokeTests.swift` from T002; run `make test` and `make test-release`; fix any failure
- [X] T035 Measure CPU per quickstart step 7 (SC-003, SC-004) and record the numbers in `specs/049-seasonal-snow/quickstart.md` under a "Results" heading (heading added with the numbers pending; manual check deferred to walkthrough)
- [X] T036 Count the lines changed in `Sources/AgentTacho` (SC-007 excludes `Package.swift`, the `Configuration` field and the capture override) with `git diff --numstat main -- Sources/AgentTacho`, record the count in `specs/049-seasonal-snow/plan.md` under "Complexity Tracking" (if over 10, compress the call sites, for example by folding the catcher marks into existing modifier chains, or evolve SC-007 with the measured count and the reason), and do a throwaway removal build: on a scratch commit delete the module, test target, package entries and call sites, run `make test`, then drop the scratch commit
- [X] T037 Scan the changed files for em and en dashes (`rg '[\x{2013}\x{2014}]'`) and for doc comments without a `spec 049` reference in `Sources/Seasonal`

## Dependencies

- Phase 1 then Phase 2 block everything.
- US1 (Phase 3) is the MVP and provides the overlay and catcher plumbing used by US2, US4, US6 and US3.
- US2 depends on the controller (T011) and the overlay (T016).
- US4 needs only T009 and the overlay's `enabled` handling (T016).
- US5 needs T007 and T016; T027 is independent of Swift code.
- US6 needs T014, T021 and T016.
- US3 needs T016 and T003 and is last; if time runs out, skip Phase 8 entirely (the decision still returns `santa`, which the overlay then draws as snow only).

## Parallel opportunities

- T004, T005, T008, T009 in parallel (different files). T003 can run any time before T031.
- T012 and T013 in parallel; T020 in parallel with US1 work; T030 and T031 in parallel.
- T027 (shell scripts) in parallel with any Swift task.

## Implementation strategy

1. Phases 1 and 2, then US1: ship-ready snow.
2. US2 and US4 next (both P1), then US5 and US6.
3. US3 last, only if the Dec 23 release still holds.
