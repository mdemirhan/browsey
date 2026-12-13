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

    // A cache's entries are its own files alone: in one of its folders of entries and named as the cache names them.
    // A file of someone's, a folder named like a bucket that is a file, one spelled otherwise, and anything through a
    // link (the cache's folder, a folder of entries, or an entry put in place by one) are none of them; a folder of
    // entries that can't be read is passed over, the others still walked.
    @Test func theEntriesAreTheCachesOwnOnly() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        for name in ["cache/00", "cache/ff", "cache/01", "cache/03", "cache/notes", "cache/AB", "linked/00", "kept"] {
            try folder(parent, name)
        }
        let temporary = ".tmp-0A1B2C3D-4E5F-6071-8293-A4B5C6D7E8F9"
        let inLinkedBucket = Self.entry(in: "02")
        let linkedEntry = Self.entry(in: "01")
        let unreadable = Self.entry(in: "03")
        for file in [
            "cache/00/\(entry)", "cache/ff/\(temporary)", "cache/01/photo.jpg", "cache/notes/\(entry)",
            "cache/AB/\(entry)", "cache/keep.txt", "linked/00/\(entry)", "linked/00/\(inLinkedBucket)", "kept/file",
            "cache/03/\(unreadable)",
        ] {
            try Data(repeating: 1, count: 5000).write(to: parent.appending(file))
        }
        try Data("x".utf8).write(to: parent.appending("cache/1a"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("cache/02").path, withDestinationPath: parent.appending("linked/00").path)
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("cache/01/\(linkedEntry)").path,
            withDestinationPath: parent.appending("kept/file").path)
        let bucket03 = parent.appending("cache/03").path
        try FileManager.default.setAttributes([.posixPermissions: 0], ofItemAtPath: bucket03)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bucket03) }
        let cache = DiskPath(parent.appending("cache").path)
        let found = CacheFormats.entries(in: cache, isEntry: isEntry).map { NodePath.basename($0.path) }.sorted()
        #expect(found == [temporary, entry].sorted())
        #expect(CacheFormats.entries(in: cache, isEntry: isEntry).allSatisfy { $0.bytes > 0 })
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: bucket03)

        // The cache's folder replaced by a link to another: nothing in that one is an entry.
        try FileManager.default.removeItem(at: parent.appending("cache"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("cache").path, withDestinationPath: parent.appending("linked").path)
        #expect(CacheFormats.entries(in: cache, isEntry: isEntry).isEmpty)
        #expect(CacheFormats.entries(in: DiskPath(parent.appending("none").path), isEntry: isEntry).isEmpty)
    }

    // An older folder takes only the cache's own entries with it: a file of someone's left in it keeps it, and the
    // folder of entries it is in, where they are; the folder goes once nothing else is in it.
    @Test func anOlderFolderKeepsWhatIsntTheCaches() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        let root = DiskPath(parent.path)
        for name in ["Previews-1/00", "Previews-1/ab", "Previews/00"] { try folder(parent, name) }
        try Data("entry".utf8).write(to: parent.appending("Previews-1/00/\(entry)"))
        try Data("entry".utf8).write(to: parent.appending("Previews-1/ab/\(Self.entry(in: "ab"))"))
        try Data("mine".utf8).write(to: parent.appending("Previews-1/ab/notes.txt"))
        try Data("entry".utf8).write(to: parent.appending("Previews/00/\(entry)"))
        let later = Date().timeIntervalSince1970 + CacheFormats.leftFor * 2
        #expect(
            CacheFormats.removeOlder("Previews", format: 2, in: root, isEntry: isEntry, now: later).map(\.name)
                == ["Previews"])
        let left = try FileManager.default.subpathsOfDirectory(atPath: parent.appending("Previews-1").path).sorted()
        #expect(left == ["ab", "ab/notes.txt"])
        #expect(!FileManager.default.fileExists(atPath: parent.appending("Previews").path))
    }

    // An older folder whose last write can't be told (it can't be listed) is left, its entries with it.
    @Test func anOlderFolderWhoseLastWriteCantBeToldIsLeft() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        try folder(parent, "Previews-1/00")
        try Data("entry".utf8).write(to: parent.appending("Previews-1/00/\(entry)"))
        try age(parent.appending("Previews-1/00"), by: CacheFormats.leftFor * 2)
        try age(parent.appending("Previews-1"), by: CacheFormats.leftFor * 2)
        let older = parent.appending("Previews-1").path
        try FileManager.default.setAttributes([.posixPermissions: 0o311], ofItemAtPath: older)
        defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: older) }
        #expect(CacheFormats.lastWritten(DiskPath(older)) == nil)
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: DiskPath(parent.path), isEntry: isEntry).isEmpty)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: older)
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-1/00/\(entry)").path))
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

    // An older format's folder that is a link is never followed, and what it leads to stays.
    @Test func aLinkedFormatsFolderIsntFollowed() throws {
        let parent = try TemporaryDirectory()
        defer { parent.remove() }
        try folder(parent, "Previews-1")
        try folder(parent, "elsewhere/00")
        try Data("x".utf8).write(to: parent.appending("elsewhere/00/\(entry)"))
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("Previews").path, withDestinationPath: parent.appending("elsewhere").path)
        #expect(
            CacheFormats.olderFolders("Previews", format: 2, in: DiskPath(parent.path)).map(\.name) == ["Previews-1"])
        let later = Date().timeIntervalSince1970 + CacheFormats.leftFor * 2
        _ = CacheFormats.removeOlder("Previews", format: 2, in: DiskPath(parent.path), isEntry: isEntry, now: later)
        #expect(FileManager.default.fileExists(atPath: parent.appending("elsewhere/00/\(entry)").path))
        // The caches' folder itself a link: nothing in it is looked for.
        try FileManager.default.createSymbolicLink(
            atPath: parent.appending("caches").path, withDestinationPath: parent.path)
        #expect(CacheFormats.olderFolders("Previews", format: 2, in: DiskPath(parent.appending("caches").path)).isEmpty)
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
