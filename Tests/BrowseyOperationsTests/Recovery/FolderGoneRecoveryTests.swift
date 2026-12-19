import BrowseyFoundation
import BrowseyTestSupport
// Entries of the journal whose folder is gone: told from a disk that is away by the disk each entry was written for
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

struct FolderGoneRecoveryTests {
    /// A disk of the folders in `folders`; everything else isn't there.
    private func lstat(_ folders: Set<String>, failing: Int32 = ENOENT) -> (DiskPath) throws -> WriteServiceStats {
        { path in
            guard folders.contains(path.string) else { throw OperationError("gone: \(path)", code: .errno(failing)) }
            return WriteServiceStats(type: .directory, ino: 1, dev: 1)
        }
    }

    private let hidden = "/Volumes/Stick/Photos/Trip/.a.txt.browsey-0123abcd"

    @Test func aFolderGoneFromItsOwnDiskIsGoneForGood() {
        let disk: (DiskPath) -> String? = { $0.isAtOrInside("/Volumes/Stick") ? "stick-1" : "startup" }
        // "Trip" is gone, "Photos" is there, on the disk the entry was written for.
        let there = lstat(["/", "/Volumes", "/Volumes/Stick", "/Volumes/Stick/Photos"])
        #expect(folderIsGoneForGood(there, DiskPath(hidden), disk: "stick-1", disk))
        // The item's own folder is there: only the item is gone from it, which is another matter.
        let whole = lstat(["/", "/Volumes", "/Volumes/Stick", "/Volumes/Stick/Photos", "/Volumes/Stick/Photos/Trip"])
        #expect(!folderIsGoneForGood(whole, DiskPath(hidden), disk: "stick-1", disk))
    }

