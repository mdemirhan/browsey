import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

/// A provider the test answers by hand.
private final class ScriptedProvider: ThumbnailProviding, @unchecked Sendable {
    struct Call: Equatable {
        var path: String
        var size: Int
        var knownVersion: String?
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    private var waiting: [CheckedContinuation<ThumbnailResponse, Never>] = []
    private let respond: (@Sendable (Call) -> ThumbnailResponse)?

    /// With `respond`, answers at once; without, every call waits for `release`.
    init(respond: (@Sendable (Call) -> ThumbnailResponse)? = nil) {
        self.respond = respond
    }

    var calls: [Call] {
        lock.lock()
        defer { lock.unlock() }
        return recorded
    }

    func response(path: DiskPath, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        let call = Call(path: path.string, size: size, knownVersion: knownVersion)
        if let respond {
            lock.withLock { recorded.append(call) }
            return respond(call)
        }
        // The call is noted with its waiter, at once: a test that sees the call and releases it then always finds
        // the waiter, however late this task runs.
        return await withCheckedContinuation { continuation in
            lock.withLock {
                recorded.append(call)
                waiting.append(continuation)
            }
        }
    }

    func release(_ response: ThumbnailResponse) {
        lock.lock()
        let continuations = waiting
        waiting = []
        lock.unlock()
        for continuation in continuations { continuation.resume(returning: response) }
    }
}

/// A provider whose calls the test answers one size at a time, in any order.
private final class SizedProvider: ThumbnailProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<ThumbnailResponse, Never>] = [:]

    var waitingSizes: Set<Int> { lock.withLock { Set(waiting.keys) } }

    func response(path: DiskPath, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        await withCheckedContinuation { continuation in
            lock.withLock { waiting[size] = continuation }
        }
    }

    func release(size: Int, _ response: ThumbnailResponse) {
        let continuation = lock.withLock { waiting.removeValue(forKey: size) }
        continuation?.resume(returning: response)
    }
}

private func picture(opaque: Bool = true, side: Int = 4) -> ThumbnailPicture {
    ThumbnailPicture(image: NSImage(size: NSSize(width: side, height: side)), isOpaque: opaque)
}

/// Waits until every load asked for has finished.
@MainActor
private func idle(_ queue: ThumbnailLoadQueue, sourceLocation: SourceLocation = #_sourceLocation) async {
    await pollUntil(sourceLocation: sourceLocation) { queue.activeCount == 0 && queue.queuedCount == 0 }
}

private final class Listing {}

/// A provider that answers at once, noting the screen's colour space each picture was asked for: a file it has
/// answered for is "as it was" when its version is known.
private final class SpacedProvider: ThumbnailProviding, @unchecked Sendable {
    struct Call: Equatable {
        var path: String
        var space: ScreenColorSpace?
        var knownVersion: String?
    }

    private let lock = NSLock()
    private var recorded: [Call] = []
    var calls: [Call] { lock.withLock { recorded } }

    func response(path: DiskPath, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        await response(path: path, size: size, knownVersion: knownVersion, shownIn: nil)
    }

    func response(path: DiskPath, size: Int, knownVersion: String?, shownIn screen: ScreenColorSpace?) async
        -> ThumbnailResponse
    {
        lock.withLock { recorded.append(Call(path: path.string, space: screen, knownVersion: knownVersion)) }
        let unchanged = knownVersion == "1"
        return ThumbnailResponse(version: "1", unchanged: unchanged, picture: unchanged ? nil : picture())
    }
}

/// One turn of the main loop: what was put on the main queue before has run.
private func mainLoopTurn() async {
    await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
}

@MainActor
private final class Receiver {
    var answers: [ThumbnailPicture?] = []
    var last: ThumbnailPicture? { answers.last ?? nil }
}

@MainActor
private func request(
    _ store: ThumbnailStore, _ path: String, kind: IconEntryKind = .file, listing: Listing, into receiver: Receiver
) -> LoadHandle {
    store.load(path: DiskPath(path), kind: kind, listing: listing) { receiver.answers.append($0) }
}

