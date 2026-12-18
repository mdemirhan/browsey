// Reading the facts of a folder's pictures ahead: a list read in its order and told in batches, the files in view
// told at once and read before the rest, a new list in the place of the old, stop, pause, a file in iCloud only
// read again, a file changed since it was read read again, and two readers, RAWs read by both
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct PreviewFactsReadingTests {
    /// Stands for the reads of the files: notes each path read, can be held at some, finds what `found` says, and
    /// counts the most read at once, and the most RAWs.
    private final class Reads: @unchecked Sendable {
        private let lock = NSLock()
        private var paths: [String] = []
        private var held: Set<String> = []
        private var heldOnce: Set<String> = []
        private let release = DispatchSemaphore(value: 0)
        private var reading = 0
        private var readingRaws = 0
        private var mostAtOnce = 0
        private var mostRawsAtOnce = 0
        var found: @Sendable (String) -> PreviewFacts.Found = { _ in .facts(PreviewFacts(width: 3, height: 2)) }
        var delay: TimeInterval = 0

        var read: [String] { lock.withLock { paths } }
        var inFlight: Int { lock.withLock { reading } }
        /// The most files read at once, and the most RAWs.
        var most: (all: Int, raws: Int) { lock.withLock { (mostAtOnce, mostRawsAtOnce) } }

        /// The read of `path` waits until `letGo`, one held read let go each time.
        func hold(_ path: String) { lock.withLock { _ = held.insert(path) } }
        /// The next read of `path` alone waits until `letGo`.
        func holdOnce(_ path: String) { lock.withLock { _ = heldOnce.insert(path) } }
        func letGo() { release.signal() }

        func callAsFunction(_ path: String) -> PreviewFacts.Found {
            let isRaw = path.hasSuffix(".arw")
            let holds = lock.withLock { () -> Bool in
                paths.append(path)
                reading += 1
                mostAtOnce = max(mostAtOnce, reading)
                if isRaw {
                    readingRaws += 1
                    mostRawsAtOnce = max(mostRawsAtOnce, readingRaws)
                }
                return held.contains(path) || heldOnce.remove(path) != nil
            }
            if holds { release.wait() }
            if delay > 0 { Thread.sleep(forTimeInterval: delay) }
            lock.withLock {
                reading -= 1
                if isRaw { readingRaws -= 1 }
            }
            return found(path)
        }
    }

    /// A file of "/f" with a time and a size, as a folder's listing gives them.
    private func stamped(_ name: String) -> DirectoryEntry {
        var entry = ContentModelTests.entry(name, size: 100)
        entry.modifiedMs = 1_700_000_000_000
        return entry
    }

    private func wanted(_ names: [String]) -> [PreviewFactsReading.Wanted] {
        names.map { name in
            let entry = stamped(name)
            return .init(
                key: DiskPath(entry.path.string), path: entry.path.string, stamp: PreviewFactsCache.Stamp(entry))
        }
    }

    /// RAWs, named in the list's order.
    private func names(_ count: Int, _ ext: String = "arw") -> [String] {
        (0..<count).map { String(format: "%04d.", $0) + ext }
    }

    /// A reading by one reader, whose order a test can see, or by `readers` as the app's two.
    private func reading(_ reads: Reads, cache: PreviewFactsCache, readers: Int = 1) -> (PreviewFactsReading, Told) {
        let reading = PreviewFactsReading(cache: cache) { path, _, _ in reads(path) }
        reading.readersAtOnce = readers
        // A file held here stays one reader's, however long a busy run takes: no other goes on past it, but where a
        // test says so.
        reading.stuckAfter = .seconds(60)
        let told = Told()
        reading.onRead = { told.batches.append($0.map(\.key.name)) }
        return (reading, told)
    }

    @MainActor private final class Told {
        var batches: [[String]] = []
        var all: [String] { batches.flatMap { $0 } }
    }

    // The list is read in its order and told in batches, the last of them too, every file once; then it ends, and the
    // facts are kept.
    @Test func aListIsReadInOrderAndToldInBatches() async {
        let reads = Reads()
        reads.delay = 0.0005
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        let all = names(600)
        reading.read(wanted(all + ["0001.arw"]))
        #expect(reading.isReading)
        // Where the reading and the lanes were, if it doesn't end: a run once stopped after 571 files with no thread
        // reading.
        let ended = await waitUntil { !reading.isReading }
        #expect(ended, "\(reading.state); \(BlockingWork.counts)")
        #expect(told.all == all)
        #expect(told.batches.count > 1 && told.batches.allSatisfy { !$0.isEmpty })
        #expect(reads.most.all == 1)
        let entry = stamped("0599.arw")
        #expect(cache.facts(of: DiskPath(entry.path.string), PreviewFactsCache.Stamp(entry))??.aspect == 1.5)
    }

    // The files to read first are read before the rest of the list and told as soon as they are, without waiting for
    // a tenth of a second of the others.
    @Test func theFilesInViewAreReadFirstAndToldAtOnce() async throws {
        let reads = Reads()
        reads.delay = 0.002
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        let all = names(300)
        reads.hold("/f/" + all[0])
        reading.read(wanted(all))
        #expect(await waitUntil { reads.read == ["/f/" + all[0]] })
        // Asked while the first file is being read: those first.
        reading.readFirst(wanted([all[200], all[201], all[0]]))
        reads.letGo()
        // Told as soon as they are read, before any of the rest of the list: in the batch they end, or a frame's
        // worth at a time when the machine is busy. (The file being read when they were asked may come before them.)
        #expect(await waitUntil { told.all.contains(all[201]) })
        let first = Array(told.all.prefix { $0 != all[201] }) + [all[201]]
        #expect(first.filter { $0 != all[0] } == [all[200], all[201]])
        let batch = try #require(told.batches.first { $0.contains(all[201]) })
        #expect(batch.last == all[201])
        #expect(await waitUntil { !reading.isReading })
        #expect(Array(reads.read.prefix(3)) == ["/f/" + all[0], "/f/" + all[200], "/f/" + all[201]])
        #expect(told.all.count == 300 && Set(told.all).count == 300)
    }

    // A new list takes the place of the old: what the old one was reading is not told, and its files left are not
    // read. Stopped, nothing more is read or told.
    @Test func aNewListTakesThePlaceOfTheOldAndStopEndsIt() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        reads.hold("/f/a.arw")
        reading.read(wanted(["a.arw", "b.arw", "c.arw"]))
        #expect(await waitUntil { reads.read == ["/f/a.arw"] })
        // The new list is read beside the old list's file still being read, which isn't told.
        reading.read(wanted(["d.arw", "e.arw"]))
        reads.letGo()
        #expect(await waitUntil { !reading.isReading && told.all.count == 2 })
        #expect(told.all == ["d.arw", "e.arw"])
        #expect(!reads.read.contains("/f/b.arw"))
        let a = stamped("a.arw")
        #expect(cache.facts(of: DiskPath(a.path.string), PreviewFactsCache.Stamp(a)) == nil)

        reads.hold("/f/f.arw")
        reading.read(wanted(["f.arw", "g.arw"]))
        #expect(await waitUntil { reads.read.last == "/f/f.arw" })
        reading.stop()
        #expect(!reading.isReading)
        reads.letGo()
        #expect(await waitUntil { reads.inFlight == 0 && !reading.isReading })
        await drainMainQueue()
        #expect(told.all == ["d.arw", "e.arw"])
        #expect(!reads.read.contains("/f/g.arw"))
    }

    // Paused, the list is held after the file being read, and goes on from there once resumed.
    @Test func aPausedListGoesOnWhereItWasHeld() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        reads.hold("/f/a.arw")
        reading.read(wanted(["a.arw", "b.arw", "c.arw"]))
        #expect(await waitUntil { reads.read == ["/f/a.arw"] })
        reading.pause()
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(told.all == ["a.arw"] && reads.read == ["/f/a.arw"])
        reading.resume()
        #expect(await waitUntil { !reading.isReading && told.all.count == 3 })
        #expect(told.all == ["a.arw", "b.arw", "c.arw"])
    }

    // A file in iCloud only has no facts for now, which are not kept as known: the next list read holds it again,
    // and once it is on the Mac its facts are read.
    @Test func aFileInICloudOnlyIsReadAgainByTheNextList() async {
        let reads = Reads()
        reads.found = { _ in .inCloudOnly }
        let cache = PreviewFactsCache()
        let (reading, _) = reading(reads, cache: cache)
        let entry = stamped("cloud.jpg")
        let key = DiskPath(entry.path.string)
        reading.read(wanted(["cloud.jpg"]))
        #expect(await waitUntil { !reading.isReading })
        guard case .forNow = cache.known(key, PreviewFactsCache.Stamp(entry)) else {
            Issue.record("not kept as in iCloud only")
            return
        }
        #expect(cache.facts(of: key, PreviewFactsCache.Stamp(entry)) == .some(nil))
        reads.found = { _ in .facts(PreviewFacts(width: 4, height: 3)) }
        reading.read(wanted(["cloud.jpg"]))
        #expect(await waitUntil { !reading.isReading })
        #expect(cache.facts(of: key, PreviewFactsCache.Stamp(entry))??.width == 4)
    }

    // What was read of a file with no time and no size (a link, which a listing gives neither) is for now: nothing
    // would tell it changed, so the next list holds it again. A file with either is read for good.
    @Test func factsOfAFileWithNoTimeOrSizeAreForNow() {
        let cache = PreviewFactsCache()
        let link = ContentModelTests.entry("link.jpg")
        let stamp = PreviewFactsCache.Stamp(link)
        #expect(stamp.modifiedMs == nil && stamp.sizeBytes == nil)
        cache.keep(.facts(PreviewFacts(width: 4, height: 3)), of: DiskPath(link.path.string), stamp: stamp)
        guard case .forNow(let now) = cache.known(DiskPath(link.path.string), stamp) else {
            Issue.record("kept as final")
            return
        }
        #expect(now?.width == 4)
        let file = stamped("file.jpg")
        cache.keep(.facts(PreviewFacts(width: 4, height: 3)), of: DiskPath(file.path.string), stamp: .init(file))
        guard case .read = cache.known(DiskPath(file.path.string), .init(file)) else {
            Issue.record("not kept as read")
            return
        }
    }

    // A picture whose sidecar is in iCloud only has its own facts for now: its shape is known at once, but they are
    // not kept as what it has, and the next list holds it again; once the sidecar is on the Mac, its stars come.
    @Test func factsForNowAreShownAndReadAgainByTheNextList() async {
        let reads = Reads()
        reads.found = { _ in .forNow(PreviewFacts(width: 4, height: 3)) }
        let cache = PreviewFactsCache()
        let (reading, _) = reading(reads, cache: cache)
        let entry = stamped("raw.jpg")
        let key = DiskPath(entry.path.string)
        reading.read(wanted(["raw.jpg"]))
        #expect(await waitUntil { !reading.isReading })
        guard case .forNow(let now) = cache.known(key, PreviewFactsCache.Stamp(entry)) else {
            Issue.record("not kept as in iCloud only")
            return
        }
        #expect(now?.width == 4 && now?.rating == nil)
        #expect(cache.facts(of: key, PreviewFactsCache.Stamp(entry))??.aspect == 4.0 / 3.0)
        reads.found = { _ in .facts(PreviewFacts(width: 4, height: 3, rating: .stars(3))) }
        reading.read(wanted(["raw.jpg"]))
        #expect(await waitUntil { !reading.isReading })
        #expect(cache.facts(of: key, PreviewFactsCache.Stamp(entry))??.rating == .stars(3))
    }

    // A file asked for again with another stamp (changed in place, or still being copied in when it was first read) is
    // read again, added or among the files to read first; asked again as it was, it is passed over.
    @Test func aFileChangedSinceItWasReadIsReadAgain() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        reading.read(wanted(["a.arw", "b.arw"]))
        #expect(await waitUntil { !reading.isReading })
        #expect(told.all == ["a.arw", "b.arw"])
        reading.add(wanted(["a.arw"]))
        reading.readFirst(wanted(["b.arw"]))
        #expect(await waitUntil { !reading.isReading })
        #expect(told.all == ["a.arw", "b.arw"])

        func changed(_ name: String) -> PreviewFactsReading.Wanted {
            var entry = stamped(name)
            entry.modifiedMs = (entry.modifiedMs ?? 0) + 1000
            return .init(
                key: DiskPath(entry.path.string), path: entry.path.string, stamp: PreviewFactsCache.Stamp(entry))
        }
        reads.found = { _ in .facts(PreviewFacts(width: 2, height: 3)) }
        reading.add([changed("a.arw")])
        #expect(await waitUntil { told.all.count == 3 })
        reading.readFirst([changed("b.arw")])
        #expect(await waitUntil { told.all.count == 4 })
        #expect(await waitUntil { !reading.isReading })
        #expect(told.all == ["a.arw", "b.arw", "a.arw", "b.arw"])
        var entry = stamped("a.arw")
        entry.modifiedMs = (entry.modifiedMs ?? 0) + 1000
        #expect(cache.facts(of: DiskPath(entry.path.string), PreviewFactsCache.Stamp(entry))??.height == 3)
    }

    private func diskStore(_ directory: TemporaryDirectory) -> PreviewFactsDiskStore {
        PreviewFactsDiskStore(
            directory: DiskPath(directory.url.appending(path: "facts").path), ownVolume: "own",
            encrypted: { _ in false })
    }

    // The facts read of the files are kept on disk, and a later launch's list finds them there: told at once, its
    // files not read again, but one changed since, whose stamp differs, which is read.
    @Test func aLaterLaunchFindsTheFactsOnDiskAndReadsOnlyWhatChanged() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let first = diskStore(directory)
        let reads = Reads()
        let earlier = PreviewFactsReading(cache: PreviewFactsCache(), read: { path, _, _ in reads(path) }, disk: first)
        earlier.read(wanted(["a.jpg", "b.jpg", "c.jpg"]))
        #expect(await waitUntil { !earlier.isReading })
        #expect(reads.read.count == 3)
        first.flush()

        let laterReads = Reads()
        let cache = PreviewFactsCache()
        let later = PreviewFactsReading(
            cache: cache, read: { path, _, _ in laterReads(path) }, disk: diskStore(directory))
        let told = Told()
        later.onRead = { told.batches.append($0.map(\.key.name)) }
        var changed = stamped("c.jpg")
        changed.modifiedMs = (changed.modifiedMs ?? 0) + 1000
        let list =
            wanted(["a.jpg", "b.jpg"])
            + [
                .init(
                    key: DiskPath(changed.path.string), path: changed.path.string,
                    stamp: PreviewFactsCache.Stamp(changed))
            ]
        later.read(list)
        #expect(await waitUntil { !later.isReading })
        #expect(laterReads.read == ["/f/c.jpg"])
        #expect(told.batches.first.map(Set.init) == ["a.jpg", "b.jpg"])
        #expect(Set(told.all) == ["a.jpg", "b.jpg", "c.jpg"])
        let a = stamped("a.jpg")
        #expect(cache.facts(of: DiskPath(a.path.string), PreviewFactsCache.Stamp(a))??.aspect == 1.5)
    }

    // A file with no time and no size, which nothing would tell changed, isn't kept on disk: a later launch reads it
    // again, and a record of its folder kept with its stamp isn't replaced by one with none.
    @Test func aFileWithNoStampIsntKeptOnDisk() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let first = diskStore(directory)
        let reads = Reads()
        let earlier = PreviewFactsReading(cache: PreviewFactsCache(), read: { path, _, _ in reads(path) }, disk: first)
        earlier.read(wanted(["a.jpg"]))
        #expect(await waitUntil { !earlier.isReading })
        var bare = stamped("a.jpg")
        bare.modifiedMs = nil
        bare.sizeBytes = nil
        earlier.read([
            .init(key: DiskPath(bare.path.string), path: bare.path.string, stamp: PreviewFactsCache.Stamp(bare))
        ])
        #expect(await waitUntil { !earlier.isReading })
        #expect(reads.read.count == 2)
        first.flush()
        let kept = diskStore(directory).load(folder: "/f")
        #expect(kept["a.jpg"]?.stamp == PreviewFactsDiskStore.Stamp(PreviewFactsCache.Stamp(stamped("a.jpg"))))
    }

    // A link's facts, and those of a picture whose sidecar is a link, as the folder's listing gives them, aren't
    // kept on disk nor looked up there: what it leads to may be on an encrypted disk, which the look at the link's own
    // folder wouldn't see. One kept by an earlier version is read again. The file beside them is kept.
    @Test func aLinksFactsArentKeptOnDiskNorLookedUp() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = diskStore(directory)
        var link = stamped("link.jpg")
        link.isSymlink = true
        let turned = stamped("b.jpg")
        var sidecar = stamped("b.xmp")
        sidecar.isSymlink = true
        let plain = stamped("a.jpg")
        let earlier = PreviewFactsReading.Wanted(link, key: DiskPath(link.path.string), sidecars: [])
        store.record(
            folder: "/f", name: "link.jpg",
            .init(stamp: PreviewFactsDiskStore.Stamp(earlier.stamp), found: .facts(PreviewFacts(width: 3, height: 2))))
        store.flush()
        let reads = Reads()
        let reading = PreviewFactsReading(cache: PreviewFactsCache(), read: { path, _, _ in reads(path) }, disk: store)
        reading.read([
            .init(plain, key: DiskPath(plain.path.string), sidecars: []), earlier,
            .init(turned, key: DiskPath(turned.path.string), sidecars: [sidecar]),
        ])
        #expect(await waitUntil { !reading.isReading })
        #expect(Set(reads.read) == ["/f/a.jpg", "/f/link.jpg", "/f/b.jpg"], "the link read, not looked up")
        store.flush()
        let kept = diskStore(directory).load(folder: "/f")
        #expect(kept["a.jpg"] != nil && kept["b.jpg"] == nil)
    }

    // A file the listing gave as no link, replaced by one since (a search's results aren't watched), is found to be
    // one as it is read, and its facts aren't kept on disk.
    @Test func aFileReplacedByALinkSinceItWasListedIsntKeptOnDisk() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let folder = directory.url.appending(path: "pictures").path
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        try Data("a".utf8).write(to: URL(fileURLWithPath: folder + "/a.jpg"))
        try FileManager.default.createSymbolicLink(atPath: folder + "/b.jpg", withDestinationPath: folder + "/a.jpg")
        let store = diskStore(directory)
        let reads = Reads()
        let reading = PreviewFactsReading(cache: PreviewFactsCache(), read: { path, _, _ in reads(path) }, disk: store)
        let listed = wanted(["a.jpg", "b.jpg"]).map { item in
            PreviewFactsReading.Wanted(
                key: DiskPath(folder + "/" + item.key.name), path: folder + "/" + item.key.name, stamp: item.stamp)
        }
        #expect(listed.allSatisfy { !$0.isLink })
        reading.read(listed)
        #expect(await waitUntil { !reading.isReading })
        store.flush()
        let kept = diskStore(directory).load(folder: folder)
        #expect(Set(kept.keys) == ["a.jpg"])
    }

    // Files added to a reader that looks them up (the Rating filter's, in a view that reads no facts) are found on
    // disk too, told at once and not read again, also while the reader is busy with the rest; files added without it
    // are read, as a change in the folder is.
    @Test func filesAddedToLookUpAreFoundOnDisk() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let first = diskStore(directory)
        let reads = Reads()
        let earlier = PreviewFactsReading(cache: PreviewFactsCache(), read: { path, _, _ in reads(path) }, disk: first)
        earlier.read(wanted(["a.jpg", "b.jpg", "c.jpg"]))
        #expect(await waitUntil { !earlier.isReading })
        first.flush()

        let laterReads = Reads()
        let later = PreviewFactsReading(
            cache: PreviewFactsCache(), read: { path, _, _ in laterReads(path) }, disk: diskStore(directory))
        let told = Told()
        later.onRead = { told.batches.append($0.map(\.key.name)) }
        later.add(wanted(["a.jpg", "b.jpg"]), lookingUp: true)
        #expect(await waitUntil { Set(told.all) == ["a.jpg", "b.jpg"] })
        #expect(await waitUntil { !later.isReading })
        #expect(laterReads.read.isEmpty)
        later.add(wanted(["c.jpg"]))
        #expect(await waitUntil { Set(told.all) == ["a.jpg", "b.jpg", "c.jpg"] && !later.isReading })
        #expect(laterReads.read == ["/f/c.jpg"])
    }

    // A file that holds its reader past `stuckAfter` (a share that stopped answering) doesn't hold the rest of the
    // list: another reader goes on with it, and the file is told once it is read at last.
    @Test func aStuckFileDoesntHoldTheRestOfTheList() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        reading.stuckAfter = .milliseconds(150)
        reads.hold("/f/b.arw")
        reading.read(wanted(["a.arw", "b.arw", "c.arw", "d.arw"]))
        // The file read before the stuck one is told, and the files after it are read by another reader; the stuck
        // one is the file whose read is slow.
        #expect(await waitUntil { Set(told.all) == ["a.arw", "c.arw", "d.arw"] })
        let b = stamped("b.arw")
        #expect(reading.stuckFiles(longerThan: .milliseconds(100)) == [DiskPath(b.path.string)])
        #expect(!reads.read.isEmpty && reading.isReading)
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(Set(told.all) == ["a.arw", "b.arw", "c.arw", "d.arw"] && told.all.count == 4)
    }

    // A folder is read by two readers at once, each file once, a file held by one not holding the other.
    @Test func aFolderIsReadByTwoReaders() async {
        let reads = Reads()
        reads.delay = 0.0005
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache, readers: 2)
        let all = names(300, "jpg")
        reads.hold("/f/" + all[0])
        reading.read(wanted(all))
        #expect(await waitUntil { told.all.count == 299 })
        #expect(!told.all.contains(all[0]) && reading.isReading)
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(Set(told.all) == Set(all) && told.all.count == 300)
        #expect(reads.most.all == 2)
    }

    // A file changed while it was being read (its sidecar written) is asked for again: the newer version's read, by the
    // other reader, isn't put back by the older one's ending after it.
    @Test func anOlderReadEndingLastDoesntReplaceTheNewerOne() async throws {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, _) = reading(reads, cache: cache, readers: 2)
        reads.holdOnce("/f/a.arw")
        let older = wanted(["a.arw"])
        reading.read(older)
        #expect(await waitUntil { reads.read == ["/f/a.arw"] })
        var changed = stamped("a.arw")
        changed.modifiedMs = (changed.modifiedMs ?? 0) + 1000
        let newer = PreviewFactsReading.Wanted(
            key: DiskPath(changed.path.string), path: changed.path.string, stamp: PreviewFactsCache.Stamp(changed))
        reads.found = { _ in .facts(PreviewFacts(width: 4, height: 2)) }
        reading.add([newer])
        #expect(await waitUntil { cache.facts(of: newer.key, newer.stamp)??.aspect == 2 })
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(cache.facts(of: newer.key, newer.stamp)??.aspect == 2)
    }

    // A camera's RAWs are read by both readers, as any other file: macOS's RAW decoder was found to take many reads at
    // once (docs/records/raw-reads-at-once/README.md). A RAW held doesn't hold the RAWs after it.
    @Test func rawsAreReadByTwoReaders() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache, readers: 2)
        reads.hold("/f/a.arw")
        reading.read(wanted(["a.arw", "b.arw", "c.jpg", "d.arw"]))
        #expect(await waitUntil { Set(told.all) == ["b.arw", "c.jpg", "d.arw"] })
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(Set(told.all) == ["a.arw", "b.arw", "c.jpg", "d.arw"] && told.all.count == 4)

        // Two RAWs held as they are read: both readers are in one at once. Waited for by the reads begun, not by when
        // the others were told, which a busy Mac can have one reader finish before the other has begun.
        let both = Reads()
        let (twice, _) = self.reading(both, cache: PreviewFactsCache(), readers: 2)
        both.hold("/f/e.arw")
        both.hold("/f/f.arw")
        twice.read(wanted(["e.arw", "f.arw"]))
        #expect(await waitUntil { Set(both.read) == ["/f/e.arw", "/f/f.arw"] })
        #expect(both.most.raws == 2, "two RAWs read at once")
        both.letGo()
        both.letGo()
        #expect(await waitUntil { !twice.isReading })
    }

    // With two readers the files in view still go first: both readers, held, take them next once let go, and nothing
    // else is read while they are held there too.
    @Test func theFilesInViewGoFirstWithTwoReaders() async {
        let reads = Reads()
        let cache = PreviewFactsCache()
        let (reading, _) = reading(reads, cache: cache, readers: 2)
        let all = names(100, "jpg")
        for name in [all[0], all[1], all[80], all[81]] { reads.hold("/f/" + name) }
        reading.read(wanted(all))
        #expect(await waitUntil { Set(reads.read) == ["/f/" + all[0], "/f/" + all[1]] })
        reading.readFirst(wanted([all[80], all[81]]))
        reads.letGo()
        reads.letGo()
        let first = Set([all[0], all[1], all[80], all[81]].map { "/f/" + $0 })
        #expect(await waitUntil { Set(reads.read) == first })
        #expect(reads.read.count == 4)
        reads.letGo()
        reads.letGo()
        #expect(await waitUntil { !reading.isReading })
        #expect(Set(reads.read) == Set(all.map { "/f/" + $0 }) && reads.read.count == 100)
    }

    // Many files in view are told a frame's worth at a time as they are read, so the rows in view come in as their
    // shapes do, not all after the last of them.
    @Test func manyFilesInViewAreToldAFrameAtATime() async {
        let reads = Reads()
        reads.delay = 0.004
        let cache = PreviewFactsCache()
        let (reading, told) = reading(reads, cache: cache)
        let all = names(40)
        reading.read(wanted(all))
        reading.readFirst(wanted(all))
        #expect(await waitUntil { !reading.isReading })
        #expect(told.all == all)
        #expect(told.batches.count >= 4 && told.batches.allSatisfy { $0.count <= 10 })
    }

    // The facts of a folder of more than 50,000 files all stay, as the cache makes room for a quarter more than the
    // folder, up to 200,000: a folder read again isn't read again whole.
    @Test func aFolderOfMoreThanFiftyThousandKeepsAllItsFacts() {
        let cache = PreviewFactsCache()
        #expect(cache.capacity == 50_000)
        cache.makeRoom(for: 60_000)
        #expect(cache.capacity == 75_000)
        let entries = (0..<60_000).map { stamped(String(format: "%06d.jpg", $0)) }
        for entry in entries {
            cache.keep(
                .facts(PreviewFacts(width: 3, height: 2)), of: DiskPath(entry.path.string),
                stamp: PreviewFactsCache.Stamp(entry))
        }
        #expect(cache.count == 60_000)
        #expect(cache.facts(of: DiskPath(entries[0].path.string), PreviewFactsCache.Stamp(entries[0]))??.width == 3)
        cache.makeRoom(for: 10)
        #expect(cache.capacity == 75_000)
        cache.makeRoom(for: 1_000_000)
        #expect(cache.capacity == PreviewFactsCache.largestCapacity)
    }
}
