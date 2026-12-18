import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

private let mounts: [Mount] = [
    Mount(path: "/", isLocal: true),
    Mount(path: "/System/Volumes/Data", isLocal: true),
    Mount(path: "/Volumes/Share", isLocal: false),
    Mount(path: "/Volumes/USB", isLocal: true),
    Mount(path: "/Volumes/Share 2", isLocal: true),
    // An automounted share, mounted outside /Volumes.
    Mount(path: "/System/Volumes/Data/mnt/nas", isLocal: false),
]

/// Every path is where it says, except the links listed.
private func linksAt(_ links: [String: String]) -> @Sendable (DiskPath) throws -> DiskPath {
    { path in
        let text = path.string
        for (link, target) in links where text == link || text.hasPrefix(link + "/") {
            return DiskPath(target + text.dropFirst(link.count))
        }
        return path
    }
}

private struct NoSuchFile: Error {}

// The mount that holds a path, by the table alone: the longest mount path above it, a disk whose name starts like
// another's apart; and on this Mac, its own disks are local, from the table the system keeps.
@Suite struct MountHoldingTests {
    @Test func theLongestMountAboveAPathHoldsIt() {
        #expect(MountTable.mount(holding: "/Volumes/Share/a/b", in: mounts)?.path == "/Volumes/Share")
        #expect(MountTable.mount(holding: "/Volumes/Share 2/a", in: mounts)?.path == "/Volumes/Share 2")
        #expect(MountTable.mount(holding: "/System/Volumes/Data/mnt/nas/x", in: mounts)?.isLocal == false)
        #expect(MountTable.mount(holding: "/Users/demo", in: mounts)?.path == "/")
        #expect(MountTable.mount(holding: "/Volumes/share/a", in: mounts)?.path == "/Volumes/Share")
        #expect(MountTable.mount(holding: "relative", in: mounts) == nil)
    }

    @Test func thisMacsOwnDisksAreLocal() {
        #expect(VolumeTokens.isLocal(DiskPath(NSHomeDirectory())))
        #expect(VolumeTokens.isLocal("/"))
    }
}

@Suite struct DiskHasTrashTests {
    let diskHasTrash = makeDiskHasTrash(listMounts: { mounts }, realPath: linksAt([:]))

    @Test func takesANetworkShareToHaveNoTrashInItOrAtItsTop() {
        #expect(!diskHasTrash("/Volumes/Share"))
        #expect(!diskHasTrash("/Volumes/Share/Projects/a.txt"))
    }

    @Test func takesAnyOtherDiskToHaveOne() {
        #expect(diskHasTrash("/Volumes/USB/a.txt"))
        #expect(diskHasTrash("/Users/demo/a.txt"))
    }

    @Test func doesntMistakeADiskWhoseNameStartsLikeASharesForTheShare() {
        #expect(diskHasTrash("/Volumes/Share 2/a.txt"))
    }

    @Test func readsTheDisksEachTimeSinceTheyComeAndGo() {
        final class Current: @unchecked Sendable { var mounts: [Mount] = [] }
        let current = Current()
        let hasTrash = makeDiskHasTrash(listMounts: { current.mounts }, realPath: linksAt([:]))
        #expect(hasTrash("/Volumes/Share/a.txt"))
        current.mounts = [Mount(path: "/Volumes/Share", isLocal: false)]
        #expect(!hasTrash("/Volumes/Share/a.txt"))
    }

    @Test func findsAShareReachedThroughALink() {
        let hasTrash = makeDiskHasTrash(
            listMounts: { mounts }, realPath: linksAt(["/Users/demo/NAS": "/Volumes/Share"]))
        #expect(!hasTrash("/Users/demo/NAS/Projects"))
    }

    @Test func findsAShareNamedInAnotherCase() {
        #expect(!diskHasTrash("/volumes/SHARE/Projects"))
    }

    @Test func findsAShareMountedOutsideVolumes() {
        let hasTrash = makeDiskHasTrash(
            listMounts: { mounts }, realPath: linksAt(["/mnt": "/System/Volumes/Data/mnt"]))
        #expect(!hasTrash("/mnt/nas/a.txt"))
        #expect(hasTrash("/mnt/other/a.txt"))
    }

    @Test func followsThePartOfThePathThatExists() {
        let hasTrash = makeDiskHasTrash(
            listMounts: { mounts },
            realPath: { path in
                if path == "/Users/demo/NAS" { return "/Volumes/Share" }
                if path.string.hasPrefix("/Users/demo/NAS/") { throw NoSuchFile() }
                return path
            })
        #expect(!hasTrash("/Users/demo/NAS/New/Deeper"))
    }

    @Test func goesByThePathAsGivenWhenNoPartOfItCanBeRead() {
        let hasTrash = makeDiskHasTrash(listMounts: { mounts }, realPath: { _ in throw NoSuchFile() })
        #expect(!hasTrash("/Volumes/Share/a.txt"))
        #expect(hasTrash("/Users/demo/a.txt"))
    }

    @Test func theMountTableListsTheStartupDiskWhereverItIsMounted() {
        let listed = MountTable.list()
        #expect(listed.contains(Mount(path: "/", isLocal: true)))
        #expect(listed.contains(Mount(path: "/System/Volumes/Data", isLocal: true)))
    }

    @Test func followsALinkToTheDiskItLeadsTo() throws {
        try withTemporaryDirectory { root in
            try FileManager.default.createSymbolicLink(
                atPath: root.appending("Share").path, withDestinationPath: "/System/Volumes/Data")
            // The link leads to a share as far as this mount table says.
            let hasTrash = makeDiskHasTrash(
                listMounts: { [Mount(path: "/", isLocal: true), Mount(path: "/System/Volumes/Data", isLocal: false)] },
                realPath: MountTable.realPath)
            #expect(!hasTrash(DiskPath(root.appending("Share").appendingPathComponent("New Folder").path)))
        }
    }
}

