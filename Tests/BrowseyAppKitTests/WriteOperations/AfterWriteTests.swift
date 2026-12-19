import BrowseyFoundation
import BrowseyOperations
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

private func result(
    _ action: WriteOperationAction, _ items: [WriteOperationItem], targetPath: String? = nil,
    mode: BrowseyOperations.CopyPasteMode? = nil
) -> WriteOperationResult {
    WriteOperationResult(
        operationId: "op-1", action: action, mode: mode, status: .completed, targetPath: targetPath.map(DiskPath.init),
        startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 1),
        summary: CopyPasteOperationSummary(
            topLevelItemCount: 1, totalItemCount: items.count, completedItemCount: items.count, failedItemCount: 0,
            skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
        items: items, error: nil)
}

private func item(
    _ sourcePath: String?, _ destinationPath: String?, _ status: CopyPasteItemResult.Status = .completed
) -> WriteOperationItem {
    WriteOperationItem(
        sourcePath: sourcePath.map(DiskPath.init), destinationPath: destinationPath.map(DiskPath.init), status: status)
}

@Suite struct AfterWriteTests {
    // What a write made is selected, unless results are showing, the person picked
    // something else meanwhile, or it landed in another folder than the one on screen.
    // A path is in a folder by its bytes and a "/" after them: "/" holds only itself, a folder isn't in the one whose
    // name starts it, and a folder spelled with its accent stored otherwise is another folder.
    @Test func aPathIsInAFolderByItsBytesAndASlash() {
        #expect(AfterWrite.isAtOrInside("/", "/"))
        #expect(!AfterWrite.isAtOrInside("/a", "/"))
        #expect(AfterWrite.isAtOrInside("/a", "/a") && AfterWrite.isAtOrInside("/a/b", "/a"))
        #expect(!AfterWrite.isAtOrInside("/ab", "/a") && !AfterWrite.isAtOrInside("/a", "/a/b"))
        #expect(AfterWrite.isAtOrInside("/caf\u{E9}/x", "/caf\u{E9}"))
        #expect(!AfterWrite.isAtOrInside("/cafe\u{301}/x", "/caf\u{E9}"))
        #expect(!AfterWrite.isAtOrInside("/caf\u{E9}/x", "/cafe\u{301}"))
    }

