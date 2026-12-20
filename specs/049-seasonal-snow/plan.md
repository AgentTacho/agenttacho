# Implementation Plan: Seasonal Easter Eggs (Snow, Santa, New Year)

**Branch** `049-seasonal-snow` | **Date** 2026-12-20 | **Spec** [spec.md](spec.md)

**Input** Feature specification from `specs/049-seasonal-snow/spec.md`, brainstorm [49](../../brainstorm/49-seasonal-snow.md)

## Summary

A new SwiftPM target `Seasonal` holds everything: the season decision (calendar, toggle, hidden setting, demo build, greeting year), the snow simulation with per-catcher piles, the Santa flight, the fireworks, the drawing (SwiftUI `Canvas` inside a `TimelineView` that runs only while the dropdown is open) and the embedded Santa artwork. The app touches it through a short list of call sites: one overlay modifier on the dropdown panel, `.snowCatcher(...)` marks on tinted section bands, the footer band and bar tracks, a `.snowViewport()` mark on the sections' scroll view, a greeting row slot at the top of the sections, the `seasonalAnimations` field in `Configuration` with its toggle in Settings > General > Appearance, and the module and test target in `Package.swift`. The screenshot capture adds `-seasonalPreview off` to its launch arguments.

## Global Constraints

- Build and test only through the Makefile (`make test`, `make test-release`, `make app`, `make app-demo`) (constitution IV).
- No em or en dash anywhere; Conventional Commits; doc comments cite `spec 049 FR-xxx`.
- Time box: releasable by about Dec 23, 2026. Task order puts Santa (User Story 3) last so it can be cut.

## Technical Context

**Language/Version** Swift 5.10 tools (swift-tools-version 5.10), Swift 6 toolchain in use by the project

**Primary Dependencies** SwiftUI and AppKit only. `Seasonal` does not depend on `UsageCore`, so it stays removable and UsageCore never learns about it.

**Storage** `Configuration.seasonalAnimations` in the configuration file (optional stored value, reads as `true` when absent, same pattern as `dropdownTheme`). `UserDefaults.standard` for `seasonalGreetingYear` (Int) and `seasonalPreview` (String), behind a small store protocol so tests inject an in-memory store, as `ResetTicketNoticeStore` does.

**Testing** Swift Testing (`import Testing`) in a new `Tests/SeasonalTests` target, run by `make test`.

**Target Platform** macOS 14+ (Package.swift `.macOS(.v14)`): `TimelineView`, `Canvas`, `onGeometryChange` are available.

**Project Type** desktop app (menu bar), module added to the existing package.

**Performance Goals** Simulation and drawing at most 30 frames per second; at most about 120 live flakes; one `Canvas` draw for flakes, sleigh and fireworks, one small `Canvas` per visible pile. Under 10% of one core while open (SC-004).

**Constraints** Nothing runs while the dropdown is closed (FR-020): the `TimelineView` is paused (`.animation(minimumInterval:paused:)`) and no timers exist. The dropdown sets `.transaction { $0.animation = nil }`, so all motion comes from the timeline, never from SwiftUI implicit animations. Overlays use `.allowsHitTesting(false)` (FR-019).

**Scale/Scope** About 8 to 10 new source files in `Sources/Seasonal`, one test target, about 10 lines changed in the app outside the module.

## Constitution Check

| Principle | Status | Notes |
|---|---|---|
| I. Issue first, AI welcome, specs recommended | Pass | Maintainer's own feature, brainstorm 49 plus this spec. |
| II. Test-first, logic in UsageCore | **Exception** (see Complexity Tracking) | Logic lives in `Seasonal`, tested first in `SeasonalTests`; the app stays a thin layer that only places marks and the overlay. |
| III. Read-only, private by default | Pass | Reads no agent files, no network; writes only its own defaults keys and one config field. README "Security and privacy" unchanged (no credentials, no network). |
| IV. One build entry point | Pass | New targets build and test through the existing Makefile targets; no script changes besides the capture argument. |
| V. Screenshots and website follow the UI | Pass | See "Screenshots and website": no shot shows the Appearance page; capture forces the effects off. |