@MainActor @Suite struct ThumbnailStoreTests {
    /// The Previews view's store shows an alias's original, looked up off the main thread; any other store keeps an
    /// alias's icon, as Finder's icons and lists do.
    @Test func onlyThePreviewsStoreShowsAnAliassOriginal() async throws {
        let folder = try TemporaryDirectory(prefix: "browsey-alias-preview")
        defer { folder.remove() }
        let original = folder.path + "/photo.png"
        try Data([1]).write(to: URL(fileURLWithPath: original))
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/photo.png alias"))
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: nil) }
        let previews = ThumbnailStore(provider: provider, previewsAliasesOriginals: true, pressure: MemoryPressure())
        let icons = ThumbnailStore(provider: provider, pressure: MemoryPressure())
        #expect(previews.mayHaveThumbnail(.alias))
        #expect(!icons.mayHaveThumbnail(.alias))
        #expect(!previews.mayHaveThumbnail(.aliasDirectory))
        let listing = Listing()
        let receiver = Receiver()
        _ = request(icons, folder.path + "/photo.png alias", kind: .alias, listing: listing, into: receiver)
        _ = request(previews, folder.path + "/photo.png alias", kind: .alias, listing: listing, into: receiver)
        await pollUntil { provider.calls.count == 1 }
        let asked = try #require(provider.calls.first?.path)
        #expect(NodePath.basename(asked) == "photo.png")
    }

    // Icons of 32 points take 64-pixel previews, up to 64 points 128-pixel ones; larger ones 256.
    @Test func largerIconsAskForLargerPreviews() {
        #expect(ThumbnailStore.pixelSize(forIconSize: 32) == 64)
        #expect(ThumbnailStore.pixelSize(forIconSize: 40) == 128)
        #expect(ThumbnailStore.pixelSize(forIconSize: 64) == 128)
        #expect(ThumbnailStore.pixelSize(forIconSize: 72) == 256)
        #expect(ThumbnailStore.pixelSize(forIconSize: 128) == 256)
    }

    // The Previews view asks for its size in the screen's pixels, in steps of 256, at most the screen's longer side.
    @Test func previewsAskForTheirSizeInTheScreensPixelsUpToTheScreen() {
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 100, limit: 5120) == 256)
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 240, limit: 5120) == 512)
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 300, limit: 5120) == 768)
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 2400, limit: 5120) == 4864)
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 3000, limit: 5120) == 5120)
        #expect(ThumbnailStore.pixelSize(forPreviewSize: 900, scale: 1, limit: 1920) == 1024)
    }

    // Two windows on screens of other colour spaces each get pictures made for their own. A file asked for in one
    // space is made again for it, the other space's picture shown meanwhile, and nothing of the other window's files
    // is let go; never answered "as it was" with a picture made for the other screen. Asked for again in the same
    // space it is kept, and in the first space again it is made for that one.
    @Test func panesOnScreensOfTwoSpacesEachGetPicturesMadeForTheirs() async throws {
        let p3 = ScreenColorSpace(try #require(CGColorSpace(name: CGColorSpace.displayP3)))
        let provider = SpacedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        func ask(_ path: String, _ space: ScreenColorSpace) async {
            _ = store.load(path: DiskPath(path), kind: .file, size: 256, shownIn: space, listing: listing) {
                receiver.answers.append($0)
            }
            await idle(queue)
        }
        await ask("/a.png", p3)
        await ask("/b.png", .sRGB)
        #expect(provider.calls == [.init(path: "/a.png", space: p3), .init(path: "/b.png", space: .sRGB)])
        receiver.answers = []
        await ask("/a.png", .sRGB)
        // P3's picture at once, then the one made for sRGB.
        #expect(receiver.answers.count == 2 && receiver.answers.allSatisfy { $0 != nil })
        #expect(provider.calls.last == .init(path: "/a.png", space: .sRGB, knownVersion: nil))
        #expect(store.loadedPicture(forPath: "/b.png") != nil)
        let count = provider.calls.count
        await ask("/a.png", .sRGB)
        await ask("/b.png", .sRGB)
        #expect(provider.calls.count == count)
        await ask("/a.png", p3)
        #expect(provider.calls.count == count + 1)
        #expect(provider.calls.last == .init(path: "/a.png", space: p3, knownVersion: nil))
    }

    // Each answer says whether it is final: a preview kept and checked for the listing is, at once; one asked for the
    // first time answers nothing at once, not final, then its picture, final; one kept from another listing answers
    // it at once, not final, then the check for this one; a load the file changed under as it was read answers with
    // what it read, not final, then the file checked again for the same request.
    @Test func eachAnswerSaysWhetherItIsFinal() async throws {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        var answers: [(picture: Bool, final: Bool)] = []
        let first = Listing()
        func ask(_ listing: Listing) {
            store.load(path: "/a.mov", kind: .file, size: 256, listing: listing) { picture, final in
                answers.append((picture != nil, final))
            }
        }
        /// The answers from the `from`th on, once there are `count` of them.
        func answered(_ count: Int, from start: Int) async throws -> [(picture: Bool, final: Bool)] {
            await pollUntil { answers.count >= count }
            try #require(answers.count == count)
            return Array(answers[start...])
        }
        ask(first)
        #expect(try await answered(1, from: 0).map(\.final) == [false])
        await pollUntil { provider.calls.count == 1 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        #expect(try await answered(2, from: 1).map { [$0.picture, $0.final] } == [[true, true]])
        // Kept and checked for this listing: final at once, nothing asked.
        ask(first)
        #expect(try await answered(3, from: 2).map { [$0.picture, $0.final] } == [[true, true]])
        #expect(provider.calls.count == 1)
        // Another listing: what was kept at once, then the check.
        let second = Listing()
        ask(second)
        #expect(try await answered(4, from: 3).map { [$0.picture, $0.final] } == [[true, false]])
        await pollUntil { provider.calls.count == 2 }
        provider.release(ThumbnailResponse(version: "1", unchanged: true, picture: nil))
        #expect(try await answered(5, from: 4).map { [$0.picture, $0.final] } == [[true, true]])
        // Changed while it was read: what was read, not final, then the file checked again for the same request.
        let third = Listing()
        ask(third)
        await pollUntil { provider.calls.count == 3 }
        store.markChanged([DiskPath("/a.mov")])
        provider.release(ThumbnailResponse(version: "2", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 4 }
        provider.release(ThumbnailResponse(version: "2", unchanged: true, picture: nil))
        await pollUntil { answers.last.map { $0.final } ?? false }
        let changed = Array(answers[5...])
        #expect(changed.first.map { [$0.picture, $0.final] } == [true, false])
        #expect(changed.last.map { [$0.picture, $0.final] } == [true, true])
        #expect(changed.dropLast().allSatisfy { !$0.final })
        await idle(queue)
    }

    // A store drops the least recently used previews once those it keeps would take more than its budget.
    @Test func aMemoryLimitDropsTheOldestPreviewsFirst() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        // Room for two pictures of 4 by 4 pixels (64 bytes each) and not three.
        let store = ThumbnailStore(
            provider: provider, queue: queue, memoryLimit: 2 * 4 * 4 * 4 + 1, pressure: MemoryPressure())
        let listing = Listing()
        for name in ["a", "b", "c"] {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
            await idle(queue)
        }
        #expect(store.count == 2)
        #expect(store.memoryUsed == 2 * 4 * 4 * 4)
        #expect(store.loadedPicture(forPath: "/a.png") == nil)
        #expect(store.loadedPicture(forPath: "/c.png") != nil)
        store.reset()
        #expect(store.memoryUsed == 0)
    }

    // The Previews view's memory follows Settings → General: a thirty-second of the Mac's memory at Standard, a
    // sixteenth with More, from 128 MB to 1 GB; lowered, the least recently used go at once.
    @Test func thePreviewsMemoryFollowsTheSetting() async {
        let megabyte = 1 << 20
        let more = [2, 8, 16, 32, 128].map {
            ThumbnailStore.previewMemoryLimit(physicalMemory: UInt64($0) << 30, memory: .more)
        }
        #expect(more == [128, 512, 1024, 1024, 1024].map { $0 * megabyte })
        let standard = [2, 8, 16, 32, 128].map {
            ThumbnailStore.previewMemoryLimit(physicalMemory: UInt64($0) << 30, memory: .standard)
        }
        #expect(standard == [128, 256, 512, 1024, 1024].map { $0 * megabyte })
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        let listing = Listing()
        for name in ["a", "b", "c"] {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
            await idle(queue)
        }
        store.setMemoryLimit(2 * 4 * 4 * 4)
        #expect(store.memoryLimit == 2 * 4 * 4 * 4 && store.memoryUsed == 2 * 4 * 4 * 4)
        #expect(store.loadedPicture(forPath: "/a.png") == nil && store.loadedPicture(forPath: "/c.png") != nil)
    }

    /// A store with room for eight pictures of 4 by 4, keeping `folders` folders left; the folder's pictures loaded.
    private func storeKeeping(_ folders: Int) -> (ThumbnailStore, ScriptedProvider, ThumbnailLoadQueue, Listing) {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(
            provider: provider, queue: queue, memoryLimit: 8 * 4 * 4 * 4, pressure: MemoryPressure())
        store.foldersKept = folders
        return (store, provider, queue, Listing())
    }

    private func load(_ names: [String], in store: ThumbnailStore, _ queue: ThumbnailLoadQueue, _ listing: Listing)
        async
    {
        for name in names {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
            await idle(queue)
        }
    }

    // With More, the previews of a folder left are kept apart: the next folder's, however many, don't push them out,
    // and Back shows them without asking for them again. At Standard the next folder's push them out.
    @Test func aFolderLeftIsKeptForBack() async {
        for kept in [3, 0] {
            let (store, provider, queue, listing) = storeKeeping(kept)
            await load(["a1", "a2", "a3"], in: store, queue, listing)
            store.keepFolder("/a", ["/a1.png", "/a2.png", "/a3.png"].map(DiskPath.init))
            await load((1...8).map { "b\($0)" }, in: store, queue, listing)
            #expect(store.memoryUsed <= store.memoryLimit)
            let asked = provider.calls.count
            var answers: [ThumbnailPicture?] = []
            _ = store.load(path: "/a1.png", kind: .file, size: 512, listing: listing) { answers.append($0) }
            await idle(queue)
            // Kept, its picture is the first answer, at once.
            #expect((answers.first.flatMap { $0 } != nil) == (kept > 0), "\(kept)")
            #expect((provider.calls.count == asked) == (kept > 0), "\(kept)")
            if kept > 0 {
                // Five of the next folder's stayed beside the three kept, and the one shown again is among them.
                #expect(store.keptFolderPaths == [Set(["/a2.png", "/a3.png"].map(DiskPath.init))])
                #expect(store.memoryUsed == 8 * 4 * 4 * 4)
            }
        }
    }

    // The last three folders are kept, the oldest out first; they take half the memory at most, the previews shown
    // first; memory short or the view gone, they go with the rest.
    @Test func theLastThreeFoldersAreKeptInHalfTheMemory() async {
        let (store, _, queue, listing) = storeKeeping(3)
        for folder in ["a", "b", "c", "d"] {
            await load(["\(folder)1"], in: store, queue, listing)
            store.keepFolder(DiskPath("/\(folder)"), [DiskPath("/\(folder)1.png")])
        }
        #expect(store.keptFolderPaths == ["b", "c", "d"].map { [DiskPath("/\($0)1.png")] })
        // A folder of six, of which the other half of the memory, beside the three folders kept, held the last five:
        // the four that half the memory holds, the first of them; the oldest folders went for them.
        let six = (1...6).map { "e\($0)" }
        await load(six, in: store, queue, listing)
        store.keepFolder("/e", six.map { DiskPath("/\($0).png") })
        #expect(store.keptFolderPaths == [Set((2...5).map { DiskPath("/e\($0).png") })])
        #expect(store.loadedPicture(forPath: "/e6.png") != nil && store.loadedPicture(forPath: "/e1.png") == nil)
        // Fewer kept: the oldest go at once.
        await load(["f1"], in: store, queue, listing)
        store.keepFolder("/f", [DiskPath("/f1.png")])
        store.foldersKept = 1
        #expect(store.keptFolderPaths == [[DiskPath("/f1.png")]])
        store.dropCached()
        #expect(store.keptFolderPaths.isEmpty && store.memoryUsed == 0)
        store.foldersKept = 0
        await load(["g1"], in: store, queue, listing)
        store.keepFolder("/g", [DiskPath("/g1.png")])
        #expect(store.keptFolderPaths.isEmpty && store.loadedPicture(forPath: "/g1.png") != nil)
    }

    // A folder gone back into and left again takes the one place it had, with what was left of it and what was
    // shown again: Back to the folder before it still finds its pictures.
    @Test func aFolderLeftAgainTakesTheOnePlaceItHad() async {
        let (store, _, queue, listing) = storeKeeping(3)
        await load(["a1", "a2"], in: store, queue, listing)
        store.keepFolder("/a", ["/a1.png", "/a2.png"].map(DiskPath.init))
        await load(["b1", "b2"], in: store, queue, listing)
        store.keepFolder("/b", ["/b1.png", "/b2.png"].map(DiskPath.init))
        // Back into b, which shows b1 again, and out of it once more.
        await load(["b1"], in: store, queue, listing)
        store.keepFolder("/b", ["/b1.png", "/b2.png"].map(DiskPath.init))
        #expect(
            store.keptFolderPaths == [
                Set(["/a1.png", "/a2.png"].map(DiskPath.init)), Set(["/b1.png", "/b2.png"].map(DiskPath.init)),
            ])
        await load(["c1"], in: store, queue, listing)
        store.keepFolder("/c", [DiskPath("/c1.png")])
        await load(["d1"], in: store, queue, listing)
        store.keepFolder("/d", [DiskPath("/d1.png")])
        // Three folders kept: a, the oldest, went for d, and b is still there.
        #expect(store.keptFolderPaths.count == 3 && store.keptFolderPaths.first?.contains("/b1.png") == true)
    }

    // Told memory is short, the folders kept go first, then half of the rest.
    @Test func memoryPressureLetsTheFoldersKeptGoFirst() async {
        let pressure = MemoryPressure()
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 8 * 4 * 4 * 4, pressure: pressure)
        store.foldersKept = 3
        let listing = Listing()
        await load(["a1", "a2"], in: store, queue, listing)
        store.keepFolder("/a", ["/a1.png", "/a2.png"].map(DiskPath.init))
        await load(["b1", "b2", "b3", "b4"], in: store, queue, listing)
        pressure.tell(.warning)
        #expect(store.keptFolderPaths.isEmpty)
        #expect(store.memoryUsed == 2 * 4 * 4 * 4)
        #expect(store.loadedPicture(forPath: "/b4.png") != nil)
    }

    // A preview counts the bytes of its picture's rows, as its picture has them.
    @Test func aPreviewCountsTheBytesOfItsPicture() async throws {
        let image = try #require(
            CGContext(
                data: nil, width: 30, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue
            )?.makeImage())
        let made = ThumbnailPicture(cgImage: image, isOpaque: false)
        #expect(made.bytes == image.bytesPerRow * 20)
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: made) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: Listing()) { _ in }
        await idle(queue)
        #expect(store.memoryUsed == image.bytesPerRow * 20)
    }

    // The store keeps each preview's color apart from it: after the previews are let go, the color is still there.
    @Test func theStoreKeepsAPreviewsColorAfterThePreviewGoes() async throws {
        let color = PictureColor(red: 10, green: 20, blue: 30)
        let made = ThumbnailPicture(
            image: NSImage(size: NSSize(width: 4, height: 4)), isOpaque: true, averageColor: color)
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: made) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        #expect(store.averageColor(forPath: "/a.png") == nil)
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: Listing()) { _ in }
        await idle(queue)
        #expect(store.averageColor(forPath: "/a.png") == color)
        store.dropCached()
        #expect(store.loadedPicture(forPath: "/a.png") == nil)
        #expect(store.averageColor(forPath: "/a.png") == color)
        store.reset()
        #expect(store.averageColor(forPath: "/a.png") == nil)
    }

    // The Icons view's previews may take a sixty-fourth of a Mac's memory, from 128 to 512 MB; the Previews view's a
    // thirty-second, from 128 MB to 1 GB, at Standard.
    @Test func eachViewsPreviewsTakeAShareOfTheMacsMemory() {
        let megabyte = 1 << 20
        let icons = [8, 16, 32, 64, 128].map { ThumbnailStore.iconMemoryLimit(physicalMemory: UInt64($0) << 30) }
        #expect(icons == [128, 256, 512, 512, 512].map { $0 * megabyte })
        let previews = [2, 8, 16, 32, 128].map { ThumbnailStore.previewMemoryLimit(physicalMemory: UInt64($0) << 30) }
        #expect(previews == [128, 256, 512, 1024, 1024].map { $0 * megabyte })
    }

    // Let go of once no pane shows them, every preview kept goes at once; a load under way still answers.
    @Test func droppingTheCacheLetsGoOfEveryPreview() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        let listing = Listing()
        for name in ["a", "b"] {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
        }
        await idle(queue)
        #expect(store.count == 2 && store.memoryUsed > 0)
        store.dropCached()
        #expect(store.count == 0 && store.memoryUsed == 0)
        let receiver = Receiver()
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: listing) { receiver.answers.append($0) }
        await idle(queue)
        #expect(receiver.last != nil && store.count == 1)
    }

    // While a larger preview is made, a smaller one kept shows in its place, unless the asker takes none that small:
    // the Info panel's large icon keeps its icon rather than a 64-pixel preview scaled up.
    @Test func aStandInTooSmallForTheAskerIsNotGiven() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        store.load(path: "/p/a.png", kind: .file, size: 64, listing: listing) { _ in }
        await idle(queue)
        var answers: [ThumbnailPicture?] = []
        store.load(path: "/p/a.png", kind: .file, size: 256, listing: listing, standInAtLeast: 128) {
            answers.append($0)
        }
        #expect(answers.isEmpty)
        await idle(queue)
        #expect(answers.count == 1 && answers[0] != nil)

        // With no floor, the 64-pixel one is given at once, as before.
        let other = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        other.load(path: "/p/b.png", kind: .file, size: 64, listing: listing) { _ in }
        await idle(queue)
        var given: [ThumbnailPicture?] = []
        other.load(path: "/p/b.png", kind: .file, size: 256, listing: listing) { given.append($0) }
        #expect(given.count == 1 && given[0] != nil)
        await idle(queue)
    }

    // A preview made again at a larger size takes the smaller one's place in the count of memory too.
    @Test func aLargerPreviewOfTheSameFileCountsOnce() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "1", unchanged: false, picture: picture(side: call.size == 256 ? 4 : 8))
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        let listing = Listing()
        _ = store.load(path: "/a.png", kind: .file, size: 256, listing: listing) { _ in }
        await idle(queue)
        #expect(store.memoryUsed == 4 * 4 * 4)
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: listing) { _ in }
        await idle(queue)
        #expect(store.count == 1)
        #expect(store.memoryUsed == 8 * 8 * 4)
        // Asked for at the smaller size again: the larger one serves, counted once.
        _ = store.load(path: "/a.png", kind: .file, size: 256, listing: listing) { _ in }
        await idle(queue)
        #expect(store.count == 1 && store.memoryUsed == 8 * 8 * 4)
    }

    // The answer that a file has no preview takes no picture's place: such answers are kept apart, the oldest let go
    // past their own count, and every picture stays within the budget.
    @Test func answersOfNoPreviewAreKeptApartAndCounted() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "1", unchanged: false, picture: call.path.hasPrefix("/none") ? nil : picture())
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(
            provider: provider, queue: queue, memoryLimit: 2 * 4 * 4 * 4, noPreviewLimit: 2, pressure: MemoryPressure())
        let listing = Listing()
        for name in ["a", "b", "none1", "none2", "none3"] {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
            await idle(queue)
        }
        #expect(store.loadedPicture(forPath: "/a.png") != nil && store.loadedPicture(forPath: "/b.png") != nil)
        #expect(!store.isKept(path: "/none1.png") && store.isKept(path: "/none3.png"))
        #expect(store.count == 4 && store.memoryUsed == 2 * 4 * 4 * 4)
    }

    // Short of memory, a store gives back half of what its pictures take, and the oldest half of the answers that a
    // file has none; very short, every picture.
    @Test func memoryPressureGivesBackHalfOrEveryPicture() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "1", unchanged: false, picture: call.path.hasPrefix("/none") ? nil : picture())
        }
        let queue = ThumbnailLoadQueue()
        let pressure = MemoryPressure()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: pressure)
        let listing = Listing()
        for name in ["a", "b", "c", "d", "none1", "none2"] {
            _ = store.load(path: "/\(name).png", kind: .file, size: 512, listing: listing) { _ in }
            await idle(queue)
        }
        pressure.tell(.warning)
        #expect(store.memoryUsed == 2 * 4 * 4 * 4)
        #expect(store.loadedPicture(forPath: "/a.png") == nil && store.loadedPicture(forPath: "/d.png") != nil)
        #expect(!store.isKept(path: "/none1.png") && store.isKept(path: "/none2.png"))
        pressure.tell(.critical)
        #expect(store.memoryUsed == 0 && store.count == 0)
    }

    // Every preview let go while one is being checked against its file, which is as it was: the check gives the
    // picture it began with, kept and counted again, once.
    @Test func aCheckUnderWayWhenThePreviewsAreLetGoKeepsItsPicture() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, memoryLimit: 1 << 20, pressure: MemoryPressure())
        let first = picture()
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: Listing()) { _ in }
        await pollUntil { provider.calls.count == 1 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: first))
        await idle(queue)
        #expect(store.memoryUsed == 4 * 4 * 4)
        // Another reading of the folder checks it again.
        let receiver = Receiver()
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: Listing()) { receiver.answers.append($0) }
        await pollUntil { provider.calls.count == 2 }
        #expect(provider.calls.last?.knownVersion == "1")
        store.dropCached()
        #expect(store.count == 0 && store.memoryUsed == 0)
        provider.release(ThumbnailResponse(version: "1", unchanged: true, picture: nil))
        await idle(queue)
        #expect(receiver.last?.image === first.image)
        #expect(store.count == 1 && store.memoryUsed == 4 * 4 * 4)
        #expect(store.loadedPicture(forPath: "/a.png")?.image === first.image)
    }

    // A preview cached too small is given at once and made again at the larger size, the file being as it was; one
    // cached large enough serves a smaller size without asking again.
    @Test func aPreviewTooSmallIsMadeAgainAtTheLargerSize() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "10:20", unchanged: false, picture: picture())
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let path = "/Users/demo/photo.jpeg"
        _ = store.load(path: DiskPath(path), kind: .file, size: 128, listing: listing) { _ in }
        await idle(queue)
        let larger = Receiver()
        _ = store.load(path: DiskPath(path), kind: .file, size: 256, listing: listing) { larger.answers.append($0) }
        #expect(larger.answers.count == 1 && larger.last != nil)
        await idle(queue)
        #expect(
            provider.calls == [
                ScriptedProvider.Call(path: path, size: 128, knownVersion: nil),
                ScriptedProvider.Call(path: path, size: 256, knownVersion: nil),
            ])
        _ = store.load(path: DiskPath(path), kind: .file, size: 128, listing: listing) { _ in }
        await idle(queue)
        #expect(provider.calls.count == 2)
    }

    // No picture comes at the larger size of a file that is as it was: the smaller one stays, and is not asked for
    // again at that size.
    @Test func aLargerSizeWithNoPictureKeepsTheSmallerPreview() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "10:20", unchanged: false, picture: call.size > 128 ? nil : picture())
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let path = "/Users/demo/photo.jpeg"
        _ = store.load(path: DiskPath(path), kind: .file, size: 128, listing: listing) { _ in }
        await idle(queue)
        let larger = Receiver()
        _ = store.load(path: DiskPath(path), kind: .file, size: 4096, listing: listing) { larger.answers.append($0) }
        await idle(queue)
        #expect(larger.answers.count == 2 && larger.last != nil)
        #expect(store.loadedPicture(forPath: DiskPath(path)) != nil)
        _ = store.load(path: DiskPath(path), kind: .file, size: 4096, listing: listing) { _ in }
        await idle(queue)
        #expect(provider.calls.count == 2)
    }

    // The Previews view filling a large screen got no picture; with more, smaller previews in the pane the file is
    // asked for again and shows. No picture at a small size is not asked for again at a larger one.
    @Test func aFileWithNoPictureAtALargeSizeIsAskedForAgainAtASmallerOne() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "10:20", unchanged: false, picture: call.size > 1024 ? nil : picture())
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let path = "/Users/demo/clip.mov"
        _ = store.load(path: DiskPath(path), kind: .file, size: 4096, listing: listing) { _ in }
        await idle(queue)
        #expect(store.loadedPicture(forPath: DiskPath(path)) == nil)
        let smaller = Receiver()
        _ = store.load(path: DiskPath(path), kind: .file, size: 768, listing: listing) { smaller.answers.append($0) }
        await idle(queue)
        #expect(smaller.answers.count == 2 && smaller.last != nil)
        #expect(provider.calls.map(\.size) == [4096, 768])

        let none = ScriptedProvider { _ in ThumbnailResponse(version: "10:20", unchanged: false, picture: nil) }
        let other = ThumbnailStore(provider: none, queue: queue, pressure: MemoryPressure())
        _ = other.load(path: DiskPath(path), kind: .file, size: 256, listing: listing) { _ in }
        await idle(queue)
        _ = other.load(path: DiskPath(path), kind: .file, size: 4096, listing: listing) { _ in }
        await idle(queue)
        #expect(none.calls.map(\.size) == [256])
    }

    // Two loads of one file at different sizes, the larger ending first: the smaller one's picture never takes the
    // larger one's place.
    @Test func neverReplacesALargerPreviewWithASmallerOne() async {
        let provider = SizedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let path = "/Users/demo/photo.jpeg"
        let small = Receiver()
        _ = store.load(path: DiskPath(path), kind: .file, size: 128, listing: listing) { small.answers.append($0) }
        _ = store.load(path: DiskPath(path), kind: .file, size: 256, listing: listing) { _ in }
        await pollUntil { provider.waitingSizes == [128, 256] }
        let large = picture()
        provider.release(size: 256, ThumbnailResponse(version: "10:20", unchanged: false, picture: large))
        await pollUntil { provider.waitingSizes == [128] && store.loadedPicture(forPath: DiskPath(path)) != nil }
        provider.release(size: 128, ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(store.loadedPicture(forPath: DiskPath(path))?.image === large.image)
        // The smaller load is given the larger picture, and nothing is asked again at 256.
        #expect(small.last?.image === large.image)
        let again = Receiver()
        _ = store.load(path: DiskPath(path), kind: .file, size: 256, listing: listing) { again.answers.append($0) }
        #expect(again.answers.count == 1 && again.last?.image === large.image)
        #expect(provider.waitingSizes.isEmpty)
    }

    @Test func givesNothingUntilThePreviewArrivesThenThePreview() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let receiver = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: receiver)
        await pollUntil { provider.calls.count == 1 }

        #expect(provider.calls == [.init(path: "/Users/demo/photo.jpeg", size: 128, knownVersion: nil)])
        // The icon stays until the preview arrives.
        #expect(receiver.answers.count == 1 && receiver.last == nil)

        let delivered = picture()
        provider.release(ThumbnailResponse(version: "10:20", unchanged: false, picture: delivered))
        await idle(queue)
        #expect(receiver.last?.image === delivered.image)
    }

    @Test func keepsTheIconForAFileQuickLookHasNoPreviewFor() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "10:20", unchanged: false, picture: nil) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let receiver = Receiver()
        _ = request(store, "/Users/demo/archive.zip", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(receiver.answers.count == 2)
        #expect(receiver.last == nil)
        #expect(store.loadedPicture(forPath: "/Users/demo/archive.zip") == nil)
    }

    // A file in iCloud only, whose preview Quick Look couldn't make while offline, keeps its icon while it stays
    // there; downloaded (the same date and size), it is another version, and its preview is asked for again.
    @Test func aFileDownloadedFromICloudIsAskedForItsPreviewAgain() async {
        let downloaded = LockedValue(false)
        let rendered = LockedValue(0)
        let renderer = AnsweringRenderer { downloaded.value ? picture() : nil }
        renderer.onRender = { rendered.value += 1 }
        let service = FileThumbnailService(
            renderer: renderer, version: { _ in downloaded.value ? "10:20" : "10:20:cloud" })
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: service, queue: queue, pressure: MemoryPressure())
        let receiver = Receiver()
        _ = request(store, "/Users/demo/Cloud/photo.heic", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(receiver.last == nil && rendered.value == 1)

        // Still in iCloud only: the answer kept stands, and Quick Look isn't asked again.
        _ = request(store, "/Users/demo/Cloud/photo.heic", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(receiver.last == nil && rendered.value == 1)

        downloaded.value = true
        _ = request(store, "/Users/demo/Cloud/photo.heic", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(rendered.value == 2)
        #expect(receiver.last != nil)
    }

    @Test func tellsAPhotoFromAPictureWithTransparency() async {
        let provider = ScriptedProvider { call in
            ThumbnailResponse(version: "1:1", unchanged: false, picture: picture(opaque: call.path.hasSuffix(".jpeg")))
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let photo = Receiver()
        let page = Receiver()
        let listing = Listing()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: photo)
        _ = request(store, "/Users/demo/notes.txt", listing: listing, into: page)
        await idle(queue)
        // An opaque picture gets an outline; the other is a cut-out or a page
        // drawn with its own outline.
        #expect(photo.last?.isOpaque == true)
        #expect(page.last?.isOpaque == false)
    }

    @Test func asksForPreviewsOfFilesOnly() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        _ = request(store, "/Users/demo/Folder", kind: .directory, listing: listing, into: receiver)
        _ = request(store, "/Users/demo/Tool.app", kind: .bundle, listing: listing, into: receiver)
        _ = request(store, "/Users/demo/alias", kind: .symlinkDirectory, listing: listing, into: receiver)
        _ = request(store, "/Users/demo/other", kind: .other, listing: listing, into: receiver)
        _ = request(store, "/Users/demo/link.png", kind: .symlinkFile, listing: listing, into: receiver)
        await idle(queue)
        #expect(provider.calls.map(\.path) == ["/Users/demo/link.png"])
    }

    @Test func givesACachedPreviewAtOnceAndDoesNotAskAgainForTheSameListing() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "10:20", unchanged: false, picture: picture())
        }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let first = Receiver()
        let handle = request(store, "/Users/demo/photo.jpeg", listing: listing, into: first)
        await idle(queue)
        handle.cancel()

        // Scrolled away and back: the item is shown again while the folder is the same.
        let second = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: second)
        #expect(second.answers.count == 1 && second.last != nil)
        await idle(queue)
        #expect(provider.calls.count == 1)
    }

    @Test func checksACachedPreviewAgainstTheFileWhenTheFolderIsReadAgain() async {
        let responses = ResponseQueue([
            ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()),
            ThumbnailResponse(version: "10:20", unchanged: true, picture: nil),
            ThumbnailResponse(version: "11:25", unchanged: false, picture: picture()),
        ])
        let provider = ScriptedProvider { _ in responses.next() }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let receiver = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: receiver)
        await idle(queue)
        let original = receiver.last

        // Unchanged: the version held is sent along, and the preview stays.
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(provider.calls[1] == .init(path: "/Users/demo/photo.jpeg", size: 128, knownVersion: "10:20"))
        #expect(receiver.last?.image === original?.image)

        // Changed since: the new preview replaces the old one.
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: receiver)
        await idle(queue)
        #expect(provider.calls[2].knownVersion == "10:20")
        #expect(receiver.last?.image !== original?.image)
        #expect(store.loadedPicture(forPath: "/Users/demo/photo.jpeg")?.image === receiver.last?.image)
    }

    @Test func loadsAFewPreviewsAtATimeAndDropsQueuedOnesThatAreNoLongerShown() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        let names = (0..<6).map { "/Users/demo/photo-\($0).jpeg" }
        let handles = names.map { request(store, $0, listing: listing, into: receiver) }
        await pollUntil { provider.calls.count == 4 }
        #expect(provider.calls.count == 4)

        // The last item scrolls away before its turn; the fifth takes the next free slot.
        handles[5].cancel()
        provider.release(ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 5 }
        // The first four start together, in no fixed order; the fifth comes after them.
        #expect(Set(provider.calls.map(\.path)) == Set(names.prefix(5)))
        #expect(provider.calls.count == 5)
        #expect(provider.calls.last?.path == names[4])
        provider.release(ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()))
        await idle(queue)
    }

    @Test func aCancelledRequestStillRemembersWhatItLoaded() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let receiver = Receiver()
        let handle = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: receiver)
        await pollUntil { provider.calls.count == 1 }
        handle.cancel()
        provider.release(ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(receiver.answers.count == 1)
        #expect(store.loadedPicture(forPath: "/Users/demo/photo.jpeg") != nil)
    }

    // A load scrolled past once it started stops after the step under way and frees its place, so the next one starts;
    // it keeps nothing, and the file asked for again gets its preview.
    @Test func aLoadTakenBackOnceStartedStopsAndLetsTheNextOneStart() async {
        let renderer = SteppedRenderer(steps: 3)
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(
            provider: FileThumbnailService(renderer: renderer, version: { _ in "1:1" }), queue: queue,
            pressure: MemoryPressure())
        let listing = Listing()
        let passed = Receiver()
        let shown = Receiver()
        let handle = request(store, "/a.mov", listing: listing, into: passed)
        _ = request(store, "/b.mov", listing: listing, into: shown)
        await pollUntil { renderer.waiting == 1 }
        #expect(renderer.started == ["/a.mov"])
        handle.cancel()
        // It is told to stop once the main loop turns, in case its file is asked for again at once.
        await mainLoopTurn()
        renderer.step()
        await pollUntil { renderer.started.count == 2 }
        #expect(renderer.started == ["/a.mov", "/b.mov"])
        #expect(renderer.stopped == ["/a.mov"])
        #expect(queue.activeCount == 1 && queue.queuedCount == 0)
        func finish() async {
            for _ in 0..<3 {
                await pollUntil { renderer.waiting == 1 }
                renderer.step()
            }
            await idle(queue)
        }
        await finish()
        #expect(shown.last != nil)
        #expect(passed.answers.count == 1 && passed.last == nil)
        #expect(store.loadedPicture(forPath: "/a.mov") == nil)

        let back = Receiver()
        _ = request(store, "/a.mov", listing: listing, into: back)
        await finish()
        #expect(renderer.started == ["/a.mov", "/b.mov", "/a.mov"])
        #expect(back.last != nil)
        #expect(store.loadedPicture(forPath: "/a.mov") != nil)
    }

    // A pane that shows its items again (its folder read again while a download adds files to it, a step of a window
    // being resized) takes every request back and makes it again at once, for a new listing: the load under way goes
    // on and answers it, where it was stopped, its picture thrown away, and begun again each time, so a preview slow
    // to make never came while the folder kept changing. The file is then checked for the new listing.
    @Test func aLoadUnderWayAnswersTheSameFileAskedForAgainForANewListing() async {
        let renderer = SteppedRenderer(steps: 2)
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(
            provider: FileThumbnailService(renderer: renderer, version: { _ in "1:1" }), queue: queue,
            pressure: MemoryPressure())
        var handle = request(store, "/a.mov", listing: Listing(), into: Receiver())
        await pollUntil { renderer.waiting == 1 }
        var last = Receiver()
        // The folder is read again three times while the first step is under way.
        for _ in 0..<3 {
            handle.cancel()
            last = Receiver()
            handle = request(store, "/a.mov", listing: Listing(), into: last)
            await mainLoopTurn()
        }
        #expect(renderer.stopped.isEmpty)
        renderer.step()
        await pollUntil { renderer.waiting == 1 }
        renderer.step()
        await idle(queue)
        // Made once, never stopped, and given to the request that still waits.
        #expect(renderer.started == ["/a.mov"])
        #expect(renderer.stopped.isEmpty)
        #expect(last.last != nil)
        #expect(store.loadedPicture(forPath: "/a.mov") != nil)
        withExtendedLifetime(handle) {}
    }

    // The same of a preview asked for ahead of need: the next page's load goes on when the folder is read again.
    @Test func aLoadAheadUnderWayAnswersTheSameFileAskedForAheadForANewListing() async {
        let renderer = SteppedRenderer(steps: 2)
        let queue = ThumbnailLoadQueue(maxConcurrent: 2)
        let store = ThumbnailStore(
            provider: FileThumbnailService(renderer: renderer, version: { _ in "1:1" }), queue: queue,
            pressure: MemoryPressure())
        var handle = store.prefetch(path: "/a.mov", kind: .file, size: 256, listing: Listing())
        await pollUntil { renderer.waiting == 1 }
        for _ in 0..<3 {
            // The pane asks again for the folder as it is now, then takes the earlier request back.
            let again = store.prefetch(path: "/a.mov", kind: .file, size: 256, listing: Listing())
            handle.cancel()
            handle = again
            await mainLoopTurn()
        }
        renderer.step()
        await pollUntil { renderer.waiting == 1 }
        renderer.step()
        await idle(queue)
        #expect(renderer.started == ["/a.mov"])
        #expect(renderer.stopped.isEmpty)
        #expect(store.loadedPicture(forPath: "/a.mov") != nil)
        withExtendedLifetime(handle) {}
    }

    // What was taken back and not asked for again does stop, a turn of the main loop later.
    @Test func aLoadTakenBackAndNotAskedForAgainStopsOnceTheMainLoopTurns() async {
        let renderer = SteppedRenderer(steps: 2)
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(
            provider: FileThumbnailService(renderer: renderer, version: { _ in "1:1" }), queue: queue,
            pressure: MemoryPressure())
        let handle = request(store, "/a.mov", listing: Listing(), into: Receiver())
        await pollUntil { renderer.waiting == 1 }
        handle.cancel()
        await mainLoopTurn()
        renderer.step()
        await idle(queue)
        #expect(renderer.stopped == ["/a.mov"])
        #expect(store.loadedPicture(forPath: "/a.mov") == nil)
    }

    // A file changed while its preview was being made is not answered by that load for a later listing: it is read
    // again. The first request, whose answer the change came under, is checked again for it too.
    @Test func aLoadOfAFileSinceChangedDoesntAnswerALaterListing() async throws {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: Receiver())
        await pollUntil { provider.calls.count == 1 }
        store.markChanged(["/Users/demo/photo.jpeg"])
        let later = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: Listing(), into: later)
        // A load of its own waits its turn, rather than this request waiting on the first.
        #expect(queue.queuedCount == 1)
        provider.release(ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 2 }
        await pollUntil { queue.queuedCount == 0 && queue.activeCount == 1 }
        provider.release(ThumbnailResponse(version: "2:2", unchanged: false, picture: picture()))
        // The first request's check, of the file as the later read found it.
        await pollUntil { provider.calls.count == 3 }
        try #require(provider.calls.count == 3)
        #expect(provider.calls[2].knownVersion == "2:2")
        provider.release(ThumbnailResponse(version: "2:2", unchanged: true, picture: nil))
        await idle(queue)
        #expect(later.last != nil)
    }

    // A file on a disk that stopped answering never comes back from being read, whatever it is told: a while after it
    // was told to stop its place goes to the next preview, so a few such files don't keep every folder's previews
    // waiting. Its work, when it does return, takes nothing back.
    @Test func aLoadToldToStopThatDoesntReturnGivesUpItsPlace() async {
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        queue.abandonAfter = 0.05
        let hung = DispatchSemaphore(value: 0)
        let started = Receiver()
        let handle = queue.enqueue {
            started.answers.append(nil)
            // Deaf to its task being cancelled, as a read of the disk is.
            await withCheckedContinuation { continuation in
                DispatchQueue.global().async {
                    hung.wait()
                    continuation.resume()
                }
            }
        }
        var ran = false
        queue.enqueue { ran = true }
        await pollUntil { started.answers.count == 1 }
        #expect(!ran && queue.activeCount == 1 && queue.queuedCount == 1)
        handle.cancel()
        await pollUntil { ran }
        #expect(queue.abandonedCount == 1)
        await pollUntil { queue.activeCount == 0 }
        // The disk gives up at last: nothing is counted twice.
        hung.signal()
        await pollUntil { queue.abandonedCount == 0 }
        #expect(queue.activeCount == 0 && queue.queuedCount == 0)
        var again = false
        queue.enqueue { again = true }
        await pollUntil { again }
    }

    // An edit changes nothing a listing shows: a file named as changed is checked again in the same listing, and gets
    // its new preview. One not named is not asked again.
    @Test func aFileNamedAsChangedIsCheckedAgainInTheSameListing() async throws {
        let responses = ResponseQueue([
            ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()),
            ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()),
            ThumbnailResponse(version: "11:20", unchanged: false, picture: picture()),
        ])
        let provider = ScriptedProvider { _ in responses.next() }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let edited = Receiver()
        let other = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: edited)
        _ = request(store, "/Users/demo/other.jpeg", listing: listing, into: other)
        await idle(queue)
        let original = edited.last

        store.markChanged(["/Users/demo/photo.jpeg"])
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: edited)
        _ = request(store, "/Users/demo/other.jpeg", listing: listing, into: other)
        // The picture kept shows until the new one comes.
        #expect(edited.last?.image === original?.image)
        await idle(queue)
        try #require(provider.calls.count == 3)
        #expect(provider.calls[2] == .init(path: "/Users/demo/photo.jpeg", size: 128, knownVersion: "10:20"))
        #expect(edited.last != nil && edited.last?.image !== original?.image)

        // Checked once: asked again in the same listing, it is not checked again.
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: edited)
        await idle(queue)
        #expect(provider.calls.count == 3)
    }

    // A file named as changed that is as it was is only looked at: Quick Look is not asked for its picture again.
    @Test func aFileNamedAsChangedThatIsAsItWasIsNotDrawnAgain() async {
        let renderer = CountingRenderer()
        let store = ThumbnailStore(
            provider: FileThumbnailService(renderer: renderer, version: { _ in "10:20" }), queue: ThumbnailLoadQueue(),
            pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: receiver)
        await pollUntil { receiver.last != nil }
        let original = receiver.last

        store.markChanged(["/Users/demo/photo.jpeg"])
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: receiver)
        await pollUntil { receiver.answers.count == 3 }
        #expect(receiver.last?.image === original?.image)
        #expect(renderer.count == 1)
    }

    // Changes not named one by one (events lost, too many at once) have every preview checked again.
    @Test func anyFileMayHaveChangedChecksEveryPreviewAgain() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        let paths = ["/Users/demo/a.png", "/Users/demo/b.png"]
        for path in paths { _ = request(store, path, listing: listing, into: receiver) }
        await idle(queue)

        store.markChanged(nil)
        for path in paths { _ = request(store, path, listing: listing, into: receiver) }
        await idle(queue)
        #expect(provider.calls.count == 4)
        #expect(provider.calls.suffix(2).allSatisfy { $0.knownVersion == "1:1" })
    }

    // A file named as changed while its preview was being made may have changed after it was read: the preview is
    // given, then checked again for the same request; found as it was, it is kept, and asked for again it answers at
    // once.
    @Test func aLoadUnderWayWhenItsFileChangesIsCheckedAgain() async throws {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: receiver)
        await pollUntil { provider.calls.count == 1 }
        store.markChanged(["/Users/demo/photo.jpeg"])
        provider.release(ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 2 }
        try #require(provider.calls.count == 2)
        #expect(receiver.last != nil)
        #expect(provider.calls[1].knownVersion == "10:20")
        provider.release(ThumbnailResponse(version: "10:20", unchanged: true, picture: nil))
        await idle(queue)

        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: receiver)
        await idle(queue)
        #expect(provider.calls.count == 2)
        #expect(receiver.last != nil)
    }

    // Of two loads of one file, the one asked for later read the file later: the earlier one ending last never puts
    // its older picture in its place.
    @Test func anEarlierLoadEndingLastNeverReplacesALaterOne() async {
        let provider = OrderedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let first = Receiver()
        let second = Receiver()
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: first)
        await pollUntil { provider.waitingCount == 1 }
        store.markChanged(["/Users/demo/photo.jpeg"])
        _ = request(store, "/Users/demo/photo.jpeg", listing: listing, into: second)
        await pollUntil { provider.waitingCount == 2 }

        let newer = picture()
        provider.release(1, ThumbnailResponse(version: "11:20", unchanged: false, picture: newer))
        await pollUntil { second.last != nil }
        provider.release(0, ThumbnailResponse(version: "10:20", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(store.loadedPicture(forPath: "/Users/demo/photo.jpeg")?.image === newer.image)
        #expect(first.last?.image === newer.image)
    }

    // MARK: Loads shared, and asked for ahead of need

    // A second request for a file being loaded, at no larger size and for the same reading of the folder, waits for
    // that load: Quick Look is asked once, and both are answered. One at a larger size asks again.
    @Test func aRequestForAFileBeingLoadedWaitsForThatLoad() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue()
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let first = Receiver()
        let second = Receiver()
        _ = store.load(path: "/a.png", kind: .file, size: 512, listing: listing) { first.answers.append($0) }
        _ = store.load(path: "/a.png", kind: .file, size: 256, listing: listing) { second.answers.append($0) }
        await pollUntil { provider.calls.count == 1 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(provider.calls.count == 1)
        #expect(first.last != nil && second.last?.image === first.last?.image)

        _ = store.load(path: "/b.png", kind: .file, size: 256, listing: listing) { _ in }
        _ = store.load(path: "/b.png", kind: .file, size: 512, listing: listing) { _ in }
        await pollUntil { provider.calls.count == 3 }
        // The two run at once, in no fixed order.
        #expect(provider.calls.suffix(2).map(\.size).sorted() == [256, 512])
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
    }

    // A load several wait for stays in the queue until the last of them takes its request back.
    @Test func aSharedLoadLeavesTheQueueOnceNoOneWaitsForIt() async {
        let provider = ScriptedProvider()
        // One load at a time: the second file's waits in the queue.
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        _ = store.load(path: "/a.png", kind: .file, size: 256, listing: listing) { _ in }
        let shown = Receiver()
        let one = store.load(path: "/b.png", kind: .file, size: 256, listing: listing) { _ in }
        _ = store.load(path: "/b.png", kind: .file, size: 256, listing: listing) { shown.answers.append($0) }
        await pollUntil { provider.calls.count == 1 }
        #expect(queue.queuedCount == 1)
        one.cancel()
        #expect(queue.queuedCount == 1)
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 2 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(shown.last != nil)

        _ = store.load(path: "/c.png", kind: .file, size: 256, listing: listing) { _ in }
        let first = store.load(path: "/d.png", kind: .file, size: 256, listing: listing) { _ in }
        let second = store.load(path: "/d.png", kind: .file, size: 256, listing: listing) { _ in }
        await pollUntil { provider.calls.count == 3 }
        first.cancel()
        second.cancel()
        #expect(queue.queuedCount == 0)
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(provider.calls.count == 3)
        // Taken back before it started, it is asked for anew.
        _ = store.load(path: "/d.png", kind: .file, size: 256, listing: listing) { _ in }
        await pollUntil { provider.calls.count == 4 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
    }

    // Previews asked for ahead of need wait behind every one wanted now and leave a load free for one, and the
    // preview is kept for when it is wanted; one wanted now while it waits moves up and is not asked again.
    @Test func aPrefetchWaitsBehindPreviewsWantedNow() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: 2)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        for name in ["n1", "n2", "n3"] {
            store.prefetch(path: "/\(name).png", kind: .file, size: 256, listing: listing)
        }
        // One load is left free: one of those ahead of need starts.
        await pollUntil { provider.calls.count == 1 }
        #expect(queue.activeCount == 1 && queue.queuedAheadCount == 2)
        let now = Receiver()
        _ = store.load(path: "/shown.png", kind: .file, size: 256, listing: listing) { now.answers.append($0) }
        await pollUntil { provider.calls.count == 2 }
        #expect(provider.calls.map(\.path) == ["/n1.png", "/shown.png"])
        // The third one ahead of need is wanted now: it goes before the second.
        let wanted = Receiver()
        _ = store.load(path: "/n3.png", kind: .file, size: 256, listing: listing) { wanted.answers.append($0) }
        #expect(queue.queuedAheadCount == 1 && queue.queuedCount == 2)
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 3 }
        #expect(provider.calls.last?.path == "/n3.png")
        // The second one ahead of need starts once nothing else runs.
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await pollUntil { provider.calls.count == 4 }
        await pollUntil { queue.activeCount == 1 && queue.queuedCount == 0 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: picture()))
        await idle(queue)
        #expect(provider.calls.map(\.path).sorted() == ["/n1.png", "/n2.png", "/n3.png", "/shown.png"])
        #expect(now.last != nil && wanted.last != nil)
        // What was asked for ahead of need is given at once and not asked again.
        let later = Receiver()
        _ = store.load(path: "/n2.png", kind: .file, size: 256, listing: listing) { later.answers.append($0) }
        #expect(later.answers.count == 1 && later.last != nil)
        #expect(provider.calls.count == 4)
    }

    // A preview wanted now whose item leaves the screen, still made (the page above after a Page Down), waits behind
    // those on screen, and moves up again once back on screen. A load shared with a prefetch of the page ahead goes
    // behind once the request wanted now is taken back.
    @Test func aPreviewOffScreenWaitsBehindThoseOnScreen() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let done = ThumbnailResponse(version: "1", unchanged: false, picture: picture())
        _ = store.load(path: "/busy.png", kind: .file, size: 256, listing: listing) { _ in }
        await pollUntil { provider.calls.count == 1 }
        let above = store.load(path: "/above.png", kind: .file, size: 256, listing: listing) { _ in }
        _ = store.load(path: "/shown.png", kind: .file, size: 256, listing: listing) { _ in }
        #expect(queue.queuedCount == 2 && queue.queuedAheadCount == 0)
        above.setAhead(true)
        #expect(queue.queuedCount == 2 && queue.queuedAheadCount == 1)
        provider.release(done)
        await pollUntil { provider.calls.count == 2 }
        #expect(provider.calls.last?.path == "/shown.png")
        // Back on screen: wanted now again, before one asked for after it.
        above.setAhead(false)
        _ = store.load(path: "/next.png", kind: .file, size: 256, listing: listing) { _ in }
        #expect(queue.queuedAheadCount == 0)
        provider.release(done)
        await pollUntil { provider.calls.count == 3 }
        #expect(provider.calls.last?.path == "/above.png")
        provider.release(done)
        await pollUntil { provider.calls.count == 4 }
        #expect(provider.calls.last?.path == "/next.png")

        // The page ahead asked for, then its item made on screen and reused for another file.
        store.prefetch(path: "/near.png", kind: .file, size: 256, listing: listing)
        let item = store.load(path: "/near.png", kind: .file, size: 256, listing: listing) { _ in }
        #expect(queue.queuedCount == 1 && queue.queuedAheadCount == 0)
        item.cancel()
        #expect(queue.queuedCount == 1 && queue.queuedAheadCount == 1)
        provider.release(done)
        await pollUntil { provider.calls.count == 5 }
        provider.release(done)
        await idle(queue)
        #expect(provider.calls.map(\.path) == ["/busy.png", "/shown.png", "/above.png", "/next.png", "/near.png"])
    }

    // The most recently used previews stay within the budget, however many are asked for: those first asked for go.
    @Test func keepsTheMostRecentlyUsedWithinTheBudget() async {
        let provider = ScriptedProvider { _ in ThumbnailResponse(version: "1:1", unchanged: false, picture: picture()) }
        let queue = ThumbnailLoadQueue()
        // Room for 50 pictures of 4 by 4 pixels.
        let store = ThumbnailStore(
            provider: provider, queue: queue, memoryLimit: 50 * 4 * 4 * 4, pressure: MemoryPressure())
        let listing = Listing()
        let receiver = Receiver()
        // One at a time: the queue loads several at once, and under load they can arrive in another order than asked,
        // which would make another than the first the least recently used.
        for index in 0...50 {
            _ = request(store, "/p/\(index).png", listing: listing, into: receiver)
            await idle(queue)
        }
        let paths = (0...50).map { "/p/\($0).png" }
        #expect(paths.filter { store.loadedPicture(forPath: DiskPath($0)) != nil }.count == 50)
        #expect(store.loadedPicture(forPath: "/p/0.png") == nil)
        store.reset()
        #expect(paths.allSatisfy { store.loadedPicture(forPath: DiskPath($0)) == nil })
    }

    // Thousands of previews asked for at once, as the pages above and below a screen of the Icons view at 32 points
    // are in a large window, cost the main thread little each, however many are still loading: the list of loads under
    // way isn't gone through again for each one asked (3,000 held the main thread for about a second). They are asked
    // for ahead of need, which goes to the end of the queue at once, so that only the store's own cost is measured.
    @Test func thousandsAskedAtOnceCostLittleEach() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: ThumbnailLoadQueue.iconLoads)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let paths = (0..<3000).map { "/many/\($0).png" }
        let (handles, seconds) = CPUTime.measureThread {
            paths.map { store.prefetch(path: DiskPath($0), kind: .file, size: 64, listing: listing) }
        }
        #expect(seconds < 0.1, "3,000 previews asked for took \(seconds) s of the main thread")
        #expect(paths.allSatisfy { store.wasAsked(path: DiskPath($0)) })
        for handle in handles { handle.cancel() }
        await pollUntil { provider.calls.count == ThumbnailLoadQueue.iconLoads - 1 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: nil))
        await idle(queue)
    }

    // Thousands of previews wanted now, asked for at once while others wait ahead of need, cost the main thread little
    // each too: each goes into the queue before those ahead without the queue being gone through for it (3,000 held the
    // main thread for a quarter of a second).
    @Test func thousandsWantedNowAtOnceCostLittleEach() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: ThumbnailLoadQueue.iconLoads)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let ahead = (0..<100).map { store.prefetch(path: "/ahead/\($0).png", kind: .file, size: 64, listing: listing) }
        let paths = (0..<3000).map { "/now/\($0).png" }
        let (handles, seconds) = CPUTime.measureThread {
            paths.map { store.load(path: DiskPath($0), kind: .file, size: 64, listing: listing) { _ in } }
        }
        #expect(seconds < 0.1, "3,000 previews wanted now took \(seconds) s of the main thread")
        // Those ahead that hadn't started still wait behind every one wanted now.
        #expect(queue.queuedAheadCount == 100 - (ThumbnailLoadQueue.iconLoads - 1))
        #expect(queue.queuedCount == 3000 - 1 + queue.queuedAheadCount)
        for handle in ahead + handles { handle.cancel() }
        #expect(queue.queuedCount == 0 && queue.queuedAheadCount == 0)
        await pollUntil { provider.calls.count == ThumbnailLoadQueue.iconLoads }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: nil))
        await idle(queue)
    }

    // Loads taken back before they started are forgotten in time: once more than 500 files have loads listed, the
    // files of those taken back are no longer said to have been asked for, and those of the loads under way still are.
    @Test func loadsTakenBackBeforeStartingAreForgotten() async {
        let provider = ScriptedProvider()
        let queue = ThumbnailLoadQueue(maxConcurrent: 1)
        let store = ThumbnailStore(provider: provider, queue: queue, pressure: MemoryPressure())
        let listing = Listing()
        let first = request(store, "/first.png", listing: listing, into: Receiver())
        let dropped = (0..<600).map { request(store, "/dropped/\($0).png", listing: listing, into: Receiver()) }
        for handle in dropped { handle.cancel() }
        #expect(queue.queuedCount == 0)
        for index in 0..<600 { _ = request(store, "/kept/\(index).png", listing: listing, into: Receiver()) }
        #expect(!store.wasAsked(path: "/dropped/0.png"))
        #expect(store.wasAsked(path: "/first.png") && store.wasAsked(path: "/kept/599.png"))
        first.cancel()
        store.reset()
        await pollUntil { provider.calls.count == 1 }
        provider.release(ThumbnailResponse(version: "1", unchanged: false, picture: nil))
        await idle(queue)
    }
}