    @Test func whatAWriteMadeIsSelectedOnlyInTheFolderOnScreenWithNothingElsePicked() {
        let pasted = result(
            .paste,
            [
                item("/Users/demo/a.txt", "/Users/demo/Folder/a.txt"),
                item("/Users/demo/b.txt", "/Users/demo/Folder/b.txt"),
                item("/Users/demo/c.txt", "/Users/demo/Folder/c.txt", .failed),
            ], targetPath: "/Users/demo/Folder")
        func selection(in folder: String = "/Users/demo/Folder", searching: Bool = false, changed: Bool = false)
            -> [String]?
        {
            AfterWrite.selection(
                pasted, currentPath: DiskPath(folder), isSearching: searching, selectionChanged: changed)?
                .map(\.string)
        }
        #expect(selection() == ["/Users/demo/Folder/a.txt", "/Users/demo/Folder/b.txt"])
        #expect(selection(searching: true) == nil)
        #expect(selection(changed: true) == nil)
        #expect(selection(in: "/Users/demo") == nil)
        #expect(
            AfterWrite.selection(
                result(.paste, [item("/Users/demo/a.txt", nil, .failed)], targetPath: "/Users/demo/Folder"),
                currentPath: "/Users/demo/Folder", isSearching: false, selectionChanged: false) == nil)
    }

    // The folder on screen and the folder a write names are both as the listing spells them: what the write made is
    // selected there by their bytes. A folder spelled with its accent the other way may be the same folder or a twin a
    // disk can keep: what was made is handed on for the pane to ask the disk which (`BrowserPane.writeEndShown`).
    @Test func whatAWriteMadeIsSelectedInItsFolderByItsBytes() {
        // As bytes: `String`'s own `==` takes the two spellings for one.
        func selection(_ result: WriteOperationResult, in folder: String) -> [[UInt8]]? {
            AfterWrite.selection(result, currentPath: DiskPath(folder), isSearching: false, selectionChanged: false)?
                .map { Array($0.string.utf8) }
        }
        func bytes(_ paths: String...) -> [[UInt8]] { paths.map { Array($0.utf8) } }
        let composed = "/Users/demo/caf\u{E9}"
        let decomposed = "/Users/demo/cafe\u{301}"
        let converted = result(
            .convertImages,
            [item(composed + "/a.png", composed + "/a.jpg"), item(composed + "/b.png", composed + "/b.jpg")],
            targetPath: composed)
        #expect(selection(converted, in: decomposed) == bytes(composed + "/a.jpg", composed + "/b.jpg"))
        #expect(selection(converted, in: composed) == bytes(composed + "/a.jpg", composed + "/b.jpg"))
        let renamed = result(.rename, [item(composed + "/old", composed + "/new")])
        #expect(selection(renamed, in: decomposed) == bytes(composed + "/new"))
        #expect(selection(renamed, in: composed) == bytes(composed + "/new"))
        // New Folder with Selection: the folder it made beside its items.
        let gathered = result(
            .newFolderWithSelection,
            [item(composed + "/a.png", composed + "/untitled folder/a.png")],
            targetPath: composed + "/untitled folder")
        #expect(selection(gathered, in: decomposed) == bytes(composed + "/untitled folder"))
        #expect(selection(gathered, in: composed) == bytes(composed + "/untitled folder"))
        // Case counts, and another folder is another folder.
        #expect(selection(converted, in: "/Users/demo/Caf\u{E9}") == nil)
        #expect(selection(gathered, in: "/Users/demo/Caf\u{E9}") == nil)
        #expect(selection(gathered, in: "/Users/demo") == nil)
    }

    private let renamed = result(.rename, [item("/Users/demo/tmp/old-name", "/Users/demo/tmp/new-name")])

    @Test func remapsTheRefreshedPathAfterARenameInsideTheCurrentFolder() {
        #expect(AfterWrite.refreshPath(renamed, currentPath: "/Users/demo/tmp/old-name") == "/Users/demo/tmp/new-name")
        #expect(
            AfterWrite.refreshPath(renamed, currentPath: "/Users/demo/tmp/old-name/child/grandchild")
                == "/Users/demo/tmp/new-name/child/grandchild")
    }

    // A folder renamed is the folder on screen still, followed to its new name; one trashed leaves for its parent,
    // another folder.
    @Test func saysWhetherTheFolderOnScreenWasFollowedToItsNewPlace() {
        #expect(AfterWrite.refreshPlace(renamed, currentPath: "/Users/demo/tmp/old-name").followsMove)
        #expect(!AfterWrite.refreshPlace(renamed, currentPath: "/Users/demo/elsewhere").followsMove)
        let trashed = result(.trash, [item("/Users/demo/tmp/old-name", nil)])
        let left = AfterWrite.refreshPlace(trashed, currentPath: "/Users/demo/tmp/old-name")
        #expect(left.path == "/Users/demo/tmp" && !left.followsMove)
    }

    @Test func fallsBackToTheParentPathAfterTrashingTheSelectedTreeFolder() {
        let trashed = result(.trash, [item("/Users/demo/tmp/old-name", nil)])

        #expect(AfterWrite.refreshPath(trashed, currentPath: "/Users/demo/tmp/old-name") == "/Users/demo/tmp")
        #expect(
            AfterWrite.treeSelectionPath(trashed, selectedTreePath: "/Users/demo/tmp/old-name/child")
                == "/Users/demo/tmp")
    }

    @Test func followsAFolderMovedByCutAndPasteOrADragButNotOneCopied() {
        func pasted(_ mode: BrowseyOperations.CopyPasteMode) -> WriteOperationResult {
            result(
                .paste, [item("/Users/demo/Folder", "/Users/demo/Other/Folder")], targetPath: "/Users/demo/Other",
                mode: mode)
        }

        #expect(
            AfterWrite.refreshPath(pasted(.cut), currentPath: "/Users/demo/Folder/Inner")
                == "/Users/demo/Other/Folder/Inner")
        #expect(
            AfterWrite.treeSelectionPath(pasted(.cut), selectedTreePath: "/Users/demo/Folder")
                == "/Users/demo/Other/Folder")
        #expect(
            AfterWrite.refreshPath(pasted(.copy), currentPath: "/Users/demo/Folder/Inner") == "/Users/demo/Folder/Inner"
        )
        #expect(AfterWrite.treeSelectionPath(pasted(.copy), selectedTreePath: "/Users/demo/Folder") == nil)
    }

    @Test func tellsWhatAWriteTookOutOfItsFolderTrashedDeletedOrMovedElsewhereNotRenamed() {
        func left(
            _ action: WriteOperationAction, _ from: String, _ to: String?, mode: BrowseyOperations.CopyPasteMode? = nil
        )
            -> [String]
        {
            AfterWrite.pathsLeftByWrite(result(action, [item(from, to)], mode: mode)).map(\.string)
        }

        #expect(left(.trash, "/a/x", nil) == ["/a/x"])
        #expect(left(.deleteImmediately, "/a/x", nil) == ["/a/x"])
        #expect(left(.moveTo, "/a/x", "/b/x") == ["/a/x"])
        #expect(left(.paste, "/a/x", "/b/x", mode: .cut) == ["/a/x"])
        // A rename stays in its folder, and a copy leaves the original where it was.
        #expect(left(.rename, "/a/x", "/a/y") == [])
        #expect(left(.paste, "/a/x", "/b/x", mode: .copy) == [])
    }

    @Test func remapsTreeSelectionAfterARenameWhenTheSelectedNodeIsInsideTheRenamedFolder() {
        #expect(
            AfterWrite.treeSelectionPath(renamed, selectedTreePath: "/Users/demo/tmp/old-name/child")
                == "/Users/demo/tmp/new-name/child")
    }

    @Test func remapsTreeSelectionAfterARenameWhenTheRenamedFolderItselfIsSelected() {
        #expect(
            AfterWrite.treeSelectionPath(renamed, selectedTreePath: "/Users/demo/tmp/old-name")
                == "/Users/demo/tmp/new-name")
    }

    @Test func reloadsImpactedDestinationBranchesAsWellAsTheirParentsForACompletedSubtreeMove() {
        let moved = result(
            .moveTo,
            [
                item("/Users/demo/source-folder", "/Users/demo/target/source-folder"),
                item("/Users/demo/source-folder/child.txt", "/Users/demo/target/source-folder/child.txt"),
                item(
                    "/Users/demo/source-folder/nested/deep.txt", "/Users/demo/target/source-folder/nested/deep.txt"),
            ])

        #expect(
            AfterWrite.treeReloadPaths(moved) == [
                "/Users/demo", "/Users/demo/target", "/Users/demo/target/source-folder",
            ])
    }
}

