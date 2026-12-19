// The app's one write slot, the write service's events as the windows hear them, the reviews of pastes and the pastes,
// and quitting. The windows are in WriteCoordinatorWindows.swift, the progress throttle in
// WriteCoordinatorProgress.swift, the local operations' entry point in WriteCoordinatorLocal.swift.
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import os

/// One write at a time for the whole app: pastes, Copy To, Move To and Duplicate (through the write service), the
/// local operations (rename, New Folder, Trash, delete, Undo and Redo, batch rename), Empty Trash, and crash-recovery
/// retries. One at a time so that Undo's history is in the order the operations ran, and no two operations work on the
/// same items at once. It tells every window how the running operation is doing, hands it to another window when its
/// own closes, and stops it when the app quits.
///
/// It runs on the main actor; the write service's events come to it there. The slot itself can also be taken from
/// any thread, by `runWriteAlone`.
@MainActor
public final class WriteCoordinator {
    /// Progress is reported once per item, which for a folder of small files is
    /// thousands of messages a second; plain "running" updates go out at most this often.
    public static let progressUpdateIntervalMs: Double = 100
    /// How long quitting waits for a stopped operation to finish cleaning up.
    public static let shutdownWaitLimitMs: Double = 15_000
    /// Who holds the write slot.
    public enum SlotHolder: Equatable, Sendable {
        /// Held before any operation runs: one of the person's operations being checked, or a copy-paste being
        /// started.
        case reserved
        /// A write that isn't one of the person's operations (`runWriteAlone`), by a number of its own: one that gave
        /// the slot away and ends later can't free it from whoever holds it then.
        case alone(Int)
        case operation(String)

        public var operationId: String? {
            if case .operation(let id) = self { return id }
            return nil
        }
    }

    struct Slot {
        var holder: SlotHolder?
        /// Set once the app starts quitting; no new operation may begin after that.
        var closing = false
        /// What stops the write alone holding the slot, when it gives way to the person's writes
        /// (`runWriteAlone(givingWay:)`); nil otherwise.
        var givingWay: StopSignal?
        /// The number of the last write alone.
        var writesAlone = 0

        /// Held by a write that doesn't give way.
        var isTaken: Bool { holder != nil && givingWay == nil }

        /// Refuses when the app is quitting, or a write that doesn't give way holds the slot.
        func refuseIfTaken() throws {
            if closing { throw WriteCoordinatorError.quitting }
            if isTaken { throw WriteCoordinatorError.busy }
        }

        /// Frees the slot if `holder` holds it; whether it did.
        mutating func free(_ holder: SlotHolder) -> Bool {
            guard self.holder == holder else { return false }
            self.holder = nil
            givingWay = nil
            return true
        }
    }

    /// Who holds the slot and whether the app is quitting, which `runWriteAlone` reads and changes from any thread.
    nonisolated let slot = OSAllocatedUnfairLock(initialState: Slot())

    let writeService: any CoordinatorWriteService
    /// What the guards ask of the disk (the system's folders, whole disks), and what local operations and Undo write
    /// with.
    public let fileSystem: any UndoFileSystem
    public let options: WriteCoordinatorOptions
    public var homePath: DiskPath { options.homePath }

