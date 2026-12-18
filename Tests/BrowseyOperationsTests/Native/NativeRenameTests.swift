import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

private typealias Files = NativeTestFiles

struct NativeRenameExclusiveTests {
    @Test func movesAnItemWithoutReplacingAnything() throws {
        try withTemporaryDirectory(prefix: "native-fs-rename") { root in
            try Files.write(root.appending("a.txt").path, "moved")
            try Files.write(root.appending("b.txt").path, "existing")

            let error = #expect(throws: NativeError.self) {
                try NativeFS.renameExclusive(
                    DiskPath(root.appending("a.txt").path), DiskPath(root.appending("b.txt").path))
            }
            #expect(error?.code == .errno(EEXIST))
            #expect(error?.path == DiskPath(root.appending("a.txt").path))
            #expect(Files.read(root.appending("b.txt").path) == Array("existing".utf8))

            try NativeFS.renameExclusive(DiskPath(root.appending("a.txt").path), DiskPath(root.appending("c.txt").path))
            #expect(Files.read(root.appending("c.txt").path) == Array("moved".utf8))
            #expect(!Files.exists(root.appending("a.txt").path))
        }
    }

    // A volume without RENAME_EXCL: looked for first, then rename(2).
    @Test func checksFirstThenRenamesOnAVolumeThatCantRenameExclusively() throws {
        var renamed: [String] = []
        let present: Set<String> = ["/v/b.txt"]
        var calls = RenameCalls()
        calls.renamex = { _, _ in ENOTSUP }
        calls.lstat = { present.contains($0.string) ? 0 : ENOENT }
        calls.rename = { from, to in
            renamed.append("\(from) -> \(to)")
            return 0
        }

        let taken = #expect(throws: NativeError.self) {
            try NativeFS.renameExclusive("/v/a.txt", "/v/b.txt", calls: calls)
        }
        #expect(taken?.code == .errno(EEXIST))
        #expect(renamed.isEmpty)

        try NativeFS.renameExclusive("/v/a.txt", "/v/c.txt", calls: calls)
        #expect(renamed == ["/v/a.txt -> /v/c.txt"])

        calls.lstat = { _ in EACCES }
        let unreadable = #expect(throws: NativeError.self) {
            try NativeFS.renameExclusive("/v/a.txt", "/v/d.txt", calls: calls)
        }
        #expect(unreadable?.code == .errno(EACCES))
    }

    // A disk that says it can't rename exclusively in the other words (EOPNOTSUPP, as some third-party file systems
    // do) is treated the same: looked for first, then rename(2).
    @Test func checksFirstThenRenamesOnAVolumeThatSaysItIsntSupportedEitherWay() throws {
        var renamed: [String] = []
        var calls = RenameCalls()
        calls.renamex = { _, _ in EOPNOTSUPP }
        calls.lstat = { $0 == "/v/b.txt" ? 0 : ENOENT }
        calls.rename = { from, to in
            renamed.append("\(from) -> \(to)")
            return 0
        }

        let taken = #expect(throws: NativeError.self) {
            try NativeFS.renameExclusive("/v/a.txt", "/v/b.txt", calls: calls)
        }
        #expect(taken?.code == .errno(EEXIST))
        try NativeFS.renameExclusive("/v/a.txt", "/v/c.txt", calls: calls)
        #expect(renamed == ["/v/a.txt -> /v/c.txt"])
    }

    // FAT and exFAT: a move that never replaces, whichever way the volume allows it.
    @Test(.tags(.diskImage), .diskImages, arguments: [DiskImage.Kind.fat32, .exfat])
    func movesWithoutReplacingOnFATDisks(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            try Files.write(volume.path + "/a.txt", "moved")
            try Files.write(volume.path + "/b.txt", "existing")
            let error = #expect(throws: NativeError.self) {
                try NativeFS.renameExclusive(DiskPath(volume.path + "/a.txt"), DiskPath(volume.path + "/b.txt"))
            }
            #expect(error?.code == .errno(EEXIST))
            #expect(Files.read(volume.path + "/b.txt") == Array("existing".utf8))
            try NativeFS.renameExclusive(DiskPath(volume.path + "/a.txt"), DiskPath(volume.path + "/c.txt"))
            #expect(Files.read(volume.path + "/c.txt") == Array("moved".utf8))
        }
    }
}

struct NativeCaseSensitivityTests {
    @Test func answersForTheVolumeHoldingAPath() throws {
        try withTemporaryDirectory(prefix: "native-fs-case") { root in
            try Files.write(root.appending("Probe").path, "")
            let answer = try NativeFS.isCaseSensitive(DiskPath(root.path))
            // The answer must agree with what the volume does with a case-swapped name.
            #expect(answer == !Files.exists(root.appending("pROBE").path))
        }
    }

    @Test func rejectsAPathThatDoesntExist() {
        let error = #expect(throws: NativeError.self) { try NativeFS.isCaseSensitive("/nonexistent/path/xyz") }
        #expect(error?.code == .errno(ENOENT))
    }

