// A cache's folders by format: only its own older ones are removed, and only once no build has written them for a day
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

struct CacheFormatsTests {
    /// A previews entry's name, and the test's own recognizer: a cache's entries are what its store names so.
    private let entry = "71D4B438-2471-4341-9271-B05C19739A90-2f2b3fe-1024"
    private let isEntry: (String) -> Bool = PreviewDiskCache.isEntryName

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
        try Data("entry".utf8).write(to: parent.appending("Previews-1/ab/\(entry)"))
        let day = CacheFormats.leftFor
        try age(parent.appending("Previews"), by: day + 60)
        try age(parent.appending("Previews-1"), by: day + 60)
        // A bucket of format 1 was written an hour ago.
        try age(parent.appending("Previews-1/ab"), by: 60 * 60)
        try age(parent.appending("Previews-2/cd"), by: day * 10)
        try age(parent.appending("Previews-2"), by: day * 10)
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: root, isEntry: isEntry).map(\.name) == ["Previews"])
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-1/ab/\(entry)").path))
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
        #expect(CacheFormats.entries(in: cache, isEntry: isEntry) == nil)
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
        for name in ["cache/00", "cache/01"] {
            try folder(parent, name)
            try Data("x".utf8).write(to: parent.appending("\(name)/\(entry)"))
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

    // Each store names its entries one way, and nothing else is one of them.
    @Test func eachStoreKnowsItsOwnEntries() {
        #expect(PreviewDiskCache.isEntryName(entry))
        #expect(PreviewDiskCache.isEntryName("m1a2b3c-ff-256"))
        #expect(PreviewDiskCache.isEntryName(".tmp-0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"))
        for name in ["photo.jpg", ".DS_Store", "entry", "\(entry).jpg", "c6b27df8fdfa6703.facts", "M-1-2"] {
            #expect(!PreviewDiskCache.isEntryName(name), "\(name)")
        }
        #expect(PreviewFactsDiskStore.isEntryName("c6b27df8fdfa6703.facts"))
        #expect(PreviewFactsDiskStore.isEntryName(".c6b27df8fdfa6703.facts.0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"))
        for name in ["c6b27df8fdfa6703.facts.bak", "notes.facts", entry, ".DS_Store", "C6B27DF8FDFA6703.facts"] {
            #expect(!PreviewFactsDiskStore.isEntryName(name), "\(name)")
        }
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
