// The one test clock: timers that fire only when a test moves time on
import BrowseyFoundation
import Foundation

/// A `TimerScheduling` whose time moves only when a test says so (`advance`), firing the timers that fall due on the
/// way in the order they are due, and those due at once in the order they were set.
///
/// It reads its time three ways, all moving together: `time` (seconds since it was made), `now` (a
/// `ContinuousClock.Instant`, for what measures rests) and `date` (a `Date`, for what reads the wall clock).
///
/// A `TimerToken` can be cancelled from any thread, as a task's cancellation handler does, so the cancelled ids have
/// their own lock.
@MainActor
public final class TestTimers: TimerScheduling {
    private struct Job {
        let id: Int
        let at: TimeInterval
        let delay: TimeInterval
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
    private let startDate: Date
    private let cancelled = CancelledIDs()
    private var jobs: [Job] = []
    private var next = 0

    /// Seconds since this clock was made.
    public private(set) var time: TimeInterval = 0

    /// `time` as a `ContinuousClock.Instant`.
    public var now: ContinuousClock.Instant { origin.advanced(by: .seconds(time)) }

    /// `time` as a `Date`, counted from `date` given at `init`.
    public var date: Date { startDate.addingTimeInterval(time) }

    /// How many timers are waiting.
    public var pending: Int {
        pruneCancelled()
        return jobs.count
    }

    /// The delays the waiting timers were set with, in seconds, shortest first.
    public var pendingDelays: [TimeInterval] {
        pruneCancelled()
        return jobs.map(\.delay).sorted()
    }

    public init(origin: ContinuousClock.Instant = .now, date: Date = Date(timeIntervalSince1970: 0)) {
        self.origin = origin
        self.startDate = date
    }

    public func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> TimerToken {
        next += 1
        let id = next
        jobs.append(Job(id: id, at: time + max(0, delay), delay: delay, action: action))
        let cancelled = cancelled
        return TimerToken {
            cancelled.insert(id)
        }
    }

    /// Moves time on by `seconds`, firing every timer that falls due on the way.
    public func advance(_ seconds: TimeInterval) {
        let limit = time + max(0, seconds)
        while true {
            pruneCancelled()
            // The earliest due; of those due at once, the first set.
            guard let job = jobs.filter({ $0.at <= limit }).min(by: { ($0.at, $0.id) < ($1.at, $1.id) }) else { break }
            jobs.removeAll { $0.id == job.id }
            time = job.at
            job.action()
        }
        time = limit
    }

    /// Moves time on by `duration`, firing every timer that falls due on the way.
    public func advance(_ duration: Duration) {
        advance(Self.seconds(duration))
    }

    /// Lets the main queue run, so a `Task { await timers.sleep(…) }` just started sets its timer, moves time on by
    /// `seconds`, and lets it run again, so what woke goes on to where it next waits.
    public func advanceAndDrain(_ seconds: TimeInterval) async {
        await drainMainQueue()
        advance(seconds)
        await drainMainQueue()
    }

    /// `advanceAndDrain` by a `Duration`.
    public func advanceAndDrain(_ duration: Duration) async {
        await advanceAndDrain(Self.seconds(duration))
    }

    private static func seconds(_ duration: Duration) -> TimeInterval {
        let parts = duration.components
        return Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
    }

    private func pruneCancelled() {
        let dropped = cancelled.drain()
        guard !dropped.isEmpty else { return }
        jobs.removeAll { dropped.contains($0.id) }
    }
}
