import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing
import os

@testable import BrowseyOperations

struct FileWriteJournalTests {
    /// Calls whose full sync answers `fullSync` and plain sync `plain`, noting which were asked.
    private static func calls(fullSync: Int32, plain: Int32) -> (FlushCalls, Locked<[String]>) {
        let asked = Locked<[String]>([])
        var calls = FlushCalls()
        calls.fullSync = { _ in
            asked.mutate { $0.append("full sync") }
            return fullSync
        }
        calls.fsync = { _ in
            asked.mutate { $0.append("plain sync") }
            return plain
        }
        return (calls, asked)
    }

    // The journal is written out by a full sync, or by the plain one only where the disk has no full sync. A full
    // sync that failed (a drive that failed to write out its cache) isn't made good by the plain one, and a disk with
    // neither hasn't written the journal out.
    @Test func theJournalIsWrittenOutByAFullSyncOrThePlainOneWhereThereIsNone() {
        let (working, workingAsked) = Self.calls(fullSync: 0, plain: EIO)
        #expect(FlushCalls.toDrive(3, calls: working))
        #expect(workingAsked.value == ["full sync"])

        let (failing, failingAsked) = Self.calls(fullSync: EIO, plain: 0)
        #expect(!FlushCalls.toDrive(3, calls: failing))
        #expect(errno == EIO)
        #expect(failingAsked.value == ["full sync"])

        let (none, noneAsked) = Self.calls(fullSync: ENOTSUP, plain: 0)
        #expect(FlushCalls.toDrive(3, calls: none))
        #expect(noneAsked.value == ["full sync", "plain sync"])

        let (neither, _) = Self.calls(fullSync: ENOTSUP, plain: ENOTSUP)
        #expect(!FlushCalls.toDrive(3, calls: neither))
    }

    private func entry(_ directory: TemporaryDirectory, _ id: String, staged: Bool = true) -> WriteJournalEntry {
        .replace(
            ReplaceJournalEntry(
                id: id, stagingPath: DiskPath(directory.path + "/.\(id).txt.browsey-00000000"),
                finalPath: DiskPath(directory.path + "/\(id).txt"),
                sourcePath: DiskPath(directory.path + "/source/\(id).txt"),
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
                throw NativeError.errno(ENOSPC, syscall: "open", path: DiskPath(path + ".tmp"))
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
                    throw NativeError.errno(EIO, syscall: "write", path: DiskPath(path + ".tmp"))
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
                throw NativeError.errno(EIO, syscall: "open", path: DiskPath(path + ".tmp"))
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

    /// The app's journal writes each entry's disk last, on every kind of entry; a Replace that isn't a move by copy
    /// leaves `movingCopy` out.
    @Test func writesTheDiskOfEveryKindOfEntryLast() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let journal = FileWriteJournal.open(filePath, diskId: { _ in "0A1B2C3D-0000-4000-8000-000000000001" })
            try journal.add(
                .replace(
                    ReplaceJournalEntry(
                        id: "0011223344556677", stagingPath: "/d/.f.browsey-0a1b2c3d", finalPath: "/d/f",
                        sourcePath: "/s/f", moved: true, staged: true)))
            try journal.add(
                .partialFile(PartialFileJournalEntry(id: "8899aabbccddeeff", partialPath: "/d/.b", finalPath: "/d/b")))
            try journal.add(
                .batchRename(
                    BatchRenameJournalEntry(
                        id: "0123456789abcdef",
                        items: [
                            .init(
                                temporaryPath: "/d/.browsey-rename-0a1b2c3d4e5f", originalPath: "/d/a", newPath: "/d/c")
                        ])))

            #expect(
                Disk.read(filePath)
                    == #"[{"id":"0011223344556677","stagingPath":"/d/.f.browsey-0a1b2c3d","finalPath":"/d/f","sourcePath":"/s/f","moved":true,"staged":true,"disk":"0A1B2C3D-0000-4000-8000-000000000001"},{"kind":"partial_file","id":"8899aabbccddeeff","partialPath":"/d/.b","finalPath":"/d/b","disk":"0A1B2C3D-0000-4000-8000-000000000001"},{"kind":"batch_rename","id":"0123456789abcdef","items":[{"temporaryPath":"/d/.browsey-rename-0a1b2c3d4e5f","originalPath":"/d/a","newPath":"/d/c"}],"disk":"0A1B2C3D-0000-4000-8000-000000000001"}]"#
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
                #expect(Array(back.string.unicodeScalars) == Array(path.unicodeScalars))
            }
        }
    }