    // The window each running operation answers to, and the operations that listen for it to close.
    var senders: [String: any WriteOperationWindow] = [:]
    var watchedOperations: Set<String> = []
    // The last progress sent for each running operation, for a window that takes it over.
    var latestProgress: [String: WriteOperationEvent] = [:]
    // The operation handed to each window, until the window asks for it (see `adoptedOperation`).
    var pendingAdoptions: [ObjectIdentifier: PendingAdoption] = [:]
    var copyPasteRequests: [String: CopyPasteStart] = [:]
    // Whether each running copy-paste copies or moves, from the write service's own events.
    var copyPasteModes: [String: CopyPasteMode] = [:]
    var localStops: [String: StopSignal] = [:]
    var localActions: [String: WriteOperationAction] = [:]
    // The review of a paste running now, if any: only one runs at a time.
    var runningReview: RunningReview?
    var throttles: [String: ProgressThrottle] = [:]
    // Callers waiting for the write slot to be free (see `idleOrTimedOut`).
    var idleWaiters: [@MainActor () -> Void] = []
    // While a copy-paste is being started: the latest event of an operation the start request hasn't recorded yet.
    var eventsBeforeStart: [String: CopyPasteProgressEvent]?
    // The Empty Trash running now, if any: Finder does it, so there is nothing to stop.
    var emptyTrashOperationId: String?
    // What stops the reserved slot's wait (`prepareWithReservedSlot(stop:)`), while one waits.
    var reservationStop: StopSignal?
    // What a Move to Trash found has no Trash to go to, for each window it was told to: the window may delete them
    // immediately next (it asks first, as Finder does), whatever another window sends to the Trash meanwhile. Each
    // is let go of once deleted, and all of them when the window closes (`itemsWithoutTrash`).
    var itemsWithoutTrash: [ObjectIdentifier: ItemsWithoutTrash] = [:]
    var localSequence = 0
    /// What each Undo or Redo looked at asked, and whether one is being looked at (see WriteCoordinatorUndo.swift).
    var undo = UndoState()
    /// What runs a batch rename on the disk (see BatchRenameOperation.swift).
    var batchRenameRunner: BatchRenameRunner = WriteCoordinator.runBatchRename
    private var unsubscribe: (@Sendable () -> Void)?

    /// A review and the window it is for, which stops it by closing.
    struct RunningReview {
        var window: any WriteOperationWindow
        var signal: StopSignal
    }

    struct PendingAdoption {
        weak var window: (any WriteOperationWindow)?
        var operationId: String
        var clearsCutClipboard: String?
        var end: WriteOperationEvent?
    }

    public init(
        writeService: any CoordinatorWriteService, fileSystem: any UndoFileSystem,
        options: WriteCoordinatorOptions = WriteCoordinatorOptions()
    ) {
        self.writeService = writeService
        self.fileSystem = fileSystem
        self.options = options
        // The write service tells from the thread its paste runs on; the coordinator hears it on the main actor, in
        // the order it was told. What it tells on the main thread (a paste's "queued", as it starts) is heard at once.
        unsubscribe = writeService.subscribe { [weak self] event in
            if Thread.isMainThread {
                MainActor.assumeIsolated { self?.writeServiceEvent(event) }
            } else {
                DispatchQueue.main.async { MainActor.assumeIsolated { self?.writeServiceEvent(event) } }
            }
        }
    }

    var clock: CoordinatorClock { options.clock }

    // MARK: The write slot

    nonisolated var slotHolder: SlotHolder? { slot.withLock { $0.holder } }

    var closing: Bool { slot.withLock { $0.closing } }

    /// Whether a write that doesn't give way holds the slot: one that gives way (`runWriteAlone(givingWay:)`) is
    /// stopped by the first of the person's writes to claim it.
    nonisolated var slotIsTaken: Bool { slot.withLock { $0.isTaken } }

    /// Refuses when a write holds the slot, or when the app is quitting. A write alone that gives way doesn't count:
    /// claiming the slot stops it.
    func ensureNoWriteOperationInFlight() throws {
        try slot.withLock { try $0.refuseIfTaken() }
    }

    /// Takes the slot for `holder`, refused as `ensureNoWriteOperationInFlight` refuses. From a write alone that gives
    /// way, it is taken at once: that write is stopped, and changes nothing after the item it is on.
    func claimSlot(_ holder: SlotHolder) throws {
        let gaveWay = try slot.withLock { slot -> StopSignal? in
            try slot.refuseIfTaken()
            let gaveWay = slot.givingWay
            slot.holder = holder
            slot.givingWay = nil
            return gaveWay
        }
        gaveWay?.stop()
    }

