import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// How making one alias went, on the disk.
private enum MadeAlias: Sendable {
    case made(DiskPath)
    case failed(String)
}

/// What Make Alias or Make Symbolic Link makes: the action its card and Undo name, how each is named beside its
/// original, and what a stop says was done.
struct MadeLinkKind: Sendable {
    var action: WriteOperationAction
    var name: @Sendable (String) -> String
    var stoppedDone: String

    static let alias = MadeLinkKind(action: .makeAlias, name: MakeAlias.name(for:), stoppedDone: MakeAlias.stoppedDone)
    static let symbolicLink = MadeLinkKind(
        action: .makeSymbolicLink, name: MakeAlias.symbolicLinkName(for:),
        stoppedDone: MakeAlias.symbolicLinkStoppedDone)
}

extension WriteCoordinator {
    /// What writes an alias of an item at a path: the system's bookmark file, as Finder's Make Alias writes, unless a
    /// test gives its own.
    public typealias AliasWriter = @Sendable (_ original: DiskPath, _ aliasPath: DiskPath) throws -> Void

    /// Make Alias: an alias of each item beside it, or in `folder` (Make Alias In…), named as Finder names one
    /// ("Report.pdf alias", then "Report.pdf alias 2") wherever it is made; nothing is replaced and the items are left
    /// as they are. One item that can't have one doesn't keep the others from theirs; only stopping stops the rest.
    /// One Undo moves the aliases to the Trash.
    @discardableResult
    public func makeAliases(
        paths requested: [DiskPath], into folder: DiskPath? = nil, window: any WriteOperationWindow,
        write: @escaping AliasWriter = { original, aliasPath in
            try Links.writeAlias(of: original, at: aliasPath)
        }
    ) async throws -> WriteOperationHandle {
        try await makeLinks(.alias, paths: requested, into: folder, relative: false, window: window, write: write)
    }

    /// Make Symbolic Link: a symbolic link to each item beside it, or in `folder` (Make Symbolic Link In…), holding the
    /// item's whole path, so it still leads there wherever it is moved; or, `relative`, the way to the item from the
    /// link's folder, so it still leads there when both move together (`Links.writeRelativeSymbolicLink`). Named as an
    /// alias is ("Report.pdf symlink", then "Report.pdf symlink 2"). As Make Alias in all else.
    @discardableResult
    public func makeSymbolicLinks(
        paths requested: [DiskPath], into folder: DiskPath? = nil, relative: Bool = false,
        window: any WriteOperationWindow, write: AliasWriter? = nil
    ) async throws -> WriteOperationHandle {
        let write: AliasWriter =
            write
            ?? { original, linkPath in
                if relative {
                    try Links.writeRelativeSymbolicLink(to: original, at: linkPath)
                } else {
                    try Links.writeSymbolicLink(to: original, at: linkPath)
                }
            }
        return try await makeLinks(
            .symbolicLink, paths: requested, into: folder, relative: relative, window: window, write: write)
    }

    /// `destination` is the folder they are all made in, nil for beside each item.
    private func makeLinks(
        _ kind: MadeLinkKind, paths requested: [DiskPath], into chosen: DiskPath?, relative: Bool,
        window: any WriteOperationWindow, write: @escaping AliasWriter
    ) async throws -> WriteOperationHandle {
        let paths = requested.map(\.resolved)
        let destination = chosen?.resolved
        guard !paths.isEmpty else { throw WriteCoordinatorError("There are no items to make links to.") }
        var folders: [DiskPath] = []
        // By the folders' bytes: two names that differ only in how an accent is spelled are two folders.
        for folder in destination.map({ [$0] }) ?? paths.map(\.parent) where !folders.contains(folder) {
            try WriteGuards.assertNotIntoTrash(folder, verb: "made in", homePath: homePath)
            folders.append(folder)
        }
        // A folder chosen that takes no new item, or on another disk than an item a relative link would lead to, is
        // said before anything starts, not once for each item.
        if let destination {
            let fileSystem = self.fileSystem
            do {
                try await LocalOperations.onDisk {
                    try fileSystem.canModifyFolder(destination)
                    if relative,
                        let refusal = paths.lazy.compactMap({
                            Links.relativeLinkRefusal(to: $0, in: destination)
                        }).first
                    {
                        throw refusal
                    }
                }
            } catch let refusal as RelativeLinkError {
                throw WriteCoordinatorError(refusal.errorDescription ?? "")
            } catch {
                throw WriteCoordinatorError(LocalOperations.describeWriteError(error, missing: destination.name))
            }
        }
        // The folder the aliases are selected in once they are made, when they are all in one.
        let targetPath = folders.count == 1 ? folders[0] : nil
        return try await prepareWithReservedSlot {
        } then: { _, reservation in
            let fileSystem = self.fileSystem
            // As for a copy: undoing it would mean deleting them, on a disk without a Trash.
            let undoable: @MainActor () -> Bool = { [weak self] in
                guard let self else { return false }
                return folders.allSatisfy { self.canBeTrashed(in: $0) }
            }
            return try queueLocalWriteOperation(action: kind.action, window: window, reservation: reservation) {
                local in
                await Self.executeMakeLinks(
                    kind, paths, into: destination, relative: relative, targetPath: targetPath, local,
                    fileSystem, write: write, undoable: undoable)
            }
        }
    }

