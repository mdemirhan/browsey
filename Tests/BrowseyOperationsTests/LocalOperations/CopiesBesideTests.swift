// The copies a rename or New Folder with Selection makes of a sidecar two pictures share, on a disk that fails them
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

private typealias Files = NativeTestFiles

struct CopiesBesideTests {
    // A full FAT disk takes the copy of an empty file but not the "._" file of its tag: the copy fails, and nothing of
    // it is left under the new name, with or without a stop to watch.
    @Test(.tags(.diskImage), .diskImages, arguments: [false, true])
    func aCopyThatFailsForLackOfRoomLeavesNothingBehind(stoppable: Bool) async throws {
        try await withTemporaryDirectory(prefix: "copies-beside") { root in
            try await DiskImage.withVolume(.fat32Small) { volume in
                try Files.fillDisk(volume.path, fullCodes: [ENOSPC, EIO])
                try Files.fillLastOfDisk(volume.path)
                let source = root.appending("shared.xmp").path
                try Files.write(source, "")
                #expect(Files.setXattr(source, "com.apple.metadata:_kMDItemUserTags", "(\"Red\n6\")") == 0)
                let destination = volume.path + "/shared copy.xmp"

                let made = LocalOperations.copyFile(
                    source, to: destination, NativeWriteFileSystem(), stop: stoppable ? StopSignal() : nil)

                #expect(made.item.status == .failed)
                #expect(made.step == nil)
                #expect(!Files.exists(destination))
                #expect(!Files.exists(volume.path + "/._shared copy.xmp"))
            }
        }
    }

    // A copy the stop reaches is said not made, and leaves nothing; so are the copies after it.
    @Test func aStoppedCopyIsSaidNotMadeAndLeavesNothing() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let signal = StopSignal()
            signal.stop()

            let one = LocalOperations.copyFile(source, to: root.path + "/a.xmp", NativeWriteFileSystem(), stop: signal)
            #expect(one.item.status == .cancelled)
            #expect(one.step == nil)
            #expect(one.item.mode == .copy)

            let made = LocalOperations.copyFiles(
                [(source, root.path + "/a.xmp"), (source, root.path + "/b.xmp")], NativeWriteFileSystem(),
                signal: signal)

            #expect(made.map(\.item.status) == [.cancelled, .cancelled])
            #expect(made.allSatisfy { $0.step == nil && $0.item.mode == .copy })
            #expect(!Files.exists(root.path + "/a.xmp"))
        }
    }

    // An item put at the name after the look and before the copy (another app, in that moment) is someone else's: the
    // copy, refused as the name is taken, leaves it as it is.
    @Test func anItemPutAtTheNameAsTheCopyBeginsIsLeftThere() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "new")
            let destination = root.path + "/raced.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            disk.copyFileImpl = { source, destination, stop in
                try Files.write(destination, "theirs")
                try disk.base.copyFile(source, destination, stop: stop, onProgress: nil)
            }

            let made = LocalOperations.copyFile(source, to: destination, disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(made.step == nil)
            #expect(Files.read(destination) == Array("theirs".utf8))
        }
    }

    // A copy that fails part way leaves nothing under the new name, a locked one too: a copy of a locked file is
    // locked, and is unlocked to be removed.
    @Test func aLockedCopyThatFailsIsRemoved() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/locked.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            disk.copyFileImpl = { source, destination, stop in
                try disk.base.copyFile(source, destination, stop: stop, onProgress: nil)
                try disk.base.setFlags(destination, UInt32(UF_IMMUTABLE))
                throw NativeError.errno(EIO, syscall: "copyfile", path: source, dest: destination)
            }

            let made = LocalOperations.copyFile(source, to: destination, disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(!Files.exists(destination))
        }
    }

    // A failed copy never removes what was at its name before: that is someone else's.
    @Test func aCopyOntoATakenNameLeavesTheItemThere() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "new")
            let destination = root.path + "/taken.xmp"
            try Files.write(destination, "existing")

            let made = LocalOperations.copyFile(source, to: destination, NativeWriteFileSystem(), stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(Files.read(destination) == Array("existing".utf8))
        }
    }
}
