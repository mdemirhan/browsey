// The one entry point through which rename, New Folder, Trash, Delete Immediately, Undo and Redo and batch rename take
// the write slot
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// A local operation running in the write slot, as its work sees it: its id, its Stop, and where its progress goes.
@MainActor
public struct LocalWriteOperation {
    public let operationId: String
    public let action: WriteOperationAction
    /// Stop pressed, its window closed with no other to take it, or the app quitting.
    public let signal: StopSignal
    weak var coordinator: WriteCoordinator?

    /// Tells the window how the operation is doing. A terminal event first forgets
    /// what the operation changed (`removedItems`: what a delete removed, read just before, taken off the measured
    /// folders' sizes; `addedItems`: what it made, read just after, taken into them), records `undoLog` for Undo (left
    /// out when it changed nothing), and frees the slot.
    public func emit(
        _ event: WriteOperationEvent, removedItems: [RemovedItem] = [], addedItems: [AddedItem] = [],
        undoLog: UndoLog? = nil, changedWhole: [DiskPath] = []
    ) {
        coordinator?.emitLocalWriteOperationEvent(
            event, removedItems: removedItems, addedItems: addedItems, undoLog: undoLog, changedWhole: changedWhole)
    }

    /// The event of this operation with `status` and the given counts (`queued`, `running`).
    public func progress(
        _ status: WriteOperationStatus, completedItemCount: Int = 0, totalItemCount: Int = 0,
        currentSourcePath: DiskPath? = nil, currentDestinationPath: DiskPath? = nil, result: WriteOperationResult? = nil
    ) -> WriteOperationEvent {
        WriteOperationEvent(
            operationId: operationId, action: action, status: status, completedItemCount: completedItemCount,
            totalItemCount: totalItemCount, currentSourcePath: currentSourcePath,
            currentDestinationPath: currentDestinationPath, result: result)
    }
}

extension WriteCoordinator {
    /// Takes the slot for a local operation of `window` and starts `execute`: from
    /// `reservation` when it was checked with the slot held (`prepareWithReservedSlot`). Refused while another
    /// operation runs, or once the app is quitting. A throw from `execute` ends the operation as failed ("New Folder
    /// stopped before it finished. …", with the reason); the slot is freed whatever happens.
    @discardableResult
    public func queueLocalWriteOperation(
        action: WriteOperationAction, window: any WriteOperationWindow, reservation: SlotReservation? = nil,
        execute: @escaping @MainActor (LocalWriteOperation) async throws -> Void
    ) throws -> WriteOperationHandle {
        let operationId = "write-op-\(localSequence + 1)"
        // The app may have started quitting while a rename was being checked.
        if reservation != nil {
            try takeOverSlot(operationId)
        } else {
            try claimSlot(.operation(operationId))
        }
        localSequence += 1
        options.caches.writeStarting()
        let signal = StopSignal()
        localStops[operationId] = signal
        localActions[operationId] = action
        attachSender(operationId, window)
        let operation = LocalWriteOperation(
            operationId: operationId, action: action, signal: signal, coordinator: self)
        emitLocalWriteOperationEvent(operation.progress(.queued))
        Task { [weak self] in
            do {
                try await execute(operation)
            } catch {
                self?.options.logError("[browsey] local write operation failed unexpectedly", error)
                // Normally the operation's end was sent already. Should it have stopped before, every window is told
                // it failed: each would otherwise wait for it, refusing to start anything else.
                if self?.localActions[operationId] != nil {
                    self?.emitUnexpectedEnd(operationId, action: action, error: error)
                }
            }
            // Normally the terminal event already released everything; this only matters if the operation stopped
            // without reaching one, which would otherwise lock writes.
            self?.releaseLocalWriteOperation(operationId)
        }
        return WriteOperationHandle(operationId: operationId)
    }

    private func emitUnexpectedEnd(_ operationId: String, action: WriteOperationAction, error: any Error) {
        let now = Date()
        let message =
            "\(ProgressCardText.title(action, result: true)) stopped before it finished. \(describeCopyPasteError(error))"
        emitLocalWriteOperationEvent(
            WriteOperationEvent(
                operationId: operationId, action: action, status: .failed,
                result: LocalWriteResults.result(
                    operationId: operationId, action: action, targetPath: nil, startedAt: now, finishedAt: now,
                    totalItemCount: 0, completedItemCount: 0, items: [], status: .failed, error: message)))
    }

    private func releaseLocalWriteOperation(_ operationId: String) {
        detachSender(operationId)
        localStops[operationId] = nil
        localActions[operationId] = nil
        freeWriteSlot(.operation(operationId))
    }

    /// `changedWhole`: folders the write changed inside without naming what (the folder holding one an Undo of a merge
    /// put items back out of), whose folder sizes are forgotten at and inside.
    func emitLocalWriteOperationEvent(
        _ event: WriteOperationEvent, removedItems: [RemovedItem] = [], addedItems: [AddedItem] = [],
        undoLog: UndoLog? = nil, changedWhole: [DiskPath] = []
    ) {
        let operationId = event.operationId
        let sender = senders[operationId]
        // Release the operation before telling the window, so a window reacting to the final event can start the
        // next write.
        if event.status.isTerminal {
            forgetWritten(event, removedItems: removedItems, addedItems: addedItems, changedWhole: changedWhole)
            options.caches.writeEnded()
            if let undoLog {
                recordFinishedWrite(
                    FinishedWrite(action: .write(event.action), log: undoLog, items: event.result?.items ?? []))
            }
            releaseLocalWriteOperation(operationId)
        }
        if let sender {
            deliverProgress(operationId, status: event.status, asksUser: false) { [weak self] in
                self?.sendProgress(sender, event)
            }
        } else {
            forgetProgress(operationId)
        }
    }

