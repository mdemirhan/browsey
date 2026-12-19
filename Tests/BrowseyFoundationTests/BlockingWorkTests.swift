// Work that blocks runs out of Swift's shared pool: more of it than the pool has threads, all blocked at once, leave
// the pool free for every other task; and only so much of it runs at once, so that it can't take every thread macOS
// gives the app's dispatch queues either
import Foundation
import Testing
import os

@testable import BrowseyFoundation

// Serialized: two of these tests fill the app's own lane of what may wait, each counting its own work in it, and side by
// side they would share it out and neither would see it full.
@Suite(.serialized)
struct BlockingWorkTests {
    /// Waits until `condition`, 20 s at most: false when it never came.
    private func reached(_ condition: @Sendable () -> Bool) async -> Bool {
        let deadline = ContinuousClock.now + .seconds(20)
        while !condition() {
            guard ContinuousClock.now < deadline else { return false }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return true
    }

    /// How many wait their turn in the app's lane of what may wait, as `BlockingWork.counts` tells it.
    private static func waitingToRunLater() -> Int? {
        guard let match = BlockingWork.counts.firstMatch(of: #/later \d+ running, (\d+) waiting/#) else { return nil }
        return Int(match.1)
    }

    /// How many wait their turn in the Viewer's lane, as `BlockingWork.counts` tells it.
    private static func waitingForTheViewer() -> Int? {
        guard let match = BlockingWork.counts.firstMatch(of: #/viewer \d+ running, (\d+) waiting/#) else { return nil }
        return Int(match.1)
    }

    @Test func blockedWorkLeavesSwiftsThreadsFree() async {
        // More than the pool's threads, one for each core.
        let count = ProcessInfo.processInfo.activeProcessorCount + 4
        let started = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        let blocked = Task {
            await withTaskGroup(of: Int.self) { group in
                for index in 0..<count {
                    group.addTask {
                        await BlockingWork.run {
                            started.withLock { $0 += 1 }
                            release.wait()
                            return index
                        }
                    }
                }
                return await group.reduce(0, +)
            }
        }
        let all = await reached { started.withLock { $0 } == count }
        #expect(all)
        // Every one is blocked, as on a disk that stopped answering, and a task of the pool still runs.
        #expect(await Task.detached { 42 }.value == 42)
        for _ in 0..<count { release.signal() }
        #expect(await blocked.value == (0..<count).reduce(0, +))
    }

    // A folder of thousands on a disk that stopped answering asks for the details of its rows over and over, each
    // read never coming back. Only so many hold a thread; the rest wait without one, so that the threads macOS gives
    // the app's dispatch queues (some 64 to 80, for every priority together) are still there for an eject, a file
    // operation or a read asked for now, which is not behind them.
    @Test func workThatMayWaitNeverTakesTheThreadsTheRestOfTheAppNeeds() async {
        let count = 300
        let limit = BlockingWork.limit(for: .utility)
        #expect(limit < 64)
        let started = OSAllocatedUnfairLock(initialState: 0)
        let ended = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        for _ in 0..<count {
            Task {
                await BlockingWork.run(qos: .utility) {
                    started.withLock { $0 += 1 }
                    release.wait()
                    ended.withLock { $0 += 1 }
                }
            }
        }
        let full = await reached { started.withLock { $0 } == limit }
        #expect(full)
        // Every one has asked: the rest wait their turn in the lane.
        let asked = await reached { Self.waitingToRunLater() == count - limit }
        #expect(asked, "\(BlockingWork.counts)")
        // No more than the limit run, however many were asked for.
        #expect(started.withLock { $0 } == limit)

        // What the app puts on a dispatch queue itself still starts: an eject, a file operation.
        let onAQueue = OSAllocatedUnfairLock(initialState: false)
        DispatchQueue.global(qos: .userInitiated).async { onAQueue.withLock { $0 = true } }
        let ran = await reached { onAQueue.withLock { $0 } }
        #expect(ran)
        // And so does a read asked for now.
        #expect(await BlockingWork.run { 7 } == 7)

        // Let go, every one of them runs, in turn.
        for _ in 0..<count { release.signal() }
        let all = await reached { ended.withLock { $0 } == count }
        #expect(all)
    }

    // A share that stopped answering holds every place of the lane of what may wait (the rows' details and tags). The
    // folder watches' work still runs beside it, in a lane of its own: a watch's start, and its folder's time read when
    // its window comes back, for a folder on another disk.
    @Test func theFolderWatchesWorkRunsWhileWhatMayWaitIsHeld() async {
        let limit = BlockingWork.limit(for: .utility)
        let started = OSAllocatedUnfairLock(initialState: 0)
        let ended = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        for _ in 0..<limit {
            Task {
                await BlockingWork.run(qos: .utility) {
                    started.withLock { $0 += 1 }
                    release.wait()
                    ended.withLock { $0 += 1 }
                }
            }
        }
        let full = await reached { started.withLock { $0 } == limit }
        #expect(full)
        #expect(await BlockingWork.runForWatches { 7 } == 7)
        #expect(await BlockingWork.runForWatchesUnlessCancelled { 8 } == 8)
        for _ in 0..<limit { release.signal() }
        let all = await reached { ended.withLock { $0 } == limit }
        #expect(all)
    }

    // Stepping through a folder on a share that stopped answering asks for a read at each file, more of them than
    // there are cores. Only the Viewer's few places hold a thread, the rest wait without one, and a read stepped past
    // while it waits is never begun: Swift's shared threads, and a read asked for now (a listing, a save), still run.
    @Test func theViewersReadsHoldOnlyItsFewPlaces() async throws {
        let count = ProcessInfo.processInfo.activeProcessorCount + 4
        let limit = BlockingWork.viewerLimit
        #expect(limit < count)
        let started = OSAllocatedUnfairLock(initialState: Set<Int>())
        let release = DispatchSemaphore(value: 0)
        let reads = (0..<count).map { index in
            Task {
                await BlockingWork.runForViewerUnlessCancelled { () -> Int in
                    started.withLock { _ = $0.insert(index) }
                    release.wait()
                    return index
                }
            }
        }
        var released = false
        func releaseAll() {
            guard !released else { return }
            released = true
            for _ in 0..<count { release.signal() }
        }
        defer { releaseAll() }
        let full = await reached { started.withLock { $0.count } == limit }
        #expect(full)
        let asked = await reached { Self.waitingForTheViewer() == count - limit }
        #expect(asked, "\(BlockingWork.counts)")
        #expect(await Task.detached { 42 }.value == 42, "Swift's shared threads are free")
        #expect(await BlockingWork.run { 7 } == 7, "a read asked for now runs")
        #expect(started.withLock { $0.count } == limit, "\(BlockingWork.counts)")

        // One stepped past while it waits: nil at once, and never begun.
        let waiting = try #require((0..<count).first { index in !started.withLock { $0.contains(index) } })
        reads[waiting].cancel()
        #expect(await reads[waiting].value == nil)
        releaseAll()
        for (index, read) in reads.enumerated() where index != waiting {
            #expect(await read.value == index)
        }
        #expect(started.withLock { $0.count } == count - 1 && !started.withLock { $0.contains(waiting) })
    }

    /// Work given `key` in `lane`, held until `gate` is signalled, noting its name in `begun` as it begins.
    private func held(
        _ name: String, on key: DiskPath?, in lane: BlockingWork.Lane, gate: DispatchSemaphore,
        begun: OSAllocatedUnfairLock<[String]>
    ) -> Task<String?, Never> {
        Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .userInitiated, key: key) { () -> String in
                begun.withLock { $0.append(name) }
                gate.wait()
                return name
            }
        }
    }

    // A share that stopped answering holds two places of the Viewer's lane at most, however many of its files are
    // stepped onto: a read of this Mac's own disk still runs at once, a second share that stopped holds two of its
    // own, and a read waiting for a share whose places are held is passed over for the next one, keeping its place
    // in line until one of them is given back. One called off while it waits is never begun.
    @Test func aShareHoldsOnlyItsOwnFewPlacesOfALane() async throws {
        let lane = BlockingWork.Lane(limit: 6, perKey: 2)
        let (shareA, shareB, shareC) = (DiskPath("/Volumes/A"), DiskPath("/Volumes/B"), DiskPath("/Volumes/C"))
        let begun = OSAllocatedUnfairLock(initialState: [String]())
        let (gateA, gateB, gateC) = (
            DispatchSemaphore(value: 0), DispatchSemaphore(value: 0), DispatchSemaphore(value: 0)
        )
        var released = false
        func releaseAll() {
            guard !released else { return }
            released = true
            for gate in [gateA, gateB, gateC] { for _ in 0..<8 { gate.signal() } }
        }
        defer { releaseAll() }
        let names: @Sendable () -> [String] = { begun.withLock { $0 }.sorted() }
        let begunOn: @Sendable (String) -> Int = { share in names().filter { $0.hasPrefix(share) }.count }

        let a = (1...4).map { held("a\($0)", on: shareA, in: lane, gate: gateA, begun: begun) }
        #expect(await reached { lane.counts == (2, 2) }, "\(lane.counts)")
        #expect(begunOn("a") == 2)
        // This Mac's own disk: at once, beside them.
        let local = Task { await BlockingWork.runUnlessCancelled(in: lane, qos: .userInitiated) { 7 } }
        #expect(await local.value == 7)
        // A second share that stopped: two places of its own.
        let b = (1...3).map { held("b\($0)", on: shareB, in: lane, gate: gateB, begun: begun) }
        #expect(await reached { lane.counts == (4, 3) }, "\(lane.counts)")
        #expect(begunOn("b") == 2)
        // A third fills the lane; a read of this Mac's own disk waits behind the shares' now.
        let c = (1...2).map { held("c\($0)", on: shareC, in: lane, gate: gateC, begun: begun) }
        #expect(await reached { lane.counts == (6, 3) }, "\(lane.counts)")
        let behind = OSAllocatedUnfairLock(initialState: false)
        let waitingLocal = Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .userInitiated) { () -> Int in
                behind.withLock { $0 = true }
                return 8
            }
        }
        #expect(await reached { lane.counts == (6, 4) }, "\(lane.counts)")
        // The third share answers one read: the place goes past the first two shares' reads waiting, whose places
        // are held, to the read of this Mac's own disk.
        gateC.signal()
        #expect(await reached { behind.withLock { $0 } }, "\(lane.counts)")
        #expect(begunOn("a") == 2 && begunOn("b") == 2)
        // One of the first share's reads waiting is called off: never begun. Its share answering one read, the
        // other waiting takes the place.
        let calledOff = try #require(a.indices.first { !names().contains("a\($0 + 1)") })
        a[calledOff].cancel()
        #expect(await a[calledOff].value == nil)
        gateA.signal()
        #expect(await reached { begunOn("a") == 3 }, "\(names())")
        #expect(!names().contains("a\(calledOff + 1)"))
        releaseAll()
        for task in a + b + c { _ = await task.value }
        #expect(await waitingLocal.value == 8)
        #expect(await reached { lane.counts == (0, 0) }, "\(lane.counts)")
        // Every read but the one called off: three of the first share, three of the second, two of the third.
        let all = names().count
        #expect(all == 8)
    }

    // Reads called off while they wait behind one for a share whose places are held are let go of as soon as the lane
    // passes them, not kept and passed again at each read of another disk that ends.
    @Test func readsCalledOffBehindAFullShareAreLetGo() async {
        let lane = BlockingWork.Lane(limit: 3, perKey: 1)
        let share = DiskPath("/Volumes/A")
        let gate = DispatchSemaphore(value: 0)
        let begun = OSAllocatedUnfairLock(initialState: [String]())
        defer { for _ in 0..<4 { gate.signal() } }
        let holding = held("held", on: share, in: lane, gate: gate, begun: begun)
        #expect(await reached { begun.withLock { $0 } == ["held"] })
        let live = held("live", on: share, in: lane, gate: gate, begun: begun)
        let calledOff = (0..<50).map { held("off \($0)", on: share, in: lane, gate: gate, begun: begun) }
        #expect(await reached { lane.counts == (1, 51) }, "\(lane.counts)")
        for task in calledOff { task.cancel() }
        for task in calledOff { #expect(await task.value == nil) }

        let local = Task { await BlockingWork.runUnlessCancelled(in: lane, qos: .userInitiated) { 7 } }
        #expect(await local.value == 7)
        #expect(await reached { lane.counts == (1, 1) }, "\(lane.counts)")
        gate.signal()
        gate.signal()
        #expect(await holding.value == "held")
        #expect(await live.value == "live")
        #expect(await reached { lane.counts == (0, 0) }, "\(lane.counts)")
    }

    // A preview of a row scrolled past while its read waits for a free place is never read: its caller has nil at
    // once, its place in line goes to the next without a thread, and what is still wanted runs as ever.
    @Test func workCancelledWhileItWaitsIsNeverBegunAndAnswersAtOnce() async {
        let lane = BlockingWork.Lane(limit: 1)
        let release = DispatchSemaphore(value: 0)
        let begun = OSAllocatedUnfairLock(initialState: false)
        let holding = Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                begun.withLock { $0 = true }
                release.wait()
                return 1
            }
        }
        #expect(await reached { begun.withLock { $0 } })
        let ran = OSAllocatedUnfairLock(initialState: 0)
        let passed = (0..<50).map { _ in
            Task {
                await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                    ran.withLock { $0 += 1 }
                    return 2
                }
            }
        }
        let wanted = Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                ran.withLock { $0 += 1 }
                return 3
            }
        }
        #expect(await reached { lane.counts.waiting == 51 })
        for task in passed { task.cancel() }
        // Answered while the place is still held.
        for task in passed { #expect(await task.value == nil) }
        #expect(lane.counts.running == 1)
        release.signal()
        #expect(await holding.value == 1)
        #expect(await wanted.value == 3)
        #expect(ran.withLock { $0 } == 1)
        #expect(await reached { lane.counts == (0, 0) })
    }

    // Asked by a task cancelled already, nothing is begun; work begun runs to its end and gives its answer, cancelled
    // or not; what it throws comes back.
    @Test func workIsSkippedOnlyBeforeItBegins() async {
        let lane = BlockingWork.Lane(limit: 2)
        let ran = OSAllocatedUnfairLock(initialState: false)
        let early = Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                ran.withLock { $0 = true }
                return 1
            }
        }
        #expect(await early.value == nil)
        #expect(!ran.withLock { $0 })
        let begun = OSAllocatedUnfairLock(initialState: 0)
        let release = DispatchSemaphore(value: 0)
        let late = Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                begun.withLock { $0 += 1 }
                release.wait()
                return 5
            }
        }
        #expect(await reached { begun.withLock { $0 } == 1 })
        late.cancel()
        release.signal()
        #expect(await late.value == 5)
        struct Refused: Error {}
        await #expect(throws: Refused.self) {
            try await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () throws(Refused) -> Int in
                throw Refused()
            }
        }
        #expect(await BlockingWork.runUnlessCancelled(qos: .utility) { 4 } == 4)
    }

    // Work spread over more threads (reading many photos' headers) takes only the places its lane has free, each
    // counted until it ends: a lane that is full, or has work waiting, lends none, and the work runs on its own thread.
    @Test func spreadWorkTakesOnlyThePlacesItsLaneHasFree() async {
        let lane = BlockingWork.Lane(limit: 3)
        let release = DispatchSemaphore(value: 0)
        let begun = OSAllocatedUnfairLock(initialState: 0)
        let holding = (0..<1).map { _ in
            Task {
                await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                    begun.withLock { $0 += 1 }
                    release.wait()
                    return 1
                }
            }
        }
        #expect(await reached { begun.withLock { $0 } == 1 })
        // The caller's own place and the two free ones.
        let seen = OSAllocatedUnfairLock(initialState: (workers: Set<Int>(), counts: Set<Int>(), running: 0))
        await Task.detached {
            BlockingWork.widened(in: lane, to: 8) { worker, workers in
                seen.withLock {
                    $0.workers.insert(worker)
                    $0.counts.insert(workers)
                    $0.running = max($0.running, lane.counts.running)
                }
            }
        }.value
        #expect(seen.withLock { $0.workers } == [0, 1, 2])
        #expect(seen.withLock { $0.counts } == [3])
        #expect(seen.withLock { $0.running } == 3)
        #expect(lane.counts.running == 1)
        // Full: none lent.
        let more = (0..<2).map { _ in
            Task {
                await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                    begun.withLock { $0 += 1 }
                    release.wait()
                    return 1
                }
            }
        }
        #expect(await reached { begun.withLock { $0 } == 3 })
        let alone = OSAllocatedUnfairLock(initialState: [Int]())
        await Task.detached {
            BlockingWork.widened(in: lane, to: 8) { _, workers in alone.withLock { $0.append(workers) } }
        }.value
        #expect(alone.withLock { $0 } == [1])
        // Work waiting its turn: none lent either.
        let waiting = Task { await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { 9 } }
        #expect(await reached { lane.counts.waiting == 1 })
        #expect(lane.lend(upTo: 4) == 0)
        for _ in 0..<3 { release.signal() }
        for task in holding + more { #expect(await task.value == 1) }
        #expect(await waiting.value == 9)
        #expect(await reached { lane.counts == (0, 0) })
    }

    // What is thrown comes back to the caller as it was thrown.
    @Test func whatTheWorkThrowsIsThrownToTheCaller() async {
        struct Refused: Error, Equatable {}
        await #expect(throws: Refused.self) {
            try await BlockingWork.run { () throws(Refused) -> Int in throw Refused() }
        }
        #expect(await BlockingWork.run(qos: .utility) { 3 } == 3)
    }

    // Cancelling work waiting in a blocked lane releases objects captured by its closure immediately while the lane
    // remains saturated.
    @Test func cancelledWorkReleasesCapturedObjectsWhileLaneRemainsBlocked() async {
        final class Token: Sendable {}
        let lane = BlockingWork.Lane(limit: 1)
        let release = DispatchSemaphore(value: 0)
        let begun = OSAllocatedUnfairLock(initialState: false)
        let holding = Task {
            await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                begun.withLock { $0 = true }
                release.wait()
                return 1
            }
        }
        #expect(await reached { begun.withLock { $0 } })

        weak var weakToken: Token?
        let waitingTask: Task<Int?, Never> = {
            let token = Token()
            weakToken = token
            return Task {
                await BlockingWork.runUnlessCancelled(in: lane, qos: .utility) { () -> Int in
                    _ = token
                    return 2
                }
            }
        }()
        #expect(await reached { lane.counts.waiting == 1 })
        waitingTask.cancel()
        #expect(await waitingTask.value == nil)
        // Released while the lane is still blocked.
        #expect(weakToken == nil)
        #expect(lane.counts.running == 1)

        release.signal()
        #expect(await holding.value == 1)
        #expect(await reached { lane.counts == (0, 0) })
    }
}
