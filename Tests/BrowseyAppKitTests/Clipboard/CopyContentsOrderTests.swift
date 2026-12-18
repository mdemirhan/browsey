// Copy Contents on the clipboard Browsey's list of files is written on, as in the live app: the copy asked for last
// lands whatever Browsey writes of its list meanwhile (a large Copy still being written, Put Back, Copy Again, an Add
// asked before it, a tidy-up), and never over what was copied since, in another app or in Browsey
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

// The writer and the reads are held behind gates: a mistake there must end the run, not hold the test lock. Three
// minutes, as a time limit that only stops a hang is (docs/process/debugging.md).
@MainActor
@Suite(.timeLimit(.minutes(3)))
struct CopyContentsOrderTests {
    /// A gate the writer's queue waits at until the test opens it, and that stays open after: each waiter let through
    /// lets the next. Each wait gives up after two minutes, so a test that never opens it fails rather than hangs.
    private final class Gate: Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        func wait() {
            if semaphore.wait(timeout: .now() + 120) == .success { semaphore.signal() }
        }
        func open() { semaphore.signal() }
    }
    /// A clipboard of the test's own, the list's writer on it, and Copy Contents onto it.
    @MainActor
    private final class Rig {
        let board = NSPasteboard(name: NSPasteboard.Name("browsey-test-\(UUID().uuidString)"))
        let system: SystemFileClipboard
        let clipboard = SharedClipboard()
        // Kept until the test is over, as `CopyContentsActionTests.toastCenter` says why.
        let toasts = CopyContentsActionTests.toastCenter()
        /// The questions Copy Contents asked.
        var questions = 0
        let folder = NSTemporaryDirectory() + "browsey-copy-order-\(UUID().uuidString)"

        init() {
            system = SystemFileClipboard(pasteboard: board, canRead: { true })
            clipboard.system = system
            try? FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        }

        isolated deinit {
            board.releaseGlobally()
            try? FileManager.default.removeItem(atPath: folder)
        }

        /// A tab's Copy Contents, which reads `text` from any file; held, the read waits for its release.
        func copier(reading text: String) -> CopyContentsAction {
            let action = CopyContentsAction(
                pasteboard: { [board] in board }, window: { nil }, toasts: { [toasts] in toasts })
            action.notices = NoticeSpy()
            action.slowDelay = .seconds(60)
            action.listClipboard = { [system] in system }
            action.read = { _, _ in .success(.text(text, rtf: nil)) }
            return action
        }

        /// A copy of `text` asked for, its read under way until `finish` is called.
        func copyWhileReading(_ text: String = "contents") async -> (copy: Task<Bool, Never>, finish: () -> Void) {
            let action = copier(reading: text)
            let started = AsyncStream<Void>.makeStream()
            let gate = AsyncStream<Void>.makeStream()
            action.read = { _, _ in
                started.continuation.yield()
                for await _ in gate.stream { break }
                return .success(.text(text, rtf: nil))
            }
            let copy = Task { await action.copy("/Volumes/Slow/\(text).txt") }
            for await _ in started.stream { break }
            return (copy, { gate.continuation.yield() })
        }

        /// The writes asked for from now on wait on the writer's queue until the answer is called.
        func holdWrites() -> () -> Void {
            let gate = Gate()
            system.beforeWrite = { gate.wait() }
            return { [system] in
                system.beforeWrite = nil
                gate.open()
            }
        }

        /// The landings of copies of contents asked for from now on wait on the writer's queue, as they are being
        /// written, until `release` is called; `reached` says when one has come to it.
        func holdLandings() -> (reached: AsyncStream<Void>, release: () -> Void) {
            let gate = Gate()
            let reached = AsyncStream<Void>.makeStream()
            system.beforeLanding = {
                reached.continuation.yield()
                gate.wait()
            }
            return (
                reached.stream,
                { [system] in
                    system.beforeLanding = nil
                    gate.open()
                }
            )
        }

        /// Returns once a copy of contents waits its turn behind the writes held.
        func contentsWait() async {
            #expect(await waitUntil { system.hasContentsWaiting })
        }

        /// A list of files to be copied, which need not be there: writing them reads nothing.
        func list(_ names: [String]) -> CopyPasteClipboard {
            ClipboardRules.set(.copy, names.map { "\(folder)/\($0)" }, capturedAt: "t")
        }

        /// A list gathered with Add, which a Copy keeps to be put back.
        func gathered(_ names: [String]) -> CopyPasteClipboard {
            let paths = names.map { "\(folder)/\($0)" }
            let first = ClipboardRules.set(.copy, [DiskPath(paths[0])], capturedAt: "t1")
            return ClipboardRules.applyAdd(
                ClipboardRules.planAdd(first, .cut, paths.dropFirst().map(DiskPath.init)), to: first, stamp: "t2"
            )
            .clipboard
        }

        var text: String? { board.string(forType: .string) }
        var addresses: [String] { board.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } ?? [] }

        /// Another app copies text.
        func anotherAppCopies(_ text: String) {
            board.clearContents()
            board.setString(text, forType: .string)
        }
    }

    // A large Copy is still being written when Copy Contents is asked for, and is written while the file is read: the
    // copy asked for last lands over it.
    @Test func aCopyOfFilesWrittenWhileTheFileIsReadDoesNotStopIt() async {
        let rig = Rig()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt", "b.txt"]), from: nil)
        let (copy, finish) = await rig.copyWhileReading()
        release()
        await rig.system.settled()
        #expect(rig.addresses.count == 2)
        finish()
        #expect(await copy.value)
        #expect(rig.text == "contents")
        #expect(rig.addresses.isEmpty)
        #expect(rig.toasts.entries.map(\.title) == ["Copied text"])
    }

    // Read before the Copy is written, it lands after it, in turn, never under it; the list then pastes in Browsey
    // only.
    @Test func aCopyReadBeforeTheFilesAreWrittenLandsAfterThem() async {
        let rig = Rig()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        let copy = Task { await rig.copier(reading: "quick").copy("/a/quick.txt") }
        await rig.contentsWait()
        #expect(rig.text == nil)
        release()
        #expect(await copy.value)
        await rig.system.settled()
        #expect(rig.text == "quick")
        #expect(rig.addresses.isEmpty)
        #expect(rig.clipboard.isOnlyHere)
    }

    // A copy of contents waiting its turn behind a large Copy lands nothing once a later one is asked for, which
    // lands in its place, or once something is put on the clipboard in Browsey, which is written: either was asked for
    // last.
    @Test func aCopyWaitingItsTurnGivesWayToOneAskedForLater() async {
        let rig = Rig()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        let earlier = Task { await rig.copier(reading: "earlier").copy("/a/earlier.txt") }
        await rig.contentsWait()
        let (later, finish) = await rig.copyWhileReading("later")
        release()
        #expect(!(await earlier.value))
        await rig.system.settled()
        #expect(rig.addresses.count == 1)
        finish()
        #expect(await later.value)
        #expect(rig.text == "later")
        #expect(rig.toasts.entries.map(\.title) == ["Copied text"])
    }

    @Test func aCopyWaitingItsTurnGivesWayToACopyInBrowsey() async {
        let rig = Rig()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        let copy = Task { await rig.copier(reading: "quick").copy("/a/quick.txt") }
        await rig.contentsWait()
        rig.clipboard.replace(with: rig.list(["b.txt", "c.txt"]), from: nil)
        release()
        #expect(!(await copy.value))
        await rig.system.settled()
        #expect(rig.addresses.count == 2)
        #expect(rig.toasts.entries.isEmpty)
    }

    // A file that usually holds a secret is asked about only once nothing was copied since: a Copy in Browsey made while
    // the look waits behind a large Copy wins, and nothing is asked.
    @Test func noSecretIsAskedAboutAfterACopyInBrowseyMadeWhileItWaits() async {
        let rig = Rig()
        let action = rig.copier(reading: "TOKEN=1")
        action.confirm = { [rig] _, _ in
            rig.questions += 1
            return true
        }
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        let copy = Task { await action.copy("/a/.env") }
        await rig.contentsWait()
        rig.clipboard.replace(with: rig.list(["b.txt", "c.txt"]), from: nil)
        release()
        #expect(!(await copy.value))
        #expect(rig.questions == 0)
        await rig.system.settled()
        #expect(rig.addresses.count == 2)
    }

    // What else puts files on the clipboard, asked for before Copy Contents and written while the file is read, doesn't
    // stop it either.
    @Test(arguments: ["Put Back", "Copy Again", "Add"])
    func aWriteAskedForBeforeDoesNotStopIt(_ write: String) async {
        let rig = Rig()
        rig.clipboard.set(rig.gathered(["a.txt", "b.txt"]), from: nil, systemWrite: .always)
        rig.clipboard.replace(with: rig.list(["c.txt"]), from: nil)
        await rig.system.settled()
        let release = rig.holdWrites()
        switch write {
        case "Put Back": #expect(rig.clipboard.putBack(from: nil))
        case "Copy Again": rig.clipboard.copyAgainForOtherApps()
        default: rig.clipboard.set(rig.list(["c.txt", "d.txt"]), from: nil, systemWrite: .always)
        }
        let (copy, finish) = await rig.copyWhileReading()
        release()
        await rig.system.settled()
        #expect(!rig.addresses.isEmpty)
        finish()
        #expect(await copy.value)
        #expect(rig.text == "contents")
    }

    // A tidy-up of the list while the file is read (a cut moved, an item taken off) is no copy: Copy Contents lands.
    @Test func aTidyUpWhileTheFileIsReadDoesNotStopIt() async {
        let rig = Rig()
        rig.clipboard.replace(with: rig.list(["a.txt", "b.txt"]), from: nil)
        await rig.system.settled()
        let (copy, finish) = await rig.copyWhileReading()
        let before = rig.board.changeCount
        rig.clipboard.set(rig.list(["a.txt"]), from: nil)
        await rig.system.settled()
        #expect(rig.board.changeCount != before)
        #expect(rig.addresses.count == 1)
        // The list used up, as a cut's move ends.
        rig.clipboard.set(.empty, from: nil)
        await rig.system.settled()
        #expect(rig.addresses.isEmpty)
        finish()
        #expect(await copy.value)
        #expect(rig.text == "contents")
    }

    // Something another app copied while the file is read stays, Browsey's writes asked before or not.
    @Test func anotherAppsCopyWhileTheFileIsReadStays() async {
        let rig = Rig()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        let (copy, finish) = await rig.copyWhileReading()
        rig.anotherAppCopies("copied in Safari")
        release()
        await rig.system.settled()
        finish()
        #expect(!(await copy.value))
        #expect(rig.text == "copied in Safari")
        #expect(rig.toasts.entries.isEmpty)

        let (again, finishAgain) = await rig.copyWhileReading("again")
        rig.anotherAppCopies("copied in Notes")
        finishAgain()
        #expect(!(await again.value))
        #expect(rig.text == "copied in Notes")
    }

    // Files another app copied while the file is read stay, taken in as Browsey's list and tidied after.
    @Test func filesCopiedElsewhereTakenInAndTidiedStay() async throws {
        let rig = Rig()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        await rig.system.settled()
        let (copy, finish) = await rig.copyWhileReading()
        let files = ["x.txt", "y.txt"].map { "\(rig.folder)/\($0)" }
        for file in files { #expect(FileManager.default.createFile(atPath: file, contents: Data("x".utf8))) }
        rig.board.clearContents()
        rig.board.writeObjects(files.map { URL(fileURLWithPath: $0) as NSURL })
        #expect(await rig.clipboard.lookAtSystem()?.count == 2)
        let taken = rig.clipboard.contents
        let kept = try #require(taken.picks.first)
        rig.clipboard.set(ClipboardRules.set(.copy, [kept.path], capturedAt: "t"), from: nil)
        await rig.system.settled()
        #expect(rig.addresses.count == 1)
        finish()
        #expect(!(await copy.value))
        #expect(rig.addresses.count == 1)
    }

    // A Copy in Browsey after Copy Contents was asked for wins, whether it is written before the file is read or after.
    @Test func aCopyInBrowseyAfterItWasAskedForWins() async {
        let rig = Rig()
        let (copy, finish) = await rig.copyWhileReading()
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        await rig.system.settled()
        finish()
        #expect(!(await copy.value))
        #expect(rig.addresses.count == 1)

        let (later, finishLater) = await rig.copyWhileReading()
        let release = rig.holdWrites()
        rig.clipboard.replace(with: rig.list(["b.txt", "c.txt"]), from: nil)
        finishLater()
        #expect(!(await later.value))
        release()
        await rig.system.settled()
        #expect(rig.addresses.count == 2)
        #expect(rig.toasts.entries.isEmpty)
    }

    // A Copy in Browsey asked for while Copy Contents waits its turn to land is written after it, as asked last.
    @Test func aCopyInBrowseyAskedWhileItLandsIsWrittenAfterIt() async {
        let rig = Rig()
        let (reached, release) = rig.holdLandings()
        let copy = Task { await rig.copier(reading: "quick").copy("/a/quick.txt") }
        for await _ in reached { break }
        rig.clipboard.replace(with: rig.list(["a.txt"]), from: nil)
        release()
        #expect(await copy.value)
        await rig.system.settled()
        #expect(rig.addresses.count == 1)
        #expect(!rig.clipboard.isOnlyHere)
    }

    // A tidy-up asked for while Copy Contents lands never writes over it: the list is no longer what the clipboard
    // holds.
    @Test func aTidyUpAskedWhileItLandsLeavesIt() async {
        let rig = Rig()
        rig.clipboard.replace(with: rig.list(["a.txt", "b.txt"]), from: nil)
        await rig.system.settled()
        let (reached, release) = rig.holdLandings()
        let copy = Task { await rig.copier(reading: "quick").copy("/a/quick.txt") }
        for await _ in reached { break }
        rig.clipboard.set(rig.list(["a.txt"]), from: nil)
        release()
        #expect(await copy.value)
        await rig.system.settled()
        #expect(rig.text == "quick")
        #expect(rig.addresses.isEmpty)
        #expect(rig.clipboard.isOnlyHere)
    }

    // A copy of contents that lands while a later one is read doesn't stop the later one: it was asked for first.
    @Test func anEarlierCopyLandingWhileALaterOneIsReadDoesNotStopIt() async {
        let rig = Rig()
        let (reached, release) = rig.holdLandings()
        let earlier = Task { await rig.copier(reading: "earlier").copy("/a/earlier.txt") }
        for await _ in reached { break }
        rig.system.beforeLanding = nil
        let (later, finish) = await rig.copyWhileReading("later")
        release()
        #expect(await earlier.value)
        #expect(rig.text == "earlier")
        finish()
        #expect(await later.value)
        #expect(rig.text == "later")
    }
}