    /// What a newer build may write: an entry of a kind this one doesn't know, with a number and a nested list, and
    /// one of a kind it knows in a shape it can't read.
    private static let newerEntries = [
        #"{"kind":"something_newer","id":"n","hiddenPath":"/d/.n.browsey-0a1b2c3d","bornMs":1733650000123,"parts":[{"at":1.5,"done":false}],"note":null}"#,
        #"{"kind":"partial_file","id":"p2"}"#,
    ]

    // Entries a newer build wrote that this one can't read survive its adds and removes, as they were, after the
    // ones it writes; it never gives them as entries.
    @Test func keepsTheEntriesItCantReadThroughAnAddAndARemove() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let known = JournalJSON.object(entry(directory, "a").jsonObject)
            try Disk.write(filePath, "[" + ([known] + Self.newerEntries).joined(separator: ",") + "]")
            let journal = FileWriteJournal.open(filePath)
            #expect(journal.entries() == [entry(directory, "a")])

            try journal.add(entry(directory, "b"))
            try journal.remove("a")
            try journal.remove("b")

            let text = try #require(Disk.read(filePath))
            let written = try #require(
                try JSONSerialization.jsonObject(with: Data(text.utf8)) as? [NSDictionary])
            let newer = try Self.newerEntries.map {
                try #require(try JSONSerialization.jsonObject(with: Data($0.utf8)) as? NSDictionary)
            }
            #expect(written == newer)
            #expect(FileWriteJournal.open(filePath).entries().isEmpty)

            // Read again by a build that knows them, they are as the newer build wrote them.
            try journal.add(entry(directory, "c"))
            let textAgain = try #require(Disk.read(filePath))
            let again = try #require(try JSONSerialization.jsonObject(with: Data(textAgain.utf8)) as? [NSDictionary])
            #expect(Array(again.dropFirst()) == newer)
            #expect(FileWriteJournal.open(filePath).entries() == [entry(directory, "c")])
        }
    }

    // Recovery, at start and on a retry, never acts on an entry it can't read: the hidden item it names stays where
    // it is, for the build that wrote it.
    @Test func neverRecoversAnEntryItCantRead() throws {
        try withTemporaryDirectory { directory in
            let filePath = directory.path + "/replace-journal.json"
            let hidden = directory.path + "/.n.txt.browsey-0a1b2c3d"
            try Disk.write(hidden, "only copy")
            let newer =
                #"{"kind":"something_newer","id":"n","stagingPath":"\#(hidden)","finalPath":"\#(directory.path)/n.txt","sourcePath":"/s/n.txt","moved":true,"staged":true}"#
            // A Replace whose "moved" this build would read as a flag, written as a number: a shape it can't read.
            let changed =
                #"{"id":"r","stagingPath":"\#(hidden)","finalPath":"\#(directory.path)/r.txt","sourcePath":"/s/r.txt","moved":1,"staged":true}"#
            try Disk.write(filePath, "[\(newer),\(changed)]")
            let journal = FileWriteJournal.open(filePath)
            let log = RecordingLogger()

            let atStart = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, leaveCopiesForLater: true)
            let onRetry = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, entryIds: ["n", "r"], retry: true)

            #expect(journal.entries().isEmpty)
            #expect(atStart == RecoveryReport() && onRetry == RecoveryReport())
            #expect(log.all.isEmpty)
            #expect(Disk.read(hidden) == "only copy")
            #expect(!Disk.exists(directory.path + "/n.txt") && !Disk.exists(directory.path + "/r.txt"))
            #expect(Disk.read(filePath) == "[\(newer),\(changed)]")
        }
    }
}
