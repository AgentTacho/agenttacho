---
runbook_version: 1
feature: 050-review-findings-sweep
status: passed
mode: light
steps_total: 12
step_results: passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,passed,passed
drafted_at: c70a7696
drafted_fingerprint: 898809d267abd9dd5c1a055913cdbea69f02f6aa35bf7b0c2d9873df875d9409
tested_at: 99e84a22
tested_fingerprint: 0242a4d7ada8209ea9d92b18d6d9259859ff071e6facbccffa9378d50ae10c34
updated: 2026-12-22
---

# Try it: Settings and Reminders Are Never Lost Silently

<!-- runbook-status -->
> **Status:** passed · 12 of 12 steps (12 passed) · Mode: light · Tested at 99e84a22 · 2026-12-22
<!-- /runbook-status -->













## What you're testing

Settings no longer writes over hand edits in `config.json`, never replaces a broken file, and the log tells what happened. The journey: build the branch, back up your configuration, swap your running AgentTacho for the test build, edit the file and Settings side by side, provoke a conflict, undo, break and repair the file, close the window on a refused change, start with a broken file, and put everything back.

Steps 3 to 11 use your real configuration file, so step 2 makes a backup and step 12 restores it. The values changed are the refresh interval, the level color and the level symbols.

## Test environment

No fixtures. The steps use `build/AgentTacho.app` from this worktree instead of your installed AgentTacho, which must be quit meanwhile (only one copy can run).

## Steps

### Step 1 of 12: Build and test the branch (US1)

**Why this step:** the later steps run the app built here. The tests cover the merge, the trackers and the log lines, which are hard to reach by hand.

**Run:**

```
cd /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/050-review-findings-sweep && make test && make app
```

**What you should see:** both parts of the test run end without a failure, then the build reports `build/AgentTacho.app`.

**If you see something else:** `steadyStateStepOverFiftyLogsTakesUnderFiftyMilliseconds` measures wall-clock time and fails when the Mac is busy. Repeat on an idle Mac. Any other failure is real.

**Result:** passed, run by the agent. 3,230 tests passed in four runs (3070, 71, 79, 10), then `Built build/AgentTacho.app` (0.15.0-dev, build 373). Log: `.walkthrough/step-1.log`.

### Step 2 of 12: Back up the configuration and start the test build (US1)

**Why this step:** the next steps change your real file, and you want it back afterwards.

**Needs:** Step 1.

**Run:**

```
cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.before-050 && osascript -e 'quit app "AgentTacho"'; sleep 2; open /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/050-review-findings-sweep/build/AgentTacho.app
```

**What you should see:** your AgentTacho quits and the test build appears in the menu bar with your usual accounts.

**If you see something else:** no menu bar item means the old copy still runs; quit it and open the test build again.

**Result:** passed, run by the agent. The installed copy quit, the test build runs (`launch, AgentTacho 0.15.0-dev (build 373)`), first refresh with 0 source errors, 5 accounts and 2 groups, backup byte-identical.

### Step 3 of 12: Change the file by hand (US1)

**Why this step:** this is the hand edit that Settings used to overwrite.

**Needs:** Step 2. Open Settings > Menu Bar first and leave the window open.

**Run:**

```
jq '.refreshIntervalSeconds = 420' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json && jq '{refreshIntervalSeconds, levelColor}' ~/.config/agenttacho/config.json
```

**What you should see:** `refreshIntervalSeconds` is 420.

**If you see something else:** a `jq` error leaves the original file in place; fix the command and repeat.

**Result:** passed, run by the agent with Settings > Menu Bar open. `refreshIntervalSeconds` is 420 in the file (was 300), `levelColor` still "pill".

### Step 4 of 12: Change another setting in Settings (US1)

**Why this step:** both changes must survive.

**Needs:** Step 3, right after it.

**Do:**

1. In Settings > Menu Bar choose another "Level color" than the current one.
2. Wait a second.
3. Open Settings > General and look at the refresh interval, then open Settings > Log.

**What you should see:** the interval shows 420 seconds and the new color is selected. The log has a `configuration reloaded` line and a `saved from settings` line that ends with the display direction. No line says `changed in the file and in settings`.

**If you see something else:** the old interval means the hand edit was lost, which is the defect this feature fixes.

