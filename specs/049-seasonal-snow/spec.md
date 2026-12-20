# Feature Specification: Seasonal Easter Eggs (Snow, Santa, New Year)

**Feature Branch** `049-seasonal-snow`

**Created** 2026-12-20

**Status** Draft

**Input** [Brainstorm 49](../../brainstorm/49-seasonal-snow.md)

## Clarifications

### Session 2026-12-20

- Q: Where do the stored greeting year and the hidden test mode live? → A: Both in the app's own user defaults, like the existing reset ticket notice store, under `seasonalGreetingYear` and `seasonalPreview` (values `snow`, `santa`, `newyear`). The "Seasonal animations" toggle lives in the configuration file with the other settings, as `seasonalAnimations`.
- Q: How does the demo build behave, so the screenshots stay free of seasonal effects on any date? → A: The demo build ignores the calendar: it shows a seasonal effect only when the hidden test mode selects one, and then the New Year greeting plays at every opening. The screenshot capture runs without the hidden test mode, so its images never show an effect (refined by FR-018: the capture actively overrides the setting at launch).
- Q: Should the app log seasonal decisions? → A: Yes, one info line in the diagnostics log per relevant opening that names the active effect and its source, or none and the reason (see FR-024).

## User Scenarios & Testing

### User Story 1 - Snow in the dropdown at Christmas (Priority: P1)

Between Christmas Eve and New Year's Eve, a user who opens the dropdown sees snowflakes falling over the panel. Flakes come to rest on the top edges of the panel's larger shapes and pile up there. The piles grow a little with each opening during the day and start bare again the next morning.

**Why this priority** Snow is the core of the Christmas surprise and the reason the feature exists this season. It also establishes the overlay, the season windows, the off switch and the hidden test mode that every other story reuses.

**Independent Test** Force the snow season with the hidden test mode, open the dropdown, watch flakes fall and settle on section bands, bar tracks and the footer edge, close and reopen, and confirm the piles are still there and slightly higher, then confirm clicks, hover and scrolling work as without snow.

**Acceptance Scenarios**:

1. **Given** the local date is between Dec 24 and Dec 31 and seasonal animations are on, **when** the user opens the dropdown, **then** snowflakes start falling over the panel and keep falling while it stays open.
2. **Given** snow is falling, **when** a flake reaches the top edge of a snow catcher (a section band, a usage bar track or the footer edge), **then** it comes to rest there and adds to the pile on that edge; flakes that reach text or empty space fall through.
3. **Given** a pile has reached its cap, **when** more flakes land on it, **then** the pile does not grow any higher and never covers numbers or status text.
4. **Given** a flake lands near an open end of an edge, **when** it settles, **then** it slides off that end instead of resting.
5. **Given** the dropdown was opened earlier the same day and snow piled up, **when** the user opens it again, **then** the earlier piles are shown at once and continue to grow.
6. **Given** piles exist, **when** local midnight passes or the app restarts, **then** the next opening starts with bare edges.
7. **Given** snow is falling, **when** the user clicks a row, hovers over it or scrolls, **then** the dropdown responds exactly as it does without snow.
8. **Given** the date is outside every season window and no test mode is set, **when** the user opens the dropdown, **then** no seasonal effect appears.

---

### User Story 2 - A one-time New Year greeting (Priority: P1)

On the first opening on Jan 1, a greeting row appears at the top of the dropdown; fireworks burst over the panel for about 10 seconds; after 3 seconds "Happy New Year <year>" fades in on that row while the fireworks go on, and stays while the dropdown is open. Later openings that year show nothing.

**Why this priority** The New Year greeting is the second half of the season the user asked for, and it ships with the snow.

**Independent Test** With a date source fixed to Jan 1 in a unit test and no stored greeting year, the first opening plays the greeting and stores the year; later openings and a simulated restart do not play it. By hand, the hidden test mode set to New Year shows the fireworks and the greeting at every opening.

**Acceptance Scenarios**:

1. **Given** the local date is Jan 1 and the greeting has not played for that year, **when** the user opens the dropdown, **then** a greeting row sits at the top of the dropdown, fireworks burst over the panel for about 10 seconds, and after 3 seconds "Happy New Year 2027" (the new year's number) fades in on that row while the fireworks go on, and stays while open.
2. **Given** the greeting already played for the current year, **when** the user opens the dropdown again, even after an app restart, **then** neither fireworks nor greeting appear.
3. **Given** the greeting for a year never played on Jan 1 (the Mac was off that day), **when** the user first opens the dropdown later, **then** the greeting does not play, because the New Year window is Jan 1 only.
4. **Given** the hidden test mode selects the New Year effect (in the regular or the demo build), **when** the user opens the dropdown, **then** fireworks and greeting play every time, regardless of the stored year.
5. **Given** the local date is Jan 1, **when** the dropdown is open, **then** no snow falls.

---

### User Story 3 - Santa flies by on the Christmas days (Priority: P2)

On Dec 24, 25 and 26, once per opening and after a random delay of 2 to 8 seconds, Santa's sleigh with four reindeer flies across the panel at a random height and in a random direction, with a gentle up and down bob and galloping reindeer.

**Why this priority** It is the highlight of the Christmas days but depends on the snow overlay and is the first piece to drop if time runs short before Dec 24.

**Independent Test** Force the Santa effect with the hidden test mode, open the dropdown, wait up to 8 seconds, and watch the sleigh cross the panel once, galloping, in either direction, without blocking clicks.

**Acceptance Scenarios**:

1. **Given** the local date is Dec 24, 25 or 26, **when** the user opens the dropdown and keeps it open, **then** after a random delay of 2 to 8 seconds the sleigh crosses the panel exactly once during that opening, on top of the falling snow.
2. **Given** the sleigh flies right to left, **when** it is drawn, **then** it is mirrored so Santa trails behind the reindeer in the direction of flight.
3. **Given** the dropdown closes before the sleigh appears or while it flies, **when** it is opened again, **then** a new random delay, height and direction are chosen for that opening.
4. **Given** the light or dark appearance, **when** the sleigh flies, **then** its silhouette is tinted to stay visible against that panel.
5. **Given** Dec 27 to Dec 31, **when** the dropdown is open, **then** snow falls but the sleigh does not fly.

---

### User Story 4 - Turn the easter eggs off (Priority: P1)

A user who does not want seasonal effects turns them off with one setting, "Seasonal animations", in Settings > General > Appearance. It is on by default.

**Why this priority** The maintainer required an off switch; without it the feature must not ship.

**Independent Test** In a season window, turn the setting off and open the dropdown: no snow, no Santa, no greeting. Turn it on again and the effects return.

**Acceptance Scenarios**:

1. **Given** a fresh installation or an existing configuration without the setting, **when** the app starts, **then** seasonal animations are on.
2. **Given** seasonal animations are off, **when** the user opens the dropdown during any season window, **then** no seasonal effect appears and nothing seasonal runs.
3. **Given** seasonal animations are off on Jan 1, **when** the user opens the dropdown, **then** the greeting does not play and the stored greeting year is not updated, so turning the setting on again later on Jan 1 still plays it once.
4. **Given** the dropdown is open with an effect running, **when** the app applies a configuration with the setting off (a hand edit of the configuration file, picked up at the next refresh; a change in Settings closes the dropdown first), **then** the effect disappears from the open dropdown within one second of that, and the next opening shows no effect.
5. **Given** the hidden test mode is set, **when** seasonal animations are off, **then** the setting wins and no effect appears.

---

### User Story 5 - Try the effects without changing the clock (Priority: P2)

The maintainer and testers force any effect on, regardless of the date, through a hidden setting that is not shown in Settings. The demo build uses the same mechanism.

**Why this priority** Without it, the effects can only be seen on a handful of days a year, which makes testing and review before Dec 24 impossible.

**Independent Test** Set the hidden test mode to each of its values in turn and open the dropdown: snow only, snow with Santa, New Year. Remove the value and confirm the date rules apply again.

**Acceptance Scenarios**:

1. **Given** the hidden test mode is set to snow, **when** the dropdown opens on any date, **then** the snow effect runs as on Dec 27.
2. **Given** it is set to Santa, **when** the dropdown opens, **then** snow and Santa run as on Dec 24.
3. **Given** it is set to New Year, **when** the dropdown opens, **then** fireworks and greeting play every time.
4. **Given** it holds an unknown value, **when** the dropdown opens, **then** it is ignored and the date rules apply.

---

### User Story 6 - Reduce Motion (Priority: P2)

A user with Reduce Motion on in the system's accessibility settings sees a calm version: a static dusting of snow on the snow catchers at Christmas, only the greeting line at New Year, and no flying sleigh.

**Why this priority** Respecting Reduce Motion is expected of every macOS app and costs little.

**Independent Test** Turn Reduce Motion on, force each effect with the test mode, and confirm nothing moves.

**Acceptance Scenarios**:

1. **Given** Reduce Motion is on in the snow season, **when** the dropdown opens, **then** a static thin layer of snow shows on the snow catchers and no flakes fall.
2. **Given** Reduce Motion is on in the New Year window, **when** the greeting plays, **then** no fireworks appear and the greeting line is shown without a fade.
3. **Given** Reduce Motion is on Dec 24 to 26, **when** the dropdown is open, **then** the sleigh does not fly.

### Edge Cases

- The dropdown resizes while snow lies on it (Details expanding or collapsing, rows appearing after a refresh): a pile stays attached to its own snow catcher and moves with it; a pile whose snow catcher disappears is removed.
- A snow catcher is scrolled out of view inside the dropdown's scroll area: its pile scrolls with it and is not drawn while out of view.
- The dropdown is open at local midnight between Dec 31 and Jan 1: the running effect continues until the dropdown closes; the next opening follows the new date.
- The dropdown is open at local midnight within the snow season: existing piles stay until the dropdown closes and are cleared for the next opening.
- The time zone changes while the app runs: the season windows and the midnight reset follow the new local calendar from the next opening.
- A very short opening (closed within a second): nothing breaks, the sleigh does not appear, and the New Year greeting counts as played, because its row was shown.
- The website screenshots are captured on a date inside a season window: the captured images show no seasonal effect.
- The Santa artwork is missing or unreadable: the sleigh is skipped silently and the other effects run.
- Reduce Motion changes, or the toggle is turned back on, while the dropdown is open: the change takes effect at the next opening; turning the toggle off still clears a running effect within one second of the app applying the change (FR-015).
- Several displays or a display with a different scale factor: effects are drawn sharply and at the same size in points.

## Requirements

### Functional Requirements

**Season windows**

- **FR-001**: The app MUST determine the active season from the Mac's local calendar and time zone at the moment the dropdown opens: snow from Dec 24 through Dec 31, Santa on Dec 24, 25 and 26 (in addition to snow), New Year on Jan 1 only. Outside these dates no seasonal effect is active.
- **FR-002**: The season MUST be fixed for the duration of one opening; a date change while the dropdown is open takes effect at the next opening.

**Snow**

- **FR-003**: In the snow season, snowflakes MUST start falling over the whole dropdown panel when it opens and keep falling while it stays open.
- **FR-004**: The dropdown MUST mark these shapes as snow catchers: the section bands, the usage bar tracks and the footer's top edge. Flakes MUST come to rest only on the top edges of snow catchers; text and empty space MUST NOT collect snow.
- **FR-005**: Each snow catcher MUST report its clearance, the free space above its top edge up to the nearest text or control. Each pile MUST stop growing at the lower of the cap (default 4 pt) and that clearance, so it never covers numbers or status text.
- **FR-006**: An open end is an end of a snow catcher's edge that does not touch the panel border or another snow catcher. A flake that settles within the slide-off distance (default 3 pt) of an open end MUST slide off that end and continue falling instead of resting.
- **FR-007**: Piles MUST persist across openings of the same local day and keep growing with each opening, up to the cap. They MUST be cleared at local midnight and MUST NOT be stored on disk, so an app restart also clears them.
- **FR-008**: A pile MUST stay attached to its snow catcher when the dropdown's layout changes or scrolls, and MUST be removed when its snow catcher disappears.

**Santa**

- **FR-009**: In the Santa days, the sleigh MUST cross the panel exactly once per opening, after a random delay of 2 to 8 seconds, at a random height within the panel, in a random direction, taking 4 to 6 seconds for the crossing, with a gentle vertical bob of about 2 pt (all tunable defaults).
- **FR-010**: The sleigh MUST be about 28 pt tall, MUST cycle through the four gallop frames so the reindeer run, MUST be mirrored for right-to-left flights, and MUST be tinted to stay visible against the light and the dark panel. If the gallop frames cannot be loaded, the static silhouette MUST be used; if neither loads, the sleigh MUST be skipped silently.

**New Year**

- **FR-011**: On Jan 1, the first opening of the year MUST add a greeting row at the top of the dropdown from the moment it opens, show fireworks bursting over the panel for about 10 seconds (16 to 20 bursts), and fade in "Happy New Year <year>" (the new year's number) on that row after 3 seconds while the fireworks go on; the text stays while the dropdown is open. The greeting row is the feature's only layout change (see FR-022). No snow falls on Jan 1.
- **FR-012**: The app MUST store the year for which the greeting last played, and MUST NOT play it again for that year, including after app restarts. The greeting counts as started once its row was shown in an opening, and the stored year MUST only be updated then; a greeting shown without motion under Reduce Motion counts as started.
- **FR-013**: When the hidden test mode selects New Year, the greeting MUST play at every opening regardless of the stored year, and MUST NOT update the stored year.

**Control and testing**

- **FR-014**: Settings > General > Appearance MUST offer a "Seasonal animations" toggle with the explanation "Snow at Christmas and a greeting on New Year's Day in the dropdown.", on by default, stored in the configuration file with the app's other settings (`seasonalAnimations`); a configuration without the value MUST read as on.
- **FR-015**: When the toggle is off, no seasonal effect MUST appear or run, the stored greeting year MUST stay unchanged, and an effect already showing in the open dropdown MUST disappear within one second of the app applying the changed setting. The app applies a change made in Settings at once (the dropdown is closed by then, because Settings takes the focus) and a hand edit of the configuration file at the next refresh, like every other hand edit. On Jan 1 the greeting row stays, empty, until the dropdown closes, so the dropdown does not resize.
- **FR-016**: A hidden setting in the app's user defaults (`seasonalPreview`), not shown in Settings, MUST force one effect regardless of the date: `snow` (as on Dec 27), `santa` (snow plus sleigh, as on Dec 24) or `newyear` (fireworks and greeting, every opening). Unknown values MUST be ignored. The toggle in FR-014 MUST win over the hidden setting.
- **FR-017**: The demo build MUST ignore the calendar and show a seasonal effect only when the hidden setting selects one, through the same mechanism as the regular build.
- **FR-018**: The screenshot capture MUST produce images without any seasonal effect, whatever the date of the capture and whatever value a tester left in the demo app's defaults: the capture MUST override the hidden setting at launch (for example `-seasonalPreview off` among the launch arguments), and a release test MUST check that it does.

**Behavior rules**

- **FR-019**: Seasonal drawing MUST NOT intercept clicks, hover, scrolling or keyboard input; the dropdown MUST behave exactly as without the effects.
- **FR-020**: All seasonal animation and timers MUST stop when the dropdown closes; no seasonal work MUST run while it is closed, apart from keeping the in-memory piles.
- **FR-021**: With the system's Reduce Motion setting on, nothing seasonal MUST move: the snow season shows a static thin layer of snow on the snow catchers, the New Year shows only the greeting line without fireworks or fade, and the sleigh does not fly.
- **FR-022**: Seasonal effects MUST NOT change the dropdown's size, layout, colors or contrast of its own content, with one exception: the New Year greeting row of FR-011, which is present from the start of the opening, so the dropdown never resizes while open.

**Separability**

- **FR-023**: All seasonal logic, drawing, artwork and tests MUST live in one dedicated module and its own test target. The rest of the app MUST touch it only through the call sites listed here, so the whole feature can be removed by deleting the module and those call sites. The call sites are: the overlay on the dropdown panel, the snow catcher marks, the greeting row slot, the `seasonalAnimations` field in the configuration (with its test suite in the configuration tests) and its toggle in Settings, the hookup of the module's log lines to the diagnostics log, and the module and test target entries in the package manifest. The screenshot override of FR-018 and its release test live outside the module; they are harmless after removal and may stay. This is a deliberate, documented exception to constitution II (logic in UsageCore). The module's tests MUST run as part of `make test`.

**Diagnostics**

- **FR-024**: During the season windows, or when the hidden setting holds a valid value, each opening MUST write one info line to the diagnostics log naming the active effect and its source (calendar or hidden setting), with a "reduced motion" qualifier when FR-021 applies, or none with its reason (toggle off, greeting already played this year). Openings outside the windows without the hidden setting MUST NOT log.

### Key Entities

- **Season**: the active seasonal effect for one opening (none, snow, Santa, New Year), derived from the local date, the toggle and the hidden test mode.
- **Snow catcher**: a dropdown shape whose top edge collects snow; identified so its pile follows it through layout changes.
- **Snow pile**: the snow resting on one snow catcher's edge, as a height profile along the edge, capped; kept in memory for the current local day.
- **Greeting record**: the year for which the New Year greeting last played; persisted in the app's user defaults (`seasonalGreetingYear`), not in the configuration file.
- **Santa artwork**: four gallop frames and a static fallback silhouette, black on white, converted to a tintable mask.

## Success Criteria

### Measurable Outcomes

- **SC-001**: In every season window and in each hidden test mode, falling snow and the fireworks appear within 0.5 seconds of opening the dropdown, the sleigh appears within its random delay plus 0.5 seconds, and no effect appears outside them.
- **SC-002**: With snow falling and a sleigh flying, every click, hover and scroll in the dropdown gives the same result as with seasonal animations off, in a manual pass over all row types.
- **SC-003**: With the dropdown closed, the app's average CPU use over 30 seconds (measured with `top` or Activity Monitor) during the snow season matches the same build with seasonal animations off within measurement noise.
- **SC-004**: While snow falls with the dropdown open, the app's average CPU use over 30 seconds stays below 10% of one core on an Apple silicon Mac, and a manual scrolling pass through a long dropdown shows no dropped or stuck frames compared with animations off.
- **SC-005**: No pile is ever taller than the lower of its cap and its snow catcher's clearance; a test that runs many openings in one day confirms the cap and the reset at the next local midnight.
- **SC-006**: Across 20 openings on Jan 1 with app restarts in between, the greeting plays exactly once; with the hidden test mode, it plays at all 20.
- **SC-007**: Removing the seasonal module and its call sites leaves a build that passes all other tests, with changes in no more than 16 lines outside the module, not counting the package manifest entries and the configuration field with its tests (counted in the plan; evolved from 10 during implementation, where the demo build flag and the Settings toggle took 7 of the 16 lines).

## Assumptions

- The dropdown stays a SwiftUI `MenuBarExtra` window for this season. If brainstorm 36 (the dropdown in a real `NSMenu`) lands, the seasonal module is deleted and the approach rethought, not ported.
- Timing: a release has to go out by about Dec 23, 2026 to reach users for Dec 24. If time runs short, Santa (User Story 3) is dropped first.
- The artwork is the set chosen in brainstorm 49, all black on white in `~/Downloads`, moved into the module's resources under ASCII names during implementation:
  - gallop frame 1 `santa-gallop-frame-1-redrawn.png`, frame 2 `santa-gallop-frame-2-redrawn.png`, frame 4 `santa-gallop-frame-4-redrawn.png` (2048 x 512 each);
  - gallop frame 3 `Santa mit vier Rentieren im Luftsprung.png` (2172 x 724), aligned to the others by scaling to 2074 px wide and cropping 2048 x 512 at +1+88; the rejected `santa-gallop-frame-3-redrawn.png` is not used;
  - static fallback `Santa mit Rentiergespann im Sprung.png` (2172 x 724);
  - all frames get a few pixels of padding, because frame 3's lowest hooves touch the bottom edge.
- The greeting text is English and not localized, like the rest of the app's UI.
- The snow catcher list (section bands, bar tracks, footer edge), the 4 pt cap, flake count, fall speed and frame rate are starting values the plan may tune within the requirements above.
- Snow piles are cosmetic, so losing them on an app restart is acceptable.
- No screenshot or website copy changes beyond what the new Settings toggle requires (constitution V); the plan names the affected shot or explains why none changes. The feature does not earn a landing page card.
- The Easter rabbit is out of scope (brainstorm 50).

## Revision Notes

- 2026-12-20 (walkthrough step 7): FR-011 and User Story 2 changed at the maintainer's request: the fireworks run about 10 seconds with more bursts (16 to 20 instead of 5 to 7); the greeting still fades in after 3 seconds, now while the fireworks continue.
- 2026-12-20 (walkthrough step 9): FR-015 and User Story 4 scenario 4 now measure the one second from the moment the app applies the changed setting. The app has no watcher on the configuration file: a hand edit reaches the app at the next refresh, and a change in Settings closes the dropdown before it applies, so "within one second of the change" could not be observed. The code path (clearing a running effect when the applied setting turns off) is unchanged and unit-tested.