    /// Frees the slot if `holder` holds it, and tells those waiting for it to be free.
    func freeWriteSlot(_ holder: SlotHolder) {
        if slot.withLock({ $0.free(holder) }) { resumeIdleWaiters() }
    }

    nonisolated private func freeSlotFromAnyThread(_ holder: SlotHolder) {
        guard slot.withLock({ $0.free(holder) }) else { return }
        if Thread.isMainThread {
            MainActor.assumeIsolated { resumeIdleWaiters() }
        } else {
            DispatchQueue.main.async { MainActor.assumeIsolated { self.resumeIdleWaiters() } }
        }
    }

    /// Those waiting for the slot are told once nothing holds it but a write alone that gives way (see `shutDown`).
    private func resumeIdleWaiters() {
        guard !slotIsTaken else { return }
        let waiters = idleWaiters
        idleWaiters = []
        for waiter in waiters { waiter() }
    }

    /// The operation holding the slot. A rename or new folder still being checked has changed
    /// nothing yet: it isn't one.
    public var activeOperation: ActiveWriteOperation? {
        guard let operationId = slotHolder?.operationId else { return nil }
        if operationId == emptyTrashOperationId {
            return ActiveWriteOperation(operationId: operationId, kind: .emptyTrash)
        }
        if let action = localActions[operationId] {
            return ActiveWriteOperation(operationId: operationId, kind: WriteOperationKind(action))
        }
        return ActiveWriteOperation(
            operationId: operationId, kind: copyPasteModes[operationId] == .cut ? .move : .copy)
    }

    /// Whether an operation holds the slot, from any thread: the recovery retry waits while one does.
    nonisolated public var isBusy: Bool {
        slotHolder?.operationId != nil
    }

    /// The write slot, held for one of the person's operations while it is checked. `queueLocalWriteOperation`
    /// handed it takes the slot over, so nothing else (a write alone) starts between the check and the operation.
    public struct SlotReservation: Sendable {
        fileprivate init() {}
    }

    /// Claims the write slot before async preparation so a second request arriving
    /// meanwhile is refused instead of running alongside this one. `start` runs with the slot still held, and the
    /// operation it queues with the reservation takes it over; otherwise the slot is freed once `start` returns or
    /// throws.
    public func prepareWithReservedSlot<T, R>(
        _ prepare: () async throws -> T, then start: (T, SlotReservation) throws -> R
    ) async throws -> R {
        try claimSlot(.reserved)
        // Nothing once an operation took it over.
        defer { freeWriteSlot(.reserved) }
        let value = try await prepare()
        return try start(value, SlotReservation())
    }

    /// `prepareWithReservedSlot`, where `stop` (Stop on the card, or its window closing) ends the wait for `prepare`
    /// with `StopError` and frees the slot at once: a disk that stops answering would otherwise hold it for every
    /// window. Only for a `prepare` that changes nothing, as it goes on by itself, its answer dropped, while other
    /// writes run.
    public func prepareWithReservedSlot<T: Sendable, R>(
        stop: StopSignal?, _ prepare: @escaping @MainActor () async throws -> T,
        then start: (T, SlotReservation) throws -> R
    ) async throws -> R {
        guard let stop else { return try await prepareWithReservedSlot(prepare, then: start) }
        return try await prepareWithReservedSlot {
            // Quitting stops it too, as it would otherwise wait out its limit for a disk that may never answer. Kept
            // only once the slot is this one's: a request refused as busy meanwhile leaves it alone.
            self.reservationStop = stop
            defer { if self.reservationStop === stop { self.reservationStop = nil } }
            return try await Self.answer(of: prepare, unless: stop)
        } then: { value, reservation in
            // Stopped as the answer came, before this turn: nothing starts.
            try stop.throwIfStopped()
            return try start(value, reservation)
        }
    }

