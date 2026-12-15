import Foundation
import Testing

@testable import BrowseyFileSystem

/// What the store gives a walk that takes stored sizes instead of walking (`frontier`), and how the sizes it took join
/// its measurement (`joinMeasurement`).
@Suite struct FolderSizeCacheReuseTests {
    @Test func theFrontierIsTheOutermostSizesStoredInside() {
        let cache = FolderSizeCache()
        cache.store("/h/a", stats(1))
        cache.store("/h/a/inner", stats(2))
        cache.store("/h/b/c", stats(3))
        cache.store("/h/b/c/d", stats(4))
        cache.store("/h/e/f/g", stats(5))
        cache.store("/other", stats(6))
        cache.store("/hh/x", stats(7))

        let found = cache.frontier(inside: "/h").map(\.path).sorted()

        // `/h/b` and `/h/e/f` have no size: the walk goes into them, and takes what is stored below.
        #expect(found == ["/h/a", "/h/b/c", "/h/e/f/g"])
        #expect(cache.frontier(inside: "/h/").map(\.path).sorted() == found)
        #expect(cache.frontier(inside: "/h/a").map(\.path) == ["/h/a/inner"])
        #expect(cache.frontier(inside: "/missing").isEmpty)
        #expect(cache.frontier(inside: "/").isEmpty)
    }

    @Test func theFrontierLeavesOutSizesWithNoDisk() {
        let cache = FolderSizeCache()
        cache.store(
            "/h/a", FolderSizeStats(sizeBytes: 1, diskBytes: 1, fileCount: 1, folderCount: 0, dev: nil, measurement: 1))
        cache.store("/h/b", stats(2))

        #expect(cache.frontier(inside: "/h").map(\.path) == ["/h/b"])
    }

    @Test func takenSizesJoinTheMeasurementDownThroughTheirOwnNumberOnly() {
        let cache = FolderSizeCache()
        cache.store("/h/a", stats(10, measurement: 1))
        cache.store("/h/a/b", stats(5, measurement: 1))
        cache.store("/h/a/b/c", stats(2, measurement: 1))
        // Measured since on its own: `/h/a` may not have counted it as it is now.
        cache.store("/h/a/other", stats(3, measurement: 4))
        cache.store("/h/a/other/x", stats(1, measurement: 1))
        // Below a folder with no size, which the pass doesn't go through.
        cache.store("/h/a/gap/y", stats(1, measurement: 1))
        cache.store("/h/z", stats(9, measurement: 1))

        cache.joinMeasurement(["/h/a", "/h/gone"], 7)

        #expect(cache.get("/h/a")?.measurement == 7)
        #expect(cache.get("/h/a/b")?.measurement == 7)
        #expect(cache.get("/h/a/b/c")?.measurement == 7)
        #expect(cache.get("/h/a/other")?.measurement == 4)
        #expect(cache.get("/h/a/other/x")?.measurement == 1)
        #expect(cache.get("/h/a/gap/y")?.measurement == 1)
        #expect(cache.get("/h/z")?.measurement == 1)
        // Nothing else of a size changes.
        #expect(cache.get("/h/a")?.sizeBytes == 10)
        #expect(cache.get("/h/a/b/c")?.sizeBytes == 2)
    }

    @Test func joiningAMeasurementKeepsWhatAWriteNotedAndWideSizes() {
        let cache = FolderSizeCache()
        cache.store("/h/a", stats(10, measurement: 1))
        let wide = FolderSizeStats(
            sizeBytes: 5, diskBytes: 5, fileCount: Int(UInt32.max) + 1, folderCount: 0, dev: 16, measurement: 1)
        cache.store("/h/a/wide", wide)
        cache.startRecording()
        cache.store("/h/a/new", stats(1, measurement: 1))
        #expect(cache.recordedCount == 1)

        cache.joinMeasurement(["/h/a"], 2)

        #expect(cache.recordedCount == 1)
        #expect(cache.get("/h/a/wide")?.measurement == 2)
        #expect(cache.get("/h/a/wide")?.fileCount == Int(UInt32.max) + 1)
        #expect(cache.get("/h/a/new")?.measurement == 2)
        // Still noted as stored during the write: a removal's end forgets it rather than adjusting it.
        cache.forgetRecordedHolding(["/h/a/new/f"], atToo: false)
        #expect(cache.get("/h/a/new") == nil)
        #expect(cache.get("/h/a") != nil)
        cache.stopRecording()
    }
}
