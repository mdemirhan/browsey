// The facts of pictures kept on disk between launches: read back as written, checked against each file's version,
// pending ones read before they are written, iCloud-only files and other encrypted volumes passed over, a damaged or
// another folder's file a miss, and the oldest folders trimmed first
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyFileSystem

@Suite struct PreviewFactsDiskStoreTests {
    private func store(
        _ directory: TemporaryDirectory, limit: Int = 100, byteLimit: Int = 100 << 20,
        encrypted: (@Sendable (String) -> Bool)? = { _ in false },
        ownVolume: String? = "own", now: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 },
        onLocalDisk: @escaping @Sendable (String) -> Bool? = { _ in true }
    ) -> PreviewFactsDiskStore {
        PreviewFactsDiskStore(
            directory: DiskPath(directory.url.appending(path: "facts").path), limit: limit, byteLimit: byteLimit,
            now: now,
            ownVolume: ownVolume, encrypted: encrypted, onLocalDisk: onLocalDisk)
    }

    private let stamp = PreviewFactsDiskStore.Stamp(modifiedMs: 1_700_000_000_000, sizeBytes: 4096)
    private let facts = PreviewFacts(
        width: 6000, height: 4000, exposure: "1/250 s · f/8 · ISO 100", pages: nil, takenClockMs: 1_600_000_000_000)

    // What a folder's files were found to have is read back as it was written, by a store made anew as a later launch
    // makes it: facts, and none for a file that has none. A file in iCloud only isn't kept, nor facts for now, read
    // while a sidecar was.
    @Test func aFoldersFactsAreReadBackInALaterLaunch() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let folder = "/Users/me/Pictures/Trip"
        let first = store(directory)
        first.record(folder: folder, name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        first.record(folder: folder, name: "b.txt", .init(stamp: stamp, found: .none))
        first.record(folder: folder, name: "c.heic", .init(stamp: stamp, found: .inCloudOnly))
        first.record(folder: folder, name: "d.arw", .init(stamp: stamp, found: .forNow(facts)))
        first.flush()
        let later = store(directory)
        let kept = later.load(folder: folder)
        #expect(kept["a.jpg"] == .init(stamp: stamp, found: .facts(facts)))
        #expect(kept["b.txt"] == .init(stamp: stamp, found: .none))
        #expect(kept["c.heic"] == nil && kept["d.arw"] == nil && kept.count == 2)
        #expect(later.load(folder: "/Users/me/Pictures/Other").isEmpty)
        // A second write keeps what the first wrote and replaces a file's entry.
        let newer = PreviewFactsDiskStore.Stamp(modifiedMs: 1_800_000_000_000, sizeBytes: 10)
        later.record(folder: folder, name: "a.jpg", .init(stamp: newer, found: .none))
        later.flush()
        let again = store(directory).load(folder: folder)
        #expect(again["a.jpg"]?.stamp == newer && again["b.txt"] != nil)
    }

    // A file gone from its folder is let go of when the folder's facts are next written, so a folder whose files come
    // and go (Downloads, an import folder) doesn't keep every one it ever held; one still there stays.
    @Test func filesGoneFromTheFolderAreLetGoOfAtTheNextWrite() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let pictures = try TemporaryDirectory()
        defer { pictures.remove() }
        let folder = pictures.path
        for name in ["a.jpg", "b.jpg", "Café.jpg"] {
            #expect(FileManager.default.createFile(atPath: folder + "/" + name, contents: Data([1])))
        }
        let first = store(directory)
        for name in ["a.jpg", "b.jpg", "Café.jpg"] {
            first.record(folder: folder, name: name, .init(stamp: stamp, found: .facts(facts)))
        }
        first.flush()
        #expect(store(directory).load(folder: folder).keys.sorted() == ["Café.jpg", "a.jpg", "b.jpg"])
        try FileManager.default.removeItem(atPath: folder + "/b.jpg")
        // Nothing goes until something is written.
        #expect(store(directory).load(folder: folder).count == 3)
        #expect(FileManager.default.createFile(atPath: folder + "/c.jpg", contents: Data([1])))
        let later = store(directory)
        later.record(folder: folder, name: "c.jpg", .init(stamp: stamp, found: .none))
        later.flush()
        #expect(store(directory).load(folder: folder).keys.sorted() == ["Café.jpg", "a.jpg", "c.jpg"])
    }

    // A folder on a share isn't listed to let go of files gone from it (the listing would hold quit while a share that
    // stopped answering times out): it keeps them, as the store's limit bounds. A real folder is on this Mac's disk.
    @Test func aSharesFolderIsNotListedToLetGoOfFilesGone() throws {
        #expect(VolumeTokens.isLocal(NSTemporaryDirectory()))
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let pictures = try TemporaryDirectory()
        defer { pictures.remove() }
        let folder = pictures.path
        for name in ["a.jpg", "b.jpg"] {
            #expect(FileManager.default.createFile(atPath: folder + "/" + name, contents: Data([1])))
        }
        let onShare = store(directory, onLocalDisk: { _ in false })
        for name in ["a.jpg", "b.jpg"] {
            onShare.record(folder: folder, name: name, .init(stamp: stamp, found: .facts(facts)))
        }
        onShare.flush()
        try FileManager.default.removeItem(atPath: folder + "/b.jpg")
        let later = store(directory, onLocalDisk: { _ in false })
        later.record(folder: folder, name: "a.jpg", .init(stamp: stamp, found: .none))
        later.flush()
        #expect(store(directory).load(folder: folder).keys.sorted() == ["a.jpg", "b.jpg"])
    }

    // A picture's rating and the turn its sidecar gives it are kept, with its sidecars' stamp: read back as written, and
    // a file kept by the format before them is a miss, read again once.
    @Test func theRatingTheTurnAndTheSidecarsStampAreKept() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let folder = "/Users/me/Pictures/Shoot"
        let withSidecar = PreviewFactsDiskStore.Stamp(modifiedMs: 1_700_000_000_000, sizeBytes: 4096, sidecars: 0xABCD)
        var turned = facts
        (turned.width, turned.height) = (4000, 6000)
        turned.rating = .stars(4)
        turned.sidecarTurn = 6
        var rejected = facts
        rejected.rating = .rejected
        let first = store(directory)
        first.record(folder: folder, name: "IMG_1.ARW", .init(stamp: withSidecar, found: .facts(turned)))
        first.record(folder: folder, name: "IMG_2.ARW", .init(stamp: stamp, found: .facts(rejected)))
        first.flush()
        let kept = store(directory).load(folder: folder)
        #expect(kept["IMG_1.ARW"] == .init(stamp: withSidecar, found: .facts(turned)))
        #expect(kept["IMG_2.ARW"] == .init(stamp: stamp, found: .facts(rejected)))
        #expect(kept["IMG_1.ARW"]?.stamp != PreviewFactsDiskStore.Stamp(modifiedMs: 1_700_000_000_000, sizeBytes: 4096))

        // The format before: a miss.
        let file = try #require(
            FileManager.default.enumerator(atPath: directory.url.appending(path: "facts").path)?
                .compactMap { $0 as? String }.first { $0.hasSuffix(".facts") })
        let url = directory.url.appending(path: "facts").appending(path: file)
        var plist = try #require(
            PropertyListSerialization.propertyList(from: Data(contentsOf: url), format: nil) as? [String: Any])
        plist["version"] = 1
        try PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0).write(to: url)
        #expect(store(directory).load(folder: folder).isEmpty)
    }

    // Facts recorded and not yet written are read too: a folder left and entered again within the moment the write
    // waits finds them.
    @Test func factsWaitingToBeWrittenAreReadToo() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory)
        store.record(folder: "/p", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        #expect(store.load(folder: "/p")["a.jpg"]?.found == .facts(facts))
    }

    // A folder on an encrypted volume other than the store's own keeps nothing on disk, as its pictures aren't kept
    // either; the store's own volume, encrypted or not, and unencrypted ones are kept.
    @Test func anotherEncryptedVolumesFoldersKeepNothing() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory, encrypted: { $0.hasPrefix("/Volumes/Secret") })
        store.record(folder: "/Volumes/Secret/Photos", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.record(folder: "/Volumes/Plain/Photos", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        #expect(store.load(folder: "/Volumes/Secret/Photos").isEmpty)
        #expect(!FileManager.default.fileExists(atPath: store.fileURL(folder: "/Volumes/Secret/Photos").path))
        #expect(store.load(folder: "/Volumes/Plain/Photos").count == 1)
    }

    // A share's folder is kept without its volume being looked at, so a share that stopped answering never holds the
    // writes quit waits for: the store asks the mount table, not the disk.
    @Test func aSharesFolderIsKeptWithoutAskingItsDisk() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let asked = OSAllocatedUnfairLock(initialState: [String]())
        let onShare = store(
            directory,
            encrypted: { folder in
                asked.withLock { $0.append(folder) }
                return true
            },
            onLocalDisk: { $0.hasPrefix("/Volumes/Share") ? false : $0.hasPrefix("/Volumes/Unknown") ? nil : true })
        onShare.record(folder: "/Volumes/Share/Photos", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        onShare.flush()
        #expect(onShare.load(folder: "/Volumes/Share/Photos")["a.jpg"]?.found == .facts(facts))
        #expect(asked.withLock { $0 }.isEmpty)
        // A local folder is still looked at.
        #expect(!onShare.keeps(folder: "/Volumes/Secret/Photos"))
        #expect(asked.withLock { $0 } == ["/Volumes/Secret/Photos"])
        // A folder the mount table can't place is looked at too, so an encrypted volume's facts are never kept on a
        // guess.
        #expect(!onShare.keeps(folder: "/Volumes/Unknown/Photos"))
        #expect(asked.withLock { $0 } == ["/Volumes/Secret/Photos", "/Volumes/Unknown/Photos"])
    }

    // A damaged file, one of another format, or another folder's of the same name is a miss, and is replaced by the
    // next write.
    @Test func aDamagedOrAnotherFoldersFileIsAMiss() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory)
        let folder = "/p/Trip"
        let url = store.fileURL(folder: folder)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("not a plist".utf8).write(to: url)
        #expect(store.load(folder: folder).isEmpty)
        // Another folder's facts under this folder's name (a hash both share).
        store.record(folder: "/p/Other", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        try FileManager.default.removeItem(at: url)
        try FileManager.default.copyItem(at: store.fileURL(folder: "/p/Other"), to: url)
        #expect(store.load(folder: folder).isEmpty)
        store.record(folder: folder, name: "b.jpg", .init(stamp: stamp, found: .none))
        store.flush()
        #expect(store.load(folder: folder).keys.sorted() == ["b.jpg"])
    }

    // Two files whose names differ only in how an accent is written (a disk that keeps both, a share's) each have their
    // own facts, kept apart in memory and in the file written, and a folder named so is its own.
    @Test func namesWrittenTwoWaysKeepTheirOwnFacts() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let (composed, decomposed) = ("Caf\u{E9}.jpg", "Cafe\u{301}.jpg")
        #expect(composed == decomposed && DiskPath(composed) != DiskPath(decomposed))
        let other = PreviewFactsDiskStore.Stamp(modifiedMs: 1, sizeBytes: 2)
        let folder = "/p/Trip"
        let first = store(directory)
        first.record(folder: folder, name: composed, .init(stamp: stamp, found: .facts(facts)))
        first.record(folder: folder, name: decomposed, .init(stamp: other, found: .none))
        #expect(first.load(folder: folder).count == 2)
        first.flush()
        let kept = store(directory).load(folder: folder)
        #expect(kept.count == 2)
        #expect(kept[DiskPath(composed)] == .init(stamp: stamp, found: .facts(facts)))
        #expect(kept[DiskPath(decomposed)] == .init(stamp: other, found: .none))
        // The folder named the other way is another folder.
        #expect(store(directory).load(folder: "/p/Caf\u{E9}").isEmpty)
        first.record(folder: "/p/Cafe\u{301}", name: "a.jpg", .init(stamp: stamp, found: .none))
        first.flush()
        #expect(store(directory).load(folder: "/p/Caf\u{E9}").isEmpty)
        #expect(store(directory).load(folder: "/p/Cafe\u{301}").count == 1)
    }

    // A folder's file written by an older format is a miss, its facts read again, and the next write replaces it.
    @Test func anOlderFormatsFileIsAMiss() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory)
        let folder = "/p/Trip"
        let url = store.fileURL(folder: folder)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let older: [String: Any] = [
            "version": 4, "path": folder, "files": ["a.jpg": ["modified": 1_700_000_000_000, "size": 4096]],
        ]
        try PropertyListSerialization.data(fromPropertyList: older, format: .binary, options: 0).write(to: url)
        #expect(store.load(folder: folder).isEmpty)
        store.record(folder: folder, name: "b.jpg", .init(stamp: stamp, found: .none))
        store.flush()
        #expect(store.load(folder: folder).keys.sorted() == ["b.jpg"])
    }

    // Cleared, the store keeps no folder's facts, those waiting to be written included; facts found after it are kept
    // again.
    @Test func aClearedStoreKeepsNothingAndKeepsWhatComesAfter() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory)
        store.record(folder: "/p/Written", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        store.record(folder: "/p/Waiting", name: "b.jpg", .init(stamp: stamp, found: .facts(facts)))
        #expect((await store.bytesOnDisk() ?? 0) > 0)
        #expect(await store.clear())
        #expect(await store.bytesOnDisk() == 0)
        #expect(store.load(folder: "/p/Written").isEmpty && store.load(folder: "/p/Waiting").isEmpty)
        store.flush()
        #expect(store.load(folder: "/p/Waiting").isEmpty)
        store.record(folder: "/p/After", name: "c.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        #expect(store.load(folder: "/p/After").count == 1)
        #expect((await store.bytesOnDisk() ?? 0) > 0)
    }

    // Past its limit of disk, counted in the blocks the files take, the least recently written or read go first, down
    // to 80% of it, however few the folders.
    @Test func theOldestFoldersGoFirstPastTheLimitOfDisk() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        // Each folder's file of a hundred files takes a few blocks; ten take a little more than the limit.
        let names = (0..<100).map { "picture-\($0)-with-a-longer-name.jpg" }
        let probe = store(directory)
        for name in names { probe.record(folder: "/p/probe", name: name, .init(stamp: stamp, found: .facts(facts))) }
        probe.flush()
        let blocks = try #require(
            try probe.fileURL(folder: "/p/probe").resourceValues(forKeys: [.totalFileAllocatedSizeKey])
                .totalFileAllocatedSize)
        try FileManager.default.removeItem(at: probe.fileURL(folder: "/p/probe"))
        let store = store(directory, byteLimit: blocks * 10 - 1)
        for number in 0..<10 {
            for name in names {
                store.record(folder: "/p/\(number)", name: name, .init(stamp: stamp, found: .facts(facts)))
            }
            store.flush()
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: Double(number - 20) * 60)],
                ofItemAtPath: store.fileURL(folder: "/p/\(number)").path)
        }
        store.trimNow()
        let left = (0..<10).filter { FileManager.default.fileExists(atPath: store.fileURL(folder: "/p/\($0)").path) }
        // 80% of a limit of just under ten files' blocks keeps seven.
        #expect(left == Array(3..<10))
    }

    // Past its limit of folders, the least recently written or read go first, down to 80% of it.
    @Test func theOldestFoldersGoFirstPastTheLimit() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory, limit: 10)
        for number in 0..<14 {
            store.record(folder: "/p/\(number)", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
            store.flush()
            // Each a minute older than the next.
            try FileManager.default.setAttributes(
                [.modificationDate: Date(timeIntervalSinceNow: Double(number - 20) * 60)],
                ofItemAtPath: store.fileURL(folder: "/p/\(number)").path)
        }
        store.trimNow()
        let left = (0..<14).filter { FileManager.default.fileExists(atPath: store.fileURL(folder: "/p/\($0)").path) }
        #expect(left == Array(6..<14))
    }

    // A folder read sets its file's date, once it is a day old, so a folder seen often isn't the first to go.
    @Test func aFolderReadIsTheLastToGo() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = store(directory)
        store.record(folder: "/p", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        let url = store.fileURL(folder: "/p")
        let old = Date(timeIntervalSinceNow: -3 * 24 * 60 * 60)
        try FileManager.default.setAttributes([.modificationDate: old], ofItemAtPath: url.path)
        _ = store.load(folder: "/p")
        let date = try #require(url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        #expect(date.timeIntervalSinceNow > -60)
    }

    // Whether a folder is kept is asked each time it is written: the same path on a volume encrypted since keeps
    // nothing more.
    @Test func aFolderWhoseVolumeIsEncryptedSinceKeepsNothingMore() throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let encrypted = OSAllocatedUnfairLock(initialState: false)
        let store = PreviewFactsDiskStore(
            directory: DiskPath(directory.url.appending(path: "facts").path), ownVolume: "own",
            encrypted: { _ in encrypted.withLock { $0 } })
        store.record(folder: "/Volumes/Disk/Photos", name: "a.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        #expect(store.load(folder: "/Volumes/Disk/Photos").count == 1)
        encrypted.withLock { $0 = true }
        store.record(folder: "/Volumes/Disk/Photos", name: "b.jpg", .init(stamp: stamp, found: .facts(facts)))
        store.flush()
        #expect(store.load(folder: "/Volumes/Disk/Photos").isEmpty)
    }

    // A folder's facts are written once they stop coming for a moment, not while they keep coming: a large folder read
    // over a share isn't written again and again.
    @Test func factsAreWrittenOnceTheyStopComing() async throws {
        let directory = try TemporaryDirectory()
        defer { directory.remove() }
        let store = PreviewFactsDiskStore(
            directory: DiskPath(directory.url.appending(path: "facts").path), ownVolume: "own",
            encrypted: { _ in false }, writeAfter: 2, writeWithin: 30)
        let file = store.fileURL(folder: "/p")
        for number in 0..<8 {
            store.record(folder: "/p", name: "\(number).jpg", .init(stamp: stamp, found: .facts(facts)))
            try await Task.sleep(for: .milliseconds(20))
        }
        // Still coming a moment ago: not written yet.
        #expect(!FileManager.default.fileExists(atPath: file.path))
        let deadline = Date(timeIntervalSinceNow: 30)
        while !FileManager.default.fileExists(atPath: file.path), Date() < deadline {
            try await Task.sleep(for: .milliseconds(50))
        }
        #expect(FileManager.default.fileExists(atPath: file.path))
        #expect(store.load(folder: "/p").count == 8)
    }
}
