import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyFileSystem

/// The flag that hides an item whatever its name, on a real disk.
struct HiddenFlagTests {
    private func makeFolder(_ directory: TemporaryDirectory) throws -> String {
        let root = try NativeFileSystem().realpath(DiskPath(directory.path)).string
        let manager = FileManager.default
        try manager.createDirectory(atPath: root + "/shown", withIntermediateDirectories: true)
        try manager.createDirectory(atPath: root + "/flagged folder/inside", withIntermediateDirectories: true)
        manager.createFile(atPath: root + "/flagged folder/inside/note.txt", contents: nil)
        manager.createFile(atPath: root + "/flagged.txt", contents: nil)
        manager.createFile(atPath: root + "/plain.txt", contents: nil)
        manager.createFile(atPath: root + "/.dot.txt", contents: nil)
        try manager.createSymbolicLink(atPath: root + "/flagged link", withDestinationPath: "shown")
        #expect(chflags(root + "/flagged folder", UInt32(UF_HIDDEN)) == 0)
        #expect(chflags(root + "/flagged.txt", UInt32(UF_HIDDEN)) == 0)
        #expect(lchflags(root + "/flagged link", UInt32(UF_HIDDEN)) == 0)
        return root
    }

    private func service() -> DirectoryService {
        DirectoryService(
            fileSystem: NativeFileSystem(), cache: ResponseCache(), kinds: KindLabeler(describer: nil),
            trash: TrashFolders(homePath: "/Users/me", uid: 501, listMounts: { [] }))
    }

    @Test func aFolderReadSaysWhichItemsHaveTheFlag() throws {
        try withTemporaryDirectory { directory in
            let root = try makeFolder(directory)
            let flagged = try NativeFileSystem().readDirectory(DiskPath(root)).filter(\.hasHiddenFlag).map(\.name)
                .sorted()
            #expect(flagged == ["flagged folder", "flagged link", "flagged.txt"])
            #expect(try NativeFileSystem().lstat(DiskPath(root + "/flagged.txt")).hasHiddenFlag)
            #expect(try !NativeFileSystem().lstat(DiskPath(root + "/plain.txt")).hasHiddenFlag)
        }
    }

    @Test func listingsHideWhatHasTheFlagAsTheyHideADotAndShowItWithHiddenFiles() async throws {
        try await withTemporaryDirectory { directory in
            let root = try makeFolder(directory)
            let service = service()

            let plain = try await service.snapshot(path: DiskPath(root))
            #expect(plain.entries.map(\.name) == ["shown", "plain.txt"])
            #expect(try await service.treeChildren(path: DiskPath(root)).children.map(\.name) == ["shown"])

            let all = try await service.snapshot(path: DiskPath(root), includeHidden: true)
            #expect(
                all.entries.filter(\.isHidden).map(\.name).sorted()
                    == [".dot.txt", "flagged folder", "flagged link", "flagged.txt"])
            let tree = try await service.treeChildren(path: DiskPath(root), includeHidden: true).children
            #expect(tree.first { $0.name == "flagged folder" }?.isHidden == true)
            #expect(await service.hasHiddenFlag(path: DiskPath(root + "/flagged folder")))
            #expect(await !service.hasHiddenFlag(path: DiskPath(root + "/shown")))
            #expect(await service.itemProperties(path: DiskPath(root + "/flagged.txt")).isHidden)
        }
    }

    @Test func whatIsInAFolderWithTheFlagIsNotHiddenByIt() async throws {
        try await withTemporaryDirectory { directory in
            let root = try makeFolder(directory)
            let inside = try await service().snapshot(path: DiskPath(root + "/flagged folder"))
            #expect(inside.entries.map(\.name) == ["inside"])
        }
    }

    // A listing keeps aside, unlisted, the files with a sidecar's extension it left out as hidden by their flag, with
    // their times and sizes, for their pictures' stars: its pictures' sidecars are all in it or among them. One hidden
    // by its name, or shown with hidden files, isn't kept aside.
    @Test func aListingKeepsAsideTheSidecarsHiddenByTheirFlag() async throws {
        try await withTemporaryDirectory { directory in
            let root = try makeFolder(directory)
            // A service of its own for each read: none is taken from a listing kept from before.
            let none = try await service().snapshot(path: DiskPath(root))
            #expect(none.hiddenSidecars == [] && none.holdsEverySidecar)
            FileManager.default.createFile(atPath: root + "/._IMG.xmp", contents: nil)
            FileManager.default.createFile(atPath: root + "/IMG.XMP", contents: Data("12345".utf8))
            #expect(chflags(root + "/._IMG.xmp", UInt32(UF_HIDDEN)) == 0)
            #expect(try await service().snapshot(path: DiskPath(root), includeHidden: false).hiddenSidecars == [])
            #expect(chflags(root + "/IMG.XMP", UInt32(UF_HIDDEN)) == 0)
            let hidden = try await service().snapshot(path: DiskPath(root))
            let kept = try #require(hidden.hiddenSidecars?.first)
            #expect(hidden.hiddenSidecars?.count == 1 && hidden.holdsEverySidecar)
            #expect(kept.path == DiskPath(root + "/IMG.XMP") && kept.name == "IMG.XMP" && kept.fileExtension == "xmp")
            #expect(kept.isHidden && kept.sizeBytes == 5 && kept.modifiedMs != nil)
            #expect(!hidden.entries.contains { $0.name == "IMG.XMP" })
            let shown = try await service().snapshot(path: DiskPath(root), includeHidden: true)
            #expect(shown.hiddenSidecars == [] && shown.entries.contains { $0.name == "IMG.XMP" })
        }
    }
}