**Result:** passed, clicks by the user, file and log checked by the agent. File: `refreshIntervalSeconds` 420 and `levelColor` "text", nothing else changed. Log: `configuration reloaded: 5 account(s), 2 group(s)` and, in the same second, `saved from settings: ... interval 420 s, refresh local, direction used`. No conflict line.

### Step 5 of 12: Provoke a conflict (US1)

**Why this step:** when both sides change the same setting, Settings wins and says so.

**Needs:** Step 4, with Settings > Menu Bar open. The next refresh must not run between the command and your click, so be quick.

**Run:**

```
jq '.levelColor = "off"' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json
```

**What you should see:** nothing yet. Now choose a color in Settings that is neither "Off" nor the current one. Your choice stays, and the log says `changed in the file and in settings, kept the settings value: levelColor`.

**If you see something else:** if Settings already shows "Off", a refresh picked up the edit first; that is correct behavior, repeat the step.

**Result:** passed, hand edit by the agent, click by the user. Pill stayed selected and is in the file. Log, once: `changed in the file and in settings, kept the settings value: levelColor`.

### Step 6 of 12: Undo keeps the hand edit (US1)

**Why this step:** Undo must take back only what you did in Settings.

**Needs:** Step 5.

**Do:**

1. In Settings > Menu Bar switch "Mark levels with ⚠ / ‼" to the other state and wait a second.
2. In a terminal run `jq '.refreshIntervalSeconds = 480' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json`.
3. Click the Settings window and press Command-Z. Wait a second.

**What you should see:** the checkbox is back in its earlier state and the refresh interval in Settings > General is 480 seconds.

**If you see something else:** an interval of 420 means Undo removed the hand edit.

**Result:** passed, clicks by the user, hand edit and file check by the agent. After ticking the box the file had `showLevelSymbols` true; the interval was then set to 480 by hand; after Command-Z the file has `showLevelSymbols` false and `refreshIntervalSeconds` 480. Only the interval differs from the backup.

### Step 7 of 12: Break the file and change something (US1)

**Why this step:** AgentTacho must never write over a file it cannot read.

**Needs:** Step 6.

**Run:**

```
cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.good && printf '{ "version": 1, "accounts": [' > ~/.config/agenttacho/config.json && shasum ~/.config/agenttacho/config.json
```

**What you should see:** a checksum. Now change the level color in Settings: a red "Not applied" line with the read error appears, and running `shasum ~/.config/agenttacho/config.json` again gives the same checksum.

**If you see something else:** another checksum means the broken file was overwritten.

**Result:** passed, file broken by the agent, click by the user. The red "Not applied" line appeared (seen by the user). Checksum before and after the click: 17868c27aeab3398d8e2d7106b7919c4d2b12458.

### Step 8 of 12: Repair the file (US1)

**Why this step:** the waiting change is applied on its own once the file is valid.

**Needs:** Step 7, with the Settings window still open.

**Run:**

```
cp -p ~/.config/agenttacho/config.json.good ~/.config/agenttacho/config.json
```

**What you should see:** after "Refresh now" in the dropdown, the "Not applied" line disappears, the color from step 7 is selected and is in the file.

**If you see something else:** if the line stays, note its text; the file may still be invalid.

**Result:** passed, repaired by the agent, refresh by the user. After "Refresh now" the line was gone and Text stayed selected, without a click in Settings.

### Step 9 of 12: Close the window on a refused change (US1)

**Why this step:** a refused change is lost with the window; it must not be written later, and the log must tell.

**Needs:** Step 8.

**Do:**

1. Run `cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.good && printf '{' > ~/.config/agenttacho/config.json` in a terminal.
2. Change the level color in Settings, wait for "Not applied", then close the Settings window.
3. Run `cp -p ~/.config/agenttacho/config.json.good ~/.config/agenttacho/config.json` and choose "Refresh now".
4. Open Settings again.

**What you should see:** the level color is the one from step 8, not the refused one. The log says `settings change not applied, dropped with the window`.

**If you see something else:** the refused color in the file means the closed window still wrote its change.

**Result:** passed on the second try, clicks by the user, file and log checked by the agent. **First try failed:** the refused color was written after the next refresh although the window was closed, and no "dropped" line was logged. macOS only hides the Settings window, so SwiftUI's `onDisappear` never came. Fixed by watching the window's close event (`NSWindow.willCloseNotification`) in `Sources/AgentTacho/SettingsView.swift`. **Second try:** log `settings change not applied, dropped with the window: decoding`; after the repair and a refresh the earlier color is selected, without an error line, and the file is byte-identical to the repaired one. (Second try with Pill as the current and Text as the refused color.)

