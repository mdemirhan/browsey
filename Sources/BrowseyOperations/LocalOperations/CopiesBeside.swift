// The copies a rename or New Folder with Selection makes along the way: a sidecar two pictures share, when only one of
// them goes, so each keeps one
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

extension LocalOperations {
    /// What copying one file came to: its item for the result, a copy (`mode` `.copy`, so no window follows it as a
    /// move), and when it was made, the step Undo takes it back by.
    struct MadeCopy: Sendable {
        var item: WriteOperationItem
        var step: UndoStep?
    }

    /// Copies the file at `source` to `destination` with its metadata, never over an item there; a name taken is
    /// said, never numbered. The copy is made under a hidden name beside `destination` and takes its name only once
    /// it is whole, by a rename that never replaces an item: a copy that failed or was stopped leaves nothing, under
    /// the new name or the hidden one, and an item put at the new name meanwhile is someone else's and is never
    /// touched. `stop` stops it part way. `journal` writes a large copy down while it is under its hidden name, so
    /// the next start removes one a crash left. Blocks on the disk: call it off the main thread.
    static func copyFile(
        _ source: DiskPath, to destination: DiskPath, _ fileSystem: any LocalWriteFileSystem, stop: StopSignal? = nil,
        journal: (any WriteJournal)? = nil, foldersChecked: FoldersChecked = FoldersChecked(),
        madeNames: RunMadeNames = RunMadeNames()
    ) -> MadeCopy {
        do {
            try copyUnderHiddenName(
                source, to: destination, fileSystem, stop: stop, journal: journal, foldersChecked: foldersChecked)
        } catch {
            if isAbortError(error) {
                return stoppedCopies([source])[0]
            }
            return MadeCopy(
                item: WriteOperationItem(
                    sourcePath: source, destinationPath: destination, status: .failed,
                    error: describeWriteError(
                        error, missing: source.name, existing: destination.name),
                    mode: .copy),
                step: nil)
        }
        // Read under its new name: Undo knows the copy as the item that took it.
        let copy = madeNames.held(destination, fileSystem)
        let made = readItemIdAndStamp(StampReader(fileSystem), copy)
        return MadeCopy(
            item: WriteOperationItem(
                sourcePath: source, destinationPath: copy, status: .completed, mode: .copy),
            step: UndoStep.created(path: copy, id: made.id, stamp: made.stamp))
    }

    /// Copies `source` under a hidden name beside `destination` (`temporarySiblingPath`), then renames it to
    /// `destination`, failing with EEXIST where an item has that name. Whatever fails, the hidden copy is removed.
    private static func copyUnderHiddenName(
        _ source: DiskPath, to destination: DiskPath, _ fileSystem: some LocalWriteFileSystem, stop: StopSignal?,
        journal: (any WriteJournal)?, foldersChecked: FoldersChecked
    ) throws {
        // A name taken already is said at once, as a paste's is, with no copy made only to be cleared away again (on
        // a disk near full, the copy would fail first and say so in place of the name taken). The rename below still
        // refuses one taken meanwhile.
        if (try? fileSystem.lstat(destination)) != nil {
            throw NativeError(message: "EEXIST: \(destination)", code: .errno(EEXIST), path: destination)
        }
        // A folder that takes items but lets none be renamed or removed (a drop box) would keep the hidden copy for
        // good: nothing is made there. Two lookups of the folder, once for a run's copies into it: each a trip on a
        // share.
        try foldersChecked.assertItemsCanLeave(destination.parent, fileSystem)
        let hidden = try temporarySiblingPath(fileSystem, destination)
        // A large file is written down first, as a paste's is: cut short by a crash, the copy would take up space
        // under a hidden name, unseen, until the next start removes it. Small ones (a sidecar is a few kilobytes)
        // aren't, for speed: two writes to the journal would take longer than the copy itself.
        let journalId: String? =
            journal != nil && ((try? fileSystem.lstat(source))?.size ?? 0) >= journaledFileBytes
            ? randomHex(bytes: 8) : nil
        if let journal, let journalId {
            try journal.add(
                .partialFile(
                    PartialFileJournalEntry(
                        id: journalId, partialPath: hidden, finalPath: destination)))
        }
        defer {
            // Under its name, or cleared away: nothing is left to recover. One that couldn't be cleared away (its
            // disk went away) stays written down for the next start.
            if let journal, let journalId, isGone(fileSystem, hidden) {
                try? journal.remove(journalId)
            }
        }
        do {
            try fileSystem.copyFile(source, hidden, stop: stop, onProgress: nil)
        } catch {
            // The hidden name was free a moment ago and is this copy's own: what is there now is what the copy made,
            // unless the copy found the name taken. A copy of a locked file is locked too, and is unlocked to be
            // removed.
            if errorCode(error) != .errno(EEXIST), (try? fileSystem.lstat(hidden)) != nil {
                try? removeStagedItem(fileSystem, hidden)
            }
            // Nothing found: the source, unless the folder the copy goes in is what went.
            throw explainMissingFolder(fileSystem, destination, error)
        }
        do {
            // A locked file can't be renamed: the lock comes off for the rename and goes back on under the new name.
            // So does a rule against deleting it (`moveCopyExclusive`).
            let flags = try unlockForMove(fileSystem, hidden)
            try moveCopyExclusive(fileSystem, hidden, destination)
            if let flags {
                try? fileSystem.setFlags(destination, flags)
            }
        } catch {
            try? removeStagedItem(fileSystem, hidden)
            throw explainMissingFolder(fileSystem, destination, error)
        }
    }

