---
runbook_version: 1
feature: 047-opencode-v2-reader
status: drafted
mode: full
steps_total: 6
step_results: pending,pending,pending,pending,pending,pending
drafted_at: 57736c7c
drafted_fingerprint: 00a74ec31e1cfe077b53574bb223f1f33079ffcca432c984c6c4740239fcda0f
tested_at:
tested_fingerprint:
updated: 2026-12-16
---

# Try it: OpenCode 2.x reader

<!-- runbook-status -->
> **Status:** drafted · 0 of 6 steps · Mode: full · Drafted at 57736c7c · 2026-12-16
<!-- /runbook-status -->

## What you're testing

That OpenCode 2.x usage counts again, message by message, next to databases that still use the v1 layout, read through the data directories on Settings > Sources. The journey: build the updated app, let it read the real 2.x profile databases through one wildcard entry, prove both layouts count side by side with synthetic databases, watch a streaming message count after it completes, and check the README's promise.

## Test environment

No fixtures are running yet (draft). The journey plans to use: the app built by `make app` (slow local), a live OpenCode session (process), and synthetic databases created by Step 4's commands under `~/agent-sessions/opencode-byhand`.

## Steps

### Step 1 of 6: Build and launch the updated app (US1)

**Why this step:** the reader change must be in the running app before anything can count.

**Needs:** none.

**Run:**

```
killall AgentTacho 2>/dev/null; make run
```

**What you should see:** the running AgentTacho quits, the build finishes, `make run` opens the new binary, and the menu bar icon appears. `make app` alone only builds: an already-running instance keeps running, and its icon would silently satisfy this step while the old reader is still in charge.

**If you see something else:** a build error means the worktree is not on branch `047-opencode-v2-reader` or sources changed; check `git branch --show-current` first.

**Result:**

### Step 2 of 6: Add the profile wildcard entry (US3)

**Why this step:** the real OpenCode 2.x usage sits in profile databases; one wildcard entry covers them all with no discovery logic.

**Needs:** Step 1 (the app running).

**Do:**

1. Open AgentTacho's Settings, then General > Sources.
2. In the OpenCode data directory list, add the entry `~/.local/share/aprofile/profiles/opencode/*/data/opencode`.
3. Apply.

**What you should see:** the entry is accepted; the matched profile folders each hold an `opencode.db`.

**If you see something else:** a "Not applied" problem line means the entry broke a wildcard rule; check for typos in the path.

**Result:**

### Step 3 of 6: See the profile usage count (US1)

**Why this step:** this is the core promise: 2.x messages count again, priced and attributed like v1 usage.

**Needs:** Step 2.

**Do:**

1. Wait for the next refresh, then open the dropdown.
2. Find the OpenCode account (or the Unassigned entry when no account matches).
3. Expand its breakdown.

**What you should see:** OpenCode usage from the profile databases, priced per model with a per-project split, and no error or "not supported yet" line anywhere.

**If you see something else:** zero usage with an error line means a profile database is busy or refused; the previous values stay, marked stale, and the other profiles still count.

**Result:**

### Step 4 of 6: Prove both layouts count side by side (US2)

**Why this step:** mixed versions are the normal state during a migration; the reader must read each database by its own layout in one refresh.

**Needs:** Step 1 (the app running).

**Run:**

