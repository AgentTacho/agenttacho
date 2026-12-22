---
runbook_version: 1
feature: 050-review-findings-sweep
status: drafted
mode: light
steps_total: 12
step_results: pending,pending,pending,pending,pending,pending,pending,pending,pending,pending,pending,pending
drafted_at: c70a7696
drafted_fingerprint: 898809d267abd9dd5c1a055913cdbea69f02f6aa35bf7b0c2d9873df875d9409
tested_at:
tested_fingerprint:
updated: 2026-12-22
---

# Try it: Settings and Reminders Are Never Lost Silently

<!-- runbook-status -->
> **Status:** drafted · 0 of 12 steps · Mode: light · Drafted at c70a7696 · 2026-12-22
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

**Result:**

### Step 2 of 12: Back up the configuration and start the test build (US1)

**Why this step:** the next steps change your real file, and you want it back afterwards.

**Needs:** Step 1.

**Run:**

```
cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.before-050 && osascript -e 'quit app "AgentTacho"'; sleep 2; open /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/050-review-findings-sweep/build/AgentTacho.app
```

**What you should see:** your AgentTacho quits and the test build appears in the menu bar with your usual accounts.

**If you see something else:** no menu bar item means the old copy still runs; quit it and open the test build again.

**Result:**

### Step 3 of 12: Change the file by hand (US1)

**Why this step:** this is the hand edit that Settings used to overwrite.

**Needs:** Step 2. Open Settings > Menu Bar first and leave the window open.

**Run:**

```
jq '.refreshIntervalSeconds = 420' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json && jq '{refreshIntervalSeconds, levelColor}' ~/.config/agenttacho/config.json
```

**What you should see:** `refreshIntervalSeconds` is 420.

**If you see something else:** a `jq` error leaves the original file in place; fix the command and repeat.

**Result:**

### Step 4 of 12: Change another setting in Settings (US1)

**Why this step:** both changes must survive.

**Needs:** Step 3, right after it.

**Do:**

1. In Settings > Menu Bar choose another "Level color" than the current one.
2. Wait a second.
3. Open Settings > General and look at the refresh interval, then open Settings > Log.

**What you should see:** the interval shows 420 seconds and the new color is selected. The log has a `configuration reloaded` line and a `saved from settings` line that ends with the display direction. No line says `changed in the file and in settings`.

**If you see something else:** the old interval means the hand edit was lost, which is the defect this feature fixes.

**Result:**

### Step 5 of 12: Provoke a conflict (US1)

**Why this step:** when both sides change the same setting, Settings wins and says so.

**Needs:** Step 4, with Settings > Menu Bar open. The next refresh must not run between the command and your click, so be quick.

**Run:**

```
jq '.levelColor = "off"' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json
```

**What you should see:** nothing yet. Now choose a color in Settings that is neither "Off" nor the current one. Your choice stays, and the log says `changed in the file and in settings, kept the settings value: levelColor`.

**If you see something else:** if Settings already shows "Off", a refresh picked up the edit first; that is correct behavior, repeat the step.

**Result:**

### Step 6 of 12: Undo keeps the hand edit (US1)

**Why this step:** Undo must take back only what you did in Settings.

**Needs:** Step 5.

**Do:**

1. In Settings > Menu Bar switch "Mark levels with ⚠ / ‼" to the other state and wait a second.
2. In a terminal run `jq '.refreshIntervalSeconds = 480' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json`.
3. Click the Settings window and press Command-Z. Wait a second.

**What you should see:** the checkbox is back in its earlier state and the refresh interval in Settings > General is 480 seconds.

**If you see something else:** an interval of 420 means Undo removed the hand edit.

**Result:**

### Step 7 of 12: Break the file and change something (US1)

**Why this step:** AgentTacho must never write over a file it cannot read.

**Needs:** Step 6.

**Run:**

```
cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.good && printf '{ "version": 1, "accounts": [' > ~/.config/agenttacho/config.json && shasum ~/.config/agenttacho/config.json
```

**What you should see:** a checksum. Now change the level color in Settings: a red "Not applied" line with the read error appears, and running `shasum ~/.config/agenttacho/config.json` again gives the same checksum.

**If you see something else:** another checksum means the broken file was overwritten.

**Result:**

### Step 8 of 12: Repair the file (US1)

**Why this step:** the waiting change is applied on its own once the file is valid.

**Needs:** Step 7, with the Settings window still open.

**Run:**

```
cp -p ~/.config/agenttacho/config.json.good ~/.config/agenttacho/config.json
```

**What you should see:** after "Refresh now" in the dropdown, the "Not applied" line disappears, the color from step 7 is selected and is in the file.

**If you see something else:** if the line stays, note its text; the file may still be invalid.

**Result:**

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

**Result:**

### Step 10 of 12: Use a wrong type (US1)

**Why this step:** a typo in one switch must not disable the whole configuration.

**Needs:** Step 9.

**Run:**

```
jq '.showLevelSymbols = "yes"' ~/.config/agenttacho/config.json > ~/.config/agenttacho/edit.json && mv ~/.config/agenttacho/edit.json ~/.config/agenttacho/config.json
```

**What you should see:** after "Refresh now" your accounts are all there without an error in the dropdown, and the log says `showLevelSymbols is not a boolean, using false`.

**If you see something else:** a configuration error in the dropdown means the value still makes the file invalid.

**Result:**

### Step 11 of 12: Start with a broken file (US1)

**Why this step:** AgentTacho then runs on a stand-in configuration, which must not turn off "start at login" or end up in your file.

**Needs:** Step 10. It tells you most when "Start at login" is on; check that in Settings > General first.

**Do:**

1. Run `cp -p ~/.config/agenttacho/config.json ~/.config/agenttacho/config.json.good && osascript -e 'quit app "AgentTacho"'; sleep 2; printf '{' > ~/.config/agenttacho/config.json; open /Users/roland/Projects/tools/agenttacho/agenttacho/.claude/worktrees/050-review-findings-sweep/build/AgentTacho.app` in a terminal.
2. Wait for the first refresh, then open System Settings > General > Login Items.
3. Run `cp -p ~/.config/agenttacho/config.json.good ~/.config/agenttacho/config.json` and choose "Refresh now".

**What you should see:** the dropdown shows the configuration error, AgentTacho is still listed as a login item, and after the repair your accounts are back. The log has a `configuration reloaded` line.

**If you see something else:** a missing login item means the stand-in configuration was applied to the system.

**Result:**

### Step 12 of 12: Put everything back (US1)

**Why this step:** your own configuration and app return, and the copies made along the way go.

**Needs:** Step 2.

**Run:**

```
osascript -e 'quit app "AgentTacho"'; sleep 2; mv ~/.config/agenttacho/config.json.before-050 ~/.config/agenttacho/config.json && rm -f ~/.config/agenttacho/config.json.good ~/.config/agenttacho/edit.json; open -b dev.rhuss.agenttacho
```

**What you should see:** AgentTacho starts with your original settings.

**If you see something else:** if the test build starts instead of the installed app, quit it and open AgentTacho from your Applications folder.

**Result:**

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
