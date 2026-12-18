import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

// The response cache: its answers and forgetFolderListings
@testable import BrowseyFileSystem

/// Holds a load until the test lets it go.
private actor Gate {
    private var waiter: CheckedContinuation<Void, Never>?
    private var released = false

    func wait() async {
        if released { return }
        await withCheckedContinuation { waiter = $0 }
    }

    var isWaiting: Bool { waiter != nil }

    func release() {
        released = true
        waiter?.resume()
        waiter = nil
    }
}

private final class Clock: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 1_000_000.0

    var now: Double {
        lock.lock()
        defer { lock.unlock() }
        return value
    }

    func advance(_ milliseconds: Double) {
        lock.lock()
        value += milliseconds
        lock.unlock()
    }
}

private func snapshot(_ label: String) -> DirectorySnapshot {
    DirectorySnapshot(path: DiskPath(label), parentPath: nil, entries: [])
}

private func tree(_ label: String) -> TreeChildren {
    TreeChildren(path: DiskPath(label), children: [])
}

private func detail(_ path: DiskPath) -> EntryMetadata { detail(path.string) }

private func detail(_ path: String) -> EntryMetadata {
    EntryMetadata(
        path: DiskPath(path), kindLabel: "File", createdAt: nil, modifiedAt: nil, sizeBytes: nil, sizeStatus: .ready,
        permissionMode: nil)
}

struct ResponseCacheTests {
    @Test func capsCachedDirectorySnapshotsAndEvictsTheOldestFirst() async throws {
        let cache = ResponseCache()
        for index in 0..<200 {
            _ = await cache.directorySnapshot(ListingKey(path: "/dir/\(index)")) { snapshot("\(index)") }
        }
        #expect(cache.sizes.directorySnapshots == 64)

        let loads = CallCounter()
        let newest = await cache.directorySnapshot(ListingKey(path: "/dir/199")) {
            loads.add()
            return snapshot("-1")
        }
        #expect(newest.path == "199")
        let oldest = await cache.directorySnapshot(ListingKey(path: "/dir/0")) {
            loads.add()
            return snapshot("-1")
        }
        #expect(oldest.path == "-1")
        #expect(loads.count == 1)
    }

