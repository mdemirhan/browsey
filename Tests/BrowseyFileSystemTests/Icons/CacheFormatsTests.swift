// A cache's folders by format: only its own older ones are removed, and only once no build has written them for a day
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

struct CacheFormatsTests {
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
        try Data("entry".utf8).write(to: parent.appending("Previews-1/ab/entry"))
        let day = CacheFormats.leftFor
        try age(parent.appending("Previews"), by: day + 60)
        try age(parent.appending("Previews-1"), by: day + 60)
        // A bucket of format 1 was written an hour ago.
        try age(parent.appending("Previews-1/ab"), by: 60 * 60)
        try age(parent.appending("Previews-2/cd"), by: day * 10)
        try age(parent.appending("Previews-2"), by: day * 10)
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: root).map(\.name) == ["Previews"])
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-1/ab/entry").path))
        // A day later, nothing has written it since.
        let later = Date().timeIntervalSince1970 + day
        #expect(CacheFormats.removeOlder("Previews", format: 2, in: root, now: later).map(\.name) == ["Previews-1"])
        #expect(!FileManager.default.fileExists(atPath: parent.appending("Previews-1").path))
        #expect(FileManager.default.fileExists(atPath: parent.appending("Previews-2/cd").path))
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
