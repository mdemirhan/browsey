import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyOperations

/// Looking anything up under `folder` doesn't come back until `release` (a network disk that hangs); the test lets
/// go of it once it is done, so no thread is left waiting.
final class Hang: Sendable {
    private let gate = DispatchSemaphore(value: 0)

    func under(_ fileSystem: MockWriteServiceFileSystem, _ folder: String) {
        fileSystem.lstatImpl = { [gate] path in
            if path == DiskPath(folder) || path.string.hasPrefix(folder + "/") {
                gate.wait()
                gate.signal()
            }
            return try fileSystem.lstatDirectly(path)
        }
    }

    func release() {
        gate.signal()
    }
}

/// How long a test lets a disk take to answer, when it must: on a Mac kept busy by the other tests.
private let answerWithinMs = 1_000
/// How long a test waits for a disk that hangs, which is waited out in full.
private let hangWithinMs = 50

struct ReplaceRecoveryAtStartTests {
    @Test func leavesAnEntryForLaterUntouchedWhenItsOriginalsDiskDoesntAnswer() {
        let fileSystem = MockWriteServiceFileSystem([
            ("/away/a.txt", .file(size: 1)), ("/target/.a.txt.browsey-0000abcd", .file(size: 1)),
            ("/target/a.txt", .file(size: 2)),
        ])
        let hang = Hang()
        defer { hang.release() }
        hang.under(fileSystem, "/away")
        let entry = ReplaceJournalEntry(
            id: "1", stagingPath: "/target/.a.txt.browsey-0000abcd", finalPath: "/target/a.txt",
            sourcePath: "/away/a.txt", moved: true, staged: true)
        let started = Date()

        let outcomes = recoverInterruptedReplaces(
            [entry], fileSystem, RecoveryOptions(answerWithinMs: hangWithinMs))

        #expect(Date().timeIntervalSince(started) < 10)
        #expect(outcomes == [ReplaceRecovery(entry: entry, outcome: .unreachable(error: "The disk didn’t answer."))])
        #expect(fileSystem.exists("/target/.a.txt.browsey-0000abcd"))
        #expect(fileSystem.readNode("/target/a.txt")?.size == 2)
    }

    // Tried again every minute while its disk still hangs: the lookup left hanging at the first try is the only one,
    // and the folder doesn't answer at once at the next. Once it comes back, the next try looks again, and finishes.
    @Test func leavesOneLookupHangingOnAFolderWhoseDiskStoppedAnswering() async {
        let fileSystem = MockWriteServiceFileSystem([
            ("/away/a.txt", .file(size: 1)), ("/target/.a.txt.browsey-0000abcd", .file(size: 1)),
            ("/target/a.txt", .file(size: 2)),
        ])
        let gate = DispatchSemaphore(value: 0)
        let hangs = OSAllocatedUnfairLock(initialState: true)
        let looked = OSAllocatedUnfairLock(initialState: 0)
        fileSystem.lstatImpl = { path in
            // Only the lookups that ask whether the disk answers: the recovery itself looks at the folder too.
            if path == "/away", Thread.current.name == "Browsey disk lookup" {
                looked.withLock { $0 += 1 }
                if hangs.withLock({ $0 }) { gate.wait() }
            }
            return try fileSystem.lstatDirectly(path)
        }
        defer {
            hangs.withLock { $0 = false }
            gate.signal()
        }
        let entry = ReplaceJournalEntry(
            id: "1", stagingPath: "/target/.a.txt.browsey-0000abcd", finalPath: "/target/a.txt",
            sourcePath: "/away/a.txt", moved: true, staged: true)
        let lookups = DiskLookups()
        let unreachable = [ReplaceRecovery(entry: entry, outcome: .unreachable(error: "The disk didn’t answer."))]

        for _ in 0..<3 {
            let outcomes = recoverInterruptedReplaces(
                [entry], fileSystem, RecoveryOptions(answerWithinMs: hangWithinMs, lookups: lookups))
            #expect(outcomes == unreachable)
        }
        #expect(looked.withLock { $0 } == 1)
        #expect(lookups.stillOut == 1)

        // The disk answers again: the lookup comes back.
        hangs.withLock { $0 = false }
        gate.signal()
        await pollUntil { lookups.stillOut == 0 }
        let outcomes = recoverInterruptedReplaces(
            [entry], fileSystem, RecoveryOptions(answerWithinMs: answerWithinMs, lookups: lookups))
        #expect(looked.withLock { $0 } == 2)
        #expect(outcomes.count == 1)
        #expect(outcomes != unreachable)
    }

