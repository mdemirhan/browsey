import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// A file copied into the new folder beside the items moved: a sidecar two pictures share when only one of them goes
/// in, so each keeps one. It is made only once one of the pictures it is copied for went in.
public struct NewFolderCopy: Equatable, Sendable {
    public var path: DiskPath
    /// The items moved it goes in with; empty for a copy made whenever anything went in.
    public var pictures: [DiskPath]

    public init(path: DiskPath, pictures: [DiskPath] = []) {
        self.path = path
        self.pictures = pictures
    }
}

/// A New Folder with Selection checked and ready to run: the folder to make and the items to move into it, all in
/// the folder that holds them.
struct PreparedFolderWithSelection: Sendable {
    var folderPath: DiskPath
    var itemPaths: [DiskPath]
    /// Files of that folder copied into the new one, after the moves.
    var copies: [NewFolderCopy] = []
}

extension WriteCoordinator {
    /// Makes a folder in `parentDirectoryPath` ("untitled folder", or the next free name) and moves `itemPaths`, items
    /// of that folder, into it. `copies`, files of that folder too, are copied into it instead: a sidecar two pictures
    /// share when only one of them goes in, so each keeps one, made only once one of its pictures went in. One Undo
    /// moves them back out, takes the copies away and the folder.
    @discardableResult
    public func newFolderWithSelection(
        parentDirectoryPath: DiskPath, itemPaths: [DiskPath], copies: [NewFolderCopy] = [], folderName: String,
        window: any WriteOperationWindow, stop: StopSignal? = nil
    ) async throws -> WriteOperationHandle {
        if let refusal = ItemNames.error(for: folderName) {
            throw WriteCoordinatorError(refusal)
        }
        let parent = parentDirectoryPath.resolved
        let items = Paths.withoutNestedPaths(itemPaths.map(\.resolved))
        guard !items.isEmpty else { throw WriteCoordinatorError("Select the items to put in the new folder.") }
        // Each a rename in the one folder, so one disk: never a copy.
        let moved = Set(items)
        let copies = copies.map { NewFolderCopy(path: $0.path.resolved, pictures: $0.pictures.map(\.resolved)) }
            .filter { !moved.contains($0.path) }
        let copied = copies.map(\.path)
        guard (items + copied).allSatisfy({ $0.parent == parent }) else {
            throw WriteCoordinatorError("The items have to be in the folder the new folder is made in.")
        }
        try WriteGuards.assertNotProtectedPath(items + copied, homePath: homePath)
        try WriteGuards.assertNotAlreadyInTrash(items, homePath: homePath)
        return try await prepareWithReservedSlot(stop: stop) {
            try await self.assertNotSystemLocation(items, verb: "moved")
            let folderPath = try await self.prepareNewItem(
                parentDirectoryPath: parent, name: folderName, nextFreeName: true, nextFree: Self.nextFreeFolderPath)
            return PreparedFolderWithSelection(folderPath: folderPath, itemPaths: items, copies: copies)
        } then: { prepared, reservation in
            let fileSystem = self.fileSystem
            let journal = self.options.writeJournal
            // As for New Folder: undoing it puts the folder in the Trash.
            let undoable: @MainActor () -> Bool = { [weak self] in
                self?.canBeTrashed(in: prepared.folderPath.parent) ?? false
            }
            return try queueLocalWriteOperation(
                action: .newFolderWithSelection, window: window, reservation: reservation
            ) { local in
                await Self.executeNewFolderWithSelection(
                    prepared, local, fileSystem, journal: journal, undoable: undoable)
            }
        }
    }