    static func executeMakeLinks(
        _ kind: MadeLinkKind, _ paths: [DiskPath], into destination: DiskPath?, relative: Bool = false,
        targetPath: DiskPath?, _ operation: LocalWriteOperation,
        _ fileSystem: any LocalWriteFileSystem, write: @escaping AliasWriter, undoable: @MainActor () -> Bool
    ) async {
        let startedAt = Date()
        var items: [WriteOperationItem] = []
        var completedItemCount = 0
        var cancelled = false
        // One unit per alias, so one that changed since doesn't keep the others from the Trash.
        var units: [UndoUnit] = []
        for (index, path) in paths.enumerated() {
            if operation.signal.isStopped {
                cancelled = true
                items += LocalWriteResults.notStartedItems(Array(paths[index...]))
                break
            }
            operation.emit(
                operation.progress(
                    .running, completedItemCount: completedItemCount, totalItemCount: paths.count,
                    currentSourcePath: path))
            switch await LocalOperations.onDisk({
                makeOne(path, in: destination ?? path.parent, kind.name, fileSystem, write)
            }) {
            case .failed(let message):
                items.append(
                    WriteOperationItem(sourcePath: path, destinationPath: nil, status: .failed, error: message))
            case .made(let destinationPath):
                units.append(UndoUnit(steps: [await createdStep(destinationPath, fileSystem)]))
                completedItemCount += 1
                items.append(
                    WriteOperationItem(sourcePath: path, destinationPath: destinationPath, status: .completed))
            }
        }
        let failedItemCount = items.filter { $0.status == .failed }.count
        let status = LocalWriteResults.terminalStatus(
            cancelled: cancelled, completedItemCount: completedItemCount, failedItemCount: failedItemCount)
        let error: String? =
            cancelled
            ? LocalWriteResults.stoppedMessage(completedItemCount, kind.stoppedDone)
            : failedItemCount > 0 ? items.first { $0.status == .failed }?.error : nil
        var result = LocalWriteResults.result(
            operationId: operation.operationId, action: kind.action, targetPath: targetPath, startedAt: startedAt,
            finishedAt: Date(), totalItemCount: paths.count, completedItemCount: completedItemCount, items: items,
            status: status, error: error)
        result.linksAreRelative = relative
        let undoLog: UndoLog? =
            units.isEmpty ? nil : undoable() ? .undoable(units: units) : .notUndoable(reason: .noTrash)
        operation.emit(
            operation.progress(
                status, completedItemCount: completedItemCount, totalItemCount: paths.count, result: result),
            undoLog: undoLog)
    }

    /// One alias or link of `path` in `folder`, on the disk: written under a hidden name, then given the first free one
    /// of its own, so a half written alias never shows.
    private nonisolated static func makeOne(
        _ path: DiskPath, in folder: DiskPath, _ naming: (String) -> String, _ fileSystem: any LocalWriteFileSystem,
        _ write: AliasWriter
    ) -> MadeAlias {
        do {
            try fileSystem.canModifyFolder(folder)
        } catch {
            return .failed(LocalOperations.describeWriteError(error, missing: folder.name))
        }
        // The item is still there: a symbolic link is written whether its original is or not, and would be one that
        // leads nowhere. Looked at as it is, so a link to a link that leads nowhere is still made.
        do {
            _ = try fileSystem.lstat(path)
        } catch {
            return .failed(LocalOperations.describeWriteError(error, missing: path.name))
        }
        let name = naming(path.name)
        let partial = partialFilePath(for: folder.appending(name))
        do {
            try write(path, partial)
        } catch let refusal as RelativeLinkError {
            try? fileSystem.rm(partial, recursive: false, force: true)
            return .failed(refusal.errorDescription ?? "")
        } catch {
            try? fileSystem.rm(partial, recursive: false, force: true)
            return .failed(LocalOperations.describeWriteError(error, missing: path.name))
        }
        do {
            // Numbered after the whole name, as Finder numbers aliases: "Report.pdf alias 2", "Report.pdf symlink 2".
            return .made(try place(partial, in: folder, named: name, isFolder: true, fileSystem))
        } catch {
            try? fileSystem.rm(partial, recursive: false, force: true)
            return .failed(
                LocalOperations.describeWriteError(error, missing: folder.name, existing: name))
        }
    }
}
