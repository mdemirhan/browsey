// One explorer window's side of the file operations, driven as the coordinator drives it (its own operations' progress,
// other windows' broadcasts, hand-overs)
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit
@testable import BrowseyOperations

/// A write service whose events the test sends.
private final class StubWriteService: CoordinatorWriteService, @unchecked Sendable {
    private var subscribers: [@Sendable (CopyPasteProgressEvent) -> Void] = []
    private var sequence = 0

    func emit(_ event: CopyPasteProgressEvent) {
        for subscriber in subscribers { subscriber(event) }
    }

    func subscribe(_ listener: @escaping @Sendable (CopyPasteProgressEvent) -> Void) -> @Sendable () -> Void {
        subscribers.append(listener)
        return {}
    }

    /// A report with nothing in the way.
    func analyze(_ request: CopyPasteAnalysisRequest, signal: StopSignal) async throws -> CopyPasteAnalysisReport {
        CopyPasteAnalysisReport(
            analysisId: "analysis-1", mode: request.mode, sourcePaths: request.sourcePaths,
            destinationDirectoryPath: request.destinationDirectoryPath, nodes: [], issues: [],
            summary: CopyPasteAnalysisSummary(
                topLevelItemCount: 0, totalNodeCount: 0, totalBytes: 0, fileConflictCount: 0,
                directoryConflictCount: 0, mismatchConflictCount: 0), cutSourcePaths: request.cutSourcePaths)
    }

    func startCopyPaste(
        report: CopyPasteAnalysisReport, policy: CopyPastePolicy, overrides: [CopyPasteNodeOverride]?
    ) throws -> CopyPasteOperationHandle {
        sequence += 1
        return CopyPasteOperationHandle(operationId: "copy-op-\(sequence)", status: .queued)
    }

    func resolveRuntimeConflict(
        _ operationId: String, conflictId: String, action: CopyPasteChoice, applyToRemaining: Bool
    ) -> Bool { true }

    func cancelOperation(_ operationId: String) -> Bool { true }
}

/// An explorer window as the session sees it.
@MainActor
private final class FakeHost: WriteSessionHost {
    var isClosed = false
    var activeTabID: Int? = 1
    var currentPath: DiskPath? = "/Users/demo/Folder"
    var selectedPaths: [DiskPath] = []
    var isSearching = false
    var selectedTreePath: DiskPath?
    /// A tab with two panes: which one is active, and each one's folder and selection. Nil for one pane.
    var activePaneID: Int?
    var panes: [WritePaneSelection]?
    private(set) var refreshes: [WriteEndRefresh] = []
    private(set) var followed: [[PathMove]] = []

    var paneSelections: [WritePaneSelection] {
        panes ?? [WritePaneSelection(paneID: nil, directoryPath: currentPath, paths: selectedPaths)]
    }

    /// The pane `id` becomes the active one: the tab's folder and selection are its own.
    func activate(_ id: Int) {
        guard let pane = panes?.first(where: { $0.paneID == id }) else { return }
        activePaneID = id
        currentPath = pane.directoryPath
        selectedPaths = pane.paths
    }

    func applyWriteEnd(_ refresh: WriteEndRefresh) { refreshes.append(refresh) }
    func followMovesOnScreen(_ moves: [PathMove]) { followed.append(moves) }
    func writeLockChanged() {}
}

@MainActor
private struct Fixture {
    let service = StubWriteService()
    let coordinator: WriteCoordinator
    let host = FakeHost()
    let session: ExplorerWriteSession
    let clipboard = SharedClipboard()
    var shown: [(String, String)] { shownBox.value }
    private let shownBox = Box()
    var events: [WindowWriteEvent] { eventsBox.events }
    private let eventsBox: Events
    let observation: ExplorerWindowObservation

    final class Box {
        var value: [(String, String)] = []
    }

    final class Events {
        var events: [WindowWriteEvent] = []
    }

    /// Keeps the other windows open (a session holds its window weakly).
    final class Hosts {
        var hosts: [FakeHost] = []
    }

    private let otherHosts = Hosts()

    final class SessionBox {
        weak var session: ExplorerWriteSession?
    }

    init(
        successor: (@MainActor () -> (any WriteOperationWindow)?)? = nil,
        fileSystem: any UndoFileSystem = NativeWriteFileSystem()
    ) {
        let boxed = Events()
        let listener = SessionBox()
        coordinator = WriteCoordinator(
            writeService: service, fileSystem: fileSystem,
            options: WriteCoordinatorOptions(
                // This window hears every other window's operation.
                broadcastProgress: { event, owner in
                    if let session = listener.session, owner !== session { session.otherWindowProgress(event) }
                }, successorOf: { _ in successor?() }))
        session = ExplorerWriteSession(coordinator: coordinator, host: host, clipboard: clipboard)
        listener.session = session
        observation = session.observe { boxed.events.append($0) }
        eventsBox = boxed
    }

    /// Another window starts a paste, which runs in the coordinator; this window hears it is running.
    func otherWindowPastes() async throws -> (ExplorerWriteSession, String) {
        let otherHost = FakeHost()
        otherHosts.hosts.append(otherHost)
        let other = ExplorerWriteSession(coordinator: coordinator, host: otherHost, clipboard: nil)
        let report = try await coordinator.analyze(
            CopyPasteAnalysisRequest(mode: .copy, sourcePaths: ["/Users/demo/a.txt"], destinationDirectoryPath: "/x"),
            window: other, signal: StopSignal())
        let handle = try coordinator.startCopyPaste(
            CopyPasteStart(report: report, policy: WindowWriteActions.safePolicy), window: other)
        service.emit(pasteEvent(handle.operationId, .running))
        return (other, handle.operationId)
    }

    var actions: WindowWriteActions {
        var dialogs = WriteDialogs()
        let box = shownBox
        dialogs.show = { title, message, _ in box.value.append((title, message)) }
        return WindowWriteActions(session: session, tab: nil, dialogs: dialogs)
    }
}