    static func executeNewFolderWithSelection(
        _ prepared: PreparedFolderWithSelection, _ operation: LocalWriteOperation,
        _ fileSystem: any LocalWriteFileSystem, journal: (any WriteJournal)?, undoable: @MainActor () -> Bool
    ) async {
        let folderPath = prepared.folderPath
        let paths = prepared.itemPaths
        let startedAt = Date()
        let totalItemCount = paths.count + prepared.copies.count
        do {
            try operation.signal.throwIfStopped()
            operation.emit(
                operation.progress(.running, totalItemCount: totalItemCount, currentDestinationPath: folderPath))
            try await LocalOperations.onDisk { try fileSystem.mkdir(folderPath) }
        } catch {
            let cancelled = error is StopError || operation.signal.isStopped
            let message =
                cancelled
                ? "Stopped before anything was changed."
                : LocalOperations.describeWriteError(
                    error, missing: folderPath.parent.name,
                    existing: folderPath.name)
            // Not begun, the copies with the items; the folder that couldn't be made fails them all, and the write
            // with them, rather than ending as if it had done what it was asked.
            var items = LocalWriteResults.notStartedItems(paths) + notMade(prepared.copies.map(\.path))
            if !cancelled {
                for index in items.indices {
                    items[index].status = .failed
                    items[index].error = message
                }
            }
            finish(
                operation, startedAt: startedAt, folderPath: folderPath, totalItemCount: totalItemCount,
                items: items, completedItemCount: 0, cancelled: cancelled, error: message, undoLog: nil)
            return
        }
        // How the folder looked empty: Undo takes it away once the items are back out of it, and asks first when
        // something else was put in it since.
        let asked = folderPath
        let madeNames = RunMadeNames()
        let (folder, created) = await LocalOperations.onDisk { () -> (DiskPath, UndoStep) in
            let folder = madeNames.held(asked, fileSystem)
            let created = UndoStep.created(
                path: folder, id: readItemId({ try fileSystem.lstat($0) }, folder),
                stamp: readItemStamp(StampReader(fileSystem), folder))
            return (folder, created)
        }
        let parentId = await LocalOperations.onDisk { readFolderId({ try fileSystem.stat($0) }, folder.parent) }
        var steps: [UndoStep] = [created]
        var items: [WriteOperationItem] = []
        var completedItemCount = 0
        var cancelled = false
        var went = Set<DiskPath>()
        // One item that can't be moved doesn't keep the others out; only stopping stops the rest.
        for (index, path) in paths.enumerated() {
            if operation.signal.isStopped {
                cancelled = true
                items += LocalWriteResults.notStartedItems(Array(paths[index...]))
                break
            }
            operation.emit(
                operation.progress(
                    .running, completedItemCount: completedItemCount, totalItemCount: totalItemCount,
                    currentSourcePath: path, currentDestinationPath: folder))
            let destinationPath = folder.appending(path.name)
            let moved = await LocalOperations.onDisk { () -> Result<(UndoStep, DiskPath), WriteCoordinatorError> in
                // Read before the move: Undo puts it back under its own name, however it was spelled when chosen.
                let ownPath = pathAsOnDisk(path)
                let (from, to) = (path, destinationPath)
                do {
                    try fileSystem.renameExclusive(from, to)
                } catch {
                    let flags = { @Sendable (path: DiskPath) in try fileSystem.getFlags(path) }
                    let locked = findLockedRefusal(flags, error, [path, path.parent])?.message
                    return .failure(
                        WriteCoordinatorError(
                            locked
                                ?? LocalOperations.describeWriteError(
                                    error, missing: path.name,
                                    existing: destinationPath.name)))
                }
                let made = madeNames.held(to, fileSystem)
                let item = readItemRef({ try fileSystem.lstat($0) }, made)
                let step = UndoStep.moved(
                    UndoStep.Moved(from: ownPath, to: made, id: item.id, itemKind: item.kind, parentId: parentId))
                return .success((step, made))
            }
            switch moved {
            case .success(let (step, made)):
                steps.append(step)
                completedItemCount += 1
                went.insert(path)
                items.append(WriteOperationItem(sourcePath: path, destinationPath: made, status: .completed))
            case .failure(let failure):
                items.append(
                    WriteOperationItem(
                        sourcePath: path, destinationPath: destinationPath, status: .failed, error: failure.message))
            }
        }
        // The copies, once what they belong with is in: only while something went in, and each only where one of
        // its pictures did, so no copy is in the folder without its picture. Stopped before anything went, they are
        // said not reached; otherwise each left out says whose going it waited for.
        if completedItemCount == 0 && cancelled {
            items += notMade(prepared.copies.map(\.path))
        } else if !prepared.copies.isEmpty {
            let wanted = prepared.copies.filter { copy in
                completedItemCount > 0
                    && (copy.pictures.isEmpty || copy.pictures.contains { went.contains($0) })
            }
            for copy in prepared.copies where !wanted.contains(copy) {
                items.append(
                    WriteOperationItem(
                        sourcePath: copy.path, destinationPath: nil, status: .skipped,
                        error: LocalOperations.CopiedFor.move.notMade(copy.pictures), mode: .copy))
            }
            let copies = wanted.map {
                (source: $0.path, destination: folder.appending($0.path.name))
            }
            let signal = operation.signal
            let made = await LocalOperations.onDisk {
                LocalOperations.copyFiles(copies, fileSystem, signal: signal, journal: journal, madeNames: madeNames)
            }
            for copy in made {
                items.append(copy.item)
                if let step = copy.step {
                    steps.append(step)
                    completedItemCount += 1
                }
            }
            // A stop that kept a copy from being made ends the write as stopped, as one during the moves does. One
            // that came after the last copy was made kept nothing from being done.
            if made.contains(where: { $0.item.status == .cancelled }) {
                cancelled = true
            }
        }
        // Nothing went in: the empty folder goes too, so nothing has changed.
        if completedItemCount == 0 {
            let removed = await LocalOperations.onDisk { (try? fileSystem.rmdir(folder)) != nil }
            if removed {
                let error =
                    cancelled ? "Stopped before anything was changed." : (items.first { $0.status == .failed }?.error)
                finish(
                    operation, startedAt: startedAt, folderPath: folder, totalItemCount: totalItemCount,
                    items: items, completedItemCount: 0, cancelled: cancelled, error: error, undoLog: nil)
                return
            }
        }
        let failedItemCount = items.filter { $0.status == .failed }.count
        let error: String? =
            cancelled
            ? LocalWriteResults.stoppedMessage(completedItemCount, "moved into the new folder")
            : failedItemCount > 0 ? items.first { $0.status == .failed }?.error : nil
        finish(
            operation, startedAt: startedAt, folderPath: folder, totalItemCount: totalItemCount, items: items,
            completedItemCount: completedItemCount, cancelled: cancelled, error: error,
            undoLog: undoable() ? .undoable(units: [UndoUnit(steps: steps)]) : .notUndoable(reason: .noTrash))
    }

    /// The copies a write didn't come to, said as items not begun.
    private static func notMade(_ paths: [DiskPath]) -> [WriteOperationItem] {
        LocalWriteResults.notStartedItems(paths).map {
            var item = $0
            item.mode = .copy
            return item
        }
    }

    private static func finish(
        _ operation: LocalWriteOperation, startedAt: Date, folderPath: DiskPath, totalItemCount: Int,
        items: [WriteOperationItem], completedItemCount: Int, cancelled: Bool, error: String?, undoLog: UndoLog?
    ) {
        let failedItemCount = items.filter { $0.status == .failed }.count
        let status = LocalWriteResults.terminalStatus(
            cancelled: cancelled, completedItemCount: completedItemCount, failedItemCount: failedItemCount)
        let result = LocalWriteResults.result(
            operationId: operation.operationId, action: operation.action, targetPath: folderPath,
            startedAt: startedAt, finishedAt: Date(), totalItemCount: totalItemCount,
            completedItemCount: completedItemCount, items: items, status: status, error: error)
        operation.emit(
            operation.progress(
                status, completedItemCount: completedItemCount, totalItemCount: totalItemCount,
                currentDestinationPath: folderPath, result: result),
            undoLog: undoLog)
    }
}
