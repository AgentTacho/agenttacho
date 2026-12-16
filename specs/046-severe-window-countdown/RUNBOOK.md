---
runbook_version: 1
feature: 046-severe-window-countdown
status: passed
mode: full
steps_total: 5
step_results: passed,passed,passed,passed,skipped
drafted_at: f777122e
drafted_fingerprint: 826f23ef9a713faea0fc6503e9aa5b9d0fd5589fe4dd2bc3a372426b326bcf5a
tested_at: f1ba3d05
tested_fingerprint: 236cbc4be282ca1f47c3f24e1d40434b17bd74f1504854d094bea8fcacafe53f
updated: 2026-12-16
---

# Try it: Most Severe Window and Reset Countdown

<!-- runbook-status -->
> **Status:** passed · 5 of 5 steps (4 passed, 1 skipped) · Mode: full · Tested at f1ba3d05 · 2026-12-16
<!-- /runbook-status -->






## What you're testing

The demo shows a Claude window crossing a threshold and a separate model reaching its limit. You will inspect both accounts, change the preferred window and toggle the countdown.

## Test environment

Use the local AgentTacho demo build with its bundled default scenario. It supplies invented accounts and usage without using account credentials. Have the feature worktree open on a Mac with the repository's build prerequisites.

- **demo-build** (slow local, started by the agent on 2026-12-16): `make app-demo` in the 046 worktree at f1ba3d05, producing `build/AgentTacho Demo.app`. Teardown: none needed, the build output stays under `build/`.

## Steps

### Step 1 of 5: Build the demo (US1)

**Why this step:** The demo supplies both usage states on a repeatable schedule.

**Needs:** The app feature worktree.

**Run:**

```bash
make app-demo
```

**What you should see:** The build reports `Built build/AgentTacho Demo.app`.

**If you see something else:** Resolve the missing build tool or signing issue shown by the Makefile.

**Result:** passed (agent, 2026-12-16). Expected vs actual: ✔ "Built build/AgentTacho Demo.app" → last log line `Built build/AgentTacho Demo.app`, exit 0 (demo build, bundle id dev.rhuss.agenttacho.demo, 0.12.1-dev build 329). Full output in `.walkthrough/step-1.log`.

### Step 2 of 5: Watch the two menu bar entries (US2)

**Why this step:** See how a warning percentage and a real limit countdown look side by side.

**Needs:** The demo from step 1.

**Do:**

1. Quit any running copy of AgentTacho or its demo when you are ready to use the demo.
2. Open `build/AgentTacho Demo.app` from the feature worktree.
3. Give the default scenario about 12 seconds to reach its final frame. Look at the first two Claude entries.

**What you should see:** Claude Max Work shows `7d 85%`. Claude Max Personal shows `Fable ↻2h 14m` near the start of the final frame and counts down as time passes.

**If you see something else:** Check that you opened the newly built demo and waited for its final frame.

**Result:** passed (agent, 2026-12-16). The agent quit the running AgentTacho, opened the demo at 13:24:12 and captured the menu bar with `screencapture` at +15 s and +75 s (`.walkthrough/step-2-*.png`). Expected vs actual: ✔ Work `7d 85%` → `✳ 7d 85%` in orange (warning) in both shots; ✔ Personal `Fable ↻2h 14m` at the start of the final frame → `✳ Fable ↻2h 14m` in red at +15 s; ✔ counts down → `✳ Fable ↻2h 13m` at +75 s, without a refresh.

### Step 3 of 5: Choose a preferred row during an override (US1)

**Why this step:** Verify that clicking a row saves the preference even when the most severe window is already showing.

**Needs:** The final demo frame from step 2.

**Do:**

1. Open AgentTacho from the menu bar and find Claude Max Work.
2. Confirm that the filled dot is on Fable and the section header shows `7d 85%` with a note explaining the switch.
3. Click the 7-day row, then click Fable again.

**What you should see:** The dot follows the clicked row. When Fable is preferred, the header explains why the bar is showing 7-day. The bar still shows 85% while that window is at warning.

**If you see something else:** Check that you are clicking rows in Claude Max Work.

**Result:** passed (user, 2026-12-16, in the demo started in step 2). Reported as matching: the dot was on Fable, the header showed `7d 85%` with the switch note, the dot followed the clicks on 7-day and back to Fable, and the bar stayed at 85%.

### Step 4 of 5: Change the countdown preference (US3)

**Why this step:** Confirm that the checkbox controls the preview and saves the display preference.

**Needs:** The demo final frame from step 2.

**Do:**

1. Open Settings from the dropdown and select **Menu Bar**.
2. Clear **Show time until reset at a limit** and check the preview and live bar.
3. Close and reopen Settings, confirm the checkbox is still clear, then select it again.

**What you should see:** Claude Max Personal changes from a countdown to `Fable 100%` while the box is clear, and shows its countdown again when selected. The dropdown header keeps its percentage throughout.

**If you see something else:** Relocate the Fable account in the preview and check that its limit is still active.

**Result:** passed (user, 2026-12-16). Reported as matching: with the box clear the preview and the live bar showed `Fable 100%`, the box stayed clear after reopening Settings, the countdown came back once selected, and the dropdown header kept its percentage.

### Step 5 of 5: Listen to the reset description (US2)

**Why this step:** Check that VoiceOver conveys the window identity and time remaining.

**Needs:** A visible Fable countdown and VoiceOver.

**Do:**

1. Move VoiceOver focus to the AgentTacho menu bar item.
2. Listen for Claude Max Personal, the Fable limit, and the time until reset.
3. Open the dropdown and compare VoiceOver's preferred and temporarily shown labels for Claude Max Work.

**What you should see:** VoiceOver announces the Fable limit, says it is over limit and reads the remaining time in words. The Work rows distinguish the preference from the currently shown window.

**If you see something else:** Confirm that the countdown setting is on and the demo is still in its final frame.

**Result:** skipped (user, 2026-12-16). Not tried by ear in this session. The announcement texts are asserted by the automated tests `liveCountdownAnnouncesTheWindowTheLimitAndTheWait` and `overrideLabelsDistinguishTheShownWindowFromThePreference`, but what VoiceOver actually speaks was not checked.

## Not covered here

The exact reset boundary and the Codex reached flag below 100% are exercised by the automated countdown tests. The default demo's reset time is too far ahead for this walkthrough.

## Coverage

- US1 is covered by the threshold override and preferred-row steps.
- US2 is covered by the visible countdown and VoiceOver steps.
- US3 is covered by toggling and reopening Settings.

## Results

Run on 2026-12-16 against f1ba3d05: 5 steps, 4 passed, 0 failed, 1 skipped. The demo builds (step 1). The bar shows the threshold override `7d 85%` for the Work account and a live `Fable ↻2h 14m` countdown for the Personal account that drops a minute on its own without a refresh (step 2, with screenshots). Clicking rows during the override moves the preference dot while the bar keeps showing the severe window (step 3), and the Menu Bar checkbox switches the bar and preview between the countdown and `Fable 100%` and persists (step 4). The VoiceOver step (step 5) was skipped; its texts are covered only by automated tests.
