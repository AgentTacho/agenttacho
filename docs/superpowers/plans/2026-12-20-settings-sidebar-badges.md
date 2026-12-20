# Settings Sidebar Badges Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Give the General tab a System Settings style page list (colored badges, roomier 13 pt rows, gray highlight) and raise Settings explanation text from 10 pt to 12 pt.

**Architecture:** Page metadata (tint, glyph, neighbor for arrow keys) lives in `UsageCore.GeneralSettingsPage` and is unit tested. A new thin SwiftUI view `SettingsSidebar` draws the rows and replaces the `List` in `GeneralSettingsTab`. One view modifier `settingsExplanation()` carries the explanation text style for every Settings view.

**Tech Stack:** Swift 6, SwiftUI on macOS 14, Swift Testing, Makefile targets only.

**Spec:** `docs/superpowers/specs/2026-12-20-settings-sidebar-badges-design.md`

## Global Constraints

- Build and test only through the Makefile: `make test`, `make test-release`, `make app-demo`. Never `swift build`, `swift test` or `xcodebuild` directly.
- Logic in `UsageCore`, test first; `Sources/AgentTacho` stays a thin SwiftUI layer.
- Doc comments cite the source: this change has no spec number, so cite "settings sidebar badges design 2026-12-20" (and keep existing `spec 034` citations where the behavior is unchanged).
- No blue badge or highlight; the tab bar stays the only blue in the window.
- Titles and labels stay 13 pt; only explanation text changes size.
- The menu-bar dropdown (`DropdownView`, `BreakdownView`, `UpdateLine` in `UpdateViews.swift`) is out of scope.
- No em dash or en dash; Conventional Commits; no AI attribution trailers in commits or PRs.
- Screenshots only from the demo build; ask the maintainer before running the capture.

## Review Focus

1. Arrow keys at the first or last page: Up on Appearance and Down on Startup keep the selection (no wrap, no crash). Pinned by `neighborStaysAtTheEnds` in Task 1.
2. Light and dark appearance: white glyphs stay readable on every tint, and the gray highlight is visible in both. Checked by hand in Task 2, step 5.
3. VoiceOver: each row is announced as a button with its title, and the selected row as selected. Checked with Accessibility Inspector in Task 2, step 5.
4. A stored unknown page still selects Appearance after the `List` is gone (existing `missingOrUnknownValueIsTheFirstPage` stays green, and Task 2 keeps `pageBinding` semantics).
5. Larger explanation text grows the `menubar-settings` or `prices` strip past 727 by 271 points and the capture fails: shorten the strip, never raise the limit (Task 4).

---

### Task 1: Page badge metadata in UsageCore

**Files:**
- Modify: `Sources/UsageCore/Config/GeneralSettingsPage.swift`
- Test: `Tests/UsageCoreTests/GeneralSettingsPageTests.swift`

**Interfaces:**
- Produces:
  - `public enum SidebarBadgeTint: String, CaseIterable, Sendable { case purple, orange, red, green, teal, gray }` (same file).
  - `GeneralSettingsPage.badgeTint: SidebarBadgeTint`
  - `GeneralSettingsPage.systemImage: String` (values change to filled glyphs)
  - `GeneralSettingsPage.neighbor(_ step: Int) -> GeneralSettingsPage`: the page `step` places away in `allCases`, clamped to the first and last page.

- [ ] **Step 1: Update and add the failing tests**

```swift
@Test func systemImages() {
    #expect(GeneralSettingsPage.allCases.map(\.systemImage)
            == ["paintbrush.fill", "calendar", "bell.fill", "arrow.clockwise", "folder.fill", "power"])
}

@Test func badgeTints() {
    #expect(GeneralSettingsPage.allCases.map(\.badgeTint)
            == [.purple, .orange, .red, .green, .teal, .gray])
}

@Test func neighborMovesInSidebarOrder() {
    #expect(GeneralSettingsPage.appearance.neighbor(1) == .weeklyWindow)
    #expect(GeneralSettingsPage.sources.neighbor(-1) == .refresh)
}

@Test func neighborStaysAtTheEnds() {
    #expect(GeneralSettingsPage.appearance.neighbor(-1) == .appearance)
    #expect(GeneralSettingsPage.startup.neighbor(1) == .startup)
}
```