    /// `prepare`'s answer, or `StopError` as soon as `stop` stops, whichever comes first.
    private static func answer<T: Sendable>(
        of prepare: @escaping @MainActor () async throws -> T, unless stop: StopSignal
    ) async throws -> T {
        let ended = OSAllocatedUnfairLock(initialState: false)
        return try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<T, any Error>) in
            @Sendable func end(_ result: Result<T, any Error>) {
                let first = ended.withLock { done -> Bool in
                    defer { done = true }
                    return !done
                }
                if first { continuation.resume(with: result) }
            }
            let token = stop.onStop { end(.failure(StopError())) }
            if token == nil { return end(.failure(StopError())) }
            Task { @MainActor in
                do {
                    let value = try await prepare()
                    stop.removeHandler(token)
                    end(.success(value))
                } catch {
                    stop.removeHandler(token)
                    end(.failure(error))
                }
            }
        }
    }

    /// The slot passes from the reservation to `operationId` without being free in between. Refused once the app
    /// started quitting.
    func takeOverSlot(_ operationId: String) throws {
        try slot.withLock { slot in
            if slot.closing { throw WriteCoordinatorError.quitting }
            guard slot.holder == .reserved else { throw WriteCoordinatorError.busy }
            slot.holder = .operation(operationId)
        }
    }

    /// Runs a write that isn't one of the person's operations (finishing a Replace a crash cut
    /// short) only when the slot is free, holding it meanwhile, so the two never write at the same time. When the
    /// slot is taken, or the app is quitting, it doesn't run at all (nil). `write` runs on the calling thread, which
    /// may be any.
    ///
    /// `givingWay`: the write gives way to the person's writes, and to quitting. The first of the person's writes to
    /// claim the slot stops it and takes the slot at once, with no "busy" refusal; quitting stops it and doesn't wait
    /// for it. Such a write looks at `givingWay` before each change, and once it is stopped changes nothing more: at
    /// most the item it is on is finished alongside the write that took the slot. Only for a write whose items nothing
    /// else writes to (a copy under a hidden name of its own being removed), and that may be left part done for a
    /// later try.
    nonisolated public func runWriteAlone<T>(givingWay: StopSignal? = nil, _ write: () throws -> T) rethrows -> T? {
        let holder = slot.withLock { slot -> SlotHolder? in
            if slot.closing || slot.holder != nil { return nil }
            slot.writesAlone += 1
            slot.holder = .alone(slot.writesAlone)
            slot.givingWay = givingWay
            return slot.holder
        }
        guard let holder else { return nil }
        defer { freeSlotFromAnyThread(holder) }
        return try write()
    }

    /// `runWriteAlone` as the journal recovery takes it.
    nonisolated public var runWriteAloneForRecovery: RunWriteAlone {
        { [weak self] givingWay, write in self?.runWriteAlone(givingWay: givingWay, write) != nil }
    }

    // MARK: Caches and Undo

    /// The listings and folder sizes forget what an operation changed. It reads nothing from
    /// disk.
    func forgetCachedResponses(_ changedPaths: [DiskPath], _ removedItems: [RemovedItem] = []) {
        options.caches.forget(changedPaths, removedItems)
    }

    /// A write that changed no folder's size (a tag, Locked): the listings are forgotten, and no size.
    func forgetListings(changed paths: [DiskPath]) {
        options.caches.forgetListings(paths)
    }

    /// The Undo history is told what an operation did.
    func recordFinishedWrite(_ finished: FinishedWrite) {
        options.recordUndo?(finished)
    }

    /// A paste's own log, except that copies onto a disk without a Trash can't be undone.
    func pasteUndoLog(_ event: CopyPasteProgressEvent) -> UndoLog? {
        guard let log = event.result?.undoLog else { return nil }
        guard case .undoable(let units) = log else { return log }
        if units.isEmpty { return nil }
        // Asked once per folder: each answer reads the mount table, and a paste's copies are all in one folder or
        // a few.
        var answers: [DiskPath: Bool] = [:]
        func hasTrash(_ folder: DiskPath) -> Bool {
            if let known = answers[folder] { return known }
            let answer = canBeTrashed(in: folder)
            answers[folder] = answer
            return answer
        }
        // The copies put into a folder merged into another too.
        func copiesOntoDiskWithoutTrash(_ units: [UndoUnit]) -> Bool {
            units.contains { unit in
                unit.steps.contains { step in
                    switch step {
                    case .created(let path, _, _): !hasTrash(path.parent)
                    case .merged(let merged): copiesOntoDiskWithoutTrash(merged.units)
                    case .moved, .trashed, .batchRenamed, .permissions, .tags: false
                    }
                }
            }
        }
        return copiesOntoDiskWithoutTrash(units) ? .notUndoable(reason: .noTrash) : log
    }

    /// Not knowing (the mount table couldn't be read) counts as no.
    public func canBeTrashed(in folder: DiskPath) -> Bool {
        do {
            return try options.diskHasTrash?(folder) ?? true
        } catch {
            options.logError("[browsey] couldn't tell whether a disk has a Trash", error)
            return false
        }
    }

    /// `canBeTrashed(in:)` away from the coordinator, for the review: not knowing counts as no, unlogged.
    nonisolated static func canBeTrashed(in folder: DiskPath, _ hasTrash: (@Sendable (DiskPath) throws -> Bool)?)
        -> Bool
    {
        (try? hasTrash?(folder) ?? true) ?? false
    }

    // MARK: The write service's events

    /// `WriteEffects.pathsChangedForFolderSizes` of a paste.
    private nonisolated static func pathsChanged(by result: CopyPasteOperationResult, action: WriteOperationAction)
        -> [DiskPath]
    {
        let items = result.items.map { item in
            WriteEffectItem(
                sourcePath: item.sourcePath, destinationPath: item.destinationPath, status: item.status,
                mode: item.mode)
        }
        return WriteEffects.pathsChangedForFolderSizes(
            action: action, cut: result.mode == .cut, targetPath: result.destinationDirectoryPath, items: items,
            trashedPaths: result.trashedPaths ?? [], replacedPaths: result.replacedPaths ?? [], merged: result.merged)
    }

    private func writeServiceEvent(_ event: CopyPasteProgressEvent) {
        let operationId = event.operationId
        let action = copyPasteRequests[operationId]?.action ?? .paste
        copyPasteModes[operationId] = event.mode
        if event.status.isTerminal {
            copyPasteRequests[operationId] = nil
            copyPasteModes[operationId] = nil
            // Folder listings read before the operation finished may show the old contents (they are all let go),
            // and the folder sizes of what it changed.
            let changed = event.result.map { Self.pathsChanged(by: $0, action: action) } ?? []
            forgetCachedResponses(changed)
            options.caches.writeEnded()
            if let undoLog = pasteUndoLog(event) {
                recordFinishedWrite(
                    FinishedWrite(
                        action: .write(action), log: undoLog,
                        items: event.result?.items.map(WriteOperationItem.init) ?? []))
            }
            // Nothing above may keep the slot held, or the end from the window.
            freeWriteSlot(.operation(operationId))
        }
        guard let sender = senders[operationId] else {
            eventsBeforeStart?[operationId] = event
            forgetProgress(operationId)
            return
        }
        let progress = WriteOperationEvent.of(event, action: action)
        deliverProgress(operationId, status: event.status, asksUser: event.runtimeConflict != nil) { [weak self] in
            self?.sendProgress(sender, progress)
        }
        if event.status.isTerminal {
            detachSender(operationId)
        }
    }

    // MARK: Reviewing a paste

    /// Reviews a paste for `window`: what it would copy, and what is already in its way. Refused while a write runs
    /// (the review describes the disk as its paste will find it) or another review does, in any window; `started`
    /// runs once it is under way. Stopping `signal` (Cancel), the
    /// window closing or the app quitting ends it at once with `StopError`.
    public func analyze(
        _ request: CopyPasteAnalysisRequest, window: any WriteOperationWindow, signal: StopSignal,
        started: () -> Void = {}
    ) async throws -> CopyPasteAnalysisReport {
        try WriteGuards.assertNotIntoTrash(request.destinationDirectoryPath, verb: "pasted into", homePath: homePath)
        let moved = request.movedSourcePaths
        if !moved.isEmpty {
            try WriteGuards.assertNotProtectedPath(moved, homePath: homePath)
            // Moving to another disk copies, then deletes the originals: as final as deleting.
            try await assertNotSystemLocation(moved, verb: "moved")
        }
        try ensureNoWriteOperationInFlight()
        // A stopped review no longer counts, though it may not have returned yet.
        if let review = runningReview, !review.signal.isStopped {
            throw WriteCoordinatorError.reviewing
        }
        // A write alone that gives way (a copy a crash left being removed) is stopped, not waited for: the review
        // reads the disk as the paste will find it, and the person asked for a write.
        slot.withLock { $0.givingWay }?.stop()
        runningReview = RunningReview(window: window, signal: signal)
        defer {
            if runningReview?.signal === signal { runningReview = nil }
        }
        // Closed while the request was on its way: nobody can answer the review.
        if window.isClosed { signal.stop() }
        started()
        // Whether Replace's items can go to the Trash there, asked on a thread of its own while the review reads the
        // disk: the answer resolves the folder's path and reads the mount table, which a network share can hold up.
        let trash = TrashAnswer()
        let hasTrash = options.diskHasTrash
        let folder = request.destinationDirectoryPath
        WriteService.runWithRoomForDepth(name: "Browsey paste review: Trash") {
            trash.give(Self.canBeTrashed(in: folder, hasTrash))
        }
        var report = try await writeService.analyze(request, signal: signal)
        report.destinationHasTrash = try await trash.value(stoppingOn: signal)
        return report
    }

    /// Pastes from the report of a review `window` ran.
    @discardableResult
    public func startCopyPaste(_ start: CopyPasteStart, window: any WriteOperationWindow) throws
        -> CopyPasteOperationHandle
    {
        try ensureNoWriteOperationInFlight()
        // The write service can finish an operation before startCopyPaste returns. Its end is caught here, so the write
        // slot isn't claimed for an operation that is already over. The slot is held meanwhile, so a write alone can't
        // start in between. Noted as starting once it holds the slot: a claim refused (a write alone took the slot
        // since the look above) has no end to note.
        try claimSlot(.reserved)
        options.caches.writeStarting()
        eventsBeforeStart = [:]
        let handle: CopyPasteOperationHandle
        let early: CopyPasteProgressEvent?
        do {
            handle = try writeService.startCopyPaste(
                report: start.report, policy: start.policy, overrides: start.overrides)
            early = eventsBeforeStart?[handle.operationId]
            eventsBeforeStart = nil
        } catch {
            eventsBeforeStart = nil
            freeWriteSlot(.reserved)
            // Nothing started, so no end will come to stop noting the folder sizes stored.
            options.caches.writeEnded()
            throw error
        }
        if let early, early.status.isTerminal {
            freeWriteSlot(.reserved)
            // The window learns the operation id from this reply, so its end is sent just after it.
            let progress = WriteOperationEvent.of(early, action: start.action)
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.sendProgress(window, progress) }
            }
            return handle
        }
        slot.withLock { slot in
            if slot.holder == .reserved { slot.holder = .operation(handle.operationId) }
        }
        copyPasteRequests[handle.operationId] = start
        attachSender(handle.operationId, window)
        // Its "queued" came before it had a window. The window that started it knows from this reply; the others are
        // told now, so they know one runs, and it is kept for a window that takes it over.
        if let early {
            let progress = WriteOperationEvent.of(early, action: start.action)
            latestProgress[handle.operationId] = progress
            broadcast(progress, owner: window)
        }
        return handle
    }

    /// Answers the question a paste waits on; only from the operation's own window.
    @discardableResult
    public func resolveConflict(
        _ operationId: String, conflictId: String, resolution: CopyPasteChoice, applyToRemaining: Bool = false,
        window: any WriteOperationWindow
    ) -> Bool {
        guard isOperationOwner(operationId, window) else { return false }
        let answered = writeService.resolveRuntimeConflict(
            operationId, conflictId: conflictId, action: resolution, applyToRemaining: applyToRemaining)
        // The question is answered: a window taking the operation over before its next update must not be shown it
        // again.
        if answered, var latest = latestProgress[operationId], latest.runtimeConflict != nil {
            latest.status = .running
            latest.runtimeConflict = nil
            latestProgress[operationId] = latest
        }
        return answered
    }

    /// Stops a paste or another write operation: only from the operation's own window.
    @discardableResult
    public func cancel(_ operationId: String, window: any WriteOperationWindow) -> Bool {
        isOperationOwner(operationId, window) ? cancelWriteOperation(operationId) : false
    }

    /// The operation running now: a window that missed the end of another window's operation asks before it refuses
    /// to start one.
    public var activeOperationId: String? { activeOperation?.operationId }

    func cancelWriteOperation(_ operationId: String) -> Bool {
        if let stop = localStops[operationId] {
            stop.stop()
            return true
        }
        return writeService.cancelOperation(operationId)
    }

    /// `assertNotSystemLocation`, with the disk read off the main actor.
    public func assertNotSystemLocation(_ paths: [DiskPath], verb: String) async throws {
        let fileSystem = fileSystem
        let homePath = homePath
        try await LocalOperations.onDisk {
            try WriteGuards.assertNotSystemLocation(paths, verb: verb, fileSystem: fileSystem, homePath: homePath)
        }
    }

    // MARK: Empty Trash

    /// Emptying the Trash while a paste is replacing items would delete the replaced items for good as
    /// they arrive there, so it waits its turn like any other write. It holds the write slot as an operation of its
    /// own, which the other windows and quitting see.
    public func emptyTrash(_ empty: () async -> (ok: Bool, error: String?)) async -> (ok: Bool, error: String?) {
        let operationId = "write-op-\(localSequence + 1)"
        do {
            try claimSlot(.operation(operationId))
        } catch {
            return (
                false,
                closing
                    ? "Browsey is quitting."
                    : emptyTrashOperationId != nil
                        ? "Finder is already emptying the Trash."
                        : "The Trash can\u{2019}t be emptied while Browsey is still working on other items. Try again when it has finished."
            )
        }
        localSequence += 1
        emptyTrashOperationId = operationId
        options.caches.writeStarting()
        let outcome = await empty()
        // Whatever it managed to empty is gone for good, even when it then failed: Undo can't put back what was in the
        // Trash. Only a refusal before Finder began leaves the history as it was.
        if outcome.ok || !Self.trashLeftAsItWas(outcome.error) {
            recordFinishedWrite(
                FinishedWrite(action: .emptyTrash, log: .notUndoable(reason: .deletedForGood), items: []))
        }
        // The Trash's listing (and anything shown from it) is out of date now.
        forgetCachedResponses([homePath.resolved.appending(".Trash")])
        options.caches.writeEnded()
        emptyTrashOperationId = nil
        freeWriteSlot(.operation(operationId))
        options.onTrashEmptied?()
        return outcome
    }

    /// Finder said no before it began, so nothing was emptied: macOS doesn't let Browsey
    /// control it (-1743, or -1744 when it would first have to ask the person), or it isn't running (-600).
    public nonisolated static func trashLeftAsItWas(_ error: String?) -> Bool {
        guard let error else { return false }
        return ["(-1743)", "(-1744)", "(-600)"].contains { error.contains($0) }
    }

    // MARK: Quitting

    /// On quitting: stops the running operation, if any, and waits until it has finished (up to `maxWaitMs`): an
    /// operation stops after the item it is on and removes any partly copied file. No new operation can start
    /// afterwards. Finder empties the Trash and goes on after Browsey quits: there is nothing to stop or wait for. A
    /// write alone that gives way (`runWriteAlone(givingWay:)`) is stopped and not waited for: what it leaves is for a
    /// later try.
    public func shutDown(maxWaitMs: Double = WriteCoordinator.shutdownWaitLimitMs) async {
        let givingWay = slot.withLock { slot -> StopSignal? in
            slot.closing = true
            return slot.givingWay
        }
        givingWay?.stop()
        // A write still being checked has changed nothing: it ends now, and frees the slot.
        reservationStop?.stop()
        // The operation is being stopped anyway; a window closing now has nothing to add. Its final event is still
        // sent to the window if it is open.
        watchedOperations.removeAll()
        let operationId = slotHolder?.operationId
        let emptyingTrash = operationId != nil && operationId == emptyTrashOperationId
        if let operationId, !emptyingTrash {
            _ = cancelWriteOperation(operationId)
        }
        // A stopped copy ends within moments; only a disk that stops answering (a network share gone away) could hold
        // quitting up, and then it goes ahead anyway.
        if !emptyingTrash, await idleOrTimedOut(maxWaitMs) {
            options.logError(
                "[browsey] quitting without waiting longer for an operation to stop (\(operationId ?? ""))", nil)
        }
        unsubscribe?()
        unsubscribe = nil
        for progressOperationId in Array(throttles.keys) {
            forgetProgress(progressOperationId)
        }
        senders.removeAll()
        copyPasteRequests.removeAll()
        copyPasteModes.removeAll()
        runningReview?.signal.stop()
        runningReview = nil
        localStops.removeAll()
        localActions.removeAll()
        itemsWithoutTrash.removeAll()
    }

    /// Waits for the slot to be free, but for a write alone that gives way; true when `milliseconds` went by first.
    private func idleOrTimedOut(_ milliseconds: Double) async -> Bool {
        if !slotIsTaken { return false }
        final class Once {
            var done = false
            var cancelTimer: (() -> Void)?
        }
        let once = Once()
        return await withCheckedContinuation { (continuation: CheckedContinuation<Bool, Never>) in
            idleWaiters.append {
                guard !once.done else { return }
                once.done = true
                once.cancelTimer?()
                continuation.resume(returning: false)
            }
            once.cancelTimer = clock.schedule(milliseconds) {
                guard !once.done else { return }
                once.done = true
                continuation.resume(returning: true)
            }
        }
    }
}

