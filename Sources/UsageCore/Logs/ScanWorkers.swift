import Foundation

/// A bounded number of threads at a priority below user interaction that
/// read and parse session files, off the sources' actors and off the
/// cooperative pool (spec 039 FR-017, FR-018, research R7).
///
/// `offload` runs the work on a global dispatch queue at the caller's
/// priority and suspends the caller, so neither its actor nor a thread of
/// the cooperative pool is held while files are parsed. `forEach` runs jobs
/// on at most `count` helper threads at `qos`, the largest first. The same
/// bound and priority serve every refresh, the first scan and the
/// incremental ones alike (FR-017).
public struct ScanWorkers: Sendable {
    /// Threads that run jobs at once; never more than the machine's cores.
    public let count: Int
    /// The priority of the jobs: utility, below user interaction.
    public let qos: DispatchQoS.QoSClass
    /// Test hook, called on the worker before each job.
    let beforeJob: (@Sendable (Int) -> Void)?
    /// Test hook: submits one helper item; nil submits it to the global
    /// queue at `qos` (issue #12).
    let submitHelper: (@Sendable (@escaping @Sendable () -> Void) -> Void)?

    /// Half the active cores, at least one and at most four. The
    /// worker-count step measured 2, 3 and 4 workers (BENCHMARK.md, step D):
    /// none met SC-001's 3 s within SC-002's 200%, and 4 came closest to
    /// both (3.78 s at 171%), so it is the default (research R7, T040).
    public static var defaultCount: Int {
        max(1, min(4, ProcessInfo.processInfo.activeProcessorCount / 2))
    }

    public static let `default` = ScanWorkers()

    /// `count` is clamped to `1...activeProcessorCount` (FR-017).
    public init(count: Int = ScanWorkers.defaultCount, qos: DispatchQoS.QoSClass = .utility,
                beforeJob: (@Sendable (Int) -> Void)? = nil,
                submitHelper: (@Sendable (@escaping @Sendable () -> Void) -> Void)? = nil) {
        self.count = min(max(1, count), max(1, ProcessInfo.processInfo.activeProcessorCount))
        self.qos = qos
        self.beforeJob = beforeJob
        self.submitHelper = submitHelper
    }

    /// Runs `work` on the global queue of the calling task's priority and
    /// resumes the caller with its result. What `work` does itself, such as
    /// the index's merge and attribution with its wall-clock time limit for
    /// conditions (spec 038 FR-007), keeps the refresh's priority; the
    /// parse jobs it hands to `forEach` run at `qos`. `work` may block its
    /// dispatch thread, never the caller's.
    public func offload<T>(_ work: @escaping () -> T) async -> T {
        let job = UncheckedSendableBox(work)
        let callerQoS = DispatchQoS.QoSClass(rawValue: qos_class_t(rawValue: UInt32(Task.currentPriority.rawValue))) ?? .default
        return await withCheckedContinuation { (continuation: CheckedContinuation<UncheckedSendableBox<T>, Never>) in
            DispatchQueue.global(qos: callerQoS).async {
                continuation.resume(returning: UncheckedSendableBox(job.value()))
            }
        }.value
    }

