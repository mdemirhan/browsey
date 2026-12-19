import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

/// What the app's own writes on a real disk tell the folder sizes: a tag and Locked change no size, a rename within one
/// folder keeps the folders above it, and the read and write settings and a move elsewhere forget as before.
@MainActor
@Suite(.serialized, .localOperationHang)
struct FolderSizeForgettingTests {
    /// What the coordinator told the caches.
    @MainActor final class Told {
        var forgot: [[String]] = []
        var listingsOnly = 0
        var renamed: [[String]] = []
        var added: [[AddedItem]] = []

        var caches: WriteCaches {
            WriteCaches(
                forget: { [weak self] changed, _ in self?.forgot.append(changed.map(\.string)) },
                forgetListings: { [weak self] _ in self?.listingsOnly += 1 },
                renamed: { [weak self] moves in self?.renamed.append(moves.map { "\($0.from) > \($0.to)" }) },
                added: { [weak self] items in self?.added.append(items) })
        }
    }

    @Test func lockedAndHiddenForgetNoSizeTheReadAndWriteSettingsDo() async throws {
        try await withUndoFolder { root, trashDir in
            let a = "\(root)/a.txt"
            try UndoDisk.write(a, "x")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)
            let visit = PermissionsVisit()

            _ = try await t.coordinator.changePermissions(.hidden(true), paths: [a].map(DiskPath.init), visit: visit)
            #expect(told.listingsOnly == 1 && told.forgot.isEmpty)
            _ = try await t.coordinator.changePermissions(.mode(0o600), paths: [a].map(DiskPath.init), visit: visit)
            #expect(told.forgot == [[a]])
            await t.shutDown()
        }
    }

    @Test func aTagForgetsNoSizeOnADiskThatKeepsItWithTheFile() async throws {
        try await withUndoFolder { root, trashDir in
            let a = "\(root)/a.txt"
            try UndoDisk.write(a, "x")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)

            _ = try await t.coordinator.changeTags(
                .color(.red, name: "Red"), paths: [a].map(DiskPath.init), visit: TagsVisit())

            // The temporary folder is on the startup disk, which keeps a tag with the file, in no "._" file.
            #expect(told.listingsOnly == 1 && told.forgot.isEmpty)
            await t.shutDown()
        }
    }

    @Test func aRenameWithinOneFolderKeepsTheFoldersAboveAMoveElsewhereDoesnt() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/d/inner")
            try UndoDisk.mkdir("\(root)/e")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)

            try await t.rename("\(root)/d/inner", "renamed")
            #expect(told.renamed == [["\(root)/d/inner > \(root)/d/renamed"]])
            #expect(told.forgot.isEmpty)
            await t.shutDown()
        }
    }

    @Test func aRenameOfSeveralKeepsTheFoldersAboveNamesSwappedOrNot() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/d/a")
            try UndoDisk.mkdir("\(root)/d/b")
            try UndoDisk.write("\(root)/d/c.txt", "x")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)

            try await t.batchRename([
                ("\(root)/d/a", "b", true), ("\(root)/d/b", "a", true), ("\(root)/d/c.txt", "e.txt", false),
            ])

            #expect(told.forgot.isEmpty)
            #expect(
                told.renamed.map { $0.sorted() }
                    == [
                        [
                            "\(root)/d/a > \(root)/d/b", "\(root)/d/b > \(root)/d/a",
                            "\(root)/d/c.txt > \(root)/d/e.txt",
                        ]
                    ])
            await t.shutDown()
        }
    }

    @Test func newFolderAndNewFileAreTakenIntoTheSizesAboveWithWhatTheyAre() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/d")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)

            try await t.newFolder("\(root)/d", "made")
            _ = try await t.finish(
                t.coordinator.createFile(
                    parentDirectoryPath: "\(root)/d", fileName: "new.txt", contents: Data("hello".utf8),
                    action: .newFile, window: t.window))

            #expect(told.forgot.isEmpty)
            #expect(told.added.map { $0.map(\.path) } == [["\(root)/d/made"], ["\(root)/d/new.txt"]])
            #expect(told.added.first?.first?.item.kind == .folder)
            let file = told.added.last?.first?.item
            #expect(file?.kind == .file && file?.sizeBytes == 5 && (file?.diskBytes ?? 0) > 0)
            await t.shutDown()
        }
    }

    // An Undo of New Folder with Selection takes the items out of the folder, then puts the folder in the Trash: its
    // size still counts them, so it is forgotten, not taken into the Trash's.
    @Test func aFolderEmptiedBeforeItGoesToTheTrashIsForgotten() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/d")
            try UndoDisk.write("\(root)/d/a.txt", "x")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)
            try await t.newFolderWithSelection("\(root)/d", ["\(root)/d/a.txt"])
            told.forgot = []

            try await t.undo()

            let inTrash = UndoDisk.names(trashDir)
            #expect(inTrash.contains { $0.hasSuffix("untitled folder") }, "\(inTrash)")
            #expect(told.forgot.contains { $0.contains("\(root)/d/untitled folder") }, "\(told.forgot)")
            await t.shutDown()
        }
    }

    // A folder put in the Trash with nothing taken out of it first is taken off the sizes, not forgotten.
    @Test func aFolderPutInTheTrashAsItIsIsTakenOffTheSizes() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/d/f")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)

            try await t.trash("\(root)/d/f")

            #expect(!told.forgot.contains { $0.contains("\(root)/d/f") }, "\(told.forgot)")
            await t.shutDown()
        }
    }
}