- [ ] **Step 2: Run `make test`; expected: the four tests above fail to compile or fail.**

- [ ] **Step 3: Implement `SidebarBadgeTint`, `badgeTint`, the new `systemImage` values and `neighbor(_:)`** in `GeneralSettingsPage.swift`, with doc comments citing the design (tints: no blue, so the tab bar stays the only blue).

- [ ] **Step 4: Run `make test`; expected: all pass.**

- [ ] **Step 5: Commit**

```bash
git add Sources/UsageCore/Config/GeneralSettingsPage.swift Tests/UsageCoreTests/GeneralSettingsPageTests.swift
git commit -m "feat(settings): badge tints, filled glyphs and arrow-key neighbors for General pages"
```

### Task 2: `SettingsSidebar` view replaces the List

**Files:**
- Create: `Sources/AgentTacho/SettingsSidebar.swift`
- Modify: `Sources/AgentTacho/SettingsView.swift:192-226` (`GeneralSettingsTab.body`)

**Interfaces:**
- Consumes: `GeneralSettingsPage.badgeTint`, `.systemImage`, `.title`, `.neighbor(_:)` from Task 1.
- Produces: `struct SettingsSidebar: View { @Binding var selection: GeneralSettingsPage }`, and `extension SidebarBadgeTint { var color: Color }` in the same file.

- [ ] **Step 1: Write `SettingsSidebar`**
  - Rows in a `VStack(spacing: 2)` inside a `ScrollView`, top-aligned, with about 10 pt of horizontal and 8 pt of top padding.
  - Each row is a `Button` (`.buttonStyle(.plain)`) that sets `selection`, built from an `HStack(spacing: 8)`:
    - a badge: `RoundedRectangle(cornerRadius: 5)` filled with `badgeTint.color`, 20 by 20 pt, holding `Image(systemName:)` at `.system(size: 11, weight: .semibold)` in white;
    - the title as `Text`, 13 pt body font, primary color.
  - Row content gets about 5 pt of vertical and 6 pt of horizontal padding, which gives a row about 30 pt tall. The whole row is clickable through `.contentShape(Rectangle())`.
  - The selected row's background is `RoundedRectangle(cornerRadius: 6)` filled with `Color(nsColor: .unemphasizedSelectedContentBackgroundColor)`.
  - Map `SidebarBadgeTint.color` to `.purple`, `.orange`, `.red`, `.green`, `.teal` and `Color(nsColor: .systemGray)`.
  - The container is `.focusable()` with `.focusEffectDisabled()`. `.onKeyPress(.upArrow)` and `.onKeyPress(.downArrow)` set `selection = selection.neighbor(∓1)` and return `.handled`.
  - Each row gets `.accessibilityAddTraits(selection == page ? .isSelected : [])`; the container gets `.accessibilityElement(children: .contain)` and `.accessibilityLabel("Pages")`.
  - Doc comment: why the view isn't a `List` (macOS draws `List` selection in the accent color, and the gray highlight keeps the tab bar the only blue), citing the design and spec 034.

- [ ] **Step 2: Use it in `GeneralSettingsTab`.** Replace the `List` and its modifiers with `SettingsSidebar(selection: pageSelection).frame(width: 170)`. `pageSelection` is a non-optional `Binding<GeneralSettingsPage>` that reads `GeneralSettingsPage(stored: storedPage)` and writes `storedPage = $0.rawValue`; it replaces `pageBinding`. Keep the comment about the sidebar material and drop the comments about `sidebarRowSize` and `listItemTint`.

- [ ] **Step 3: Run `make test`; expected: all pass.**

- [ ] **Step 4: Run `make app-demo`, open Settings > General.** If "Notifications" truncates at 170 pt, widen the frame just until it fits.

