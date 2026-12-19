// The Viewer's read of a file, on a share that stops answering
import BrowseyFileSystem
import BrowseyFoundation
import Dispatch
import Foundation
import Testing
import os

@testable import BrowseyAppKit

// With the other tests that hold places of the Viewer's lane, one at a time: side by side they would hold them all.
extension ExplorerWindowlessTests {
    @Suite struct ViewerFileTests {
        // Files stepped onto on a share that stopped answering hold that share's few places of the Viewer's reads: a
        // file of another share, and one of this Mac's own disk, are still read at once.
        @Test func aShareThatStoppedHoldsOnlyItsOwnPlaces() async throws {
            let mounts = [
                Mount(path: "/", isLocal: true), Mount(path: "/Volumes/Gone", isLocal: false),
                Mount(path: "/Volumes/Other", isLocal: false),
            ]
            let gate = DispatchSemaphore(value: 0)
            let begun = OSAllocatedUnfairLock(initialState: 0)
            let reads = (1...4).map { index in
                Task.detached {
                    await ViewerFile.read("/Volumes/Gone/file \(index).txt", mounts: mounts) { path in
                        begun.withLock { $0 += 1 }
                        gate.wait()
                        return ViewerFile(path: path, content: .folder, modified: nil, size: 0)
                    }
                }
            }
            var answered = false
            func answer() {
                guard !answered else { return }
                answered = true
                for _ in 0..<4 { gate.signal() }
            }
            defer { answer() }
            let perDisk = BlockingWork.viewerLimitPerDisk
            #expect(perDisk < BlockingWork.viewerLimit)
            let deadline = ContinuousClock.now + .seconds(20)
            while begun.withLock({ $0 }) < perDisk, ContinuousClock.now < deadline {
                try await Task.sleep(for: .milliseconds(5))
            }
            #expect(begun.withLock { $0 } == perDisk, "the share's places held")

            func read(_ path: DiskPath) async -> DiskPath? {
                await ViewerFile.read(path, mounts: mounts) {
                    ViewerFile(path: $0, content: .folder, modified: nil, size: 0)
                }?
                .path
            }
            #expect(await read("/Volumes/Other/a.txt") == DiskPath("/Volumes/Other/a.txt"), "another share's")
            #expect(await read("/Users/someone/b.txt") == DiskPath("/Users/someone/b.txt"), "this Mac's own")
            #expect(begun.withLock { $0 } == perDisk, "no more of the share's begun")

            answer()
            for read in reads { #expect(await read.value != nil) }
            #expect(begun.withLock { $0 } == 4)
        }
    }
}
