// The review's question of whether the folder pasted into has a Trash: asked beside the analysis, and never in the
// way of a stop.
import Foundation
import Testing
import os

@testable import BrowseyFoundation
@testable import BrowseyOperations

@Suite struct ReviewTrashQuestionTests {
    // A network share can hold the question up: Cancel ends the review at once all the same.
    @MainActor @Test func aStopEndsAReviewWhoseTrashQuestionIsHeldUp() async throws {
        let gate = DispatchSemaphore(value: 0)
        let asked = OSAllocatedUnfairLock(initialState: false)
        let service = StubWriteService()
        let coordinator = WriteCoordinator(
            writeService: service, fileSystem: TestLocalFileSystem.stub(),
            options: WriteCoordinatorOptions(
                diskHasTrash: { _ in
                    asked.withLock { $0 = true }
                    gate.wait()
                    return true
                }))
        let window = TestWindow()
        let signal = StopSignal()
        let review = Task { try await Coordinators.analyze(coordinator, window, signal: signal) }
        // The question is asked, and the analysis itself is done.
        _ = try await Coordinators.waitFor { asked.withLock { $0 } && !service.calls.analyze.isEmpty ? true : nil }
        for _ in 0..<5 { await Task.yield() }
        signal.stop()
        // The answer comes a second later, as a share that answers late would give it; the stop doesn't wait for it.
        Thread.detachNewThread {
            Thread.sleep(forTimeInterval: 1)
            gate.signal()
        }
        let started = ContinuousClock.now
        let outcome = await review.result
        #expect(throws: StopError.self) { try outcome.get() }
        #expect(ContinuousClock.now - started < .milliseconds(900))
        await coordinator.shutDown(maxWaitMs: 0)
    }
}