    @Test func aDiskThatIsAwayOrAnotherOfItsNameOrUnknownIsNot() {
        let disk: (DiskPath) -> String? = { $0.isAtOrInside("/Volumes/Stick") ? "stick-2" : "startup" }
        // The disk isn't connected: the nearest folder still there is on the startup disk.
        #expect(!folderIsGoneForGood(lstat(["/", "/Volumes"]), DiskPath(hidden), disk: "stick-1", disk))
        // Another disk of the same name is in its place.
        #expect(
            !folderIsGoneForGood(lstat(["/", "/Volumes", "/Volumes/Stick"]), DiskPath(hidden), disk: "stick-1", disk))
        // An entry from before the disk was kept, or a disk that has no id.
        #expect(!folderIsGoneForGood(lstat(["/", "/Volumes", "/Volumes/Stick"]), DiskPath(hidden), disk: nil, disk))
        #expect(
            !folderIsGoneForGood(lstat(["/", "/Volumes", "/Volumes/Stick"]), DiskPath(hidden), disk: "stick-2") { _ in
                nil
            })
        // A disk that can't be read says nothing.
        let unreadable = lstat(["/", "/Volumes", "/Volumes/Stick"], failing: EIO)
        #expect(!folderIsGoneForGood(unreadable, DiskPath(hidden), disk: "stick-2", disk))
    }

    // A source whose disk's folder under /Volumes is missing may be on a disk that isn't connected, whatever the
    // disk's name starts with: a combining mark too, which cutting the path by `Character` glued to the slash.
    @Test(arguments: ["Stick", "\u{301}Stick", "e\u{301}"])
    func aSourceOnADiskMissingFromVolumesMayBeAway(name: String) {
        let source = DiskPath("/Volumes/\(name)/Photos/a.txt")
        let disk = DiskPath("/Volumes/\(name)")
        func folders(_ there: Set<DiskPath>) -> (DiskPath) throws -> WriteServiceStats {
            { path in
                guard there.contains(path) else { throw OperationError("gone: \(path)", code: .errno(ENOENT)) }
                return WriteServiceStats(type: .directory, ino: 1, dev: 1)
            }
        }
        #expect(sourceDiskMayBeAway(source, folders(["/", "/Volumes"])), "\(source.debugDescription)")
        #expect(!sourceDiskMayBeAway(source, folders(["/", "/Volumes", disk])))
        // The disk's own folder, and anywhere off /Volumes, is no source on a disk.
        #expect(!sourceDiskMayBeAway(disk, folders(["/", "/Volumes"])))
        #expect(!sourceDiskMayBeAway(DiskPath("/Users/\(name)/a.txt"), folders(["/"])))
    }

    // A path a damaged journal gives, empty or relative, is no source on a disk, and is answered at once.
    @Test(.timeLimit(.minutes(1)), arguments: ["", "Volumes/Stick/a.txt", "a.txt"])
    func aPathWithNoTopIsNoSourceOnADisk(path: String) {
        #expect(!sourceDiskMayBeAway(DiskPath(path)) { _ in throw OperationError("gone", code: .errno(ENOENT)) })
    }

    @Test func theAppsJournalWritesEachEntrysDiskAndKeepsItWhenTheEntryIsAddedAgain() throws {
        try withTemporaryDirectory(prefix: "journal-disk") { root in
            let path = root.path + "/journal.json"
            let asked = Locked<[String]>([])
            let journal = FileWriteJournal.open(path) { folder in
                asked.mutate { $0.append(folder.string) }
                return "disk-of-\(folder.name)"
            }
            var replace = ReplaceJournalEntry(
                id: "r", stagingPath: "/a/dst/.x.browsey-00000000", finalPath: "/a/dst/x", sourcePath: "/a/src/x",
                moved: true, staged: false)
            try journal.add(.replace(replace))
            replace.staged = true
            try journal.addFlushed(.replace(replace))
            try journal.add(
                .partialFile(.init(id: "p", partialPath: "/b/big/.y.browsey-00000000", finalPath: "/b/big/y")))
            try journal.add(
                .batchRename(
                    .init(
                        id: "b",
                        items: [
                            .init(
                                temporaryPath: "/c/pics/.browsey-rename-000000000000", originalPath: "/c/pics/1",
                                newPath: "/c/pics/2")
                        ])))
            // Read once for each entry.
            #expect(asked.value == ["/a/dst", "/b/big", "/c/pics"])
            let read = FileWriteJournal.open(path).entries()
            #expect(read.map(\.disk) == ["disk-of-dst", "disk-of-big", "disk-of-pics"])
            replace.disk = "disk-of-dst"
            #expect(read.first == .replace(replace))
            // A journal that doesn't keep the disk, and a file written before it was kept.
            let plain = FileWriteJournal.open(root.path + "/plain.json")
            replace.disk = nil
            try plain.add(.replace(replace))
            #expect(FileWriteJournal.open(root.path + "/plain.json").entries() == [.replace(replace)])
            #expect(try String(contentsOfFile: root.path + "/plain.json", encoding: .utf8).contains("disk") == false)
        }
    }

    // A crash left a moved item under its hidden name; its folder was then removed. The disk is right there, so
    // nothing waits for it: the entry goes, with one notice, instead of asking for the disk at every start.
    @Test func letsGoOfEntriesWhoseFolderIsGoneFromADiskThatIsConnected() throws {
        try withTemporaryDirectory(prefix: "folder-gone") { root in
            let journal = FileWriteJournal.open(root.path + "/journal.json")
            let disk = try #require(NativeFS.diskId(of: DiskPath(root.path)))
            let gone = root.path + "/removed-folder"
            let hidden = gone + "/.a.txt.browsey-0123abcd"
            try journal.add(
                .replace(
                    .init(
                        id: "moved", stagingPath: DiskPath(hidden), finalPath: DiskPath(gone + "/a.txt"),
                        sourcePath: DiskPath(root.path + "/src/a.txt"), moved: true, staged: true, disk: disk)))
            try journal.add(
                .replace(
                    .init(
                        id: "copied", stagingPath: DiskPath(gone + "/.b.txt.browsey-0123abcd"),
                        finalPath: DiskPath(gone + "/b.txt"),
                        sourcePath: DiskPath(root.path + "/src/b.txt"), moved: false, staged: false, disk: disk)))
            try journal.add(
                .partialFile(
                    .init(
                        id: "part", partialPath: DiskPath(gone + "/.c.bin.browsey-0123abcd"),
                        finalPath: DiskPath(gone + "/c.bin"),
                        disk: disk)))
            try journal.add(
                .batchRename(
                    .init(
                        id: "batch",
                        items: [
                            .init(
                                temporaryPath: DiskPath(gone + "/.browsey-rename-0123456789ab"),
                                originalPath: DiskPath(gone + "/1"),
                                newPath: DiskPath(gone + "/2"))
                        ], disk: disk)))
            // The same, written before the disk was kept: it may be a disk that is away, and stays.
            try journal.add(
                .replace(
                    .init(
                        id: "old", stagingPath: DiskPath(gone + "/.d.txt.browsey-0123abcd"),
                        finalPath: DiskPath(gone + "/d.txt"),
                        sourcePath: DiskPath(root.path + "/src/d.txt"), moved: true, staged: true)))

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            #expect(journal.entries().map(\.id) == ["old"])
            #expect(report.notices.count == 2)
            #expect(
                report.notices.contains(
                    "“a.txt” was being moved into “removed-folder” when Browsey stopped, and that folder is no longer where it was. If the folder was moved or renamed, “a.txt” is in it under the hidden name “.a.txt.browsey-0123abcd”."
                ))
            // The next start says nothing more of them.
            let again = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)
            #expect(again.notices.count == 1)
            #expect(journal.entries().map(\.id) == ["old"])
        }
    }
}
