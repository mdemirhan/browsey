import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import Testing

@testable import BrowseyOperations

/// What recovery said to the log, in order.
final class RecordingLogger: Sendable {
    struct Line: Equatable {
        var level: String
        var message: String
        var details: [String: String]
    }

    private let lines = Locked<[Line]>([])

    var logger: RecoveryLogger {
        let lines = lines
        return RecoveryLogger(
            info: { message, details in
                lines.mutate { $0.append(Line(level: "info", message: message, details: details)) }
            },
            error: { message, error in
                lines.mutate { $0.append(Line(level: "error", message: message, details: ["error": error])) }
            })
    }

    var all: [Line] { lines.value }
    var infos: [Line] { all.filter { $0.level == "info" } }
    var errors: [Line] { all.filter { $0.level == "error" } }
}

/// What a recovery told the caches to forget.
final class RecordingCaches: Sendable {
    private let listingsCleared = Locked(0)
    private let forgotten = Locked<[[String]]>([])

    var caches: RecoveryCaches {
        let (listingsCleared, forgotten) = (listingsCleared, forgotten)
        return RecoveryCaches(
            clearListings: { listingsCleared.mutate { $0 += 1 } },
            forgetSizes: { paths in forgotten.mutate { $0.append(paths.map(\.string)) } })
    }

    var listingClears: Int { listingsCleared.value }
    var sizesForgotten: [[String]] { forgotten.value }
}

/// A journal that reads as `base` does, but whose writes fail as a full startup disk does.
private struct FailingWritesJournal: RecoverableWriteJournal {
    let base: FileWriteJournal

    func entries() -> [WriteJournalEntry] { base.entries() }
    func add(_ entry: WriteJournalEntry) throws { throw codedError(.errno(ENOSPC), "ENOSPC: no space left on device") }
    func remove(_ id: String) throws { throw codedError(.errno(ENOSPC), "ENOSPC: no space left on device") }
}

/// A timer ticked by hand.
private final class ManualTimer: Sendable {
    private let tickHandler = Locked<(@Sendable () -> Void)?>(nil)
    private let cancelled = Locked(false)
    private let interval = Locked<Int?>(nil)

    var timer: RecoveryTimer {
        { [self] intervalMs, tick in
            interval.mutate { $0 = intervalMs }
            tickHandler.mutate { $0 = tick }
            return { [self] in cancelled.mutate { $0 = true } }
        }
    }

    func tick(_ times: Int = 1) {
        for _ in 0..<times where !cancelled.value {
            tickHandler.value?()
        }
    }

    var isCancelled: Bool { cancelled.value }
    var intervalMs: Int? { interval.value }
}

struct WriteRecoveryTests {
    private func withJournal(_ body: (_ root: String, _ journal: FileWriteJournal) throws -> Void) throws {
        try withTemporaryDirectory { root in
            try body(root.path, FileWriteJournal.open(root.path + "/replace-journal.json"))
        }
    }

    private func createEntry(
        _ root: String, _ id: String, stagingPath: String? = nil, finalPath: String? = nil, sourcePath: String? = nil,
        moved: Bool = false, staged: Bool = true, movingCopy: Bool = false
    ) -> ReplaceJournalEntry {
        ReplaceJournalEntry(
            id: id, stagingPath: DiskPath(stagingPath ?? root + "/.\(id).txt.browsey-00000000"),
            finalPath: DiskPath(finalPath ?? root + "/\(id).txt"),
            sourcePath: DiskPath(sourcePath ?? root + "/source/\(id).txt"),
            moved: moved, staged: staged, movingCopy: movingCopy)
    }

    private func ids(_ journal: some RecoverableWriteJournal) -> [String] {
        journal.entries().map(\.id)
    }

