// Which of the listing's caches each kind of change keeps: a folder left, one read again as it was, one read again
// with a change, the same items in a new order, and one that couldn't be read
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct ListingChangeTests {
    private func entry(_ path: String, modified: Int64 = 1_700_000_000_000) -> DirectoryEntry {
        let json: [String: Any] = [
            "path": path, "name": NodePath.basename(path), "fileExtension": NodePath.extname(path), "kind": "file",
            "isHidden": false, "isSymlink": false, "modifiedMs": modified, "sizeBytes": 10,
        ]
        let data = (try? JSONSerialization.data(withJSONObject: json)) ?? Data()
        return (try? JSONDecoder().decode(DirectoryEntry.self, from: data))!
    }

    private var items: [DirectoryEntry] { ["/f/a.txt", "/f/b.txt", "/f/c.txt"].map { entry($0) } }

    /// A pane on /f with its caches filled, and what they held.
    private func filled() -> (ContentPaneController, ContentPaneController.ListingCachesForTests) {
        let content = ContentPaneController(
            mode: .details, folderSizes: WindowFolderSizes(backend: FakeJobs(), owner: 1), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 400)
        content.show(folder: "/f", entries: items, selecting: nil, keepingScroll: false)
        content.fillListingCachesForTests()
        return (content, content.listingCachesForTests)
    }

    private typealias Caches = ContentPaneController.ListingCachesForTests

    /// What `before` comes to once the listing changes in a way that lets go of the filter's dates: a new
    /// generation, and with it no date tree and no completed dates.
    private func filterDatesGone(_ before: Caches, reads: ListingReads = ListingReads()) -> Caches {
        var after = before
        after.filterGeneration += 1
        after.listingReads = reads
        after.filterDatesCompleted = false
        after.dateTree = false
        return after
    }

    // Another folder: nothing of the last one's listing is kept, but the ratings asked of it.
    @Test func anotherFolderLetsGoOfAll() {
        let (content, before) = filled()
        content.show(folder: "/g", entries: [entry("/g/x.txt")], selecting: nil, keepingScroll: false)
        var expected = filterDatesGone(before)
        expected.listedIndex = false
        expected.datesTakenAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    // The folder read again as it was, nothing named: the filter's dates and the index stay; the dates taken and the
    // ratings are asked again, as a file in iCloud only may have come down.
    @Test func theSameListingReadAgainKeepsTheFiltersDates() {
        let (content, before) = filled()
        content.show(folder: "/f", entries: items, selecting: nil, keepingScroll: true, changedPaths: [])
        var expected = before
        expected.datesTakenAsked = false
        expected.ratingsAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    // An item named as changed, or everything (nil), or the listing read for other dates: the filter's dates go, and
    // the index stays, as the order didn't change.
    @Test(arguments: [["/f/a.txt"], nil] as [[String]?])
    func aChangeNamedLetsGoOfTheFiltersDatesAndKeepsTheIndex(changed: [String]?) {
        let (content, before) = filled()
        content.show(
            folder: "/f", entries: items, selecting: nil, keepingScroll: true, changedPaths: changed?.map(DiskPath.init)
        )
        var expected = filterDatesGone(before)
        expected.datesTakenAsked = false
        expected.ratingsAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    @Test func otherReadsLetGoOfTheFiltersDatesAndKeepTheIndex() {
        let (content, before) = filled()
        let reads = ListingReads(dateTakenTimeZoneID: "UTC")
        content.show(
            folder: "/f", entries: items, selecting: nil, keepingScroll: true, changedPaths: [], reads: reads)
        var expected = filterDatesGone(before, reads: reads)
        expected.datesTakenAsked = false
        expected.ratingsAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    // An item came: the order is made again, and the index with it.
    @Test func anItemAddedLetsGoOfTheIndex() {
        let (content, before) = filled()
        content.show(
            folder: "/f", entries: items + [entry("/f/d.txt")], selecting: nil, keepingScroll: true,
            changedPaths: ["/f/d.txt"])
        var expected = filterDatesGone(before)
        expected.listedIndex = false
        expected.datesTakenAsked = false
        expected.ratingsAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    // The same items ordered again (not kept where scrolled): the index is put back, as their keys didn't change.
    @Test func theSameItemsOrderedAgainKeepTheIndex() {
        let (content, before) = filled()
        content.show(folder: "/f", entries: items, selecting: nil, keepingScroll: false, changedPaths: [])
        var expected = before
        expected.datesTakenAsked = false
        expected.ratingsAsked = false
        #expect(content.listingCachesForTests == expected)
    }

    // A folder that couldn't be read, this one or another: as another folder, nothing of the listing is kept but the
    // ratings asked.
    @Test(arguments: ["/f", "/g"])
    func aFolderThatCouldntBeReadLetsGoOfAll(folder: String) {
        let (content, before) = filled()
        content.showError(folder: DiskPath(folder), error: FolderReadError(message: "gone", errnum: ENOENT))
        var expected = filterDatesGone(before)
        expected.listedIndex = false
        expected.datesTakenAsked = false
        #expect(content.listingCachesForTests == expected)
    }
}