private final class ResponseQueue: @unchecked Sendable {
    private let lock = NSLock()
    private var remaining: [ThumbnailResponse]

    init(_ responses: [ThumbnailResponse]) {
        remaining = responses
    }

    func next() -> ThumbnailResponse {
        lock.lock()
        defer { lock.unlock() }
        return remaining.isEmpty
            ? ThumbnailResponse(version: nil, unchanged: false, picture: nil) : remaining.removeFirst()
    }
}

/// A renderer that makes each picture in `steps` steps, each waiting for the test, and stops after a step once its task
/// is cancelled.
private final class SteppedRenderer: ThumbnailRendering, @unchecked Sendable {
    private let lock = NSLock()
    private var continuations: [CheckedContinuation<Void, Never>] = []
    private var startedPaths: [String] = []
    private var stoppedPaths: [String] = []
    private let steps: Int

    init(steps: Int) {
        self.steps = steps
    }

    var waiting: Int { lock.withLock { continuations.count } }
    var started: [String] { lock.withLock { startedPaths } }
    var stopped: [String] { lock.withLock { stoppedPaths } }

    func renderThumbnail(path: DiskPath, size: Int) async -> ThumbnailPicture? {
        lock.withLock { startedPaths.append(path.string) }
        for _ in 0..<steps {
            await withCheckedContinuation { continuation in
                lock.withLock { continuations.append(continuation) }
            }
            if Task.isCancelled {
                lock.withLock { stoppedPaths.append(path.string) }
                return nil
            }
        }
        return picture()
    }