## Screenshots and website

| | |
|---|---|
| Shots that change | none: no captured shot shows Settings > General > Appearance, and FR-018 keeps every effect out of the dropdown shots |
| New shots | none |
| Demo scenario | unchanged; the demo build ignores the calendar and shows effects only through `seasonalPreview` (FR-017); `capture.sh` passes `-seasonalPreview off` and `test_screenshots.sh` asserts it |
| Website copy | none; the feature earns no landing page card (spec Assumptions) |

## Project Structure

### Documentation (this feature)

```text
specs/049-seasonal-snow/
├── spec.md
├── plan.md              # this file
├── research.md          # Phase 0 decisions
├── data-model.md        # Phase 1 entities
├── quickstart.md        # Phase 1 validation guide
├── contracts/
│   └── seasonal-api.md  # the module's surface for the app, defaults keys, launch argument
├── assets/
│   └── prepare-santa.sh # one-off: originals in ~/Downloads -> embedded PNG masks
└── tasks.md             # Phase 2 (/speckit-tasks)
```

### Source Code (repository root)

```text
Sources/Seasonal/
├── Season.swift              # Season enum, SeasonCalendar (date windows, FR-001), SeasonDecision (FR-012, FR-013, FR-015 to FR-017, FR-021, FR-024)
├── SeasonalStores.swift      # GreetingYearStore, PreviewSource protocols + UserDefaults implementations
├── SnowField.swift           # flakes, landing, cap and clearance, slide-off, piles per catcher, day reset (FR-003 to FR-008)
├── SantaFlight.swift         # delay, height, direction, duration, bob, frame index (FR-009, FR-010)
├── Fireworks.swift           # bursts over ~10 s, greeting fade timing (FR-011)
├── SeasonalController.swift  # @Observable (effect, greeting row, running) + @ObservationIgnored SeasonalScene; shared instance
├── SnowCatcher.swift         # .snowCatcher(clearance:isActive:), .snowViewport(), preference keys, pile drawing
├── SeasonalOverlay.swift     # .seasonalOverlay(...) modifier: TimelineView + Canvas, greeting row view
├── SantaArtwork.swift        # generated: embedded base64 PNG masks (4 frames + fallback)
└── SantaArtwork+Images.swift # @MainActor decode cache, fallback rules

Tests/SeasonalTests/
├── SeasonCalendarTests.swift
├── SeasonDecisionTests.swift
├── SeasonalStoresTests.swift
├── SeasonalControllerTests.swift
├── SnowFieldTests.swift
├── SnowPilesTests.swift
├── SantaFlightTests.swift
├── FireworksTests.swift
└── SantaArtworkTests.swift

Touched outside the module:
Package.swift                                  # Seasonal target, SeasonalTests target, AgentTacho dependency
Sources/UsageCore/Config/Configuration.swift   # seasonalAnimations (optional stored, default true)
Sources/AgentTacho/DropdownView.swift          # import, overlay, viewport mark, catcher marks in band() and pinnedFooter, greeting row slot
Sources/AgentTacho/RowBarView.swift            # catcher mark on the track (no new parameters)
Sources/AgentTacho/SettingsView.swift          # toggle + explanation on the Appearance page
scripts/screenshots/capture.sh                 # -seasonalPreview off in launch_demo
scripts/release/tests/test_screenshots.sh      # assert the argument
Tests/UsageCoreTests/...ConfigurationTests     # seasonalAnimations default and round trip
```

**Structure Decision** One new library target with its own test target, linked into the app in every build (not only the demo build, unlike `DemoMode`). Removing the feature: delete `Sources/Seasonal`, `Tests/SeasonalTests`, the two `Package.swift` entries and the dependency, the config field and toggle, and the marks in `DropdownView` and `RowBarView`.

