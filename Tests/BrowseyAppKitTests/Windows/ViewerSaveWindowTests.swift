// Checks that saving a text in the viewer never holds the main thread: the write runs off it, edits typed meanwhile
// stay unsaved, one save runs at a time, the app's own write never raises the "changed on disk" bar, and whatever
// would leave the file waits for the save, staying on it when the save fails.
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Synthetic folder watch for `ViewerSaveWindowTests`, delivering file-change notifications deterministically without
/// waiting on real FSEvents latency.
@MainActor
private final class FakeViewerWatch {
    private var listeners: [(id: Int, onChange: @MainActor (String?) -> Void)] = []
    private var nextID = 0

    func watch(
        _ path: String, onChange: @escaping @MainActor (String?) -> Void, onFail: @escaping @MainActor () -> Void,
        onStart: @escaping @MainActor () -> Void
    ) -> @Sendable () -> Void {
        nextID += 1
        let id = nextID
        listeners.append((id, onChange))
        onStart()
        return { [weak self] in
            MainActor.assumeIsolated { self?.listeners.removeAll { $0.id == id } }
        }
    }

    func notify(_ name: String?) {
        for listener in listeners { listener.onChange(name) }
    }
}

/// Writes held as a disk that stopped answering holds them: each waits until it is let go of, then writes for real
/// (or fails as `failure` says). `writesFirst`: the file is written at once and the write's end held instead, so the
/// file's watch tells of it while the save is still under way.
private final class HeldWrites: @unchecked Sendable {
    private let lock = NSLock()
    private var gates: [DispatchSemaphore] = []
    private var released = 0
    private var open = false
    private var _texts: [String] = []
    private var _onMainThread = false
    private var _written = 0
    private let writesFirst: Bool
    private let failure: (any Error)?

    init(writesFirst: Bool = false, failure: (any Error)? = nil) {
        self.writesFirst = writesFirst
        self.failure = failure
    }

    /// The texts written, or begun to be, in order.
    var texts: [String] { lock.withLock { _texts } }
    var started: Int { texts.count }
    /// With `writesFirst`, how many writes are on disk, their ends held.
    var written: Int { lock.withLock { _written } }
    /// Whether a write ran on the main thread.
    var onMainThread: Bool { lock.withLock { _onMainThread } }

    func write(
        _ text: String, _ format: TextFormat, _ path: String, _ puttingBack: Bool, _ expected: Date? = nil
    ) throws -> ViewerFile.Written {
        let gate = DispatchSemaphore(value: 0)
        let waits = lock.withLock {
            _texts.append(text)
            if Thread.isMainThread { _onMainThread = true }
            gates.append(gate)
            return !open
        }
        if writesFirst, failure == nil {
            let written = try ViewerFile.save(
                text, as: format, to: DiskPath(path), puttingBack: puttingBack, expected: expected)
            lock.withLock { _written += 1 }
            if waits { gate.wait() }
            return written
        }
        if waits { gate.wait() }
        if let failure { throw failure }
        return try ViewerFile.save(text, as: format, to: DiskPath(path), puttingBack: puttingBack, expected: expected)
    }

    /// Lets the oldest write still held go on.
    func releaseNext() {
        lock.withLock {
            guard released < gates.count else { return }
            gates[released].signal()
            released += 1
        }
    }

    /// Lets every write go, those to come too: no thread is left held as a test ends.
    func releaseAll() {
        lock.withLock {
            open = true
            while released < gates.count {
                gates[released].signal()
                released += 1
            }
        }
    }
}

@MainActor
private final class Ended<T> {
    var value: T?
}

/// Reads held as a disk that stopped answering holds them, until the test lets them go.
private final class HeldReads: @unchecked Sendable {
    private let lock = NSLock()
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []
    private var _held = 0

    /// How many reads were held.
    var held: Int { lock.withLock { _held } }

    func wait() async {
        await withCheckedContinuation { continuation in
            let goesOn = lock.withLock {
                _held += 1
                if isOpen { return true }
                waiting.append(continuation)
                return false
            }
            if goesOn { continuation.resume() }
        }
    }

