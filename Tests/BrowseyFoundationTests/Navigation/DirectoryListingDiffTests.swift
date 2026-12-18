import Testing

@testable import BrowseyFoundation

struct DirectoryListingDiffTests {
    private struct Item: Equatable {
        /// Text, so two spellings of a name are `==` as items: the diff tells them apart by `key` alone.
        var path: String
        var key: DiskPath { DiskPath(path) }
        var name: String
        var isHidden = false
        var sizeBytes: Int?
    }

    private func item(_ path: String, hidden: Bool = false) -> Item {
        Item(path: path, name: String(path.split(separator: "/").last ?? ""), isHidden: hidden)
    }

    // Of the rows that changed, those whose items themselves changed and those that came are told apart from those
    // that changed by what was read with them alone.
    @Test func tellsTheItemsThatChangedFromWhatWasReadWithThem() {
        let one = item("/a/one.txt")
        var sized = one
        sized.sizeBytes = 10
        var grown = sized
        grown.sizeBytes = 20
        let two = item("/a/two.txt")
        // The same item has a size where it had none: read with it, no change of the item.
        let sameItem: (Item, Item) -> Bool = {
            $0.sizeBytes == nil || $1.sizeBytes == nil || $0.sizeBytes == $1.sizeBytes
        }
        let read = DirectoryListingDiff.keepUnchanged(
            shown: [one], next: [sized, two], path: \.key, sameItem: sameItem)
        #expect(read.changedPaths == ["/a/one.txt", "/a/two.txt"])
        #expect(read.itemsChanged.isEmpty && read.came == ["/a/two.txt"])
        let changed = DirectoryListingDiff.keepUnchanged(
            shown: [sized, two], next: [grown, two], path: \.key, sameItem: sameItem)
        #expect(changed.itemsChanged == ["/a/one.txt"] && changed.came.isEmpty)
        // Without `sameItem`, no item is said to have changed itself.
        let untold = DirectoryListingDiff.keepUnchanged(shown: [sized, two], next: [grown, two], path: \.key)
        #expect(untold.changedPaths == ["/a/one.txt"] && untold.itemsChanged.isEmpty)
    }

    @Test func keepsTheItemsOfAFolderReadAgainThatAreStillAsTheyWere() {
        let one = item("/a/one.txt")
        let two = item("/a/two.txt")
        let shown = [one, two]

        // Nothing changed: the listing on screen stays as it is.
        let same = DirectoryListingDiff.keepUnchanged(shown: shown, next: shown.map { $0 }, path: \.key)
        #expect(same.isUnchanged && same.entries == shown && same.changedPaths.isEmpty)

        // One item changed, one came: the one that didn't change is not in changedPaths.
        let changedTwo = item("/a/two.txt", hidden: true)
        let three = item("/a/three.txt")
        let next = DirectoryListingDiff.keepUnchanged(shown: shown, next: [one, changedTwo, three], path: \.key)
        #expect(!next.isUnchanged)
        #expect(next.entries == [one, changedTwo, three])
        #expect(next.changedPaths == ["/a/two.txt", "/a/three.txt"])

        // The new order is kept, with the same items.
        let reordered = DirectoryListingDiff.keepUnchanged(shown: shown, next: [two, one], path: \.key)
        #expect(!reordered.isUnchanged)
        #expect(reordered.entries == [two, one])
        #expect(reordered.changedPaths.isEmpty)
    }

    @Test func duplicatePathUsesFirstOccurrenceInShown() {
        var first = item("/a/dup.txt")
        first.sizeBytes = 10
        var second = item("/a/dup.txt")
        second.sizeBytes = 20

        let matchingFirst = DirectoryListingDiff.keepUnchanged(
            shown: [first, second], next: [first], path: \.key)
        #expect(!matchingFirst.isUnchanged)
        #expect(matchingFirst.changedPaths.isEmpty)

        let matchingSecond = DirectoryListingDiff.keepUnchanged(
            shown: [first, second], next: [second], path: \.key)
        #expect(!matchingSecond.isUnchanged)
        #expect(matchingSecond.changedPaths == ["/a/dup.txt"])
    }

    // Two items whose names differ only in how an accent is spelled, which a disk can keep side by side, are two
    // items: one is not kept as the other, and each is compared with itself.
    @Test func twoSpellingsOfANameAreToldApart() {
        let composed = Item(path: "/a/caf\u{E9}", name: "caf\u{E9}")
        let decomposed = Item(path: "/a/cafe\u{301}", name: "cafe\u{301}")
        #expect(composed == decomposed)
        func bytes(_ paths: [String]) -> [DiskPath] { paths.map(DiskPath.init) }

        // The item was renamed to its other spelling: the listing changed, and the row is drawn again.
        let renamed = DirectoryListingDiff.keepUnchanged(shown: [composed], next: [decomposed], path: \.key)
        #expect(!renamed.isUnchanged)
        #expect(renamed.changedPaths == bytes([decomposed.path]))

        // Both are there, and one changed: that one is drawn again, the other kept.
        var larger = decomposed
        larger.sizeBytes = 7
        let one = DirectoryListingDiff.keepUnchanged(
            shown: [composed, decomposed], next: [composed, larger], path: \.key)
        #expect(!one.isUnchanged)
        #expect(one.changedPaths == bytes([decomposed.path]))

        // Both as they were, in the same order: nothing changed, and both are kept.
        let same = DirectoryListingDiff.keepUnchanged(
            shown: [composed, decomposed], next: [composed, decomposed], path: \.key)
        #expect(same.isUnchanged)
        #expect(same.changedPaths.isEmpty)
    }
}