    @Test(.tags(.diskImage), .diskImages)
    func answersTrueOnACaseSensitiveDisk() async throws {
        try await DiskImage.withSharedVolume(.apfsCaseSensitive) { volume in
            let answer = try NativeFS.isCaseSensitive(DiskPath(volume.path))
            #expect(answer == true)
        }
    }
}

struct NativeAppleDoubleTests {
    private static let magic: [UInt8] = [0x00, 0x05, 0x16, 0x07, 0, 2, 0, 0]

    @Test func readsTheMagicNumber() throws {
        try withTemporaryDirectory(prefix: "native-fs-appledouble") { root in
            try Files.write(root.appending("._a").path, Self.magic)
            try Files.write(root.appending("._b").path, [0x00, 0x05, 0x16])
            try Files.write(root.appending("._c").path, [0x00, 0x05, 0x16, 0x08])
            #expect(NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._a").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._b").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._c").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._gone").path)))
            // APFS keeps attributes natively: a "._name" file there is an ordinary item, whatever it holds.
            #expect(try NativeFS.usesAppleDouble(DiskPath(root.path)) == false)
            #expect(!NativeFS.isAppleDoubleOnItsVolume(DiskPath(root.appending("._a").path)))
            #expect(
                NativeFS.isAppleDoubleOnItsVolume(DiskPath(root.appending("._a").path), usesAppleDouble: { _ in true }))
            #expect(
                !NativeFS.isAppleDoubleOnItsVolume(DiskPath(root.appending("._a").path), usesAppleDouble: { _ in nil }))
            #expect(
                !NativeFS.isAppleDoubleOnItsVolume(
                    DiskPath(root.appending("._a").path), usesAppleDouble: { _ in throw OperationError("EIO") }))
        }
    }

    // Only a "._name" file of its own is read: a link is never followed to a file that begins as one does, and a pipe
    // is never waited on, which would hold up the review of a paste for good.
    @Test func readsOnlyAFileOfItsOwn() throws {
        try withTemporaryDirectory(prefix: "native-fs-appledouble") { root in
            try Files.write(root.appending("target").path, Self.magic)
            #expect(symlink(root.appending("target").path, root.appending("._link").path) == 0)
            #expect(mkfifo(root.appending("._pipe").path, 0o644) == 0)
            #expect(symlink(root.appending("._pipe").path, root.appending("._linkToPipe").path) == 0)
            let started = Date()

            #expect(NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("target").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._link").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._pipe").path)))
            #expect(!NativeFS.startsWithAppleDoubleMagic(DiskPath(root.appending("._linkToPipe").path)))
            #expect(Date().timeIntervalSince(started) < 10)
        }
    }

    // A link's disk is the one its name is on, whatever it leads to: a link that leads nowhere still says its disk's
    // kind, and a link into a disk that can only be read isn't on one.
    @Test func tellsTheDiskOfALinkByItsName() throws {
        try withTemporaryDirectory(prefix: "native-fs-linkdisk") { root in
            let broken = root.appending("broken").path
            #expect(symlink(root.appending("gone").path, broken) == 0)
            let intoSystem = root.appending("system").path
            #expect(symlink("/System/Library", intoSystem) == 0)
            let fileSystem = PosixFileSystem()

            #expect(fileSystem.fileSystemType(DiskPath(broken)) == fileSystem.fileSystemType(DiskPath(root.path)))
            #expect(fileSystem.fileSystemType(DiskPath(root.path)) != nil)
            #expect(TrashItem.isOnReadOnlyDisk("/System/Library"))
            #expect(!TrashItem.isOnReadOnlyDisk(DiskPath(intoSystem)))
            #expect(!TrashItem.isOnReadOnlyDisk(DiskPath(broken)))
        }
    }

    @Test func namesTheErrnoForAMissingPath() {
        let error = #expect(throws: NativeError.self) { try NativeFS.usesAppleDouble("/nonexistent/path/xyz") }
        #expect(error?.code == .errno(ENOENT))
    }

    @Test(.tags(.diskImage), .diskImages, arguments: [DiskImage.Kind.fat32, .exfat])
    func tellsADiskThatKeepsAttributesInAppleDoubleFiles(kind: DiskImage.Kind) async throws {
        try await DiskImage.withSharedVolume(kind) { volume in
            #expect(try NativeFS.usesAppleDouble(DiskPath(volume.path)) == true)
            try Files.write(volume.path + "/a.txt", "a")
            #expect(Files.setXattr(volume.path + "/a.txt", "com.example.test", "value") == 0)
            // macOS wrote the attribute into "._a.txt", with the magic number.
            #expect(NativeFS.isAppleDoubleOnItsVolume(DiskPath(volume.path + "/._a.txt")))
            try Files.write(volume.path + "/._plain", "not AppleDouble")
            #expect(!NativeFS.isAppleDoubleOnItsVolume(DiskPath(volume.path + "/._plain")))
        }
    }
}