## Design

### D1 Season decision (FR-001, FR-002, FR-012 to FR-017, FR-021, FR-024)

`SeasonCalendar.season(for date: Date, calendar: Calendar) -> Season` returns `.santa` (Dec 24 to 26), `.snow` (Dec 27 to 31), `.newYear` (Jan 1) or `.none`, using `calendar.dateComponents([.month, .day])` in the calendar's time zone (`Calendar.autoupdatingCurrent` in the app, fixed zones in tests).

`SeasonDecision.decide(date:calendar:enabled:preview:isDemoBuild:greetedYear:reduceMotion:) -> Decision` is a pure function returning the effect (`none`, `snow`, `santa`, `newYear`), whether it is forced, whether motion is reduced, the greeting year to display (the date's year, or the next year when the date is in December, for a preview), whether the greeting year must be stored, and the log message (or nil when FR-024 says not to log). Order: the demo build without a valid preview returns none and does not log, whatever the toggle and the date (FR-017); toggle off wins next (effect none; log only inside a season window or with a valid preview); a valid preview wins over the calendar (`newyear` never consults or stores the greeting year); otherwise the calendar, with New Year turning into none when `greetedYear == year`. A preview of `off` or anything unknown counts as no preview.

The decision is taken once per opening (FR-002) in `SeasonalController.opened(now:enabled:isDemoBuild:reduceMotion:)` and kept until `closed()`.

### D2 Snow (FR-003 to FR-008)

`SnowField` is a value type stepped with `step(dt:catchers:using:)` (catchers already carry `isInViewport`; `using` is the random generator):
- Flakes spawn across the panel width above the top edge, at a rate that keeps about 80 to 120 alive, with random radius 1 to 2.5 pt, fall speed 18 to 40 pt/s and a small horizontal sway, from an injected `RandomNumberGenerator` (seeded in tests).
- A catcher is `SnowCatcherInfo(id: UUID, minX, maxX, y, clearance, isInViewport)` in panel coordinates. Only catchers with `isInViewport` take snow. A flake lands when it crosses the edge's y inside its x range plus the current pile height at that column.
- Piles are per catcher id: a height array in 1 pt columns. Landing adds the flake's area spread over 2 to 3 columns, clamped at `min(cap 4 pt, clearance)` (FR-005); every step also trims each pile to its catcher's current clearance, so a clearance that drops later (the footer once the sections scroll) never leaves a pile over text, with a light smoothing so neighbors differ by at most 1 pt.
- Open ends (FR-006): an end is open unless it touches the panel border (x within 0.5 pt of 0 or the panel width) or another catcher's end at the same y; flakes landing within 3 pt of an open end are released to keep falling.
- `SnowPiles` (the piles dictionary plus the local day they belong to) lives in the controller, survives openings, is cleared when `opened` sees a different local day (FR-007), and drops piles whose catcher ids no longer report (FR-008).
- Reduce Motion (FR-021): no flakes; each catcher shows a static even layer of `min(2 pt, clearance)`.

Catchers report through `.snowCatcher(clearance:isActive:)`, a preference with an `Anchor<CGRect>` resolved in the overlay's `GeometryReader` into panel coordinates. `.snowViewport()` on the scroll view reports its visible frame and sets an environment flag for its content; a catcher inside it is in the viewport when its edge lies inside that frame, and every catcher outside it (the pinned footer) always counts as in the viewport. The piles are drawn by the catcher itself (an `.overlay(alignment: .top)` with `Canvas`, offset upward by the pile height, hit testing off), so they scroll and clip with their catcher without extra work.

Catchers in this release (FR-004): tinted section bands (`band()` passes `isActive: style == .tinted`; plain bands have no visible surface) with clearance 10 pt (the band above it has 10 pt bottom padding), the footer band with clearance 10 pt (0 while the sections scroll), and each bar track with clearance 3 pt (the track's top inset inside `RowBarView`, so piles stay inside the bar's own frame). Catchers carry no id from the app: `.snowCatcher(clearance:isActive:)` keeps its own `@State` UUID. The panel's content stays alive between openings and the `ForEach` ids are stable, so a catcher keeps its identity (and pile) across openings; a catcher that leaves the view tree stops reporting and its pile is dropped (FR-008). `isActive` is true for tinted bands only, so `band()` can mark every band. The footer's clearance is `bandPadding` while the sections fit and 0 once they scroll (`sectionsHeight > scrollHeight`), because scrolled row text then sits right above the footer edge (FR-005).

### D3 Santa (FR-009, FR-010)

`SantaFlight.plan(using rng)` picks delay 2 to 8 s, direction, vertical center within the panel's middle 70%, crossing duration 4 to 6 s, bob 2 pt at about 1.2 Hz; `position(at t, panelSize)` and `frameIndex(at t)` (4 frames, about 8 frames per second, order 1, 2, 3, 4) are pure. Drawn about 28 pt tall in the same `Canvas`, tinted with the panel's foreground (`.primary` resolved for the forced color scheme) at 0.85 opacity, mirrored for right to left. One flight per opening; the flight state belongs to the opening and resets on close (FR-009, spec US3 scenario 3). Under Reduce Motion no flight is planned.

### D4 New Year (FR-011 to FR-013)

The greeting row (`SeasonalGreetingRow`) is placed by the app as the first element of `sections()`, so its height joins the measured sections height and the panel sizes itself through the existing mechanism (FR-022 exception). It renders `EmptyView` unless the opening's effect is `newYear`; when shown it is 28 pt tall and keeps its height until close even if the toggle goes off (FR-015). `Fireworks` holds 16 to 20 bursts spread over 10 s (positions in the upper two thirds, 24 to 36 particles each, gravity, fade); the text "Happy New Year <year>" (callout, semibold, panel foreground) fades in over 0.6 s from t = 3 s while the fireworks go on (changed after walkthrough step 7, see spec Revision Notes). Reduce Motion: no bursts, text shown at full opacity from the start. The greeting year is stored in `opened(now:enabled:isDemoBuild:reduceMotion:)` when the decision says so (the row is shown in that opening).

### D4a State flow and redraw cost (FR-019, FR-020)

The controller splits observed from unobserved state, so a 30 fps simulation never re-renders `DropdownView`:
- Observed (`@Observable`): `effect`, `showsGreetingRow`, `greetingYear`, `running`, `reducedMotion`. These change at most at open, close and toggle changes.
- Unobserved (`@ObservationIgnored`): a reference-type `SeasonalScene` holding the `SnowField`, `SnowPiles`, catcher geometry, the Santa flight and the fireworks show.
- The overlay's `Canvas` closure, driven by `TimelineView(.animation(minimumInterval: 1/30, paused: !running))`, steps the scene from `context.date` and draws flakes, sleigh and fireworks. Mutating the unobserved scene there triggers no view update.
- Each catcher draws its pile in its own small `TimelineView(.animation(minimumInterval: 1/10, paused: !running))` + `Canvas` that reads the scene's pile for its UUID; when the effect is none (toggle off) catchers draw nothing but the piles stay in memory (FR-015).
- Concurrency: the controller and scene are `@MainActor`; `Canvas` renders synchronously on the main actor (`rendersAsynchronously` stays false); the decoded artwork cache is `@MainActor`. The package builds in Swift 5 language mode (tools 5.10), so these annotations keep the code clean under strict checking too.

The greeting row appears when `isOpen` turns true, which is when the panel becomes key, just after it is shown. The panel therefore grows by 28 pt in the first frame after appearing on the first Jan 1 opening. That is the opening itself, not a resize while the user reads; the plan accepts it and T024 checks it looks right.

### D5 Overlay and lifecycle (FR-019, FR-020, FR-015)

`.seasonalOverlay(isOpen:enabled:isDemoBuild:log:)` on the panel's `VStack`:
- On `isOpen` turning true: reads Reduce Motion (`NSWorkspace.shared.accessibilityDisplayShouldReduceMotion`), calls `controller.opened(now:…)`, records the start time.
- On `isOpen` false: `controller.closed()`; the `TimelineView` is paused.
- `enabled` turning false while open: the controller drops the running effect at once (the next frame draws nothing, well within 1 s); the greeting row keeps its height.
- A `TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !running))` drives one `Canvas` for flakes, sleigh and fireworks, `.allowsHitTesting(false)`, `.accessibilityHidden(true)`.

The controller is a single `@MainActor @Observable` instance (`SeasonalController.shared`) created with the real stores and `Calendar.autoupdatingCurrent`; tests create their own instances with in-memory stores and a fixed calendar.

### D6 Artwork (FR-010)

`assets/prepare-santa.sh` (in the spec folder, run once by hand, uses `magick`) turns the five originals listed in the spec Assumptions into PNG masks: frame 3 scaled to 2074 px wide and cropped 2048 x 512 at +1+88; all four frames cropped to the common content box plus 12 px padding; white to transparent with the darkness as alpha; resized to 96 px tall (enough for 28 pt at 3x); the static fallback likewise. The script prints a Swift file with base64 strings, written to `Sources/Seasonal/SantaArtwork.swift`. Embedding avoids a second SwiftPM resource bundle, which `build-app.sh` would not copy into the app (research R3). `SantaArtworkTests` checks that all five decode to images of the expected aspect ratio.

### D7 Logging (FR-024)

The decision carries the message; the overlay passes it to the `log` closure the app provides (`model.log.append(source: "seasonal", message:)`). Examples: `effect snow (calendar)`, `effect santa (preview), reduced motion`, `effect none: seasonal animations off`, `effect none: greeting already shown for 2027`.

## Complexity Tracking

| Deviation | Why needed | Simpler alternative rejected because |
|---|---|---|
| Logic outside UsageCore (constitution II), in a new `Seasonal` target | The feature must be removable in one piece if brainstorm 36 moves the dropdown into an `NSMenu` (FR-023); seasonal logic in UsageCore would spread it across the core's folders and tests | Putting the logic in UsageCore with drawing in the app: removal would touch two targets and their tests, and the season code would outlive the drawing by accident. The module keeps the same test-first discipline in `SeasonalTests`. |
| 16 changed lines in `Sources/AgentTacho` instead of at most 10 (SC-007, measured in T036 with `git diff --numstat main -- Sources/AgentTacho`: DropdownView 12, RowBarView 2, SettingsView 2, all additions) | Two `import Seasonal` lines, the 5-line `#if AGENTTACHO_DEMO` constant that tells the module it runs in the demo build (FR-017, research R6), the 2-line overlay call, the viewport mark, the greeting row slot, three catcher marks and the 2-line Settings toggle (FR-014). The throwaway removal build (module, test target, package entries, call sites, configuration field and its tests deleted on a scratch commit) passed `make test`, so removal stays a mechanical deletion | Folding the call sites further (several marks per line, the demo flag as a bundle id check inside the module) saves at most 5 lines at the cost of readability or of R6's compile-time decision; SC-007 is evolved to 16 lines instead |
| Base64-embedded artwork instead of a resource bundle | `build-app.sh` copies only `agenttacho_UsageCore.bundle`; a second bundle would need build script and test changes outside the module and risks the native resource accessor problem | Adding a bundle copy loop to `build-app.sh`: more call sites outside the module and release-script risk four days before Christmas. |

## Publication checklist

- No README or website copy changes (no shot, no card, no privacy change).
- Release notes mention the easter eggs and the "Seasonal animations" switch.

## Post-design constitution check

Unchanged from the table above: one documented exception (II) with a test target, no new data read from agents, Makefile-only builds, screenshots stay effect-free by construction.
