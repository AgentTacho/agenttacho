---
runbook_version: 1
feature: 048-subagent-profile-inheritance
status: passed
mode: full
steps_total: 7
step_results: passed,passed,skipped,skipped,skipped,skipped,skipped
drafted_at: 1191c5c2
drafted_fingerprint: d909a08483fbf2f8f5522fcea3a8d0e50f1f38913f49a52f61211e9a7cbad689
tested_at: 1191c5c2
tested_fingerprint: d909a08483fbf2f8f5522fcea3a8d0e50f1f38913f49a52f61211e9a7cbad689
updated: 2026-12-17
---

# Try it: Subagent profile inheritance

<!-- runbook-status -->
> **Status:** passed · 7 of 7 steps (2 passed, 5 skipped) · Mode: full · Tested at 1191c5c2 · 2026-12-17
<!-- /runbook-status -->








## What you're testing

That a Claude Code subagent session file below `<session-id>/subagents/` counts for the profile that ran its parent session, instead of falling through to the Vertex session kind that grabs every `req_vrtx_` request id. The journey: build and launch the updated app, plant a synthetic session (a parent file and its subagent, both with `req_vrtx_` records and no profile named anywhere), add two temporary accounts that share one projects tree, watch the Vertex kind take everything (the state the spec fixes), then append the parent's shape line and watch one single refresh move every record, the subagent's included, to the account owning the named directory, and finally delete the parent and watch the subagent fall back to the rule step. The refresh log line carries the story: `profile named`, `inherited` and `none`.

## Test environment

| Fixture | Set up by | Teardown |
|---|---|---|
| agenttacho-app (slow local) | agent, `make run` from the 048 worktree in Step 1 | `killall AgentTacho 2>/dev/null` (run in the wrap-up; the installed app was started again) |
| inherit-byhand-tree | agent, Step 2's commands under `~/agent-sessions/inherit-byhand` | `rm -rf ~/agent-sessions/inherit-byhand` (run in the wrap-up) |

Step 1 additionally backs up `~/.config/agenttacho/config.json` to the scratch folder. In this run the configuration was never modified, so no restore was needed; the backup stays in the scratch folder.

## Steps

### Step 1 of 7: Back up the configuration and launch the updated app (US1)

**Why this step:** the inheritance change must be in the running app, and the walkthrough temporarily adds accounts to the real configuration, so the current state needs a backup first.

**Needs:** none.

**Run:**

```
cp ~/.config/agenttacho/config.json specs/048-subagent-profile-inheritance/.walkthrough/config-backup.json
killall AgentTacho 2>/dev/null; make run
```

**What you should see:** the config backup lands in the scratch folder, the running AgentTacho quits, the build finishes, and the menu bar icon appears. `make run` builds and opens this worktree's binary; an already-running instance would silently keep the old code, which is why it is killed first.

**If you see something else:** a build error means the worktree is not on branch `048-subagent-profile-inheritance`; check `git branch --show-current`.

**Result:** passed (agent ran it, 2026-12-17). Expected vs actual:
- ✔ config backup in the scratch folder → `config-backup.json`, 4.1 KB
- ✔ running AgentTacho quit → `killall` exit 0
- ✔ build finished and opened → `Build complete! (55,96 Sek.)`, `Built build/AgentTacho.app`, process confirmed running

### Step 2 of 7: Plant the synthetic session (US1)

**Why this step:** the mis-attribution the spec fixes needs a parent session file and a subagent file whose own shape lines name no configured directory, both holding `req_vrtx_` records.

