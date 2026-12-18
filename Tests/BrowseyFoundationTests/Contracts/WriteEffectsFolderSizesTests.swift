import Testing

@testable import BrowseyFoundation

/// What a write changed of the folder sizes (`pathsChangedForFolderSizes`) and when a rename keeps the folders above
/// (`renamesWithinFolders`).
@Suite struct WriteEffectsFolderSizesTests {
    private func item(
        _ from: String?, _ to: String?, _ status: WriteItemEndStatus = .completed, mode: ClipboardMode? = nil
    ) -> WriteEffectItem {
        WriteEffectItem(
            sourcePath: from.map(DiskPath.init), destinationPath: to.map(DiskPath.init), status: status, mode: mode)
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

    private func moves(_ action: WriteOperationAction, _ items: [WriteEffectItem]) -> [String]? {
        WriteEffects.renamesWithinFolders(action: action, items: items)?.map { "\($0.from) > \($0.to)" }
    }

    @Test func aRenameWithinOneFolderIsToldApart() {
        #expect(moves(.rename, [item("/h/d/a", "/h/d/b")]) == ["/h/d/a > /h/d/b"])
        // Another folder, another write, not finished, or copied: none.
        #expect(moves(.rename, [item("/h/d/a", "/h/e/a")]) == nil)
        #expect(moves(.moveTo, [item("/h/d/a", "/h/d/b")]) == nil)
        #expect(moves(.undo, [item("/h/d/a", "/h/d/b")]) == nil)
        #expect(moves(.rename, [item("/h/d/a", "/h/d/b", .failed)]) == nil)
        #expect(moves(.rename, [item("/h/d/a", "/h/d/b", .cancelled)]) == nil)
        // A rename that copied a sidecar beside it changed a folder's total.
        #expect(
            moves(.rename, [item("/h/d/a.jpg", "/h/d/b.jpg"), item("/h/d/a.xmp", "/h/d/b.xmp", mode: .copy)]) == nil)
        // No change of name moves nothing.
        #expect(moves(.rename, [item("/h/d/a", "/h/d/a")]) == [])
        // Accents spelled two ways are two names.
        #expect(moves(.rename, [item("/h/d/caf\u{E9}", "/h/d/cafe\u{301}")]) == ["/h/d/caf\u{E9} > /h/d/cafe\u{301}"])
    }

    @Test func aRenameOfSeveralIsToldApartWhenEachStayedInItsFolder() {
        // Names swapped, in two folders.
        #expect(
            moves(.batchRename, [item("/h/d/a", "/h/d/b"), item("/h/d/b", "/h/d/a"), item("/h/e/c", "/h/e/C")])
                == ["/h/d/a > /h/d/b", "/h/d/b > /h/d/a", "/h/e/c > /h/e/C"])
        // One skipped: it may have been moved aside for a while and put back, which nothing here says.
        #expect(moves(.batchRename, [item("/h/d/a", "/h/d/b"), item("/h/e/x", nil, .skipped)]) == nil)
        // Two to one name: not what a rename does.
        #expect(moves(.batchRename, [item("/h/d/a", "/h/d/c"), item("/h/d/b", "/h/d/c")]) == nil)
        // One failed, perhaps left under another name ("b 2"), or one put in another folder: none.
        #expect(moves(.batchRename, [item("/h/d/a", "/h/d/b"), item("/h/d/c", "/h/d/c 2", .failed)]) == nil)
        #expect(moves(.batchRename, [item("/h/d/a", "/h/d/b"), item("/h/d/c", "/h/e/c")]) == nil)
        // A copy of a sidecar shared by two pictures, made beside the one renamed.
        #expect(
            moves(.batchRename, [item("/h/d/p.jpg", "/h/d/q.jpg"), item("/h/d/p.xmp", "/h/d/q.xmp", mode: .copy)])
                == nil)
        // An item inside another's old path (search results), or the same item twice: none.
        #expect(moves(.batchRename, [item("/h/d", "/h/D"), item("/h/d/a", "/h/d/b")]) == nil)
        #expect(moves(.batchRename, [item("/h/d/a", "/h/d/b"), item("/h/d/a", "/h/d/c")]) == nil)
    }
}
