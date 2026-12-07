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
    /// said, never numbered. `stop` stops it part way. A copy that failed or was stopped leaves nothing under the
    /// new name: what it had made there is removed (an item there before it is someone else's, and is left).
    /// Blocks on the disk: call it off the main thread.
    static func copyFile(
        _ source: String, to destination: String, _ fileSystem: any LocalWriteFileSystem, stop: StopSignal? = nil
    ) -> MadeCopy {
        let wasThere = (try? fileSystem.lstat(destination)) != nil
        do {
            try fileSystem.copyFile(source, destination, stop: stop, onProgress: nil)
        } catch {
            // A name taken as the copy began is someone else's item, put there since the look before it: the copy,
            // which never writes over an item, made nothing there. Otherwise what it made is removed, unlocked first,
            // as a copy of a locked file is locked too.
            if !wasThere, errorCode(error) != .errno(EEXIST), let made = try? fileSystem.lstat(destination),
                made.type == .file
            {
                try? removeStagedItem(fileSystem, destination)
            }
            if isAbortError(error) {
                return stoppedCopies([source])[0]
            }
            return MadeCopy(
                item: WriteOperationItem(
                    sourcePath: source, destinationPath: destination, status: .failed,
                    error: describeWriteError(
                        error, missing: NodePath.basename(source), existing: NodePath.basename(destination)),
                    mode: .copy),
                step: nil)
        }
        let step = UndoStep.created(
            path: destination, id: readItemId({ try fileSystem.lstat($0) }, destination),
            stamp: readItemStamp(StampReader(fileSystem), destination))
        return MadeCopy(
            item: WriteOperationItem(
                sourcePath: source, destinationPath: destination, status: .completed, mode: .copy),
            step: step)
    }

    /// What the write does to the pictures a copy is made for, in the words that say a copy left out because none of
    /// them did it.
    enum CopiedFor: Sendable {
        /// The pictures are renamed.
        case rename
        /// The pictures go into a new folder.
        case move

        /// Why a copy made for `pictures` was left out: none of them was renamed, or went.
        func notMade(_ pictures: [String]) -> String {
            let names = pictures.map { "\u{201C}\(NodePath.basename($0))\u{201D}" }.joined(separator: ", ")
            switch self {
            case .rename:
                if pictures.isEmpty { return "Not made: nothing was renamed." }
                return "Not made: \(names) \(pictures.count == 1 ? "wasn\u{2019}t" : "weren\u{2019}t") renamed."
            case .move:
                if pictures.isEmpty { return "Not made: nothing went in." }
                return "Not made: \(names) didn\u{2019}t go."
            }
        }
    }

    /// `copy`, made for `pictures`, kept where one of them was done (`done`: renamed, or gone), or where it was made
    /// for none of them in particular; otherwise the copy is removed again, which was made in this write and is its
    /// source's twin, and said not made in the words of `write`, with no step of Undo. One that can't be removed is
    /// kept, with its step. Blocks on the disk.
    static func keptCopy(
        _ copy: MadeCopy, for pictures: [String], done: Set<NameKeys.Exact>, _ write: CopiedFor,
        _ fileSystem: any LocalWriteFileSystem
    ) -> MadeCopy {
        guard copy.step != nil, !pictures.isEmpty, !pictures.contains(where: { done.contains(NameKeys.Exact($0)) }),
            let destination = copy.item.destinationPath,
            (try? fileSystem.rm(destination, recursive: false, force: false)) != nil
        else { return copy }
        var item = copy.item
        item.status = .skipped
        item.error = write.notMade(pictures)
        return MadeCopy(item: item, step: nil)
    }

    /// Each of `copies` (a source and the path of its copy) made in turn, until `signal` stops them; those not begun
    /// are said so.
    static func copyFiles(
        _ copies: [(source: String, destination: String)], _ fileSystem: any LocalWriteFileSystem, signal: StopSignal
    ) -> [MadeCopy] {
        var made: [MadeCopy] = []
        for (index, copy) in copies.enumerated() {
            if signal.isStopped {
                made += stoppedCopies(copies[index...].map(\.source))
                break
            }
            made.append(copyFile(copy.source, to: copy.destination, fileSystem, stop: signal))
        }
        return made
    }

    /// The copies of `sources` a stop kept from being made: nothing of them is left.
    private static func stoppedCopies(_ sources: [String]) -> [MadeCopy] {
        LocalWriteResults.notStartedItems(sources).map {
            var item = $0
            item.mode = .copy
            return MadeCopy(item: item, step: nil)
        }
    }
}
