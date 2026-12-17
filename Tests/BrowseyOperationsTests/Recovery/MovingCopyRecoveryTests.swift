import BrowseyFoundation
import BrowseyTestSupport
// A move to another disk by copy, cut short: the next start never puts its copy in place, as the disk it went to may
// not have kept all of it (a power cut, or the disk pulled out, before the copy was written out), though the journal,
// on the startup disk, says it was whole. Each case is a state such a disk can be left in.
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

struct MovingCopyRecoveryTests {
    private struct Setup {
        var root: String
        var journal: FileWriteJournal
        var trash: String
        var source: String { root + "/src/F" }
        var final: String { root + "/dst/F" }
        var hidden: String { root + "/dst/.F.browsey-00000000" }

        func entry(staged: Bool) -> ReplaceJournalEntry {
            ReplaceJournalEntry(
                id: "move", stagingPath: DiskPath(hidden), finalPath: DiskPath(final), sourcePath: DiskPath(source),
                moved: false, staged: staged,
                movingCopy: true)
        }

        func recover(trashing: Bool = true, atStart: Bool = false) -> RecoveryReport {
            recoverWrites(
                journal,
                trashing
                    ? NativeWriteFileSystem(trash: UndoTestFileSystem.folderTrash(trash)) : NativeWriteFileSystem(),
                logger: RecordingLogger().logger, leaveCopiesForLater: atStart)
        }
    }

    private func withSetup(_ body: (Setup) throws -> Void) throws {
        try withTemporaryDirectory { url in
            let root = url.path
            try Disk.makeDirectories(root + "/trash")
            try Disk.makeDirectories(root + "/dst")
            try body(Setup(root: root, journal: FileWriteJournal.open(root + "/journal.json"), trash: root + "/trash"))
        }
    }

