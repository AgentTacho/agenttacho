# Brainstorm: Seasonal Easter Eggs (Snow, Santa, New Year)

**Date:** 2026-12-20
**Status:** spec-created (spec 049, merged)

## Problem Framing

A small seasonal surprise in the dropdown: snow over Christmas, Santa's sleigh on the Christmas days, and a one-time New Year greeting. The dropdown is opened for a few seconds at a time, which suits a light touch. The goal is delight without any cost to the dropdown's job: every number stays readable, every click works, and nothing runs while the dropdown is closed.

Timing: the maintainer wants it out for Christmas 2026 if possible (the brainstorm is on Dec 20), but done properly rather than as a hack.

The dropdown is a SwiftUI `MenuBarExtra` window today. Brainstorm 36 (dropdown in a real `NSMenu`) is still active; in an `NSMenu` each row is its own view, so a single animation across the whole panel would need a different approach. The implementation must therefore be separable: if 36 lands, the seasonal code is thrown away and the approach rethought, not ported.

Non-goals and anti-goals:
- Not a framework for arbitrary holidays or themes.
- Failure even if it technically works: snow covering numbers or status colors, clicks or scrolling blocked, CPU use while the dropdown is closed, effects in the website screenshots by accident, or seasonal code spread through the dropdown so it cannot be removed cleanly.
- The Easter rabbit is out of scope here; it is kept as idea #50.

## Approaches Considered

### A: Own module with `.snowCatcher()` markers (chosen)
- A separate `Seasonal` target holds the date windows, the snow pile model, Santa, the fireworks and the drawing (SwiftUI `Canvas` driven by a timeline). `DropdownView` gets one overlay, a `.snowCatcher()` marker on the shapes that collect snow (they report their top edges to the overlay), and the settings toggle.
- Pros: the marked shapes are the only reliable source for where edges are; the snow model is plain logic and unit-testable (landing, cap, sliding off open edges, midnight reset); removing it means deleting the target and about 6 lines in the app.
- Cons: a deliberate exception to Constitution II (logic in UsageCore), so the feature stays deletable in one piece; its tests live in its own test target.

### B: Overlay that finds edges from a snapshot
- Pros: no markers, the cleanest to remove.
- Cons: guessing edges from pixels is brittle (dark mode bands barely contrast with the panel), and snapshots cost CPU while the dropdown is open.

### C: SpriteKit with physics
- Pros: piling comes for free from the physics engine.
- Cons: many resting bodies cost CPU; transparent `SKView`s inside the `MenuBarExtra` window are a known source of quirks; hard to unit test.

## Decision

Approach A: a self-contained `Seasonal` module with `.snowCatcher()` markers in the dropdown, scoped to snow, Santa and the New Year greeting. The Easter rabbit follows in a later brainstorm (#50).

## Key Requirements

**Season windows** (local calendar of the Mac):
- Snow from Dec 24 through Dec 31.
- Santa's sleigh on Dec 24, 25 and 26, on top of the snow.
- New Year on Jan 1 (no snow that day).
- Dates follow the local time zone, so New Year starts at the user's own midnight. *(my call: the greeting should match the user's own clock)*

**Snow:**
- Flakes start falling when the dropdown opens and keep falling while it is open.
- Flakes come to rest on the top edges of marked shapes: section bands, the usage bar tracks and the footer edge. Text does not collect snow. *(my call: keeps numbers clear)*
- Piles stop growing at a small cap of a few points so they never cover numbers or status text. *(my call)*
- Snow that lands near an open end of an edge slides off.
- Piles persist across openings within the same day and grow a little with each opening, up to the cap; they are cleared at local midnight. They live in memory only, so quitting the app also clears them. If a marked shape disappears (for example Details folds away), its snow goes with it.

