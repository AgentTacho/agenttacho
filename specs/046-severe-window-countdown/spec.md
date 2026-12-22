# Feature Specification: Most Severe Window and Reset Countdown

**Feature Branch** `046-severe-window-countdown`

**Created** 2026-12-12

**Status** Draft

**Input** [Brainstorm 46](../../brainstorm/46-severe-window-countdown.md)

## Clarifications

### Session 2026-12-12

- Q: What does the dropdown show during an override? → A: The header explains the temporary switch. The row dot confirms the saved choice as soon as the user clicks a different row.
- Q: Which blocked window wins? → A: The latest known future reset. If there is no future reset or the resets match, compare used percentages, then the saved or default preference, then row order. A Codex reached flag counts even below 100%.
- Q: What happens when the countdown ends? → A: Use the existing provider reset behavior at the deadline, then resolve the headline again. A reached window without a known reset still shows its percentage.
- Q: What are the remaining display defaults? → A: Omit zero trailing units, let the bar resize naturally, and store the default-on checkbox as `showResetCountdown` beside the level controls.
- Q: When does the feature get a website card? → A: Add a candidate now and ship a card when the project can pair it with another ready candidate.

## User Scenarios & Testing

### User Story 1 - See the window that needs attention (Priority: P1)

A Claude or Codex subscriber can see the window most likely to interrupt work and identify it by its tag. Once the pressure passes, the account returns to the subscriber's preferred window.

**Why this priority** The bar currently can show a quiet window's percent in a severe color even though a different window is near or at its limit.

**Independent Test** Start with a 7-day window at 40% and a 5-hour window at 70%. Raise the 5-hour window through a configured threshold, inspect the bar and dropdown, then lower the value below the threshold.

1. **Given** every window is normal, **when** any window's usage changes within the normal level, **then** the account continues to show its saved choice or its normal default.
2. **Given** the preferred window reads 40% used, **when** a 5-hour or model window crosses a warning or critical threshold and ranks first, **then** its tag, percent and level appear in the bar and header. The bar uses that window's pace and burn-rate markers.
3. **Given** a threshold override is showing, **when** the subscriber selects a different preference, **then** the row marker indicates the saved choice, the override stays while it wins, and the saved choice takes effect when all windows are normal.
4. **Given** Remaining direction is enabled, **when** the same values arrive, **then** the same window and level win and the displayed percent shows what remains.

### User Story 2 - See when work can resume (Priority: P2)

A subscriber at a real limit sees how long the selected window has left before reset. The tag names the affected window, including a model-specific limit.

**Why this priority** At a real limit, the reset duration helps the subscriber decide whether to wait or switch tasks.

**Independent Test** Show a reached 5-hour or model window with a reset 2 hours and 14 minutes ahead. Observe the bar, dropdown and accessibility label, then advance time past the reset without refreshing.

1. **Given** a 5-hour window at a real limit and 2 hours 14 minutes left, **when** the bar draws, **then** it shows `5h ↻2h 14m` at the critical level. The header and rows still show percentages. VoiceOver names the window and announces `over limit, resets in 2 hours 14 minutes`.
2. **Given** several real limits with future resets, **when** the entry draws, **then** the latest reset wins even if a different blocked window has the higher percent.
3. **Given** the displayed data becomes stale, **when** a future reset is known, **then** the countdown continues with the stale marker before its value. At the reset the entry re-evaluates the effective percentages without waiting for a refresh.
4. **Given** an account reaches only its configured critical threshold, **when** the window still has capacity, **then** the bar retains the percent.

### User Story 3 - Choose percentage display at the limit (Priority: P3)

A subscriber can turn the countdown off in Menu Bar Settings. The preview reflects the setting before returning to the live bar.

**Why this priority** Some subscribers prefer a percentage even at a real limit.

**Independent Test** With a real limit visible, turn the checkbox off and on, inspect the preview and live bar, reopen Settings, and load a configuration saved before this setting existed.

1. **Given** an older configuration, **when** the app loads it, **then** the checkbox defaults to on and an eligible account uses a countdown.
2. **Given** an eligible countdown, **when** the subscriber turns it off, **then** the bar and preview show a percentage. The account continues selecting its most severe window, and the preference survives a restart.

### Edge Cases

- An unavailable or missing window keeps the established default fallback and unavailable presentation. A window with no usage information supplies no new threshold signal.
- A reached window with no known reset stays critical and shows its percentage. At a known reset deadline, apply the existing reset rules (spec 007 FR-010 and spec 010 FR-016) and reselect the shown window.
- An exact tie keeps the preferred window if it is among the tied candidates. Otherwise, existing row order breaks the tie.
- An account hidden from the menu bar keeps the filled dot on its preferred row and the section header's explanation of a temporary switch. VoiceOver names that row as the menu bar preference, no row says it is shown in the menu bar, and every row's action is "Prefer in menu bar".
- A positive sub-minute wait displays `1m`. At zero, the countdown is absent. Omit a trailing zero unit in exact durations such as `2h` and `3d`.

## Requirements

### Functional Requirements