    @Test func doesNotKeepAnAnswerThatWasLoadingWhenTheCachesWereCleared() async throws {
        let cache = ResponseCache()
        let gate = Gate()
        let key = ListingKey(path: "/dir")
        let pending = Task {
            await cache.directorySnapshot(key) {
                await gate.wait()
                return snapshot("before the write")
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        // A write finishes while the folder is still being read: what the read returns may be from before
        // the write.
        cache.clear()
        await gate.release()
        #expect(await pending.value.path == "before the write")

        let loads = CallCounter()
        let after = await cache.directorySnapshot(key) {
            loads.add()
            return snapshot("after the write")
        }
        #expect(after.path == "after the write")
        #expect(loads.count == 1)
        // A load that started after the clear is kept as usual.
        let again = await cache.directorySnapshot(key) {
            loads.add()
            return snapshot("after the write")
        }
        #expect(again.path == "after the write")
        #expect(loads.count == 1)
    }

    @Test func doesNotKeepItemDetailsThatWereLoadingWhenTheCachesWereCleared() async throws {
        let cache = ResponseCache()
        let gate = Gate()
        let pending = Task {
            await cache.metadata(for: ["/dir/a.txt"]) { paths in
                await gate.wait()
                return paths.map(detail)
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        cache.clear()
        await gate.release()
        _ = await pending.value
        #expect(cache.sizes.directoryMetadata == 0)

        let loads = CallCounter()
        _ = await cache.metadata(for: ["/dir/a.txt"]) { paths in
            loads.add()
            return paths.map(detail)
        }
        #expect(loads.count == 1)
        #expect(cache.sizes.directoryMetadata == 1)
    }

    // Expired listings were let go of only once there were too many: up to 64, of 23 MB each for a folder of
    // 100,000 items.
    @Test func letsGoOfExpiredListingsWhenAnotherIsStored() async {
        let clock = Clock()
        let cache = ResponseCache(clock: { clock.now })
        _ = await cache.directorySnapshot(ListingKey(path: "/big")) { snapshot("100,000 items") }
        _ = await cache.treeChildren(TreeKey(path: "/big")) { tree("its folders") }
        clock.advance(3_001)

        _ = await cache.directorySnapshot(ListingKey(path: "/small")) { snapshot("2 items") }

        #expect(cache.sizes.directorySnapshots == 1)
        // The tree answer waits for the next tree answer stored to be swept.
        #expect(cache.sizes.treeChildren == 1)
    }

    @Test func keepsAnAnswerForThreeSecondsOnly() async {
        let clock = Clock()
        let cache = ResponseCache(clock: { clock.now })
        let loads = CallCounter()
        let key = ListingKey(path: "/dir")
        for _ in 0..<2 {
            _ = await cache.directorySnapshot(key) {
                loads.add()
                return snapshot("listing")
            }
        }
        #expect(loads.count == 1)
        clock.advance(2_999)
        _ = await cache.directorySnapshot(key) {
            loads.add()
            return snapshot("listing")
        }
        #expect(loads.count == 1)
        clock.advance(2)
        _ = await cache.directorySnapshot(key) {
            loads.add()
            return snapshot("listing")
        }
        #expect(loads.count == 2)
    }

    @Test func keepsEveryVariantOfARequestApart() async {
        let cache = ResponseCache()
        let loads = CallCounter()
        let keys = [
            ListingKey(path: "/dir"), ListingKey(path: "/dir", includeHidden: true),
            ListingKey(path: "/dir", sortBy: .size), ListingKey(path: "/dir", sortDirection: .descending),
            ListingKey(path: "/dir", foldersFirst: false),
            // Date Taken read in two time zones: a zone change never gets the other's listing.
            ListingKey(path: "/dir", sortBy: .dateTaken, timeZoneID: "Europe/Paris"),
            ListingKey(path: "/dir", sortBy: .dateTaken, timeZoneID: "Asia/Tokyo"),
        ]
        for key in keys {
            _ = await cache.directorySnapshot(key) {
                loads.add()
                return snapshot("listing")
            }
        }
        #expect(loads.count == keys.count)
        #expect(cache.sizes.directorySnapshots == keys.count)
    }

    // Each item of a batch looked through the 5,000 kept once there were that many: 11 ms a batch of 500
    // while scrolling a large folder.
    @Test func storesABatchOfItemDetailsWithoutLookingThroughAllThoseKeptForEach() async {
        let cache = ResponseCache()
        var next = 0
        func batch() async {
            let paths = (0..<500).map { _ in
                defer { next += 1 }
                return "/big/file-\(next).txt"
            }
            _ = await cache.metadata(for: paths.map(DiskPath.init)) { $0.map(detail) }
        }
        for _ in 0..<10 { await batch() }
        // The CPU time of the quickest batch: the quickest still pays for any look through all those kept. A few ms
        // on a laptop in a debug build. Nothing in a batch waits, so it runs on one thread; a batch that moved to
        // another thread anyway isn't counted.
        var quickest = Double.infinity
        for _ in 0..<200 {
            let thread = pthread_self()
            let start = CPUTime.thread()
            await batch()
            guard pthread_equal(thread, pthread_self()) != 0 else { continue }
            quickest = min(quickest, (CPUTime.thread() - start) * 1000)
        }
        #expect(quickest < 10)
        #expect(cache.sizes.directoryMetadata == 5_000)
    }

    @Test func returnsItemDetailsInTheOrderAskedAndLeavesOutThoseTheLoadDoesNotGive() async {
        let cache = ResponseCache()
        _ = await cache.metadata(for: ["/d/b"]) { $0.map(detail) }
        let loaded = CallCounter()
        let items = await cache.metadata(for: ["/d/a", "/d/b", "/d/c"]) { missing in
            loaded.add()
            #expect(missing == ["/d/a", "/d/c"])
            return [detail("/d/c"), detail("/d/a")]
        }
        #expect(items.map(\.path) == ["/d/a", "/d/b", "/d/c"])
        let skipped = await cache.metadata(for: ["/d/x", "/d/a"]) { _ in [] }
        #expect(skipped.map(\.path) == ["/d/a"])
    }

    private let detailPaths = ["/p/a", "/p/a/x.txt", "/p/a/y.txt", "/p/b/z.txt"]

    /// Fills the caches as windows showing /p, /p/a and /p/b would.
    private func fill(_ cache: ResponseCache) async {
        for path in ["/p", "/p/a", "/p/b"] {
            _ = await cache.directorySnapshot(ListingKey(path: DiskPath(path))) { snapshot("listing") }
            _ = await cache.treeChildren(TreeKey(path: DiskPath(path))) { tree("children") }
        }
        _ = await cache.directorySnapshot(ListingKey(path: "/p/a", sortBy: .size)) { snapshot("by size") }
        _ = await cache.metadata(for: detailPaths.map(DiskPath.init)) { $0.map(detail) }
    }

    /// Which of the cached answers are still handed out without reading the disk.
    private func stillCached(_ cache: ResponseCache) async -> [String] {
        var kept: [String] = []
        for path in ["/p", "/p/a", "/p/b"] {
            let loaded = CallCounter()
            _ = await cache.directorySnapshot(ListingKey(path: DiskPath(path))) {
                loaded.add()
                return snapshot("read again")
            }
            if loaded.count == 0 { kept.append("listing \(path)") }
            let treeLoaded = CallCounter()
            _ = await cache.treeChildren(TreeKey(path: DiskPath(path))) {
                treeLoaded.add()
                return tree("read again")
            }
            if treeLoaded.count == 0 { kept.append("children \(path)") }
        }
        let readAgain = Box<[DiskPath]>([])
        _ = await cache.metadata(for: detailPaths.map(DiskPath.init)) { missing in
            readAgain.value = missing
            return []
        }
        for path in detailPaths where !readAgain.value.contains(DiskPath(path)) {
            kept.append("details \(path)")
        }
        return kept
    }

    @Test func letsGoOfTheFoldersListingsAndTheDetailsOfTheItemsThatChanged() async {
        let cache = ResponseCache()
        await fill(cache)

        cache.forgetFolderListings("/p/a", changedPaths: ["/p/a/x.txt"])

        #expect(
            await stillCached(cache) == [
                "listing /p", "children /p", "listing /p/b", "children /p/b", "details /p/a", "details /p/a/y.txt",
                "details /p/b/z.txt",
            ])
    }

    // The details of items a read of their folder found changed go, and nothing else: the folder's listing, which that
    // read made, stays.
    @Test func forgetsOnlyTheDetailsOfItemsFoundChanged() async {
        let cache = ResponseCache()
        await fill(cache)

        cache.forgetDetails(of: ["/p/a/x.txt"])

        #expect(
            await stillCached(cache) == [
                "listing /p", "children /p", "listing /p/a", "children /p/a", "listing /p/b", "children /p/b",
                "details /p/a", "details /p/a/y.txt", "details /p/b/z.txt",
            ])
    }

    // Read again however it is sorted.
    @Test func readsTheFolderAgainHoweverItIsSorted() async {
        let cache = ResponseCache()
        await fill(cache)
        cache.forgetFolderListings("/p/a", changedPaths: ["/p/a/x.txt"])
        let loads = CallCounter()
        _ = await cache.directorySnapshot(ListingKey(path: "/p/a", sortBy: .size)) {
            loads.add()
            return snapshot("read again")
        }
        #expect(loads.count == 1)
    }

    @Test func letsGoOfAllInTheFolderAndOfTheListingHoldingItWhenAnythingMayHaveChanged() async {
        let cache = ResponseCache()
        await fill(cache)

        // The folder itself may be gone, and the window then opens the folder above it.
        cache.forgetFolderListings("/p/a", changedPaths: nil)

        #expect(await stillCached(cache) == ["listing /p/b", "children /p/b", "details /p/b/z.txt"])
    }

    @Test func doesNotKeepAListingOfTheFolderThatWasLoadingWhenItChanged() async {
        let cache = ResponseCache()
        let gate = Gate()
        let key = ListingKey(path: "/p/a")
        let pending = Task {
            await cache.directorySnapshot(key) {
                await gate.wait()
                return snapshot("before the change")
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        cache.forgetFolderListings("/p/a", changedPaths: ["/p/a/x.txt"])
        await gate.release()
        #expect(await pending.value.path == "before the change")

        let loads = CallCounter()
        let after = await cache.directorySnapshot(key) {
            loads.add()
            return snapshot("after the change")
        }
        #expect(after.path == "after the change")
        #expect(loads.count == 1)
    }
}

extension ResponseCacheTests {
    /// A listing of `path` held by a gate, begun now: the task ends with what it loaded.
    private func heldListing(_ cache: ResponseCache, _ path: String, _ gate: Gate) async -> Task<
        DirectorySnapshot, Never
    > {
        let task = Task {
            await cache.directorySnapshot(ListingKey(path: DiskPath(path))) {
                await gate.wait()
                return snapshot("loaded")
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        return task
    }

    /// Whether `path`'s listing is handed out without a load.
    private func listingKept(_ cache: ResponseCache, _ path: String) async -> Bool {
        let loads = CallCounter()
        _ = await cache.directorySnapshot(ListingKey(path: DiskPath(path))) {
            loads.add()
            return snapshot("read again")
        }
        return loads.count == 0
    }

    // Something changing in one folder doesn't cost another folder that was loading at that moment its listing.
    @Test func keepsTheListingOfAnotherFolderThatWasLoadingWhenOneChanged() async {
        let cache = ResponseCache()
        let gate = Gate()
        let pending = await heldListing(cache, "/p/b", gate)
        cache.forgetFolderListings("/p/a", changedPaths: ["/p/a/x.txt"])
        await gate.release()
        _ = await pending.value
        #expect(await listingKept(cache, "/p/b"))
        // Nothing is noted once no load is under way.
        #expect(cache.notedForLoads.forgotten == 0 && cache.notedForLoads.loading == 0)
    }

    // A folder that may itself be gone takes the listing of the folder holding it, loading or not; a folder beside it
    // keeps its own.
    @Test func dropsTheListingOfTheFolderHoldingOneThatMayBeGoneWhileItLoads() async {
        let cache = ResponseCache()
        let parentGate = Gate()
        let parent = await heldListing(cache, "/p", parentGate)
        let siblingGate = Gate()
        let sibling = await heldListing(cache, "/p/b", siblingGate)
        cache.forgetFolderListings("/p/a", changedPaths: nil)
        await parentGate.release()
        await siblingGate.release()
        _ = await parent.value
        _ = await sibling.value
        #expect(await !listingKept(cache, "/p"))
        #expect(await listingKept(cache, "/p/b"))
    }

    // A write clears everything, so nothing loading then is kept, whatever folder it is.
    @Test func keepsNoListingThatWasLoadingWhenEverythingWasCleared() async {
        let cache = ResponseCache()
        let gate = Gate()
        let pending = await heldListing(cache, "/p/b", gate)
        cache.clear()
        await gate.release()
        _ = await pending.value
        #expect(await !listingKept(cache, "/p/b"))
    }

    // Details being read when items change keep those that didn't, and drop those that did or might have.
    @Test func keepsOnlyTheDetailsThatDidNotChangeWhileTheyWereRead() async {
        let paths = ["/p/a/x.txt", "/p/a/y.txt", "/p/b/z.txt", "/p/c", "/p/c/w.txt"]
        let cache = ResponseCache()
        let gate = Gate()
        let pending = Task {
            await cache.metadata(for: paths.map(DiskPath.init)) { missing in
                await gate.wait()
                return missing.map(detail)
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        cache.forgetFolderListings("/p/a", changedPaths: ["/p/a/x.txt"])
        cache.forgetFolderListings("/p/c", changedPaths: nil)
        await gate.release()
        #expect(await pending.value.map(\.path) == paths.map(DiskPath.init))
        let readAgain = Box<[DiskPath]>([])
        _ = await cache.metadata(for: paths.map(DiskPath.init)) { missing in
            readAgain.value = missing
            return missing.map(detail)
        }
        #expect(readAgain.value == ["/p/a/x.txt", "/p/c", "/p/c/w.txt"])
        #expect(cache.notedForLoads.forgotten == 0 && cache.notedForLoads.loading == 0)
    }

    // A load that fails ends as one that is kept does: nothing stays noted for it.
    @Test func aFailedLoadLeavesNothingNoted() async {
        struct Failed: Error {}
        let cache = ResponseCache()
        let gate = Gate()
        let pending = Task {
            try await cache.directorySnapshot(ListingKey(path: "/p/b")) {
                await gate.wait()
                throw Failed()
            }
        }
        while !(await gate.isWaiting) { await Task.yield() }
        cache.forgetFolderListings("/p/a", changedPaths: nil)
        #expect(cache.notedForLoads.forgotten > 0 && cache.notedForLoads.loading == 1)
        await gate.release()
        #expect(await (try? pending.value) == nil)
        #expect(cache.notedForLoads.forgotten == 0 && cache.notedForLoads.loading == 0)
    }

    // A slow load whose answer is already expired when it returns is not cached, and reads sweep expired head entries.
    @Test func rejectsAlreadyExpiredStoreAndSweepsExpiredHeadOnRead() async {
        let clock = Clock()
        let cache = ResponseCache(clock: { clock.now })
        let slow = await cache.directorySnapshot(ListingKey(path: "/slow")) {
            clock.advance(3_001)
            return snapshot("expired on arrival")
        }
        #expect(slow.path == "expired on arrival")
        #expect(cache.sizes.directorySnapshots == 0)

        _ = await cache.directorySnapshot(ListingKey(path: "/old")) { snapshot("old") }
        #expect(cache.sizes.directorySnapshots == 1)
        clock.advance(3_001)
        struct Failed: Error {}
        let failed: DirectorySnapshot? = try? await cache.directorySnapshot(ListingKey(path: "/next")) {
            throw Failed()
        }
        #expect(failed == nil)
        #expect(cache.sizes.directorySnapshots == 0)
    }

    // Overlapping loads completing in reverse order never overwrite a later-started load's fresher answer, even with
    // equal clock timestamps, across both directory snapshots and metadata batches.
    @Test func slowerEarlierLoadDoesNotOverwriteFresherAnswer() async {
        let clock = Clock()
        let cache = ResponseCache(clock: { clock.now })
        let key = ListingKey(path: "/dir")
        let firstGate = Gate()
        let secondGate = Gate()

        let earlier = Task {
            await cache.directorySnapshot(key) {
                await firstGate.wait()
                return snapshot("earlier")
            }
        }
        while !(await firstGate.isWaiting) { await Task.yield() }
        // Equal timestamp tie-breaker: second load starts after first at the same clock value.
        let later = Task {
            await cache.directorySnapshot(key) {
                await secondGate.wait()
                return snapshot("later")
            }
        }
        while !(await secondGate.isWaiting) { await Task.yield() }

        await secondGate.release()
        #expect(await later.value.path == "later")
        await firstGate.release()
        #expect(await earlier.value.path == "earlier")

        let cached = await cache.directorySnapshot(key) { snapshot("reloaded") }
        #expect(cached.path == "later")

        // Same invariant for overlapping metadata batches with distinct timestamps.
        let mFirst = Gate()
        let mSecond = Gate()
        let olderMeta = Task {
            await cache.metadata(for: ["/dir/a"]) { _ in
                await mFirst.wait()
                return [
                    EntryMetadata(
                        path: "/dir/a", kindLabel: "Old", createdAt: nil, modifiedAt: nil, sizeBytes: 1,
                        sizeStatus: .ready, permissionMode: nil)
                ]
            }
        }
        while !(await mFirst.isWaiting) { await Task.yield() }
        clock.advance(500)
        let newerMeta = Task {
            await cache.metadata(for: ["/dir/a"]) { _ in
                await mSecond.wait()
                return [
                    EntryMetadata(
                        path: "/dir/a", kindLabel: "New", createdAt: nil, modifiedAt: nil, sizeBytes: 2,
                        sizeStatus: .ready, permissionMode: nil)
                ]
            }
        }
        while !(await mSecond.isWaiting) { await Task.yield() }
        await mSecond.release()
        #expect(await newerMeta.value.first?.kindLabel == "New")
        await mFirst.release()
        #expect(await olderMeta.value.first?.kindLabel == "Old")
        let metaCached = await cache.metadata(for: ["/dir/a"]) { _ in [] }
        #expect(metaCached.first?.kindLabel == "New")
    }

    // Memory pressure clears cached responses and prevents in-flight loads from repopulating the cache.
    @Test func memoryPressureClearsCacheAndDropsInFlightLoads() async {
        let cache = ResponseCache()
        let pressure = await MemoryPressure()
        await cache.relievesMemoryPressure(pressure)
        _ = await cache.directorySnapshot(ListingKey(path: "/kept")) { snapshot("kept") }
        let gate = Gate()
        let inFlight = await heldListing(cache, "/loading", gate)
        #expect(cache.sizes.directorySnapshots == 1)

        await pressure.tell(.warning)
        #expect(cache.sizes.directorySnapshots == 0)

        await gate.release()
        _ = await inFlight.value
        #expect(cache.sizes.directorySnapshots == 0)
    }
}

private final class Box<T>: @unchecked Sendable {
    var value: T
    init(_ value: T) { self.value = value }
}
