# Contract: Seasonal module surface (spec 049)

The app may use only these symbols of `Seasonal` (FR-023).

## View modifiers

- `View.seasonalOverlay(isOpen: Bool, enabled: Bool, isDemoBuild: Bool, log: @escaping (String) -> Void) -> some View`
  Applied once to the dropdown panel's root stack. Draws falling flakes, the sleigh and fireworks; never hit-testable; accessibility hidden.
- `View.snowViewport() -> some View`
  Applied to the sections' scroll view. Reports the visible frame used to decide which catchers take snow.
- `View.snowCatcher(clearance: CGFloat, isActive: Bool = true) -> some View`
  Applied to a shape whose top edge collects snow; keeps its own identity. Draws that catcher's pile above its top edge. `isActive: false` makes it inert (plain bands).

## Views

- `SeasonalGreetingRow()`
  Placed as the first element of the dropdown's sections. Empty unless the current opening shows the New Year greeting.

## User defaults (regular and demo build, each in its own domain)

| Key | Type | Values | Meaning |
|---|---|---|---|
| `seasonalPreview` | String | `snow`, `santa`, `newyear`; anything else ignored | force an effect regardless of the date (FR-016) |
| `seasonalGreetingYear` | Int | e.g. 2027 | year the New Year greeting last played (FR-012) |

Examples:

```bash
defaults write dev.rhuss.agenttacho seasonalPreview santa   # regular build; the demo build has its own id
defaults delete dev.rhuss.agenttacho seasonalPreview
open -n AgentTacho.app --args -seasonalPreview newyear             # one launch only
```

## Configuration file

- `seasonalAnimations` (Bool, optional, default true), edited through Settings > General > Appearance > "Seasonal animations".

## Screenshot capture

- `scripts/screenshots/capture.sh` `launch_demo` passes `-seasonalPreview off`; `scripts/release/tests/test_screenshots.sh` asserts it (FR-018).

## Diagnostics log

- Source `seasonal`, level info, one line per relevant opening (FR-024).
