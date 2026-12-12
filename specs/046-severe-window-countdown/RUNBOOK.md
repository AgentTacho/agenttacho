---
runbook_version: 1
feature: 046-severe-window-countdown
status: drafted
mode: full
steps_total: 5
step_results: pending,pending,pending,pending,pending
drafted_at: f777122e
drafted_fingerprint: 826f23ef9a713faea0fc6503e9aa5b9d0fd5589fe4dd2bc3a372426b326bcf5a
tested_at:
tested_fingerprint:
updated: 2026-12-12
---

# Try it: Most Severe Window and Reset Countdown

<!-- runbook-status -->
> **Status:** drafted · 0 of 5 steps · Mode: full · Drafted at f777122e · 2026-12-12
<!-- /runbook-status -->

## What you're testing

The demo shows a Claude window crossing a threshold and a separate model reaching its limit. You will inspect both accounts, change the preferred window and toggle the countdown.

## Test environment

Use the local AgentTacho demo build with its bundled default scenario. It supplies invented accounts and usage without using account credentials. Have the feature worktree open on a Mac with the repository's build prerequisites.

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

**Result:**

### Step 2 of 5: Watch the two menu bar entries (US2)

**Why this step:** See how a warning percentage and a real limit countdown look side by side.

**Needs:** The demo from step 1.

**Do:**

1. Quit any running copy of AgentTacho or its demo when you are ready to use the demo.
2. Open `build/AgentTacho Demo.app` from the feature worktree.
3. Give the default scenario about 12 seconds to reach its final frame. Look at the first two Claude entries.

**What you should see:** Claude Max Work shows `7d 85%`. Claude Max Personal shows `Fable ↻2h 14m` near the start of the final frame and counts down as time passes.

**If you see something else:** Check that you opened the newly built demo and waited for its final frame.

**Result:**

### Step 3 of 5: Choose a preferred row during an override (US1)

**Why this step:** Verify that clicking a row saves the preference even when the most severe window is already showing.

**Needs:** The final demo frame from step 2.

**Do:**

1. Open AgentTacho from the menu bar and find Claude Max Work.
2. Confirm that the filled dot is on Fable and the section header shows `7d 85%` with a note explaining the switch.
3. Click the 7-day row, then click Fable again.

**What you should see:** The dot follows the clicked row. When Fable is preferred, the header explains why the bar is showing 7-day. The bar still shows 85% while that window is at warning.

**If you see something else:** Check that you are clicking rows in Claude Max Work.

**Result:**

### Step 4 of 5: Change the countdown preference (US3)

**Why this step:** Confirm that the checkbox controls the preview and saves the display preference.

**Needs:** The demo final frame from step 2.

**Do:**

1. Open Settings from the dropdown and select **Menu Bar**.
2. Clear **Show time until reset at a limit** and check the preview and live bar.
3. Close and reopen Settings, confirm the checkbox is still clear, then select it again.

**What you should see:** Claude Max Personal changes from a countdown to `Fable 100%` while the box is clear, and shows its countdown again when selected. The dropdown header keeps its percentage throughout.

**If you see something else:** Relocate the Fable account in the preview and check that its limit is still active.

**Result:**

### Step 5 of 5: Listen to the reset description (US2)

**Why this step:** Check that VoiceOver conveys the window identity and time remaining.

**Needs:** A visible Fable countdown and VoiceOver.

**Do:**

1. Move VoiceOver focus to the AgentTacho menu bar item.
2. Listen for Claude Max Personal, the Fable limit, and the time until reset.
3. Open the dropdown and compare VoiceOver's preferred and temporarily shown labels for Claude Max Work.

**What you should see:** VoiceOver announces the Fable limit, says it is over limit and reads the remaining time in words. The Work rows distinguish the preference from the currently shown window.

**If you see something else:** Confirm that the countdown setting is on and the demo is still in its final frame.

**Result:**

## Not covered here

The exact reset boundary and the Codex reached flag below 100% are exercised by the automated countdown tests. The default demo's reset time is too far ahead for this walkthrough.

## Coverage

- US1 is covered by the threshold override and preferred-row steps.
- US2 is covered by the visible countdown and VoiceOver steps.
- US3 is covered by toggling and reopening Settings.

## Results
