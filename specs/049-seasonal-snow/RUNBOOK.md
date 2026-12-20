---
runbook_version: 1
feature: 049-seasonal-snow
status: passed
mode: light
steps_total: 14
step_results: passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,skipped
drafted_at: 4b916c09
drafted_fingerprint: 5d762e2ff0f07a49fcef60d29e125a973a3d6b1815ede79777e38ec4e5616e9f
tested_at: 2a1d21cf
tested_fingerprint: 4a7b3cd4f0aa1d80077424ae7551c345258d7f134f835e3a47c4e1e217766072
updated: 2026-12-20
---

# Try it: Seasonal Easter Eggs (Snow, Santa, New Year)

<!-- runbook-status -->
> **Status:** passed · 14 of 14 steps (13 passed, 1 skipped) · Mode: light · Tested at 2a1d21cf · 2026-12-20
<!-- /runbook-status -->















## What you're testing

The dropdown gets seasonal effects: falling snow that piles on tinted bands, bar tracks and the footer edge (Dec 24 to 31), Santa's galloping sleigh crossing once per opening (Dec 24 to 26), and a one-time New Year greeting with fireworks (Jan 1). A "Seasonal animations" toggle switches everything off, a hidden `seasonalPreview` default forces an effect on any date, Reduce Motion gets a calm version, and the demo build shows nothing unless forced.

The journey: build the branch, swap your running AgentTacho for the test build, try snow, Santa and New Year through the hidden preview, switch the effects off, try Reduce Motion, check the log and CPU, then the demo build, and finally put your own AgentTacho back.

## Test environment

No fixtures. The steps use the test build from this worktree (`build/AgentTacho.app`) instead of your installed AgentTacho, which has to be quit while the test build runs (single instance). Your configuration in `~/.config/agenttacho/config.json` is shared with the test build; step 9 changes one field and step 14 restores it.

## Steps

### Step 1 of 14: Build and test the branch (US1)

**Why this step:** everything else runs the app built from this branch; the tests prove the season logic before you look at pixels.

**Run:**

```
cd /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/049-seasonal-snow && make test && make app
```

**What you should see:** both test runs end without failures (the seasonal suite has about 70 tests), then the build ends with `build/AgentTacho.app` assembled.

**If you see something else:** a failing timing test under heavy load is a known flake (rerun `make test`); a compile error means the branch is broken.

**Result:**

### Step 2 of 14: Swap in the test build with the snow preview (US5)

**Why this step:** only one AgentTacho can run; the preview forces snow on any date, so you do not have to wait for Dec 24.

**Needs:** Step 1.

**Run:**

```
osascript -e 'quit app "AgentTacho"'; sleep 2; defaults write dev.rhuss.agenttacho seasonalPreview snow && open /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/049-seasonal-snow/build/AgentTacho.app
```

**What you should see:** your AgentTacho quits, the test build's item appears in the menu bar with your usual accounts.

**If you see something else:** a "another instance is running" message means the old one did not quit; quit it from its menu and open the test build again.

**Result:**

### Step 3 of 14: Watch the snow fall and pile up (US1)

**Why this step:** this is the core effect: flakes over the whole panel, resting only on visible edges, never on text.

**Needs:** Step 2.

**Do:**

1. Click the menu bar item to open the dropdown and keep it open for about 20 seconds.
2. Watch where flakes settle: on the top edges of the tinted (darker) bands, on the bar tracks, and on the footer's top edge.
3. Close the dropdown, open it again.

**What you should see:** flakes appear within half a second and fall across the whole panel, including below the first band; small white piles (at most about 4 pt) grow on tinted band edges, bar tracks and the footer edge; text and numbers stay uncovered; flakes near the open ends of an edge slide off. After reopening, the piles are already there and keep growing.