### Step 10 of 12: Use a wrong type (US1)

**Why this step:** a typo in one switch must not disable the whole configuration.

**Needs:** Step 9.

**Run:**

```
jq '.showLevelSymbols = "yes"' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json
```

**What you should see:** after "Refresh now" your accounts are all there without an error in the dropdown, and the log says `showLevelSymbols is not a boolean, using false`.

**If you see something else:** a configuration error in the dropdown means the value still makes the file invalid.

**Result:** passed, file edit by the agent, refresh by the user. All accounts shown without an error; log line `showLevelSymbols is not a boolean, using false`.

### Step 11 of 12: Start with a broken file (US1)

**Why this step:** AgentTacho then runs on a stand-in configuration, which must not turn off "start at login" or end up in your file.

**Needs:** Step 10. It tells you most when "Start at login" is on; check that in Settings > General first.

**Do:**

1. Run `cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.good && osascript -e 'quit app "AgentTacho"'; sleep 2; printf '{' > ~/.config/agenttacho/config.json; open /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/050-review-findings-sweep/build/AgentTacho.app` in a terminal.
2. Wait for the first refresh, then open System Settings > General > Login Items.
3. Run `cp -p ~/.config/agenttacho/config.json.good ~/.config/agenttacho/config.json` and choose "Refresh now".

**What you should see:** the dropdown shows the configuration error, AgentTacho is still listed as a login item, and after the repair your accounts are back. The log has a `configuration reloaded` line.

**If you see something else:** a missing login item means the stand-in configuration was applied to the system.

**Result:** passed, file and restart by the agent, observations by the user. With the broken file: the dropdown showed the configuration error, AgentTacho stayed listed under Login Items, no login item line in the log, the file kept its checksum 60ba4b2d. After the repair and a refresh: all accounts back, no stand-in account.

### Step 12 of 12: Put everything back (US1)

**Why this step:** your own configuration and app return, and the copies made along the way go.

**Needs:** Step 2.

**Run:**

```
osascript -e 'quit app "AgentTacho"'; sleep 2; mv ~/.config/agenttacho/config.json.before-050 ~/.config/agenttacho/config.json && rm -f ~/.config/agenttacho/config.json.good ~/.config/agenttacho/edit.json; open /Applications/AgentTacho.app
```

**What you should see:** AgentTacho starts with your original settings.

**If you see something else:** if nothing starts, the installed app is not in `/Applications`; open it from where you keep it.

**Result:** passed, run by the agent. `config.json` has the checksum of the backup (b550753f), the helper copies are gone, the installed AgentTacho runs again with 0 source errors. The command opens the app by its path now: the bundle identifier alone could have started the test build.

## Not covered here

- **Free reset reminders (US2):** they need a free limit reset that expires within three days and an unanswered notification prompt. The tracker, the record and the queue are covered by tests; real delivery by macOS is not.
- **Another login with an earlier window (US2):** needs a second Claude login in the same directory.
- **The false "↑" after adding a session directory (US2):** needs a budget with half an hour of observations; covered by tests.
- **Sign-in log lines and "no data" lines (US3):** need a failing sign-in or an unreadable record source; covered by tests.

## Coverage

- **US1 (settings survive):** steps 2 to 11.
- **US2 (notifications and markers):** automated tests only, step 1.
- **US3 (the log):** the reload, save, conflict, dropped change and wrong type lines in steps 4, 5, 9, 10 and 11; the other lines by tests.

## Results

All 12 steps passed on 2026-12-22, step 9 on the second try.

- **Works as intended:** a hand edit and a Settings change both survive, Settings wins a conflict and the log names it, Undo keeps a later hand edit, a broken file is never written, a waiting change is applied after the repair, a wrong type falls back to the default, and a start with a broken file leaves the login item alone.
- **Found and fixed:** closing the Settings window did not discard a refused change, so it was written after the next refresh. SwiftUI's `onDisappear` does not come when macOS hides the Settings window. The view watches the window's close event now.
- **Tests after the fix:** all pass. The two wall-clock suites needed a run of their own, because they failed under load right after the build.
- **Not tried:** see "Not covered here". Notifications are turned off for AgentTacho on the test Mac (`Notifications are not allowed for this application`, in the log since 2026-12-17), so real reminders could not have appeared.