```
mkdir -p ~/agent-sessions/opencode-byhand/v1x ~/agent-sessions/opencode-byhand/v2x ~/agent-sessions/opencode-byhand/empty
T=$(( $(date +%s) * 1000 ))
sqlite3 ~/agent-sessions/opencode-byhand/v1x/opencode.db <<EOF
CREATE TABLE session (id text PRIMARY KEY, directory text NOT NULL);
CREATE TABLE message (id text PRIMARY KEY, session_id text NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL);
INSERT INTO session VALUES ('ses_v1', '/tmp/byhand-v1');
INSERT INTO message VALUES ('msg_v1', 'ses_v1', $T, $T, '{"role":"assistant","providerID":"google-vertex","modelID":"claude-opus-4-6","time":{"created":$T,"completed":$T},"tokens":{"input":100,"output":50,"reasoning":10,"cache":{"read":5,"write":0}},"cost":0.01}');
EOF
sqlite3 ~/agent-sessions/opencode-byhand/v2x/opencode.db <<EOF
CREATE TABLE session_v2 (id text PRIMARY KEY, directory text NOT NULL);
CREATE TABLE session_message (id text PRIMARY KEY, session_id text NOT NULL, type text NOT NULL, seq integer NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL);
INSERT INTO session_v2 VALUES ('ses_v2', '/tmp/byhand-v2');
INSERT INTO session_message VALUES ('msg_v2', 'ses_v2', 'assistant', 0, $T, $T, '{"model":{"id":"claude-opus-4-6","providerID":"google-vertex"},"time":{"created":$T,"completed":$T},"tokens":{"input":100,"output":50,"reasoning":10,"cache":{"read":5,"write":0}},"cost":0.01}');
INSERT INTO session_message VALUES ('msg_u2', 'ses_v2', 'user', 1, $T, $T, '{"text":"hello"}');
EOF
sqlite3 ~/agent-sessions/opencode-byhand/empty/opencode.db <<EOF
CREATE TABLE session_v2 (id text PRIMARY KEY, directory text NOT NULL);
CREATE TABLE session_message (id text PRIMARY KEY, session_id text NOT NULL, type text NOT NULL, seq integer NOT NULL, time_created integer NOT NULL, time_updated integer NOT NULL, data text NOT NULL);
EOF
```

Then add `~/agent-sessions/opencode-byhand/*` as a second OpenCode data directory on Settings > Sources and apply.

**What you should see:** after the next refresh, two new messages count, one from each layout, each with 100 input and 60 output tokens (reasoning inside output) attributed to `/tmp/byhand-v1` and `/tmp/byhand-v2`. The `user` row and the empty database add nothing and produce no error.

**If you see something else:** only one message counting means the other database's layout was not detected; check its tables with `sqlite3 <path> '.tables'`.

**Result:**

### Step 5 of 6: Watch a streaming message count after completion (US2)

**Why this step:** counting must not depend on OpenCode bumping `time_updated` when a message completes; only a completed message counts, exactly once.

**Needs:** Step 1 (the app running), an OpenCode installation with a configured model.

**Do:**

1. Note the OpenCode account's current token total in the dropdown.
2. Start `opencode` in a terminal and send a short prompt.
3. While the answer streams, check the dropdown again: the message does not count yet.
4. After the answer completes, wait for AgentTacho's next refresh and check once more.

**What you should see:** the new message's tokens appear only after completion, added exactly once to the account's totals.

**If you see something else:** the message never counting points at a provider that matches no account; check the breakdown's per-model rows and the account's provider matching.

**Result:**

### Step 6 of 6: Check the README describes both layouts (US1)

**Why this step:** the published promise must match what the reader now does.

**Needs:** none.

**Run:**

```
rg -n "session_v2" README.md
```

**What you should see:** the OpenCode bullet in "How it works" names both layouts' ordinary tables and says each database is detected per file, with v1 winning when both sets of tables exist.

**If you see something else:** no match means the README bullet was not updated; see the plan's docs task.

**Result:**

## Not covered here

- The cap of 100 wildcard matches (needs 101 folders; covered by unit tests).
- The hardened read-only open refusing crafted databases (views, virtual tables, shadowing `pragma_table_list`; covered by unit tests).
- Stale-on-error while a database is busy or locked (covered by unit tests; forcing it on a live database is unreliable).
- Forked sessions (no forked session exists on this machine; the spec records the no-dedup decision).

## Coverage

- US1 (2.x usage counts toward the right budget): Steps 1, 3 and 6.
- US2 (both layouts coexist in one refresh): Steps 4 and 5.
- US3 (profiles through the wildcard directories): Step 2.
- Every story is exercised; the parts left out are listed under "Not covered here".

## Results
