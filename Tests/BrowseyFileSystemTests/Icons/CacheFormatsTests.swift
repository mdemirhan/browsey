// A cache's folders by format: only its own older ones are removed, and only once no build has written them for a day
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

struct CacheFormatsTests {
    /// The previews' entries: a cache's entries are what its store names and places so.
    private let isEntry: CacheFormats.IsEntry = PreviewDiskCache.isEntry

    /// A previews entry's name, of a file of `volume`, in the folder of entries `bucket`, as the cache places it.
    private static func entry(in bucket: String, volume: String = "71D4B438-2471-4341-9271-B05C19739A90") -> String {
        var fileID: UInt64 = 1
        while true {
            let name = "\(volume)-\(String(fileID, radix: 16))-1024"
            if PreviewDiskCache.folderName(of: name) == bucket { return name }
            fileID += 1
        }
    }

    /// One in the folder `00`.
    private let entry = CacheFormatsTests.entry(in: "00")

    private func folder(_ parent: TemporaryDirectory, _ name: String) throws {
        try FileManager.default.createDirectory(at: parent.appending(name), withIntermediateDirectories: true)
    }

    private func age(_ path: URL, by seconds: TimeInterval) throws {
        try FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSinceNow: -seconds)], ofItemAtPath: path.path)
    }

    // The older folders of a cache are the one named for it alone, as before formats were named, and those of a lower
    // number; never its own format's or a newer one's, another cache's, a file, or a name that only looks like one.
    @Test func theOlderFoldersAreTheCachesOwnOfLowerFormats() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        for name in [
            "Previews", "Previews-0", "Previews-1", "Previews-2", "Previews-3", "Previews-01", "Previews-x",
            "Previews-", "Previews--1", "PreviewsOld", "PreviewFacts", "PreviewFacts-1", "Other",
        ] {
            try folder(parent, name)
        }
        try Data("x".utf8).write(to: parent.appending("Previews-1.txt"))
        let older = CacheFormats.olderFolders("Previews", format: 2, in: DiskPath(parent.path)).map(\.name)
        #expect(older == ["Previews", "Previews-0", "Previews-1"])
        let facts = CacheFormats.olderFolders("PreviewFacts", format: 5, in: DiskPath(parent.path)).map(\.name)
        #expect(facts == ["PreviewFacts", "PreviewFacts-1"])
        #expect(CacheFormats.olderFolders("Previews", format: 2, in: DiskPath("/nowhere-\(UUID())")).isEmpty)
    }

    // An older folder written in the last day stays, as a build of that format may be running beside this one: by its
    // own time or a time of a folder in it, where its entries are put. Once a day has gone it is removed, whole; the
    // current format's folder stays whatever its age.
    @Test func anOlderFolderIsRemovedADayAfterItsLastWrite() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        let root = DiskPath(parent.path)
        for name in ["Previews", "Previews-1/ab", "Previews-2/cd"] { try folder(parent, name) }
        try Data("entry".utf8).write(to: parent.appending("Previews-1/ab/\(Self.entry(in: "ab"))"))
        let day = CacheFormats.leftFor
        try age(parent.appending("Previews"), by: day + 60)
        try age(parent.appending("Previews-1"), by: day + 60)
        // A bucket of format 1 was written an hour ago.
        try age(parent.appending("Previews-1/ab"), by: 60 * 60)
        try age(parent.appending("Previews-2/cd"), by: day * 10)
        try age(parent.appending("Previews-2"), by: day * 10)
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: root, isEntry: isEntry).map(\.name) == ["Previews"])
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-1/ab/\(Self.entry(in: "ab"))").path))
        // A day later, nothing has written it since.
        let later = Date().timeIntervalSince1970 + day
        #expect(
            CacheFormats.removeOlder("Previews", format: 2, in: root, isEntry: isEntry, now: later).map(\.name)
                == ["Previews-1"])
        #expect(!FileManager.default.fileExists(atPath: parent.appending("Previews-1").path))
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-2/cd").path))
    }

    // Emptying a cache removes its own entries, each in one of its folders of entries and named as the cache names
    // them, then those folders left empty; nothing else, a file of someone's in a folder named as one of its own
    // included. The size counts its entries alone. A cache folder that is a link isn't followed, and says so.
    @Test func emptyingACacheRemovesItsOwnEntriesOnly() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        for name in ["cache/00", "cache/ff", "cache/01", "cache/notes", "cache/AB", "elsewhere/00"] {
            try folder(parent, name)
        }
        let temporary = ".tmp-0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"
        for file in [
            "cache/00/\(entry)", "cache/ff/\(temporary)", "cache/01/photo.jpg", "cache/notes/\(entry)",
            "cache/AB/\(entry)", "cache/keep.txt", "cache/.DS_Store", "elsewhere/00/\(entry)",
        ] {
            try Data(repeating: 1, count: 5000).write(to: parent.appending(file))
        }
        // A file with a bucket's name isn't a bucket.
        try Data("x".utf8).write(to: parent.appending("cache/1a"))
        let cache = DiskPath(parent.appending("cache").path)
        let one = try #require(CacheFormats.bytes(in: DiskPath(parent.appending("elsewhere").path), isEntry: isEntry))
        #expect(one > 0)
        #expect(CacheFormats.bytes(in: cache, isEntry: isEntry) == one * 2)
        #expect(CacheFormats.empty(cache, isEntry: isEntry))
        #expect(CacheFormats.bytes(in: cache, isEntry: isEntry) == 0)
        let left = try FileManager.default.contentsOfDirectory(atPath: cache.string).sorted()
        #expect(left == [".DS_Store", "01", "1a", "AB", "keep.txt", "notes"])
        #expect(FileManager.default.fileExists(atPath: parent.appending("cache/01/photo.jpg").path))

        // A whole folder of another format goes only where nothing else is left in it.
        #expect(CacheFormats.remove(cache, isEntry: isEntry))
        #expect(FileManager.default.fileExists(atPath: cache.string))
        let other = DiskPath(parent.appending("elsewhere").path)
        #expect(CacheFormats.remove(other, isEntry: isEntry))
        #expect(!FileManager.default.fileExists(atPath: other.string))

        // The cache's folder replaced by a link to another: nothing in that one goes.
        try folder(parent, "linked/00")
        try Data("x".utf8).write(to: parent.appending("linked/00/\(entry)"))
        try FileManager.default.removeItem(at: parent.appending("cache"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("cache").path, withDestinationPath: parent.appending("linked").path)
        #expect(!CacheFormats.empty(cache, isEntry: isEntry))
        #expect(CacheFormats.bytes(in: cache, isEntry: isEntry) == nil)
        #expect(FileManager.default.fileExists(atPath: parent.appending("linked/00/\(entry)").path))
        // A folder of entries replaced by a link: the cache would write through it, so its entries can't all be found.
        try FileManager.default.removeItem(at: parent.appending("cache"))
        try folder(parent, "cache/00")
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("cache/01").path, withDestinationPath: parent.appending("linked/00").path)
        #expect(CacheFormats.entries(in: cache, isEntry: isEntry)?.complete == false)
        #expect(!CacheFormats.empty(cache, isEntry: isEntry))
        #expect(FileManager.default.fileExists(atPath: parent.appending("linked/00/\(entry)").path))
        // One not there is empty.
        #expect(CacheFormats.empty(DiskPath(parent.appending("none").path), isEntry: isEntry))
        #expect(CacheFormats.bytes(in: DiskPath(parent.appending("none").path), isEntry: isEntry) == 0)
    }

    // A folder of entries that can't be read makes the size unknown and the emptying say it left some, the others
    // emptied all the same; one whose entries can't be removed says so too; a caches' folder that can't be listed hides
    // no format, as its folders are nil; an older folder whose last write can't be told is left.
    @Test func whatCantBeReadOrRemovedIsSaid() throws {
        let parent = try TemporaryDirectory()
        defer {
            for path in ["cache", "cache/00", "cache/01", "Previews", "listless"] {
                chmod(parent.appending(path).path, 0o755)
            }
            parent.remove()
        }
        for bucket in ["00", "01"] {
            try folder(parent, "cache/\(bucket)")
            try Data("x".utf8).write(to: parent.appending("cache/\(bucket)/\(Self.entry(in: bucket))"))
        }
        let cache = DiskPath(parent.appending("cache").path)
        #expect(chmod(parent.appending("cache/00").path, 0) == 0)
        #expect(CacheFormats.bytes(in: cache, isEntry: isEntry) == nil)
        #expect(!CacheFormats.empty(cache, isEntry: isEntry))
        #expect(!FileManager.default.fileExists(atPath: parent.appending("cache/01").path))
        #expect(chmod(parent.appending("cache/00").path, 0o755) == 0)
        #expect(chmod(parent.appending("cache/00").path, 0o555) == 0)
        #expect(!CacheFormats.empty(cache, isEntry: isEntry))
        #expect(chmod(parent.appending("cache/00").path, 0o755) == 0)
        #expect(CacheFormats.empty(cache, isEntry: isEntry))

        try folder(parent, "listless/Previews")
        #expect(chmod(parent.appending("listless").path, 0o311) == 0)
        #expect(CacheFormats.folders("Previews", in: DiskPath(parent.appending("listless").path)) == nil)
        #expect(chmod(parent.appending("listless").path, 0o755) == 0)

        try folder(parent, "Previews/ab")
        try age(parent.appending("Previews/ab"), by: CacheFormats.leftFor * 2)
        try age(parent.appending("Previews"), by: CacheFormats.leftFor * 2)
        #expect(chmod(parent.appending("Previews").path, 0o311) == 0)
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: DiskPath(parent.path), isEntry: isEntry).isEmpty)
    }

    // On a disk that ignores case, a folder of entries spelled in capitals is the one the cache writes to, and its
    // entries are the cache's; a folder of entries that can't be read leaves the others found, and the inventory says
    // it isn't all; a cache whose own folder is in a folder put in place by a link isn't walked at all.
    @Test func whatTheInventoryFindsAndSaysOfItself() throws {
        let parent = try TemporaryDirectory()
        defer {
            chmod(parent.appending("cache/01").path, 0o755)
            parent.remove()
        }
        let cache = DiskPath(parent.appending("cache").path)
        try folder(parent, "cache/AB")
        let capitals = Self.entry(in: "ab")
        try Data("x".utf8).write(to: parent.appending("cache/AB/\(capitals)"))
        let ignoresCase = FileManager.default.fileExists(atPath: parent.appending("cache/ab").path)
        let found = try #require(CacheFormats.entries(in: cache, isEntry: isEntry))
        #expect(found.complete)
        #expect(found.entries.map { NodePath.basename($0.path) } == (ignoresCase ? [capitals] : []))

        try folder(parent, "cache/00")
        try folder(parent, "cache/01")
        try Data("x".utf8).write(to: parent.appending("cache/00/\(entry)"))
        #expect(chmod(parent.appending("cache/01").path, 0) == 0)
        let partly = try #require(CacheFormats.entries(in: cache, isEntry: isEntry))
        #expect(!partly.complete)
        #expect(partly.entries.contains { NodePath.basename($0.path) == entry })
        #expect(CacheFormats.bytes(in: cache, isEntry: isEntry) == nil)
        #expect(!CacheFormats.empty(cache, isEntry: isEntry))
        #expect(!FileManager.default.fileExists(atPath: parent.appending("cache/00/\(entry)").path))

        try folder(parent, "real/Previews-2/00")
        try Data("x".utf8).write(to: parent.appending("real/Previews-2/00/\(entry)"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("linked").path, withDestinationPath: parent.appending("real").path)
        let throughLink = DiskPath(parent.appending("linked/Previews-2").path)
        #expect(CacheFormats.entries(in: throughLink, isEntry: isEntry) == nil)
        #expect(!CacheFormats.empty(throughLink, isEntry: isEntry))
        #expect(FileManager.default.fileExists(atPath: parent.appending("real/Previews-2/00/\(entry)").path))
    }

    // On a disk that ignores case, an entry renamed with other capitals is the cache's own file, counted and removed;
    // where case is told apart, it is another file, left alone. An entry replaced by a link is never followed: the
    // inventory isn't all of them, and what the link leads to stays.
    @Test func anEntryRenamedOrLinkedIsToldFor() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        let facts: CacheFormats.IsEntry = PreviewFactsDiskStore.isEntry
        let cache = DiskPath(parent.appending("facts").path)
        try folder(parent, "facts/03")
        try Data("x".utf8).write(to: parent.appending("facts/03/C6B27DF8FDFA6703.facts"))
        let ignoresCase = FileManager.default.fileExists(
            atPath: parent.appending("facts/03/c6b27df8fdfa6703.facts").path)
        let found = try #require(CacheFormats.entries(in: cache, isEntry: facts))
        #expect(found.complete && found.entries.count == (ignoresCase ? 1 : 0))
        #expect(CacheFormats.empty(cache, isEntry: facts))
        #expect(
            FileManager.default.fileExists(atPath: parent.appending("facts/03/C6B27DF8FDFA6703.facts").path)
                == !ignoresCase)

        try folder(parent, "elsewhere")
        try Data("x".utf8).write(to: parent.appending("elsewhere/kept"))
        try folder(parent, "facts/04")
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("facts/04/c6b27df8fdfa6704.facts").path,
            withDestinationPath: parent.appending("elsewhere/kept").path)
        #expect(CacheFormats.entries(in: cache, isEntry: facts)?.complete == false)
        #expect(!CacheFormats.empty(cache, isEntry: facts))
        #expect(FileManager.default.fileExists(atPath: parent.appending("elsewhere/kept").path))
        #expect(
            CacheFormats.writerSpelling(".TMP-0a1b2c3d-4e5f-6071-8293-a4b5c6d7e8f9")
                == ".tmp-0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9")
    }

    // Each store's entries are named and placed one way, and nothing else is one of them: a name of another form, a
    // size the cache doesn't keep, an id spelled with a zero before it, or an entry in another folder than its own.
    @Test func eachStoreKnowsItsOwnEntries() {
        #expect(PreviewDiskCache.isEntry(bucket: "00", name: entry))
        let hashed = Self.entry(in: "3c", volume: "m1a2b3c")
        #expect(PreviewDiskCache.isEntry(bucket: "3c", name: hashed))
        #expect(!PreviewDiskCache.isEntry(bucket: "3d", name: hashed))
        #expect(PreviewDiskCache.isEntry(bucket: "7f", name: ".tmp-0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"))
        let wrongSize = entry.replacingOccurrences(of: "-1024", with: "-1000")
        let zeroed =
            entry.replacingOccurrences(of: "-1024", with: "").replacingOccurrences(of: "A90-", with: "A90-0")
            + "-1024"
        for name in [
            "photo.jpg", ".DS_Store", "mac-2026-12", wrongSize, zeroed, "\(entry).jpg", "c6b27df8fdfa6703.facts",
            ".tmp-photo", "m1-1-0256", "m01-1-256",
        ] {
            #expect(!PreviewDiskCache.isEntry(bucket: PreviewDiskCache.folderName(of: name), name: name), "\(name)")
        }
        #expect(PreviewFactsDiskStore.isEntry(bucket: "03", name: "c6b27df8fdfa6703.facts"))
        #expect(!PreviewFactsDiskStore.isEntry(bucket: "04", name: "c6b27df8fdfa6703.facts"))
        #expect(
            PreviewFactsDiskStore.isEntry(
                bucket: "03", name: ".c6b27df8fdfa6703.facts.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"))
        for name in ["c6b27df8fdfa6703.facts.bak", "notes.facts", entry, ".DS_Store", "C6B27DF8FDFA6703.facts"] {
            #expect(!PreviewFactsDiskStore.isEntry(bucket: "03", name: name), "\(name)")
        }
    }

    // On a disk that ignores case, a cache's folder spelled with other capitals (`previews-1`) is that folder, found
    // under the name the cache gives it; where case is told apart, it is another folder, left alone.
    @Test func aFolderSpelledWithOtherCapitalsIsTheCachesOwnWhereCaseIsIgnored() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        try folder(parent, "previews-1")
        try folder(parent, "PREVIEWS")
        let ignoresCase = FileManager.default.fileExists(atPath: parent.appending("Previews-1").path)
        let folders = try #require(CacheFormats.folders("Previews", in: DiskPath(parent.path)))
        #expect(folders.complete)
        #expect(folders.found.map(\.name) == (ignoresCase ? ["Previews", "Previews-1"] : []))
        #expect(
            CacheFormats.olderFolders("Previews", format: 2, in: DiskPath(parent.path)).map(\.name)
                == (ignoresCase ? ["Previews", "Previews-1"] : []))
    }

    // An older format's folder that is a link is never followed, and the folders found say they aren't all of them.
    @Test func aLinkedFormatsFolderIsntFollowed() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        try folder(parent, "Previews-1")
        try folder(parent, "elsewhere/00")
        try Data("x".utf8).write(to: parent.appending("elsewhere/00/\(entry)"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("Previews").path, withDestinationPath: parent.appending("elsewhere").path)
        let folders = try #require(CacheFormats.folders("Previews", in: DiskPath(parent.path)))
        #expect(folders.found.map(\.name) == ["Previews-1"] && !folders.complete)
        #expect(
            CacheFormats.olderFolders("Previews", format: 2, in: DiskPath(parent.path)).map(\.name) == ["Previews-1"])
        #expect(FileManager.default.fileExists(atPath: parent.appending("elsewhere/00/\(entry)").path))
    }

    // The app's caches are named with the formats their entries are written in.
    @Test func theAppsCachesAreNamedWithTheirFormats() {
        let caches = DiskPath("/Users/me/Library/Caches")
        #expect(
            AppStatePaths.previewsCache(caches: caches).string
                == "/Users/me/Library/Caches/app.browsey.mac/Previews-\(PreviewDiskCache.format)")
        #expect(
            AppStatePaths.previewFactsCache(caches: caches).string
                == "/Users/me/Library/Caches/app.browsey.mac/PreviewFacts-\(PreviewFactsDiskStore.formatVersion)")
    }
}
