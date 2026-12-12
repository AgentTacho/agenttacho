# ScanWorkers Helper Wait Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `ScanWorkers.forEach` returns once every job is done and every helper that entered has left, without waiting for queued helper items that never get a thread (issue #12).

**Architecture:** A private lock-protected `HelperSlot` replaces the `DispatchGroup`: it hands `body` to helper items that start while it is open and counts them; the caller runs its share, then closes the slot (clearing `body`) and waits for the count to reach zero. An internal `submitHelper` hook lets tests hold helper items back.

**Tech Stack:** Swift 5.10 tools, Foundation (`NSCondition`), Dispatch, Swift Testing; built and tested only through the Makefile.

**Spec:** `docs/superpowers/specs/2026-12-12-scanworkers-helper-wait-design.md`

## Global Constraints

- Build and test only through the Makefile (`make test`, `make test-release`); never `swift build` or `swift test` directly.
- Unchanged behavior: the count clamp and `defaultCount`, `qos` default `.utility`, helpers submitted with `.enforceQoS` at `qos`, `min(count, jobs) - 1` helpers, largest weight first with ties in index order, one autorelease pool per job, `beforeJob` before each job, the calling thread lowered to `qos` while it runs jobs and restored before it waits.
- No `.serialized` added to `ScanWorkersTests`, `LogIndexTests` or `LogIndexProfileTests`.
- Doc comments cite issue #12 next to spec 039 FR-017 and FR-018.
- No em dash or en dash anywhere. Conventional Commits with the trailer `Assisted-By: 🤖 Claude Code`; no `Co-Authored-By`.

## Review Focus

1. A helper whose reference to `body` lives past its `leave()` call: `withoutActuallyEscaping` traps at return, but only under a race. The `body` returned by `enter()` must be bound in a scope that ends before `leave()` runs (an `if let` block with `leave()` after it). Pinned by `manyShortRunsReturnCleanly`.
2. A lost wakeup: a helper's `leave()` signals before the caller waits. `closeAndWait()` must loop on the count under the condition's lock. Pinned by `manyShortRunsReturnCleanly` (a lost wakeup hangs it).
3. A helper item that starts after the return calls `beforeJob` or `body`. Pinned by `helpersThatNeverStartDoNotBlockTheReturn`.
4. The caller returns while an entered helper is still mid-job. Pinned by `waitsForAHelperStillRunningAJob`.
5. A caller of higher priority is not restored, or the helpers lose `.enforceQoS`. Pinned by the existing `jobsRunAtUtilityPriorityFromAUserInitiatedTask`.

---

### Task 1: Wait only for helpers that entered

**Files:**
- Modify: `Sources/UsageCore/Logs/ScanWorkers.swift` (stored hooks and `init` at lines 18-37, `forEach` and its doc comment at lines 55-97, `UncheckedSendableBox` doc comment at lines 118-126; `HelperSlot` added after `JobCursor`)
- Test: `Tests/UsageCoreTests/ScanWorkersTests.swift`

**Interfaces:**
- Produces, on `ScanWorkers`:
  - stored `let submitHelper: (@Sendable (@escaping @Sendable () -> Void) -> Void)?` (internal, next to `beforeJob`; doc comment "Test hook: submits one helper item; nil submits it to the global queue at `qos`")
  - `public init(count: Int = ScanWorkers.defaultCount, qos: DispatchQoS.QoSClass = .utility, beforeJob: (@Sendable (Int) -> Void)? = nil, submitHelper: (@Sendable (@escaping @Sendable () -> Void) -> Void)? = nil)`
- Produces, private in `ScanWorkers.swift`:
  - `private final class HelperSlot: @unchecked Sendable` guarded by one `NSCondition`, holding `body: ((Int) -> Void)?` and the number of helpers inside
  - `init(_ body: @escaping (Int) -> Void)`
  - `func enter() -> ((Int) -> Void)?`: nil once closed; otherwise counts the helper in and returns `body`
  - `func leave()`: counts the helper out and signals
  - `func closeAndWait()`: clears `body`, then waits while the count is above zero

- [ ] **Step 1: Write the failing tests** in `ScanWorkersTests`, after `jobsRunInParallelUpToTheCount`

