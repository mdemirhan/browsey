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
    @MainActor private final class Told {
        var forgot: [[String]] = []
        var listingsOnly = 0
        var renamed: [(from: String, to: String)] = []

        var caches: WriteCaches {
            WriteCaches(
                forget: { [weak self] changed, _ in self?.forgot.append(changed) },
                forgetListings: { [weak self] _ in self?.listingsOnly += 1 },
                renamed: { [weak self] from, to in self?.renamed.append((from, to)) })
        }
    }

    @Test func lockedAndHiddenForgetNoSizeTheReadAndWriteSettingsDo() async throws {
        try await withUndoFolder { root, trashDir in
            let a = "\(root)/a.txt"
            try UndoDisk.write(a, "x")
            let told = Told()
            let t = UndoTest(root: root, trashDir: trashDir, caches: told.caches)
            let visit = PermissionsVisit()

            _ = try await t.coordinator.changePermissions(.hidden(true), paths: [a], visit: visit)
            #expect(told.listingsOnly == 1 && told.forgot.isEmpty)
            _ = try await t.coordinator.changePermissions(.mode(0o600), paths: [a], visit: visit)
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

            _ = try await t.coordinator.changeTags(.color(.red, name: "Red"), paths: [a], visit: TagsVisit())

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
            #expect(told.renamed.map(\.from) == ["\(root)/d/inner"])
            #expect(told.renamed.map(\.to) == ["\(root)/d/renamed"])
            #expect(told.forgot.isEmpty)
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
            WriteCoordinator.foldersHoldingMerges(units) == ["/h/Pictures", "/h/Pictures/photos"])
        #expect(WriteCoordinator.foldersHoldingMerges([]).isEmpty)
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
            options: WriteCoordinatorOptions(caches: WriteCaches(forget: { changed, _ in forgotten.append(changed) })))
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