- [ ] **Step 5: Hand checks in the demo app**, in light and in dark appearance:
  - Click every page. The highlight moves and is gray, with no blue anywhere in the sidebar.
  - Click into the sidebar, then use the arrow keys. The selection moves and stops at both ends.
  - Quit and reopen the app. The last page is still selected.
  - In Accessibility Inspector, each row is a button, and the selected row reports "selected".

- [ ] **Step 6: Commit**

```bash
git add Sources/AgentTacho/SettingsSidebar.swift Sources/AgentTacho/SettingsView.swift
git commit -m "feat(settings): badge sidebar with gray highlight for the General tab"
```

### Task 3: Readable explanation text

**Files:**
- Create: `Sources/AgentTacho/SettingsExplanation.swift`
- Modify: the `.font(.caption)` uses in `SettingsView.swift`, `AccountSettingsView.swift`, `MenuBarSettingsTab.swift`, `PriceImportSheet.swift`, `IconPickerSheet.swift`, `LogSettingsTab.swift`, `AboutSettingsTab.swift`

**Interfaces:**
- Produces: `extension View { func settingsExplanation() -> some View }`, which applies `.font(.callout)` and `.foregroundStyle(.secondary)`.

- [ ] **Step 1: Add the modifier** with a doc comment saying it covers explanation text in Settings (12 pt instead of 10 pt) and not the dropdown.

- [ ] **Step 2: Replace each explanation caption.** Find them with `rg -n "\.font\(\.caption" <files above>`. Where a `.caption` sits on text that explains a setting (help paragraphs, hints under a control, list captions such as `AccountDirectoryText.openCodeCaption`), replace it and the secondary color next to it with `.settingsExplanation()`.
  - Leave alone: `.caption.bold()`, `.caption2` (glyph names in `IconPickerSheet`), and text that shows data (table cells, counts, paths in a row, status values).
  - Remove a `.foregroundStyle(.secondary)` only when it's now redundant. Keep any other color, such as a warning color.

- [ ] **Step 3: Run `make test`; expected: all pass.**

- [ ] **Step 4: Run `make app-demo` and visit every Settings tab and sheet** (Accounts' edit sheets, the price import sheet, the icon picker). Explanations read at 12 pt, nothing clips or wraps badly, and the data captions are unchanged.

- [ ] **Step 5: Commit**

```bash
git add Sources/AgentTacho/SettingsExplanation.swift Sources/AgentTacho/*.swift
git commit -m "feat(settings): larger explanation text through one shared style"
```

### Task 4: Screenshots, release checks and pull requests

**Files:**
- Site checkout: `../site` (images under `src/assets/agenttacho`)

- [ ] **Step 1: Run `make test-release`; expected: pass.**

- [ ] **Step 2: Ask the maintainer before capturing.** The capture quits AgentTacho, switches the appearance and moves the mouse. Then, on a new branch in `../site`, run `scripts/screenshots/capture.sh ../site/src/assets/agenttacho`. Expected: 18 files with their sizes, exit 0. If a Settings strip exceeds 727 by 271 points, shorten that strip's capture step instead of raising the limit.

- [ ] **Step 3: Review `menubar-settings` and `prices` in both appearances.** The larger explanation text should show, with no clipping and no real names or German formats. The other stems should be unchanged.

- [ ] **Step 4: Site PR.** Commit the shots in `../site`. Website copy: none expected (no card mentions explanation text size), but confirm in the data files listed in `docs/website.md`. Run the site's check, build and `npm test`. Draft the PR for the maintainer's approval before opening it.

- [ ] **Step 5: App PR draft for approval.** Title: `Settings: badge sidebar and readable explanations`. The body must include:
  - the HIG departure (a custom sidebar instead of `List`) and its reason;
  - the "Screenshots and website" table (shots that change: menubar-settings, prices; new shots: none; demo scenario: none; website copy: none);
  - a link to the site PR.

  Push and open only after approval.
