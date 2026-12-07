// The app's clipboard of files kept in step with the system's, on a clipboard of the test's own: what Copy, Cut, the
// Adds and Put Back write there, what a tidy-up writes and when it leaves something copied elsewhere alone, files
// another app copied taken in, Copy Again for Other Apps, and macOS refusing to let Browsey read
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

// Some tests hold the writer or a read behind a gate: a mistake there must end the run, not hold the test lock.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct SystemClipboardBridgeTests {
    /// A system's clipboard of the test's own, and real files on disk, which another app's copy names.
    @MainActor
    private final class Rig {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("browsey.test.\(UUID().uuidString)"))
        let folder: URL
        let system: SystemFileClipboard
        let clipboard: SharedClipboard
        var told: [CopyPasteClipboard] = []
        var quietWhenTold: [Bool] = []
        var canRead = true

        init() throws {
            folder = FileManager.default.temporaryDirectory.appendingPathComponent("bridge-\(UUID().uuidString)")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let pasteboard = pasteboard
            system = SystemFileClipboard(pasteboard: pasteboard)
            clipboard = SharedClipboard()
            system.canRead = { [unowned self] in canRead }
            clipboard.system = system
            clipboard.sendToOtherWindows = { [unowned self] _, contents in
                told.append(contents)
                quietWhenTold.append(clipboard.isTakingIn)
            }
        }

        isolated deinit {
            pasteboard.releaseGlobally()
            try? FileManager.default.removeItem(at: folder)
        }

        /// A file or folder in the test folder, made on disk; its path as the disk spells it.
        @discardableResult
        func make(_ name: String, folder isFolder: Bool = false) throws -> String {
            let url = folder.appendingPathComponent(name)
            if isFolder {
                try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            } else {
                try FileManager.default.createDirectory(
                    at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try "x".write(to: url, atomically: true, encoding: .utf8)
            }
            return DiskPath(url.path).asOnDisk().string
        }

        /// What the system's clipboard holds once Browsey's writes are done: each item's address.
        var addresses: [String] {
            get async {
                await system.settled()
                return pasteboard.pasteboardItems?.compactMap { $0.string(forType: .fileURL) } ?? []
            }
        }

        var text: String? {
            get async {
                await system.settled()
                return pasteboard.string(forType: .string)
            }
        }

        /// The clipboard's change count once Browsey's writes are done.
        var changeCount: Int {
            get async {
                await system.settled()
                return pasteboard.changeCount
            }
        }

        /// Another app copies text, after what Browsey wrote, as a person's copy in another app comes.
        func copyText(_ text: String) async {
            await system.settled()
            pasteboard.clearContents()
            pasteboard.setString(text, forType: .string)
        }

        /// Another app (Finder) copies files: an item each, with its address, after what Browsey wrote.
        func copyFiles(_ paths: [String]) async {
            await system.settled()
            pasteboard.clearContents()
            pasteboard.writeObjects(paths.map { URL(fileURLWithPath: $0) as NSURL })
        }
    }

    private func address(_ path: String, folder: Bool = false) -> String {
        DiskPath(path).url(isDirectory: folder).absoluteString
    }

    private func gathered(_ paths: [String]) -> CopyPasteClipboard {
        let first = ClipboardRules.set(.copy, [paths[0]], capturedAt: "t1")
        return ClipboardRules.applyAdd(
            ClipboardRules.planAdd(first, .cut, Array(paths.dropFirst())), to: first, stamp: "t2"
        )
        .clipboard
    }

    // MARK: Out

    /// A Copy writes every item's address, a folder's ending in a slash, and their names as text, as Finder's does.
    @Test func aCopyIsWrittenAsFinderWritesOne() async throws {
        let rig = try Rig()
        let folder = try rig.make("Folder", folder: true)
        let file = try rig.make("note.txt")
        let entries = [DiskPath(folder): ClipboardSourceEntry(kind: .directory, isSymlink: false)]
        rig.clipboard.replace(
            with: ClipboardRules.set(.copy, [folder, file], capturedAt: "t", entries: entries), from: 1)
        #expect(await rig.addresses == [address(folder, folder: true), address(file)])
        #expect(await rig.text == "Folder\nnote.txt")
        #expect(rig.system.holdsList)
        #expect(!rig.clipboard.isOnlyHere)
    }

    /// Cut items are written too: Finder copies them with ⌘V and moves them with ⌥⌘V.
    @Test func aCutIsWrittenToo() async throws {
        let rig = try Rig()
        let file = try rig.make("note.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [file], capturedAt: "t"), from: nil)
        #expect(await rig.addresses == [address(file)])
    }

    /// An Add writes the whole list, even over text copied since: it puts files on the clipboard, as a Copy does.
    @Test func anAddWritesTheWholeListWhateverWasCopiedSince() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        await rig.copyText("a link")
        #expect(rig.clipboard.isOnlyHere)
        let added = ClipboardRules.applyAdd(
            ClipboardRules.planAdd(rig.clipboard.contents, .cut, [b]), to: rig.clipboard.contents, stamp: "u"
        ).clipboard
        rig.clipboard.set(added, from: nil, systemWrite: .always)
        #expect(await rig.addresses == [address(a), address(b)])
        #expect(!rig.clipboard.isOnlyHere)
    }

    /// While the system's clipboard holds the list, a tidy-up keeps it in step: an item taken off, a rename followed,
    /// the list emptied.
    @Test func aTidyUpKeepsTheSystemsClipboardInStepWhileItHoldsTheList() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a, b], capturedAt: "t"), from: nil)
        rig.clipboard.set(ClipboardRules.removeItem(rig.clipboard.contents, a), follows: "t", from: nil)
        #expect(await rig.addresses == [address(b)])
        let renamed = rig.folder.appendingPathComponent("c.txt").path
        rig.clipboard.set(
            ClipboardRules.remapPaths(rig.clipboard.contents, [(from: b, to: renamed)]), follows: "t", from: nil)
        #expect(await rig.addresses == [address(renamed)])
        rig.clipboard.set(.empty, from: nil)
        #expect(await rig.addresses.isEmpty)
        #expect(rig.pasteboard.types?.isEmpty != false)
    }

    /// Once something else was copied, a tidy-up never writes over it: Clear, an item taken off, a paste that used
    /// the list up leave the text as it was.
    @Test func aTidyUpLeavesSomethingCopiedElsewhereAlone() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a, b], capturedAt: "t"), from: nil)
        await rig.copyText("https://example.com")
        let copied = await rig.changeCount
        rig.clipboard.set(ClipboardRules.removeItem(rig.clipboard.contents, a), follows: "t", from: nil)
        rig.clipboard.set(.empty, from: nil)
        #expect(await rig.changeCount == copied)
        #expect(await rig.text == "https://example.com")
    }

    /// A switch between copy and cut, or a name kept, leaves the same files: nothing is written, so a clipboard
    /// history app sees no new entry.
    @Test func aSwitchWritesNothing() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        let written = await rig.changeCount
        rig.clipboard.set(
            ClipboardRules.setMode(rig.clipboard.contents, [a], to: .cut, at: "u"), follows: "t", from: nil)
        #expect(await rig.changeCount == written)
    }

    /// Put Back writes what it put back: other apps paste the list it brought back.
    @Test func putBackWritesWhatItPutBack() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        let c = try rig.make("c.txt")
        rig.clipboard.set(gathered([a, b]), from: nil, systemWrite: .always)
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [c], capturedAt: "t3"), from: nil)
        #expect(await rig.addresses == [address(c)])
        await rig.copyText("something")
        #expect(rig.clipboard.putBack(from: nil))
        #expect(await rig.addresses == [address(a), address(b)])
    }

    /// Copy Again for Other Apps writes the list again, in place of what was copied since, and the windows are told,
    /// so an open list loses its note and row.
    @Test func copyAgainWritesTheListOverWhatWasCopiedSince() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        await rig.copyText("text")
        #expect(rig.clipboard.isOnlyHere)
        let told = rig.told.count
        rig.clipboard.copyAgainForOtherApps()
        #expect(await rig.addresses == [address(a)])
        #expect(!rig.clipboard.isOnlyHere)
        #expect(rig.told.count == told + 1)
    }

    /// A write still waiting its turn when another app copies leaves that copy as it is, as what was copied last; the
    /// list then pastes in Browsey only.
    @Test func aWriteWaitingItsTurnLeavesALaterCopyAlone() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        rig.pasteboard.clearContents()
        rig.pasteboard.setString("later", forType: .string)
        writing.open()
        #expect(await rig.text == "later")
        #expect(rig.clipboard.isOnlyHere)
    }

    /// While Browsey's own write is under way, there is nothing new to look at: ⌘V right after ⌘C doesn't wait for
    /// it, and doesn't take the list in again as another app's.
    @Test func browseysWriteUnderWayIsNothingNew() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [a], capturedAt: "t"), from: nil)
        #expect(!rig.clipboard.hasUnlookedChange)
        #expect(!rig.clipboard.isOnlyHere)
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.clipboard.contents.mode == .cut)
        writing.open()
        await rig.system.settled()
        #expect(!rig.clipboard.hasUnlookedChange)
        #expect(await rig.addresses == [address(a)])
    }

    /// Writes asked for one after another are written in that order: the last is what the clipboard holds.
    @Test func writesLandInTheOrderAskedFor() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        let c = try rig.make("c.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t1"), from: nil)
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [b], capturedAt: "t2"), from: nil)
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [c], capturedAt: "t3"), from: nil)
        #expect(await rig.addresses == [address(c)])
        #expect(rig.system.holdsList)
    }

    // MARK: Order, held in place

    /// A gate the writer's queue or a read waits at until the test opens it, at most thirty seconds, so a test that
    /// never opens it fails rather than hangs.
    private final class Gate: @unchecked Sendable {
        private let semaphore = DispatchSemaphore(value: 0)
        private let limit: Double
        /// `limit`: how long it holds at most, in seconds.
        init(limit: Double = 30) { self.limit = limit }
        func wait() { _ = semaphore.wait(timeout: .now() + limit) }
        func open() { semaphore.signal() }
    }

    /// Waits, a little at a time, until `condition` holds, at most two seconds.
    private func until(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<400 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }

    /// ⌘V while Browsey's look at what Finder copied is still reading it waits for that look, and pastes Finder's
    /// files; the look's own caller hears what it took in, the one that waited doesn't, so the toast is said once.
    @Test func aCommandWaitsForALookUnderWay() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let finder = try rig.make("finder.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [a], capturedAt: "t"), from: nil)
        await rig.copyFiles([finder])
        let gate = Gate()
        rig.system.beforeRead = { gate.wait() }
        let first = Task { await rig.clipboard.lookAtSystem() }
        #expect(await until { rig.system.link.lookedAt == rig.pasteboard.changeCount })
        // The look has begun reading: Paste and the Adds must wait for it.
        #expect(rig.clipboard.hasUnlookedChange)
        let second = Task { await rig.clipboard.lookAtSystem() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.clipboard.contents.sourcePaths == [a])
        gate.open()
        #expect(await first.value?.count == 1)
        #expect(await second.value == nil)
        #expect(rig.clipboard.contents.sourcePaths == [finder])
        #expect(!rig.clipboard.hasUnlookedChange)
    }

    /// A Copy made in Browsey while Finder's files are read is what the person did last: the files read give way.
    @Test func aCopyMadeWhileFilesAreReadWins() async throws {
        let rig = try Rig()
        let mine = try rig.make("mine.txt")
        let finder = try rig.make("finder.txt")
        await rig.copyFiles([finder])
        let reading = Gate()
        let writing = Gate()
        rig.system.beforeRead = { reading.wait() }
        let look = Task { await rig.clipboard.lookAtSystem() }
        #expect(await until { rig.system.link.lookedAt == rig.pasteboard.changeCount })
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [mine], capturedAt: "t"), from: nil)
        reading.open()
        #expect(await look.value == nil)
        #expect(rig.clipboard.contents.sourcePaths == [mine])
        writing.open()
        #expect(await rig.addresses == [address(mine)])
        #expect(rig.system.holdsList)
    }

    /// A tidy-up asked while a Copy's write waits its turn never writes over what another app copied meanwhile.
    @Test func aTidyUpWaitingBehindAWriteLeavesALaterCopyAlone() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a, b], capturedAt: "t"), from: nil)
        // Another app copies before the write had its turn; then an item is taken off the list.
        rig.pasteboard.clearContents()
        rig.pasteboard.setString("a link", forType: .string)
        rig.clipboard.set(ClipboardRules.removeItem(rig.clipboard.contents, a), follows: "t", from: nil)
        let told = rig.told.count
        writing.open()
        writing.open()
        #expect(await rig.text == "a link")
        #expect(rig.clipboard.isOnlyHere)
        // A write left out tells the windows, so an open list offers to copy the list again.
        #expect(rig.told.count == told + 1)
    }

    /// Files another app copied while Browsey's write was under way are looked at once the writes are done: the
    /// window in front is asked to look, and the write gives way to them.
    @Test func aCopyMadeWhileBrowseyWroteIsLookedAtAfter() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let finder = try rig.make("finder.txt")
        var asked = 0
        rig.clipboard.lookRequested = { asked += 1 }
        rig.clipboard.isAppActive = { true }
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        rig.pasteboard.clearContents()
        rig.pasteboard.writeObjects([URL(fileURLWithPath: finder) as NSURL])
        writing.open()
        await rig.system.settled()
        #expect(asked == 1)
        #expect(await rig.clipboard.lookAtSystem() != nil)
        #expect(rig.clipboard.contents.sourcePaths == [finder])
    }

    /// Browsey in the background doesn't look of its own accord when its writes are done: it looks when it becomes
    /// the active app.
    @Test func inTheBackgroundTheWritesDoneDontLook() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let finder = try rig.make("finder.txt")
        var asked = 0
        rig.clipboard.lookRequested = { asked += 1 }
        rig.clipboard.isAppActive = { false }
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        rig.pasteboard.clearContents()
        rig.pasteboard.writeObjects([URL(fileURLWithPath: finder) as NSURL])
        writing.open()
        await rig.system.settled()
        #expect(asked == 0)
        #expect(rig.clipboard.hasUnlookedChange)
    }

    /// A wait with a time limit stops at it while a write is still held, and one without waits for the write. What is
    /// checked is the order, not the time: in a full run the main actor, which the limit's timer resumes on, can be
    /// seconds late, so the write is held for longer than any run takes.
    @Test func aWaitWithATimeLimitStopsAtIt() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let writing = Gate(limit: 50)
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        await rig.system.settled(within: .milliseconds(100))
        // Back while the write is still held.
        #expect(rig.system.hasPendingWrites)
        writing.open()
        await rig.system.settled()
        #expect(!rig.system.hasPendingWrites)

        // A waiter the writes let go before its limit isn't let go again when the limit comes: a second resume would
        // crash.
        let second = Gate(limit: 50)
        rig.system.beforeWrite = { second.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [a], capturedAt: "u"), from: nil)
        async let waited: Void = rig.system.settled(within: .milliseconds(300))
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.02) { second.open() }
        await waited
        #expect(!rig.system.hasPendingWrites)
        try await Task.sleep(for: .milliseconds(400))
    }

    /// ⌘V while a big write waits its turn and Finder copied meanwhile waits for the write, then pastes Finder's
    /// files: the write gives way to them, as what was copied last.
    @Test func aCopyThatOvertookAWriteIsWhatPastes() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let finder = try rig.make("finder.txt")
        let writing = Gate()
        rig.system.beforeWrite = { writing.wait() }
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        // Right after the Copy, nothing to wait for.
        #expect(!rig.clipboard.hasUnlookedChange)
        rig.pasteboard.clearContents()
        rig.pasteboard.writeObjects([URL(fileURLWithPath: finder) as NSURL])
        #expect(rig.clipboard.hasUnlookedChange)
        let look = Task { await rig.clipboard.lookAtSystem() }
        try await Task.sleep(for: .milliseconds(30))
        #expect(rig.clipboard.contents.sourcePaths == [a])
        writing.open()
        #expect(await look.value?.count == 1)
        #expect(rig.clipboard.contents.sourcePaths == [finder])
    }

    /// What can be put back follows its items; once none is left, the windows are told, so the badge goes.
    @Test func theKeptListLeavingTellsTheWindows() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        let c = try rig.make("c.txt")
        rig.clipboard.set(gathered([a, b]), from: nil, systemWrite: .always)
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [c], capturedAt: "t3"), from: nil)
        #expect(rig.clipboard.offersPutBack)
        let told = rig.told.count
        rig.clipboard.followKept { ClipboardRules.followThroughRemoval($0, [a]) }
        #expect(rig.told.count == told + 1)
        #expect(rig.clipboard.offersPutBack)
        rig.clipboard.followKept { ClipboardRules.followThroughRemoval($0, [b]) }
        #expect(rig.told.count == told + 2)
        #expect(!rig.clipboard.offersPutBack)
        // Nothing left to follow: nothing told.
        rig.clipboard.followKept { ClipboardRules.followThroughRemoval($0, [c]) }
        #expect(rig.told.count == told + 2)
    }

    /// Paste is offered for files a look would take in before the look, from the clipboard's kinds alone, and not for
    /// text, nor for files Browsey may not read.
    @Test func filesALookWouldTakeInAreOfferedToPaste() async throws {
        let rig = try Rig()
        let finder = try rig.make("finder.txt")
        await rig.copyText("text")
        #expect(!rig.clipboard.mayHaveFilesToTakeIn)
        await rig.copyFiles([finder])
        #expect(rig.clipboard.mayHaveFilesToTakeIn)
        rig.canRead = false
        #expect(!rig.clipboard.mayHaveFilesToTakeIn)
        rig.canRead = true
        await rig.clipboard.lookAtSystem()
        #expect(!rig.clipboard.mayHaveFilesToTakeIn)
    }

    /// Without a system's clipboard (every other test), nothing is written anywhere and nothing is "only here".
    @Test func withoutTheSystemsClipboardNothingIsWritten() {
        let clipboard = SharedClipboard()
        clipboard.replace(with: ClipboardRules.set(.copy, ["/a/x"], capturedAt: "t"), from: nil)
        #expect(!clipboard.isOnlyHere)
        #expect(!clipboard.hasUnlookedChange)
    }

    // MARK: In

    /// Files another app copied become the list, each to be copied, without a flash; nothing was gathered, so
    /// nothing is kept to put back.
    @Test func filesCopiedInAnotherAppAreTakenIn() async throws {
        let rig = try Rig()
        let folder = try rig.make("Folder", folder: true)
        let file = try rig.make("note.txt")
        await rig.copyFiles([folder, file])
        #expect(rig.clipboard.hasUnlookedChange)
        let taken = try #require(await rig.clipboard.lookAtSystem())
        #expect(taken == SharedClipboard.TakenIn(count: 2, kept: nil))
        let contents = rig.clipboard.contents
        #expect(contents.sourcePaths == [folder, file])
        #expect(contents.mode == .copy)
        #expect(contents.pick(at: folder)?.entry?.kind == .directory)
        #expect(rig.quietWhenTold == [true])
        #expect(rig.system.holdsList)
        #expect(!rig.clipboard.hasUnlookedChange)
        #expect(!rig.clipboard.isTakingIn)
        // Looked at once: a second look finds nothing new.
        #expect(await rig.clipboard.lookAtSystem() == nil)
    }

    /// Over a list built with Add, files from another app keep it to be put back.
    @Test func overAGatheredListTheyKeepItToPutBack() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let b = try rig.make("b.txt")
        let finder = try rig.make("finder.txt")
        let list = gathered([a, b])
        rig.clipboard.set(list, from: nil, systemWrite: .always)
        await rig.copyFiles([finder])
        let taken = try #require(await rig.clipboard.lookAtSystem())
        #expect(taken.count == 1)
        #expect(taken.kept == list)
        #expect(rig.clipboard.previous == list)
        // Put back, the gathered list is written again, so Finder pastes it.
        #expect(rig.clipboard.putBack(from: nil))
        #expect(await rig.addresses == [address(a), address(b)])
    }

    /// Text copied elsewhere leaves the list as it is; it now pastes in Browsey only.
    @Test func textCopiedElsewhereLeavesTheList() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        await rig.copyText("hello")
        let told = rig.told.count
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.clipboard.contents.sourcePaths == [a])
        #expect(rig.clipboard.isOnlyHere)
        // The windows are told, once, so an open list gets its note and row; the list itself is the same, so no mark
        // flashes.
        #expect(rig.told.count == told + 1)
        #expect(rig.told.last == rig.clipboard.contents)
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.told.count == told + 1)
    }

    /// Browsey's own write is never taken in again as another app's.
    @Test func browseysOwnWriteIsNotTakenIn() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [a], capturedAt: "t"), from: nil)
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.clipboard.contents.mode == .cut)
    }

    /// After a relaunch Browsey's list is empty, but what it copied before quitting is still on the system's
    /// clipboard: it is taken in as any other app's, as copies, never as a cut.
    @Test func whatBrowseyCopiedBeforeARelaunchIsTakenInAsCopies() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.cut, [a], capturedAt: "t"), from: nil)
        // Quit, its write done.
        await rig.system.settled()
        let relaunched = SharedClipboard()
        relaunched.system = SystemFileClipboard(pasteboard: rig.pasteboard, canRead: { true })
        #expect(await relaunched.lookAtSystem() != nil)
        #expect(relaunched.contents.sourcePaths == [a])
        #expect(relaunched.contents.mode == .copy)
    }

    /// Files that aren't there (on a disk since ejected) aren't taken in: the list stays.
    @Test func filesThatArentThereAreNotTakenIn() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        await rig.copyFiles([rig.folder.appendingPathComponent("gone.txt").path])
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.clipboard.contents.sourcePaths == [a])
    }

    /// Where macOS would ask before Browsey reads the clipboard, files copied elsewhere are left as text is.
    @Test func filesBrowseyMayNotReadLeaveTheList() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        let other = try rig.make("other.txt")
        rig.clipboard.replace(with: ClipboardRules.set(.copy, [a], capturedAt: "t"), from: nil)
        rig.canRead = false
        await rig.copyFiles([other])
        #expect(await rig.clipboard.lookAtSystem() == nil)
        #expect(rig.clipboard.contents.sourcePaths == [a])
        #expect(rig.clipboard.isOnlyHere)
    }

    /// An older app writes its files as a list of paths: they are taken in too.
    @Test func anOlderAppsListOfPathsIsTakenIn() async throws {
        let rig = try Rig()
        let a = try rig.make("a.txt")
        rig.pasteboard.clearContents()
        rig.pasteboard.setPropertyList([a], forType: SystemFileClipboard.legacyFilenames)
        #expect(await rig.clipboard.lookAtSystem() != nil)
        #expect(rig.clipboard.contents.sourcePaths == [a])
    }

    /// Two of one name, as Finder's search results can copy, are both taken in with nothing asked.
    @Test func twoOfOneNameAreBothTakenIn() async throws {
        let rig = try Rig()
        let first = try rig.make("One/README.md")
        let second = try rig.make("Two/README.md")
        await rig.copyFiles([first, second])
        #expect(await rig.clipboard.lookAtSystem() != nil)
        #expect(rig.clipboard.contents.sourcePaths == [first, second])
        #expect(rig.clipboard.contents.renamedIfSharedPaths == [second])
    }

    /// A name whose accent the copying app spelled another way is taken in as the disk spells it, so it is the item
    /// a listing shows and its mark is found.
    @Test func aNameIsTakenInAsTheDiskSpellsIt() async throws {
        let rig = try Rig()
        let made = try rig.make("caf\u{E9}.txt")
        let respelled = rig.folder.path + "/cafe\u{301}.txt"
        rig.pasteboard.clearContents()
        rig.pasteboard.setPropertyList([respelled], forType: SystemFileClipboard.legacyFilenames)
        #expect(await rig.clipboard.lookAtSystem() != nil)
        #expect(rig.clipboard.contents.sourcePaths == [made])
    }

    /// Two looks at once (Browsey becoming active as ⌘V is pressed) take the files in once.
    @Test func twoLooksAtOnceTakeTheFilesInOnce() async throws {
        let rig = try Rig()
        let file = try rig.make("note.txt")
        await rig.copyFiles([file])
        async let first = rig.clipboard.lookAtSystem()
        async let second = rig.clipboard.lookAtSystem()
        let found = await [first, second]
        #expect(found.compactMap { $0 }.count >= 1)
        #expect(rig.told.count == 1)
        #expect(rig.clipboard.contents.sourcePaths == [file])
    }
}