**Needs:** Step 1 (nothing writes to the app's directories; the tree is plain data).

**Run:**

```
FIX=~/agent-sessions/inherit-byhand
rm -rf "$FIX"
mkdir -p "$FIX/work/claude" "$FIX/vertex/claude" "$FIX/shared/projects/-Users-roland-agent-sessions-inherit-byhand"
ln -s "$FIX/shared/projects" "$FIX/work/claude/projects"
ln -s "$FIX/shared/projects" "$FIX/vertex/claude/projects"
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
P="$FIX/shared/projects/-Users-roland-agent-sessions-inherit-byhand/11111111-1111-1111-1111-111111111111"
mkdir -p "$P/subagents"
cat > "$P.jsonl" <<EOF
{"type":"assistant","timestamp":"$TS","requestId":"req_vrtx_p1","uuid":"p1","sessionId":"11111111-1111-1111-1111-111111111111","cwd":"$FIX","message":{"id":"msg_vrtx_p1","model":"fixture/glm-4","role":"assistant","content":[],"usage":{"input_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":10}}}
EOF
cat > "$P/subagents/agent-1.jsonl" <<EOF
{"type":"api-request-shape","sessionId":"agent-1","shape":{"system":[{"type":"text","text":"You are a subagent with no memory of your own."}]}}
{"type":"assistant","timestamp":"$TS","requestId":"req_vrtx_a1","uuid":"a1","sessionId":"11111111-1111-1111-1111-111111111111","cwd":"$FIX","message":{"id":"msg_vrtx_a1","model":"fixture/glm-4","role":"assistant","content":[],"usage":{"input_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":10}}}
EOF
find "$FIX/shared/projects" -name "*.jsonl"
```

**What you should see:** `find` lists the parent file and the subagent file, both below the one shared projects tree that both profile folders link to. The records carry `req_vrtx_` ids and the model `fixture/glm-4`, which no existing account's condition matches, so only the two temporary accounts of Step 3 can ever claim them.

**If you see something else:** a "File exists" error from `ln -s` means a leftover tree from an earlier run; `rm -rf "$FIX"` in the block removes it, so rerun the whole block.

**Result:** passed (agent ran it, 2026-12-17). Expected vs actual:
- ✔ `find` lists both files → `11111111-1111-1111-1111-111111111111.jsonl` and its `subagents/agent-1.jsonl`, both below the one shared projects tree
- ✔ both profile folders' `projects` links point at the shared tree (no errors from `ln -s`)

### Step 3 of 7: Add the two temporary accounts (US1)

**Why this step:** the walkthrough needs the account that owns the parent's directory (a Claude Code account of kind Other provider) and a Vertex-kind account on another directory sharing the same projects tree, exactly the colliding pair of the diagnosed defect.

**Needs:** Step 2 (the directories must exist when the app scans them).

**Do:**

1. Open AgentTacho's Settings, then Accounts, and add an account named "Byhand Work".
2. Set its budget to Own budget and leave the amount empty.
3. In Usage source, set the Claude Code directory to `~/agent-sessions/inherit-byhand/work/claude`.
4. In Which sessions count, set Sessions to Other provider, tick Only when, and set the condition: Model, starts with, `fixture/`.
5. Save, then add the second account "Byhand Vertex" the same way: Claude Code directory `~/agent-sessions/inherit-byhand/vertex/claude`, Sessions: Vertex, Own budget with no amount, condition Model starts with `fixture/`.
6. Save and close Settings.

**What you should see:** both accounts appear in the list and the menu bar; the condition keeps them from claiming any real usage, because every real record's model fails it.

**If you see something else:** a "cannot be told apart" warning points at a missing condition; recheck the Only when row.

**Result:** skipped. The maintainer declined adding the temporary accounts to the real configuration, which this step's Settings edits would have done; the demo build cannot substitute because its demo sources (`Sources/DemoMode/DemoSources.swift`) feed records directly and bypass the session log index and the attributor, so none of the changed code would run.

### Step 4 of 7: Watch the Vertex kind take the subagent's records (US1)

**Why this step:** this is the before state: without a named or inherited profile, the rule step decides, and the Vertex kind claims every `req_vrtx_` record, the parent's and the subagent's alike.

**Needs:** Steps 1 to 3.

**Run:**

```
grep "\[sessionLogs\]" ~/Library/Logs/agenttacho/usage.log | tail -1
```

**What you should see:** a refresh line whose timestamp is after the accounts were added, ending with `profile named 0, inherited 0, none 2`. Open the dropdown: Byhand Vertex holds 220 tokens (both records, 110 each) and Byhand Work holds nothing.

**If you see something else:** an older timestamp means no refresh ran yet; open the dropdown once more or wait for the periodic refresh (5 minutes by default), then grep again. Byhand Work showing usage would mean a shape line already names its directory; check Step 2's parent file.

**Result:** skipped. Needs the accounts of Step 3, which the maintainer declined.

### Step 5 of 7: Append the parent's shape line and watch one refresh correct everything (US2)

**Why this step:** the parent names its configuration directory only in lines appended after the files were read, the hardest ordering case; within that one refresh the parent's own records take the profile and the subagent inherits it.

**Needs:** Step 4 (the before state was observed).

**Run:**

```
FIX=~/agent-sessions/inherit-byhand
TS=$(date -u +%Y-%m-%dT%H:%M:%SZ)
P="$FIX/shared/projects/-Users-roland-agent-sessions-inherit-byhand/11111111-1111-1111-1111-111111111111"
cat >> "$P.jsonl" <<EOF
{"type":"api-request-shape","sessionId":"11111111-1111-1111-1111-111111111111","shape":{"system":[{"type":"text","text":"You have a persistent file-based memory at $FIX/work/claude/projects/-Users-roland-agent-sessions-inherit-byhand/memory/."}]}}
{"type":"assistant","timestamp":"$TS","requestId":"req_vrtx_p2","uuid":"p2","sessionId":"11111111-1111-1111-1111-111111111111","cwd":"$FIX","message":{"id":"msg_vrtx_p2","model":"fixture/glm-4","role":"assistant","content":[],"usage":{"input_tokens":100,"cache_creation_input_tokens":0,"cache_read_input_tokens":0,"output_tokens":10}}}
EOF
```

Then wait for the next refresh (open the dropdown, or wait up to 5 minutes) and grep again:

```
grep "\[sessionLogs\]" ~/Library/Logs/agenttacho/usage.log | tail -1
```

**What you should see:** a refresh line newer than the append, ending with `profile named 1, inherited 1, none 0`. In the dropdown, Byhand Work holds 330 tokens (the parent's two records and the subagent's one, 110 each) and Byhand Vertex holds nothing: the inherited profile claimed the subagent's records before the Vertex kind could, in the same refresh that learned the parent's profile.

**If you see something else:** `profile named 1, inherited 0, none 1` means the subagent did not inherit; check that its file still sits below the `subagents` folder of the parent's session id. Byhand Vertex keeping the records means the parent's appended shape line did not name the work directory; check the path in the appended line against Step 3's directory.

**Result:** skipped. Needs the accounts of Step 3, which the maintainer declined. The behavior this step observes is covered by the unit test `lateParentProfileCorrectsSubagentsInTheSameRefresh` and `subagentReadWithItsParentIsCorrectedInTheSameRefresh`.

### Step 6 of 7: Delete the parent and watch the fallback (US3)

**Why this step:** without a parent, nothing changes: the rule step decides again, exactly as before the feature, and the refresh log line shows the subagent in the none bucket.

**Needs:** Step 5.

**Run:**

```
rm ~/agent-sessions/inherit-byhand/shared/projects/-Users-roland-agent-sessions-inherit-byhand/11111111-1111-1111-1111-111111111111.jsonl
```

Then wait for the next refresh and grep again:

```
grep "\[sessionLogs\]" ~/Library/Logs/agenttacho/usage.log | tail -1
```

**What you should see:** a refresh line newer than the delete, ending with `profile named 0, inherited 0, none 1`. In the dropdown, Byhand Vertex holds 110 tokens (the subagent's record, back on the Vertex kind) and Byhand Work holds nothing.

**If you see something else:** Byhand Work keeping the subagent's tokens would mean the stored inherited profile survived its vanished parent; that is the defect the reconcile pass exists to prevent, so note the log line and the dropdown state verbatim.

**Result:** skipped. Needs the accounts of Step 3, which the maintainer declined. The behavior this step observes is covered by the unit tests `vanishedParentTakesTheSubagentBackToTheRuleStep` and `grownSubagentLosesTheVanishedParentsAttribution`.

### Step 7 of 7: Restore the real configuration (US3)

**Why this step:** the walkthrough added accounts and data to the real configuration; both go away again so the menu bar is back to its real state.

**Needs:** Steps 1 to 6.

**Run:**

```
killall AgentTacho 2>/dev/null
cp specs/048-subagent-profile-inheritance/.walkthrough/config-backup.json ~/.config/agenttacho/config.json
rm -rf ~/agent-sessions/inherit-byhand
open -a AgentTacho
```

**What you should see:** the app quits, the backed-up configuration returns (the two Byhand accounts are gone), the synthetic tree disappears, and your usual AgentTacho starts again with the real accounts. If `open -a AgentTacho` picks the wrong copy, start it the way you usually do.

**If you see something else:** the Byhand accounts still listed means the restore came too early or the app saved after it; quit the app, restore the backup again, then start it.

**Result:** skipped as a verification step: the configuration was never modified (Steps 3 to 6 did not run), so there was nothing to restore. The teardown actions still ran in the wrap-up: the synthetic tree was removed, the worktree build was quit, the installed AgentTacho was started again, and the configuration was verified byte-identical to the Step 1 backup. The backup stays in the scratch folder.

## Not covered here

- The same-refresh scan order (a subagent read before its parent in one refresh): needs control over the enumeration order; covered by the unit test `subagentReadWithItsParentIsCorrectedInTheSameRefresh`.
- A directory moving between accounts (US2 scenario 3): covered by the unit test `claimantChangeMovesTheInheritedProfileWithIt`.
- Ambiguous shape lines, nested subagent folders, shared trees reached in different scan orders, and parents predating the collection window: covered by unit tests and the spec's edge-case list.
- The log line's byte and CPU segments: unchanged by this feature.

## Coverage

- US1 (subagent usage counts for the profile that ran it): Steps 1 to 5, with Step 4 showing the before state and Step 5 the flip.
- US2 (a late parent still corrects its subagents in the same refresh): Step 5.
- US3 (without a parent, nothing changes): Steps 6 and 7.
- FR-004 (the log line's inherited count): Steps 4, 5 and 6.
- The journey was designed to exercise every story; in this run Steps 3 to 7 were skipped, so the behavioral steps rest on the unit tests named there.

## Results

7 steps: 2 passed, 0 failed, 5 skipped.

Steps 1 and 2 ran and passed: the updated app builds, launches from this worktree, and reads the planted synthetic session; the fixture tree existed exactly as designed. The maintainer then declined the only remaining state change (two temporary accounts in the real configuration, Step 3), so the three observation steps and the restore step were skipped. The demo build cannot substitute: its sources feed records directly and bypass the session log index and the attributor, so none of the changed code would run.

A reader still knows, from the unit suite that ran green in this same build (2925 tests, `make test`): a subagent file with `req_vrtx_` records and no named directory inherits its parent's profile within the same refresh (US1, US2), keeps a profile its own lines name, follows a directory that moves between accounts, and falls back to the rule step when the parent is gone (US3), with the refresh log line counting `named`, `inherited` and `none` (FR-004). The manual observation path stays fully documented in Steps 3 to 6 for a later run against a throwaway configuration.

The wrap-up tore everything down: the synthetic tree is gone, the worktree build was quit, the installed AgentTacho is running again, and `~/.config/agenttacho/config.json` was never modified (verified against the Step 1 backup).
