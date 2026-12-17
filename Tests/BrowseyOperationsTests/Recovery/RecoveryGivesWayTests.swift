// A copy a crash left, removed by the recovery retry, gives way: quitting stops it without waiting for it, one of the
// person's writes stops it and goes ahead with no "busy" refusal, and a later retry finishes it. The removal is held as
// it goes into the second of the copy's five folders, so it is stopped there, part way, every time.
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyOperations

@MainActor
@Suite struct RecoveryGivesWayTests {
    /// A complete copy whose place was taken when Browsey stopped (a Replace of the folder "Photos"), five folders of
    /// two files each, with its entry in `journal`.
    private static func leftCopy(
        _ root: String, _ journal: FileWriteJournal, name: String = "Photos", id: String = "copy"
    ) throws -> ReplaceJournalEntry {
        let entry = ReplaceJournalEntry(
            id: id, stagingPath: DiskPath(root + "/.\(name).browsey-0000000a"), finalPath: DiskPath(root + "/\(name)"),
            sourcePath: DiskPath(root + "/source/\(name)"), moved: false, staged: true, movingCopy: false)
        for index in 1...5 {
            try Disk.write(entry.stagingPath.string + "/sub-\(index)/a.txt", "a")
            try Disk.write(entry.stagingPath.string + "/sub-\(index)/b.txt", "b")
        }
        try Disk.write(entry.finalPath.string + "/old.txt", "old")
        try journal.add(.replace(entry))
        return entry
    }

    /// The disk, its removals held by `held` as they go into a folder's second folder.
    private static func heldRemoval(_ held: HeldCall) -> TestFileSystem {
        let fileSystem = TestFileSystem()
        fileSystem.rmStoppingImpl = { path, stop in
            var goneInto = 0
            var calls = RemovalCalls()
            let openFolder = calls.openFolder
            calls.openFolder = { parent, name in
                if name.hasPrefix("sub-") {
                    goneInto += 1
                    if goneInto == 2 { held.hold() }
                }
                return openFolder(parent, name)
            }
            try NativeRemoval.rm(path, recursive: true, force: true, stop: stop, calls: calls)
        }
        return fileSystem
    }

    /// What a removal stopped as it went into the second folder left: four folders, each whole.
    private static func expectStoppedPartWay(_ copy: ReplaceJournalEntry, _ journal: FileWriteJournal) {
        let left = Disk.list(copy.stagingPath)
        #expect(left.count == 4)
        for folder in left {
            #expect(Disk.list(copy.stagingPath.string + "/" + folder) == ["a.txt", "b.txt"])
        }
        // Written down as not whole before any of it went, so what is left is never put in place.
        var notWhole = copy
        notWhole.staged = false
        #expect(journal.entries() == [.replace(notWhole)])
        #expect(Disk.list(copy.finalPath) == ["old.txt"])
    }

