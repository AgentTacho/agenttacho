# ScanWorkers: Wait Only for Helpers That Started

Date: 2026-12-12
Status: approved in brainstorming
Issue: [#12](https://github.com/AgentTacho/agenttacho/issues/12)

## Intent

**What the user asked for:** remove the cause of the `make test` hang in issue #12, not only make it less likely.

**Why:** `ScanWorkers.forEach` queues `min(count, jobs) - 1` helper items on the utility global queue, runs jobs on the calling thread too, then calls `group.wait()`. The caller drains the cursor alone when no helper gets a thread, but `group.wait()` still waits for every queued item to start and leave the group. Swift Testing runs `ScanWorkersTests`, `LogIndexTests` and `LogIndexProfileTests` in parallel on the cooperative pool and they call `forEach` synchronously, so all pool threads block in `group.wait()` and no utility thread is given out. On the maintainer's Mac (M5, 10 cores, macOS 27.2.1, Swift 6.4.2) this happened in 2 of 2 runs. The app reaches `forEach` through `offload` on a dispatch thread; whether it can hit the same wait is unknown, and the fix covers it either way.

**Success criteria:**
- `forEach` returns once every job is done and every helper that started a job has left, whether or not the queued helper items ever get a thread.
- `make test` passes three runs in a row on the maintainer's Mac, and `make test-release` passes.
- A test reproduces the "helpers never start" case deterministically: helpers held back until `forEach` returns. A plain group wait would hang on it.

## Goals, non-goals, anti-goals

- **Goal:** `forEach` never waits for a helper item that has not started.
- **Non-goal:** the `make` and `swift-test` processes orphaned when a hung run under `script` is stopped by `timeout`. That comes from how the run was wrapped, not from the repository.
- **Non-goal:** changes to the worker bound, the QoS handling, the largest-first order or the per-job autorelease pools.
- **Anti-goal:** hiding the full-pool case. The suites keep running in parallel (no new `.serialized`), so `make test` keeps exercising callers on a blocked cooperative pool.

## Approaches

| Approach | Trade-off | Verdict |
|---|---|---|
| **Wait only for helpers that entered** (issue #12, first fix): a lock-protected slot hands out `body` and counts helpers that took it; the caller closes the slot and waits for the count to reach zero | Removes the cause; a small amount of new synchronization in `ScanWorkers` | **Chosen** |
| Test side only: `.serialized` on the three suites, or call `forEach` through `offload` in the tests | Only lowers the odds; leaves the app path unprotected and stops the suite from exercising the full-pool case | Rejected |
| Submit helpers to overcommit queues so they always get a thread | Relies on GCD behavior the code does not state; adds threads under load | Rejected |

## Design

**Constraint from `withoutActuallyEscaping`.** It traps if `body` is still referenced when the call returns. Today a queued item that never starts still holds `body` through the `run` closure it captured, which is harmless only because `group.wait()` keeps `forEach` from returning. With a shorter wait, the slot must be the only path from a helper item to `body`, and the caller must clear it before returning.

**Slot.** A small private class next to `JobCursor`, guarded by an `NSCondition`, holding `body` (optional) and the number of helpers inside:

- `enter() -> body?`: under the lock, returns nil if the slot is closed; otherwise increments the count and returns `body`.
- `leave()`: under the lock, decrements the count and signals.
- `closeAndWait()`: under the lock, clears `body`, then waits until the count is zero.

**Helper item.** Captures the slot and the cursor, not `body`. It calls `enter()`; on nil it returns at once without running a job. Otherwise it takes indices from the cursor until none is left, running each in its own autorelease pool after `beforeJob`, and drops its reference to `body` before calling `leave()` (for example by draining inside a nested scope or function, so the reference ends before `leave()` in debug builds too).

**Caller.** Unchanged up to its own share: queues the helpers with `.enforceQoS` at `qos`, lowers its QoS, runs jobs from the cursor with its own reference to `body`, restores its QoS. Then `closeAndWait()` replaces `group.wait()`. The `DispatchGroup` goes away.

**Test hook.** `ScanWorkers` gets an internal hook that submits a helper item, next to `beforeJob`; the default submits to `DispatchQueue.global(qos: qos)` exactly as today. A new `ScanWorkersTests` test passes a hook that collects the items without running them, checks that `forEach` returns with every job run once on the calling thread, then runs the collected items and checks that none of them runs a job and nothing traps.

**Docs.** The doc comment of `forEach` describes the new wait and cites issue #12 next to spec 039 FR-017 and FR-018. The `UncheckedSendableBox` comment no longer describes `forEach` if `forEach` stops using it.

## Addendum: wall-clock suites run alone

Decided after the fix was built. With the hang gone, `LogIndexTests` and `LogIndexProfileTests` run to the end beside the rest of the suite, and their load pushed two wall-clock tests past their limits in 3 of 3 full runs: `ClassifierStepTimingTests` (50 ms) and `MatchRuntimeTests` (1 s, once also 20 ms). Both pass alone and with those two suites skipped; the hang had hidden this. The user chose to keep the limits and isolate the suites, as a second commit on this branch:

- `make test` runs `swift test` twice: first in parallel with `--skip "$(TIMING_TESTS)"`, then `--skip-build --no-parallel --filter "$(TIMING_TESTS)"`, where `TIMING_TESTS = ClassifierStepTimingTests|MatchRuntimeTests` in the Makefile. `TEST_FLAGS` applies to both runs.
- A release-script test (`test_makefile.sh`) pins both invocations; `docs/development.md` says a new suite with a wall-clock limit joins the list.
- Not chosen: raising the limits (they are spec success criteria) and a separate issue and pull request first.

## Screenshots and website

No visible UI change: the change is internal to the scan workers and the test target.

## Left to the builder

- Names of the slot type, its methods and the test hook.
- Whether the slot stores `body` directly or wrapped, as long as clearing it releases the only reference held by helpers.
- The exact shape of the regression test, within the behavior above.
