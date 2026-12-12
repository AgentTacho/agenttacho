# Brainstorm: Most Severe Window and Reset Countdown

**Date:** 2026-12-12
**Status:** active

## Problem Framing

A Claude or Codex subscription account shows one window in the menu bar: its headline window, the 7-day window (Claude) or the longest window (Codex) by default, or the window the user clicked in the dropdown (spec 027). Only that window decides the bar's value and its color level. Two cross-window rules exist today: a Claude entry turns red when the 7-day window is at or above 100%, and a Codex entry when any window reached its limit (spec 027 FR-007, spec 030 FR-003). Both color the headline's number, so the bar shows a red "40%" for a window that is not the one at the limit.

The result: while the bar shows "✳ 40%" for the 7-day window, a 5-hour window at 95% is invisible in the bar. The window that needs the most attention should be the one the bar shows, and switch there by itself.

A second part came up during the session: once a window is at its real limit, a red "100%" carries no information beyond "blocked". The useful number at that point is the time until the limit resets.

Success: the bar always shows the window about to stop the user, named by its tag; at a limit it says how long the wait is. Anti-goals: a bar that jumps between windows without a threshold reason, a stored click choice that gets lost or rewritten by the app, and a bar value that no longer says which window it belongs to (the lesson of rejected brainstorm 28).

## Approaches Considered

### A: Severity inside the headline resolution (chosen)
- The resolution that already decides the window for both the bar entry and the dropdown section header (`HeadlineWindow`, spec 027 FR-013) picks the most severe window; the clicked or default window is the fallback while no threshold is reached. The ● stays on the clicked row. The countdown replaces the bar value only.
- Pros: one rule in one place; bar and header always show the same window, so the header's "5h 85%" explains the bar at a glance; the existing cross-window rules fold into it.
- Cons: the header tag can name a different row than the ●, so the dropdown needs a clear way to show "switched because of a threshold".

### B: Bar-only override
- Headline and dropdown unchanged; only the bar entry swaps in the most severe window.
- Pros: no dropdown change, fewer shots change.
- Cons: the bar says "5h 85%" while the header says "40%", which breaks spec 027's rule that bar and header never disagree; the user has to find the reason in the rows.

### Dropped
- **Color only**: keep the headline number and take the worst window's color, as the 7-day and Codex rules do today. That is the problem this brainstorm starts from.
- **Rewrite the stored choice**: set `headlineWindow` to the severe window. Loses the user's pick and writes the configuration on refreshes.
- **Two specs** (switch first, countdown second): the countdown needs the switch to bring the window at its limit into the bar, and both change the same bar value and the same shots, so one spec and one screenshot round.
- **Countdown formats B and C**: clock style ("2:14") reads like a time of day; an absolute reset time ("14:30", "Fri 14:30") needs no ticking but leaves the arithmetic to the user, whose question at a limit is how long the wait is.

## Decision

Approach A, one spec covering both parts. Countdown format A (time left in adaptive units) with a reset symbol before it ("✳ 5h ↻2h 14m").

## Key Requirements

Marked *(proposal)* where Claude proposed it and the user accepted it in the playback without changing it.

**Which window the bar shows** (Claude and Codex subscription accounts)

- Candidates are all windows of the account: 5-hour, 7-day, model limits such as Fable, every Codex window.
- Order: highest level first (critical, then warning, then normal, with the account's thresholds as spec 030 defines them), then the higher percent within the same level (user's choice).
- While every window is at the normal level, the headline window shows as today (clicked or default); a 5-hour window at 70% next to a 7-day window at 40% causes no switch *(proposal)*.
- Same level and same percent: the headline window stays, so the bar does not jump without reason *(proposal)*.
- Severity also overrides a window the user clicked; the click picks the window shown while nothing needs attention *(proposal)*.
- The switch is computed at drawing time and stores nothing; the stored choice stays untouched and the bar returns by itself when the window drops back below its threshold or resets *(proposal)*.
- The switched entry shows the window's tag (spec 027 FR-008), its level color and its own `↗` / `↑` markers *(proposal)*.
- Percents compare as used percent, so the rule is the same in direction remaining (spec 030) *(proposal)*.
- The dropdown section header follows the shown window with its tag; the ● stays on the clicked or default row (Approach A).
- The existing cross-window rules (Claude 7-day at or above 100%, Codex any limit reached) fold into the rule: that window becomes the shown one with its own number.
- Threshold notifications, budgets, group members and the window order are unchanged *(proposal)*.

