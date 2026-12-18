// Work on a folder, one piece at a time for each folder: a folder on a share that stopped answering holds one place
// of the watches' lane, however often its watch is started again or its time read
import BrowseyFoundation
import Foundation
import Testing
import os

@testable import BrowseyFileSystem

struct FolderTurnsTests {
    /// Waits until `condition`, 20 s at most: false when it never came.
    private func reached(_ condition: @Sendable () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(20)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    // A tab on a share that stopped answering, left and come back to twenty times: its watch is started again each
    // time and dropped as it is left. The first start hangs in the lane; the others wait their turn without a place,
    // the folders of other tabs go on being watched beside it, and once the share answers only the start still wanted
    // runs.
    @Test func aFolderWhoseStartHangsHoldsOnePlaceHoweverOftenItIsStartedAgain() async {
        let turns = FolderTurns()
        let began = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        let first = Task {
            await turns.run("/Volumes/share/Photos") {
                await BlockingWork.runForWatchesUnlessCancelled { () -> Int in
                    began.withLock { $0 += 1 }
                    release.wait()
                    return 1
                }
            }
        }
        let firstBegan = await reached { began.withLock { $0 } == 1 }
        #expect(firstBegan)

        var again: [Task<Int?, Never>] = []
        for _ in 0..<20 {
            again.append(
                Task {
                    await turns.run("/Volumes/share/Photos") {
                        await BlockingWork.runForWatchesUnlessCancelled { () -> Int in
                            began.withLock { $0 += 1 }
                            return 2
                        }
                    }
                })
        }
        // Each left again but the last.
        for task in again.dropLast() { task.cancel() }

        // Another folder is watched beside it, at once.
        #expect(await turns.run("/Users/demo/Downloads") { await BlockingWork.runForWatches { 3 } } == 3)
        // Time for a start asked for again to begin out of its turn, were it let: nothing tells when all of them wait.
        try? await Task.sleep(for: .milliseconds(200))
        #expect(began.withLock { $0 } == 1)

        release.signal()
        #expect(await first.value == 1)
        for task in again.dropLast() { #expect(await task.value == nil) }
        #expect(await again.last?.value == 2)
        #expect(began.withLock { $0 } == 2)
    }

    // Work on one folder never runs two at once, however much is asked for together; each piece runs.
    @Test func workOnOneFolderRunsOneAtATime() async {
        let turns = FolderTurns()
        let ran = OSAllocatedUnfairLock(initialState: 0)
        let running = OSAllocatedUnfairLock(initialState: 0)
        let overlapped = OSAllocatedUnfairLock(initialState: false)
        await withTaskGroup(of: Void.self) { group in
            for _ in 0..<10 {
                group.addTask {
                    await turns.run("/a") {
                        let now = running.withLock {
                            $0 += 1
                            return $0
                        }
                        if now > 1 { overlapped.withLock { $0 = true } }
                        try? await Task.sleep(for: .milliseconds(2))
                        running.withLock { $0 -= 1 }
                        ran.withLock { $0 += 1 }
                    }
                }
            }
        }
        #expect(!overlapped.withLock { $0 })
        #expect(ran.withLock { $0 } == 10)
    }

    // Two folders whose names differ only in how an accent is stored are two folders: work on one that hangs doesn't
    // hold up work on the other. And a caller cancelled before it asks has its work cancelled from the start.
    @Test func foldersAreToldApartByteForByteAndACancelledCallersWorkIsCancelled() async {
        let turns = FolderTurns()
        let composed = "/Volumes/share/caf\u{E9}"
        let decomposed = "/Volumes/share/cafe\u{301}"
        #expect(composed == decomposed)
        let began = OSAllocatedUnfairLock(initialState: false)
        let release = DispatchSemaphore(value: 0)
        let hung = Task {
            await turns.run(DiskPath(composed)) {
                await BlockingWork.runForWatchesUnlessCancelled { () -> Int in
                    began.withLock { $0 = true }
                    release.wait()
                    return 1
                }
            }
        }
        let hungBegan = await reached { began.withLock { $0 } }
        #expect(hungBegan)
        let otherRan = OSAllocatedUnfairLock(initialState: false)
        let other = Task {
            _ = await turns.run(DiskPath(decomposed)) { await BlockingWork.runForWatches { 2 } }
            otherRan.withLock { $0 = true }
        }
        let ranBeside = await reached { otherRan.withLock { $0 } }
        #expect(ranBeside)
        release.signal()
        #expect(await hung.value == 1)
        await other.value

        let cancelled = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await turns.run("/a") { Task.isCancelled }
        }
        #expect(await cancelled.value)
    }
}