/// Another window's copy (`otherWindowsCopy`).
private func otherWindowsCopy(_ status: WriteOperationStatus, items: [WriteOperationItem] = []) -> WriteOperationEvent {
    WriteOperationEvent(
        operationId: "other-op", action: .copyTo, status: status, totalItemCount: 1,
        currentSourcePath: "/Users/demo/elsewhere.txt",
        result: status.isTerminal
            ? LocalWriteResults.result(
                operationId: "other-op", action: .paste, targetPath: "/Users/demo/Folder",
                startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 1),
                totalItemCount: items.count, completedItemCount: items.filter { $0.status == .completed }.count,
                items: items, status: status, error: nil) : nil)
}

private func pasteEvent(_ operationId: String, _ status: CopyPasteOperationStatus) -> CopyPasteProgressEvent {
    CopyPasteProgressEvent(
        operationId: operationId, analysisId: "analysis-1", mode: .copy, status: status, completedItemCount: 0,
        totalItemCount: 1, completedByteCount: 0, totalBytes: nil, currentSourcePath: nil, currentDestinationPath: nil,
        runtimeConflict: nil,
        result: status.isTerminal
            ? CopyPasteOperationResult(
                operationId: operationId, mode: .copy, status: status, destinationDirectoryPath: "/x",
                startedAt: Date(), finishedAt: Date(),
                summary: CopyPasteOperationSummary(
                    topLevelItemCount: 1, totalItemCount: 1, completedItemCount: 0, failedItemCount: 0,
                    skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                items: [], error: nil) : nil)
}

/// The end of a paste this window started, as the write service tells it: each item of `items` with how it went
/// and, in a paste of copied and cut items, what it was to do.
private func pasteEnded(
    _ operationId: String, mode: BrowseyOperations.CopyPasteMode,
    _ items: [(name: String, status: CopyPasteItemResult.Status, mode: BrowseyOperations.CopyPasteMode?)]
) -> CopyPasteProgressEvent {
    let completed = items.filter { $0.status == .completed }.count
    let failed = items.filter { $0.status == .failed }.count
    let status: CopyPasteOperationStatus = failed == 0 ? .completed : completed == 0 ? .failed : .partial
    return CopyPasteProgressEvent(
        operationId: operationId, analysisId: "analysis-1", mode: mode, status: status,
        completedItemCount: completed, totalItemCount: items.count, completedByteCount: 0, totalBytes: nil,
        currentSourcePath: nil, currentDestinationPath: nil, runtimeConflict: nil,
        result: CopyPasteOperationResult(
            operationId: operationId, mode: mode, status: status, destinationDirectoryPath: "/Users/demo/Folder",
            startedAt: Date(), finishedAt: Date(),
            summary: CopyPasteOperationSummary(
                topLevelItemCount: items.count, totalItemCount: items.count, completedItemCount: completed,
                failedItemCount: failed, skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0,
                totalBytes: nil),
            items: items.map {
                CopyPasteItemResult(
                    sourcePath: "/Users/demo/\($0.name)", destinationPath: "/Users/demo/Folder/\($0.name)",
                    sourceKind: .file, status: $0.status, error: $0.status == .failed ? "The disk is full." : nil,
                    mode: $0.mode)
            }, error: nil))
}

private let arrived = WriteOperationItem(
    sourcePath: "/Users/demo/elsewhere.txt", destinationPath: "/Users/demo/Folder/elsewhere.txt", status: .completed)

private let gatheredAt = "2026-10-08T10:00:00.000Z"

/// `copied.txt` copied, then `elsewhere.txt` and `locked.txt` added to move: a clipboard built with Add, which a Copy
/// or Cut that replaces it keeps to be put back.
private func gathered() -> CopyPasteClipboard {
    let copied = ClipboardRules.set(.copy, ["/Users/demo/copied.txt"], capturedAt: gatheredAt)
    return ClipboardRules.applyAdd(
        ClipboardRules.planAdd(copied, .cut, ["/Users/demo/elsewhere.txt", "/Users/demo/locked.txt"]), to: copied,
        stamp: "2026-10-08T10:00:05.000Z"
    ).clipboard
}

/// The end of a paste of `gathered()`: `copied.txt` copied and `elsewhere.txt` moved, and `locked.txt` moved too or
/// failed.
private func gatheredPasteEnded(lockedMoved: Bool) -> WriteOperationEvent {
    let copied = WriteOperationItem(
        sourcePath: "/Users/demo/copied.txt", destinationPath: "/Users/demo/Folder/copied.txt", status: .completed,
        mode: .copy)
    var moved = arrived
    moved.mode = .cut
    let locked = WriteOperationItem(
        sourcePath: "/Users/demo/locked.txt", destinationPath: "/Users/demo/Folder/locked.txt",
        status: lockedMoved ? .completed : .failed, error: lockedMoved ? nil : "The disk is full.", mode: .cut)
    var ended = otherWindowsCopy(lockedMoved ? .completed : .partial, items: [copied, moved, locked])
    ended.action = .paste
    ended.result?.mode = .copy
    return ended
}

@MainActor
@Suite struct ExplorerWriteSessionTests {
    // Its end arrives before the start request returns: it is finished when the window hears the handle.
    @Test func finishesANewFolderWhoseCompletionArrivesBeforeItsStartRequestReturns() async throws {
        let fixture = Fixture()
        let session = fixture.session
        let made = "/Users/demo/Folder/untitled folder 2"
        session.pendingInlineRenamePath = "/Users/demo/Folder/untitled folder"
        session.applyCard(
            WriteOperationCardState(
                action: .newFolder, stage: .starting, targetPath: "/Users/demo/Folder", totalItemCount: 1))
        let result = LocalWriteResults.result(
            operationId: "folder-op", action: .newFolder, targetPath: DiskPath(made),
            startedAt: Date(timeIntervalSince1970: 0),
            finishedAt: Date(timeIntervalSince1970: 1), totalItemCount: 1, completedItemCount: 1,
            items: [WriteOperationItem(sourcePath: nil, destinationPath: DiskPath(made), status: .completed)],
            status: .completed,
            error: nil)
        let operationId = await session.early.whileStarting {
            session.handleProgress(
                WriteOperationEvent(
                    operationId: "folder-op", action: .newFolder, status: .completed, totalItemCount: 1,
                    result: result))
            return "folder-op"
        }
        #expect(session.card != nil)
        session.adoptWriteOperation(operationId)
        #expect(await waitUntil { session.card == nil })
        #expect(!session.isWriteLocked)
        #expect(session.activeOperationId == nil)
        // The one actually made is the one renamed, and it is selected.
        #expect(session.pendingInlineRenamePath == DiskPath(made))
        #expect(fixture.host.refreshes.last?.selecting == [DiskPath(made)])
        // The next New Folder isn't refused.
        #expect(!fixture.actions.refuseWhileBusy(.operation(.newFolder)))
        #expect(fixture.shown.isEmpty)
    }

    // What it said before its id was known is played back a moment later; should it end before then, its earlier
    // events aren't taken for another window's operation, which would hold this window.
    @Test func leavesTheWindowFreeWhenItsOwnOperationEndsBeforeItsEarlyEventsArePlayedBack() async throws {
        let fixture = Fixture()
        let session = fixture.session
        let made = "/Users/demo/Folder/untitled folder"
        session.applyCard(
            WriteOperationCardState(
                action: .newFolder, stage: .starting, targetPath: "/Users/demo/Folder", totalItemCount: 1))
        let operationId = await session.early.whileStarting {
            session.handleProgress(
                WriteOperationEvent(operationId: "folder-op", action: .newFolder, status: .queued, totalItemCount: 1))
            return "folder-op"
        }
        session.adoptWriteOperation(operationId)
        // Its end comes before the playback, which is waiting on the main queue.
        session.handleProgress(
            WriteOperationEvent(
                operationId: "folder-op", action: .newFolder, status: .completed, totalItemCount: 1,
                result: LocalWriteResults.result(
                    operationId: "folder-op", action: .newFolder, targetPath: DiskPath(made),
                    startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 1),
                    totalItemCount: 1, completedItemCount: 1,
                    items: [WriteOperationItem(sourcePath: nil, destinationPath: DiskPath(made), status: .completed)],
                    status: .completed, error: nil)))
        #expect(session.activeOperationId == nil)

        // The playback has run once the main queue has gone past it.
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }

        #expect(session.foreign == nil)
        #expect(!session.isWriteLocked)
        #expect(!fixture.actions.refuseWhileBusy(.operation(.newFolder)))
        #expect(fixture.shown.isEmpty)
    }

    @Test func keepsThisWindowFromStartingAnotherUntilItEnds() async throws {
        let fixture = Fixture()
        let (_, operationId) = try await fixture.otherWindowPastes()
        // Its card is in the window that started it, not here.
        #expect(fixture.session.card == nil)
        #expect(fixture.session.foreign?.operationId == operationId)

        #expect(fixture.actions.refuseWhileBusy(.operation(.trash)))
        #expect(fixture.shown.map(\.0) == ["Couldn’t Move to Trash"])
        #expect(
            fixture.shown.map(\.1) == ["Browsey is still working on other items. Try again when it has finished."])
        #expect(fixture.session.isWriteLocked)

        fixture.service.emit(pasteEvent(operationId, .completed))
        #expect(!fixture.session.isWriteLocked)
        #expect(!fixture.actions.refuseWhileBusy(.operation(.trash)))
        await fixture.coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func letsGoOfItWhenItMissedItsEndAndSaysNothingRan() {
        let fixture = Fixture()
        fixture.session.otherWindowProgress(otherWindowsCopy(.running))
        // It ended, but the message saying so never reached this window: the coordinator runs nothing.
        #expect(fixture.coordinator.activeOperationId == nil)

        // The press lets go of it, and starts nothing; no notice is shown.
        #expect(fixture.actions.refuseWhileBusy(.operation(.trash)))
        #expect(fixture.shown.isEmpty)
        #expect(!fixture.session.isWriteLocked)

        // The next press goes ahead.
        #expect(!fixture.actions.refuseWhileBusy(.operation(.trash)))
    }

    @Test func letsGoOfItWhenItMissedItsEndAsItComesToTheFront() {
        let fixture = Fixture()
        fixture.session.otherWindowProgress(otherWindowsCopy(.running))
        #expect(fixture.session.isWriteLocked)

        fixture.session.cameToFront()

        #expect(!fixture.session.isWriteLocked)
    }

    @Test func keepsRefusingWhileTheCoordinatorSaysItStillRuns() async throws {
        let fixture = Fixture()
        _ = try await fixture.otherWindowPastes()
        fixture.session.cameToFront()

        #expect(fixture.actions.refuseWhileBusy(.operation(.trash)))
        #expect(fixture.shown.map(\.0) == ["Couldn’t Move to Trash"])
        #expect(fixture.session.isWriteLocked)
        await fixture.coordinator.shutDown(maxWaitMs: 0)
    }

    // A folder made for Move To's "Create Folder and Move": its window closes while it is made, another window open, which
    // the operation goes to; the wait for it ends, as this window never hears its end.
    @Test func makingAFolderStopsWaitingWhenItsWindowCloses() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let disk = HeldMkdir()
        let successor = Fixture.SessionBox()
        let fixture = Fixture(successor: { successor.session }, fileSystem: disk)
        let otherHost = FakeHost()
        let other = ExplorerWriteSession(coordinator: fixture.coordinator, host: otherHost, clipboard: nil)
        successor.session = other
        let actions = fixture.actions
        final class Outcome {
            var value: WindowWriteActions.MadeFolder?
        }
        let outcome = Outcome()
        let making = Task { outcome.value = await actions.makeFolder(at: DiskPath(folder.path).appending("New")) }
        #expect(await waitUntil { disk.isHeld })

        fixture.coordinator.windowClosed(fixture.session)
        fixture.session.windowClosed()

        #expect(await waitUntil { outcome.value != nil })
        #expect(outcome.value == .cancelled)
        disk.release()
        await making.value
        await fixture.coordinator.shutDown(maxWaitMs: 1_000)
        withExtendedLifetime((other, otherHost)) {}
    }

    // A folder on a share that stopped answering: Stop on the card ends the wait and frees the write slot for every
    // window, while the disk's own call still waits.
    @Test func stopEndsANewFolderWhoseFirstLookWaitsOnItsDisk() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let disk = HeldMkdir(holdsStat: true)
        let fixture = Fixture(fileSystem: disk)
        let actions = fixture.actions
        final class Outcome {
            var value: WindowWriteActions.MadeFolder?
        }
        let outcome = Outcome()
        let making = Task { outcome.value = await actions.makeFolder(at: DiskPath(folder.path).appending("New")) }
        #expect(await waitUntil { disk.isHeld })
        #expect(throws: WriteCoordinatorError.busy) { try fixture.coordinator.ensureNoWriteOperationInFlight() }

        #expect(actions.cancel())

        #expect(await waitUntil { outcome.value != nil })
        #expect(outcome.value == .cancelled)
        #expect(fixture.session.card == nil)
        #expect(fixture.shown.isEmpty)
        try fixture.coordinator.ensureNoWriteOperationInFlight()
        disk.release()
        await making.value
        #expect(!FileManager.default.fileExists(atPath: folder.path + "/New"))
        await fixture.coordinator.shutDown(maxWaitMs: 1_000)
    }

    // While Finder empties the Trash, a write refused as busy says so: nothing in Browsey shows it running.
    @Test func aWriteRefusedWhileFinderEmptiesTheTrashSaysSo() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let fixture = Fixture()
        final class Finder {
            var finish: CheckedContinuation<Void, Never>?
        }
        let finder = Finder()
        let emptying = Task {
            await fixture.coordinator.emptyTrash {
                await withCheckedContinuation { finder.finish = $0 }
                return (true, nil)
            }
        }
        #expect(await waitUntil { finder.finish != nil })

        // In a dialog, and under a box's field (Move To, Make Alias In…) where a write is refused without one.
        #expect(
            await fixture.actions.makeFolder(at: DiskPath(folder.path).appending("New"))
                == .failed(WriteDialogs.emptyingTrashMessage))
        #expect(fixture.shown.last?.1 == "Finder is emptying the Trash. Try again when it has finished.")
        let again = await fixture.coordinator.emptyTrash { (true, nil) }
        #expect(again.error == "Finder is already emptying the Trash.")

        finder.finish?.resume()
        _ = await emptying.value
        await fixture.coordinator.shutDown(maxWaitMs: 1_000)
    }

    // A Move to Trash whose window closed while it was being checked: nothing listens for its end, which would never
    // come, so nothing keeps the window's session.
    @Test func aTrashWhoseWindowClosedAsItWasCheckedKeepsNothingOfTheWindow() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let file = DiskPath(folder.path).appending("a.txt")
        #expect(FileManager.default.createFile(atPath: file.string, contents: Data()))
        weak var weakSession: ExplorerWriteSession?
        do {
            let fixture = Fixture(fileSystem: HeldMkdir(refusesTrash: true))
            weakSession = fixture.session
            fixture.host.isClosed = true
            fixture.coordinator.windowClosed(fixture.session)
            fixture.session.windowClosed()
            _ = await fixture.actions.trash([file])
            await fixture.coordinator.shutDown(maxWaitMs: 1_000)
        }
        #expect(weakSession == nil)
    }

    // What stops listening as the window closes is let go then: a listener that holds the session and the tab (Delete
    // Immediately offered after a Trash) no longer keeps them for as long as the app runs.
    @Test func aListenerThatStopsAsTheWindowClosesIsLetGo() {
        let fixture = Fixture()
        final class Held {}
        final class Once {
            var token: ExplorerWindowObservation?
        }
        weak var weakHeld: Held?
        do {
            let held = Held()
            weakHeld = held
            let once = Once()
            let session = fixture.session
            once.token = session.observe { [once] event in
                withExtendedLifetime((held, session)) {}
                if event == .closed { once.token?.invalidate() }
            }
        }
        #expect(weakHeld != nil)
        fixture.session.windowClosed()
        #expect(weakHeld == nil)
    }

    @Test func takesItOverWhenItWasHandedOver() async throws {
        let successor = Fixture.SessionBox()
        let fixture = Fixture(successor: { successor.session })
        successor.session = fixture.session
        let (owner, _) = try await fixture.otherWindowPastes()
        #expect(fixture.session.isWriteLocked)

        fixture.coordinator.windowClosed(owner)

        #expect(fixture.session.activeOperationId == "copy-op-1")
        #expect(fixture.session.card?.stage == .running)
        // It is this window's now: it may stop it.
        #expect(fixture.actions.cancel())
        await fixture.coordinator.shutDown(maxWaitMs: 0)
    }

    /// What the paste moved leaves the clipboard; what it didn't get to move stays, still cut.
    @Test func showsHowItWentAndTakesWhatItMovedOffItsCutWhenItEndedBeforeTheWindowHeard() throws {
        let fixture = Fixture()
        fixture.clipboard.set(
            ClipboardRules.set(
                .cut, ["/Users/demo/elsewhere.txt", "/Users/demo/locked.txt"], capturedAt: "2026-10-08T10:00:00.000Z"),
            from: nil)
        let failed = WriteOperationItem(
            sourcePath: "/Users/demo/locked.txt", destinationPath: "/Users/demo/Folder/locked.txt", status: .failed,
            error: "The disk is full.")
        var ended = otherWindowsCopy(.partial, items: [arrived, failed])
        ended.action = .moveTo
        ended.result?.action = .moveTo
        ended.result?.mode = .cut

        fixture.session.receive(
            .adopted(
                WriteOperationAdoption(
                    operationId: "other-op", event: ended, clearsCutClipboard: "2026-10-08T10:00:00.000Z")))

        #expect(fixture.events.contains(.ended(ended, inTabOnScreen: false)))
        #expect(fixture.clipboard.contents.sourcePaths == ["/Users/demo/locked.txt"])
        #expect(fixture.clipboard.contents.mode == .cut)
    }

    /// A paste that copied some items and moved others used the clipboard up: the copied items leave with the moved
    /// ones.
    @Test func aPasteOfCopiedAndCutItemsUsesTheClipboardUp() throws {
        let fixture = Fixture()
        let capturedAt = "2026-10-08T10:00:00.000Z"
        let both = ClipboardRules.setMode(
            ClipboardRules.set(.copy, ["/Users/demo/copied.txt", "/Users/demo/elsewhere.txt"], capturedAt: capturedAt),
            ["/Users/demo/elsewhere.txt"], to: .cut, at: capturedAt)
        fixture.clipboard.set(both, from: nil)
        let copied = WriteOperationItem(
            sourcePath: "/Users/demo/copied.txt", destinationPath: "/Users/demo/Folder/copied.txt", status: .completed,
            mode: .copy)
        var moved = arrived
        moved.mode = .cut
        var ended = otherWindowsCopy(.completed, items: [copied, moved])
        ended.action = .paste
        ended.result?.mode = .copy

        fixture.session.receive(
            .adopted(WriteOperationAdoption(operationId: "other-op", event: ended, clearsCutClipboard: capturedAt)))

        #expect(fixture.clipboard.contents == .empty)
    }

    /// A Copy took the clipboard's place while its paste ran, and the clipboard, built with Add, is kept to be put
    /// back: the paste used it up there too. Put Back brings back only what the paste didn't get to, where it brought
    /// back the copied items and the moved ones, followed to where they had just been pasted and still to be moved.
    @Test func aPasteUsesUpItsClipboardKeptToBePutBack() throws {
        for lockedMoved in [false, true] {
            let fixture = Fixture()
            fixture.clipboard.set(gathered(), from: nil)
            let fresh = ClipboardRules.set(.copy, ["/Users/demo/new.txt"], capturedAt: "2026-10-08T10:01:00.000Z")
            #expect(fixture.clipboard.replace(with: fresh, from: nil) == gathered())
            // What is kept as the window hears of the end: it follows the write on it then.
            var keptAsTheWindowHeard: [String]?
            let clipboard = fixture.clipboard
            let observation = fixture.session.observe { event in
                if case .ended = event { keptAsTheWindowHeard = clipboard.previous?.sourcePaths.map(\.string) ?? [] }
            }

            fixture.session.receive(
                .adopted(
                    WriteOperationAdoption(
                        operationId: "other-op", event: gatheredPasteEnded(lockedMoved: lockedMoved),
                        clearsCutClipboard: gatheredAt)))
            withExtendedLifetime(observation) {}

            #expect(fixture.clipboard.contents == fresh)
            let left = lockedMoved ? [] : ["/Users/demo/locked.txt"]
            #expect(keptAsTheWindowHeard == left, "locked moved: \(lockedMoved)")
            #expect(
                (fixture.clipboard.previous?.sourcePaths ?? []).map(\.string) == left, "locked moved: \(lockedMoved)")
            if !lockedMoved {
                #expect(fixture.clipboard.previous?.mode == .cut)
                #expect(fixture.clipboard.previous?.capturedAt == gatheredAt)
            }
            // With nothing left of it there is nothing to put back.
            #expect(fixture.clipboard.putBack(from: nil) == !lockedMoved)
        }
    }

    /// A Copy made while a paste of a cut ran, the cut never added to: nothing is kept to be put back, and the new
    /// clipboard is not the paste's. The paste's end takes nothing off it, not even an item of it the paste moved:
    /// the window then follows that one to where it went, as after any write, and it stays copied.
    @Test func aClipboardMadeSinceThePasteStartedIsLeftAsItIs() throws {
        let fixture = Fixture()
        fixture.clipboard.set(
            ClipboardRules.set(.cut, ["/Users/demo/elsewhere.txt", "/Users/demo/locked.txt"], capturedAt: gatheredAt),
            from: nil)
        let fresh = ClipboardRules.set(
            .copy, ["/Users/demo/elsewhere.txt", "/Users/demo/new.txt"], capturedAt: "2026-10-08T10:01:00.000Z")
        #expect(fixture.clipboard.replace(with: fresh, from: nil) == nil)
        let locked = WriteOperationItem(
            sourcePath: "/Users/demo/locked.txt", destinationPath: "/Users/demo/Folder/locked.txt", status: .completed)
        var ended = otherWindowsCopy(.completed, items: [arrived, locked])
        ended.action = .moveTo
        ended.result?.action = .moveTo
        ended.result?.mode = .cut

        fixture.session.receive(
            .adopted(WriteOperationAdoption(operationId: "other-op", event: ended, clearsCutClipboard: gatheredAt)))

        #expect(fixture.clipboard.contents == fresh)
        #expect(fixture.clipboard.previous == nil)
        let result = try #require(ended.result)
        let followed = ClipboardRules.followThroughWrite(
            fixture.clipboard.contents,
            ClipboardWrite(action: result.action, mode: result.mode, items: result.items.map(\.effect)))
        #expect(followed.sourcePaths == ["/Users/demo/Folder/elsewhere.txt", "/Users/demo/new.txt"])
        #expect(followed.mode == .copy)
        #expect(followed.capturedAt == fresh.capturedAt)
    }

    /// Two clipboards made since the paste started, the first of them built with Add and so kept to be put back:
    /// neither is the paste's, and its end leaves both as they are.
    @Test func aClipboardKeptThatIsNotThePastesIsLeftAsItIs() throws {
        let fixture = Fixture()
        fixture.clipboard.set(
            ClipboardRules.set(.cut, ["/Users/demo/elsewhere.txt"], capturedAt: "2026-10-08T09:00:00.000Z"), from: nil)
        // While it is pasted: the items are gathered again, then a Copy replaces them.
        fixture.clipboard.replace(with: gathered(), from: nil)
        let fresh = ClipboardRules.set(.copy, ["/Users/demo/new.txt"], capturedAt: "2026-10-08T10:01:00.000Z")
        #expect(fixture.clipboard.replace(with: fresh, from: nil) == gathered())
        var ended = otherWindowsCopy(.completed, items: [arrived])
        ended.action = .moveTo
        ended.result?.action = .moveTo
        ended.result?.mode = .cut

        fixture.session.receive(
            .adopted(
                WriteOperationAdoption(
                    operationId: "other-op", event: ended, clearsCutClipboard: "2026-10-08T09:00:00.000Z")))

        #expect(fixture.clipboard.contents == fresh)
        #expect(fixture.clipboard.previous == gathered())
    }

    /// A paste started here of copied and cut items, which got to all but one: what it pasted, copied and moved,
    /// leaves the clipboard, and the one it didn't get to stays, still cut. Pasted again, that one moves and the
    /// clipboard is empty.
    @Test func aPasteOfBothStartedHereLeavesOnlyWhatItDidntGetTo() async throws {
        let fixture = Fixture()
        fixture.clipboard.set(gathered(), from: nil)
        let first = await fixture.actions.pasteFromClipboard(into: "/Users/demo/Folder")
        guard case .queued(let operationId) = first else {
            Issue.record("the paste didn't start: \(first)")
            return
        }
        fixture.service.emit(
            pasteEnded(
                operationId, mode: .copy,
                [("copied.txt", .completed, .copy), ("elsewhere.txt", .completed, .cut), ("locked.txt", .failed, .cut)]
            ))
        #expect(await waitUntil { fixture.session.card == nil })
        #expect(fixture.clipboard.contents.sourcePaths == ["/Users/demo/locked.txt"])
        #expect(fixture.clipboard.contents.mode == .cut)
        #expect(fixture.clipboard.contents.capturedAt == gatheredAt)

        let again = await fixture.actions.pasteFromClipboard(into: "/Users/demo/Folder")
        guard case .queued(let second) = again else {
            Issue.record("the second paste didn't start: \(again)")
            return
        }
        fixture.service.emit(pasteEnded(second, mode: .cut, [("locked.txt", .completed, nil)]))
        #expect(await waitUntil { fixture.clipboard.contents == .empty })
        await fixture.coordinator.shutDown(maxWaitMs: 0)
    }

    /// A paste started here of copied and cut items that moved none of them (the cut one failed) used nothing up:
    /// the clipboard stays whole, its copied item to be pasted again and its cut one to be tried again.
    @Test func aPasteOfBothStartedHereThatMovedNothingLeavesTheClipboardWhole() async throws {
        let fixture = Fixture()
        let both = ClipboardRules.setMode(
            ClipboardRules.set(.copy, ["/Users/demo/copied.txt", "/Users/demo/locked.txt"], capturedAt: gatheredAt),
            ["/Users/demo/locked.txt"], to: .cut, at: gatheredAt)
        fixture.clipboard.set(both, from: nil)
        let outcome = await fixture.actions.pasteFromClipboard(into: "/Users/demo/Folder")
        guard case .queued(let operationId) = outcome else {
            Issue.record("the paste didn't start: \(outcome)")
            return
        }
        fixture.service.emit(
            pasteEnded(operationId, mode: .copy, [("copied.txt", .completed, .copy), ("locked.txt", .failed, .cut)]))
        #expect(await waitUntil { fixture.session.card == nil })
        #expect(fixture.clipboard.contents == both)
        await fixture.coordinator.shutDown(maxWaitMs: 0)
    }

    @Test func takesAnOperationItHearsOfTwiceOnce() throws {
        let fixture = Fixture()
        var running = otherWindowsCopy(.running)
        running.action = .paste
        var ended = otherWindowsCopy(
            .failed,
            items: [
                WriteOperationItem(
                    sourcePath: "/Users/demo/elsewhere.txt", destinationPath: nil, status: .failed,
                    error: "The disk is full.")
            ])
        ended.action = .paste

        fixture.session.receive(.adopted(WriteOperationAdoption(operationId: "other-op", event: running)))
        #expect(fixture.session.card?.stage == .running)
        // Told again (asked after the message): taken once.
        fixture.session.receive(.adopted(WriteOperationAdoption(operationId: "other-op", event: ended)))
        #expect(!fixture.events.contains { if case .ended = $0 { true } else { false } })

        // Its end comes as any other progress does, and is shown once.
        fixture.session.receive(.progress(ended))
        #expect(fixture.events.filter { if case .ended = $0 { true } else { false } }.count == 1)
    }

    // A move at its end, writing its copies out and removing the originals: the mark comes from the write service's
    // event to the window's, and the card is at "finishing" until the next plain progress or the end.
    @Test func theCardIsAtFinishingWhileAMoveWritesOutAndRemovesTheOriginals() throws {
        let fixture = Fixture()
        var running = otherWindowsCopy(.running)
        running.action = .paste
        fixture.session.receive(.adopted(WriteOperationAdoption(operationId: "other-op", event: running)))
        #expect(fixture.session.card?.stage == .running)

        var atItsEnd = pasteEvent("other-op", .running)
        atItsEnd.finishing = true
        let event = WriteOperationEvent.of(atItsEnd, action: .paste)
        #expect(event.finishing && event.status == .running)
        fixture.session.receive(.progress(event))
        #expect(fixture.session.card?.stage == .finishing)
        #expect(!WriteOperationEvent.of(pasteEvent("other-op", .running), action: .paste).finishing)
    }

    @Test func showsItHereOnceThisWindowTakesItOverAndLeavesTheSelectionAlone() throws {
        let fixture = Fixture()
        fixture.session.otherWindowProgress(otherWindowsCopy(.running))
        fixture.host.selectedPaths = ["/Users/demo/Folder/keep.txt"]
        var running = otherWindowsCopy(.running)
        running.action = .paste

        fixture.session.receive(.adopted(WriteOperationAdoption(operationId: "other-op", event: running)))
        #expect(fixture.session.foreign == nil)
        #expect(fixture.session.card?.stage == .running)

        // The copy arrives in the folder on screen.
        fixture.session.receive(.progress(otherWindowsCopy(.completed, items: [arrived])))

        #expect(fixture.session.card == nil)
        // What it would have selected belonged to the window that started it.
        try #require(fixture.host.refreshes.count == 1)
        #expect(fixture.host.refreshes[0].path == "/Users/demo/Folder")
        #expect(fixture.host.refreshes[0].selecting == nil)
        // It is over: this window may start the next one.
        #expect(!fixture.session.isWriteLocked)
    }

    // An operation this window started leaves the selection alone when the person picked something
    // else while it ran, when results are on screen, and when it landed in another folder than the one on screen.
    @Test func leavesTheSelectionAloneWhenItWasPickedOrIsNotOnScreen() async throws {
        enum Meanwhile: CaseIterable { case nothing, picked, searching, elsewhere }
        for meanwhile in Meanwhile.allCases {
            let fixture = Fixture()
            fixture.host.selectedPaths = ["/Users/demo/Folder/keep.txt"]
            let report = try await fixture.coordinator.analyze(
                CopyPasteAnalysisRequest(
                    mode: .copy, sourcePaths: ["/Users/demo/elsewhere.txt"],
                    destinationDirectoryPath: "/Users/demo/Folder"), window: fixture.session, signal: StopSignal())
            fixture.session.applyCard(
                WriteOperationCardState(action: .paste, stage: .starting, targetPath: "/Users/demo/Folder"))
            let handle = try fixture.coordinator.startCopyPaste(
                CopyPasteStart(report: report, policy: WindowWriteActions.safePolicy), window: fixture.session)
            fixture.session.adoptWriteOperation(handle.operationId)
            switch meanwhile {
            case .nothing: break
            case .picked: fixture.host.selectedPaths = ["/Users/demo/Folder/other.txt"]
            case .searching: fixture.host.isSearching = true
            case .elsewhere: fixture.host.currentPath = "/Users/demo"
            }
            fixture.service.emit(
                CopyPasteProgressEvent(
                    operationId: handle.operationId, analysisId: "analysis-1", mode: .copy, status: .completed,
                    completedItemCount: 1, totalItemCount: 1, completedByteCount: 0, totalBytes: nil,
                    currentSourcePath: nil, currentDestinationPath: nil, runtimeConflict: nil,
                    result: CopyPasteOperationResult(
                        operationId: handle.operationId, mode: .copy, status: .completed,
                        destinationDirectoryPath: "/Users/demo/Folder", startedAt: Date(), finishedAt: Date(),
                        summary: CopyPasteOperationSummary(
                            topLevelItemCount: 1, totalItemCount: 1, completedItemCount: 1, failedItemCount: 0,
                            skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                        items: [
                            CopyPasteItemResult(
                                sourcePath: "/Users/demo/elsewhere.txt",
                                destinationPath: "/Users/demo/Folder/elsewhere.txt", sourceKind: .file,
                                status: .completed, error: nil)
                        ], error: nil)))
            let refresh = try #require(fixture.host.refreshes.last)
            #expect(refresh.selecting == (meanwhile == .nothing ? ["/Users/demo/Folder/elsewhere.txt"] : nil))
            await fixture.coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // The operation's progress shows whichever tab is in front; what arrived is selected only in the
    // tab it was started from.
    @Test func showsARunningOperationInEveryTabAndSelectsWhatArrivedOnlyWhereItStarted() async throws {
        for switchesTab in [true, false] {
            let fixture = Fixture()
            let started = Task {
                try await fixture.coordinator.analyze(
                    CopyPasteAnalysisRequest(
                        mode: .copy, sourcePaths: ["/Users/demo/source.txt"],
                        destinationDirectoryPath: "/Users/demo/Folder"), window: fixture.session, signal: StopSignal())
            }
            let report = try await started.value
            fixture.session.applyCard(
                WriteOperationCardState(action: .paste, stage: .starting, targetPath: "/Users/demo/Folder"))
            let handle = try fixture.coordinator.startCopyPaste(
                CopyPasteStart(report: report, policy: WindowWriteActions.safePolicy), window: fixture.session)
            fixture.session.adoptWriteOperation(handle.operationId)
            if switchesTab { fixture.host.activeTabID = 2 }
            #expect(fixture.session.card != nil)

            fixture.service.emit(
                CopyPasteProgressEvent(
                    operationId: handle.operationId, analysisId: "analysis-1", mode: .copy, status: .completed,
                    completedItemCount: 1, totalItemCount: 1, completedByteCount: 0, totalBytes: nil,
                    currentSourcePath: nil, currentDestinationPath: nil, runtimeConflict: nil,
                    result: CopyPasteOperationResult(
                        operationId: handle.operationId, mode: .copy, status: .completed,
                        destinationDirectoryPath: "/Users/demo/Folder", startedAt: Date(), finishedAt: Date(),
                        summary: CopyPasteOperationSummary(
                            topLevelItemCount: 1, totalItemCount: 1, completedItemCount: 1, failedItemCount: 0,
                            skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                        items: [
                            CopyPasteItemResult(
                                sourcePath: "/Users/demo/source.txt", destinationPath: "/Users/demo/Folder/source.txt",
                                sourceKind: .file, status: .completed, error: nil)
                        ], error: nil)))

            #expect(fixture.session.card == nil)
            let refresh = try #require(fixture.host.refreshes.last)
            #expect(refresh.path == "/Users/demo/Folder")
            #expect(refresh.selecting == (switchesTab ? nil : ["/Users/demo/Folder/source.txt"]))
            await fixture.coordinator.shutDown(maxWaitMs: 0)
        }
    }

    // A copy to the other pane takes a while, and the other pane becomes the active one meanwhile. What the copy
    // made is selected there, unless something was picked in that pane since the copy started.
    @Test func whatAWriteMadeIsNotSelectedOverAPickMadeInThePaneThatBecameActiveMeanwhile() {
        let source = "/Users/demo/Folder/a.txt"
        let made = "/Users/demo/Other/a.txt"
        for picks in [false, true] {
            let fixture = Fixture()
            let host = fixture.host
            host.panes = [
                WritePaneSelection(paneID: 1, directoryPath: "/Users/demo/Folder", paths: [DiskPath(source)]),
                WritePaneSelection(paneID: 2, directoryPath: "/Users/demo/Other", paths: []),
            ]
            host.activate(1)
            fixture.session.applyCard(
                WriteOperationCardState(
                    action: .copyTo, stage: .starting, targetPath: "/Users/demo/Other", totalItemCount: 1))
            fixture.session.adoptWriteOperation("copy-op")

            if picks { host.panes?[1].paths = ["/Users/demo/Other/picked.txt"] }
            host.activate(2)
            let result = LocalWriteResults.result(
                operationId: "copy-op", action: .copyTo, targetPath: "/Users/demo/Other",
                startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 1),
                totalItemCount: 1, completedItemCount: 1,
                items: [
                    WriteOperationItem(
                        sourcePath: DiskPath(source), destinationPath: DiskPath(made), status: .completed)
                ],
                status: .completed, error: nil)
            fixture.session.handleProgress(
                WriteOperationEvent(
                    operationId: "copy-op", action: .copyTo, status: .completed, totalItemCount: 1, result: result))

            let refresh = fixture.host.refreshes.last
            #expect(refresh?.path == "/Users/demo/Other", "picks: \(picks)")
            #expect(refresh?.selecting == (picks ? nil : [DiskPath(made)]), "picks: \(picks)")
        }
    }
    // A folder made from the tree, its name spelled otherwise by the disk (HFS+ decomposes "café"): the tree selects it
    // by the write's own path, the disk's spelling, not by the one asked for.
    @Test func theTreeSelectsWhatWasMadeByTheDisksSpelling() {
        let fixture = Fixture()
        let asked = "/Volumes/HFS/caf\u{E9}"
        let made = "/Volumes/HFS/cafe\u{301}"
        fixture.session.pendingTreeSelectionPath = DiskPath(asked)
        fixture.session.applyCard(
            WriteOperationCardState(action: .newFolder, stage: .starting, targetPath: "/Volumes/HFS", totalItemCount: 1)
        )
        fixture.session.adoptWriteOperation("folder-op")
        let result = LocalWriteResults.result(
            operationId: "folder-op", action: .newFolder, targetPath: "/Volumes/HFS",
            startedAt: Date(timeIntervalSince1970: 0), finishedAt: Date(timeIntervalSince1970: 1),
            totalItemCount: 1, completedItemCount: 1,
            items: [WriteOperationItem(sourcePath: nil, destinationPath: DiskPath(made), status: .completed)],
            status: .completed, error: nil)
        fixture.session.handleProgress(
            WriteOperationEvent(
                operationId: "folder-op", action: .newFolder, status: .completed, totalItemCount: 1, result: result))

        #expect(fixture.host.refreshes.last?.treeSelectionPath.map { Array($0.string.utf8) } == Array(made.utf8))
    }
}

/// The disk, but making a folder (and with `holdsStat`, looking at an item through its links) waits until let go; with
/// `refusesTrash`, nothing goes to the Trash.
private final class HeldMkdir: UndoFileSystem, @unchecked Sendable {
    private let disk = NativeWriteFileSystem()
    private let gate = DispatchSemaphore(value: 0)
    private let lock = NSLock()
    private var held = false
    private let holdsStat: Bool
    private let refusesTrash: Bool

    init(holdsStat: Bool = false, refusesTrash: Bool = false) {
        self.holdsStat = holdsStat
        self.refusesTrash = refusesTrash
    }

    var isHeld: Bool { lock.withLock { held } }
    func release() { gate.signal() }

    func mkdir(_ path: DiskPath) throws {
        lock.withLock { held = true }
        gate.wait()
        try disk.mkdir(path)
    }

    func rename(_ from: DiskPath, _ to: DiskPath) throws { try disk.rename(from, to) }
    func itemSize(_ path: DiskPath) throws -> ItemSize { try disk.itemSize(path) }
    func writeNewFile(_ path: DiskPath, _ contents: Data) throws { try disk.writeNewFile(path, contents) }
    func openArchive(_ path: DiskPath) throws -> Int32 { try disk.openArchive(path) }
    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws { try disk.renameExclusive(from, to) }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {
        try disk.rm(path, recursive: recursive, force: force)
    }
    func rm(_ path: DiskPath, recursive: Bool, force: Bool, stop: StopSignal?) throws {
        try disk.rm(path, recursive: recursive, force: force, stop: stop)
    }
    func rmdir(_ path: DiskPath) throws { try disk.rmdir(path) }
    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws { try disk.copyFile(source, destination, stop: stop, onProgress: onProgress) }
    func getFlags(_ path: DiskPath) throws -> UInt32 { try disk.getFlags(path) }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws { try disk.setFlags(path, flags) }
    func chmod(_ path: DiskPath, _ mode: UInt32) throws { try disk.chmod(path, mode) }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {
        try disk.utimes(path, atimeMs, mtimeMs)
    }
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws {
        try disk.copyMetadata(source, destination)
    }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        try disk.copyMetadataToRunInPlace(source, destination)
    }
    func setAcl(_ path: DiskPath, _ acl: String?) throws { try disk.setAcl(path, acl) }
    func getAcl(_ path: DiskPath) throws -> String? { try disk.getAcl(path) }
    func extendedAttributes(_ path: DiskPath) throws -> [String: Data] { try disk.extendedAttributes(path) }
    func setExtendedAttribute(_ path: DiskPath, _ name: String, _ value: Data) throws {
        try disk.setExtendedAttribute(path, name, value)
    }
    func trash(_ path: DiskPath) throws -> DiskPath? {
        if refusesTrash { throw CocoaError(.fileWriteNoPermission) }
        return try disk.trash(path)
    }
    func canModifyFolder(_ path: DiskPath) throws { try disk.canModifyFolder(path) }
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws { try disk.flushToDisk(path, wholeDisk: wholeDisk) }
    func assertItemsCanLeave(_ folder: DiskPath) throws { try disk.assertItemsCanLeave(folder) }
    func isCaseSensitive(_ path: DiskPath) throws -> Bool? { try disk.isCaseSensitive(path) }
    func isPackage(_ path: DiskPath) throws -> Bool? { try disk.isPackage(path) }
    func isAppleDouble(_ path: DiskPath) -> Bool { disk.isAppleDouble(path) }
    func isQuarantined(_ path: DiskPath) -> Bool { disk.isQuarantined(path) }
    func fileSystemType(_ path: DiskPath) -> String? { disk.fileSystemType(path) }
    func lstat(_ path: DiskPath) throws -> WriteServiceStats { try disk.lstat(path) }
    func stat(_ path: DiskPath) throws -> WriteServiceStats {
        if holdsStat {
            lock.withLock { held = true }
            gate.wait()
        }
        return try disk.stat(path)
    }
    func realpath(_ path: DiskPath) throws -> DiskPath { try disk.realpath(path) }
    func readdir(_ path: DiskPath) throws -> [String] { try disk.readdir(path) }
    func readlink(_ path: DiskPath) throws -> String { try disk.readlink(path) }
}
