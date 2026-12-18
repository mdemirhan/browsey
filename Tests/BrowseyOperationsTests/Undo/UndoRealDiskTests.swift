// Undo on test disk images, for what the startup disk can't show: the Trash of another disk (its own .Trashes folder),
// and disks that tell names apart by case or don't
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

@MainActor
@Suite(.tags(.diskImage), .diskImages, .localOperationHang)
struct UndoRealDiskTests {
    /// The coordinator as the app runs it on a disk image: the real Trash, the home folder elsewhere.
    private func onDisk(_ kind: DiskImage.Kind, _ body: @MainActor (UndoTest, String) async throws -> Void)
        async throws
    {
        try await withUndoFolder { home, trashDir in
            try await DiskImage.withVolume(kind) { volume in
                let trashItem = TrashItem.live(homePath: DiskPath(home))
                let t = UndoTest(root: home, trashDir: trashDir) { fileSystem in
                    fileSystem.trashImpl = { try trashItem($0) }
                }
                try await body(t, volume.path)
                await t.shutDown()
            }
        }
    }

    private func visible(_ folder: String) -> [String] {
        UndoDisk.names(folder).filter { !$0.hasPrefix(".") }
    }

    @Test func putsAnItemBackFromItsDisksOwnTrash() async throws {
        try await onDisk(.apfs) { t, disk in
            TrashProbe.touch()
            try UndoDisk.write("\(disk)/a.txt", "a")
            let trashed = try await t.trash("\(disk)/a.txt")
            // Fails whenever the Trash can't move the item; then says whether the Mac gave the disk a volume
            // reference at all (see TrashProbe.volumeReference).
            try #require(
                trashed.status == .completed,
                Comment(rawValue: "\(trashed.result?.error ?? ""): \(TrashProbe.volumeReferenceReport(of: disk))"))
            #expect(!UndoDisk.names(disk).contains("a.txt"))
            #expect(try await t.undo().status == .completed)
            #expect(try UndoDisk.read("\(disk)/a.txt") == "a")
            #expect(try await t.undo(.redo).status == .completed)
            #expect(!UndoDisk.names(disk).contains("a.txt"))
        }
    }

    // An item stored with a composed accent comes back from the Trash under its name: the path it has in the Trash
    // is kept as the Trash gave it, and FAT's Trash finds a name only as it was written.
    @Test(arguments: [DiskImage.Kind.apfs, .fat32])
    func putsAnItemStoredWithAComposedAccentBackFromTheTrash(kind: DiskImage.Kind) async throws {
        try await onDisk(kind) { t, disk in
            TrashProbe.touch()
            let name = "caf\u{E9}.txt"
            // Written by `open`, which keeps the name's bytes.
            try NativeTestFiles.write("\(disk)/\(name)", "a")
            let trashed = try await t.trash("\(disk)/\(name)")
            try #require(
                trashed.status == .completed,
                Comment(rawValue: "\(trashed.result?.error ?? ""): \(TrashProbe.volumeReferenceReport(of: disk))"))
            #expect(!NativeTestFiles.exists("\(disk)/\(name)"))
            #expect(try await t.undo().status == .completed)
            #expect(try UndoDisk.read("\(disk)/\(name)") == "a")
            #expect(NativeFS.nameOnDisk("\(disk)/\(name)").map { Array($0.utf8) } == Array(name.utf8))
            #expect(try await t.undo(.redo).status == .completed)
            #expect(!NativeTestFiles.exists("\(disk)/\(name)"))
        }
    }

    @Test func renamesBackANameThatDiffersOnlyInCaseOnADiskThatIgnoresCase() async throws {
        try await onDisk(.apfs) { t, disk in
            try UndoDisk.write("\(disk)/notes.txt", "n")
            try await t.rename("\(disk)/notes.txt", "Notes.txt")
            #expect(UndoDisk.names(disk).contains("Notes.txt"))
            #expect(try await t.prepare().nameTaken.isEmpty)
            #expect(try await t.undo().status == .completed)
            #expect(visible(disk) == ["notes.txt"])
        }
    }

    // "Notes.txt" replaces "notes.txt", the same name on this disk: Undo puts the old item back as "notes.txt", and
    // Redo brings the new one back as "Notes.txt".
    @Test func putsAReplacedItemBackUnderItsOwnNameOnADiskThatIgnoresCase() async throws {
        try await onDisk(.apfs) { t, disk in
            try UndoDisk.mkdir("\(disk)/src")
            try UndoDisk.mkdir("\(disk)/dst")
            try UndoDisk.write("\(disk)/src/Notes.txt", "new")
            try UndoDisk.write("\(disk)/dst/notes.txt", "old")
            let pasteTrash = "\(disk)/paste-trash"
            try UndoDisk.mkdir(pasteTrash)
            try await t.paste(
                .cut, ["\(disk)/src/Notes.txt"], into: "\(disk)/dst", policy: NativePaste.replaceAll,
                fileSystem: NativePaste.withTrash(pasteTrash))
            #expect(visible("\(disk)/dst") == ["Notes.txt"])

            #expect(try await t.undo().status == .completed)
            #expect(visible("\(disk)/dst") == ["notes.txt"])
            #expect(try UndoDisk.read("\(disk)/dst/notes.txt") == "old")
            #expect(visible("\(disk)/src") == ["Notes.txt"])

            #expect(try await t.undo(.redo).status == .completed)
            #expect(visible("\(disk)/dst") == ["Notes.txt"])
            #expect(try UndoDisk.read("\(disk)/dst/Notes.txt") == "new")
        }
    }

    // On a disk that minds case "Notes.txt" and "notes.txt" are two names: the paste replaces nothing, and Undo takes
    // back only the item it moved.
    @Test func replacesNothingSpelledOtherwiseOnADiskThatMindsCase() async throws {
        try await onDisk(.apfsCaseSensitive) { t, disk in
            try UndoDisk.mkdir("\(disk)/src")
            try UndoDisk.mkdir("\(disk)/dst")
            try UndoDisk.write("\(disk)/src/Notes.txt", "new")
            try UndoDisk.write("\(disk)/dst/notes.txt", "old")
            let pasteTrash = "\(disk)/paste-trash"
            try UndoDisk.mkdir(pasteTrash)
            try await t.paste(
                .cut, ["\(disk)/src/Notes.txt"], into: "\(disk)/dst", policy: NativePaste.replaceAll,
                fileSystem: NativePaste.withTrash(pasteTrash))
            #expect(visible("\(disk)/dst") == ["Notes.txt", "notes.txt"])
            #expect(visible(pasteTrash).isEmpty)

            #expect(try await t.undo().status == .completed)
            #expect(visible("\(disk)/dst") == ["notes.txt"])
            #expect(try UndoDisk.read("\(disk)/dst/notes.txt") == "old")
            #expect(visible("\(disk)/src") == ["Notes.txt"])
        }
    }

    // HFS+ keeps how an accent was encoded when a rename changes only that: Undo finds the item itself under the name
    // it goes back to, and neither asks about it nor numbers it.
    @Test func undoesARenameThatChangesOnlyHowAnAccentIsEncoded() async throws {
        let nfc = "caf\u{E9}.txt"
        let nfd = "cafe\u{301}.txt"
        try await onDisk(.hfs) { t, disk in
            try UndoDisk.write("\(disk)/\(nfd)", "c")
            let stored = visible(disk)
            try await t.rename("\(disk)/\(nfd)", nfc)
            #expect(try await t.prepare().nameTaken.isEmpty)
            #expect(try await t.undo().status == .completed)
            #expect(visible(disk).map { Array($0.utf8) } == stored.map { Array($0.utf8) })

            try await t.batchRename([("\(disk)/\(nfd)", nfc)])
            #expect(try await t.prepare().nameTaken.isEmpty)
            #expect(try await t.undo().status == .completed)
            #expect(visible(disk).map { Array($0.utf8) } == stored.map { Array($0.utf8) })
        }
    }

    // A rename HFS+ keeps as it was (only how an accent is encoded changes) is undone once, alone or with others: the
    // next Undo goes on to what was done before it.
    @Test(arguments: [false, true])
    func aRenameTheDiskKeptAsItWasLeavesUndoToWhatCameBefore(ofSeveral: Bool) async throws {
        let nfc = "caf\u{E9}.txt"
        let nfd = "cafe\u{301}.txt"
        try await onDisk(.hfs) { t, disk in
            try UndoDisk.write("\(disk)/a.txt", "a")
            try UndoDisk.write("\(disk)/\(nfd)", "c")
            try await t.rename("\(disk)/a.txt", "b.txt")
            let before = try #require(t.history.top(.undo))
            if ofSeveral {
                try await t.batchRename([("\(disk)/\(nfd)", nfc)])
            } else {
                try await t.rename("\(disk)/\(nfd)", nfc)
            }
            #expect(try await t.undo().status == .completed)
            #expect(t.history.top(.undo)?.id == before.id)
            #expect(try await t.undo().status == .completed)
            #expect(visible(disk).contains("a.txt"))
            #expect(!visible(disk).contains("b.txt"))
            #expect(t.history.top(.undo) == nil)
        }
    }

    // A rename of several that HFS+ keeps as it was, made with a sidecar copied beside it: Undo takes the copy to the
    // Trash, and Redo puts it back.
    @Test func redoPutsBackACopyMadeBesideARenameTheDiskKeptAsItWas() async throws {
        let nfc = "caf\u{E9}.txt"
        let nfd = "cafe\u{301}.txt"
        try await onDisk(.hfs) { t, disk in
            try UndoDisk.write("\(disk)/\(nfd)", "c")
            try UndoDisk.write("\(disk)/a.xmp", "x")
            try await t.batchRename(
                BatchRenameRequest(
                    items: [.init(sourcePath: DiskPath("\(disk)/\(nfd)"), destinationName: nfc, isFolder: false)],
                    onConflict: .number, numberSeparator: " ",
                    copies: [.init(sourcePath: DiskPath("\(disk)/a.xmp"), destinationName: "b.xmp")]))
            #expect(visible(disk).contains("b.xmp"))
            #expect(try await t.undo().status == .completed)
            #expect(!visible(disk).contains("b.xmp"))
            #expect(t.history.top(.redo) != nil)
            #expect(try await t.undo(.redo).status == .completed)
            #expect(try UndoDisk.read("\(disk)/b.xmp") == "x")
        }
    }

    // A rename of several given the path spelled otherwise than HFS+ holds it, to the name the disk holds: Undo puts
    // the name back as asked, which HFS+ keeps as it was, and goes on to what was done before.
    @Test func undoGoesOnPastARenameOfSeveralGivenAnotherSpellingOfThePath() async throws {
        let nfc = "caf\u{E9}.txt"
        let nfd = "cafe\u{301}.txt"
        try await onDisk(.hfs) { t, disk in
            try UndoDisk.write("\(disk)/a.txt", "a")
            try UndoDisk.write("\(disk)/\(nfd)", "c")
            try await t.rename("\(disk)/a.txt", "b.txt")
            let before = try #require(t.history.top(.undo))
            try await t.batchRename([("\(disk)/\(nfc)", nfd)])
            #expect(try await t.undo().status == .completed)
            #expect(t.history.top(.undo)?.id == before.id)
        }
    }

    // HFS+ keeps a letter newer than its own table whole (U+1B06), so its decomposed spelling is another item's name:
    // what a write made is named as itself, and Undo leaves that other item alone. A name with that letter and an
    // accent HFS+ decomposes is named as the disk holds both.
    @Test func namesWhatWasMadeAsItselfBesideAnItemOfItsDecomposedSpelling() async throws {
        let whole = "\u{1B06}.txt"
        let split = "\u{1B05}\u{1B35}.txt"
        let mixed = "caf\u{E9}\u{1B06}.txt"
        try await onDisk(.hfs) { t, disk in
            try NativeTestFiles.write("\(disk)/\(split)", "bystander")
            try UndoDisk.write("\(disk)/a.txt", "mine")
            let renamed = try await t.rename("\(disk)/a.txt", whole)
            #expect(renamed.result?.items.first?.destinationPath == DiskPath("\(disk)/\(whole)"))
            #expect(try await t.undo().status == .completed)
            #expect(try UndoDisk.read("\(disk)/a.txt") == "mine")
            #expect(NativeTestFiles.read("\(disk)/\(split)") == Array("bystander".utf8))

            let again = try await t.rename("\(disk)/a.txt", mixed)
            let held = try #require(visible(disk).first { $0 == mixed })
            #expect(again.result?.items.first?.destinationPath == DiskPath("\(disk)/\(held)"))
            #expect(try await t.undo().status == .completed)
            #expect(try UndoDisk.read("\(disk)/a.txt") == "mine")
        }
    }

    // An item put back under a name HFS+ spells otherwise, beside an item of the same step that can't be put back (it
    // is locked) and whose name is that name once both are decomposed: the item is back, not said to wait for the
    // other.
    @Test func anItemPutBackIsntSaidToWaitForAnotherOfTheSameNameDecomposed() async throws {
        let asked = "caf\u{E9}\u{1B06}.txt"
        let stored = "cafe\u{301}\u{1B06}.txt"
        let split = "cafe\u{301}\u{1B05}\u{1B35}.txt"
        try await onDisk(.hfs) { t, disk in
            try NativeTestFiles.write("\(disk)/\(stored)", "a")
            try UndoDisk.write("\(disk)/x.txt", "x")
            try await t.batchRename([("\(disk)/\(asked)", "a.txt"), ("\(disk)/x.txt", split)])
            #expect(chflags("\(disk)/\(split)", UInt32(UF_IMMUTABLE)) == 0)
            defer { _ = chflags("\(disk)/\(split)", 0) }
            let undone = try await t.undo()
            #expect(!visible(disk).contains("a.txt"))
            let back = undone.result?.items.filter { $0.sourcePath?.name == "a.txt" } ?? []
            #expect(back.map(\.status) == [.completed])
        }
    }

    // A folder merged into one already there that the disk spells otherwise (another case on APFS; another encoding
    // of an accent on exFAT and FAT32, which find it by either): the paste names the folder, and what went into it, as
    // the disk does, and Undo takes those items back out of it.
    @Test(arguments: [DiskImage.Kind.apfs, .exfat, .fat32])
    func namesAFolderMergedIntoAsTheDiskSpellsIt(kind: DiskImage.Kind) async throws {
        let (pasted, there) = kind == .apfs ? ("Photos", "photos") : ("caf\u{E9}", "cafe\u{301}")
        try await onDisk(kind) { t, disk in
            #expect(Darwin.mkdir("\(disk)/src", 0o755) == 0 && Darwin.mkdir("\(disk)/dst", 0o755) == 0)
            // Made by `mkdir` and `open`, which keep the names' bytes.
            #expect(Darwin.mkdir("\(disk)/src/\(pasted)", 0o755) == 0)
            #expect(Darwin.mkdir("\(disk)/dst/\(there)", 0o755) == 0)
            try NativeTestFiles.write("\(disk)/src/\(pasted)/new.txt", "n")
            try NativeTestFiles.write("\(disk)/dst/\(there)/old.txt", "o")
            let result = try await t.paste(.copy, ["\(disk)/src/\(pasted)"], into: "\(disk)/dst")
            #expect(result.items.first?.destinationPath == DiskPath("\(disk)/dst/\(there)"))
            let inside = result.items.dropFirst().compactMap(\.destinationPath)
            #expect(inside == [DiskPath("\(disk)/dst/\(there)/new.txt")])
            #expect(visible("\(disk)/dst").map { Array($0.utf8) } == [Array(there.utf8)])

            #expect(try await t.undo().status == .completed)
            #expect(visible("\(disk)/dst/\(there)") == ["old.txt"])
            #expect(t.history.top(.undo) == nil)
        }
    }

    @Test func keepsBothOnlyWhenTheVeryNameIsTakenOnADiskThatMindsCase() async throws {
        try await onDisk(.apfsCaseSensitive) { t, disk in
            try UndoDisk.write("\(disk)/a.txt", "a")
            try UndoDisk.write("\(disk)/b.txt", "b")
            try await t.rename("\(disk)/a.txt", "x.txt")
            try await t.rename("\(disk)/b.txt", "y.txt")
            // "A.txt" is another name here; "b.txt" is the very one.
            try UndoDisk.write("\(disk)/A.txt", "someone else's A")
            try UndoDisk.write("\(disk)/b.txt", "someone else's b")
            #expect(try await t.prepare().nameTaken == ["b.txt"])
            try await t.undo()
            #expect(try UndoDisk.read("\(disk)/b 2.txt") == "b")
            #expect(try await t.prepare().nameTaken.isEmpty)
            try await t.undo()
            #expect(try UndoDisk.read("\(disk)/a.txt") == "a")
            #expect(try UndoDisk.read("\(disk)/A.txt") == "someone else's A")
        }
    }
}