@Suite struct DiskIdsTests {
    @Test func givesFoldersOnOneDiskTheSameIdAndNilForAPathThatIsntThere() throws {
        try withTemporaryDirectory { root in
            try FileManager.default.createDirectory(at: root.appending("a"), withIntermediateDirectories: false)
            try FileManager.default.createDirectory(at: root.appending("b"), withIntermediateDirectories: false)
            let ids = SystemActions.diskIds(
                paths: [
                    root.appending("a").path, root.appending("b").path, root.appending("missing").path,
                ].map(DiskPath.init))
            #expect(ids[0] != nil)
            #expect(ids[1] == ids[0])
            #expect(ids[2] == nil)
        }
    }

    @Test(.tags(.diskImage), .diskImages)
    func tellsAnotherDiskApartWhereverItIsMountedAlsoThroughALink() async throws {
        try await DiskImage.withVolume(.apfs) { volume in
            try withTemporaryDirectory { root in
                try FileManager.default.createSymbolicLink(
                    atPath: root.appending("link to disk").path, withDestinationPath: volume.path)
                let ids = SystemActions.diskIds(
                    paths: ([root.path, volume.path, root.appending("link to disk").path]).map(DiskPath.init))
                #expect(ids[1] != ids[0])
                #expect(ids[2] == ids[1])
            }
        }
    }
}

@Suite struct TrashStateTests {
    private static func reader(_ folders: [DiskPath: Result<[String], POSIXError>]) -> TrashState.Reader {
        { path, matches in
            guard let found = folders[path] else { throw POSIXError(.ENOENT) }
            return try found.get().first(where: matches)
        }
    }

    private static func isEmpty(_ read: @escaping TrashState.Reader) -> Bool? {
        TrashState.isEmpty(home: "/Users/demo", uid: 501, listMounts: { mounts }, read: read)
    }

    @Test func isEmptyWhenNoTrashHoldsAnythingButFindersDSStore() {
        let read = Self.reader([
            "/Users/demo/.Trash": .success([".DS_Store"]),
            "/Volumes/USB/.Trashes/501": .success([]),
        ])
        #expect(Self.isEmpty(read) == true)
    }

    // Finder's Empty Trash empties every disk's Trash, so one with items makes it worth it.
    @Test func isntEmptyWhenAnotherDisksTrashHoldsSomething() {
        let read = Self.reader([
            "/Users/demo/.Trash": .success([]),
            "/Volumes/USB/.Trashes/501": .success(["old.txt"]),
        ])
        #expect(Self.isEmpty(read) == false)
    }

    // Without Full Disk Access macOS refuses to list the Trash: nothing says it is empty.
    @Test func cantTellWhenTheTrashCantBeRead() {
        let read = Self.reader([
            "/Users/demo/.Trash": .failure(POSIXError(.EPERM))
        ])
        #expect(Self.isEmpty(read) == nil)
    }

    // A network share has no Trash, and reading one may stall: only the home folder's and the local disks' are read,
    // and the first name that counts ends the reading.
    @Test func readsOnlyTheLocalDisksTrashesAndStopsAtTheFirstItem() {
        let asked = ScriptLog()
        let looked = ScriptLog()
        let read: TrashState.Reader = { path, matches in
            asked.add(path.string)
            for name in [".DS_Store", "a.txt", "b.txt"] {
                looked.add(name)
                if matches(name) { return name }
            }
            return nil
        }
        #expect(Self.isEmpty(read) == false)
        #expect(asked.sources == ["/Users/demo/.Trash"])
        #expect(looked.sources == [".DS_Store", "a.txt"])

        let askedOfEmpty = ScriptLog()
        let none: TrashState.Reader = { path, _ in
            askedOfEmpty.add(path.string)
            return nil
        }
        #expect(Self.isEmpty(none) == true)
        #expect(
            askedOfEmpty.sources == [
                "/Users/demo/.Trash", "/Volumes/Share 2/.Trashes/501", "/Volumes/USB/.Trashes/501",
            ])
    }

    @Test func readsTheRealDirectoryListingUpToTheFirstMatch() throws {
        try withTemporaryDirectory { root in
            try Data().write(to: root.appending("a.txt"))
            #expect(try TrashState.readDirectory(DiskPath(root.path)) { _ in true } == "a.txt")
            #expect(try TrashState.readDirectory(DiskPath(root.path)) { $0 != "a.txt" } == nil)
            #expect(throws: POSIXError.self) {
                try TrashState.readDirectory(DiskPath(root.appending("missing").path)) { _ in true }
            }
        }
    }
}

@Suite struct EmptyTrashTests {
    // AppleScript stops waiting for Finder after two minutes, which a large Trash takes longer than.
    @Test func asksFinderWithAWaitOfADayNotAppleScriptsTwoMinutes() async {
        let log = ScriptLog()
        let result = await TrashState.empty { source in log.add(source) }
        #expect(result == .success)
        #expect(
            log.sources == [
                "with timeout of 86400 seconds\ntell application \"Finder\" to empty trash\nend timeout"
            ])
    }

    @Test func reportsTheScriptEnginesOwnErrorLineNotTheScriptThatRan() async {
        let line = "execution error: Not authorized to send Apple events to Finder. (-1743)"
        let result = await TrashState.empty { _ in throw TrashState.AppleScriptFailure(message: line + "\n") }
        #expect(result == .failure(line))
    }
}