    /// Lets the steps waiting go on.
    func step() {
        let going = lock.withLock {
            let going = continuations
            continuations = []
            return going
        }
        for continuation in going { continuation.resume() }
    }
}

/// A renderer that counts the pictures it is asked for.
private final class CountingRenderer: ThumbnailRendering, @unchecked Sendable {
    private let lock = NSLock()
    private var calls = 0

    var count: Int { lock.withLock { calls } }

    func renderThumbnail(path: DiskPath, size: Int) async -> ThumbnailPicture? {
        lock.withLock { calls += 1 }
        return picture()
    }
}

/// A provider whose calls wait until the test answers each one, by the order they were made in.
private final class OrderedProvider: ThumbnailProviding, @unchecked Sendable {
    private let lock = NSLock()
    private var waiting: [Int: CheckedContinuation<ThumbnailResponse, Never>] = [:]
    private var made = 0

    var waitingCount: Int { lock.withLock { waiting.count } }

    func response(path: DiskPath, size: Int, knownVersion: String?) async -> ThumbnailResponse {
        await withCheckedContinuation { continuation in
            lock.withLock {
                waiting[made] = continuation
                made += 1
            }
        }
    }

    func release(_ index: Int, _ response: ThumbnailResponse) {
        let continuation = lock.withLock { waiting.removeValue(forKey: index) }
        continuation?.resume(returning: response)
    }
}

/// A renderer that answers with `answer` and says each time it is asked.
private final class AnsweringRenderer: ThumbnailRendering, @unchecked Sendable {
    private let answer: @Sendable () -> ThumbnailPicture?
    var onRender: @Sendable () -> Void = {}

    init(answer: @escaping @Sendable () -> ThumbnailPicture?) {
        self.answer = answer
    }

    func renderThumbnail(path: DiskPath, size: Int) async -> ThumbnailPicture? {
        onRender()
        return answer()
    }
}
