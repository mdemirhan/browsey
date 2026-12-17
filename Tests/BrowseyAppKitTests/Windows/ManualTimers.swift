// Virtual timers and monotonic clock for deterministic tests of delayed work and rest periods
import BrowseyFoundation
import BrowseyTestSupport
import Foundation

/// A `TimerScheduling` test double whose clock advances only when asked (`advance`), firing due timers in chronological
/// order and exposing a matching `ContinuousClock.Instant` (`now`). Cancelling a `TimerToken` is thread-safe so Swift
/// concurrency task cancellation handlers can cancel timers from any executor.
@MainActor
final class ManualTimers: TimerScheduling {
    private struct Job {
        let id: Int
        let at: TimeInterval
        let action: @MainActor () -> Void
    }

    private final class CancelledIDs: @unchecked Sendable {
        private let lock = NSLock()
        private var ids: Set<Int> = []

        func insert(_ id: Int) {
            lock.withLock { _ = ids.insert(id) }
        }

        func drain() -> Set<Int> {
            lock.withLock {
                let copy = ids
                ids.removeAll(keepingCapacity: true)
                return copy
            }
        }
    }

    private let origin: ContinuousClock.Instant
    private let cancelled = CancelledIDs()
    private var jobs: [Job] = []
    private var next = 0

    /// Seconds elapsed since this scheduler was created.
    private(set) var time: TimeInterval = 0

    /// A monotonic `ContinuousClock.Instant` advancing in lockstep with `time`.
    var now: ContinuousClock.Instant { origin.advanced(by: .seconds(time)) }

    /// How many uncancelled timers are waiting to fire.
    var pending: Int {
        pruneCancelled()
        return jobs.count
    }

    init(origin: ContinuousClock.Instant = .now) {
        self.origin = origin
    }

    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> TimerToken {
        next += 1
        let id = next
        jobs.append(Job(id: id, at: time + max(0, delay), action: action))
        let cancelled = cancelled
        return TimerToken {
            cancelled.insert(id)
        }
    }

    /// Advances the virtual clock by `seconds`, firing every due timer in order.
    func advance(_ seconds: TimeInterval) {
        let limit = time + max(0, seconds)
        while true {
            pruneCancelled()
            guard let job = jobs.filter({ $0.at <= limit }).min(by: { $0.at < $1.at }) else { break }
            jobs.removeAll { $0.id == job.id }
            time = job.at
            job.action()
        }
        time = limit
    }

    /// Advances the virtual clock by `duration`, firing every due timer in order.
    func advance(_ duration: Duration) {
        let parts = duration.components
        advance(Double(parts.seconds) + Double(parts.attoseconds) * 1e-18)
    }

    /// Advances by `seconds` and drains the main queue so resumed async tasks run to their next suspension point.
    func advanceAndDrain(_ seconds: TimeInterval) async {
        advance(seconds)
        await drainMainQueue()
    }

    /// Advances by `duration` and drains the main queue so resumed async tasks run to their next suspension point.
    func advanceAndDrain(_ duration: Duration) async {
        advance(duration)
        await drainMainQueue()
    }

    private func pruneCancelled() {
        let dropped = cancelled.drain()
        guard !dropped.isEmpty else { return }
        jobs.removeAll { dropped.contains($0.id) }
    }
}