/// What an Undo or Redo of a merge forgets of the folder sizes: the folder holding each folder merged into, whole, as
/// it may be stored under another spelling of the name the merge reports.
@Suite struct UndoOfAMergeForgettingTests {
    @Test func theFoldersHoldingEachMergeAreForgottenWhole() {
        let inner = UndoStep.merged(UndoStep.Merged(from: "/x/photos/raw", to: "/h/Pictures/photos/raw", units: []))
        let outer = UndoStep.merged(
            UndoStep.Merged(from: "/x/photos", to: "/h/Pictures/photos", units: [UndoUnit(steps: [inner])]))
        let units = [UndoUnit(steps: [outer]), UndoUnit(steps: [])]

        #expect(
            WriteCoordinator.foldersHoldingMerges(units, .undo) == ["/h/Pictures", "/h/Pictures/photos"])
        #expect(WriteCoordinator.foldersHoldingMerges([], .undo).isEmpty)
    }

    // The Redo of a merge puts the items back into the folder merged into, which its step names as `from`: the folder
    // holding that one is forgotten, not the one holding where the items came from.
    @MainActor
    @Test(.localOperationHang) func theRedoOfAMergeForgetsTheFolderHoldingTheOneMergedInto() async throws {
        try await withUndoFolder { root, trashDir in
            try UndoDisk.mkdir("\(root)/from/photos")
            try UndoDisk.write("\(root)/from/photos/a.txt", "x")
            try UndoDisk.mkdir("\(root)/into/photos")
            let told = FolderSizeForgettingTests.Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)
            try await t.paste(.copy, ["\(root)/from/photos"], into: "\(root)/into")
            #expect(FileManager.default.fileExists(atPath: "\(root)/into/photos/a.txt"))
            try await t.undo()
            told.forgot = []

            try await t.undo(.redo)

            #expect(FileManager.default.fileExists(atPath: "\(root)/into/photos/a.txt"))
            #expect(told.forgot.last?.contains("\(root)/into") == true, "\(told.forgot)")
            #expect(told.forgot.last?.contains("\(root)/from") == false, "\(told.forgot)")
            await t.shutDown()
        }
    }
}

/// What a write that removed an item where another came back tells the folder sizes.
@MainActor
@Suite struct RemovedAndArrivedForgettingTests {
    // An Undo of a Replace takes the new item away and puts the old one back at the same path: the path is forgotten,
    // not only taken off as a removal (which would leave out what came back).
    @Test func aPathAnItemCameBackToIsForgottenThoughOneWasRemovedThere() {
        var forgotten: [[String]] = []
        let coordinator = WriteCoordinator(
            writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub(),
            options: WriteCoordinatorOptions(
                caches: WriteCaches(forget: { changed, _ in forgotten.append(changed.map(\.string)) })))
        let now = Date()
        let back = WriteOperationItem(
            sourcePath: "/h/.Trash/report.pdf", destinationPath: "/h/Docs/report.pdf", status: .completed)
        let result = LocalWriteResults.result(
            operationId: "undo-1", action: .undo, targetPath: nil, startedAt: now, finishedAt: now,
            totalItemCount: 1, completedItemCount: 1, items: [back], status: .completed, error: nil)
        let removed = RemovedItem(path: "/h/Docs/report.pdf", item: nil, intoHomeTrash: true)

        coordinator.emitLocalWriteOperationEvent(
            WriteOperationEvent(operationId: "undo-1", action: .undo, status: .completed, result: result),
            removedItems: [removed])

        #expect(forgotten.first?.contains("/h/Docs/report.pdf") == true)
    }
}
