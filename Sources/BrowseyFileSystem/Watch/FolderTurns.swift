import BrowseyFoundation
import Foundation
import os

/// Work on a folder that may wait on its disk, one piece at a time for each folder: each begins once the one asked for
/// before it on the same folder has ended. A folder on a share that stopped answering then holds one place of the
/// watches' lane (`BlockingWork.runForWatches`), however often its watch is started again (its tab left and come back
/// to, its window hidden and shown) or its time read; the work asked for meanwhile waits without a place or a thread.
/// Work on other folders goes on beside it.
final class FolderTurns: Sendable {
    private struct State {
        /// The last piece asked for on each folder, ending once it has; a folder whose last piece ended has none.
        /// Folders are told apart byte for byte, as the disk spells them: two whose names differ only in how an accent
        /// is stored are two folders.
        var last: [DiskPath: Task<Void, Never>] = [:]
        /// The pieces waiting for the one before them on their folder to end.
        var waiting = 0
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    /// How many pieces wait for their turn, for a test.
    var waitingCount: Int { state.withLock { $0.waiting } }

    /// `work`'s answer, once the work asked for before it on `folder` has ended. Cancelling the caller cancels `work`,
    /// which still waits for its turn: work that checks for it there (`runForWatchesUnlessCancelled`) answers at once
    /// and takes no place.
    func run<T: Sendable>(_ folder: DiskPath, _ work: @escaping @Sendable () async -> T) async -> T {
        // A caller cancelled already: its work is too from the start, as the task it runs in doesn't take that on.
        let cancelled = Task.isCancelled
        let (task, turn) = state.withLock { state -> (Task<T, Never>, Task<Void, Never>) in
            let before = state.last[folder]
            let task = Task<T, Never> {
                if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
                if let before {
                    self.state.withLock { $0.waiting += 1 }
                    await before.value
                    self.state.withLock { $0.waiting -= 1 }
                }
                return await work()
            }
            let turn = Task<Void, Never> { _ = await task.value }
            state.last[folder] = turn
            return (task, turn)
        }
        let answer = await withTaskCancellationHandler {
            await task.value
        } onCancel: {
            task.cancel()
        }
        state.withLock { state in
            if state.last[folder] == turn { state.last[folder] = nil }
        }
        return answer
    }
}
