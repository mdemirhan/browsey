// An asynchronous read (AVFoundation's) awaited on the caller's own thread, one of BlockingWork's
import Foundation

/// An asynchronous read awaited on the caller's thread, one of `BlockingWork`'s, which a read that never ends would
/// otherwise hold for good. The read's task runs on a dispatch queue at the caller's priority rather than Swift's shared
/// pool, so it goes on even while every thread of that pool waits, and a read for what may wait doesn't run ahead of
/// what is wanted now.
public enum AwaitedRead {
    /// What `read` gives, awaited at most `patience` seconds; nil when `isCancelled` said so first or no answer came in
    /// time (a share that stopped answering, a file AVFoundation hangs on): the read's task is cancelled then, which
    /// `read` passes on (an asset's `cancelLoading`), and nothing is known.
    static func wait<T: Sendable>(
        patience: Double, isCancelled: @escaping @Sendable () -> Bool = { false },
        _ read: @escaping @Sendable () async -> T
    ) -> T? {
        // One no longer wanted, or with no time to answer, isn't begun.
        guard patience > 0, !isCancelled() else { return nil }
        let answer = Answer<T>()
        let done = DispatchSemaphore(value: 0)
        let qos = DispatchQoS.QoSClass(rawValue: qos_class_self()) ?? .userInitiated
        let task = Task(executorPreference: DispatchQueue.global(qos: qos)) {
            answer.set(await read())
            done.signal()
        }
        // Waited in steps, so a read no longer wanted lets go of its thread at once.
        let givesUp = DispatchTime.now() + patience
        while done.wait(timeout: min(.now() + 0.05, givesUp)) == .timedOut {
            if isCancelled() || DispatchTime.now() >= givesUp {
                task.cancel()
                return nil
            }
        }
        return answer.value
    }

    /// How long a movie's header is waited for: far longer than any header takes (half a millisecond on a disk of this
    /// Mac, a few hundred over a slow share), so only a read that will never end is let go.
    public static let moviePatience = 10.0

    /// The answer, handed from the read's task to the waiting thread.
    private final class Answer<T: Sendable>: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: T?
        var value: T? { lock.withLock { stored } }
        func set(_ value: T) { lock.withLock { stored = value } }
    }
}