// A window other than the one that ran an operation is sent only the items it needs of the result
// (itemsForOtherWindows). What it does with them must come out as with all of them: the folder sizes it forgets and
// the folders its tabs follow.
@Suite struct OtherWindowsWriteResultTests {
    private func tab(at path: DiskPath) -> TabSnapshot {
        TabSnapshot(
            currentPath: path, historyPaths: [path], historyIndex: 0, treeRootPath: path,
            selectedTreeItemID: .filesystem(path))
    }

    private func moves(_ result: WriteOperationResult) -> [PathMove] {
        ExplorerTabs.collectFollowedMoves(result.action, items: result.items.map(\.effect))
    }

    // Every path the items name, the folders above them, and a few inside them.
    private func probes(_ full: WriteOperationResult) -> [String] {
        var probes: Set<String> = ["/", "/Users", "/elsewhere/x"]
        for path in full.changedPaths {
            let scalars = Array(path.string.unicodeScalars)
            for index in 1...scalars.count where index == scalars.count || scalars[index] == "/" {
                probes.insert(String(String.UnicodeScalarView(scalars[..<index])))
            }
            probes.insert("\(path)/inside")
            probes.insert("\(path)/inside/deeper")
            probes.insert("\(path) 2")
        }
        return probes.sorted()
    }

