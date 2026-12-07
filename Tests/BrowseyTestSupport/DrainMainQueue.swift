// What a test makes, in place of a fixed sleep, before it checks that nothing more happened
import Foundation

/// Lets everything already queued on the main queue run, `turns` times over, before going on: a hop back with an
/// answer, a follow-up a step asked for (a `Task` on the main actor, a `DispatchQueue.main.async`), and what those queue
/// in turn, `turns` deep. The main queue runs its work in the order it was queued, the main actor's tasks with the rest,
/// so each turn returns only once all that was queued before it has run.
///
/// A check that nothing more happened, made once a wait has seen the work it waits for done (a loader with nothing to
/// do, a read's count reached), makes this instead of sleeping a while: what the work had left to do on the main thread
/// is done by then, whatever the Mac is doing, in no fixed time. It doesn't wait for work on another thread, nor for a
/// timer that hasn't fired: the wait before it does that.
@MainActor
public func drainMainQueue(turns: Int = 5) async {
    for _ in 0..<turns {
        await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
            DispatchQueue.main.async { done.resume() }
        }
    }
}
