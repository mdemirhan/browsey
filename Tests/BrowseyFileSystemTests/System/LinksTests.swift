import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyFileSystem

/// What a Finder alias and a symbolic link are told apart by, and where each leads.
@Suite struct LinksTests {
    /// The folder's real path, as an original is given (/private/var for /var).
    private func real(_ folder: TemporaryDirectory) -> String {
        guard let pointer = realpath(folder.path, nil) else { return folder.path }
        defer { free(pointer) }
        return String(cString: pointer)
    }

    private func file(_ folder: TemporaryDirectory, _ name: String) throws -> String {
        let path = real(folder) + "/" + name
        try "text".write(toFile: path, atomically: true, encoding: .utf8)
        return path
    }

    @Test func anAliasIsOneAndASymbolicLinkIsNot() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/a.txt alias"))
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/a link", withDestinationPath: "a.txt")

        #expect(Links.isFinderAlias(DiskPath(folder.path + "/a.txt alias")))
        #expect(!Links.isFinderAlias(DiskPath(folder.path + "/a link")))
        #expect(!Links.isFinderAlias(DiskPath(original)))
        #expect(!Links.isFinderAlias(DiskPath(folder.path + "/nothing here")))
    }

    /// An alias, a link, and a link to an alias all lead to the original; anything else is its own.
    @Test func eachLeadsToItsOriginal() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/a.txt alias"))
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/a link", withDestinationPath: "a.txt")
        try FileManager.default.createSymbolicLink(
            atPath: folder.path + "/link to alias", withDestinationPath: "a.txt alias")

        #expect(Links.original(of: DiskPath(folder.path + "/a.txt alias")) == DiskPath(original))
        #expect(Links.original(of: DiskPath(folder.path + "/a link")) == DiskPath(original))
        #expect(Links.original(of: DiskPath(folder.path + "/link to alias")) == DiskPath(original))
        #expect(Links.original(of: DiskPath(original)) == DiskPath(original))
    }

    /// An alias finds its original after the original is renamed, as Finder's does.
    @Test func anAliasFollowsItsOriginalWhenItIsRenamed() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/a.txt alias"))
        try FileManager.default.moveItem(atPath: original, toPath: folder.path + "/b.txt")

        #expect(Links.original(of: DiskPath(folder.path + "/a.txt alias")) == DiskPath(real(folder) + "/b.txt"))
    }

    /// An alias copied with its original leads to the copy beside it, as Finder's does, for a file and a folder; once
    /// that copy is gone it leads to the original again, as looking it up never writes it.
    @Test func anAliasCopiedWithItsOriginalLeadsToTheCopy() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let base = real(folder)
        let original = try file(folder, "a.txt")
        try FileManager.default.createDirectory(atPath: base + "/Inner", withIntermediateDirectories: true)
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(base + "/a.txt alias"))
        try Links.writeAlias(of: DiskPath(base + "/Inner"), at: DiskPath(base + "/Inner alias"))
        try FileManager.default.createDirectory(atPath: base + "/Copied", withIntermediateDirectories: true)
        for name in ["a.txt", "a.txt alias", "Inner", "Inner alias"] {
            try FileManager.default.copyItem(atPath: base + "/" + name, toPath: base + "/Copied/" + name)
        }
        let copiedAlias = base + "/Copied/a.txt alias"
        let written = try Data(contentsOf: URL(fileURLWithPath: copiedAlias))

        #expect(Links.original(of: DiskPath(copiedAlias)) == DiskPath(base + "/Copied/a.txt"))
        #expect(
            Links.originalItem(of: DiskPath(base + "/Copied/Inner alias"))?.path == DiskPath(base + "/Copied/Inner"))
        try FileManager.default.removeItem(atPath: base + "/Copied/a.txt")
        #expect(Links.original(of: DiskPath(copiedAlias)) == DiskPath(original))
        #expect(try Data(contentsOf: URL(fileURLWithPath: copiedAlias)) == written)
    }

    /// An alias copied without its original leads to the original.
    @Test func anAliasCopiedAloneLeadsToItsOriginal() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let base = real(folder)
        let original = try file(folder, "a.txt")
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(base + "/a.txt alias"))
        try FileManager.default.createDirectory(atPath: base + "/Copied", withIntermediateDirectories: true)
        try FileManager.default.copyItem(atPath: base + "/a.txt alias", toPath: base + "/Copied/a.txt alias")

        #expect(Links.original(of: DiskPath(base + "/Copied/a.txt alias")) == DiskPath(original))
    }

    /// An alias is never written over an item already there, which is left as it was.
    @Test func anAliasNeverReplacesAnItem() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        let there = try file(folder, "a.txt alias")
        try "kept".write(toFile: there, atomically: true, encoding: .utf8)

        #expect(throws: (any Error).self) { try Links.writeAlias(of: DiskPath(original), at: DiskPath(there)) }
        #expect(try String(contentsOfFile: there, encoding: .utf8) == "kept")
        #expect(!Links.isFinderAlias(DiskPath(there)))
    }

    /// An alias whose original isn't there isn't written, and leaves nothing behind.
    @Test func anAliasOfNothingLeavesNothing() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let aliasPath = real(folder) + "/gone alias"

        #expect(throws: (any Error).self) {
            try Links.writeAlias(of: DiskPath(real(folder) + "/gone.txt"), at: DiskPath(aliasPath))
        }
        #expect(!FileManager.default.fileExists(atPath: aliasPath))
    }

    /// An original in a folder whose name has a composed accent is given as the disk spells it, byte for byte, not
    /// with the accent taken apart as a URL spells it: it is how the folder's rows are named.
    @Test func anOriginalIsSpelledAsItsDiskSpellsIt() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        // Made with the system's calls, which keep the bytes as given: Foundation's would take the accents apart.
        let accented = real(folder) + "/Caf\u{E9}"
        #expect(mkdir(accented, 0o755) == 0)
        let original = accented + "/r\u{E9}sum\u{E9}.txt"
        let descriptor = open(original, O_CREAT | O_WRONLY, 0o644)
        #expect(descriptor >= 0)
        close(descriptor)
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(accented + "/alias"))
        try Links.writeAlias(of: DiskPath(accented), at: DiskPath(real(folder) + "/folder alias"))

        let found = try #require(Links.original(of: DiskPath(accented + "/alias")))
        #expect(found.string.utf8.elementsEqual(original.utf8))
        let folderFound = try #require(Links.originalItem(of: DiskPath(real(folder) + "/folder alias")))
        #expect(folderFound.path.string.utf8.elementsEqual(accented.utf8))
    }

    @Test func aFolderIsOneToOpenInPlaceAndAMissingOriginalIsNothing() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        try FileManager.default.createDirectory(atPath: folder.path + "/Inner", withIntermediateDirectories: true)
        try Links.writeAlias(of: DiskPath(folder.path + "/Inner"), at: DiskPath(folder.path + "/Inner alias"))
        let gone = try file(folder, "gone.txt")
        try Links.writeAlias(of: DiskPath(gone), at: DiskPath(folder.path + "/gone alias"))
        try FileManager.default.removeItem(atPath: gone)
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/broken", withDestinationPath: "nowhere")

        let inner = Links.originalItem(of: DiskPath(folder.path + "/Inner alias"))
        #expect(inner?.path == DiskPath(real(folder) + "/Inner"))
        #expect(inner?.isFolder == true)
        #expect(Links.originalItem(of: DiskPath(folder.path + "/gone alias")) == nil)
        #expect(Links.original(of: DiskPath(folder.path + "/broken")) == nil)
    }

    /// A folder's listing marks its aliases, and lists an alias of a folder with the folders, as Finder does with
    /// Folders First; an alias of a file stays with the files.
    @Test func aListingKnowsAliasesAndPutsThoseOfFoldersWithTheFolders() async throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let base = real(folder)
        try FileManager.default.createDirectory(atPath: base + "/Zeta", withIntermediateDirectories: true)
        _ = try file(folder, "a.txt")
        try Links.writeAlias(of: DiskPath(base + "/Zeta"), at: DiskPath(base + "/Zeta alias"))
        try Links.writeAlias(of: DiskPath(base + "/a.txt"), at: DiskPath(base + "/a.txt alias"))

        let snapshot = try await DirectoryService().snapshot(path: DiskPath(base), foldersFirst: true)
        #expect(snapshot.entries.map(\.name) == ["Zeta", "Zeta alias", "a.txt", "a.txt alias"])
        #expect(snapshot.entries.map(\.kind) == [.directory, .aliasDirectory, .file, .alias])
    }

    /// Finder's flag tells an alias as the system's own check by its URL does: of an alias of a file and of a folder,
    /// a file, a folder, a package, a symbolic link to an alias, and what isn't there.
    @Test func theFlagTellsAnAliasAsTheSystemDoes() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        try FileManager.default.createDirectory(atPath: folder.path + "/Inner", withIntermediateDirectories: true)
        try FileManager.default.createDirectory(atPath: folder.path + "/Tool.app", withIntermediateDirectories: true)
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/a alias"))
        try Links.writeAlias(of: DiskPath(folder.path + "/Inner"), at: DiskPath(folder.path + "/Inner alias"))
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/link", withDestinationPath: "a alias")
        let paths = ["a.txt", "Inner", "Tool.app", "a alias", "Inner alias", "link", "missing"].map {
            DiskPath(folder.path + "/" + $0)
        }
        for path in paths {
            #expect(Links.isFinderAlias(path) == Links.isFinderAliasByURL(path), "\(path)")
        }
        #expect(paths.filter { Links.isFinderAlias($0) }.map(\.name) == ["a alias", "Inner alias"])
    }

    /// A search may ask each file it passes whether it is an alias: Finder's flag, read with one call, costs well under
    /// half of asking through the item's URL.
    @Test func anAliasIsToldWithOneCall() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let paths = try (0..<2_000).map { DiskPath(try file(folder, "file \($0).txt")) }
        var flag = Double.infinity
        var url = Double.infinity
        for _ in 0..<3 {
            flag = min(flag, CPUTime.measureThread { for path in paths { _ = Links.isFinderAlias(path) } }.seconds)
            url = min(url, CPUTime.measureThread { for path in paths { _ = Links.isFinderAliasByURL(path) } }.seconds)
        }
        #expect(flag * 2 < url, "flag \(flag), URL \(url)")
    }

    /// A link to a disk not connected whose name starts with a combining mark isn't broken, written whole or through
    /// a folder whose name starts with one: its target is cut by bytes, where by `Character` the mark would join the
    /// slash before it and the disk's folder wouldn't be found.
    @Test func aLinkToADiskWhoseNameStartsWithACombiningMarkIsNotBroken() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        #expect(mkdir(folder.path + "/\u{301}inner", 0o755) == 0)
        #expect(symlink("/Volumes/\u{301}No Such Disk 7f72e9/a.txt", folder.path + "/whole link") == 0)
        let up = String(repeating: "../", count: real(folder).split(separator: "/").count + 1)
        #expect(
            symlink(up + "Volumes/\u{301}No Such Disk 7f72e9/a.txt", folder.path + "/\u{301}inner/relative link") == 0)
        #expect(!Links.isBroken(DiskPath(folder.path + "/whole link"), isLink: true))
        #expect(!Links.isBroken(DiskPath(folder.path + "/\u{301}inner/relative link"), isLink: true))
    }

    /// A link or an alias whose original is gone is broken; one whose original is there, on a disk not connected,
    /// or anything else isn't.
    @Test func brokenIsALinkOrAnAliasLeadingNowhere() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        let gone = try file(folder, "gone.txt")
        try Links.writeAlias(of: DiskPath(original), at: DiskPath(folder.path + "/a alias"))
        try Links.writeAlias(of: DiskPath(gone), at: DiskPath(folder.path + "/gone alias"))
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/a link", withDestinationPath: "a.txt")
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/gone link", withDestinationPath: "gone.txt")
        try FileManager.default.createSymbolicLink(
            atPath: folder.path + "/unplugged link", withDestinationPath: "/Volumes/No Such Disk 7f72e9/a.txt")
        try FileManager.default.removeItem(atPath: gone)
        func broken(_ name: String, link: Bool = false) -> Bool {
            Links.isBroken(DiskPath(folder.path + "/" + name), isLink: link)
        }
        #expect(broken("gone link", link: true))
        #expect(broken("gone alias"))
        #expect(!broken("a link", link: true))
        #expect(!broken("a alias"))
        #expect(!broken("unplugged link", link: true))
        #expect(!broken("a.txt"))
        // A relative link to a disk not connected, by as many `..` as lead to the top.
        let up = String(repeating: "../", count: real(folder).split(separator: "/").count)
        try FileManager.default.createSymbolicLink(
            atPath: folder.path + "/unplugged relative link", withDestinationPath: up + "Volumes/No Such Disk 7f72e9/a")
        #expect(!broken("unplugged relative link", link: true))
        // An original that is there, in a folder that can't be entered, isn't gone.
        try FileManager.default.createDirectory(atPath: folder.path + "/shut", withIntermediateDirectories: false)
        _ = try file(folder, "shut/in.txt")
        try FileManager.default.createSymbolicLink(
            atPath: folder.path + "/shut link", withDestinationPath: "shut/in.txt")
        chmod(folder.path + "/shut", 0)
        defer { chmod(folder.path + "/shut", 0o700) }
        #expect(!broken("shut link", link: true))
        // A link that leads round to itself leads nowhere.
        try FileManager.default.createSymbolicLink(atPath: folder.path + "/round", withDestinationPath: "round")
        #expect(broken("round", link: true))
    }

    private func held(_ link: String) throws -> String {
        try FileManager.default.destinationOfSymbolicLink(atPath: link)
    }

    /// A relative link holds the way from its folder, worked out from both folders' real paths: through a folder
    /// reached by a link of its own, and to a link itself, not to what that link leads to.
    @Test func aRelativeLinkHoldsTheWayFromItsFolderByRealPaths() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let base = real(folder)
        for made in ["Shoot/Raw", "Shoot/Picks", "Elsewhere"] {
            try FileManager.default.createDirectory(atPath: base + "/" + made, withIntermediateDirectories: true)
        }
        _ = try file(folder, "Shoot/Raw/IMG_0001.CR3")
        try Links.writeRelativeSymbolicLink(
            to: DiskPath(base + "/Shoot/Raw/IMG_0001.CR3"), at: DiskPath(base + "/Shoot/Picks/IMG_0001.CR3 symlink"))
        #expect(try held(base + "/Shoot/Picks/IMG_0001.CR3 symlink") == "../Raw/IMG_0001.CR3")
        try Links.writeRelativeSymbolicLink(
            to: DiskPath(base + "/Shoot/Raw/IMG_0001.CR3"), at: DiskPath(base + "/Shoot/Raw/IMG_0001.CR3 symlink"))
        #expect(try held(base + "/Shoot/Raw/IMG_0001.CR3 symlink") == "IMG_0001.CR3")

        // The link's folder reached through a link to it: the way is from where the folder really is.
        try FileManager.default.createSymbolicLink(
            atPath: base + "/To Picks", withDestinationPath: base + "/Shoot/Picks")
        try Links.writeRelativeSymbolicLink(
            to: DiskPath(base + "/Shoot/Raw/IMG_0001.CR3"), at: DiskPath(base + "/To Picks/through"))
        #expect(try held(base + "/Shoot/Picks/through") == "../Raw/IMG_0001.CR3")

        // A link to a link leads to that link, which goes on leading wherever it does.
        try Links.writeRelativeSymbolicLink(
            to: DiskPath(base + "/Shoot/Picks/IMG_0001.CR3 symlink"), at: DiskPath(base + "/Elsewhere/again"))
        #expect(try held(base + "/Elsewhere/again") == "../Shoot/Picks/IMG_0001.CR3 symlink")
        #expect(Links.original(of: DiskPath(base + "/Elsewhere/again")) == DiskPath(base + "/Shoot/Raw/IMG_0001.CR3"))
    }

    @Test func aRelativeLinkNeverReplacesAnItem() throws {
        let folder = try TemporaryDirectory(prefix: "browsey-links")
        defer { folder.remove() }
        let original = try file(folder, "a.txt")
        let taken = try file(folder, "taken")
        #expect(throws: POSIXError.self) {
            try Links.writeRelativeSymbolicLink(to: DiskPath(original), at: DiskPath(taken))
        }
        #expect(try String(contentsOfFile: taken, encoding: .utf8) == "text")
        #expect(Links.relativeLinkRefusal(to: DiskPath(original), in: DiskPath(real(folder))) == nil)
    }

    /// An original on another disk is refused, before anything is made: in a folder that is there, in one not made
    /// yet (asked of the nearest folder that is), and through a link to the disk. The same disk reached by a link
    /// is not another disk.
    @Test(.tags(.diskImage), .diskImages)
    func aRelativeLinkToAnotherDiskIsRefused() async throws {
        try await DiskImage.withVolume(.apfs) { volume in
            let folder = try TemporaryDirectory(prefix: "browsey-links")
            defer { folder.remove() }
            let base = real(folder)
            let onDisk = volume.path + "/a.txt"
            try "text".write(toFile: onDisk, atomically: true, encoding: .utf8)
            try FileManager.default.createSymbolicLink(atPath: base + "/To Disk", withDestinationPath: volume.path)
            let original = DiskPath(onDisk)

            #expect(
                Links.relativeLinkRefusal(to: original, in: DiskPath(base)) == RelativeLinkError(original: original))
            #expect(Links.relativeLinkRefusal(to: original, in: DiskPath(base + "/Not/Made")) != nil)
            #expect(Links.relativeLinkRefusal(to: original, in: DiskPath(base + "/To Disk")) == nil)
            #expect(
                Links.relativeLinkRefusal(to: DiskPath(try file(folder, "here.txt")), in: DiskPath(volume.path)) != nil)
            #expect(throws: RelativeLinkError(original: original)) {
                try Links.writeRelativeSymbolicLink(to: original, at: DiskPath(base + "/a.txt symlink"))
            }
            #expect(!FileManager.default.fileExists(atPath: base + "/a.txt symlink"))
            // On the disk itself, beside the original, it is made.
            try Links.writeRelativeSymbolicLink(to: original, at: DiskPath(volume.path + "/a.txt symlink"))
            #expect(try held(volume.path + "/a.txt symlink") == "a.txt")
        }
    }
}