    // Quitting as the app does (`AppWriteOperations.stopBackgroundWork`: the retries, then the coordinator) returns
    // without waiting for the removal, though the item it is on hasn't ended. The entry stays, marked as not whole;
    // the next start leaves the copy, and the retry after it removes the rest, though the copy's place was emptied
    // meanwhile.
    @Test(.timeLimit(.minutes(1))) func quittingDuringTheRemovalDoesntWaitAndLeavesTheEntry() async throws {
        try await withTemporaryDirectory { root in
            let journal = FileWriteJournal.open(root.path + "/replace-journal.json")
            let copy = try Self.leftCopy(root.path, journal)
            let coordinator = WriteCoordinator(
                writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
            let held = HeldCall()
            defer { held.release() }
            let fileSystem = Self.heldRemoval(held)
            let log = RecordingLogger()
            let stop = StopSignal()
            let tried = Locked(false)
            let runWriteAlone = coordinator.runWriteAloneForRecovery
            let retry = RecoveryRetry.start(
                leftoverIds: [copy.id],
                recover: { entryIds in
                    defer { tried.mutate { $0 = true } }
                    return recoverWrites(
                        journal, fileSystem, logger: log.logger, entryIds: entryIds, retry: true,
                        runWriteAlone: runWriteAlone, stop: stop)
                }, remainingIds: { Set(journal.entries().map(\.id)) }, isBusy: { coordinator.isBusy },
                onReport: { _ in }, intervalMs: 10, stop: stop)
            await held.begun()

            let started = ContinuousClock.now
            retry.stop()
            await coordinator.shutDown()

            // Its usual 15 s would have been taken whole.
            #expect(ContinuousClock.now - started < .seconds(10))
            #expect(stop.isStopped)
            held.release()
            _ = try await Coordinators.waitFor { tried.value ? true : nil }
            Self.expectStoppedPartWay(copy, journal)
            #expect(log.errors.isEmpty)

            let reopened = FileWriteJournal.open(root.path + "/replace-journal.json")
            let atNextStart = recoverWrites(
                reopened, NativeWriteFileSystem(), logger: log.logger, leaveCopiesForLater: true)
            #expect(atNextStart == RecoveryReport())
            #expect(Disk.list(copy.stagingPath).count == 4)
            try FileManager.default.removeItem(atPath: copy.finalPath.string)

            let retried = recoverWrites(reopened, NativeWriteFileSystem(), logger: log.logger, retry: true)

            #expect(retried == RecoveryReport())
            #expect(!Disk.exists(copy.stagingPath))
            #expect(!Disk.exists(copy.finalPath))
            #expect(reopened.entries().isEmpty)
            #expect(log.errors.isEmpty)
        }
    }

    // One of the person's writes asked for during the removal stops it and runs at once, with no "busy" refusal. A
    // retry while it runs leaves the copy; one after it removes the rest and lets go of the entry.
    @Test func thePersonsWriteStopsTheRemovalAndALaterRetryFinishesIt() async throws {
        try await withTemporaryDirectory { root in
            let journal = FileWriteJournal.open(root.path + "/replace-journal.json")
            let copy = try Self.leftCopy(root.path, journal)
            let coordinator = WriteCoordinator(
                writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
            let held = HeldCall()
            defer { held.release() }
            let fileSystem = Self.heldRemoval(held)
            let log = RecordingLogger()
            let runWriteAlone = coordinator.runWriteAloneForRecovery
            let report = Locked<RecoveryReport?>(nil)
            Thread.detachNewThread {
                let tried = recoverWrites(
                    journal, fileSystem, logger: log.logger, retry: true, runWriteAlone: runWriteAlone,
                    stop: StopSignal())
                report.mutate { $0 = tried }
            }
            await held.begun()
            let window = TestWindow()
            let gate = TestGate()

            let handle = try Coordinators.heldLocalOperation(coordinator, window, gate: gate)

            #expect(coordinator.activeOperation?.operationId == handle.operationId)
            held.release()
            #expect(try await Coordinators.waitFor { report.value } == RecoveryReport())
            Self.expectStoppedPartWay(copy, journal)

            let whileItRuns = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, retry: true, runWriteAlone: runWriteAlone)
            #expect(whileItRuns == RecoveryReport())
            Self.expectStoppedPartWay(copy, journal)

            gate.open()
            #expect(try await Coordinators.end(of: handle.operationId, in: window).status == .completed)
            let later = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, retry: true, runWriteAlone: runWriteAlone)

            #expect(later == RecoveryReport())
            #expect(!Disk.exists(copy.stagingPath))
            #expect(Disk.list(copy.finalPath) == ["old.txt"])
            #expect(journal.entries().isEmpty)
            #expect(log.errors.isEmpty)
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // With two copies left, one of the person's writes that stops the first removal ends the try: the second copy
    // isn't looked at or written down as not whole in that try, so no step of it asks for the disk the write holds
    // (a paste reviewed meanwhile would be refused as busy). A later try removes both.
    @Test func aRemovalThatGivesWayEndsTheTry() async throws {
        try await withTemporaryDirectory { root in
            let journal = FileWriteJournal.open(root.path + "/replace-journal.json")
            let first = try Self.leftCopy(root.path, journal)
            let second = try Self.leftCopy(root.path, journal, name: "Scans", id: "second")
            let coordinator = WriteCoordinator(
                writeService: StubWriteService(), fileSystem: TestLocalFileSystem.stub())
            let held = HeldCall()
            defer { held.release() }
            let fileSystem = Self.heldRemoval(held)
            let log = RecordingLogger()
            let asked = Locked(0)
            let runWriteAlone: RunWriteAlone = { [run = coordinator.runWriteAloneForRecovery] givingWay, write in
                asked.mutate { $0 += 1 }
                return run(givingWay, write)
            }
            let report = Locked<RecoveryReport?>(nil)
            // The retries' one signal, as the app's: the try that gave way ends, not the retries.
            let retries = StopSignal()
            Thread.detachNewThread {
                let tried = recoverWrites(
                    journal, fileSystem, logger: log.logger, retry: true, runWriteAlone: runWriteAlone,
                    stop: retries)
                report.mutate { $0 = tried }
            }
            await held.begun()
            let window = TestWindow()
            let gate = TestGate()

            let handle = try Coordinators.heldLocalOperation(coordinator, window, gate: gate)
            held.release()

            #expect(try await Coordinators.waitFor { report.value } == RecoveryReport())
            // The first copy decided and its removal: nothing of the second.
            #expect(asked.value == 2)
            var notWhole = first
            notWhole.staged = false
            #expect(journal.entries() == [.replace(notWhole), .replace(second)])
            #expect(Disk.list(second.stagingPath).count == 5)
            #expect(!retries.isStopped)

            gate.open()
            #expect(try await Coordinators.end(of: handle.operationId, in: window).status == .completed)
            let later = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, retry: true,
                runWriteAlone: coordinator.runWriteAloneForRecovery, stop: retries)

            #expect(later == RecoveryReport())
            #expect(!Disk.exists(first.stagingPath))
            #expect(!Disk.exists(second.stagingPath))
            #expect(journal.entries().isEmpty)
            #expect(log.errors.isEmpty)
            await coordinator.shutDown(maxWaitMs: 0)
        }
    }
}
