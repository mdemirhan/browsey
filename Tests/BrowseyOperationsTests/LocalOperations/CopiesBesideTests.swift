// The copies a rename or New Folder with Selection makes of a sidecar two pictures share: made under a hidden name,
// then given theirs, on a disk that fails them and beside another app that puts an item at their name meanwhile
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

private typealias Files = NativeTestFiles

@Suite(.localOperationHang)
struct CopiesBesideTests {
    /// The hidden names a copy left in `folder`.
    private func hiddenLeft(_ folder: String) -> [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []).filter { $0.contains(".browsey-") }
    }

    private func partialEntries(_ journal: MemoryJournal) -> [PartialFileJournalEntry] {
        journal.entries.compactMap {
            if case .partialFile(let entry) = $0 { return entry }
            return nil
        }
    }

    // The copy takes its name with what its source has (contents, tag, permissions, date), Undo knows it as the file
    // under that name, and takes it to the Trash.
    @MainActor @Test func aCopyIsMadeWithItsMetadataAndUndoTakesItAway() async throws {
        try await withUndoFolder { root, trashDir in
            let source = root + "/shared.xmp"
            try Files.write(source, "sidecar")
            #expect(Files.setXattr(source, "com.apple.metadata:_kMDItemUserTags", "(\"Red\n6\")") == 0)
            #expect(chmod(source, 0o640) == 0)
            let mtimeMs = 1_600_000_000_000.0
            try NativeWriteFileSystem().utimes(DiskPath(source), mtimeMs, mtimeMs)
            let destination = root + "/Trip.xmp"
            let t = UndoTest(root: root, trashDir: trashDir)

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), t.fileSystem, stop: StopSignal())

            #expect(made.item.status == .completed)
            #expect(made.item.destinationPath?.string == destination)
            #expect(Files.read(destination) == Array("sidecar".utf8))
            #expect(Files.xattrNames(destination).contains("com.apple.metadata:_kMDItemUserTags"))
            let stats = try PosixFileSystem().lstat(DiskPath(destination))
            #expect(stats.mode & 0o7777 == 0o640)
            #expect(stats.mtimeMs == mtimeMs)
            #expect(hiddenLeft(root) == [])
            let step = try #require(made.step)
            guard case .created(let path, let id, let stamp) = step else {
                Issue.record("Not a step of a file made: \(step)")
                return
            }
            #expect(path == DiskPath(destination))
            #expect(id == itemIdOf(stats))
            #expect(stamp?.size == 7)

            t.history.record(
                FinishedWrite(
                    action: .write(.paste), log: .undoable(units: [UndoUnit(steps: [step])]), items: [made.item]))
            let undone = try await t.undo()

            #expect(undone.result?.items.map(\.status) == [.completed])
            #expect(!Files.exists(destination))
            #expect(Files.read(source) == Array("sidecar".utf8))
            #expect(try FileManager.default.contentsOfDirectory(atPath: trashDir).count == 1)
            await t.shutDown()
        }
    }

    // A copy of a locked file is locked too: the lock comes off for the rename to its name and goes back on there.
    @Test func aLockedSidecarIsCopiedLockedUnderItsName() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            #expect(chflags(source, UInt32(UF_IMMUTABLE)) == 0)
            let destination = root.path + "/Trip.xmp"

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), NativeWriteFileSystem(), stop: StopSignal())

            #expect(made.item.status == .completed)
            #expect(made.step != nil)
            #expect(Files.read(destination) == Array("sidecar".utf8))
            #expect(try NativeWriteFileSystem().getFlags(DiskPath(destination)) & UInt32(UF_IMMUTABLE) != 0)
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A copy has its source's rule against deleting it, which refuses a rename too: the rule comes off for the rename
    // to its name and goes back on there.
    @Test func aSidecarWithARuleAgainstDeletingItIsCopiedWithTheRule() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            try runChmod("+a", "everyone deny delete", source)
            defer { try? runChmod("-R", "-N", root.path) }
            let destination = root.path + "/Trip.xmp"

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), NativeWriteFileSystem(), stop: StopSignal())

            #expect(made.item.status == .completed)
            #expect(made.step != nil)
            #expect(Files.read(destination) == Array("sidecar".utf8))
            #expect(try NativeFS.getAcl(destination)?.contains("deny") == true)
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A full FAT disk takes the copy of an empty file but not the "._" file of its tag: the copy fails, and nothing of
    // it is left, under the new name or a hidden one, with or without a stop to watch.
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
                    DiskPath(source), to: DiskPath(destination), NativeWriteFileSystem(),
                    stop: stoppable ? StopSignal() : nil)

                #expect(made.item.status == .failed)
                #expect(made.step == nil)
                #expect(!Files.exists(destination))
                #expect(!Files.exists(volume.path + "/._shared copy.xmp"))
                #expect(hiddenLeft(volume.path) == [])
            }
        }
    }

    // A run of copies into one folder asks once whether items can leave it (each a trip on a share), not once a copy;
    // copies into another folder ask for that one.
    @Test func aRunOfCopiesAsksOnceAFolderWhetherItemsCanLeaveIt() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            try FileManager.default.createDirectory(atPath: root.path + "/other", withIntermediateDirectories: true)
            let disk = UndoTestFileSystem(trashDir: root.path)
            let asked = Locked<[String]>([])
            disk.assertItemsCanLeaveImpl = { folder in asked.mutate { $0.append(NodePath.basename(folder)) } }

            let made = LocalOperations.copyFiles(
                [
                    (source, root.path + "/a.xmp"), (source, root.path + "/b.xmp"), (source, root.path + "/c.xmp"),
                    (source, root.path + "/other/d.xmp"),
                ].map { (DiskPath($0), DiskPath($1)) }, disk, signal: StopSignal())

            #expect(made.map(\.item.status) == [.completed, .completed, .completed, .completed])
            #expect(asked.value == [NodePath.basename(root.path), "other"])
        }
    }

    // A copy the stop reaches is said not made, and leaves nothing; so are the copies after it.
    @Test func aStoppedCopyIsSaidNotMadeAndLeavesNothing() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let signal = StopSignal()
            signal.stop()

            let one = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(root.path + "/a.xmp"), NativeWriteFileSystem(), stop: signal)
            #expect(one.item.status == .cancelled)
            #expect(one.step == nil)
            #expect(one.item.mode == .copy)

            let made = LocalOperations.copyFiles(
                [(source, root.path + "/a.xmp"), (source, root.path + "/b.xmp")].map { (DiskPath($0), DiskPath($1)) },
                NativeWriteFileSystem(),
                signal: signal)

            #expect(made.map(\.item.status) == [.cancelled, .cancelled])
            #expect(made.allSatisfy { $0.step == nil && $0.item.mode == .copy })
            #expect(!Files.exists(root.path + "/a.xmp"))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A copy that fails before it made anything (a Stop already given, a source that can't be read) while another app
    // puts a file at its name: that file is theirs, and is left as it is.
    @Test(arguments: [false, true])
    func aCopyThatFailsAtOnceLeavesAFilePutAtItsNameMeanwhile(stopped: Bool) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/raced.xmp"
            let signal = StopSignal()
            if stopped {
                signal.stop()
            } else {
                #expect(chmod(source, 0) == 0)
            }
            defer { chmod(source, 0o644) }
            let disk = UndoTestFileSystem(trashDir: root.path)
            disk.copyFileImpl = { source, hidden, stop in
                try Files.write(destination, "theirs")
                try disk.base.copyFile(DiskPath(source), DiskPath(hidden), stop: stop, onProgress: nil)
            }

            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: signal)

            #expect(made.item.status == (stopped ? .cancelled : .failed))
            #expect(made.step == nil)
            #expect(Files.read(destination) == Array("theirs".utf8))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // An item put at the name while the copy is made (another app, in that moment) is someone else's: the rename
    // refuses to replace it, the name is said taken, and the hidden copy goes.
    @Test(arguments: [false, true])
    func anItemPutAtTheNameMeanwhileIsLeftAndTheNameSaidTaken(atTheRename: Bool) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "new")
            let destination = root.path + "/raced.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            if atTheRename {
                disk.renameExclusiveImpl = { from, to in
                    try Files.write(to, "theirs")
                    try disk.base.renameExclusive(DiskPath(from), DiskPath(to))
                }
            } else {
                disk.copyFileImpl = { source, hidden, stop in
                    try Files.write(destination, "theirs")
                    try disk.base.copyFile(DiskPath(source), DiskPath(hidden), stop: stop, onProgress: nil)
                }
            }

            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(made.item.error == "An item named \u{201C}raced.xmp\u{201D} already exists.")
            #expect(made.step == nil)
            #expect(Files.read(destination) == Array("theirs".utf8))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A rename to the name that fails for another reason leaves nothing, under either name.
    @Test func aCopyThatCantTakeItsNameLeavesNothing() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/Trip.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            disk.renameExclusiveImpl = { from, to in
                throw NativeError.errno(EIO, syscall: "rename", path: from, dest: to)
            }

            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(made.step == nil)
            #expect(!Files.exists(destination))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A copy that fails part way leaves nothing, a locked one too: a copy of a locked file is locked, and is unlocked
    // to be removed.
    @Test func aLockedCopyThatFailsIsRemoved() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/locked.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            disk.copyFileImpl = { source, hidden, stop in
                try disk.base.copyFile(DiskPath(source), DiskPath(hidden), stop: stop, onProgress: nil)
                try disk.base.setFlags(DiskPath(hidden), UInt32(UF_IMMUTABLE))
                throw NativeError.errno(EIO, syscall: "copyfile", path: source, dest: hidden)
            }

            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(!Files.exists(destination))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A failed copy never removes what was at its name before: that is someone else's.
    @Test func aCopyOntoATakenNameLeavesTheItemThere() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "new")
            let destination = root.path + "/taken.xmp"
            try Files.write(destination, "existing")
            let disk = UndoTestFileSystem(trashDir: root.path)
            let copies = Locked(0)
            disk.copyFileImpl = { source, hidden, stop in
                copies.mutate { $0 += 1 }
                try disk.base.copyFile(DiskPath(source), DiskPath(hidden), stop: stop, onProgress: nil)
            }

            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(made.item.error == "An item named \u{201C}taken.xmp\u{201D} already exists.")
            #expect(Files.read(destination) == Array("existing".utf8))
            #expect(hiddenLeft(root.path) == [])
            // Said at once: nothing was copied only to be cleared away.
            #expect(copies.value == 0)
        }
    }

    // A folder that takes items but lets none be renamed or removed (a drop box) gets no copy: one made there under
    // a hidden name could be neither renamed nor cleared away.
    @Test func aFolderThatLetsNothingLeaveGetsNoCopy() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let folder = root.path + "/drop box"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: false)
            try runChmod("+a", "everyone deny delete_child", folder)
            defer { try? runChmod("-a", "everyone deny delete_child", folder) }

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(folder + "/Trip.xmp"), NativeWriteFileSystem(), stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(
                made.item.error
                    == "Items can be added to \u{201C}drop box\u{201D} but not renamed or removed there, so nothing was put in it."
            )
            #expect(try FileManager.default.contentsOfDirectory(atPath: folder) == [])
        }
    }

    // A copy into a folder gone meanwhile says the folder went, not its source.
    @Test func aCopyIntoAFolderGoneSaysSo() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(root.path + "/gone/Trip.xmp"), NativeWriteFileSystem(),
                stop: StopSignal())

            #expect(made.item.status == .failed)
            #expect(made.item.error == "The folder \u{201C}gone\u{201D} no longer exists.")
        }
    }

    /// How the sidecar a copy is made of is kept from being changed: not at all, locked, by a rule against deleting
    /// it, or both. Its copy has the same.
    enum Guarded: CaseIterable, Sendable {
        case none, locked, rule, lockedAndRule

        var locked: Bool { self == .locked || self == .lockedAndRule }
        var rule: Bool { self == .rule || self == .lockedAndRule }
    }

    /// Unlocks every file in `folder` and takes their rules off, so it can be removed (a lock refuses that first).
    private func unguard(_ folder: String) {
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [] {
            chflags(folder + "/" + name, 0)
        }
        try? runChmod("-R", "-N", folder)
    }

    private func guardFile(_ path: String, _ guarded: Guarded) throws {
        // The rule first: a locked file's rules can't be changed.
        if guarded.rule {
            try runChmod("+a", "everyone deny delete", path)
        }
        if guarded.locked {
            #expect(chflags(path, UInt32(UF_IMMUTABLE)) == 0)
        }
    }

    // A copy whose pictures none of them was renamed is removed again and said not made, with no step of Undo: a
    // locked one too, and one with a rule against deleting it, which come off for the removal.
    @Test(arguments: Guarded.allCases)
    func aCopyLeftOutIsRemovedAgain(guarded: Guarded) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            try guardFile(source, guarded)
            defer { unguard(root.path) }
            let destination = root.path + "/Trip.xmp"
            let disk = NativeWriteFileSystem()
            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())
            #expect(made.step != nil)

            let kept = LocalOperations.keptCopy(
                made, for: [root.path + "/IMG_1.JPG"].map(DiskPath.init), done: [], .rename, disk)

            #expect(kept.step == nil)
            #expect(kept.item.status == .skipped)
            #expect(
                kept.item.error
                    == "This copy wasn\u{2019}t made, because \u{201C}IMG_1.JPG\u{201D} wasn\u{2019}t renamed.")
            #expect(!Files.exists(destination))
            #expect(Files.read(source) == Array("sidecar".utf8))
        }
    }

    // A copy one of whose pictures was renamed is kept as made, with its step.
    @Test func aCopyWhosePictureWasRenamedIsKept() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/Trip.xmp"
            let picture = root.path + "/IMG_1.JPG"
            let disk = NativeWriteFileSystem()
            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())

            let kept = LocalOperations.keptCopy(
                made, for: [picture, root.path + "/IMG_2.JPG"].map(DiskPath.init), done: [DiskPath(picture)], .rename,
                disk)

            #expect(kept.step != nil)
            #expect(kept.item.status == .completed)
            #expect(Files.read(destination) == Array("sidecar".utf8))
        }
    }

    // An item put at the copy's name since it was made is someone else's: it is never removed, nor unlocked to be,
    // and the copy is said kept, with its step (Undo asks about an item that changed).
    @Test(arguments: [false, true])
    func anItemPutAtTheCopysNameIsLeftAsItIs(locked: Bool) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let destination = root.path + "/Trip.xmp"
            let disk = NativeWriteFileSystem()
            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())
            try disk.rm(DiskPath(destination), recursive: false, force: false)
            try Files.write(destination, "theirs")
            if locked {
                #expect(chflags(destination, UInt32(UF_IMMUTABLE)) == 0)
            }

            let kept = LocalOperations.keptCopy(
                made, for: [root.path + "/IMG_1.JPG"].map(DiskPath.init), done: [], .rename, disk)

            #expect(kept.step != nil)
            #expect(kept.item.status == .completed)
            #expect(Files.read(destination) == Array("theirs".utf8))
            #expect((try disk.getFlags(DiskPath(destination)) & UInt32(UF_IMMUTABLE) != 0) == locked)
        }
    }

    // A locked copy, or one with a rule against deleting it, that can't be removed even opened up is kept as it was
    // made: locked again, with its rule, and its step.
    @Test(arguments: [Guarded.locked, .rule, .lockedAndRule])
    func aGuardedCopyThatCantBeRemovedIsGuardedAgain(guarded: Guarded) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            try guardFile(source, guarded)
            defer { unguard(root.path) }
            let destination = root.path + "/Trip.xmp"
            let disk = UndoTestFileSystem(trashDir: root.path)
            let made = LocalOperations.copyFile(DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal())
            #expect(made.step != nil)
            disk.rmImpl = { path, _, _ in throw NativeError.errno(EPERM, syscall: "unlink", path: path) }

            let kept = LocalOperations.keptCopy(
                made, for: [root.path + "/IMG_1.JPG"].map(DiskPath.init), done: [], .rename, disk)

            #expect(kept.step != nil)
            #expect(kept.item.status == .completed)
            #expect(Files.read(destination) == Array("sidecar".utf8))
            #expect((try disk.getFlags(DiskPath(destination)) & UInt32(UF_IMMUTABLE) != 0) == guarded.locked)
            #expect((try NativeFS.getAcl(destination)?.contains("deny") == true) == guarded.rule)
        }
    }

    private func runChmod(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    // A small copy isn't written down in the journal, as a paste's isn't: two writes to it would take longer than
    // the copy.
    @Test func aSmallCopyIsntWrittenDown() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("shared.xmp").path
            try Files.write(source, "sidecar")
            let journal = MemoryJournal()

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(root.path + "/Trip.xmp"), NativeWriteFileSystem(), stop: StopSignal(),
                journal: journal)

            #expect(made.item.status == .completed)
            #expect(journal.writes == [])
        }
    }

    // A large copy is written down while it is under its hidden name, a name recovery knows as the app's own, and
    // the record goes once it has its name.
    @Test func aLargeCopyIsWrittenDownUntilItHasItsName() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("large.xmp").path
            try Files.write(source, "")
            #expect(truncate(source, off_t(journaledFileBytes)) == 0)
            let destination = root.path + "/Trip.xmp"
            let journal = MemoryJournal()
            let disk = UndoTestFileSystem(trashDir: root.path)
            let seen = Locked<[PartialFileJournalEntry]>([])
            disk.renameExclusiveImpl = { from, to in
                let entries = self.partialEntries(journal)
                seen.mutate { $0 = entries }
                #expect(entries.map(\.partialPath.string) == [from])
                #expect(entries.map(\.finalPath.string) == [destination])
                #expect(isStagingName(NodePath.basename(from)))
                try disk.base.renameExclusive(DiskPath(from), DiskPath(to))
            }

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal(), journal: journal)

            #expect(made.item.status == .completed)
            #expect(Files.size(destination) == Int(journaledFileBytes))
            #expect(seen.value.count == 1)
            #expect(journal.entries == [])
            #expect(journal.writes.count == 2)
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A large copy that fails, at the copy or at its rename, is cleared away with its record: nothing is left for the
    // next start.
    @Test(arguments: [false, true])
    func aLargeCopyThatFailsLeavesNoRecord(atTheRename: Bool) throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("large.xmp").path
            try Files.write(source, "")
            #expect(truncate(source, off_t(journaledFileBytes)) == 0)
            let destination = root.path + "/Trip.xmp"
            let journal = MemoryJournal()
            let disk = UndoTestFileSystem(trashDir: root.path)
            if atTheRename {
                disk.renameExclusiveImpl = { from, to in
                    throw NativeError.errno(EIO, syscall: "rename", path: from, dest: to)
                }
            } else {
                disk.copyFileImpl = { source, hidden, stop in
                    try disk.base.copyFile(DiskPath(source), DiskPath(hidden), stop: stop, onProgress: nil)
                    throw NativeError.errno(EIO, syscall: "copyfile", path: source, dest: hidden)
                }
            }

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal(), journal: journal)

            #expect(made.item.status == .failed)
            #expect(journal.writes.count == 2)
            #expect(journal.entries == [])
            #expect(!Files.exists(destination))
            #expect(hiddenLeft(root.path) == [])
        }
    }

    // A large copy that fails and can't be cleared away (its disk refuses) stays written down, for the next start to
    // remove.
    @Test func aLargeCopyThatCantBeClearedAwayStaysWrittenDown() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("large.xmp").path
            try Files.write(source, "")
            #expect(truncate(source, off_t(journaledFileBytes)) == 0)
            let destination = root.path + "/Trip.xmp"
            let journal = MemoryJournal()
            let disk = UndoTestFileSystem(trashDir: root.path)
            let removalWorks = Locked(false)
            disk.renameExclusiveImpl = { from, to in
                throw NativeError.errno(EIO, syscall: "rename", path: from, dest: to)
            }
            disk.rmImpl = { path, recursive, force in
                if !removalWorks.value {
                    throw NativeError.errno(EIO, syscall: "unlink", path: path)
                }
                try disk.base.rm(DiskPath(path), recursive: recursive, force: force)
            }

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal(), journal: journal)

            #expect(made.item.status == .failed)
            let entries = partialEntries(journal)
            #expect(entries.count == 1)
            #expect(hiddenLeft(root.path).count == 1)

            removalWorks.mutate { $0 = true }
            #expect(recoverPartialFiles(entries, disk).map(\.outcome) == [.removedCopy])
            #expect(hiddenLeft(root.path) == [])
            #expect(!Files.exists(destination))
        }
    }

    // A crash between the copy and its rename leaves the copy under its hidden name, with its record: the next start
    // removes it, and nothing has the new name.
    @Test func aLargeCopyACrashLeftIsRemovedAtTheNextStart() throws {
        try withTemporaryDirectory(prefix: "copies-beside") { root in
            let source = root.appending("large.xmp").path
            try Files.write(source, "")
            #expect(truncate(source, off_t(journaledFileBytes)) == 0)
            let destination = root.path + "/Trip.xmp"
            let journal = MemoryJournal()
            let disk = UndoTestFileSystem(trashDir: root.path)
            let recovered = Locked<[PartialFileRecoveryOutcome]>([])
            disk.renameExclusiveImpl = { from, to in
                // The disk as a crash in this moment leaves it, as the next start finds it.
                #expect(Files.exists(from))
                let outcomes = recoverPartialFiles(self.partialEntries(journal), NativeWriteFileSystem())
                recovered.mutate { $0 = outcomes.map(\.outcome) }
                #expect(!Files.exists(from))
                #expect(!Files.exists(to))
                try disk.base.renameExclusive(DiskPath(from), DiskPath(to))
            }

            let made = LocalOperations.copyFile(
                DiskPath(source), to: DiskPath(destination), disk, stop: StopSignal(), journal: journal)

            #expect(recovered.value == [.removedCopy])
            #expect(made.item.status == .failed)
            #expect(!Files.exists(destination))
            #expect(hiddenLeft(root.path) == [])
            #expect(Files.size(source) == Int(journaledFileBytes))
        }
    }
}