    /// Runs `body` for every index in `0..<jobs`, largest `weight` first
    /// (ties in index order), on at most `count` threads at `qos`: `min(count,
    /// jobs) - 1` helper threads, where `.enforceQoS` keeps them at `qos`
    /// when a caller of higher priority submits them, plus the calling
    /// thread, lowered to `qos` while it runs jobs and set back to its own
    /// priority before it returns. So a user-initiated refresh does not lift
    /// the parsing, and the caller's own work after `forEach` keeps its
    /// priority. Each thread takes the next index from a lock-protected
    /// cursor until none is left. The calling thread runs jobs too, and
    /// `forEach` waits only for helpers that took the body before the
    /// caller closed the slot, so it returns even when no helper item gets
    /// a thread, as for callers that fill the cooperative pool (issue #12).
    /// Returns when every job is done and every helper that entered has
    /// left, at once for zero jobs. Each job runs in its own autorelease
    /// pool: a dispatch thread drains its pool only when its work item ends,
    /// so the file buffers Foundation autoreleases would otherwise pile up
    /// over a whole scan (spec 039 SC-003).
    public func forEach(jobs: Int, weight: (Int) -> Int, body: (Int) -> Void) {
        guard jobs > 0 else { return }
        let weights = (0..<jobs).map(weight)
        let order = (0..<jobs).sorted { weights[$0] != weights[$1] ? weights[$0] > weights[$1] : $0 < $1 }
        let cursor = JobCursor(order)
        let beforeJob = beforeJob
        withoutActuallyEscaping(body) { body in
            // The slot is the helpers' only path to `body`, and the caller
            // clears it before returning, so `body` does not outlive this
            // call, not even in a helper item that has not started yet.
            let slot = HelperSlot(body)
            let helper: @Sendable () -> Void = {
                var entered = false
                // `body` ends with this block, before `leave()` lets the
                // caller return.
                if let body = slot.enter() {
                    entered = true
                    Self.drain(cursor, beforeJob: beforeJob, body: body)
                }
                if entered { slot.leave() }
            }
            for _ in 0..<(min(count, jobs) - 1) {
                if let submitHelper {
                    submitHelper(helper)
                } else {
                    DispatchQueue.global(qos: qos).async(qos: DispatchQoS(qosClass: qos, relativePriority: 0),
                                                         flags: .enforceQoS, execute: helper)
                }
            }
            let own = qos_class_self()
            let lowered = own.rawValue > qos.rawValue.rawValue && pthread_set_qos_class_self_np(qos.rawValue, 0) == 0
            Self.drain(cursor, beforeJob: beforeJob, body: body)
            if lowered { pthread_set_qos_class_self_np(own, 0) }
            slot.closeAndWait()
        }
    }

    /// Runs jobs from `cursor` until none is left, each in its own
    /// autorelease pool after `beforeJob`.
    private static func drain(_ cursor: JobCursor, beforeJob: (@Sendable (Int) -> Void)?, body: (Int) -> Void) {
        while let index = cursor.next() {
            beforeJob?(index)
            autoreleasepool { body(index) }
        }
    }
}

/// Hands out job indices in order, one at a time, to any thread.
private final class JobCursor: @unchecked Sendable {
    private let lock = NSLock()
    private let order: [Int]
    private var position = 0

    init(_ order: [Int]) {
        self.order = order
    }

    func next() -> Int? {
        lock.lock(); defer { lock.unlock() }
        guard position < order.count else { return nil }
        defer { position += 1 }
        return order[position]
    }
}

/// Hands `forEach`'s body to the helper items that start while the caller
/// still runs jobs, and counts them, so the caller waits only for helpers
/// that entered, never for items that got no thread (issue #12). The
/// compiler checks nothing: the body runs on several threads at once, each
/// with its own index, so it must be safe for that.
private final class HelperSlot: @unchecked Sendable {
    private let condition = NSCondition()
    private var body: ((Int) -> Void)?
    private var inside = 0

    init(_ body: @escaping (Int) -> Void) {
        self.body = body
    }

    /// The body, counting the helper in; nil once the caller closed the
    /// slot, and then the helper must run no job.
    func enter() -> ((Int) -> Void)? {
        condition.lock(); defer { condition.unlock() }
        guard let body else { return nil }
        inside += 1
        return body
    }

    /// Counts out a helper that entered; it holds no reference to the
    /// body any more.
    func leave() {
        condition.lock(); defer { condition.unlock() }
        inside -= 1
        condition.broadcast()
    }

    /// Lets no further helper in, then waits for those inside to leave.
    func closeAndWait() {
        condition.lock(); defer { condition.unlock() }
        body = nil
        while inside > 0 { condition.wait() }
    }
}

/// Carries a value that is not `Sendable` to a dispatch thread; the compiler
/// checks nothing, the user guarantees an exclusive hand-off: the owner does
/// not touch the value until the offloaded work has returned. `offload`
/// carries its work and result so, and `SessionLogSource` its `LogIndex`:
/// its `scanning` flag makes every other `collect` wait and defers
/// `resetForEarlierWindow()`, so nothing else reaches the index while the
/// update runs (spec 039 research R7).
final class UncheckedSendableBox<Value>: @unchecked Sendable {
    let value: Value

    init(_ value: Value) {
        self.value = value
    }
}
