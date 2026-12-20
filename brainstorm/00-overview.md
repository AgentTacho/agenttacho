# Brainstorm Overview

Last updated: 2026-12-20

## Sessions

| # | Date | Topic | Status | Spec | Issue |
|---|------|-------|--------|------|-------|
| 18 | 2026-10-16 | landing-page | approved | - | - |
| 28 | 2026-10-19 | default-window-setting | rejected | - | - |
| 35 | 2026-10-23 | translucent-dropdown | parked | 036 (branch) | - |
| 36 | 2026-10-23 | nsmenu-dropdown | active | - | - |
| 44 | 2026-11-10 | no-limit-groups | active | - | - |
| 45 | 2026-11-12 | claude-automode-classifier-usage | active | - | - |
| 46 | 2026-12-12 | severe-window-countdown | active | - | - |
| 47 | 2026-12-16 | opencode-v2-reader | active | - | [#15](https://github.com/AgentTacho/agenttacho/issues/15) |
| 48 | 2026-12-17 | subagent-profile-inheritance | active | 048 | - |
| 49 | 2026-12-20 | seasonal-snow | spec-created | 049 | - |
| 50 | 2026-12-20 | easter-rabbit | idea | - | - |

## Open Threads
- Native form of each footer part in the NSMenu (status row, update line, source error lines) (from #36)
- Headline switch rows and Details inside the menu's tracking loop (from #36)
- Content row height changes while the menu is open, and the height cap against the menu's maximum (from #36)
- Orange and red text on the system's glass over light desktops (from #36)
- Which spec 036 parts carry over, and the opaque option's configuration key (from #36)
- Theme mismatch in the spec 036 walkthrough (light configured, dark shown) (from #36)
- Capturing and cropping the menu in the demo build and capture script (from #36)
- MenuBarOpener and MenuBarExtra mentions in docs and comments (from #36)
- Automatic headline of a no-amount group whose members mix priced records and tokens only (from #44)
- Whether "Show account details" follows the group's headline for every member (from #44)
- Threshold state when a group's amount is removed and entered again (from #44)
- Whether to fold in the single-pass no-amount aggregation from the inbox (from #44)
- README and website "Shared budgets" wording for groups without a limit (from #44)
- Session time span and grace margin for time-based attribution of Auto-mode classifier rows (from #45)
- Whether `classifierModel` matches the main-request model string for pricing and per-model rows (from #45)
- Retention of classifier records when a working directory is deleted (from #45)
- Pending Slack "after" reading and the larger run's unexplained request excess (from #45)
- Dropdown marker for a header that follows a threshold switch while the ● sits on another row (from #46)
- Click on a row while a threshold switch is active: stored, but the bar does not change (from #46)
- Tie-break between higher percent and latest reset when several windows are at the limit (from #46)
- Countdown edge formats (whole days, under a minute, reset passed before the next refresh) and entry width while ticking (from #46)
- Countdown for a reached Codex limit below 100%, setting key name, and whether the countdown earns a landing page card now (from #46)
- Whether OpenCode 2.x `time_updated` can be earlier than `time.completed`, or the one-hour margin stays a documented choice (from #47)
- Whether forked OpenCode 2.x sessions copy their parent's messages and would count twice (from #47)
- Whether 2.x `tokens.output` excludes reasoning as in v1 (from #47)
- Meaning of `model.variant`, `native` and `idle` messages for usage (from #47)
- Account mapping and prices for the `opencode` and `enmaas` providers: here or in account matching (spec 037) (from #47)
- Whether Settings suggests the aprofile wildcard path when it finds profile databases (from #47)
- Release by about Dec 23 for Christmas 2026, and what is cut if that is tight (from #49)
- Snow catcher list, pile cap, flake count, fall speed and frame rate cap (from #49)
- Snow piles while the dropdown resizes (from #49)
- Seasonal effects in website shots, and the Settings shot for the new toggle (from #49)
- Hidden test mode key name and values; toggle off while the dropdown is open (from #49)
- New Year greeting wording and localization (from #49)
- Recording the Constitution II exception for the Seasonal module (from #49)
- What the rabbit does with found eggs, clickable eggs, hop frames, and whether #36 lands first (from #50)

## Parked Ideas
- Translucent dropdown (#35)
  Reason: a custom MenuBarExtra window cannot get the system's menu glass; waits for the dropdown in a real NSMenu (#36), where an opt-in "Opaque background" is planned to replace its toggle. Spec 036 and its walkthrough results are on branch `036-translucent-dropdown`.

Brainstorm 28 (default window setting) is rejected: spec 027's saved dropdown choice already serves as a per-account default, and hiding the marker and tag removed information; see its Rejection section.

Spec 022 (`022-move-repo-org`, an earlier draft for the repository location) is abandoned; the repository location was part of #22 (name the app AgentTacho, now in `attic/`).

Archived sessions 01 to 17, 19 to 27, 29 to 34 and 37 to 43 are in `attic/`; each has its spec in `specs/`, except 42 (abandoned, superseded by 43). New ideas wait in `idea-inbox.md`.