**Santa (Dec 24 to 26):**
- Once per opening, after a random delay of 2 to 8 seconds, the sleigh crosses the panel at a random height, in a random direction (left to right or right to left), with a gentle bob and an optional faint sparkle trail. *(my call: inside the dropdown only; a desktop-wide flight would need a floating window over the user's work while the dropdown is closed, which is intrusive)*
- Asset: the silhouette `~/Downloads/Schwarze Silhouette von Santa und vier Rentieren.png` (2172 x 724, black on near-white #FEFEFE, no alpha), chosen over the 4:1 JPEG variant because its reins stay visible at 28 pt and the staggered pairs read as one group. It is converted to an alpha mask and tinted in code to fit the light and dark panels. Mirrored for the right-to-left flight. Shown about 28 pt tall (about 84 pt wide). The file must move into the module's resources during implementation.
- Gallop sprite sheet: `~/Downloads/Gemini_Generated_Image_94afb1995c80fb77.jpeg` (4096 x 512, four 1024 x 512 cells, content about 4:1 inside each cell, single-file team like the 4:1 JPEG). Checked: Santa and the sleigh stay in place within 1 px across frames, so cycling the frames does not jitter; the legs run a clean loop (extended, gathering, tucked, extending). Weak spot: thin reins fade to light gray at 28 pt, and antler details differ slightly between frames. If the spec uses it, it replaces the static PNG as the flying asset, and the static PNG stays as the fallback (for example if the sheet looks restless at 28 pt). Cells need cropping to the content box before use.
- Chosen flying asset (supersedes the Gemini sheet): four OpenAI-redrawn gallop frames in `~/Downloads`, 2048 x 512, black on pure white, paired team as in the static PNG, thick reins:
  - Frame 1 `santa-gallop-frame-1-redrawn.png` (legs extended, the master), frame 2 `santa-gallop-frame-2-redrawn.png` (gathering), frame 4 `santa-gallop-frame-4-redrawn.png` (extending). Frames 2 and 4 were edited from the master; the sleigh and Santa differ from it by 74 of about 103,000 pixels (edge smoothing only), so no wobble.
  - Frame 3 is `Santa mit vier Rentieren im Luftsprung.png` (2172 x 724, mid-air tuck). It was generated fresh, not edited from the master, so it needs aligning: scale to 2074 px wide (factor 0.955), crop 2048 x 512 at +1+88. After that the sleigh matches the master to within 2 to 3 px on edges (about 0.15 pt at 28 pt). Its lowest hooves touch the bottom edge of the 512 px canvas, so all frames should get a few pixels of padding.
  - The old `santa-gallop-frame-3-redrawn.png` (17:03, legs folded flat like lying down) is rejected.
  - The static fallback is `Santa mit Rentiergespann im Sprung.png`, a cleaner version of the first chosen PNG.
  - All files must move from Downloads into the module's resources during implementation.

**New Year (Jan 1):**
- On the first opening on or after Jan 1, a few small fireworks burst over the panel for about 3 seconds, then a short "Happy New Year 2027" line fades in at the top and stays while the dropdown is open. *(my proposal; the maintainer asked for a New Year animation without specifying it)*
- Plays once per New Year: the year it last played is stored (for example "2027"), so later openings and app restarts do not repeat it.
- The hidden test mode and the demo build always play it, regardless of the stored year.

**Rules for everything:**
- Clicks, hovering and scrolling work exactly as without the effect.
- All animation stops when the dropdown closes; no timers or CPU use in the background.
- With Reduce Motion on, nothing animates: Christmas shows a static dusting of snow, New Year shows only the greeting line, Santa does not fly. *(my call)*
- Off switch: a "Seasonal animations" toggle in Settings > General > Appearance, on by default.
- Hidden test mode: a defaults key (working name `seasonalPreview` with values such as `snow`, `santa`, `newyear`) forces an effect on regardless of the date, so testing needs no clock faking. The demo build uses the same mechanism. *(my call on the mechanism)*

**Separability:**
- All seasonal code, assets and tests live in the `Seasonal` target and its own test target. The app touches it only through the overlay, the `.snowCatcher()` markers and the toggle, so the whole feature can be deleted if brainstorm 36 moves the dropdown into an `NSMenu`.

## Open Questions
- Release timing: a release has to go out by about Dec 23 to reach users for Dec 24; which parts are cut if that is tight (Santa first?)
- Exact list of snow catchers, pile cap height, flake count and fall speed, and frame rate cap for energy use
- Behavior of piles while the dropdown resizes (Details expanding, rows appearing)
- Whether the website screenshots show any seasonal effect, or the demo build keeps it off unless asked; which Settings shot changes for the new toggle (Constitution V)
- Final name and values of the hidden test mode key, and whether the toggle off removes an effect immediately while the dropdown is open
- Greeting wording and whether it is localized
- How the Constitution II exception (seasonal logic outside UsageCore) is recorded in the plan