```swift
/// Issue #12: helper items that get no thread do not keep `forEach`
/// from returning; the calling thread runs every job, and an item that
/// starts after the return runs none.
@Test func helpersThatNeverStartDoNotBlockTheReturn() {
    let held = LockedLog<@Sendable () -> Void>()
    let starts = LockedLog<Int>()
    let log = LockedLog<Int>()
    let workers = ScanWorkers(count: 3, beforeJob: { starts.append($0) }, submitHelper: { held.append($0) })
    workers.forEach(jobs: 10, weight: { _ in 1 }) { log.append($0) }
    #expect(log.values.sorted() == Array(0..<10))
    #expect(held.values.count == 2)
    for item in held.values { item() }
    #expect(log.values.count == 10)
    #expect(starts.values.count == 10)
}

/// A helper that took a job is waited for: the caller's job holds until
/// the helper's job has started, the helper's job outlasts it, and
/// `forEach` returns with both done (issue #12).
@Test func waitsForAHelperStillRunningAJob() {
    let caller = pthread_mach_thread_np(pthread_self())
    let helperStarted = DispatchSemaphore(value: 0)
    let log = LockedLog<Int>()
    let workers = ScanWorkers(count: 2, beforeJob: { _ in
        if pthread_mach_thread_np(pthread_self()) == caller {
            _ = helperStarted.wait(timeout: .now() + 10)
        } else {
            helperStarted.signal()
        }
    }, submitHelper: { Thread.detachNewThread($0) })
    workers.forEach(jobs: 2, weight: { _ in 1 }) { index in
        if pthread_mach_thread_np(pthread_self()) != caller { usleep(100_000) }
        log.append(index)
    }
    #expect(log.values.sorted() == [0, 1])
}

/// Many short runs on the global queue, where helpers start before,
/// during and after the caller's share: every run returns with all its
/// jobs done, without a trap or a hang (issue #12).
@Test func manyShortRunsReturnCleanly() {
    let workers = ScanWorkers(count: 4)
    for _ in 0..<500 {
        let log = LockedLog<Int>()
        workers.forEach(jobs: 4, weight: { _ in 1 }) { log.append($0) }
        #expect(log.values.count == 4)
    }
}
```

- [ ] **Step 2: Run the suite to verify it fails**

Run: `make test TEST_FLAGS='-Xswiftc -plugin-path -Xswiftc "$(TOOLCHAIN_PLUGINS)" --filter ScanWorkersTests'`
Expected: build error, extra argument `submitHelper` in call.

- [ ] **Step 3: Add `submitHelper`, `HelperSlot` and the new wait in `forEach`**

Inside `withoutActuallyEscaping`, `body` goes into a `HelperSlot` and the `UncheckedSendableBox` and `DispatchGroup` go away. The helper item captures the slot, the cursor and `beforeJob`, never `body`:

```swift
let helper: @Sendable () -> Void = {
    var entered = false
    if let body = slot.enter() {
        entered = true
        while let index = cursor.next() {
            beforeJob?(index)
            autoreleasepool { body(index) }
        }
    }
    if entered { slot.leave() }
}
```

Submit it `min(count, jobs) - 1` times through `submitHelper`, or, when nil, `DispatchQueue.global(qos: qos).async(qos: DispatchQoS(qosClass: qos, relativePriority: 0), flags: .enforceQoS, execute: helper)`. The caller lowers its QoS, drains the cursor with its own `body` the same way, restores its QoS, then calls `slot.closeAndWait()` in place of `group.wait()`.

- [ ] **Step 4: Update the doc comments**

`forEach`: replace "The calling thread runs jobs too, so the jobs finish even when no helper thread is given out, as for a caller on a blocked cooperative pool" and "Returns when every job is done" with: the calling thread runs jobs too, and `forEach` waits only for helpers that took the body before the caller closed the slot, so it returns even when no helper item gets a thread, as for callers that fill the cooperative pool (issue #12). Replace the comment "The helpers finish before `forEach` returns (the group wait)" with one saying the slot is the helpers' only path to `body` and the caller clears it before returning, so `body` does not outlive the call. `UncheckedSendableBox`: drop the "Concurrent calls" contract, so only the exclusive hand-off remains.

- [ ] **Step 5: Run the suite to verify it passes**

Run: `make test TEST_FLAGS='-Xswiftc -plugin-path -Xswiftc "$(TOOLCHAIN_PLUGINS)" --filter ScanWorkersTests'`
Expected: all `ScanWorkersTests` pass, including the three new tests.

- [ ] **Step 6: Run the full suite three times in a row**

Run, one after the other: `timeout 1800 make test`
Expected: each run exits 0 and ends with "Test run with N tests ... passed". If a run exits 124, it hung: kill the leftover `swift-test` and `swiftpm-testing-helper` processes, `sample` the helper first, and treat it as a failure of this task.

- [ ] **Step 7: Run the release script tests**

Run: `make test-release`
Expected: exit 0.

- [ ] **Step 8: Commit**

```bash
git add Sources/UsageCore/Logs/ScanWorkers.swift Tests/UsageCoreTests/ScanWorkersTests.swift
git commit -m "fix(scan): wait only for scan helpers that started

forEach waited in group.wait() for every queued helper item, even when
the caller had run every job itself. When the tests filled the
cooperative pool with callers blocked there, no utility thread was
given out and make test hung (issue #12). A slot now hands the body to
helpers that start while the caller still runs jobs and counts them;
the caller closes it and waits only for those. A test hook holds helper
items back to reproduce the case.

Fixes #12

Assisted-By: 🤖 Claude Code"
```