    /// What the write does to the pictures a copy is made for, in the words that say a copy left out because none of
    /// them did it.
    enum CopiedFor: Sendable {
        /// The pictures are renamed.
        case rename
        /// The pictures go into a new folder.
        case move

        /// Why a copy made for `pictures` was left out: none of them was renamed, or went.
        func notMade(_ pictures: [DiskPath]) -> String {
            let names = pictures.map { "\u{201C}\($0.name)\u{201D}" }.joined(separator: ", ")
            switch self {
            case .rename:
                if pictures.isEmpty { return "This copy wasn\u{2019}t made, because nothing was renamed." }
                return
                    "This copy wasn\u{2019}t made, because \(names) \(pictures.count == 1 ? "wasn\u{2019}t" : "weren\u{2019}t") renamed."
            case .move:
                if pictures.isEmpty {
                    return "This copy wasn\u{2019}t made, because nothing was moved into the folder."
                }
                return
                    "This copy wasn\u{2019}t made, because \(names) \(pictures.count == 1 ? "wasn\u{2019}t" : "weren\u{2019}t") moved."
            }
        }
    }

    /// `copy`, made for `pictures`, kept where one of them was done (`done`: renamed, or gone), or where it was made
    /// for none of them in particular; otherwise the copy is removed again, which was made in this write and is its
    /// source's twin, and said not made in the words of `write`, with no step of Undo. One that can't be removed is
    /// kept, with its step. Blocks on the disk.
    static func keptCopy(
        _ copy: MadeCopy, for pictures: [DiskPath], done: Set<DiskPath>, _ write: CopiedFor,
        _ fileSystem: any LocalWriteFileSystem
    ) -> MadeCopy {
        guard case .created(let destination, let id, _) = copy.step, !pictures.isEmpty,
            !pictures.contains(where: { done.contains($0) }),
            (try? removeMadeCopy(fileSystem, destination, id: id)) != nil
        else { return copy }
        var item = copy.item
        item.status = .skipped
        item.error = write.notMade(pictures)
        return MadeCopy(item: item, step: nil)
    }

    /// Removes the copy this write made at `path`, the file with the id `id`: an item at its name that isn't that file
    /// (put there since by someone else, or one whose id can't be read) is left alone. A copy of a locked file is
    /// locked too, and has its source's rule against deleting it where it has one: refused, the lock and the rule
    /// come off for the removal, and go back on if it is refused again. Blocks on the disk.
    private static func removeMadeCopy(_ fileSystem: some LocalWriteFileSystem, _ path: DiskPath, id: ItemId?) throws {
        guard let id, readItemId({ try fileSystem.lstat($0) }, path) == id else {
            throw OperationError("\u{201C}\(path.name)\u{201D} isn\u{2019}t the copy made.")
        }
        let refusal: any Error
        do {
            try fileSystem.rm(path, recursive: false, force: false)
            return
        } catch {
            let code = errorCode(error)
            guard code == .errno(EACCES) || code == .errno(EPERM) else { throw error }
            refusal = error
        }
        let flags = (try? fileSystem.getFlags(path)) ?? 0
        let locked = flags & CopyPasteErrors.userLockFlags != 0
        let rule = ((try? fileSystem.getAcl(path)) ?? nil).flatMap { $0.contains(":deny:") ? $0 : nil }
        // Neither locked nor denied: what refused it is something else, which nothing here takes off.
        guard locked || rule != nil else { throw refusal }
        if locked {
            try fileSystem.setFlags(path, flags & ~CopyPasteErrors.userLockFlags)
        }
        do {
            if rule != nil {
                try fileSystem.setAcl(path, nil)
            }
            try fileSystem.rm(path, recursive: false, force: false)
        } catch {
            // Kept, as it was made: with its step, Undo takes it away as it would any copy.
            if rule != nil {
                try? fileSystem.setAcl(path, rule)
            }
            if locked {
                try? fileSystem.setFlags(path, flags)
            }
            throw error
        }
    }

    /// Each of `copies` (a source and the path of its copy) made in turn, until `signal` stops them; those not begun
    /// are said so. `journal` as for `copyFile`. `madeNames` is the run's, so a folder its other steps made something
    /// in isn't looked at again.
    static func copyFiles(
        _ copies: [(source: DiskPath, destination: DiskPath)], _ fileSystem: any LocalWriteFileSystem,
        signal: StopSignal,
        journal: (any WriteJournal)? = nil, madeNames: RunMadeNames
    ) -> [MadeCopy] {
        var made: [MadeCopy] = []
        let foldersChecked = FoldersChecked()
        for (index, copy) in copies.enumerated() {
            if signal.isStopped {
                made += stoppedCopies(copies[index...].map(\.source))
                break
            }
            made.append(
                copyFile(
                    copy.source, to: copy.destination, fileSystem, stop: signal, journal: journal,
                    foldersChecked: foldersChecked, madeNames: madeNames))
        }
        return made
    }

    /// The folders a run of copies found to let items be renamed and removed (`assertItemsCanLeave`), each asked once
    /// for the run. Used on the run's one thread.
    final class FoldersChecked {
        private var checked = Set<DiskPath>()

        func assertItemsCanLeave(_ folder: DiskPath, _ fileSystem: some LocalWriteFileSystem) throws {
            guard !checked.contains(folder) else { return }
            try fileSystem.assertItemsCanLeave(folder)
            checked.insert(folder)
        }
    }

    /// The copies of `sources` a stop kept from being made: nothing of them is left.
    private static func stoppedCopies(_ sources: [DiskPath]) -> [MadeCopy] {
        LocalWriteResults.notStartedItems(sources).map {
            var item = $0
            item.mode = .copy
            return MadeCopy(item: item, step: nil)
        }
    }
}
