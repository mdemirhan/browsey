// A paste of an item with a rule against deleting it ("everyone deny delete", which ~/Documents has and anyone can
// put on a file): its copy has the rule too, which refuses the rename that puts the copy in place
import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

struct PasteRuleAgainstDeletingTests {
    private func runChmod(_ arguments: String...) throws {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/chmod")
        process.arguments = arguments
        try process.run()
        process.waitUntilExit()
        #expect(process.terminationStatus == 0)
    }

    private func hasRule(_ path: String) -> Bool {
        (try? NativeFS.getAcl(DiskPath(path)))?.contains("deny") == true
    }

    /// The hidden names a paste left in `folder`.
    private func hiddenLeft(_ folder: String) -> [String] {
        Disk.list(folder).filter { $0.contains(".browsey-") }
    }

    /// `body` with a folder `src` holding the file "kept.txt" with the rule, and an empty folder `dst`; the rules are
    /// taken off after, so the folder can be removed.
    private func withRuledFile(_ body: (String, String) async throws -> Void) async throws {
        try await withTemporaryDirectory(prefix: "paste-rule") { root in
            let (source, destination) = (root.path + "/src", root.path + "/dst")
            try Disk.write(source + "/kept.txt", "kept")
            try runChmod("+a", "everyone deny delete", source + "/kept.txt")
            try Disk.makeDirectories(destination)
            defer { try? runChmod("-R", "-N", root.path) }
            try await body(source, destination)
        }
    }

    // A file with the rule is copied with it: the rule comes off for the rename to its name and goes back on there.
    @Test func aFileWithTheRuleIsCopiedWithIt() async throws {
        try await withRuledFile { source, destination in
            let fileSystem = NativeWriteFileSystem()
            let operation = try realOperation(
                fileSystem, mode: .copy, sources: [source + "/kept.txt"], into: destination)

            let events = await execute(fileSystem, operation, operationId: "rule-copy")

            #expect(events.last?.result?.items.map(\.status) == [.completed])
            #expect(Disk.read(destination + "/kept.txt") == "kept")
            #expect(hasRule(destination + "/kept.txt"))
            #expect(hasRule(source + "/kept.txt"))
            #expect(hiddenLeft(destination) == [])
        }
    }

    // Copied into its own folder, as Duplicate does: the copy takes the next free name, with the rule.
    @Test func aFileWithTheRuleIsDuplicatedWithIt() async throws {
        try await withRuledFile { source, _ in
            let fileSystem = NativeWriteFileSystem()
            let operation = try realOperation(
                fileSystem, mode: .copy, sources: [source + "/kept.txt"], into: source,
                policy: CopyPastePolicy(file: .keepBoth, directory: .keepBoth, mismatch: .keepBoth))

            let events = await execute(
                fileSystem, operation, operationId: "rule-duplicate",
                policy: CopyPastePolicy(file: .keepBoth, directory: .keepBoth, mismatch: .keepBoth))

            #expect(events.last?.result?.items.map(\.status) == [.completed])
            #expect(Disk.read(source + "/kept copy.txt") == "kept")
            #expect(hasRule(source + "/kept copy.txt"))
            #expect(hiddenLeft(source) == [])
        }
    }

    // A file with the rule replaces one of its name, with the rule; the old one goes to the Trash.
    @Test func aFileWithTheRuleReplacesOneOfItsName() async throws {
        try await withRuledFile { source, destination in
            try Disk.write(destination + "/kept.txt", "old")
            let fileSystem = NativeWriteFileSystem(trash: UndoTestFileSystem.folderTrash(destination + "/../trash"))
            try Disk.makeDirectories(destination + "/../trash")
            let replace = CopyPastePolicy(file: .overwrite, directory: .merge, mismatch: .skip)
            let operation = try realOperation(
                fileSystem, mode: .copy, sources: [source + "/kept.txt"], into: destination, policy: replace)

            let events = await execute(fileSystem, operation, operationId: "rule-replace", policy: replace)

            #expect(events.last?.result?.items.map(\.status) == [.completed])
            #expect(Disk.read(destination + "/kept.txt") == "kept")
            #expect(hasRule(destination + "/kept.txt"))
            #expect(hiddenLeft(destination) == [])
        }
    }

