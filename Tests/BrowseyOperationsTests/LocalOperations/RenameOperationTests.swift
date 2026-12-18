import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

@MainActor
@Suite(.localOperationHang) struct RenameOperationTests {
    private func read(_ path: String) throws -> String {
        try String(contentsOfFile: path, encoding: .utf8)
    }

    private func write(_ path: String, _ text: String) throws {
        try text.write(toFile: path, atomically: false, encoding: .utf8)
    }

    private func names(_ folder: String) throws -> [String] {
        try FileManager.default.contentsOfDirectory(atPath: folder).filter { !$0.hasPrefix(".") }.sorted()
    }

    @Test func refusesToReplaceAnItemThatTookTheNewNameAfterItWasChecked() async throws {
        try await withTemporaryDirectory(prefix: "browsey-rename-race") { root in
            let source = root.appending("a.txt").path
            let destination = root.appending("b.txt").path
            try write(source, "renamed item")
            // Something else creates b.txt between the check and the rename itself.
            let fileSystem = TestLocalFileSystem.real()
            let disk = NativeWriteFileSystem()
            fileSystem.renameImpl = { from, to in
                try "someone else's file".write(toFile: destination, atomically: false, encoding: .utf8)
                try disk.rename(DiskPath(from), DiskPath(to))
            }
            fileSystem.renameExclusiveImpl = { from, to in
                try "someone else's file".write(toFile: destination, atomically: false, encoding: .utf8)
                try disk.renameExclusive(DiskPath(from), DiskPath(to))
            }
            let coordinator = WriteCoordinator.local(fileSystem)
            let window = TestWindow()

            try await coordinator.rename(sourcePath: DiskPath(source), destinationName: "b.txt", window: window)
            let end = await window.ended("write-op-1")

            #expect(end.status == .failed)
            #expect(end.result?.error == "An item named “b.txt” already exists.")
            #expect(try read(destination) == "someone else's file")
            #expect(try read(source) == "renamed item")
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test(.tags(.diskImage), .diskImages)
    func changesOnlyTheCaseOfANameOnADiskThatIgnoresCase() async throws {
        try await DiskImage.withSharedVolume(.apfs) { volume in
            try write(volume.path + "/notes.txt", "notes")
            // This disk ignores case: "NOTES.TXT" is the same name.
            try #require(FileManager.default.fileExists(atPath: volume.path + "/NOTES.TXT"))
            let coordinator = WriteCoordinator.local(.real())
            let window = TestWindow()

            try await coordinator.rename(
                sourcePath: DiskPath(volume.path + "/notes.txt"), destinationName: "Notes.txt", window: window)
            let end = await window.ended("write-op-1")

            #expect(end.status == .completed)
            #expect(try FileManager.default.contentsOfDirectory(atPath: volume.path) == ["Notes.txt"])
            #expect(try read(volume.path + "/Notes.txt") == "notes")
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test(.tags(.diskImage), .diskImages)
    func changesOnlyHowAnAccentedLetterIsEncodedOnADiskThatIgnoresThat() async throws {
        try await DiskImage.withSharedVolume(.apfs) { volume in
            let decomposed = "cafe\u{301}.txt"
            let composed = "caf\u{E9}.txt"
            try write(volume.path + "/" + decomposed, "menu")
            // This disk ignores how the letter is encoded: both spellings are one name.
            try #require(Darwin.access(volume.path + "/" + composed, F_OK) == 0)
            let coordinator = WriteCoordinator.local(.real())
            let window = TestWindow()

            try await coordinator.rename(
                sourcePath: DiskPath(volume.path + "/" + decomposed), destinationName: composed, window: window)
            let end = await window.ended("write-op-1")

            #expect(end.status == .completed)
            let listed = try PosixFileSystem().readdir(DiskPath(volume.path))
            #expect(listed.count == 1)
            #expect(listed.first.map { Array($0.unicodeScalars) } == Array(composed.unicodeScalars))
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // On a disk that minds case, "Notes.txt" next to "notes.txt" is another file.
    @Test func stillRefusesANameTakenByADifferentItemThatDiffersOnlyInCase() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { path in Stats.file(dev: 1, ino: path.hasSuffix("notes.txt") ? 10 : 11) }
        let coordinator = WriteCoordinator.local(fileSystem)

        await #expect(throws: WriteCoordinatorError("An item named “Notes.txt” already exists.")) {
            try await coordinator.rename(
                sourcePath: "/Users/demo/notes.txt", destinationName: "Notes.txt", window: TestWindow())
        }
        #expect(fileSystem.calls.rename.isEmpty)
        #expect(fileSystem.calls.renameExclusive.isEmpty)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // APFS takes "straße" and "STRASSE" for one name, which no lowercase does: the file whose only name it is, by its
    // id, is the item itself, and it is renamed.
    @Test func renamesToANameTheDiskFoldsBeyondCase() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { _ in Stats.file(dev: 1, ino: 10, links: 1) }
        fileSystem.readdirImpl = { _ in ["stra\u{DF}e.jpg"] }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()

        try await coordinator.rename(
            sourcePath: "/Users/demo/stra\u{DF}e.jpg", destinationName: "STRASSE.jpg", window: window)
        let end = await window.ended("write-op-1")

        #expect(end.status == .completed)
        #expect(fileSystem.calls.rename.map(\.1) == ["/Users/demo/STRASSE.jpg"])
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // A file with another name (a hard link) found at a name that isn't its own in any case: another entry, taken,
    // however the folder reads.
    @Test func refusesAFileWithAnotherNameFoundUnderADifferentName() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { _ in Stats.file(dev: 1, ino: 10, links: 2) }
        fileSystem.readdirImpl = { _ in throw POSIXError(.EACCES) }
        let coordinator = WriteCoordinator.local(fileSystem)

        await #expect(throws: WriteCoordinatorError("An item named \u{201C}b.txt\u{201D} already exists.")) {
            try await coordinator.rename(
                sourcePath: "/Users/demo/a.txt", destinationName: "b.txt", window: TestWindow())
        }
        #expect(fileSystem.calls.rename.isEmpty)
        #expect(fileSystem.calls.renameExclusive.isEmpty)
        await coordinator.shutDown(maxWaitMs: 0)
    }

    // On a disk that ignores case, "B.txt" finds "b.txt", a hard link to the file being renamed: another entry, so the
    // rename is refused, where a rename onto it would do nothing and say it was done.
    @Test(.tags(.diskImage), .diskImages)
    func refusesAHardLinksNameInOtherCapitals() async throws {
        try await DiskImage.withSharedVolume(.apfs) { volume in
            let folder = volume.path + "/links-\(UUID().uuidString)"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(atPath: folder) }
            try write(folder + "/a.txt", "shared")
            #expect(link(folder + "/a.txt", folder + "/b.txt") == 0)
            try #require(FileManager.default.fileExists(atPath: folder + "/B.txt"))
            let coordinator = WriteCoordinator.local(.real())

            await #expect(throws: WriteCoordinatorError("An item named \u{201C}B.txt\u{201D} already exists.")) {
                try await coordinator.rename(
                    sourcePath: DiskPath(folder + "/a.txt"), destinationName: "B.txt", window: TestWindow())
            }
            #expect(try names(folder) == ["a.txt", "b.txt"])
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // On APFS, "straße.txt" renamed "STRASSE.txt", a name it takes for the file's own, is renamed, and a rename back
    // is too.
    @Test(.tags(.diskImage), .diskImages)
    func renamesToANameAPFSFoldsBeyondCaseAndBack() async throws {
        try await DiskImage.withSharedVolume(.apfs) { volume in
            let folder = volume.path + "/fold-\(UUID().uuidString)"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            defer { try? FileManager.default.removeItem(atPath: folder) }
            try write(folder + "/stra\u{DF}e.txt", "street")
            try #require(Darwin.access(folder + "/STRASSE.txt", F_OK) == 0, "this APFS doesn't fold \u{DF}")
            let coordinator = WriteCoordinator.local(.real())
            let window = TestWindow()
            try await coordinator.rename(
                sourcePath: DiskPath(folder + "/stra\u{DF}e.txt"), destinationName: "STRASSE.txt", window: window)
            #expect(await window.ended("write-op-1").status == .completed)
            #expect(try names(folder) == ["STRASSE.txt"])
            try await coordinator.rename(
                sourcePath: DiskPath(folder + "/STRASSE.txt"), destinationName: "stra\u{DF}e.txt", window: window)
            #expect(await window.ended("write-op-2").status == .completed)
            #expect(try names(folder) == ["stra\u{DF}e.txt"])
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test func refusesANameHeldByAHardLinkToTheSameFile() async throws {
        try await withTemporaryDirectory(prefix: "browsey-rename-link") { root in
            try write(root.appending("a.txt").path, "shared")
            #expect(link(root.appending("a.txt").path, root.appending("b.txt").path) == 0)
            let coordinator = WriteCoordinator.local(.real())

            await #expect(throws: WriteCoordinatorError("An item named “b.txt” already exists.")) {
                try await coordinator.rename(
                    sourcePath: DiskPath(root.appending("a.txt").path), destinationName: "b.txt", window: TestWindow())
            }
            #expect(try names(root.path) == ["a.txt", "b.txt"])
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // Two hard links to one file whose names differ only in case can exist on a disk that minds case; renaming one
    // onto the other would do nothing, yet report success.
    @Test(.tags(.diskImage), .diskImages)
    func refusesANameHeldByAHardLinkThatDiffersOnlyInCaseOnADiskThatMindsCase() async throws {
        try await DiskImage.withSharedVolume(.apfsCaseSensitive) { volume in
            let coordinator = WriteCoordinator.local(.real())
            try write(volume.path + "/h.txt", "shared")
            #expect(link(volume.path + "/h.txt", volume.path + "/H.txt") == 0)

            await #expect(throws: WriteCoordinatorError("An item named “H.txt” already exists.")) {
                try await coordinator.rename(
                    sourcePath: DiskPath(volume.path + "/h.txt"), destinationName: "H.txt", window: TestWindow())
            }
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test(.tags(.diskImage), .diskImages)
    func changesOnlyTheCaseOfANameOnADiskThatMindsCase() async throws {
        try await DiskImage.withSharedVolume(.apfsCaseSensitive) { volume in
            let coordinator = WriteCoordinator.local(.real())
            try write(volume.path + "/notes.txt", "notes")
            let window = TestWindow()

            try await coordinator.rename(
                sourcePath: DiskPath(volume.path + "/notes.txt"), destinationName: "Notes.txt", window: window)
            let end = await window.ended("write-op-1")

            #expect(end.status == .completed)
            #expect(try names(volume.path) == ["Notes.txt"])
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // FAT and exFAT give empty files ids too large to compare: an empty file must still be recognized as itself when
    // only the case of its name changes.
    @Test(.tags(.diskImage), .diskImages)
    func changesOnlyTheCaseOfAnEmptyFilesNameOnAFAT32Disk() async throws {
        try await DiskImage.withSharedVolume(.fat32) { volume in
            let coordinator = WriteCoordinator.local(.real())
            try write(volume.path + "/empty.txt", "")
            try write(volume.path + "/other.txt", "")
            let window = TestWindow()

            try await coordinator.rename(
                sourcePath: DiskPath(volume.path + "/empty.txt"), destinationName: "Empty.txt", window: window)
            let end = await window.ended("write-op-1")

            #expect(end.status == .completed)
            #expect(try names(volume.path) == ["Empty.txt", "other.txt"])
            // Another empty file isn't mistaken for the item itself.
            await #expect(throws: WriteCoordinatorError("An item named “other.txt” already exists.")) {
                try await coordinator.rename(
                    sourcePath: DiskPath(volume.path + "/Empty.txt"), destinationName: "other.txt", window: TestWindow()
                )
            }
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test func saysPlainlyThatAnItemIsGoneInsteadOfPassingOnTheSystemsError() async throws {
        try await withTemporaryDirectory(prefix: "browsey-rename-gone") { root in
            let coordinator = WriteCoordinator.local(.real())

            await #expect(throws: WriteCoordinatorError("“gone.txt” no longer exists.")) {
                try await coordinator.rename(
                    sourcePath: DiskPath(root.appending("gone.txt").path), destinationName: "b.txt",
                    window: TestWindow())
            }
            await #expect(throws: WriteCoordinatorError("“Missing” no longer exists.")) {
                try await coordinator.createFolder(
                    parentDirectoryPath: DiskPath(root.appending("Missing").path), folderName: "New",
                    window: TestWindow())
            }
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test func explainsARenameThatFailsWhileRunningInPlainWords() async throws {
        let fileSystem = TestLocalFileSystem.stub()
        fileSystem.lstatImpl = { path in
            guard path == "/Users/demo/source.txt" else { throw errorWithCode("ENOENT", .errno(ENOENT)) }
            return Stats.file()
        }
        fileSystem.renameExclusiveImpl = { _, _ in
            throw errorWithCode("EACCES: permission denied, rename '/Users/demo/source.txt'", .errno(EACCES))
        }
        let coordinator = WriteCoordinator.local(fileSystem)
        let window = TestWindow()

        try await coordinator.rename(
            sourcePath: "/Users/demo/source.txt", destinationName: "renamed.txt", window: window)
        let end = await window.ended("write-op-1")

        #expect(end.result?.error == "You don’t have permission to access this item.")
        await coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func saysALockedItemIsLockedWhenItCantBeRenamed() async throws {
        try await withTemporaryDirectory(prefix: "browsey-locked-ops") { root in
            try write(root.appending("notes.txt").path, "notes")
            chflags(root.appending("notes.txt").path, UInt32(UF_IMMUTABLE))
            let coordinator = WriteCoordinator.local(.real())
            let window = TestWindow()

            try await coordinator.rename(
                sourcePath: DiskPath(root.appending("notes.txt").path), destinationName: "renamed.txt", window: window)
            let end = await window.ended("write-op-1")

            #expect(end.result?.error == "“notes.txt” is locked. Unlock it in Get Info and try again.")
            #expect(try names(root.path) == ["notes.txt"])
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    @Test func namesTheLockedItemInsideAFolderThatCouldntBeDeleted() async throws {
        try await withTemporaryDirectory(prefix: "browsey-locked-ops") { root in
            let trash = root.appending(".Trash").path
            try FileManager.default.createDirectory(atPath: trash + "/Folder", withIntermediateDirectories: true)
            try write(trash + "/Folder/keep.txt", "keep")
            chflags(trash + "/Folder/keep.txt", UInt32(UF_IMMUTABLE))
            let coordinator = WriteCoordinator.local(.real(), homePath: root.path)
            let window = TestWindow()

            try await coordinator.deleteImmediately(paths: [trash + "/Folder"].map(DiskPath.init), window: window)
            let end = await window.ended("write-op-1")

            #expect(
                end.result?.items.first?.error == "“keep.txt” is locked. Unlock it in Get Info and try again.")
            #expect(try read(trash + "/Folder/keep.txt") == "keep")
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }
}
