---
runbook_version: 1
feature: 051-remote-sandbox-usage
status: drafted
mode: light
steps_total: 7
step_results: pending,pending,pending,pending,pending,pending,pending
drafted_at: 27215d0a
drafted_fingerprint: 035a01d252fed53eba807e53877f637ab274b04090dea140de26f1632ecdfd25
tested_at:
tested_fingerprint:
updated: 2026-12-24
---

# Try it: Usage from Remote Sandboxes in One View

<!-- runbook-status -->
> **Status:** drafted · 0 of 7 steps · Mode: light · Drafted at 27215d0a · 2026-12-24
<!-- /runbook-status -->

## What you're testing

Sessions harvested from a remote sandbox count for the same project as your local sessions, and the diagnostic log shows where they came from. The journey: run the new test suites, build and start the branch's app, fake a harvested sandbox folder by copying one local session and rewriting its working directory to `/sandbox/agenttacho`, list the folder with a two-level wildcard, check the per-project breakdown and the log lines, then clean up.

The copied session duplicates a real one, so the `agenttacho` row grows by that session's tokens while the test folder exists. That is expected (records in different folders count separately, FR-003) and goes away in the cleanup step.

## Test environment

No fixtures. The test folder lives under `~/agent-sessions/harvest/hostA/main/` and is removed in the last step.

## Steps

### Step 1 of 7: Run the test suites (US1, US2, US3)

**Why this step:** proves the resolver, matcher, origin labels and the end-to-end refresh before touching the real app.

**Run:**

```
make test && make test-release
```

**What you should see:** both finish without failures; the output lists `ProjectResolverForeignTests`, `ForeignProjectMatcherTests`, `OriginLabelTests` and `RemoteSandboxUsageTests` among the executed suites.

**If you see something else:** a failure in a timing-related suite usually means machine load (check `uptime`); a failure in one of the four new suites is a real regression.

**Result:**

### Step 2 of 7: Build and start the branch's app (US1)

**Why this step:** the by-hand checks need the app built from this branch, not the installed release.

**Needs:** Step 1.

**Run:**

```
make run
```

**What you should see:** the build finishes and AgentTacho starts in the menu bar (quit an already running AgentTacho first if the menu bar shows two).

**If you see something else:** a build error means the branch does not compile on this machine; a signing prompt is the usual local build behavior.

**Result:**

### Step 3 of 7: Fake a harvested sandbox folder (US1, US2)

**Why this step:** stands in for the harvest tool: one machine folder `hostA`, one sandbox folder `main`, a session whose working directory names `/sandbox/agenttacho`.

**Run:**

```
mkdir -p ~/agent-sessions/harvest/hostA/main/agents/claude/projects/p && src=$(ls -t ~/.local/share/aprofile/profiles/claude/private/projects/-Users-roland-Projects-tools-agenttacho-agenttacho/*.jsonl | head -1) && sed 's#"cwd":"[^"]*"#"cwd":"/sandbox/agenttacho"#g' "$src" > ~/agent-sessions/harvest/hostA/main/agents/claude/projects/p/harvested.jsonl && grep -c '"cwd":"/sandbox/agenttacho"' ~/agent-sessions/harvest/hostA/main/agents/claude/projects/p/harvested.jsonl
```

**What you should see:** a number greater than 0 (the lines now carrying the foreign working directory).

**If you see something else:** `0` means the session file had no `cwd` fields in that spelling; `No such file` means the session folder path differs on this machine.

**Result:**

### Step 4 of 7: List the folder with a two-level wildcard (US2)

**Why this step:** one entry with `*` for the machine and `*` for the sandbox covers every harvested folder.

**Needs:** Steps 2 and 3.

**Do:**

1. Open Settings > Accounts and select the Claude subscription you use for this repository.
2. Under "Additional session directories", add `~/agent-sessions/harvest/*/*/agents/claude`.
3. Apply.

**What you should see:** the entry is accepted without a "Not applied" problem line, and usage refreshes.

**If you see something else:** a "Not applied" line names the reason (for example a typo that makes the entry relative).

**Result:**

### Step 5 of 7: Check the per-project breakdown (US1)

**Why this step:** the core promise: one row per repository, local and remote together.

**Needs:** Step 4.

**Do:**

1. Open the dropdown and the account's breakdown, switched to "per project".
2. Look for `agenttacho` and for any row named `sandbox` or with a `/sandbox` path.

**What you should see:** exactly one `agenttacho` row, larger than before by the copied session's tokens, and no separate row for `/sandbox/agenttacho`.

**If you see something else:** a separate `agenttacho` row means the match did not happen; check Step 6's log line for `own project`.

**Result:**

### Step 6 of 7: Check the log lines (US1, US3)

**Why this step:** the summary line shows the match decision and the wildcard line shows the origin label.

**Needs:** Step 5.

**Run:**

```
grep -E 'foreign working directories|harvest/\*/\*/agents/claude' ~/Library/Logs/agenttacho/usage.log | tail -4
```

**What you should see:** a line `foreign working directories: N, matched M, own project K` with M at least 1, and a wildcard line for `~/agent-sessions/harvest/*/*/agents/claude` that reports 1 folder matched and ends with `origins: hostA/main`.

**If you see something else:** no foreign line means no session was seen as foreign (check that `/sandbox` does not exist on this Mac); no `origins:` suffix means the folder had no records in the read window.

**Result:**

### Step 7 of 7: Clean up (US1)

**Why this step:** removes the duplicated session so the numbers return to normal.

**Do:**

1. In Settings > Accounts, remove the entry `~/agent-sessions/harvest/*/*/agents/claude` and apply.
2. Run `rm -r ~/agent-sessions/harvest/hostA` in a terminal.
3. Quit the branch build and start your normal AgentTacho again.

**What you should see:** after the next refresh the `agenttacho` row is back to its earlier size.

**If you see something else:** a larger row means the entry is still listed on another account.

**Result:**

## Not covered here

- A real harvest from an OpenShell sandbox: the harvest tool is not part of this feature and is designed in its own session.
- Codex and OpenCode harvested folders and ambiguous names: covered by the automated suites in Step 1, not by hand.

## Coverage

- US1 (sessions join the local project): Steps 1, 2, 3, 5, 6, 7.
- US2 (several machines through one entry): Steps 1, 3, 4; multiple machines and appearing folders only in the automated suites.
- US3 (origin labels): Steps 1, 6.

## Results