    // A file with the rule moved to another disk is copied there with it. The original's rule is its owner's, and
    // refuses its removal: the original stays, and the item says so.
    @Test func aFileWithTheRuleMovedToAnotherDiskIsCopiedWithIt() async throws {
        try await withRuledFile { source, destination in
            let fileSystem = NativePaste.asOnAnotherDisk(source)
            let operation = try realOperation(
                fileSystem, mode: .cut, sources: [source + "/kept.txt"], into: destination)

            let events = await execute(fileSystem, operation, operationId: "rule-cut")

            #expect(Disk.read(destination + "/kept.txt") == "kept")
            #expect(hasRule(destination + "/kept.txt"))
            #expect(hiddenLeft(destination) == [])
            #expect(Disk.exists(source + "/kept.txt"))
            #expect(events.last?.result?.items.map(\.status) == [.failed])
            #expect(
                events.last?.result?.items.first?.error?.hasPrefix(
                    "It was copied, but the original couldn\u{2019}t be removed.") == true)
        }
    }

    // A Replace a crash cut short once its new file was whole is finished at the next start, the new file having its
    // source's rule: the rule comes off for the rename and goes back on there.
    @Test func aReplaceWhoseNewFileHasTheRuleIsFinishedAtTheNextStart() async throws {
        try await withRuledFile { source, destination in
            let staged = destination + "/.kept.txt.browsey-00001234"
            try Disk.write(staged, "new")
            try runChmod("+a", "everyone deny delete", staged)

            let outcomes = recoverInterruptedReplaces(
                [
                    ReplaceJournalEntry(
                        id: "1", stagingPath: DiskPath(staged), finalPath: DiskPath(destination + "/kept.txt"),
                        sourcePath: DiskPath(source + "/kept.txt"), moved: false, staged: true)
                ], NativeWriteFileSystem())

            #expect(outcomes.map(\.outcome) == [.finished(path: DiskPath(destination + "/kept.txt"))])
            #expect(Disk.read(destination + "/kept.txt") == "new")
            #expect(hasRule(destination + "/kept.txt"))
            #expect(hiddenLeft(destination) == [])
        }
    }

    // A folder with the rule (a copy of ~/Documents) is built under a hidden name and given the rule once in place.
    @Test func aFolderWithTheRuleIsCopiedWithIt() async throws {
        try await withTemporaryDirectory(prefix: "paste-rule") { root in
            let (source, destination) = (root.path + "/src", root.path + "/dst")
            try Disk.write(source + "/Papers/notes.txt", "notes")
            try runChmod("+a", "everyone deny delete", source + "/Papers")
            try Disk.makeDirectories(destination)
            defer { try? runChmod("-R", "-N", root.path) }
            let fileSystem = NativeWriteFileSystem()
            let operation = try realOperation(fileSystem, mode: .copy, sources: [source + "/Papers"], into: destination)

            let events = await execute(fileSystem, operation, operationId: "rule-folder")

            #expect(events.last?.result?.status == .completed)
            #expect(Disk.read(destination + "/Papers/notes.txt") == "notes")
            #expect(hasRule(destination + "/Papers"))
            #expect(hiddenLeft(destination) == [])
        }
    }

    // A file both locked and with the rule is copied with both: the lock comes off first (a locked file's rules can't
    // be changed), then the rule, and both go back on under its name.
    @Test func aLockedFileWithTheRuleIsCopiedWithBoth() async throws {
        try await withRuledFile { source, destination in
            Disk.lock(source + "/kept.txt")
            // Unlocked before the rules are taken off, which a lock refuses.
            defer {
                chflags(source + "/kept.txt", 0)
                chflags(destination + "/kept.txt", 0)
            }
            let fileSystem = NativeWriteFileSystem()
            let operation = try realOperation(
                fileSystem, mode: .copy, sources: [source + "/kept.txt"], into: destination)

            let events = await execute(fileSystem, operation, operationId: "rule-locked-copy")

            #expect(events.last?.result?.items.map(\.status) == [.completed])
            #expect(Disk.read(destination + "/kept.txt") == "kept")
            #expect(hasRule(destination + "/kept.txt"))
            #expect(Disk.flags(destination + "/kept.txt") & UInt32(UF_IMMUTABLE) != 0)
            #expect(hiddenLeft(destination) == [])
        }
    }

    // A move on one disk is a rename of the item itself, whose rule is its owner's: refused, as in Finder, and the
    // file stays where it was with its rule.
    @Test func aFileWithTheRuleIsntMovedOnItsDisk() async throws {
        try await withRuledFile { source, destination in
            let fileSystem = NativeWriteFileSystem()
            let operation = try realOperation(
                fileSystem, mode: .cut, sources: [source + "/kept.txt"], into: destination)

            let events = await execute(fileSystem, operation, operationId: "rule-move")

            #expect(events.last?.result?.items.map(\.status) == [.failed])
            #expect(Disk.read(source + "/kept.txt") == "kept")
            #expect(hasRule(source + "/kept.txt"))
            #expect(Disk.list(destination) == [])
        }
    }

    // A copy refused its name again with the rule off (the folder refuses it too) gets its rule back, and what is
    // said is the rename's refusal.
    @Test func aCopyRefusedAgainGetsItsRuleBack() async throws {
        try await withRuledFile { source, destination in
            let copy = source + "/kept.txt"
            let fileSystem = TestFileSystem()
            fileSystem.renameExclusiveImpl = { from, to in
                throw NativeError.errno(EACCES, syscall: "rename", path: from, dest: to)
            }

            #expect {
                try moveCopyExclusive(fileSystem, DiskPath(copy), DiskPath(destination + "/kept.txt"))
            } throws: { errorCode($0) == .errno(EACCES) }
            #expect(hasRule(copy))
            #expect(!Disk.exists(destination + "/kept.txt"))
        }
    }

    // A rule that can't be taken off (a disk that shows rules but won't change them) leaves the copy as it was, and
    // what is said is the rename's refusal, not the rule's.
    @Test func aRuleThatCantBeTakenOffSaysTheRenamesRefusal() async throws {
        try await withRuledFile { source, destination in
            let copy = source + "/kept.txt"
            let fileSystem = TestFileSystem()
            fileSystem.setAclImpl = { path, _ in
                throw NativeError.errno(ENOTSUP, syscall: "acl_set_link_np", path: path)
            }

            #expect {
                try moveCopyExclusive(fileSystem, DiskPath(copy), DiskPath(destination + "/kept.txt"))
            } throws: { errorCode($0) == .errno(EACCES) }
            #expect(hasRule(copy))
            #expect(!Disk.exists(destination + "/kept.txt"))
        }
    }
}
