// The viewer's read of a file, on a disk that stops answering
import BrowseyFoundation
import Dispatch
import Foundation
import Testing
import os

@testable import BrowseyAppKit

@MainActor
struct ViewerFileTests {
    // Reads held by a disk that stops answering (a network share gone) hold threads of their own, never Swift's shared
    // ones: more of them than there are cores, as stepping through such a folder starts, leave the app's other work
    // running. Each read goes on once the disk answers.
    @Test func readsHeldByTheDiskLeaveTheAppsOtherWorkRunning() async throws {
        let count = ProcessInfo.processInfo.activeProcessorCount + 4
        let disk = DispatchSemaphore(value: 0)
        let started = OSAllocatedUnfairLock(initialState: 0)
        let ended = OSAllocatedUnfairLock(initialState: 0)
        let reads = (0..<count).map { index in
            Task.detached {
                let file = await ViewerFile.read("/Volumes/Gone/file \(index).txt") { path in
                    started.withLock { $0 += 1 }
                    disk.wait()
                    return ViewerFile(path: path, content: .folder, modified: nil, size: 0)
                }
                ended.withLock { $0 += 1 }
                return file.path
            }
        }
        // The disk answers whatever is found, so no read is left held past the test.
        var answered = false
        func answer() {
            guard !answered else { return }
            answered = true
            for _ in 0..<count { disk.signal() }
        }
        defer { answer() }
        let deadline = Date().addingTimeInterval(5)
        while started.withLock({ $0 }) < count, Date() < deadline { try await Task.sleep(for: .milliseconds(10)) }
        #expect(
            started.withLock { $0 } == count && ended.withLock { $0 } == 0,
            "every read begun and held: reads on Swift's shared threads let only as many begin as there are cores")

        #expect(await Self.ranWithin(seconds: 2), "other work ran while \(count) reads were held")

        answer()
        var paths: [DiskPath] = []
        for read in reads { paths.append(await read.value) }
        #expect(paths == (0..<count).map { DiskPath("/Volumes/Gone/file \($0).txt") })
        #expect(ended.withLock { $0 } == count)
    }

    /// Whether a task started on Swift's shared threads runs within `seconds`, timed on a dispatch queue.
    private static func ranWithin(seconds: Double) async -> Bool {
        let answered = OSAllocatedUnfairLock(initialState: false)
        return await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            @Sendable func answer(_ ran: Bool) {
                let first = answered.withLock { answered -> Bool in
                    defer { answered = true }
                    return !answered
                }
                if first { done.resume(returning: ran) }
            }
            Task.detached { answer(true) }
            DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { answer(false) }
        }
    }
}