    /// What a local write changed, forgotten: the listings, and the folder sizes it changed (`WriteEffects`). A rename
    /// within folders keeps the sizes under the new names, and those of the folders above; a write that made new items
    /// and changed nothing else takes them into the sizes above.
    private func forgetWritten(
        _ event: WriteOperationEvent, removedItems: [RemovedItem], addedItems: [AddedItem], changedWhole: [DiskPath]
    ) {
        guard let result = event.result else {
            forgetCachedResponses(changedWhole, removedItems)
            return
        }
        if removedItems.isEmpty, changedWhole.isEmpty {
            if addedItems.isEmpty,
                let moves = WriteEffects.renamesWithinFolders(action: event.action, items: result.items.map(\.effect))
            {
                options.caches.renamed(moves)
                return
            }
            if !addedItems.isEmpty, Self.madeOnly(addedItems, result.items) {
                options.caches.added(addedItems)
                return
            }
        }
        // A path an item went from is taken off the sizes, not forgotten; unless another item came to it (an Undo of a
        // Replace takes the new item away and puts the old one back there).
        // Nor a folder the write took items out of, or put items in, before it removed it (an Undo of New Folder with
        // Selection): its size counts what it held when measured, which the Trash would take in.
        let arrived = Set(result.items.compactMap(\.destinationPath))
        let removedPaths = Set(removedItems.map { $0.path }).subtracting(arrived)
            .subtracting(Self.holdingItems(of: result.items, among: removedItems))
        let changed = WriteEffects.pathsChangedForFolderSizes(
            action: event.action, targetPath: result.targetPath, items: result.items.map(\.effect),
            trashedPaths: result.trashedPaths ?? [])
        forgetCachedResponses(changed.filter { !removedPaths.contains($0) } + changedWhole, removedItems)
    }
}

extension WriteCoordinator {
    /// The removed paths that hold a place an item of the write went from or to. Each item's folders are looked at,
    /// not every pair, as an Undo of a paste removes thousands.
    nonisolated static func holdingItems(of items: [WriteOperationItem], among removed: [RemovedItem]) -> Set<DiskPath>
    {
        guard !removed.isEmpty else { return [] }
        let removedPaths = Set(removed.map(\.path))
        var holding = Set<DiskPath>()
        for item in items {
            for path in [item.sourcePath, item.destinationPath].compactMap({ $0 }) where !path.string.isEmpty {
                var folder = path.parent
                while !folder.isRoot, !folder.string.isEmpty {
                    if removedPaths.contains(folder) { holding.insert(folder) }
                    let above = folder.parent
                    if above == folder { break }
                    folder = above
                }
            }
        }
        return holding
    }

    /// Whether a write's items are the new items it says it made and nothing else: each finished, with no old path.
    nonisolated static func madeOnly(_ added: [AddedItem], _ items: [WriteOperationItem]) -> Bool {
        let made = Set(added.map { $0.path })
        return items.count == made.count && added.count == made.count
            && items.allSatisfy { item in
                item.status == .completed && (item.sourcePath?.string ?? "").isEmpty
                    && item.destinationPath.map { made.contains($0) } == true
            }
    }
}

/// How a local operation's result is put together.
public enum LocalWriteResults {
    public static func result(
        operationId: String, action: WriteOperationAction, targetPath: DiskPath?, startedAt: Date, finishedAt: Date,
        totalItemCount: Int, completedItemCount: Int, items: [WriteOperationItem], status: WriteOperationStatus,
        error: String?
    ) -> WriteOperationResult {
        WriteOperationResult(
            operationId: operationId, action: action, status: status, targetPath: targetPath, startedAt: startedAt,
            finishedAt: finishedAt,
            summary: CopyPasteOperationSummary(
                topLevelItemCount: items.count, totalItemCount: totalItemCount, completedItemCount: completedItemCount,
                failedItemCount: items.filter { $0.status == .failed }.count,
                skippedItemCount: items.filter { $0.status == .skipped }.count,
                cancelledItemCount: items.filter { $0.status == .cancelled }.count, completedByteCount: 0,
                totalBytes: nil),
            items: items, error: error)
    }

    public static func terminalStatus(cancelled: Bool, completedItemCount: Int, failedItemCount: Int)
        -> WriteOperationStatus
    {
        if cancelled {
            return completedItemCount > 0 ? .partial : .cancelled
        }
        if failedItemCount > 0 {
            return completedItemCount > 0 ? .partial : .failed
        }
        return .completed
    }

    /// "Stopped after 2 items were moved to the Trash." (`done` is "moved to the Trash",
    /// "deleted", "renamed"…).
    public static func stoppedMessage(_ doneCount: Int, _ done: String) -> String {
        if doneCount == 0 {
            return "Stopped before any item was \(done)."
        }
        return "Stopped after \(doneCount == 1 ? "1 item was" : "\(FormatLocale.count(doneCount)) items were") \(done)."
    }

    /// The items a stopped Trash or delete never reached, each listed, so the result counts
    /// everything that was left alone.
    public static func notStartedItems(_ paths: [DiskPath]) -> [WriteOperationItem] {
        paths.map {
            WriteOperationItem(
                sourcePath: $0, destinationPath: nil, status: .cancelled,
                error: "Not reached before the stop.")
        }
    }
}