    /// Lets every read go, those to come too: no read is left held as a test ends.
    func open() {
        let held = lock.withLock {
            isOpen = true
            defer { waiting = [] }
            return waiting
        }
        for continuation in held { continuation.resume() }
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerSaveWindowTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            let path = harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab on the harness's folder with two text files, read, the first open in Edit in its Viewer view, its
        /// saves written through `held`.
        private func editing(
            _ harness: ExplorerHarness, through held: HeldWrites, watch: FakeViewerWatch? = nil
        ) async throws -> (MainWindowController, BrowserPane, ViewerController) {
            try "let a = 1\n".write(to: harness.folder.appending("a.swift"), atomically: true, encoding: .utf8)
            try "{\"b\": 2}\n".write(to: harness.folder.appending("b.json"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            if let watch {
                tab.viewerCoordinator.watchFolder = { watch.watch($0.string, onChange: $1, onFail: $2, onStart: $3) }
            }
            tab.perform(.refreshOrApplySearchSort)
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "b.json"))) != nil })
            let pane = tab.activePane
            pane.content.select(paths: [real(harness, "a.swift")].map(DiskPath.init))
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.isText })
            viewer.writeFile = { try held.write($0, $1, $2.string, $3, $4) }
            viewer.slowSaveDelay = .milliseconds(50)
            viewer.setEditing(true)
            return (tab, pane, viewer)
        }

        /// What `task` ends with, waited for by the clock as `waitUntil` waits: a save that never ends fails the test
        /// rather than holding the run, and the lock every test run shares, for good.
        private func ended<T: Sendable>(_ task: Task<T, Never>) async -> T? {
            let box = Ended<T>()
            Task { box.value = await task.value }
            _ = await waitUntil { box.value != nil }
            return box.value
        }

        private func type(_ text: String, in viewer: ViewerController) {
            viewer.textView.insertText(text, replacementRange: NSRange(location: 0, length: 0))
        }

        private func onDisk(_ harness: ExplorerHarness, _ name: String) throws -> String {
            try String(contentsOfFile: real(harness, name), encoding: .utf8)
        }

        // The write runs off the main thread, which stays free while it is held; the bar says "Saving…" once it has
        // run a moment, Save dimmed. What is typed meanwhile stays an edit: the file has the text as it was when Save
        // was pressed, the edits are measured against it from then on, and Save comes back for them.
        @Test func aSaveRunsOffTheMainThreadAndWhatIsTypedMeanwhileStaysUnsaved() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (_, _, viewer) = try await editing(harness, through: held)
            type("// one\n", in: viewer)
            #expect(viewer.saveShown == ("Edited", true))

            viewer.save()
            // Nothing changes on screen before the save has run a moment: a quick one never shows "Saving…".
            #expect(viewer.saveShown == ("Edited", true))
            #expect(await waitUntil { held.started == 1 })
            #expect(viewer.isSaving && viewer.isDirty && !viewer.canSave)
            #expect(await waitUntil { viewer.saveShown == ("Saving\u{2026}", false) })
            // The main thread runs other work while the write is held: what is put on its queue now runs.
            var ran = false
            DispatchQueue.main.async { ran = true }
            #expect(await waitUntil { ran })
            #expect(viewer.isSaving && !held.onMainThread)

            type("// two\n", in: viewer)
            #expect(viewer.canSave)
            #expect(viewer.saveShown == ("Saving\u{2026}", true), "Save is back for the edits made since")
            held.releaseNext()
            #expect(await waitUntil { !viewer.isSaving })
            #expect(try onDisk(harness, "a.swift") == "// one\nlet a = 1\n")
            #expect(viewer.textView.string == "// two\n// one\nlet a = 1\n")
            #expect(viewer.isDirty && viewer.saveShown == ("Edited", true))

            // The edits are measured against what was saved: taken back to it, there is nothing to save.
            viewer.textView.insertText("", replacementRange: NSRange(location: 0, length: 7))
            #expect(!viewer.isDirty)
            #expect(viewer.saveShown.edited == "" && viewer.saveShown.button == nil)
        }

        // A second Save while one runs saves nothing more without edits made since; with some, it saves them once the
        // first ends, one save after the other, and a third asks for nothing more. The menus' Save is dimmed while
        // there is nothing it would add.
        @Test func aSaveAskedForDuringASaveRunsOnceItEndsForTheEditsMadeSince() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            type("A", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            viewer.save()
            #expect(!viewer.canSave && tab.paletteKeyCommandCanRun(.saveViewerFile) == false)

            type("B", in: viewer)
            #expect(viewer.canSave && tab.paletteKeyCommandCanRun(.saveViewerFile) == true)
            viewer.save()
            viewer.save()
            #expect(!viewer.canSave && tab.paletteKeyCommandCanRun(.saveViewerFile) == false)
            await drainMainQueue()
            #expect(held.started == 1, "one save at a time")

            held.releaseNext()
            #expect(await waitUntil { held.started == 2 })
            #expect(viewer.isSaving && viewer.isDirty)
            held.releaseNext()
            #expect(await waitUntil { !viewer.isSaving && !viewer.isDirty })
            #expect(held.texts == ["Alet a = 1\n", "BAlet a = 1\n"])
            #expect(try onDisk(harness, "a.swift") == "BAlet a = 1\n")
        }

        // The save's own write, told of by the file's watch while the save is still under way, never raises the bar
        // that says another app changed the file, nor takes the file it replaced for one gone, with edits typed
        // meanwhile too. Another app's change after it still does.
        @Test func theAppsOwnSaveNeverRaisesTheChangedOnDiskBar() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites(writesFirst: true)
            let watch = FakeViewerWatch()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (_, _, viewer) = try await editing(harness, through: held, watch: watch)
            type("// one\n", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.written == 1 })
            #expect(try onDisk(harness, "a.swift") == "// one\nlet a = 1\n")
            // Edits typed while the watch tells of the write: still unsaved once it ends.
            type("// two\n", in: viewer)
            // The watch's event arrives while the write's end is held.
            watch.notify("a.swift")
            #expect(await waitUntil { viewer.diskChecksInFlight == 0 })
            await drainMainQueue()
            #expect(viewer.conflictShown == nil && viewer.gone == nil)
            held.releaseNext()
            #expect(await waitUntil { !viewer.isSaving })
            watch.notify("a.swift")
            #expect(await waitUntil { viewer.diskChecksInFlight == 0 })
            await drainMainQueue()
            #expect(viewer.conflictShown == nil && viewer.gone == nil)
            #expect(viewer.isDirty && viewer.textView.string == "// two\n// one\nlet a = 1\n")

            // Another app's change is still told of, over the edits, by the file the save left.
            try "let a = 2\n".write(toFile: real(harness, "a.swift"), atomically: true, encoding: .utf8)
            watch.notify("a.swift")
            #expect(await waitUntil { viewer.conflictShown == .changed })
            #expect(viewer.isDirty && viewer.textView.string == "// two\n// one\nlet a = 1\n")

            // Saved over it, the bar goes, and stays gone: written at once from now on.
            held.releaseAll()
            #expect(await ended(Task { await viewer.saveAndWait() }) == true)
            #expect(viewer.conflictShown == nil && !viewer.isDirty)
            watch.notify("a.swift")
            #expect(await waitUntil { viewer.diskChecksInFlight == 0 })
            await drainMainQueue()
            #expect(viewer.conflictShown == nil && !viewer.isDirty)
            #expect(try onDisk(harness, "a.swift") == "// two\n// one\nlet a = 1\n")
        }

        // Closing the viewer, choosing another file and quitting each wait for a save under way, the file staying on
        // screen meanwhile with nothing asked; once it has saved them, there is nothing to ask and they go on. Edits
        // typed during the save are asked about after it.
        @Test func leavingWaitsForASaveUnderWay() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            let b = real(harness, "b.json")

            // Close Viewer.
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            let closing = Task { await tab.closeViewer(in: pane) }
            await drainMainQueue()
            #expect(pane.viewer === viewer && tab.frontAlert == nil)
            held.releaseNext()
            #expect(await ended(closing) == true)
            #expect(pane.viewer == nil && tab.frontAlert == nil)
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")

            // Another file chosen.
            pane.content.select(paths: [DiskPath(a)])
            tab.perform(.viewFile)
            let again = try #require(pane.viewer)
            #expect(await waitUntil { again.isText && (again.path?.string ?? "") == a })
            again.writeFile = { try held.write($0, $1, $2.string, $3, $4) }
            again.setEditing(true)
            type("2", in: again)
            again.save()
            #expect(await waitUntil { held.started == 2 })
            let loadsBefore = again.loadNumber
            pane.content.select(paths: [DiskPath(b)])
            await drainMainQueue()
            #expect((again.path?.string ?? "") == a && again.loadNumber == loadsBefore && tab.frontAlert == nil)
            held.releaseNext()
            #expect(await waitUntil { (again.path?.string ?? "") == b && again.isText })
            #expect(tab.frontAlert == nil)
            #expect(try onDisk(harness, "a.swift") == "21let a = 1\n")

            // Quit and closing the tab or the window, which ask each tab with a file not saved (`tabsWithUnsavedFiles`,
            // its tab brought forward, which a windowless test leaves out), with an edit typed during the save: asked
            // about once the save ends.
            again.setEditing(true)
            type("3", in: again)
            again.save()
            #expect(await waitUntil { held.started == 3 })
            type("4", in: again)
            #expect(MainWindowController.tabsWithUnsavedFiles(in: tab.window).contains { $0 === tab })
            let quitting = Task { await tab.confirmLeavingViewers() }
            await drainMainQueue()
            #expect(tab.frontAlert == nil)
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “b.json”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            #expect(await waitUntil { held.started == 4 })
            held.releaseNext()
            #expect(await ended(quitting) == true)
            #expect(!again.isDirty && !again.isSaving)
            #expect(try onDisk(harness, "b.json") == "43{\"b\": 2}\n")
        }

        // A view switch, which takes the Viewer view away, waits for a save under way as well.
        @Test func aViewSwitchWaitsForASaveUnderWay() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            tab.perform(.viewAsList)
            await drainMainQueue()
            #expect(tab.shownViewMode == .viewer && pane.viewer === viewer && tab.frontAlert == nil)
            held.releaseNext()
            #expect(await waitUntil { tab.shownViewMode == .list })
            #expect(tab.frontAlert == nil)
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
        }

        // A save that fails says why, as before, and leaves the edits unsaved and the text as typed; a Save asked for
        // again during it isn't run after. Leaving during a save that fails stays on the file with its alert, as the
        // question's own Save does when it fails.
        @Test func aFailedSaveSaysWhyAndKeepsTheEdits() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites(failure: CocoaError(.fileWriteOutOfSpace))
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let failed = "Couldn’t Save “a.swift”"

            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            type("2", in: viewer)
            viewer.save()
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == failed })
            #expect(!viewer.isSaving && viewer.isDirty && viewer.saveShown == ("Edited", true))
            #expect(viewer.textView.string == "21let a = 1\n")
            await drainMainQueue()
            #expect(held.started == 1, "the Save asked for again isn't run after a failure")
            #expect(try onDisk(harness, "a.swift") == "let a = 1\n")
            try #require(tab.frontAlert?.buttons.first).performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })

            // Close Viewer during a save that fails: the file stays, its alert says why, nothing else is asked.
            viewer.save()
            #expect(await waitUntil { held.started == 2 })
            let closing = Task { await tab.closeViewer(in: pane) }
            // Waiting for the save before it is let go.
            await drainMainQueue()
            #expect(tab.frontAlert == nil)
            held.releaseNext()
            #expect(await ended(closing) == false)
            #expect(pane.viewer === viewer && viewer.isDirty)
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == failed })
            try #require(tab.frontAlert?.buttons.first).performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })

            // The question's Save, failing: the file stays, with its alert.
            let asking = Task { await tab.closeViewer(in: pane) }
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            #expect(await waitUntil { held.started == 3 })
            held.releaseNext()
            #expect(await ended(asking) == false)
            #expect(pane.viewer === viewer && viewer.isDirty)
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == failed })
            #expect(try onDisk(harness, "a.swift") == "let a = 1\n")
        }
        // Revert to Saved asked for during a save goes back to the file as the save leaves it, once it ends: with
        // edits typed meanwhile, they go, and the file keeps what was saved.
        @Test func revertDuringASaveGoesBackToTheFileTheSaveLeaves() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (_, _, viewer) = try await editing(harness, through: held)
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            type("2", in: viewer)
            viewer.revertToSaved()
            await drainMainQueue()
            #expect(viewer.textView.string == "21let a = 1\n", "nothing changes before the save ends")
            held.releaseNext()
            #expect(await waitUntil { !viewer.isSaving && !viewer.isDirty })
            #expect(await waitUntil { viewer.textView.string == "1let a = 1\n" })
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
            #expect(viewer.conflictShown == nil)
        }

        // Browsey renames the file while it is being saved. Written before the rename, the file under its new name
        // has the text: saved, with no bar saying another app changed it. Renamed before it was written, the save
        // doesn't make a second file under the old name: it says the file went, and the edits stay, to save again
        // where it is now.
        @Test func aRenameByBrowseyDuringASaveNeitherRaisesTheBarNorMakesASecondFile() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites(writesFirst: true)
            let watch = FakeViewerWatch()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held, watch: watch)
            let a = real(harness, "a.swift")
            let c = real(harness, "b.json").replacingOccurrences(of: "b.json", with: "c.swift")
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.written == 1 })
            try FileManager.default.moveItem(atPath: a, toPath: c)
            tab.viewersFollow([PathMove(from: DiskPath(a), to: DiskPath(c))])
            #expect(viewer.path == DiskPath(c) && viewer.isSaving)
            held.releaseNext()
            #expect(await waitUntil { !viewer.isSaving })
            #expect(!viewer.isDirty && viewer.gone == nil)
            watch.notify("c.swift")
            #expect(await waitUntil { viewer.diskChecksInFlight == 0 })
            await drainMainQueue()
            #expect(viewer.conflictShown == nil && !viewer.isDirty)
            #expect(try String(contentsOfFile: c, encoding: .utf8) == "1let a = 1\n")
            #expect(!FileManager.default.fileExists(atPath: a))
        }

        @Test func aRenameByBrowseyBeforeTheWriteLeavesTheEditsUnsavedAndNoSecondFile() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            let c = real(harness, "b.json").replacingOccurrences(of: "b.json", with: "c.swift")
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            try FileManager.default.moveItem(atPath: a, toPath: c)
            tab.viewersFollow([PathMove(from: DiskPath(a), to: DiskPath(c))])
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Couldn’t Save “c.swift”" })
            #expect(!viewer.isSaving && viewer.isDirty && viewer.path == DiskPath(c))
            #expect(!FileManager.default.fileExists(atPath: a), "no second file under the old name")
            #expect(try String(contentsOfFile: c, encoding: .utf8) == "let a = 1\n")
            try #require(tab.frontAlert?.buttons.first).performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })

            // Saved again, where it is now, written at once.
            held.releaseAll()
            #expect(await ended(Task { await viewer.saveAndWait() }) == true)
            #expect(try String(contentsOfFile: c, encoding: .utf8) == "1let a = 1\n")
            #expect(!viewer.isDirty && viewer.conflictShown == nil)
        }

        // Another app (another Mac, on a share no watch tells of) writes the file after Save was pressed and before
        // the save's write: the save doesn't write over that version. It says why, the edits stay, the file keeps the
        // other version, and the bar offers the edits or the file on disk. A Save once that version was shown writes
        // the edits over it.
        @Test func aFileWrittenBetweenSaveAndItsWriteIsntWrittenOver() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            // Written while the save's write waits, with a date of its own.
            let read = try #require(
                try URL(fileURLWithPath: a).resourceValues(forKeys: [.contentModificationDateKey])
                    .contentModificationDate)
            try "theirs\n".write(toFile: a, atomically: false, encoding: .utf8)
            try FileManager.default.setAttributes([.modificationDate: read.addingTimeInterval(60)], ofItemAtPath: a)
            held.releaseNext()

            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Couldn’t Save “a.swift”" })
            #expect(tab.frontAlert?.messageLabel?.stringValue == ViewerSaveError.changedOnDisk.errorDescription)
            #expect(await waitUntil { viewer.conflictShown == .changed })
            #expect(!viewer.isSaving && viewer.isDirty && viewer.textView.string == "1let a = 1\n")
            #expect(try onDisk(harness, "a.swift") == "theirs\n")
            try #require(tab.frontAlert?.buttons.first).performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })

            held.releaseAll()
            #expect(await ended(Task { await viewer.saveAndWait() }) == true)
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
            #expect(viewer.conflictShown == nil && !viewer.isDirty)
        }

        // Closing a tab whose viewer is saving waits for the save, then closes it without a question.
        @Test func closingATabWaitsForItsSave() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            group.closeTab(tab)
            await drainMainQueue()
            #expect(group.tabs.count == 2 && tab.frontAlert == nil)
            held.releaseNext()
            #expect(await waitUntil { group.tabs.count == 1 })
            #expect(!group.tabs.contains { $0 === tab })
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
        }
        // Edits typed while the leave question's own Save runs are asked about in turn once it ends, never let go
        // with the file: Don't Save then drops only them, the file keeping what the Save wrote.
        @Test func editsTypedDuringTheQuestionsSaveAreAskedAbout() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            type("1", in: viewer)
            let closing = Task { await tab.closeViewer(in: pane) }
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            #expect(await waitUntil { held.started == 1 })
            type("2", in: viewer)
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            #expect(pane.viewer === viewer && viewer.isDirty)
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
            try #require(tab.frontAlert?.buttons.first { $0.title == "Don\u{2019}t Save" }).performClick(nil)
            #expect(await ended(closing) == true)
            #expect(pane.viewer == nil)
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
        }

        // A quit or a tab or window closing, waiting for one pane's save, asks too about the other pane's file edited
        // meanwhile.
        @Test func aQuitWaitingForASaveAsksAboutAFileEditedMeanwhile() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let b = real(harness, "b.json")
            tab.openFileInOtherPane(DiskPath(b))
            #expect(await waitUntil { tab.otherPane?.viewer?.path.map { samePath($0, b) } == true })
            let other = try #require(tab.otherPane?.viewer)
            #expect(await waitUntil { other.isText })
            other.writeFile = { try held.write($0, $1, $2.string, $3, $4) }

            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            // The loop quit and closing a window or a tab share (`confirmLeaving`), through a tab's own: quit's own
            // (`confirmUnsavedFiles`) brings a window forward, which a windowless test doesn't.
            let quitting = Task { await tab.confirmLeavingViewers() }
            await drainMainQueue()
            other.setEditing(true)
            other.textView.insertText("2", replacementRange: NSRange(location: 0, length: 0))
            #expect(other.isDirty)
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “b.json”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await ended(quitting) == false, "Cancel keeps the app open")
            #expect(other.isDirty && !viewer.isDirty)
        }
        // A file asked about already and dropped, edited again while a quit waits for another pane's save, is asked
        // about again.
        @Test func aQuitAsksAgainAboutAFileEditedAgainWhileItWaited() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let b = real(harness, "b.json")
            tab.openFileInOtherPane(DiskPath(b))
            #expect(await waitUntil { tab.otherPane?.viewer?.path.map { samePath($0, b) } == true })
            let other = try #require(tab.otherPane?.viewer)
            #expect(await waitUntil { other.isText })
            other.writeFile = { try held.write($0, $1, $2.string, $3, $4) }
            other.setEditing(true)
            other.textView.insertText("2", replacementRange: NSRange(location: 0, length: 0))
            other.save()
            #expect(await waitUntil { held.started == 1 })
            type("1", in: viewer)

            // The loop quit and closing a window or a tab share (`confirmLeaving`), through a tab's own: quit's own
            // (`confirmUnsavedFiles`) brings a window forward, which a windowless test doesn't.
            let quitting = Task { await tab.confirmLeavingViewers() }
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Don\u{2019}t Save" }).performClick(nil)
            #expect(await waitUntil { !viewer.isDirty && tab.frontAlert == nil })
            // Waiting for the other pane's save, a.swift is edited again.
            await drainMainQueue()
            type("3", in: viewer)
            held.releaseNext()
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await ended(quitting) == false)
            #expect(viewer.isDirty && !other.isDirty)
            #expect(try onDisk(harness, "b.json") == "2{\"b\": 2}\n")
        }
        // A file deleted while the leave question is open isn't put back by its Save: the question is asked again,
        // saying the file went, and its Save puts it back where it was.
        @Test func aFileGoneWhileTheQuestionIsOpenIsAskedAboutBeforeItIsPutBack() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            defer { Task { await harness.close() } }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            type("1", in: viewer)
            let closing = Task { await tab.closeViewer(in: pane) }
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            try FileManager.default.removeItem(atPath: a)
            #expect(await waitUntil { viewer.gone == .missing })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            let asked = "\u{201C}a.swift\u{201D} is no longer there. Save your changes where it was?"
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == asked })
            #expect(!FileManager.default.fileExists(atPath: a), "nothing is put back before the answer")
            #expect(held.started == 0)
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            #expect(await ended(closing) == true)
            #expect(try String(contentsOfFile: a, encoding: .utf8) == "1let a = 1\n")
            #expect(pane.viewer == nil)
        }
        // A file another app writes while the leave question is open isn't written over by that question's Save: the
        // version on disk isn't the one it asked about, so the file stays, with the bar that offers the edits or the
        // file on disk.
        @Test func aFileWrittenWhileTheQuestionIsOpenStaysWithTheBar() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            defer { Task { await harness.close() } }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            type("1", in: viewer)
            let closing = Task { await tab.closeViewer(in: pane) }
            let question = "Save changes to \u{201C}a.swift\u{201D}?"
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == question })
            try "theirs\n".write(toFile: a, atomically: true, encoding: .utf8)
            #expect(await waitUntil { viewer.conflictShown == .changed })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            #expect(await ended(closing) == false)
            #expect(held.started == 0)
            #expect(try String(contentsOfFile: a, encoding: .utf8) == "theirs\n")
            #expect(pane.viewer === viewer && viewer.isDirty && viewer.conflictShown == .changed)
        }
        // While one pane's Viewer view waits for its save before leaving its file, the other pane's asks about its own
        // edits as its selection moves, not held up by this one.
        @Test func onePanesSaveHoldsUpNoQuestionOfTheOtherPane() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            let b = real(harness, "b.json")
            tab.openFileInOtherPane(DiskPath(b))
            #expect(await waitUntil { tab.otherPane?.viewer?.path.map { samePath($0, b) } == true })
            let otherPane = try #require(tab.otherPane)
            let other = try #require(otherPane.viewer)
            #expect(await waitUntil { other.isText })
            other.setEditing(true)
            other.textView.insertText("2", replacementRange: NSRange(location: 0, length: 0))

            // This pane's selection moves off its file during its save: it waits.
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.started == 1 })
            pane.content.select(paths: [DiskPath(b)])
            await drainMainQueue()
            #expect((viewer.path?.string ?? "") == a && tab.frontAlert == nil)

            // The other pane's selection moves off its edited file meanwhile: asked about at once.
            otherPane.content.select(paths: [DiskPath(a)])
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “b.json”?" })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })
            #expect(other.isDirty && other.path.map { samePath($0, b) } == true)

            held.releaseNext()
            #expect(await waitUntil { viewer.path.map { samePath($0, b) } == true })
            #expect(try onDisk(harness, "a.swift") == "1let a = 1\n")
        }
        // One question about edits at a time in a window: the other pane's file, asked to be left while this one's
        // question is open, stays on screen with its edits rather than putting a second question over the first.
        @Test func theOtherPanesQuestionWaitsForNoneOpenInItsWindow() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            defer { Task { await harness.close() } }
            let (tab, pane, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            let b = real(harness, "b.json")
            tab.openFileInOtherPane(DiskPath(b))
            #expect(await waitUntil { tab.otherPane?.viewer?.path.map { samePath($0, b) } == true })
            let otherPane = try #require(tab.otherPane)
            let other = try #require(otherPane.viewer)
            #expect(await waitUntil { other.isText })
            other.setEditing(true)
            other.textView.insertText("2", replacementRange: NSRange(location: 0, length: 0))
            type("1", in: viewer)

            let closing = Task { await tab.closeViewer(in: pane) }
            #expect(await waitUntil { tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?" })
            otherPane.content.select(paths: [DiskPath(a)])
            await drainMainQueue()
            #expect(tab.frontAlert?.titleLabel.stringValue == "Save changes to “a.swift”?")
            #expect(other.isDirty && other.path.map { samePath($0, b) } == true)
            #expect(await waitUntil { otherPane.content.selection.paths == [DiskPath(b)] })

            try #require(tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await ended(closing) == false)
            #expect(tab.frontAlert == nil && viewer.isDirty && other.isDirty)
        }

        /// The bar's Use Their Version, pressed as a click would.
        private func useTheirVersion(in viewer: ViewerController) throws {
            func button(in view: NSView) -> NSButton? {
                if let button = view as? NSButton, button.title == "Use Their Version", !button.isHidden {
                    return button
                }
                return view.subviews.lazy.compactMap(button(in:)).first
            }
            try #require(button(in: viewer.view)).performClick(nil)
        }

        // Revert to Saved chosen in Read puts the file's text on screen, as one change Undo takes back: the edits it
        // let go never come back by a key typed in Edit and saved over the file.
        @Test func revertToSavedInReadShowsTheFileAndSavesNoEditItLetGo() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            defer { Task { await harness.close() } }
            let (_, _, viewer) = try await editing(harness, through: held)
            #expect(try colorsAreThoseOfTheTextAnew(viewer), "colored as shown")
            type("X", in: viewer)
            viewer.setEditing(false)
            #expect(viewer.isDirty && !viewer.isEditing)

            viewer.revertToSaved()
            #expect(await waitUntil { !viewer.isDirty })
            #expect(viewer.textView.string == "let a = 1\n")
            #expect(!viewer.isEditing && !viewer.textView.isEditable, "still in Read")
            #expect(try colorsAreThoseOfTheTextAnew(viewer))

            try await undoRedoThenTypeAndSave(viewer, harness, edited: "Xlet a = 1\n", file: "let a = 1\n")
        }

        // Use Their Version chosen in Read, over edits another app changed the file under, does the same with the
        // other app's version.
        @Test func useTheirVersionInReadShowsTheirsAndSavesNoEditItLetGo() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            defer { Task { await harness.close() } }
            let (_, _, viewer) = try await editing(harness, through: held)
            type("X", in: viewer)
            viewer.setEditing(false)
            try "let a = 2\n".write(toFile: real(harness, "a.swift"), atomically: true, encoding: .utf8)
            #expect(await waitUntil { viewer.conflictShown == .changed })

            try useTheirVersion(in: viewer)
            #expect(await waitUntil { !viewer.isDirty })
            #expect(viewer.textView.string == "let a = 2\n")
            #expect(viewer.conflictShown == nil)
            #expect(!viewer.isEditing && !viewer.textView.isEditable, "still in Read")
            #expect(try colorsAreThoseOfTheTextAnew(viewer))

            try await undoRedoThenTypeAndSave(viewer, harness, edited: "Xlet a = 1\n", file: "let a = 2\n")
        }

        /// In Edit after the file's text was put in place of `edited`: Undo brings the edits back, Redo the file's
        /// text, and a key typed then saved writes `file` with that key alone.
        private func undoRedoThenTypeAndSave(
            _ viewer: ViewerController, _ harness: ExplorerHarness, edited: String, file: String
        ) async throws {
            viewer.setEditing(true)
            let undo = try #require(viewer.textView.undoManager)
            #expect(undo.canUndo)
            undo.undo()
            #expect(viewer.textView.string == edited && viewer.isDirty)
            #expect(try colorsAreThoseOfTheTextAnew(viewer))
            undo.redo()
            #expect(viewer.textView.string == file && !viewer.isDirty)
            #expect(try colorsAreThoseOfTheTextAnew(viewer))

            type("k", in: viewer)
            #expect(try colorsAreThoseOfTheTextAnew(viewer))
            #expect(await ended(Task { await viewer.saveAndWait() }) == true)
            #expect(try onDisk(harness, "a.swift") == "k" + file)
        }

        /// The text's colors, in and around the view, are those of the same text colored anew, as Swift.
        private func colorsAreThoseOfTheTextAnew(_ viewer: ViewerController) throws -> Bool {
            let difference = try ColorsAnew.firstDifference(
                in: viewer.textView, language: TextLanguage.detect(fileName: "a.swift"), theme: viewer.currentTheme)
            if let difference { Issue.record(Comment(rawValue: difference)) }
            return difference == nil
        }

        // In Markdown's Preview, Revert to Saved and Use Their Version show the text they put back, not the edits.
        @Test func revertAndUseTheirVersionDrawThePreviewAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# Saved\n".write(to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(notes)) != nil })
            let pane = tab.activePane
            pane.content.select(paths: [DiskPath(notes)])
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.isText && viewer.previewText.string.contains("Saved") })
            func previewShows(_ text: String) async -> Bool {
                await waitUntil { viewer.previewText.string.trimmingCharacters(in: .whitespacesAndNewlines) == text }
            }

            viewer.setEditing(true)
            type("Mine ", in: viewer)
            viewer.setEditing(false)
            #expect(await previewShows("Mine # Saved"))
            viewer.revertToSaved()
            #expect(await previewShows("Saved"))
            #expect(!viewer.isDirty)

            viewer.setEditing(true)
            type("Mine ", in: viewer)
            viewer.setEditing(false)
            #expect(await previewShows("Mine # Saved"))
            try "# Theirs\n".write(toFile: notes, atomically: true, encoding: .utf8)
            #expect(await waitUntil { viewer.conflictShown == .changed })
            try useTheirVersion(in: viewer)
            #expect(await previewShows("Theirs"))
            #expect(!viewer.isDirty && viewer.textView.string == "# Theirs\n")
        }

        // Another app renames the file while it is being saved, after the save wrote it: the file's watch, held back
        // while the save runs, looks once it ends, and finds the file by what it is under its new name, saved, with no
        // second file under the old one and no bar saying another app changed it.
        @Test func aRenameByAnotherAppDuringASaveIsFollowedOnceTheSaveEnds() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites(writesFirst: true)
            let watch = FakeViewerWatch()
            defer {
                held.releaseAll()
                Task { await harness.close() }
            }
            let (_, _, viewer) = try await editing(harness, through: held, watch: watch)
            let a = real(harness, "a.swift")
            let c = real(harness, "b.json").replacingOccurrences(of: "b.json", with: "c.swift")
            type("1", in: viewer)
            viewer.save()
            #expect(await waitUntil { held.written == 1 })
            try FileManager.default.moveItem(atPath: a, toPath: c)
            watch.notify("a.swift")
            watch.notify("c.swift")
            #expect(
                viewer.isSaving && (viewer.path?.string ?? "") == a && viewer.diskChecksInFlight == 0,
                "nothing asked meanwhile")
            held.releaseNext()
            #expect(await waitUntil { (viewer.path?.string ?? "") == c }, "shows \(viewer.path ?? "nothing")")
            #expect(await waitUntil { viewer.diskChecksInFlight == 0 })
            await drainMainQueue()
            #expect(!viewer.isSaving && !viewer.isDirty && viewer.gone == nil && viewer.conflictShown == nil)
            #expect(try String(contentsOfFile: c, encoding: .utf8) == "1let a = 1\n")
            #expect(!FileManager.default.fileExists(atPath: a), "no second file under the old name")
        }

        // Use Their Version reads the file again off the main thread. The next file, opened while that read is held
        // (Don't Save asked as the arrow steps on), keeps its own text once the read ends: the read was the file
        // before's, and is let go.
        @Test func useTheirVersionReadAfterTheNextFileOpenedIsLetGo() async throws {
            let harness = try ExplorerHarness.windowless()
            let held = HeldWrites()
            held.releaseAll()
            let reads = HeldReads()
            defer {
                reads.open()
                Task { await harness.close() }
            }
            let (tab, _, viewer) = try await editing(harness, through: held)
            let a = real(harness, "a.swift")
            let b = real(harness, "b.json")
            type("X", in: viewer)
            try "let a = 2\n".write(toFile: a, atomically: true, encoding: .utf8)
            #expect(await waitUntil { viewer.conflictShown == .changed })
            let read = viewer.readFile
            // Read first, then held, and given back on the main actor: the viewer goes on with it in the same turn that
            // notes it was given back, so once that is seen, what the viewer did with it is done.
            let givenBack = Ended<Bool>()
            viewer.readFile = { @MainActor path in
                let file = await read(path)
                guard path == DiskPath(a) else { return file }
                await reads.wait()
                givenBack.value = true
                return file
            }

            try useTheirVersion(in: viewer)
            #expect(await waitUntil { reads.held == 1 })
            #expect(viewer.isDirty && viewer.textView.string == "Xlet a = 1\n")
            #expect(tab.stepFile(by: 1))
            #expect(await waitUntil { tab.frontAlert != nil })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Don\u{2019}t Save" }).performClick(nil)
            #expect(await waitUntil { (viewer.path?.string ?? "") == b && viewer.textView.string == "{\"b\": 2}\n" })

            reads.open()
            #expect(await waitUntil { givenBack.value == true })
            await drainMainQueue()
            #expect((viewer.path?.string ?? "") == b && viewer.textView.string == "{\"b\": 2}\n" && !viewer.isDirty)
            #expect(viewer.conflictShown == nil)
            #expect(try onDisk(harness, "a.swift") == "let a = 2\n")
            #expect(try onDisk(harness, "b.json") == "{\"b\": 2}\n")
        }
    }
}