- **FR-001** Claude and Codex subscription accounts MUST consider every effective usage window, including model limits and other supplied plan windows. When all windows are normal, the preferred window MUST continue to show, using the existing saved choice, provider default and unavailable fallback rules.
- **FR-002** When a window requires attention, the shown window MUST rank first by the owning account's critical or warning level, then by used percentage within that level. Real limits take precedence over critical thresholds to keep a block visible. A real limit is usage at or above 100% or an effective Codex window reported as reached, including a reported percentage below 100%. Selection MUST be independent of Used or Remaining display direction.
- **FR-003** Among real limits, candidates with a known future reset MUST outrank candidates without one, and the latest future reset MUST win. Use higher used percentage when resets tie or none is in the future, then the preferred window if tied, then existing row order. For non-limit windows tied on level and percentage, use the same preferred-window and row-order tie-breakers. The reset ordering MUST apply with either countdown preference.
- **FR-004** The bar and dropdown section header MUST identify and style the same shown window using its own usage and level. The bar uses that window's pace and burn-rate markers where otherwise applicable. Both surfaces MUST show a window tag when overriding the preference, showing a nondefault preference, or showing a countdown for the window. Available tags follow the existing window naming rules, including a tag for a default window when needed.
- **FR-005** The dropdown MUST keep its filled dot and its click behavior on the preferred window, including choice storage and existing row ordering. The section header MUST explain a temporary switch, including to VoiceOver, while row accessibility distinguishes the saved preference from the currently shown window. The explanation also accounts for selecting a different preference during an override. Refreshes and time-based changes MUST never write or clear the preference.
- **FR-006** When enabled and the chosen window is at a real limit with a future reset, the bar MUST show the reset countdown instead of the percent, using the existing critical style preferences. Put `↻` before the duration and keep any stale marker before the countdown. The section header and individual rows MUST continue showing their percentages in the configured direction.
- **FR-007** The countdown MUST round a positive duration up to a whole minute, then display minutes under an hour, hours and remaining minutes below a day, or days and remaining whole hours at a day or above. Omit a trailing zero unit. VoiceOver MUST name the window in full, say `over limit`, and read the countdown units as words with correct singular and plural forms.
- **FR-008** Visible countdowns MUST update on a shared minute tick and at known reset deadlines, without requiring new usage data. At that deadline, re-evaluate the shown window and show its percent if a countdown is unavailable. Time-driven bar updates are only needed while a countdown is visible.
- **FR-009** Menu Bar Settings MUST offer a checkbox called `Show time until reset at a limit`, defaulted on for both new and older configurations. The setting MUST persist. The Menu Bar preview MUST demonstrate the resulting bar treatment with the setting enabled and disabled. (Amended by [spec 050](../050-review-findings-sweep/spec.md) FR-008: a value that is not a boolean is read as the default with one log note and does not make the file invalid.)
- **FR-010** Account alerts, budget and group member values, group thresholds, provider data access, and ordering of the windows MUST retain their existing behavior. Existing switches that control color, symbols, and whether an account appears in the bar still apply.
- **FR-011** Update the usage and configuration docs and annotate the superseded headline, cross-window and presentation rules in specs 007, 012, 027 and 030. Also annotate the demo rules that the new final frame changes: the calm second Claude account of spec 031 FR-003 and the demo headline and marker coverage of spec 040 FR-020. Annotate the other rules the shown window and the countdown change: the unavailable bar without a plan window of spec 001 FR-005 and spec 040 FR-009, the stale countdown wording of spec 012 FR-018, and the demo markers and alerts of spec 024 FR-014, US1/AS2 and US2/AS1. Provide demo cases and coverage for a threshold override and a real limit. Track the existing shots and website copy that change plus the paired-card candidate under project rules.

### Key Entities

- **Preferred window** The saved selection or resolved provider default represented by the row dot.
- **Shown window** The window selected for the account's bar entry and section header from the currently effective readings.
- **Real limit** The blocked condition reported by utilization or by Codex. A supplied future reset makes a countdown possible.

## Success Criteria

### Measurable Outcomes

- **SC-001** In Claude and Codex scenarios with normal, warning, critical, and real-limit readings, the bar and header identify the same winning window in both percentage directions. An exact tie involving the preferred window produces no switch.
- **SC-002** Sample waits of 47 minutes, 2 hours 14 minutes, and 3 days 4 hours display `47m`, `2h 14m`, and `3d 4h`. A sub-minute positive wait displays `1m`, and the display drops the countdown when the known reset arrives without a refresh.
- **SC-003** Turning the countdown checkbox off and on changes both the live bar and preview for a reached limit. On remains the result of loading a file without the setting, and a saved off setting survives relaunch.
- **SC-004** During a threshold override, one row still marks the preference, the header explains the switch, and a different saved preference can take effect automatically when all windows return to normal.

## Assumptions

- Use adjacent header text to explain the threshold switch and the existing dot to show that a click changed the preference. The bar can resize with the duration text as it resizes with percentages.
- The existing provider reset rules govern the effective window values. The feature adds time-driven rendering for visible countdowns.
- The countdown earns a candidate entry for a future two-card update.

## Revision Notes

### 2026-12-16: Amendment notes found by the verify gate

- Clarified: FR-011
- Rationale: the verify gate found rules this feature changes in specs 001, 012, 024 and 040 without a spec 046 note; FR-011 now names them and each of those specs carries its note.
