import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

struct RecoveringInterruptedReplacesTests {
    private func withPlaces(_ body: (String) throws -> Void) throws {
        try withTemporaryDirectory { root in
            defer {
                Disk.chmod(root.path + "/dst/.module.browsey-00001234/inner", 0o755)
            }
            try Disk.makeDirectories(root.path + "/src")
            try Disk.makeDirectories(root.path + "/dst")
            try body(root.path)
        }
    }

    private func entry(
        _ root: String, id: String = "entry-1", stagingPath: String? = nil, finalPath: String? = nil,
        moved: Bool = false, staged: Bool = false
    ) -> ReplaceJournalEntry {
        ReplaceJournalEntry(
            id: id, stagingPath: DiskPath(stagingPath ?? root + "/dst/.report.txt.browsey-00001234"),
            finalPath: DiskPath(finalPath ?? root + "/dst/report.txt"), sourcePath: DiskPath(root + "/src/report.txt"),
            moved: moved, staged: staged)
    }

    @Test func finishesAMoveWhoseOldItemAlreadyWentToTheTrash() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.finished(path: interrupted.finalPath.string)])
            #expect(Disk.read(interrupted.finalPath.string) == "moved")
            #expect(!Disk.exists(interrupted.stagingPath.string))
        }
    }

    @Test func touchesNothingWhileAnotherOperationWritesAndSaysTheEntryIsPutOff() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")

            let outcomes = recoverInterruptedReplaces(
                [interrupted], NativeWriteFileSystem(), RecoveryOptions(runWriteAlone: { _, _ in false }))

            #expect(outcomes == [ReplaceRecovery(entry: interrupted, outcome: .deferred)])
            #expect(Disk.read(interrupted.stagingPath.string) == "moved")
            #expect(!Disk.exists(interrupted.finalPath.string))
        }
    }

    @Test func makesItsChangesInsideRunWriteAloneWhenItIsGiven() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")
            let inside = Locked(false)
            let stagingGoneInside = Locked(false)

            let outcomes = recoverInterruptedReplaces(
                [interrupted], NativeWriteFileSystem(),
                RecoveryOptions(runWriteAlone: { _, write in
                    inside.mutate { $0 = true }
                    write()
                    let gone = !Disk.exists(interrupted.stagingPath.string)
                    stagingGoneInside.mutate { $0 = gone }
                    inside.mutate { $0 = false }
                    return true
                }))

            #expect(outcomes.map(\.outcome) == [.finished(path: interrupted.finalPath.string)])
            #expect(stagingGoneInside.value)
            #expect(!inside.value)
            #expect(Disk.read(interrupted.finalPath.string) == "moved")
        }
    }

    @Test func putsAMovedItemBackWhenTheOldItemWasNeverRemoved() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")
            try Disk.write(interrupted.finalPath.string, "old")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.restored(path: interrupted.sourcePath.string)])
            #expect(Disk.read(interrupted.sourcePath.string) == "moved")
            #expect(Disk.read(interrupted.finalPath.string) == "old")
        }
    }

    @Test func givesAMovedItemAVisibleNameWhenBothOfItsPlacesAreTaken() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")
            try Disk.write(interrupted.finalPath.string, "old")
            try Disk.write(interrupted.sourcePath.string, "someone else's")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.keptVisible(path: root + "/dst/report copy.txt")])
            #expect(Disk.read(root + "/dst/report copy.txt") == "moved")
        }
    }

    // The folder it was moved from gone since: the only copy isn't left hidden, it gets a visible name beside where
    // it went.
    @Test func givesAMovedItemAVisibleNameWhenItsOldFolderIsGone() throws {
        try withPlaces { root in
            let interrupted = entry(root, moved: true, staged: true)
            try Disk.write(interrupted.stagingPath.string, "moved")
            try Disk.write(interrupted.finalPath.string, "old")
            try FileManager.default.removeItem(atPath: root + "/src")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.keptVisible(path: root + "/dst/report copy.txt")])
            #expect(Disk.read(root + "/dst/report copy.txt") == "moved")
            #expect(Disk.read(interrupted.finalPath.string) == "old")
        }
    }

    @Test func finishesACompleteCopyWhoseOldItemAlreadyWentToTheTrash() throws {
        try withPlaces { root in
            let interrupted = entry(root, staged: true)
            try Disk.write(interrupted.stagingPath.string, "copy")
            try Disk.write(interrupted.sourcePath.string, "copy")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.finished(path: interrupted.finalPath.string)])
            #expect(Disk.read(interrupted.finalPath.string) == "copy")
        }
    }

    @Test func removesAnUnfinishedCopyAndLeavesTheOldItemAlone() throws {
        try withPlaces { root in
            let interrupted = entry(
                root, stagingPath: root + "/dst/.module.browsey-00001234", finalPath: root + "/dst/module")
            try Disk.makeDirectories(interrupted.stagingPath.string + "/inner")
            Disk.chmod(interrupted.stagingPath.string + "/inner", 0o555)
            try Disk.makeDirectories(interrupted.finalPath.string)

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.removedCopy])
            #expect(Disk.list(root + "/dst") == ["module"])
        }
    }

    @Test func removesAnUnfinishedCopyEvenWhenTheOldItemIsGone() throws {
        try withPlaces { root in
            let interrupted = entry(root, staged: false)
            try Disk.write(interrupted.stagingPath.string, "partial")

            let outcomes = recoverInterruptedReplaces([interrupted], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.removedCopy])
            #expect(!Disk.exists(interrupted.finalPath.string))
        }
    }

    @Test func hasNothingToDoWhenTheReplaceHadFinished() throws {
        try withPlaces { root in
            try Disk.write(root + "/dst/report.txt", "done")

            let outcomes = recoverInterruptedReplaces(
                [entry(root, moved: true, staged: true)], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.nothingLeft])
        }
    }

    @Test func reportsAnEntryItCouldntRecoverAndGoesOnWithTheRest() throws {
        try withPlaces { root in
            let stuck = entry(root, id: "stuck", moved: true, staged: true)
            try Disk.write(stuck.stagingPath.string, "moved")
            let fine = entry(
                root, id: "fine", stagingPath: root + "/dst/.other.txt.browsey-00001234",
                finalPath: root + "/dst/other.txt")
            let fileSystem = TestFileSystem()
            fileSystem.renameExclusiveImpl = { _, _ in
                throw NativeError(message: "EACCES: permission denied", code: .errno(EACCES))
            }

            let outcomes = recoverInterruptedReplaces([stuck, fine], fileSystem)

            #expect(
                outcomes.map(\.outcome) == [
                    .failed(error: "You don’t have permission to access this item."), .nothingLeft,
                ])
        }
    }
}