/// The answer to whether the folder pasted into has a Trash, given once from its own thread and awaited by the review;
/// a stop ends the wait at once, as a network share can hold the answer up.
private final class TrashAnswer: Sendable {
    private struct State {
        var answer: Bool?
        var stopped = false
        var waiting: CheckedContinuation<Bool?, Never>?
    }

    private let state = OSAllocatedUnfairLock(initialState: State())

    func give(_ answer: Bool) {
        let waiting = state.withLock { state in
            state.answer = answer
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: answer)
    }

    private func stop() {
        let waiting = state.withLock { state in
            state.stopped = true
            defer { state.waiting = nil }
            return state.waiting
        }
        waiting?.resume(returning: nil)
    }

    /// The answer, or `StopError` once `signal` is stopped.
    func value(stoppingOn signal: StopSignal) async throws -> Bool {
        let token = signal.onStop { [self] in stop() }
        if token == nil { stop() }
        defer { if let token { signal.removeHandler(token) } }
        let answer: Bool? = await withCheckedContinuation { continuation in
            let ready: Bool?? = state.withLock { state in
                if state.stopped { return .some(nil) }
                if let answer = state.answer { return .some(answer) }
                state.waiting = continuation
                return nil
            }
            if let ready { continuation.resume(returning: ready) }
        }
        guard let answer else { throw StopError() }
        return answer
    }
}
