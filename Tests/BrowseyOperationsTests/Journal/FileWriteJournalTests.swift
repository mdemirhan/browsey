import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing
import os

@testable import BrowseyOperations

struct FileWriteJournalTests {
    private func entry(_ directory: TemporaryDirectory, _ id: String, staged: Bool = true) -> WriteJournalEntry {
        .replace(
            ReplaceJournalEntry(
                id: id, stagingPath: directory.path + "/.\(id).txt.browsey-00000000",
                finalPath: directory.path + "/\(id).txt", sourcePath: directory.path + "/source/\(id).txt",
                moved: false, staged: staged))
    }

    @Test func keepsItsEntriesAcrossAReopen() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(entry(directory, "a"))
            try journal.add(entry(directory, "b"))

            let reopened = FileWriteJournal.open(filePath)

            #expect(reopened.entries() == [entry(directory, "a"), entry(directory, "b")])
            // Written in one piece: no temporary file is left next to it.
            #expect(!Disk.exists(filePath + ".tmp"))
        }
    }

    @Test func replacesAnEntryAddedAgainWithTheSameId() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(entry(directory, "a", staged: false))
            try journal.add(entry(directory, "a", staged: true))

            #expect(journal.entries() == [entry(directory, "a", staged: true)])
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "a", staged: true)])
        }
    }

    // Only an entry added flushed is on the drive before the call returns; the other writes don't wait for that.
    @Test func flushesOnlyAnEntryAddedFlushed() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let flushes = Locked<[Bool]>([])
            let journal = FileWriteJournal.open(filePath) { path, contents, flush in
                flushes.mutate { $0.append(flush) }
                try FileWriteJournal.writeWhole(path, contents, flush: flush)
            }

            try journal.add(entry(directory, "a"))
            try journal.addFlushed(entry(directory, "b"))
            try journal.remove("a")

            #expect(flushes.value == [false, true, false])
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "b")])
            #expect(!Disk.exists(filePath + ".tmp"))
        }
    }

    // The data folder deleted while the app runs: the next write makes it again, or every folder copy would fail.
    @Test func makesItsFolderAgainWhenItIsGone() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/data/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(entry(directory, "a"))
            try FileManager.default.removeItem(atPath: directory.path + "/data")

            try journal.add(entry(directory, "b"))
            try journal.addFlushed(entry(directory, "c"))

            #expect(
                FileWriteJournal.open(filePath).entries()
                    == [entry(directory, "a"), entry(directory, "b"), entry(directory, "c")])
        }
    }

    @Test func takesOutARemovedEntryOnDiskToo() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(entry(directory, "a"))
            try journal.add(entry(directory, "b"))
            try journal.remove("a")
            // Removing one that isn't there changes nothing.
            try journal.remove("missing")

            #expect(journal.entries() == [entry(directory, "b")])
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "b")])
        }
    }

    // The journal is on the startup disk: when that is full, the copy to another disk with room isn't blamed on the
    // destination.
    @Test func saysTheStartupDiskIsFullWhenItCantBeWrittenForLackOfSpace() async throws {
        try await withTemporaryDirectory { directory in
            let journal = FileWriteJournal.open(directory.path + "/replace-journal.json") { path, _ in
                throw NativeError.errno(ENOSPC, syscall: "open", path: path + ".tmp")
            }
            let source = directory.path + "/source"
            let destination = directory.path + "/destination"
            try Disk.write(source + "/Photos/a.jpg", "a")
            try Disk.makeDirectories(destination)

            let run = try await runPaste(
                mode: .copy, sources: [source + "/Photos"], into: destination,
                fileSystem: NativePaste.asOnAnotherDisk(source), writeJournal: journal)

            #expect(
                run.result?.items.map { [$0.status.rawValue, $0.error ?? ""] } == [
                    [
                        "failed",
                        "Browsey couldn’t save its recovery information because the startup disk is full. Free some space there and try again.",
                    ]
                ])
            #expect(Disk.list(destination) == [])
        }
    }

    // A change the file couldn't take isn't kept in the journal either: an entry that couldn't be added isn't there
    // (and isn't written with the next change), and one whose removal couldn't be written stays.
    @Test func keepsOnlyWhatTheFileTook() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let failing = OSAllocatedUnfairLock(initialState: false)
            let journal = FileWriteJournal.open(filePath) { path, contents in
                if failing.withLock({ $0 }) {
                    throw NativeError.errno(EIO, syscall: "write", path: path + ".tmp")
                }
                try FileWriteJournal.writeWhole(path, contents, flush: false)
            }
            try journal.add(entry(directory, "a"))

            failing.withLock { $0 = true }
            #expect(throws: OperationError.self) { try journal.add(entry(directory, "b")) }
            #expect(journal.entries() == [entry(directory, "a")])
            #expect(throws: OperationError.self) { try journal.remove("a") }
            #expect(journal.entries() == [entry(directory, "a")])

            failing.withLock { $0 = false }
            try journal.add(entry(directory, "c"))
            #expect(journal.entries() == [entry(directory, "a"), entry(directory, "c")])
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "a"), entry(directory, "c")])
        }
    }

    // Adds and removals from many threads at once: each is written whole, one at a time, so the file ends holding
    // exactly what the journal does.
    @Test func endsWithTheFileHoldingWhatTheJournalDoesAfterChangesFromManyThreads() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            DispatchQueue.concurrentPerform(iterations: 64) { index in
                try? journal.add(entry(directory, "e\(index)"))
                if index % 2 == 0 {
                    try? journal.remove("e\(index)")
                }
            }

            let kept = journal.entries()
            #expect(Set(kept.map(\.id)) == Set((0..<64).filter { $0 % 2 == 1 }.map { "e\($0)" }))
            #expect(FileWriteJournal.open(filePath).entries() == kept)
            #expect(!Disk.exists(filePath + ".tmp"))
        }
    }

    // The journal's own failure is what it says.
    @Test func saysItCouldntSaveItsRecoveryInformationWhenItCantBeWrittenOtherwise() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath) { path, _ in
                throw NativeError.errno(EIO, syscall: "open", path: path + ".tmp")
            }
            #expect(
                throws: OperationError.self,
                performing: { try journal.add(entry(directory, "a")) })
            do {
                try journal.add(entry(directory, "a"))
            } catch {
                #expect(errorMessage(error) == "Browsey couldn’t save its recovery information.")
            }
            // A temporary file that can't be made is the disk's own failure, said the same way.
            try Disk.makeDirectories(filePath + ".tmp")
            do {
                try FileWriteJournal.open(filePath).add(entry(directory, "b"))
                Issue.record("the write should have failed")
            } catch {
                #expect(errorMessage(error) == "Browsey couldn’t save its recovery information.")
            }
        }
    }

    // A file that is there but can't be read (its permissions, a failing disk) is no empty journal: it is kept aside
    // whole, as one that doesn't parse is, and the next write starts a new file beside it.
    @Test func keepsAFileThatCantBeReadAsideAndStartsANewOne() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let crashed = entry(directory, "crashed")
            try FileWriteJournal.open(filePath).add(crashed)
            let written = try #require(Disk.read(filePath))
            Disk.chmod(filePath, 0)

            let journal = FileWriteJournal.open(filePath)
            #expect(journal.entries() == [])
            try journal.add(entry(directory, "next"))

            let keptAside = Disk.list(directory.path).filter { $0.hasPrefix("replace-journal.json.unreadable-") }
            #expect(keptAside.count == 1)
            let asidePath = directory.path + "/" + (keptAside.first ?? "")
            Disk.chmod(asidePath, 0o644)
            #expect(Disk.read(asidePath) == written)
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "next")])
        }
    }

    // A folder in the file's place can't be read as a file: it is moved aside too, so the journal can be written.
    @Test func keepsAFolderInTheFilesPlaceAside() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            try Disk.makeDirectories(filePath)

            let journal = FileWriteJournal.open(filePath)
            try journal.add(entry(directory, "next"))

            #expect(Disk.list(directory.path).filter { $0.hasPrefix("replace-journal.json.unreadable-") }.count == 1)
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "next")])
        }
    }

    @Test func opensEmptyWhenTheFileIsMissingUnreadableAsJSONOrNotAListOfEntries() throws {
        try withTemporaryDirectory { directory in
            #expect(FileWriteJournal.open(directory.path + "/missing.json").entries() == [])

            let corrupt = directory.path + "/corrupt.json"
            try Disk.write(corrupt, #"[{"id": "a", "stagingPa"#)
            #expect(FileWriteJournal.open(corrupt).entries() == [])
            // What it may still say is kept aside, not written over by the next Replace.
            let keptAside = Disk.list(directory.path).filter { $0.hasPrefix("corrupt.json.unreadable-") }
            #expect(keptAside.count == 1)
            #expect(Disk.read(directory.path + "/" + (keptAside.first ?? "")) == #"[{"id": "a", "stagingPa"#)

            let notAList = directory.path + "/object.json"
            try Disk.write(notAList, #"{"id":"a"}"#)
            #expect(FileWriteJournal.open(notAList).entries() == [])

            // Entries of the wrong shape are dropped; good ones next to them are kept.
            let mixed = directory.path + "/mixed.json"
            let good = entry(directory, "good")
            try Disk.write(mixed, "[{\"id\":\"broken\"}," + JournalJSON.object(good.jsonObject) + "]")
            #expect(FileWriteJournal.open(mixed).entries() == [good])
        }
    }

    /// The file holds each entry's keys in a fixed order, and none an entry leaves out.
    @Test func writesEntriesInTheJournalsFormat() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(
                .replace(
                    ReplaceJournalEntry(
                        id: "0011223344556677", stagingPath: "/d/.f.browsey-0a1b2c3d", finalPath: "/d/f",
                        sourcePath: "/s/f", moved: false, staged: false, movingCopy: true)))
            try journal.add(
                .partialFile(PartialFileJournalEntry(id: "8899aabbccddeeff", partialPath: "/d/.b", finalPath: "/d/b")))

            #expect(
                Disk.read(filePath)
                    == #"[{"id":"0011223344556677","stagingPath":"/d/.f.browsey-0a1b2c3d","finalPath":"/d/f","sourcePath":"/s/f","moved":false,"staged":false,"movingCopy":true},{"kind":"partial_file","id":"8899aabbccddeeff","partialPath":"/d/.b","finalPath":"/d/b"}]"#
            )
            #expect(FileWriteJournal.open(filePath).entries() == journal.entries())
        }
    }

    /// A rename of several is kept in the same format: its kind, its id and each item's three paths.
    @Test func writesARenameOfSeveralInTheJournalsFormat() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath)
            try journal.add(
                .batchRename(
                    BatchRenameJournalEntry(
                        id: "0123456789abcdef",
                        items: [
                            .init(
                                temporaryPath: "/d/.browsey-rename-0a1b2c3d4e5f", originalPath: "/d/a",
                                newPath: "/d/b"),
                            .init(
                                temporaryPath: "/d/.browsey-rename-a0b1c2d3e4f5", originalPath: "/d/b",
                                newPath: "/d/a"),
                        ])))

            #expect(
                Disk.read(filePath)
                    == #"[{"kind":"batch_rename","id":"0123456789abcdef","items":[{"temporaryPath":"/d/.browsey-rename-0a1b2c3d4e5f","originalPath":"/d/a","newPath":"/d/b"},{"temporaryPath":"/d/.browsey-rename-a0b1c2d3e4f5","originalPath":"/d/b","newPath":"/d/a"}]}]"#
            )
            #expect(FileWriteJournal.open(filePath).entries() == journal.entries())
        }
    }

    // Paths are written by hand: a quote, a backslash, a line break, a tab, a control character, a name stored
    // decomposed and one beyond the basic plane come back as they were, byte for byte. One that didn't would set the
    // whole journal aside, and the items it guards with it.
    @Test func readsBackEveryCharacterAPathCanHold() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let name = "q\"b\\n\nr\rt\tc\u{01}u\u{1F}d\u{7F}e\u{301}\u{1F600}"
            let written = WriteJournalEntry.replace(
                ReplaceJournalEntry(
                    id: "1", stagingPath: "/d/.\(name).browsey-0a1b2c3d", finalPath: "/d/\(name)",
                    sourcePath: "/s/\(name)", moved: true, staged: true))
            let journal = FileWriteJournal.open(filePath)
            try journal.add(written)

            let text = try #require(Disk.read(filePath))
            #expect(text.contains(#"q\"b\\n\nr\rt\tc\u0001u\u001fd"#))
            let read = FileWriteJournal.open(filePath).entries()
            #expect(read == [written])
            // Swift's == takes a name composed and decomposed as one: the scalars tell them apart.
            guard case .replace(let entry)? = read.first else {
                Issue.record("no entry read back")
                return
            }
            for (back, path) in [
                (entry.stagingPath, "/d/.\(name).browsey-0a1b2c3d"), (entry.finalPath, "/d/\(name)"),
                (entry.sourcePath, "/s/\(name)"),
            ] {
                #expect(Array(back.unicodeScalars) == Array(path.unicodeScalars))
            }
        }
    }
}
