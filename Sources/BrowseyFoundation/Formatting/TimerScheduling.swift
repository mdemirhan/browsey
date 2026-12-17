// Timers the clock and the visit tracker ask for, behind a seam so tests run them on a virtual clock.
import Foundation

/// A timer that has been scheduled; `cancel()` stops it if it has not fired.
public final class TimerToken: Sendable {
    private let onCancel: @Sendable () -> Void

    public init(onCancel: @escaping @Sendable () -> Void) {
        self.onCancel = onCancel
    }

    public func cancel() {
        onCancel()
    }
}

@MainActor
public protocol TimerScheduling {
    /// Runs `action` once, on the main actor, after `delay` seconds.
    func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> TimerToken
    /// Suspends for `delay` on this scheduler's clock, returning false if the surrounding `Task` is cancelled while
    /// waiting.
    func sleep(for delay: Duration) async -> Bool
    /// The time on this scheduler's clock, for what measures a rest against its timers.
    var now: ContinuousClock.Instant { get }
}

extension TimerScheduling {
    public var now: ContinuousClock.Instant { .now }

    /// Runs `action` once, on the main actor, after `delay`.
    public func schedule(after delay: Duration, _ action: @escaping @MainActor () -> Void) -> TimerToken {
        let parts = delay.components
        let seconds = Double(parts.seconds) + Double(parts.attoseconds) * 1e-18
        return schedule(after: max(0, seconds), action)
    }

    public func sleep(for delay: Duration) async -> Bool {
        if Task.isCancelled { return false }
        let gate = SleepGate()
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard gate.arm(continuation) else {
                    continuation.resume(returning: false)
                    return
                }
                let token = schedule(after: delay) {
                    gate.finish(true)
                }
                gate.setToken(token)
            }
        } onCancel: {
            gate.finish(false)
        }
    }
}

/// Bridges a `TimerToken` and `withTaskCancellationHandler` so cancellation from any thread cancels the timer and
/// resumes the continuation exactly once.
private final class SleepGate: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Bool, Never>?
    private var token: TimerToken?
    private var done = false

    func arm(_ continuation: CheckedContinuation<Bool, Never>) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done { return false }
        self.continuation = continuation
        return true
    }

    func setToken(_ token: TimerToken) {
        lock.lock()
        let cancelled = done
        if !cancelled { self.token = token }
        lock.unlock()
        if cancelled { token.cancel() }
    }

    func finish(_ completed: Bool) {
        lock.lock()
        if done {
            lock.unlock()
            return
        }
        done = true
        let cont = continuation
        continuation = nil
        let tok = token
        token = nil
        lock.unlock()
        if !completed { tok?.cancel() }
        cont?.resume(returning: completed)
    }
}

/// Timers on the main actor, from Swift concurrency's clock.
@MainActor
public struct TaskTimerScheduler: TimerScheduling {
    public init() {}

    public func schedule(after delay: TimeInterval, _ action: @escaping @MainActor () -> Void) -> TimerToken {
        let task = Task { @MainActor in
            try? await Task.sleep(for: .seconds(max(0, delay)))
            if !Task.isCancelled {
                action()
            }
        }
        return TimerToken { task.cancel() }
    }

    public func sleep(for delay: Duration) async -> Bool {
        do {
            try await Task.sleep(for: delay)
            return true
        } catch {
            return false
        }
    }
}

extension Duration {
    /// A delay given in seconds, to the nanosecond: the same `Duration` each time, where `Duration.seconds(_:)` of a
    /// `Double` can land a few attoseconds past it (0.15 s comes to 150 ms and 32 attoseconds), so a rest compared
    /// against a clock that moved on by exactly that much is over.
    public static func delay(_ seconds: TimeInterval) -> Duration {
        .nanoseconds(Int64((max(0, seconds) * 1e9).rounded()))
    }
}
