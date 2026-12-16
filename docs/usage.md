# Reading the bar

Each entry in the bar shows an icon and a percentage or reset countdown. Click it for the details. This page explains the markers, the colors, the alerts and how to arrange what you see.

## Details on click

Usage per model, project or agent tool, with a daily trend. Every account, group and Unassigned entry can show its usage per model, per project or per harness. The day row below the table has one column per day and ends with a `Σ` column holding the sum of all shown days: the week's tokens for a subscription, the period's spend for a budget. Point at a day or at `Σ` for the exact value.

When the dropdown is taller than the screen allows, only the sections scroll. The footer stays at the bottom: any source errors (at most three lines, the rest behind "+N more"), the update line, and the status row with the refresh icon, "Last refreshed" right beside it, and the Settings and Quit icons on the right. While AgentTacho refreshes less often than usual, pointing at "Last refreshed" says why.

## Which window the bar shows

When all windows are below their warning threshold, Claude shows its 7-day window by default, or its longest reported plan window if the 7-day window is absent. Codex defaults to its longest plan window. To prefer a different window, click its row in the dropdown. The `●` marks the preference, with a dimmer dot on the default row. Click the default row to restore the default. If a provider stops reporting your selection, the app uses the default until it comes back.

When any window needs attention, the bar and dropdown header show that window and its tag, for example `✳ 5h 95%` or `✳ Fable 85%`. A real limit ranks first, then critical, then warning. Within a level, higher usage wins, with ties favoring your preferred window. If several windows are at their limit, the latest known future reset wins. The header explains the switch, and the dot stays on your preferred row. You can still change your preference during a switch.

## Reset countdown

At a real limit, the menu bar shows the time left until a known reset, for example `✳ 5h ↻2h 14m`. A model tag such as `Fable` identifies a model-specific limit. The countdown updates until the reset, and the dropdown still shows percentages and each row's reset time. Clear **Show time until reset at a limit** in Settings > Menu Bar to keep showing percentages.

## Alerts, colors and markers

A notification fires when usage crosses your thresholds (80% and 100% by default). The same two values set the colors: a value turns orange at the first one and red at the second. A real limit is always red. That means a window or budget at 100% or more or a reached Codex limit. With thresholds at 80% and 90%, a value turns red at 90%, the moment the second notification arrives. The menu bar uses these colors, and so do the section headers and every row's and budget's percent in the dropdown. The bar under a row in the dropdown turns red only at the second threshold, because orange there already means the row will run out before it resets at your current pace. In the Menu Bar tab of Settings you can show levels as a pill instead, add the `⚠` and `‼` symbols, or turn the colors off.

The markers:

- `~` means the value may be out of date.
- `↗` means the entry will run out before it resets if you keep this pace.
- `↑` takes the place of `↗` when the entry burns at least twice as fast as the remaining time allows, either on average or over the last hour, so it will run out in half the time left or sooner.

In the dropdown, every limit and budget row has a bar filled to its percent, with a tick where even use would be now, so a fill past the tick means you are ahead of pace. When a row will run out before it resets, or burns fast, its bar turns orange and a short note says so, for example "15% ahead · runs out in 2d 13h" or "15% ahead · burning fast · runs out in 3h 10m". Rows on pace or behind show no note, and nothing needs hovering. Reset and run-out times read relative ("resets in 2h 26m") or, per account or group, absolute ("resets 17:20"); hovering a time shows the other form.

## Used or remaining

**Show usage as** in Settings > General > Appearance switches every limit and budget between **Used** (the default, counting up from 0%) and **Remaining** (counting down from 100%). In Remaining, a window at 70% used reads 30% and its bar is 30% full, and a budget line reads "$60 left of $100/week". The markers point down: `↘` instead of `↗`, `↓` instead of `↑`. A budget priced by tokens can go past its limit; at 115% it reads −15%, its bar is empty and its line says "$15 over $100/week". Colors don't change with the direction, and neither does the moment a notification fires. The threshold fields in Settings read what is left ("First notification at 20% left"), notifications say "Max has 20% left", and the configuration file still stores used percent. Member shares of a group, the breakdown, the day trend, totals and pace notes read the same in both directions.

## Light or dark dropdown

The dropdown follows the system appearance: light in light mode, dark in dark mode, and it switches while it is open. To keep it one way, set **Dropdown theme** in Settings > General > Appearance to **Dark** or **Light**; **Auto** follows the system again. The setting changes only the dropdown. Settings and the menu bar item always follow the system.

## Your layout

Pick which entries show in the bar and in which order. See [Configuration](configuration.md) for the Menu Bar tab that controls this.