    // A copy never goes back to its original's place: a share there that hangs doesn't hold up the copy, already
    // whole, from being put in place.
    @Test func putsACopyInPlaceWhenOnlyItsOriginalsDiskDoesntAnswer() {
        let fileSystem = MockWriteServiceFileSystem([
            ("/away/a.txt", .file(size: 1)), ("/target/.a.txt.browsey-0000abcd", .file(size: 1)),
        ])
        let hang = Hang()
        defer { hang.release() }
        hang.under(fileSystem, "/away")
        let entry = ReplaceJournalEntry(
            id: "1", stagingPath: "/target/.a.txt.browsey-0000abcd", finalPath: "/target/a.txt",
            sourcePath: "/away/a.txt", moved: false, staged: true)

        let outcomes = recoverInterruptedReplaces(
            [entry], fileSystem, RecoveryOptions(answerWithinMs: answerWithinMs))

        #expect(outcomes == [ReplaceRecovery(entry: entry, outcome: .finished(path: "/target/a.txt"))])
        #expect(fileSystem.readNode("/target/a.txt")?.size == 1)
    }

    // Only an item under a hidden name this app makes is ever moved or removed: a record that names anything else
    // (a journal written wrong) leaves it alone.
    @Test func leavesAloneAnItemThatIsntUnderAHiddenNameOfThisApps() {
        let fileSystem = MockWriteServiceFileSystem([("/target/notes.txt", .file(size: 3))])
        let entry = ReplaceJournalEntry(
            id: "1", stagingPath: "/target/notes.txt", finalPath: "/target/a.txt", sourcePath: "/source/a.txt",
            moved: false, staged: false)

        #expect(
            recoverInterruptedReplaces([entry], fileSystem) == [ReplaceRecovery(entry: entry, outcome: .nothingLeft)])
        #expect(fileSystem.readNode("/target/notes.txt")?.size == 3)
    }
}

struct PartialFileRemovalTests {
    private static let part = "/target/.movie.mov.browsey-0000abcd"
    private static let entry = PartialFileJournalEntry(
        id: "p", partialPath: DiskPath(part), finalPath: "/target/movie.mov")

    @Test func leavesAPartForLaterWhenItsDiskDoesntAnswerOrAnotherWriteRuns() {
        let fileSystem = MockWriteServiceFileSystem([(Self.part, .file(size: 9))])

        #expect(
            recoverPartialFiles([Self.entry], fileSystem, RecoveryOptions(runWriteAlone: { _, _ in false }))
                == [PartialFileRecovery(entry: Self.entry, outcome: .deferred)])
        let hang = Hang()
        defer { hang.release() }
        hang.under(fileSystem, "/target")
        #expect(
            recoverPartialFiles([Self.entry], fileSystem, RecoveryOptions(answerWithinMs: hangWithinMs))
                == [PartialFileRecovery(entry: Self.entry, outcome: .unreachable(error: "The disk didn’t answer."))])
        hang.release()
        fileSystem.lstatImpl = nil
        #expect(fileSystem.exists(Self.part))
    }

    @Test func saysWhyAPartCouldntBeRemoved() {
        let fileSystem = MockWriteServiceFileSystem([(Self.part, .file(size: 9))])
        fileSystem.rmImpl = { _, _, _ in throw codedError(.errno(EIO), "EIO: i/o error") }

        let outcomes = recoverPartialFiles(
            [Self.entry], fileSystem,
            RecoveryOptions(runWriteAlone: { _, write in
                write()
                return true
            }))

        #expect(outcomes.count == 1)
        if case .failed(let error)? = outcomes.first?.outcome {
            #expect(!error.isEmpty)
        } else {
            Issue.record("Not failed: \(String(describing: outcomes.first?.outcome))")
        }
        #expect(fileSystem.exists(Self.part))
    }

    @Test func removesAPartByItsHiddenName() {
        let fileSystem = MockWriteServiceFileSystem([(Self.part, .file(size: 9))])

        #expect(recoverPartialFiles([Self.entry], fileSystem).map(\.outcome) == [.removedCopy])
        #expect(!fileSystem.exists(Self.part))
    }
}
