import Testing

@testable import BrowseyFoundation

/// What a write changed of the folder sizes (`pathsChangedForFolderSizes`) and when a rename keeps the folders above
/// (`renameWithinOneFolder`).
@Suite struct WriteEffectsFolderSizesTests {
    private func item(
        _ from: String?, _ to: String?, _ status: WriteItemEndStatus = .completed, mode: ClipboardMode? = nil
    ) -> WriteEffectItem {
        WriteEffectItem(sourcePath: from, destinationPath: to, status: status, mode: mode)
    }

    @Test func aWriteNamingEveryItemForgetsWhatItPlacedNotTheFolderItWroteIn() {
        let placed = [item("/x/a", "/h/a"), item("/x/b", "/h/b", .skipped)]
        for action in [
            WriteOperationAction.paste, .copyTo, .duplicate, .extract, .compress, .convertImages, .makeAlias,
            .makeSymbolicLink,
        ] {
            #expect(
                WriteEffects.pathsChangedForFolderSizes(
                    action: action, targetPath: "/h", items: placed, trashedPaths: []) == ["/h/a"], "\(action)")
        }
        // Move To, a batch rename, a paste of what was cut, and an item a paste moved forget where their items were too.
        let moved = [item("/x/a", "/h/a")]
        for action in [WriteOperationAction.moveTo, .batchRename] {
            #expect(
                WriteEffects.pathsChangedForFolderSizes(
                    action: action, targetPath: "/h", items: moved, trashedPaths: [])
                    == ["/x/a", "/h/a"])
        }
        #expect(
            WriteEffects.pathsChangedForFolderSizes(
                action: .paste, cut: true, targetPath: "/h", items: moved, trashedPaths: []) == ["/x/a", "/h/a"])
        #expect(
            WriteEffects.pathsChangedForFolderSizes(
                action: .paste, targetPath: "/h", items: [item("/x/a", "/h/a", mode: .cut), item("/x/b", "/h/b")],
                trashedPaths: []) == ["/x/a", "/h/a", "/h/b"])
        // What a Replace took away: where it went in the Trash, and where it was.
        #expect(
            WriteEffects.pathsChangedForFolderSizes(
                action: .paste, targetPath: "/h", items: [item("/x/a", "/h/a")], trashedPaths: ["/t/a"],
                replacedPaths: ["/h/a"]) == ["/h/a", "/t/a"])
    }

    @Test func aMergeOrAWriteCutShortForgetsTheFolderItWroteInWhole() {
        let placed = [item("/x/a", "/h/a")]
        #expect(
            WriteEffects.pathsChangedForFolderSizes(
                action: .paste, targetPath: "/h", items: placed, trashedPaths: [], merged: true) == ["/h", "/x/a"])
        for status in [WriteItemEndStatus.failed, .cancelled] {
            #expect(
                WriteEffects.pathsChangedForFolderSizes(
                    action: .paste, targetPath: "/h", items: placed + [item("/x/b", "/h/b", status)], trashedPaths: [])
                    == ["/h", "/x/a", "/x/b"])
        }
        // Writes that don't name every item they put in a folder keep today's rule.
        #expect(
            WriteEffects.pathsChangedForFolderSizes(
                action: .newFolderWithSelection, targetPath: "/h/new", items: placed, trashedPaths: [])
                == ["/h/new", "/x/a", "/h/a"])
    }

    @Test func aRenameWithinOneFolderIsToldApart() {
        let within = WriteEffects.renameWithinOneFolder(action: .rename, items: [item("/h/d/a", "/h/d/b")])
        #expect(within?.from == "/h/d/a" && within?.to == "/h/d/b")
        // Another folder, another write, more than one item, not finished, or no change: not one.
        #expect(WriteEffects.renameWithinOneFolder(action: .rename, items: [item("/h/d/a", "/h/e/a")]) == nil)
        #expect(WriteEffects.renameWithinOneFolder(action: .batchRename, items: [item("/h/d/a", "/h/d/b")]) == nil)
        #expect(
            WriteEffects.renameWithinOneFolder(
                action: .rename, items: [item("/h/d/a", "/h/d/b"), item("/h/d/c", "/h/d/e")]) == nil)
        #expect(WriteEffects.renameWithinOneFolder(action: .rename, items: [item("/h/d/a", "/h/d/b", .failed)]) == nil)
        #expect(WriteEffects.renameWithinOneFolder(action: .rename, items: [item("/h/d/a", "/h/d/a")]) == nil)
        // Accents spelled two ways are two names.
        #expect(
            WriteEffects.renameWithinOneFolder(action: .rename, items: [item("/h/d/caf\u{E9}", "/h/d/cafe\u{301}")])
                != nil)
    }
}