**Countdown at the limit**

- When the shown window is at its real limit (used at or above 100%, or a Codex limit reported as reached), the bar shows the time until its reset instead of the percent, in the critical color: "✳ 5h ↻2h 14m". The trigger is the real limit, not a critical threshold below 100%, because the user can still work there and the percent shows the headroom *(proposal, refining the user's "critical threshold")*.
- Format: hours and minutes under a day ("2h 14m"), minutes under an hour ("47m"), days and hours beyond a day ("3d 4h"); the "↻" symbol separates it from the tag (user's choice).
- Several windows at the limit: the entry shows the window whose reset comes last, because that is when the user can work again *(proposal)*.
- Rounded up to the next minute, never "0m"; at the reset the entry falls back to the percent by itself, without waiting for a refresh *(proposal)*.
- The bar redraws once a minute only while a countdown is shown *(proposal)*.
- Stale values keep the countdown, since the reset time does not change; the stale marker stays before the value *(proposal)*.
- The dropdown keeps percents in the header and the rows; each row already names its reset *(proposal)*.
- VoiceOver: "5-hour window, over limit, resets in 2 hours 14 minutes" *(proposal)*.
- A model limit at its limit reads "✳ Fable ↻2h 14m"; the tag makes clear that only that model is blocked.
- Setting: a checkbox in the Settings Menu Bar tab, label proposal "Show time until reset at a limit", on by default so users discover it (user's choice); off shows the percent as today. The Menu Bar tab preview follows it. A configuration file without the new key loads with the default.

**Project rules**

- Resolution, ordering, tie-breaks, countdown text, rounding and accessibility wording are tested UsageCore logic; the SwiftUI layer renders and runs the minute timer (constitution II).
- No new requests, credentials or files; the README's "Security and privacy" section stays true (constitution III).
- Earlier specs are amended where they describe the headline and the cross-window rules: spec 027 FR-007, spec 030 FR-003, spec 012, spec 007 FR-012.
- Constitution V: the menu bar shot, the Settings Menu Bar shot and possibly the dropdown shot change; the demo `default` scenario needs a window switched by a threshold and a window at its limit, with coverage tests for both. The countdown is a card candidate for the site's `docs/card-candidates.md`.
- `docs/usage.md` describes the switch and the countdown, `docs/configuration.md` the new key.

## Open Questions

- How the dropdown shows that the header follows a threshold switch while the ● sits on another row (a marker on the switched row, a different ● tone, or nothing beyond the header tag).
- What a click on a row does while a threshold switch is active (for example clicking the 7-day row while the bar shows "5h 85%"): it stores the choice, but the bar does not change; whether that needs feedback.
- Tie-break between the "highest level, then higher percent" order and "the window whose reset comes last" when several windows are at the limit with different percents (for example 7-day at 100% and 5-hour at 104%).
- Countdown edge formats: exactly whole days ("3d" or "3d 0h"), under a minute, and a reset time that has passed before the next refresh.
- Whether the countdown also applies to a reached Codex limit whose reported percent is below 100%.
- Width changes of the entry while the countdown ticks ("2h 14m" to "47m"), and whether the bar should reserve width.
- Configuration key name for the setting and its place in the Menu Bar tab.
- Whether the countdown earns its own landing page card now or waits for a second card candidate (AGENTS.md: cards come in pairs).