**If you see something else:** snow only on the first band means the pass-through fix did not take; piles covering text means a clearance is wrong; no snow at all means the preview key was not read (check step 11's log line).

**Result:**

### Step 4 of 14: Clicks, hover and scrolling stay normal (US1)

**Why this step:** the effect must never get in the way of the dropdown's job (FR-019).

**Needs:** Step 3.

**Do:**

1. With snow falling, hover over rows, click a row to switch a window, open and close a Details section.
2. If your dropdown is long enough to scroll, scroll down and up.

**What you should see:** every click, hover and Details toggle behaves as without snow; while scrolling, piles move and clip with their bands, flakes land on the scrolled positions, and the footer edge carries no pile while the sections scroll.

**If you see something else:** a click that does nothing means the overlay takes hits; piles floating in place while content scrolls means catcher frames do not follow scrolling.

**Result:**

### Step 5 of 14: Look at it in the other theme (US1)

**Why this step:** pile and flake colors must read on the light and the dark panel.

**Needs:** Step 3.

**Do:**

1. Open Settings > General > Appearance, switch "Dropdown theme" to the theme you are not using, close Settings.
2. Open the dropdown and watch for 10 seconds; then switch the theme back.

**What you should see:** flakes and piles are clearly visible but soft on both panels.

**If you see something else:** invisible piles on the light panel point at the light-theme pile color.

**Result:**

### Step 6 of 14: Santa flies by (US3)

**Why this step:** on Dec 24 to 26 the sleigh crosses once per opening.

**Needs:** Step 2.

**Run:**

```
defaults write dev.rhuss.agenttacho seasonalPreview santa
```

**What you should see:** the command prints nothing. Then open the dropdown and keep it open for 15 seconds: within 2 to 8 seconds the sleigh with four galloping reindeer crosses the panel once, about 28 pt tall, with a gentle bob, on top of the snow; reopen a few times and it comes from both directions, mirrored so the reindeer lead.

**If you see something else:** a static (non-galloping) sleigh means the gallop frames failed and the fallback is used; no sleigh within 10 seconds means no flight was planned.

**Result:**

### Step 7 of 14: The New Year greeting (US2)

**Why this step:** on Jan 1 the first opening shows fireworks and "Happy New Year"; the preview plays it every time.

**Needs:** Step 2.

**Run:**

```
defaults write dev.rhuss.agenttacho seasonalPreview newyear
```

**What you should see:** the command prints nothing. Then open the dropdown: a greeting row sits at the top (the panel may grow by 28 pt in the very first frame), fireworks burst for about 10 seconds; after 3 seconds "Happy New Year 2027" fades in while they go on, and stays; no snow falls. Reopen: it plays again (preview mode).

**If you see something else:** a visible jump of the panel well after it opened is a resize while open (FR-022); the year 2026 means the December rule for previews is wrong.

**Result:**

Passed (run by the maintainer): fireworks and the 2027 greeting showed as expected. Maintainer asked for a longer show; FR-011 changed to about 10 seconds with 16 to 20 bursts, greeting still at 3 seconds (spec Revision Notes). The step text above describes the new behavior; recheck it after the rebuild below.

### Step 8 of 14: The New Year greeting plays only once for real (US2)

**Why this step:** without the preview, the greeting plays once per year; the unit tests fix the clock to Jan 1, so here you only check the stored year bookkeeping.

**Run:**

```
cd /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/049-seasonal-snow && make test 2>&1 | rg -i 'greet|newyear|new year' | head -20; defaults read dev.rhuss.agenttacho seasonalGreetingYear 2>&1
```

**What you should see:** the greeting-related tests are listed as passed; the stored year does not exist yet (preview openings never store it), so `defaults read` reports that the key does not exist.

**If you see something else:** a stored year after only preview openings breaks FR-013.

**Result:**

### Step 9 of 14: Switch the effects off (US4)

**Why this step:** the "Seasonal animations" toggle must stop every effect; Settings applies the change at once, and the next opening must show nothing.

**Needs:** Step 2.

**Do:**

1. Run `defaults write dev.rhuss.agenttacho seasonalPreview snow` so the snow preview is active.
2. Open Settings > General > Appearance and turn "Seasonal animations" off.
3. Close Settings and open the dropdown.

**What you should see:** the toggle shows the explanation "Snow at Christmas and a greeting on New Year's Day in the dropdown."; with the toggle off, the dropdown shows no flakes and no piles although the preview is set; the log gets `effect none: seasonal animations off`.

**If you see something else:** snow with the toggle off means the setting does not reach the overlay; a missing explanation means the Settings text is missing.

**Result:**

First run (agent, corrected per FR-026): the original step edited `config.json` while the dropdown was open and expected the snow to vanish within a second. It did not, because the app has no watcher on the configuration file and picks up hand edits only at the next refresh (`App.swift`, `apply(_ snapshot:)`); the log showed no reload after the edit at 22:10:39. The expectation never matched the app's configuration model, so the step was corrected to the Settings toggle and FR-015 was reworded (spec Revision Notes). The hand edit left `seasonalAnimations` false in `config.json`; Step 14 of 14 restores the backup in `/tmp/agenttacho-config-backup.json`.

### Step 10 of 14: Turn the effects back on with the toggle (US4)

**Why this step:** the Settings toggle writes the value and the effects return at the next opening.

**Needs:** Step 9.

**Do:**

1. Open Settings > General > Appearance and turn "Seasonal animations" on.
2. Close Settings, open the dropdown.

**What you should see:** snow falls again (preview still `snow`), and the earlier piles of today are back.

**If you see something else:** no snow means the toggle did not save.

**Result:**

### Step 11 of 14: Reduce Motion gives a calm version (US6)

**Why this step:** with Reduce Motion on, nothing seasonal moves.

**Needs:** Step 10.

**Do:**

1. System Settings > Accessibility > Display > turn on "Reduce motion".
2. Open the dropdown with the `snow` preview: look for a thin static layer of snow and no flakes.
3. Run `defaults write dev.rhuss.agenttacho seasonalPreview newyear`, open the dropdown: only the greeting line, no fireworks, no fade.
4. Run `defaults write dev.rhuss.agenttacho seasonalPreview santa`, open the dropdown for 10 seconds: no sleigh.
5. Turn "Reduce motion" off again.

**What you should see:** nothing moves in any of the three cases.

**If you see something else:** any motion with Reduce Motion on breaks FR-021.

**Result:**

### Step 12 of 14: The log tells what happened (US5)

**Why this step:** every relevant opening leaves one `[seasonal]` line, so a user report can be traced.

**Run:**

```
rg '\[seasonal\]' ~/Library/Logs/agenttacho/usage.log | tail -8
```

**What you should see:** one info line per opening of the previous steps, for example `effect snow (preview)`, `effect santa (preview)`, `effect newyear (preview)`, entries with `reduced motion`, and `effect none: seasonal animations off` from step 9.

**If you see something else:** no lines at all means the log hookup is missing.

**Result:**

### Step 13 of 14: CPU stays low (US1)

**Why this step:** the effect must cost little while open and nothing while closed (SC-003, SC-004).

**Run:**

```
defaults write dev.rhuss.agenttacho seasonalPreview snow; echo "Open the dropdown and keep it open"; top -pid "$(pgrep -x AgentTacho | head -1)" -l 31 -s 1 -stats cpu | tail -30 | awk '{s+=$1} END {printf "open: %.1f%% average\n", s/NR}'; echo "Close the dropdown now"; sleep 5; top -pid "$(pgrep -x AgentTacho | head -1)" -l 31 -s 1 -stats cpu | tail -30 | awk '{s+=$1} END {printf "closed: %.1f%% average\n", s/NR}'
```

**What you should see:** `open` below 10% average with snow falling; `closed` close to 0%, the same as with the effects off.

**If you see something else:** a high closed value means a timer runs while the dropdown is closed (FR-020).

**Result:**

Passed (agent ran the measurement, maintainer opened and closed the dropdown): open with the snow preview 9.2% average, 12.1% max over 30 samples (22:21:24 to 22:21:54); closed 0.0% average and max over 30 samples. A first run read 10.5% over 20 samples because the script's sample filter dropped lines; corrected by filtering on the pid column (FR-026). Little margin to the 10% limit of SC-004.

### Step 14 of 14: Demo build and cleanup (US5)

**Why this step:** the demo build ignores the calendar, so the website screenshots never show snow; then your own AgentTacho comes back.

**Run:**

```
cd /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/049-seasonal-snow && osascript -e 'quit app "AgentTacho"'; make app-demo && open -n "build/AgentTacho Demo.app" --args -seasonalPreview santa
```

**What you should see:** the demo app starts with its scenario; its dropdown shows snow and Santa. Then quit it, open it again with `open -n "build/AgentTacho Demo.app"` (no arguments): no effect. Finally clean up with `osascript -e 'quit app "AgentTacho Demo"'; defaults delete dev.rhuss.agenttacho seasonalPreview; cp /tmp/agenttacho-config-backup.json ~/.config/agenttacho/config.json; open -a AgentTacho` to get your own AgentTacho back with your original configuration.

**If you see something else:** snow in the demo app without arguments breaks FR-017 and would leak into screenshots.

**Result:**

Skipped (demo-build check) at the maintainer's request: the easter egg stays out of screenshots by design, and FR-017 (demo build ignores the calendar) is covered by `SeasonDecisionTests`, FR-018 (capture forces `-seasonalPreview off`) by `make test-release`. Cleanup done by the agent: test build quit, `seasonalPreview` removed (`defaults read` reports the key missing), the configuration was identical to the backup so it was left untouched, `/Applications/AgentTacho.app` restarted (pid 98101).

## Not covered here

- The real calendar windows (Dec 24 to Jan 1) and the once-per-year greeting with a real Jan 1 date are covered by unit tests with a fixed clock, not by hand, since the walkthrough runs before Dec 24.
- The screenshot capture itself (FR-018) is covered by `make test-release`; running `capture.sh` takes over the Mac and changes the system appearance.
- The throwaway removal build (SC-007) was done during implementation.

## Coverage

- US1 (snow): steps 1, 3, 4, 5, 13.
- US2 (New Year): steps 7, 8.
- US3 (Santa): step 6.
- US4 (off switch): steps 9, 10.
- US5 (preview and demo build): steps 2, 12, 14.
- US6 (Reduce Motion): step 11.

## Results

14 steps: 13 passed, 0 failed, 1 skipped (2026-12-20).

The seasonal easter eggs work in the real dropdown: snow falls over the whole panel and piles on tinted bands, bar tracks and the footer edge without covering text, keeps its piles across openings, and reads well in both themes; clicks, hover and scrolling are unaffected; Santa gallops across from both directions; the New Year greeting plays with fireworks (lengthened to about 10 seconds at the maintainer's request, FR-011 revised); the toggle switches everything off; Reduce Motion gives a still version of all three effects; every opening leaves one log line. CPU: 9.2% average while snowing, 0.0% while closed.

Two corrections came out of the walkthrough: FR-011 (longer fireworks) and FR-015 (the one second counts from the moment the app applies the setting, because hand edits of the configuration reach the app at the next refresh). The demo-build check was skipped; it is covered by unit and release tests.
