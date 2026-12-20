# Settings: badge sidebar and readable explanations (design)

Date: 2026-12-20. Size: small change, no spec in `specs/`.

## Intent

The General tab's page list should look like the macOS System Settings sidebar the maintainer pointed at: a colored badge per page, roomier rows, a quiet gray highlight. Separately, the gray explanation text under settings is hard to read at 10 pt and should get larger, without scaling the whole window.

## Goals

- Sidebar rows with a white glyph on a colored rounded square, 13 pt titles, rows about 30 pt tall.
- The selected row is marked with a gray rounded highlight, never the accent blue, so the tab bar stays the only blue in the window (the reason behind spec 034's monochrome icons still holds).
- Explanation text in all Settings views moves from `.caption` (10 pt) to `.callout` (12 pt), still secondary gray, through one shared style.

## Non-goals

- No general scale-up: labels, controls and forms stay at 13 pt, native control sizes stay.
- The menu-bar dropdown (`DropdownView`, `BreakdownView`) keeps its compact text.
- No change to the pages, their order, titles or the remembered selection (spec 034 FR-001 to FR-004).

## Anti-goals

- Losing keyboard navigation or VoiceOver selection state in the sidebar.
- A badge or highlight in blue that competes with the selected tab.

## Approaches

- **A. Own list of buttons (picked).** A `VStack` of rows drawn by us: badge, title, gray highlight. Arrow keys come back through `focusable()` and `onKeyPress`, the selected state through accessibility traits. Only way to get the gray highlight while the list has focus.
- B. Stock `List`, restyled rows. Least code and native keyboard support, but macOS draws the selection in the accent color, so no gray highlight.
- C. `List` with selection off and a painted gray background. Loses native keyboard support like A, keeps `List` quirks (focus ring, insets); dropped.

The maintainer picked A. Per AGENTS.md, the departure from the standard sidebar `List` is named in the pull request with this reason.

## Design

### Sidebar (`GeneralSettingsTab`, `Sources/AgentTacho/SettingsView.swift`)

- `GeneralSettingsPage` (UsageCore) gains a badge tint per page, as a small UsageCore enum so it stays SwiftUI-free and testable; the app layer maps it to a `Color`. My call for the colors, System Settings style and no blue: Appearance purple, Weekly window orange, Notifications red, Refresh green, Sources teal, Startup gray.
- Glyphs switch to filled variants where one exists, so they read in white on color: `paintbrush.fill`, `calendar`, `bell.fill`, `arrow.clockwise`, `folder.fill`, `power`. `GeneralSettingsPageTests.systemImages` changes with them, and a new test pins the tints.
- Row: badge about 20 by 20 pt, corner radius about 5, glyph about 11 pt white; 13 pt title in the primary color; about 30 pt row height; highlight a rounded rectangle (radius about 6) in `unemphasizedSelectedContentBackgroundColor`, inset from the sidebar edges like the reference.
- Interaction: a click selects the page; with the list focused, up and down arrows move the selection; each row is a button with the `isSelected` trait when selected.
- Sidebar width stays 170 pt unless "Notifications" no longer fits next to its badge; then widen just enough.
- The `.listStyle(.sidebar)`, `.listItemTint(.monochrome)` and `.sidebarRowSize` settings go away with the `List`; their comments move to the new view where the reasons still apply (no sidebar material, no blue).

### Explanation text

- One shared modifier, for example `settingsExplanation()`, applying `.font(.callout)` and `.foregroundStyle(.secondary)`.
- Applied in the Settings views: `SettingsView`, `AccountSettingsView`, `MenuBarSettingsTab`, `PriceImportSheet`, `IconPickerSheet`, `LogSettingsTab`, `AboutSettingsTab`.
- Only text that explains a setting changes. A `.caption` that serves as compact data (table cells, `.caption.bold()` labels, counters) stays; the builder judges each of the roughly 46 uses by that rule.

## Constraints

- macOS 14 deployment target (`onKeyPress` is available).
- Constitution V: a visible Settings change ships with current demo screenshots. The Settings strips `menubar-settings` and `prices` must stay within 727 by 271 points; larger explanation text may grow them, and the rule is to shorten the strip, not raise the limit (`docs/website.md`).

## Left to the builder

- Exact paddings, badge size and highlight inset within the numbers above.
- Whether a given `.caption` is an explanation or data.
- Whether `UpdateViews.swift`'s caption belongs to Settings.