    @discardableResult
    private func expectSameForOtherWindows(_ full: WriteOperationResult) -> WriteOperationResult {
        var compact = full
        compact.items = full.itemsForOtherWindows
        let fullChanges = ChangeMatcher(changedPaths: full.changedPaths)
        let compactChanges = ChangeMatcher(changedPaths: compact.changedPaths)
        let fullMoves = moves(full)
        let compactMoves = moves(compact)
        for probe in probes(full) {
            // Folder sizes: forgotten at or inside a change, measured again around one.
            #expect(compactChanges.holdsChange(DiskPath(probe)) == fullChanges.holdsChange(DiskPath(probe)), "\(probe)")
            #expect(
                compactChanges.isAtOrInsideChange(DiskPath(probe)) == fullChanges.isAtOrInsideChange(DiskPath(probe)),
                "\(probe)")
            // Tabs: where a tab showing the probe goes.
            #expect(
                ExplorerTabs.followMovedItems(tab(at: DiskPath(probe)), compactMoves)
                    == ExplorerTabs.followMovedItems(tab(at: DiskPath(probe)), fullMoves), "\(probe)")
        }
        return compact
    }

    @Test func leavesOutAllButOneItemInEachFolderInsideAPastedFolder() {
        func inFolder(_ path: String, _ status: CopyPasteItemResult.Status = .completed) -> WriteOperationItem {
            item("/Users/me/Folder\(path)", "/Users/me/b/Folder\(path)", status)
        }
        let compact = expectSameForOtherWindows(
            result(
                .paste,
                [inFolder("")] + ["a", "b", "c"].map { inFolder("/\($0).txt") } + [
                    inFolder("/Inner/d.txt", .failed), inFolder("/Inner/e.txt"),
                    item("/Users/me/f.txt", "/Users/me/b/f.txt"),
                ], targetPath: "/Users/me/b"))
        #expect(
            compact.items.map(\.sourcePath) == [
                "/Users/me/Folder", "/Users/me/Folder/a.txt", "/Users/me/Folder/Inner/d.txt", "/Users/me/f.txt",
            ])
    }

    @Test func keepsWhatMovedInsideAFolderWhoseOwnMoveFailed() {
        let compact = expectSameForOtherWindows(
            result(
                .moveTo,
                [
                    item("/Users/me/Folder", "/Volumes/Disk/Folder", .failed),
                    item("/Users/me/Folder/a.txt", "/Volumes/Disk/Folder/a.txt"),
                    item("/Users/me/Folder/Inner", "/Volumes/Disk/Folder/Inner"),
                    item("/Users/me/Folder/Inner/b.txt", "/Volumes/Disk/Folder/Inner/b.txt"),
                    item("/Users/me/Folder/Inner/c.txt", "/Volumes/Disk/Folder/Inner/c.txt"),
                ]))
        #expect(
            compact.items.map(\.sourcePath) == [
                "/Users/me/Folder", "/Users/me/Folder/a.txt", "/Users/me/Folder/Inner", "/Users/me/Folder/Inner/b.txt",
            ])
    }

    @Test func keepsARenamedItemPutBackUnderAnotherName() {
        expectSameForOtherWindows(
            result(
                .batchRename,
                [
                    item("/Users/me/a", "/Users/me/b"), item("/Users/me/b", "/Users/me/b 2", .failed),
                    item("/Users/me/a/x", "/Users/me/b/x", .failed),
                ]))
    }

    @Test func keepsEveryItemATrashOrAnUndoMovedOnItsOwn() {
        expectSameForOtherWindows(
            result(.trash, [item("/Users/me/a", nil), item("/Users/me/a/b", nil), item("/Users/me/c", nil, .failed)]))
        expectSameForOtherWindows(
            result(
                .undo,
                [
                    item("/Users/me/b/Folder", "/Users/me/Folder"), item("/Users/me/copy.txt", nil),
                    item("/Users/me/Folder/x", "/Users/me/x", .skipped),
                ]))
    }

    // Paths drawn from a few names, so that items fall inside one another in every way.
    @Test func doesAsAllTheItemsWouldForAnyOperation() {
        // A small seeded generator, worked in doubles.
        var seed = 7.0
        func random(_ count: Int) -> Int {
            seed = (seed * 1_103_515_245 + 12_345).truncatingRemainder(dividingBy: 2_147_483_648)
            return Int(seed.truncatingRemainder(dividingBy: Double(count)))
        }
        let names = ["a", "b", "a b", "c"]
        func randomPath() -> String {
            var path = "/u"
            var depth = random(4)
            while depth >= 0 {
                path += "/\(names[random(names.count)])"
                depth -= 1
            }
            return path
        }
        let actions: [WriteOperationAction] = [.paste, .moveTo, .rename, .batchRename, .undo]
        let statuses: [CopyPasteItemResult.Status] = [.completed, .failed, .skipped, .cancelled]
        for _ in 0..<300 {
            let count = 1 + random(8)
            var items: [WriteOperationItem] = []
            for _ in 0..<count {
                let source = random(10) == 0 ? nil : randomPath()
                let destination = random(6) == 0 ? nil : randomPath()
                items.append(item(source, destination, statuses[random(statuses.count)]))
            }
            let action = actions[random(actions.count)]
            expectSameForOtherWindows(result(action, items, targetPath: random(2) == 0 ? randomPath() : nil))
        }
    }

    // A Trash or a move of 20,000 items from one folder ends without holding up the window: what is read again and
    // what left the folder take time in proportion to the paths, not to their square.
    @Test func whatAWriteOfManyItemsLeavesBehindIsWorkedOutQuickly() {
        let count = 20_000
        let trashed = result(
            .trash, (0..<count).map { item("/Users/demo/Big/file-\($0)", "/Users/demo/.Trash/file-\($0)") })
        let moved = result(
            .paste, (0..<count).map { item("/Users/demo/Big/file-\($0)", "/Users/demo/Other/file-\($0)") },
            targetPath: "/Users/demo/Other", mode: .cut)

        let (outcome, seconds) = CPUTime.measureThread {
            (
                AfterWrite.treeReloadPaths(trashed), AfterWrite.pathsLeftByWrite(trashed),
                AfterWrite.treeReloadPaths(moved), AfterWrite.pathsLeftByWrite(moved)
            )
        }

        #expect(outcome.0.count == count + 2)
        #expect(outcome.1.count == count)
        #expect(outcome.2.count == count + 2)
        #expect(outcome.3.count == count)
        #expect(seconds < 2, "took \(seconds) s of CPU time")
    }

    // A pane that didn't start the write is read again only when the write had to do with its folder.
    @Test func aWriteTouchesTheFoldersItsItemsWereInAndWentIntoAndTheItemsThemselves() throws {
        let moved = result(
            .paste,
            [
                item("/Users/demo/From/a.txt", "/Users/demo/Into/a.txt"),
                item("/Users/demo/From/Sub", "/Users/demo/Into/Sub"),
                item("/Users/demo/Elsewhere/c.txt", "/Users/demo/Into/c.txt", .failed),
            ], targetPath: "/Users/demo/Into", mode: .cut)
        let touched = try #require(AfterWrite.touched(moved))
        for folder in ["/Users/demo/From", "/Users/demo/Into", "/Users/demo/Elsewhere"] {
            #expect(touched.mayShow(in: DiskPath(folder)), "\(folder)")
        }
        // A folder that was moved, and one inside it, are somewhere else now.
        #expect(touched.mayShow(in: "/Users/demo/From/Sub"))
        #expect(touched.mayShow(in: "/Users/demo/From/Sub/Deep"))
        for folder in ["/Users/demo", "/Users/demo/Other", "/Users/demo/From 2", "/Users/demo/Into/Other", "/"] {
            #expect(!touched.mayShow(in: DiskPath(folder)), "\(folder)")
        }

        // A write into an empty folder made nothing yet says where it went; what a Replace put aside counts too.
        var replaced = result(.paste, [], targetPath: "/Users/demo/Into")
        replaced.replacedPaths = ["/Users/demo/Aside/old.txt"]
        let aside = try #require(AfterWrite.touched(replaced))
        #expect(aside.mayShow(in: "/Users/demo/Into"))
        #expect(aside.mayShow(in: "/Users/demo/Aside"))
        #expect(!aside.mayShow(in: "/Users/demo/From"))

        // What went to the Trash, and what an Undo or Redo did, isn't all among the items.
        for action: WriteOperationAction in [.trash, .undo, .redo] {
            #expect(AfterWrite.touched(result(action, [item("/Users/demo/From/a.txt", nil)])) == nil)
        }
    }
}