    // The copy, written down as whole, lost its last file with the disk's last writes, and never took its name. Its
    // original is whole: it goes to the Trash, not in place, and the person is told the move didn't happen.
    @Test func aCopyWrittenDownAsWholeStillHiddenGoesToTheTrash() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.source + "/b.txt", "b")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover()

            #expect(
                report.notices == [
                    "“F” was being moved into “dst” when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in the Trash. If it was replacing an item in “dst”, that item may be in the Trash."
                ])
            #expect(Disk.list(setup.root + "/dst") == [])
            #expect(Disk.list(setup.trash) == ["1-F copy"])
            #expect(Disk.list(setup.source) == ["a.txt", "b.txt"])
            #expect(setup.journal.entries().isEmpty)
        }
    }

    // A Replace whose disk kept neither the old item's move to the Trash nor the copy's rename: the old item is at its
    // place, and stays.
    @Test func aReplaceWhoseOldItemIsStillInPlaceKeepsIt() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/new.txt", "new")
            try Disk.write(setup.final + "/old.txt", "old")
            try Disk.write(setup.hidden + "/new.txt", "new")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover()

            #expect(
                report.notices == [
                    "“F” was being moved into “dst” when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in the Trash."
                ])
            #expect(Disk.list(setup.root + "/dst") == ["F"])
            #expect(Disk.read(setup.final + "/old.txt") == "old")
            #expect(Disk.list(setup.trash) == ["1-F copy"])
        }
    }

    // A copy cut short and written down as such: only a copy, its original in place, taken away quietly as before.
    @Test func aCopyNotYetWholeGoesQuietly() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: false)))

            let report = setup.recover()

            #expect(report == RecoveryReport())
            #expect(Disk.list(setup.root + "/dst") == [])
            #expect(Disk.list(setup.trash) == [])
            #expect(setup.journal.entries().isEmpty)
        }
    }

    // On a disk without a Trash, the copy is kept beside its place under a name that isn't its own, and said.
    @Test func aCopyTheTrashRefusesIsKeptBesideItsPlace() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover(trashing: false)

            #expect(
                report.notices == [
                    "“F” was being moved into “dst” when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in “dst” as “F copy”, and may not be complete."
                ])
            #expect(Disk.list(setup.root + "/dst") == ["F copy"])
            #expect(Disk.read(setup.root + "/dst/F copy/a.txt") == "a")
            // Its owner's alone: the folder it copied may have kept others out, and its own rules come only in place.
            #expect((Disk.lstat(setup.root + "/dst/F copy")?.mode).map { $0 & 0o777 } == 0o700)
        }
    }

    // The original gone from its source, whether the copy was written down as whole or not: the copy may hold the only
    // one of what went (a disk that said it wrote the copy's name out, and didn't), so it is kept, never removed.
    @Test func aCopyWhoseOriginalIsGoneIsKeptBesideItsPlace() throws {
        for staged in [true, false] {
            try withSetup { setup in
                try Disk.makeDirectories(setup.root + "/src")
                try Disk.write(setup.hidden + "/a.txt", "a")
                try setup.journal.add(.replace(setup.entry(staged: staged)))

                let report = setup.recover()

                #expect(
                    report.notices == [
                        "“F” was being moved into “dst” when Browsey stopped, and couldn’t be found in “src”. What had been copied is in “dst” as “F copy”, and may not be complete. If it was replacing an item in “dst”, that item may be in the Trash."
                    ], "staged: \(staged)")
                #expect(Disk.list(setup.root + "/dst") == ["F copy"], "staged: \(staged)")
                #expect(Disk.list(setup.trash) == [], "staged: \(staged)")
            }
        }
    }

    // Its source's disk not connected yet (an external disk mounted after the start): nothing is touched, and the entry
    // waits for it.
    @Test func aCopyWhoseSourceDiskIsAwayWaits() {
        let fileSystem = MockWriteServiceFileSystem([("/target/.F.browsey-00000000/a.txt", .file(size: 1))])
        fileSystem.enableTrash()
        let entry = ReplaceJournalEntry(
            id: "move", stagingPath: "/target/.F.browsey-00000000", finalPath: "/target/F",
            sourcePath: "/Volumes/USB/src/F", moved: false, staged: true, movingCopy: true)

        let outcomes = recoverInterruptedReplaces([entry], fileSystem)

        #expect(outcomes.map(\.outcome) == [.unreachable(error: "The disk of “F” isn’t connected.")])
        #expect((try? fileSystem.lstat("/target/.F.browsey-00000000")) != nil)
    }

    // Its source's folder gone from a disk that is connected: the copy doesn't wait for it, unseen, for good. It is kept
    // beside its place.
    @Test func aCopyWhoseSourceFolderIsGoneIsKeptBesideItsPlace() throws {
        try withSetup { setup in
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover()

            #expect(report.notices.count == 1)
            #expect(Disk.list(setup.root + "/dst") == ["F copy"])
            #expect(setup.journal.entries().isEmpty)
        }
    }

    // A file put in place of another by a move, its copy under its hidden name: to the Trash as "<name> copy.<ext>".
    @Test func aFilesCopyGoesToTheTrashUnderItsOwnKindOfName() throws {
        try withSetup { setup in
            try Disk.write(setup.root + "/src/a.txt", "new")
            try Disk.write(setup.root + "/dst/a.txt", "old")
            try Disk.write(setup.root + "/dst/.a.txt.browsey-00000000", "ne")
            try setup.journal.add(
                .replace(
                    ReplaceJournalEntry(
                        id: "file", stagingPath: DiskPath(setup.root + "/dst/.a.txt.browsey-00000000"),
                        finalPath: DiskPath(setup.root + "/dst/a.txt"), sourcePath: DiskPath(setup.root + "/src/a.txt"),
                        moved: false,
                        staged: true, movingCopy: true)))

            let report = setup.recover()

            #expect(
                report.notices == [
                    "“a.txt” was being moved into “dst” when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in the Trash."
                ])
            #expect(Disk.list(setup.trash) == ["1-a copy.txt"])
            #expect(Disk.read(setup.root + "/dst/a.txt") == "old")
            #expect(Disk.read(setup.root + "/src/a.txt") == "new")
        }
    }

    // No hidden copy, something at its place and the original at its source: what is there may be the copy, whole or
    // short, or the item it was to replace (here, the old one, the disk having kept nothing of the move). Nothing is
    // moved; the person is told to keep the original, whether or not the journal kept its mark that the copy was whole.
    @Test func somethingAtItsPlaceWithTheOriginalStillThereIsOnlyToldOf() throws {
        for staged in [true, false] {
            try withSetup { setup in
                try Disk.write(setup.source + "/new.txt", "new")
                try Disk.write(setup.final + "/old.txt", "old")
                try setup.journal.add(.replace(setup.entry(staged: staged)))

                let report = setup.recover()

                #expect(
                    report.notices == [
                        "“F” was being moved into “dst” when Browsey stopped. Keep what is in “src” until you’ve checked “F” in “dst”, which may not be complete."
                    ], "staged: \(staged)")
                #expect(Disk.read(setup.final + "/old.txt") == "old", "staged: \(staged)")
                #expect(Disk.read(setup.source + "/new.txt") == "new", "staged: \(staged)")
                #expect(setup.journal.entries().isEmpty, "staged: \(staged)")
            }
        }
    }

    // In place with its originals gone: the move was done, written out before they went.
    @Test func aCopyInPlaceWithItsOriginalGoneIsDoneWith() throws {
        try withSetup { setup in
            try Disk.makeDirectories(setup.root + "/src")
            try Disk.write(setup.final + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover()

            #expect(report == RecoveryReport())
            #expect(setup.journal.entries().isEmpty)
        }
    }

    // At start, before any window can write, as a moved item is put in place: put off to the retry, its original
    // could be taken away or recreated, or its folder moved, meanwhile.
    @Test func atStartTheCopyIsSetAsideAtOnce() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))

            let report = setup.recover(atStart: true)

            #expect(report.notices.count == 1)
            #expect(Disk.list(setup.trash) == ["1-F copy"])
            #expect(setup.journal.entries().isEmpty)
        }
    }

    // Set aside first by a retry (its disk away at start), a copy that can't be renamed is still told of: it may be the
    // only one of what was moved.
    @Test func aCopyThatCantBeSetAsideOnARetryIsToldOf() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))
            Darwin.chmod(setup.root + "/dst", 0o555)
            defer { Darwin.chmod(setup.root + "/dst", 0o755) }

            let report = recoverWrites(
                setup.journal, NativeWriteFileSystem(trash: UndoTestFileSystem.folderTrash(setup.trash)),
                logger: RecordingLogger().logger, retry: true)

            #expect(report.notices.count == 1)
            #expect(report.notices.first?.hasPrefix("“F” is still under the hidden name “.F.browsey-00000000”") == true)
            #expect(setup.journal.entries().map(\.id) == ["move"])
        }
    }

    // A locked folder copy kept aside is unlocked to be made its owner's alone, never shown with others let in.
    @Test func aLockedFolderCopyKeptAsideIsItsOwnersAlone() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            Darwin.chmod(setup.hidden, 0o755)
            Disk.lock(setup.hidden)
            defer { _ = lchflags(setup.root + "/dst/F copy", 0) }
            try setup.journal.add(.replace(setup.entry(staged: true)))

            _ = setup.recover(trashing: false)

            #expect(Disk.list(setup.root + "/dst") == ["F copy"])
            #expect((Disk.lstat(setup.root + "/dst/F copy")?.mode).map { $0 & 0o777 } == 0o700)
        }
    }

    // The folder its copy was in gone from a disk that is connected (moved or renamed meanwhile): the copy may be the
    // only one of what was moved, so the person is told where to look.
    @Test func aCopyWhoseFolderIsGoneIsToldOf() {
        let fileSystem = MockWriteServiceFileSystem([("/Volumes/USB/keep.txt", .file(size: 1))])
        let entry = ReplaceJournalEntry(
            id: "move", stagingPath: "/Volumes/USB/dst/.F.browsey-00000000", finalPath: "/Volumes/USB/dst/F",
            sourcePath: "/Users/me/src/F", moved: false, staged: true, movingCopy: true, disk: "usb")

        let outcomes = recoverInterruptedReplaces([entry], fileSystem, RecoveryOptions(diskId: { _ in "usb" }))

        #expect(outcomes.map(\.outcome) == [.folderGone])
    }

    // After Keep Both the copy was to have another name: the original is named by its own, the copy by the one it was
    // to have.
    @Test func theOriginalAndTheCopyAreEachNamedByTheirOwnNames() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.root + "/dst/F copy/a.txt", "a")
            var entry = setup.entry(staged: true)
            entry.finalPath = DiskPath(setup.root + "/dst/F copy")
            entry.stagingPath = DiskPath(setup.root + "/dst/.F copy.browsey-00000000")
            try setup.journal.add(.replace(entry))

            let report = setup.recover()

            #expect(
                report.notices == [
                    "“F” was being moved into “dst” when Browsey stopped. Keep what is in “src” until you’ve checked “F copy” in “dst”, which may not be complete."
                ])
        }
    }

    // A source that can't be read just now may hold the original: nothing is touched until it can be.
    @Test func aCopyWhoseSourceCantBeReadWaits() throws {
        try withSetup { setup in
            try Disk.write(setup.source + "/a.txt", "a")
            try Disk.write(setup.hidden + "/a.txt", "a")
            try setup.journal.add(.replace(setup.entry(staged: true)))
            Darwin.chmod(setup.root + "/src", 0)
            defer { Darwin.chmod(setup.root + "/src", 0o755) }

            let report = setup.recover()

            #expect(report == RecoveryReport())
            #expect(Disk.list(setup.root + "/dst") == [".F.browsey-00000000"])
            #expect(setup.journal.entries().map(\.id) == ["move"])
        }
    }
}
