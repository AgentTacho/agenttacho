# Data Model: Seasonal Easter Eggs (spec 049)

## Season (enum)
`none`, `snow`, `santa`, `newYear`. `santa` implies snow.

## SeasonCalendar
- `season(for: Date, calendar: Calendar) -> Season`: Dec 24 to 26 `santa`, Dec 27 to 31 `snow`, Jan 1 `newYear`, else `none` (FR-001).

## PreviewMode
- Parsed from the `seasonalPreview` default: `snow`, `santa`, `newyear`; anything else (including `off`) is nil (FR-016).

## Decision (per opening)
| Field | Type | Rule |
|---|---|---|
| effect | Season | FR-001, FR-013, FR-015 to FR-017 |
| source | calendar / preview | for the log line |
| reducedMotion | Bool | FR-021 |
| greetingYear | Int | year shown in the greeting: the date's year, or the next year in December (preview on Dec 20 shows the coming year) |
| storeGreetingYear | Int? | set only for a calendar New Year not yet greeted (FR-012) |
| logMessage | String? | FR-024: nil outside windows without a valid preview, and in the demo build without a preview |

## GreetingYearStore (protocol)
- `greetedYear: Int?` get/set. UserDefaults key `seasonalGreetingYear`; in-memory double in tests.

## PreviewSource (protocol)
- `preview: PreviewMode?`. UserDefaults key `seasonalPreview`.

## SnowCatcherInfo
| Field | Type | Notes |
|---|---|---|
| id | UUID | the catcher modifier's own `@State` id, stable across openings |
| minX, maxX, y | CGFloat | top edge in panel coordinates |
| clearance | CGFloat | free space above the edge (R7) |
| isInViewport | Bool | edge inside the scroll viewport or pinned |

## SnowPiles
| Field | Type | Notes |
|---|---|---|
| day | DateComponents (year, month, day) | local day the piles belong to; a different day clears them (FR-007) |
| heights | [UUID: [Float]] | per catcher id, one value per 1 pt column, each <= min(4, clearance) (FR-005) |
- Lifecycle: created empty; grows while open; kept across openings of the same day; cleared on a new day or app restart (memory only); entries for vanished catchers dropped (FR-008).

## Flake
- position, velocity, radius, sway phase. Lives only while the dropdown is open.

## SantaFlight
- delay (2 to 8 s), leftToRight, centerY fraction, duration (4 to 6 s), bob amplitude 2 pt; pure `position(at:)`, `frameIndex(at:)` (FR-009, FR-010). One per opening, discarded on close.

## FireworksShow
- 16 to 20 bursts with start time, center, particle count; total 10 s; greeting opacity curve from 3.0 to 3.6 s, while the bursts continue (FR-011).

## Configuration (UsageCore)
- `seasonalAnimations: Bool`, stored optional, `nil` reads as `true` (FR-014).