    @Test func removesTheEntriesItRecoveredAndKeepsTheOnesItCouldnt() throws {
        try withJournal { root, journal in
            // A complete copy whose old item already went to the Trash: it is put in place.
            let finished = createEntry(root, "finished")
            try Disk.write(finished.stagingPath, "new contents")
            // Nothing was left behind.
            let nothingLeft = createEntry(root, "nothing-left")
            // The staged item can't be moved into place: its folder doesn't exist.
            let failing = createEntry(root, "failing", finalPath: root + "/no-such-folder/failing.txt")
            try Disk.write(failing.stagingPath, "stuck")
            for entry in [finished, nothingLeft, failing] {
                try journal.add(.replace(entry))
            }
            let log = RecordingLogger()

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger)

            #expect(Disk.read(finished.finalPath) == "new contents")
            #expect(!Disk.exists(finished.stagingPath))
            #expect(journal.entries() == [.replace(failing)])
            #expect(FileWriteJournal.open(root + "/replace-journal.json").entries() == [.replace(failing)])
            #expect(log.errors.count == 1)
            #expect(log.infos.count == 2)
            // The person is told where the item that couldn't be put right is.
            #expect(report.notices.count == 1)
            #expect(
                report.notices.first?.contains(
                    "\u{201C}failing.txt\u{201D} is still under the hidden name \u{201C}.failing.txt.browsey-00000000\u{201D} in \u{201C}\(root)\u{201D}."
                ) == true)
        }
    }

    // Its disk isn't connected now: the item may be the only copy of something, so the entry stays until it can be
    // dealt with, and the person is told where the item waits.
    @Test func keepsAnEntryWhoseHiddenItemCantBeReachedAndSaysWhereItWaits() throws {
        try withJournal { root, journal in
            let unreachable = createEntry(
                root, "unreachable", stagingPath: "/Volumes/BrowseyNotConnected/.moved.browsey-00000001",
                finalPath: "/Volumes/BrowseyNotConnected/report.txt", moved: true)
            let unfinishedCopy = createEntry(
                root, "copy", stagingPath: "/Volumes/BrowseyNotConnected/.copy.browsey-00000002")
            try journal.add(.replace(unreachable))
            try journal.add(.replace(unfinishedCopy))

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            // Only the moved item: an unfinished copy's original is in place.
            #expect(
                report.notices == [
                    "\u{201C}report.txt\u{201D} was being moved onto \u{201C}BrowseyNotConnected\u{201D}, which isn’t connected. Connect \u{201C}BrowseyNotConnected\u{201D}, and Browsey puts \u{201C}report.txt\u{201D} in place. Until then, \u{201C}report.txt\u{201D} is on \u{201C}BrowseyNotConnected\u{201D} under the hidden name \u{201C}.moved.browsey-00000001\u{201D}."
                ])
            #expect(journal.entries() == [.replace(unreachable), .replace(unfinishedCopy)])
        }
    }

    // A network share that doesn't answer mustn't hold up the window.
    @Test func leavesForLaterAnEntryWhoseDiskDoesntAnswerInTime() throws {
        try withJournal { root, journal in
            let hanging = createEntry(root, "hanging", moved: true)
            try journal.add(.replace(hanging))
            let gate = DispatchSemaphore(value: 0)
            defer { gate.signal() }
            let fileSystem = TestFileSystem()
            fileSystem.lstatImpl = { path in
                gate.wait()
                gate.signal()
                return try NativeWriteFileSystem().lstat(DiskPath(path))
            }
            let started = Date()

            let report = recoverWrites(
                journal, fileSystem, logger: RecordingLogger().logger, answerWithinMs: 50)

            #expect(Date().timeIntervalSince(started) < 10)
            #expect(report.notices.count == 1)
            #expect(journal.entries() == [.replace(hanging)])
        }
    }

    // Once the disk is back the item is put in place, and the person told.
    // A moved item whose name and old place are both taken is kept under a name of its own beside where it went, and
    // said so by that name: at start as a notice, at a retry as what is in place.
    @Test func aMovedItemKeptUnderANameOfItsOwnIsNamedSo() throws {
        try withJournal { root, journal in
            let folder = (root as NSString).lastPathComponent
            let kept = createEntry(root, "kept", moved: true)
            try Disk.write(kept.stagingPath, "moved")
            try Disk.write(kept.finalPath, "theirs")
            try Disk.write(kept.sourcePath, "another")
            try journal.add(.replace(kept))

            let atStart = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            #expect(
                atStart.notices == [
                    "\u{201C}kept.txt\u{201D} was being moved into \u{201C}\(folder)\u{201D} when Browsey stopped, and another item had its name there. It is in \u{201C}\(folder)\u{201D} as \u{201C}kept copy.txt\u{201D}."
                ])
            #expect(Disk.read(root + "/kept copy.txt") == "moved")
            #expect(Disk.read(kept.finalPath) == "theirs")

            let again = createEntry(root, "again", moved: true)
            try Disk.write(again.stagingPath, "moved again")
            try Disk.write(again.finalPath, "theirs")
            try Disk.write(again.sourcePath, "another")
            try journal.add(.replace(again))

            let onRetry = recoverWrites(
                journal, NativeWriteFileSystem(), logger: RecordingLogger().logger, entryIds: [again.id], retry: true)

            #expect(
                onRetry.finished == ["\u{201C}again copy.txt\u{201D} is in place now, in \u{201C}\(folder)\u{201D}."])
        }
    }

    @Test func finishesAWaitingEntryOnARetryAndSaysSo() throws {
        try withJournal { root, journal in
            let waiting = createEntry(root, "waiting", moved: true)
            try Disk.write(waiting.stagingPath, "moved contents")
            try journal.add(.replace(waiting))

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: RecordingLogger().logger, entryIds: [waiting.id],
                retry: true)

            let folder = (root as NSString).lastPathComponent
            #expect(report.finished == ["\u{201C}waiting.txt\u{201D} is in place now, in \u{201C}\(folder)\u{201D}."])
            #expect(Disk.read(waiting.finalPath) == "moved contents")
            #expect(journal.entries().isEmpty)
        }
    }

    @Test func forgetsTheFolderListingsReadBeforeARetryPutAnItemInPlace() throws {
        try withJournal { root, journal in
            let waiting = createEntry(root, "waiting", moved: true)
            try Disk.write(waiting.stagingPath, "moved contents")
            try journal.add(.replace(waiting))
            let caches = RecordingCaches()

            _ = recoverWrites(
                journal, NativeWriteFileSystem(), logger: RecordingLogger().logger, caches: caches.caches,
                entryIds: [waiting.id], retry: true,
                runWriteAlone: { _, write in
                    write()
                    return true
                })

            #expect(Disk.read(waiting.finalPath) == "moved contents")
            #expect(caches.listingClears == 1)
            #expect(caches.sizesForgotten == [[waiting.stagingPath.string, waiting.finalPath.string]])
        }
    }

    @Test func keepsTheFolderListingsWhenARetryChangedNothing() throws {
        try withJournal { root, journal in
            let waiting = createEntry(root, "waiting", moved: true)
            try Disk.write(waiting.stagingPath, "moved contents")
            try journal.add(.replace(waiting))
            let caches = RecordingCaches()

            _ = recoverWrites(
                journal, NativeWriteFileSystem(), logger: RecordingLogger().logger, caches: caches.caches,
                entryIds: [waiting.id], retry: true, runWriteAlone: { _, _ in false })

            #expect(caches.listingClears == 0)
            #expect(caches.sizesForgotten.isEmpty)
        }
    }

    // A retry runs while the app is in use: it waits for a moment when nothing else writes, and touches nothing
    // while an operation runs.
    @Test func leavesAWaitingEntryAloneWhileAnotherOperationWritesAndFinishesItAfter() throws {
        try withJournal { root, journal in
            let waiting = createEntry(root, "waiting", moved: true)
            try Disk.write(waiting.stagingPath, "moved contents")
            try journal.add(.replace(waiting))
            let log = RecordingLogger()
            let busyCalls = Locked(0)

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, entryIds: [waiting.id], retry: true,
                runWriteAlone: { _, _ in
                    busyCalls.mutate { $0 += 1 }
                    return false
                })

            #expect(busyCalls.value == 1)
            #expect(report == RecoveryReport())
            #expect(Disk.read(waiting.stagingPath) == "moved contents")
            #expect(journal.entries() == [.replace(waiting)])
            #expect(log.errors.isEmpty)

            let writing = Locked(false)
            let seenWhileWriting = Locked<[Bool]>([])
            let watching = TestFileSystem()
            // Whether the disk answers is checked before the slot is taken.
            watching.lstatImpl = { path in
                let now = writing.value
                seenWhileWriting.mutate { $0.append(now) }
                return try NativeWriteFileSystem().lstat(DiskPath(path))
            }
            let retried = recoverWrites(
                journal, watching, logger: log.logger, entryIds: [waiting.id], answerWithinMs: 1_000, retry: true,
                runWriteAlone: { _, write in
                    writing.mutate { $0 = true }
                    write()
                    writing.mutate { $0 = false }
                    return true
                })

            let folder = (root as NSString).lastPathComponent
            #expect(retried.finished == ["\u{201C}waiting.txt\u{201D} is in place now, in \u{201C}\(folder)\u{201D}."])
            #expect(Disk.read(waiting.finalPath) == "moved contents")
            #expect(journal.entries().isEmpty)
            #expect(seenWhileWriting.value.first == false)
        }
    }

    // At start, an unfinished copy whose original is in place is left where it is, with its entry, and said to no
    // one: removing a large one could hold the start for minutes. What must come first is still done (a moved item
    // put in place). The retry then removes the copy, on its own queue, holding the write slot, and the entry goes.
    @Test func anUnfinishedCopyIsLeftAtStartAndRemovedByTheRetryAlone() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", stagingPath: root + "/.copy.browsey-0000000a", staged: false)
            try Disk.write(copy.stagingPath.string + "/inner/a.txt", "part")
            try Disk.write(copy.stagingPath.string + "/b.txt", "part")
            let moved = createEntry(root, "moved", moved: true)
            try Disk.write(moved.stagingPath, "moved contents")
            try journal.add(.replace(copy))
            try journal.add(.replace(moved))
            let log = RecordingLogger()
            let caches = RecordingCaches()

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, caches: caches.caches,
                answerWithinMs: recoveryAnswerWithinMs, leaveCopiesForLater: true)

            #expect(report.notices.isEmpty)
            #expect(Disk.read(copy.stagingPath.string + "/inner/a.txt") == "part")
            #expect(Disk.read(moved.finalPath) == "moved contents")
            #expect(journal.entries() == [.replace(copy)])
            #expect(caches.sizesForgotten == [[moved.stagingPath.string, moved.finalPath.string]])

            let removedWhile = Locked<(holdingSlot: Bool, onMain: Bool)?>(nil)
            let holding = Locked(false)
            let tried = DispatchSemaphore(value: 0)
            let retry = RecoveryRetry.start(
                leftoverIds: Set(journal.entries().map(\.id)), told: report.notices,
                recover: { entryIds in
                    let fileSystem = TestFileSystem()
                    fileSystem.rmImpl = { path, recursive, force in
                        removedWhile.mutate { $0 = (holding.value, Thread.isMainThread) }
                        try NativeWriteFileSystem().rm(DiskPath(path), recursive: recursive, force: force)
                    }
                    defer { tried.signal() }
                    return recoverWrites(
                        journal, fileSystem, logger: log.logger, caches: caches.caches, entryIds: entryIds,
                        answerWithinMs: recoveryAnswerWithinMs, retry: true,
                        runWriteAlone: { _, write in
                            holding.mutate { $0 = true }
                            write()
                            holding.mutate { $0 = false }
                            return true
                        })
                }, remainingIds: { Set(journal.entries().map(\.id)) }, isBusy: { false },
                onReport: { _ in }, intervalMs: 10)
            defer { retry.stop() }

            #expect(tried.wait(timeout: .now() + 10) == .success)
            #expect(!Disk.exists(copy.stagingPath))
            #expect(!Disk.exists(copy.finalPath))
            #expect(journal.entries().isEmpty)
            #expect(removedWhile.value?.holdingSlot == true)
            #expect(removedWhile.value?.onMain == false)
            #expect(log.errors.isEmpty)
        }
    }

    // A complete copy left at start because its place was taken is removed as was decided then, though the item
    // there was taken away meanwhile: that isn't room for the copy, which is never put in its place, on a retry or at
    // the next start (the app quit before the retry came). The journal says so: the copy is marked as not whole.
    @Test func aCopyLeftAtStartIsRemovedThoughItsPlaceWasEmptiedSince() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: true)
            try Disk.write(copy.stagingPath, "new contents")
            try Disk.write(copy.finalPath, "old contents")
            try journal.add(.replace(copy))
            let log = RecordingLogger()

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger, leaveCopiesForLater: true)
            #expect(report == RecoveryReport())
            #expect(Disk.read(copy.stagingPath) == "new contents")
            var notWhole = copy
            notWhole.staged = false
            #expect(journal.entries() == [.replace(notWhole)])
            try FileManager.default.removeItem(atPath: copy.finalPath.string)

            // The next start, read from the file.
            let reopened = FileWriteJournal.open(root + "/replace-journal.json")
            #expect(reopened.entries() == [.replace(notWhole)])
            let atNextStart = recoverWrites(
                reopened, NativeWriteFileSystem(), logger: log.logger, leaveCopiesForLater: true)
            #expect(atNextStart == RecoveryReport())
            #expect(!Disk.exists(copy.finalPath))
            #expect(Disk.read(copy.stagingPath) == "new contents")

            let retried = recoverWrites(
                reopened, NativeWriteFileSystem(), logger: log.logger, entryIds: [copy.id], retry: true)

            #expect(retried == RecoveryReport())
            #expect(!Disk.exists(copy.stagingPath))
            #expect(!Disk.exists(copy.finalPath))
            #expect(reopened.entries().isEmpty)
            #expect(log.errors.isEmpty)
        }
    }

    // Without it, recovery removes such a copy at once, as before (a test or a caller that isn't the app's start).
    @Test func anUnfinishedCopyIsRemovedAtOnceUnlessLeftForLater() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: false)
            try Disk.write(copy.stagingPath, "part")
            try journal.add(.replace(copy))

            let report = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            #expect(report == RecoveryReport())
            #expect(!Disk.exists(copy.stagingPath))
            #expect(journal.entries().isEmpty)
        }
    }

    @Test func retriesEverySoOftenWhileNothingRunsUntilNothingIsLeft() {
        let left = Locked<Set<String>>(["a"])
        let recovered = Locked(0)
        let finished = Locked<[[String]]>([])
        let busy = Locked(true)
        let timer = ManualTimer()

        RecoveryRetry.start(
            leftoverIds: ["a"],
            recover: { _ in
                recovered.mutate { $0 += 1 }
                left.mutate { $0 = [] }
                return RecoveryReport(finished: ["\u{201C}a.txt\u{201D} is in place now, in \u{201C}/x\u{201D}."])
            }, remainingIds: { left.value }, isBusy: { busy.value },
            onReport: { report in finished.mutate { $0.append(report.finished) } }, intervalMs: 1_000,
            timer: timer.timer)

        #expect(timer.intervalMs == 1_000)
        timer.tick()
        #expect(recovered.value == 0)
        busy.mutate { $0 = false }
        timer.tick()
        #expect(finished.value == [["\u{201C}a.txt\u{201D} is in place now, in \u{201C}/x\u{201D}."]])
        timer.tick(5)
        #expect(recovered.value == 1)
        #expect(timer.isCancelled)
        #expect(recoveryRetryIntervalMs == 60_000)
    }

    // An operation can leave an item under its hidden name while the app runs (its disk went away part way): it is
    // tried again like what was left at start, with a timer only while something waits.
    @Test func takesOnWhatAnOperationLeavesWhileTheAppRuns() {
        let left = Locked<Set<String>>([])
        let tried = Locked<[Set<String>]>([])
        let made = Locked(0)
        let ended = Locked(0)
        let handler = Locked<(@Sendable () -> Void)?>(nil)
        let timer: RecoveryTimer = { _, tick in
            made.mutate { $0 += 1 }
            handler.mutate { $0 = tick }
            return {
                ended.mutate { $0 += 1 }
                handler.mutate { $0 = nil }
            }
        }
        let retry = RecoveryRetry.start(
            leftoverIds: [],
            recover: { ids in
                tried.mutate { $0.append(ids) }
                return RecoveryReport()
            }, remainingIds: { left.value }, isBusy: { false }, onReport: { _ in }, timer: timer)
        // Nothing was left at start: no timer.
        #expect(made.value == 0)
        retry.watch([])
        #expect(made.value == 0)

        left.mutate { $0 = ["b"] }
        retry.watch(["b"])
        retry.watch(["b"])
        #expect(made.value == 1)
        // Its disk is still away.
        handler.value?()
        #expect(tried.value == [["b"]])
        #expect(ended.value == 0)
        // Back: nothing waits, and the timer ends.
        left.mutate { $0 = [] }
        handler.value?()
        #expect(tried.value == [["b"], ["b"]])
        #expect(ended.value == 1)

        // The next one starts a timer again.
        left.mutate { $0 = ["c"] }
        retry.watch(["c"])
        #expect(made.value == 2)
        retry.stop()
        #expect(ended.value == 2)
        retry.watch(["d"])
        #expect(made.value == 2)
    }

    /// What a retry passes on, each time it does.
    private func retryReports(
        leftoverIds: Set<String> = ["a"], told: [String] = [], ticks: Int,
        recover: @escaping @Sendable (Set<String>) -> RecoveryReport,
        remainingIds: @escaping @Sendable () -> Set<String>
    ) -> [RecoveryReport] {
        let reports = Locked<[RecoveryReport]>([])
        let timer = ManualTimer()
        RecoveryRetry.start(
            leftoverIds: leftoverIds, told: told, recover: recover, remainingIds: remainingIds, isBusy: { false },
            onReport: { report in reports.mutate { $0.append(report) } }, timer: timer.timer)
        timer.tick(ticks)
        return reports.value
    }

    @Test func passesOnWhatARetryFoundThatThePersonMustKnow() {
        let reports = retryReports(
            ticks: 1, recover: { _ in RecoveryReport(notices: ["Found in place."]) }, remainingIds: { [] })
        #expect(reports == [RecoveryReport(notices: ["Found in place."])])
    }

    @Test func passesOnBothKindsOfMessageApart() {
        let reports = retryReports(
            ticks: 1, recover: { _ in RecoveryReport(notices: ["Put back."], finished: ["In place now."]) },
            remainingIds: { [] })
        #expect(reports == [RecoveryReport(notices: ["Put back."], finished: ["In place now."])])
    }

    // An entry whose record can't be removed is found again at every try: what it says is told once, and not again
    // when the start already told it.
    @Test func tellsEachMessageOnceThoughTheEntryIsFoundAgainAtEveryTry() {
        let reports = retryReports(
            leftoverIds: ["a", "b"], told: ["Told at start."], ticks: 4,
            recover: { _ in RecoveryReport(notices: ["Told at start.", "Found in place."]) },
            remainingIds: { ["a", "b"] })
        #expect(reports == [RecoveryReport(notices: ["Found in place."])])
    }

    // A folder moved to another disk, found in place with its original at its source; its source couldn't be read at
    // start, so nothing was said then. Once it can, the retry says to keep the original until the copy is checked.
    @Test func aMoveFoundInPlaceOnARetryIsTold() throws {
        try withJournal { root, journal in
            let source = root + "/src"
            try Disk.write(source + "/F/a.txt", "a")
            try Disk.write(root + "/dst/F/a.txt", "a")
            let entry = createEntry(
                root, "move", stagingPath: root + "/dst/.F.browsey-00000000", finalPath: root + "/dst/F",
                sourcePath: source + "/F", staged: true, movingCopy: true)
            try journal.add(.replace(entry))
            let log = RecordingLogger()
            Darwin.chmod(source, 0)
            defer { Darwin.chmod(source, 0o755) }

            let atStart = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger)
            #expect(atStart == RecoveryReport())
            #expect(ids(journal) == ["move"])
            Darwin.chmod(source, 0o755)

            let reports = retryReports(
                leftoverIds: ["move"], ticks: 1,
                recover: { entryIds in
                    recoverWrites(
                        journal, NativeWriteFileSystem(), logger: log.logger, entryIds: entryIds, retry: true)
                }, remainingIds: { Set(journal.entries().map(\.id)) })

            #expect(
                reports.map(\.notices) == [
                    [
                        "\u{201C}F\u{201D} was being moved into \u{201C}dst\u{201D} when Browsey stopped. Keep what is in \u{201C}src\u{201D} until you\u{2019}ve checked \u{201C}F\u{201D} in \u{201C}dst\u{201D}, which may not be complete."
                    ]
                ])
            #expect(journal.entries().isEmpty)
        }
    }

    // A rename of several whose folder couldn't be read at start is put back by a retry, and the person is told.
    @Test func aRenameOfSeveralPutBackOnARetryIsTold() throws {
        try withJournal { root, journal in
            let folder = root + "/trip"
            try Disk.write(folder + "/.browsey-rename-aaaaaaaaaaaa", "a")
            let entry = BatchRenameJournalEntry(
                id: "rename",
                items: [
                    .init(
                        temporaryPath: DiskPath(folder + "/.browsey-rename-aaaaaaaaaaaa"),
                        originalPath: DiskPath(folder + "/a.jpg"),
                        newPath: DiskPath(folder + "/b.jpg"))
                ])
            try journal.add(.batchRename(entry))
            let log = RecordingLogger()
            Darwin.chmod(folder, 0)
            defer { Darwin.chmod(folder, 0o755) }
            #expect(recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger) == RecoveryReport())
            #expect(ids(journal) == ["rename"])
            Darwin.chmod(folder, 0o755)

            let reports = retryReports(
                leftoverIds: ["rename"], ticks: 1,
                recover: { entryIds in
                    recoverWrites(
                        journal, NativeWriteFileSystem(), logger: log.logger, entryIds: entryIds, retry: true)
                }, remainingIds: { Set(journal.entries().map(\.id)) })

            #expect(
                reports.map(\.notices) == [
                    [
                        "A rename of several items was cut short when Browsey stopped. \u{201C}a.jpg\u{201D} is back under its old name."
                    ]
                ])
            #expect(Disk.list(folder) == ["a.jpg"])
        }
    }

    // A folder moved to another disk, its hidden copy already gone: where it went can't be read just now, so whether it
    // is in place isn't known. The entry waits rather than being taken as done.
    @Test func keepsAMovesEntryWhenItsPlaceCantBeRead() throws {
        try withJournal { root, journal in
            let entry = createEntry(
                root, "move", stagingPath: root + "/.F.browsey-00000000", finalPath: root + "/F",
                sourcePath: root + "/src/F", staged: true, movingCopy: true)
            try journal.add(.replace(entry))
            let fileSystem = TestFileSystem()
            fileSystem.lstatImpl = { path in
                if path == entry.finalPath.string { throw codedError(.errno(EIO), "EIO: i/o error") }
                return try NativeWriteFileSystem().lstat(DiskPath(path))
            }

            let report = recoverWrites(journal, fileSystem, logger: RecordingLogger().logger)

            #expect(report == RecoveryReport())
            #expect(ids(journal) == ["move"])
        }
    }

    // A crash during a Replace that filled the disk must not keep the app from starting.
    @Test func neverThrowsWhenTheJournalCantBeWritten() throws {
        try withJournal { root, journal in
            let finished = createEntry(root, "finished")
            try Disk.write(finished.stagingPath, "new contents")
            try journal.add(.replace(finished))
            let log = RecordingLogger()

            let report = recoverWrites(FailingWritesJournal(base: journal), NativeWriteFileSystem(), logger: log.logger)

            #expect(report == RecoveryReport())
            #expect(Disk.read(finished.finalPath) == "new contents")
            #expect(log.errors.map(\.message) == ["[browsey] couldn't update the write journal"])
        }
    }

    /// A `runWriteAlone` that runs every write, noting for each whether it gives way; the one numbered `refuseFrom`
    /// (from 0) and those after are refused.
    private func notingWritesAlone(
        _ gaveWay: Locked<[Bool]>, refuseFrom: Int = .max
    ) -> RunWriteAlone {
        { givingWay, write in
            var count = 0
            gaveWay.mutate {
                $0.append(givingWay != nil)
                count = $0.count
            }
            guard count <= refuseFrom else { return false }
            write()
            return true
        }
    }

    // A complete copy whose place is taken is written down as not whole before a retry removes any of it, as a
    // removal that gives way (stopped by quitting or a write the person asks for) must leave nothing a later try would
    // put in place. When that can't be written (a full disk, which the copy may be what fills), the copy is removed
    // all the same, in a write alone that doesn't give way, so it is never left part done; the log says the journal
    // couldn't be written, and a later try lets go of the entry.
    @Test func aRetryRemovesACopyWithoutGivingWayWhenItCantWriteDownThatItIsntWhole() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: true)
            try Disk.write(copy.stagingPath, "new contents")
            try Disk.write(copy.finalPath, "old contents")
            try journal.add(.replace(copy))
            let log = RecordingLogger()
            let gaveWay = Locked<[Bool]>([])

            let report = recoverWrites(
                FailingWritesJournal(base: journal), NativeWriteFileSystem(), logger: log.logger, retry: true,
                runWriteAlone: notingWritesAlone(gaveWay))

            #expect(report == RecoveryReport())
            // The decision, then the removal; neither gives way.
            #expect(gaveWay.value == [false, false])
            #expect(!Disk.exists(copy.stagingPath))
            #expect(Disk.read(copy.finalPath) == "old contents")
            #expect(journal.entries() == [.replace(copy)])
            #expect(log.errors.map(\.message) == ["[browsey] couldn't update the write journal"])

            let retried = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger, retry: true)

            #expect(retried == RecoveryReport())
            #expect(Disk.read(copy.finalPath) == "old contents")
            #expect(journal.entries().isEmpty)
        }
    }

    // The removal is a write alone of its own, after the one that decided it: refused (one of the person's writes
    // started in between), nothing is removed, and the entry stays, already marked as not whole.
    @Test func aRemovalRefusedTheSlotLeavesTheCopyAndItsMarkedEntry() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: true)
            try Disk.write(copy.stagingPath.string + "/inner/a.txt", "new contents")
            try Disk.write(copy.finalPath, "old contents")
            try journal.add(.replace(copy))
            let log = RecordingLogger()
            let gaveWay = Locked<[Bool]>([])

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, retry: true,
                runWriteAlone: notingWritesAlone(gaveWay, refuseFrom: 1))

            #expect(report == RecoveryReport())
            #expect(gaveWay.value == [false, true])
            #expect(Disk.read(copy.stagingPath.string + "/inner/a.txt") == "new contents")
            var notWhole = copy
            notWhole.staged = false
            #expect(journal.entries() == [.replace(notWhole)])
            #expect(log.errors.isEmpty)
        }
    }

    // Stopped (quitting) while the removal was being decided: nothing is removed or written down, the entry left as
    // it was for a later try.
    @Test func aRetryStoppedWhileItDecidesRemovesNothing() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: true)
            try Disk.write(copy.stagingPath.string + "/inner/a.txt", "new contents")
            try Disk.write(copy.finalPath, "old contents")
            try journal.add(.replace(copy))
            let stop = StopSignal()
            let writes = Locked(0)

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: RecordingLogger().logger, retry: true,
                runWriteAlone: { _, write in
                    writes.mutate { $0 += 1 }
                    write()
                    stop.stop()
                    return true
                }, stop: stop)

            #expect(report == RecoveryReport())
            #expect(writes.value == 1)
            #expect(Disk.read(copy.stagingPath.string + "/inner/a.txt") == "new contents")
            #expect(journal.entries() == [.replace(copy)])
        }
    }

    // A copy gone between the look that decided its removal and the removal (taken away, or its disk gone) isn't
    // taken for one removed: the entry stays, and the next try tells which it was.
    @Test func aCopyGoneBeforeItsRemovalLeavesTheEntryForTheNextTry() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: false)
            try Disk.write(copy.stagingPath.string + "/inner/a.txt", "part")
            try journal.add(.replace(copy))
            let log = RecordingLogger()
            let writes = Locked(0)

            let report = recoverWrites(
                journal, NativeWriteFileSystem(), logger: log.logger, retry: true,
                runWriteAlone: { _, write in
                    writes.mutate { $0 += 1 }
                    if writes.value == 2 { try? FileManager.default.removeItem(atPath: copy.stagingPath.string) }
                    write()
                    return true
                })

            #expect(report == RecoveryReport())
            #expect(journal.entries() == [.replace(copy)])
            let next = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger, retry: true)
            #expect(next == RecoveryReport())
            #expect(journal.entries().isEmpty)
            #expect(log.errors.isEmpty)
        }
    }

    // A removal that fails part way for another reason (a disk error) leaves what it didn't reach, and the entry
    // marked as not whole: what is left is never put in place, though the copy's place is emptied since.
    @Test func aRemovalThatFailsPartWayLeavesItsEntryMarkedAsNotWhole() throws {
        try withJournal { root, journal in
            let copy = createEntry(root, "copy", staged: true)
            try Disk.write(copy.stagingPath.string + "/inner/a.txt", "new contents")
            try Disk.write(copy.finalPath, "old contents")
            try journal.add(.replace(copy))
            let log = RecordingLogger()
            let fileSystem = TestFileSystem()
            fileSystem.rmStoppingImpl = { _, _ in
                try FileManager.default.removeItem(atPath: copy.stagingPath.string + "/inner/a.txt")
                throw codedError(.errno(EIO), "EIO: i/o error")
            }

            let report = recoverWrites(journal, fileSystem, logger: log.logger, retry: true)

            #expect(report == RecoveryReport())
            var notWhole = copy
            notWhole.staged = false
            #expect(journal.entries() == [.replace(notWhole)])
            #expect(log.errors.map(\.message) == ["[browsey] couldn't recover an interrupted replace"])
            try FileManager.default.removeItem(atPath: copy.finalPath.string)

            let retried = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger, retry: true)

            #expect(retried == RecoveryReport())
            #expect(!Disk.exists(copy.stagingPath))
            #expect(!Disk.exists(copy.finalPath))
            #expect(journal.entries().isEmpty)
        }
    }

    // A large file a crash cut short while it was being copied: only part of a copy, its original in place. It is
    // removed; an item of another name stays.
    @Test func removesThePartOfALargeFileLeftByACrashAndNothingElse() throws {
        try withJournal { root, journal in
            let partial = root + "/.movie.mov.browsey-0a1b2c3d"
            try Disk.write(partial, "part of it")
            let notOurs = root + "/notes.txt"
            try Disk.write(notOurs, "someone's notes")
            for (id, partialPath) in [
                ("partial", partial), ("not-ours", notOurs), ("gone", root + "/.gone.mov.browsey-11111111"),
            ] {
                try journal.add(
                    .partialFile(
                        PartialFileJournalEntry(
                            id: id, partialPath: DiskPath(partialPath), finalPath: DiskPath(root + "/" + id))))
            }
            let log = RecordingLogger()

            #expect(recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger) == RecoveryReport())

            #expect(Disk.list(root) == ["notes.txt", "replace-journal.json"])
            #expect(journal.entries().isEmpty)
            // Kept for a later try when its disk can't be read.
            let unreachable = root + "/gone-disk/.big.browsey-22222222"
            try journal.add(
                .partialFile(PartialFileJournalEntry(id: "away", partialPath: DiskPath(unreachable), finalPath: "x")))
            _ = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger)
            #expect(ids(journal) == ["away"])
            #expect(
                log.infos.contains {
                    $0.message == "[browsey] an interrupted copy wasn't removed"
                        && $0.details["partialPath"] == unreachable
                })
        }
    }

    // A copy of a locked file is locked as it is finished, before it takes its name.
    @Test func removesALockedPartOfALargeFile() throws {
        try withJournal { root, journal in
            let partial = root + "/.movie.mov.browsey-0a1b2c3d"
            try Disk.write(partial, "all of it")
            Disk.lock(partial)
            try journal.add(
                .partialFile(PartialFileJournalEntry(id: "p", partialPath: DiskPath(partial), finalPath: "x")))

            _ = recoverWrites(journal, NativeWriteFileSystem(), logger: RecordingLogger().logger)

            #expect(!Disk.exists(partial))
            #expect(journal.entries().isEmpty)
        }
    }

    // Keys this build doesn't know are passed over: the entry is read by the ones it does.
    @Test func readsAnEntryWithKeysItDoesntKnow() throws {
        try withTemporaryDirectory { directory in
            let root = directory.path
            let filePath = root + "/replace-journal.json"
            var folder = JournalJSON.object(WriteJournalEntry.replace(createEntry(root, "folder")).jsonObject)
            folder.removeLast()
            folder += ",\"stagingId\":{\"dev\":1,\"ino\":2},\"stagingBornMs\":3}"
            try Disk.write(
                filePath,
                "[\(folder),{\"kind\":\"partial_file\",\"id\":\"p\",\"partialPath\":\"/a/.b.browsey-00000000\",\"finalPath\":\"/a/b\",\"folderBornMs\":3}]"
            )

            let journal = FileWriteJournal.open(filePath)

            #expect(ids(journal) == ["folder", "p"])
            #expect(journal.entries().first == .replace(createEntry(root, "folder")))
        }
    }

    @Test func readsEntriesBackAndLeavesOutWhatItCantRead() throws {
        try withTemporaryDirectory { directory in
            let root = directory.path
            let filePath = root + "/replace-journal.json"
            let old = JournalJSON.object(WriteJournalEntry.replace(createEntry(root, "old")).jsonObject)
            try Disk.write(
                filePath,
                "[\(old),{\"kind\":\"partial_file\",\"id\":\"p\",\"partialPath\":\"/a/.b.browsey-00000000\",\"finalPath\":\"/a/b\"},{\"kind\":\"partial_file\",\"id\":\"broken\"},{\"kind\":\"something_newer\",\"id\":\"n\",\"finalPath\":\"/x\"}]"
            )

            #expect(ids(FileWriteJournal.open(filePath)) == ["old", "p"])
        }
    }

    @Test func doesNothingWhenThereIsNothingToRecover() throws {
        try withJournal { root, journal in
            let log = RecordingLogger()

            _ = recoverWrites(journal, NativeWriteFileSystem(), logger: log.logger)

            #expect(log.infos.isEmpty)
            #expect(!Disk.exists(root + "/replace-journal.json"))
        }
    }
}
