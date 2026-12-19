import BrowseyFoundation
import Dispatch
import Foundation
import os

public enum ReplaceRecoveryOutcome: Equatable, Sendable {
    /// The Replace had finished, or had been undone: nothing was left behind.
    case nothingLeft
    /// The old item was already in the Trash, so the new one was put in its place.
    case finished(path: DiskPath)
    /// A moved item went back where it came from.
    case restored(path: DiskPath)
    /// Both places were taken: the item was given a visible name next to the old one.
    case keptVisible(path: DiskPath)
    /// An item moved to another disk by copy has something at its place, its original still at its source: what is
    /// at the place may be the copy, whole or cut short by a disk that lost its last writes, or the item it was to
    /// replace, and the original may have lost some of its items. Nothing is moved, and the person is told.
    case foundInPlace(path: DiskPath)
    /// An item moved to another disk by copy, written down as copied whole but not yet given its name: its original
    /// is in place, so it wasn't moved, and the copy (which a disk that lost its last writes may have cut short) went
    /// to the Trash, never put in place.
    /// `placeFree`: nothing was at its place, where the item it was to replace may have gone to the Trash already.
    case copyTrashed(placeFree: Bool)
    /// Such a copy kept beside its place under a visible name (" copy"), never its own: the Trash refused it, or its
    /// original is no longer at its source, and the copy may then hold what is left of it. `sourceThere`: the
    /// original is in place.
    case copyKeptAside(path: DiskPath, sourceThere: Bool, placeFree: Bool)
    /// An unfinished copy was removed; the original is untouched.
    case removedCopy
    /// An unfinished copy, its original in place, left at start for the retry to remove (see
    /// `RecoveryOptions.leaveCopiesForLater`): the entry stays, marked as not whole, so it is never put in place.
    case copyLeftForLater
    /// A moved item's folder is gone from its disk, which is connected: the item went with it (renamed, moved or
    /// removed), so there is nothing to put in place, and the person is told.
    case folderGone
    /// The hidden item couldn't be reached (its disk isn't connected, or it can't be read): it may still be
    /// there, so the entry is kept for the next start.
    case unreachable(error: String)
    /// Another operation was writing, so nothing was touched; the entry is tried again later.
    case deferred
    case failed(error: String)

    /// Where the item is now, for the outcomes that put it somewhere.
    public var path: DiskPath? {
        switch self {
        case .finished(let path), .restored(let path), .keptVisible(let path), .foundInPlace(let path),
            .copyKeptAside(let path, _, _):
            path
        default: nil
        }
    }
}

public struct ReplaceRecovery: Equatable, Sendable {
    public var entry: ReplaceJournalEntry
    public var outcome: ReplaceRecoveryOutcome

    public init(entry: ReplaceJournalEntry, outcome: ReplaceRecoveryOutcome) {
        self.entry = entry
        self.outcome = outcome
    }
}

public enum PartialFileRecoveryOutcome: Equatable, Sendable {
    case nothingLeft, removedCopy, deferred
    case unreachable(error: String)
    case failed(error: String)
}

public struct PartialFileRecovery: Equatable, Sendable {
    public var entry: PartialFileJournalEntry
    public var outcome: PartialFileRecoveryOutcome

    public init(entry: PartialFileJournalEntry, outcome: PartialFileRecoveryOutcome) {
        self.entry = entry
        self.outcome = outcome
    }
}

/// Runs `write` only if nothing else is writing to the disk, holding everything else off until it is done, and
/// returns whether it ran at all. With `givingWay`, the write gives way instead: one of the person's writes, or
/// quitting, stops `givingWay` and goes ahead at once (`WriteCoordinator.runWriteAlone(givingWay:)`).
public typealias RunWriteAlone = @Sendable (_ givingWay: StopSignal?, _ write: () -> Void) -> Bool

/// How recovery works through its entries: a disk that doesn't answer within `answerWithinMs` is left for later,
/// and, once the app is running, each entry's changes go through `runWriteAlone`.
public struct RecoveryOptions: Sendable {
    /// A network disk that doesn't answer mustn't hold up the start: after this long its entry is left for later,
    /// as for a disk that isn't connected.
    public var answerWithinMs: Int?
    /// Once the app is running, each entry's changes go through it, so they never happen alongside a paste or any
    /// other operation. Whether the disk answers is found out first, outside it: that can take seconds and
    /// changes nothing.
    public var runWriteAlone: RunWriteAlone?
    /// What tells the disk holding a path from every other (`NativeFS.diskId`).
    public var diskId: @Sendable (DiskPath) -> String?
    /// The lookups of folders that haven't come back, from this try and those before it.
    public var lookups: DiskLookups
    /// At start: an unfinished copy whose original is in place is left (`.copyLeftForLater`), not removed. Removing
    /// it is the one thing recovery does that grows with the item (a folder of thousands of files on a slow or
    /// network disk takes minutes), and nothing waits on it: its hidden name is its own, and it is only a copy. The
    /// retry removes it, off the main thread and while nothing else is written. What must come before any other
    /// write (a moved item put in place or back, a complete copy put in place, part of a file removed) is still done.
    public var leaveCopiesForLater: Bool
    /// Stops the recovery between entries, and a copy being removed between its items (quitting while a retry runs):
    /// what isn't done keeps its entry for a later try (`.deferred`). A removal that gives way to one of the person's
    /// writes stops it too, so the rest of the try waits for the next one rather than taking the disk from that write
    /// (`recoverWrites` gives each try a signal of its own for this).
    public var stop: StopSignal?

    public init(
        answerWithinMs: Int? = nil, runWriteAlone: RunWriteAlone? = nil,
        diskId: @escaping @Sendable (DiskPath) -> String? = { NativeFS.diskId(of: $0) },
        lookups: DiskLookups = DiskLookups(), leaveCopiesForLater: Bool = false, stop: StopSignal? = nil
    ) {
        self.answerWithinMs = answerWithinMs
        self.runWriteAlone = runWriteAlone
        self.diskId = diskId
        self.lookups = lookups
        self.leaveCopiesForLater = leaveCopiesForLater
        self.stop = stop
    }
}

private let didntAnswer = "The disk didn\u{2019}t answer."

/// Finishes or undoes Replaces that were cut short (a crash, a power cut), so no item stays under the hidden name
/// it was built under. Run once at start, before any paste. `journal`, where the entries are kept, is told before a
/// complete copy is removed that it isn't whole (see `removeLeftCopy`).
public func recoverInterruptedReplaces(
    _ entries: [ReplaceJournalEntry], _ fileSystem: some WriteServiceFileSystem, _ options: RecoveryOptions = .init(),
    journal: (any WriteJournal)? = nil
) -> [ReplaceRecovery] {
    var outcomes: [ReplaceRecovery] = []
    for entry in entries {
        if options.stop?.isStopped == true {
            outcomes.append(ReplaceRecovery(entry: entry, outcome: .deferred))
            continue
        }
        if let ms = options.answerWithinMs, !allAnswerWithin(fileSystem, foldersReadFor(entry), ms, options.lookups) {
            outcomes.append(ReplaceRecovery(entry: entry, outcome: .unreachable(error: didntAnswer)))
            continue
        }
        var outcome =
            runAlone(options.runWriteAlone) { () -> ReplaceRecoveryOutcome in
                do {
                    return try recoverEntry(entry, fileSystem, options)
                } catch {
                    return .failed(error: describeCopyPasteError(error))
                }
            } ?? .deferred
        if outcome == .copyLeftForLater && !options.leaveCopiesForLater {
            outcome = removeLeftCopy(entry, fileSystem, options, journal)
        }
        outcomes.append(ReplaceRecovery(entry: entry, outcome: outcome))
    }
    return outcomes
}

/// Removes a copy that only needs taking away, its original in place: a write alone of its own that gives way to the
/// person's writes and to quitting (`options.stop`), as a folder of thousands of files on a slow disk takes minutes.
/// Stopped, what is left of the copy stays under its hidden name with its entry, for a later try to finish
/// (`.deferred`). A copy written down as complete is first written down as not whole, so what is left of it is never
/// put in place. When that can't be written (most often a full disk, which the copy may be what fills), it is removed
/// without giving way, as it may then never be left part done.
private func removeLeftCopy(
    _ entry: ReplaceJournalEntry, _ fileSystem: some WriteServiceFileSystem, _ options: RecoveryOptions,
    _ journal: (any WriteJournal)?
) -> ReplaceRecoveryOutcome {
    if options.stop?.isStopped == true {
        return .deferred
    }
    let givingWay = recordIncomplete(journal, entry, entry.staged) ? StopSignal() : nil
    let quitting = givingWay.flatMap { givingWay in options.stop?.onStop { givingWay.stop() } }
    // Stopped meanwhile: a removal that gives way would stop at once, and one that doesn't mustn't start.
    if options.stop != nil && (givingWay == nil ? options.stop?.isStopped == true : quitting == nil) {
        return .deferred
    }
    defer { options.stop?.removeHandler(quitting) }
    let removed = runAlone(options.runWriteAlone, givingWay: givingWay) { () -> ReplaceRecoveryOutcome in
        // Read for certain first, as the removal takes an item that isn't there for one removed: its disk may have
        // gone away since it was decided, or the item been taken away. The next try tells which.
        guard (try? fileSystem.lstat(entry.stagingPath)) != nil else { return .deferred }
        do {
            try removeStagedItem(fileSystem, entry.stagingPath, stop: givingWay)
            return .removedCopy
        } catch is StopError {
            return .deferred
        } catch {
            return .failed(error: describeCopyPasteError(error))
        }
    }
    // Given way to one of the person's writes (stopped by it, or refused the disk it holds): the rest of the try waits
    // for the next one, as each of its steps would take the disk from that write, or ask for it while a paste is
    // being reviewed, which would refuse the paste as busy.
    if removed == nil || givingWay?.isStopped == true {
        options.stop?.stop()
    }
    return removed ?? .deferred
}

/// Removes the parts of large files a crash cut short (see PartialFileJournalEntry). Each is a hidden file of
/// this app's own naming; anything else found there is left alone.
public func recoverPartialFiles(
    _ entries: [PartialFileJournalEntry], _ fileSystem: some WriteServiceFileSystem,
    _ options: RecoveryOptions = .init()
) -> [PartialFileRecovery] {
    var outcomes: [PartialFileRecovery] = []
    for entry in entries {
        if options.stop?.isStopped == true {
            outcomes.append(PartialFileRecovery(entry: entry, outcome: .deferred))
            continue
        }
        if let ms = options.answerWithinMs,
            !answersWithin(fileSystem, entry.partialPath.parent, ms, options.lookups)
        {
            outcomes.append(PartialFileRecovery(entry: entry, outcome: .unreachable(error: didntAnswer)))
            continue
        }
        let outcome = runAlone(options.runWriteAlone) { () -> PartialFileRecoveryOutcome in
            do {
                return try removePartialFile(entry, fileSystem, options)
            } catch {
                return .failed(error: describeCopyPasteError(error))
            }
        }
        outcomes.append(PartialFileRecovery(entry: entry, outcome: outcome ?? .deferred))
    }
    return outcomes
}

/// `write`'s value, run through `runWriteAlone` when there is one (giving way with `givingWay`); nil when it didn't
/// run.
func runAlone<T>(_ runWriteAlone: RunWriteAlone?, givingWay: StopSignal? = nil, _ write: () -> T) -> T? {
    guard let runWriteAlone else { return write() }
    var value: T?
    let ran = runWriteAlone(givingWay) { value = write() }
    return ran ? value : nil
}

private func removePartialFile(
    _ entry: PartialFileJournalEntry, _ fileSystem: some WriteServiceFileSystem, _ options: RecoveryOptions
) throws -> PartialFileRecoveryOutcome {
    let path = entry.partialPath
    do {
        _ = try fileSystem.lstat(entry.partialPath)
    } catch {
        if errorCode(error) == .errno(ENOENT) && folderIsThere(fileSystem, path) {
            // Gone from its folder, unless that folder is another disk's: it may then still be on its own.
            return folderIsOnAnotherDisk(path, disk: entry.disk, options.diskId)
                ? .unreachable(error: diskNotConnected(entry.finalPath)) : .nothingLeft
        }
        let lstat = { (path: DiskPath) in try fileSystem.lstat(path) }
        if errorCode(error) == .errno(ENOENT), folderIsGoneForGood(lstat, path, disk: entry.disk, options.diskId) {
            return .nothingLeft
        }
        return .unreachable(error: describeCopyPasteError(error))
    }
    // Only what this app names its partial files (see isStagingName).
    if !isStagingName(path.name) {
        return .nothingLeft
    }
    // A copy is locked, or carries a rule against deleting it, as its original does: those go on as it is
    // finished, and come off for it to be removed.
    try removeStagedItem(fileSystem, path)
    return .removedCopy
}

/// The hidden name this app builds an item under: "."+name+".browsey-" and 8 hex digits
/// (`/^\..*\.browsey-[0-9a-f]{8}$/su`). Recovery removes or moves nothing without it: a damaged or stale journal
/// entry could otherwise point it at someone's own file.
func isStagingName(_ name: String) -> Bool {
    let scalars = Array(name.unicodeScalars)
    let tag = Array(".browsey-".unicodeScalars)
    // ".", at least nothing, ".browsey-", 8 hex digits.
    guard scalars.count >= 1 + tag.count + 8, scalars[0] == "." else { return false }
    let hex = scalars[(scalars.count - 8)...]
    guard hex.allSatisfy({ ("0"..."9").contains($0) || ("a"..."f").contains($0) }) else { return false }
    let tagStart = scalars.count - 8 - tag.count
    return tagStart >= 1 && Array(scalars[tagStart..<(scalars.count - 8)]) == tag
}

/// Every folder recovering `entry` looks in: the hidden item's, its final place's, and for a moved item its
/// original's (on another disk, maybe), which may not answer either.
private func foldersReadFor(_ entry: ReplaceJournalEntry) -> [DiskPath] {
    var folders = [entry.stagingPath.parent, entry.finalPath.parent]
    // Only a moved item may go back where it came from; a plain copy never looks there. An item moving to another
    // disk by copy is looked for at its source too, written down as whole or not (the journal may have lost that
    // write): what recovery does with it hangs on whether its original is there.
    if entry.moved || entry.movingCopy {
        folders.append(entry.sourcePath.parent)
    }
    var seen = Set<DiskPath>()
    return folders.filter { seen.insert($0).inserted }.map { $0 }
}

/// Whether looking up each of `paths` comes back within `ms`, all looked up at once.
func allAnswerWithin(
    _ fileSystem: some WriteServiceFileSystem, _ paths: [DiskPath], _ ms: Int, _ lookups: DiskLookups
) -> Bool {
    let deadline = DispatchTime.now() + .milliseconds(ms)
    let started = paths.map { lookups.lookUp(fileSystem, $0) }
    return started.allSatisfy { $0?.wait(timeout: deadline) == .success }
}

/// Whether looking up `path` comes back (found or not) within `ms`.
func answersWithin(_ fileSystem: some IdentityFileSystem, _ path: DiskPath, _ ms: Int, _ lookups: DiskLookups) -> Bool {
    lookups.lookUp(fileSystem, path)?.wait(timeout: .now() + .milliseconds(ms)) == .success
}

/// The lookups of recovery's folders that haven't come back. Each runs on a thread of its own: one that hangs (a
/// network disk that stopped answering) is left hanging, never waited for past the time given, and holds none of the
/// threads the rest of the app's work runs on (a busy shared pool would make a disk that answers at once look as if
/// it didn't). A folder whose lookup still hangs doesn't answer this time either, at once, so the tries made every
/// minute while the app runs leave one thread hanging on it, not one more each time. One is shared by every try.
public final class DiskLookups: Sendable {
    private let out = OSAllocatedUnfairLock(initialState: Set<DiskPath>())

    public init() {}

    /// The lookups started that haven't come back.
    var stillOut: Int { out.withLock { $0.count } }

    /// Looks `path` up on a thread of its own; the semaphore is signalled once it comes back. Nil when an earlier
    /// lookup of it hasn't come back: it doesn't answer.
    fileprivate func lookUp(_ fileSystem: some IdentityFileSystem, _ path: DiskPath) -> DispatchSemaphore? {
        guard out.withLock({ $0.insert(path).inserted }) else { return nil }
        let answered = DispatchSemaphore(value: 0)
        let thread = Thread { [out] in
            _ = try? fileSystem.lstat(path)
            out.withLock { _ = $0.remove(path) }
            answered.signal()
        }
        thread.name = "Browsey disk lookup"
        thread.start()
        return answered
    }
}

private func recoverEntry(
    _ entry: ReplaceJournalEntry, _ fileSystem: some WriteServiceFileSystem, _ options: RecoveryOptions
) throws
    -> ReplaceRecoveryOutcome
{
    let (stagingPath, finalPath, sourcePath) = (entry.stagingPath, entry.finalPath, entry.sourcePath)
    // Only an item that is really gone counts as gone. A disk that isn't connected, or a folder that can't be
    // read, hides an item that may be the only copy of someone's data.
    let isDirectory: Bool
    do {
        isDirectory = try fileSystem.lstat(entry.stagingPath).isDirectory
    } catch {
        if errorCode(error) == .errno(ENOENT) && folderIsThere(fileSystem, stagingPath) {
            // The folder there is another disk's: the item may still be under its hidden name on its own disk, the
            // only copy of what was moved, so the entry waits for that disk as for one that is away.
            if folderIsOnAnotherDisk(stagingPath, disk: entry.disk, options.diskId) {
                return .unreachable(error: diskNotConnected(finalPath))
            }
            // An item moved to another disk by copy, something at its place and its original still at its source: the
            // person is told to keep the original until they've checked the place. What is there may be the copy,
            // in place and its originals not all removed yet, but a disk pulled out or a power cut before the copy
            // was written out may have cut it short, or left the item it was to replace there. That holds whether
            // or not the journal says the copy was whole: it may have lost that write. A place that can't be read
            // just now may hold it: what is there is said once it can be read, as for its source.
            let placed: NodeFingerprint
            do {
                placed =
                    entry.movingCopy
                    ? try captureFingerprintStrictly(fileSystem, finalPath) : .missing
            } catch {
                return .unreachable(error: describeCopyPasteError(error))
            }
            if placed.exists {
                let source: NodeFingerprint
                do {
                    source = try captureFingerprintStrictly(fileSystem, sourcePath)
                } catch {
                    // Its source can't be read just now: what is there is said once it can be.
                    return .unreachable(error: describeCopyPasteError(error))
                }
                if source.exists {
                    return .foundInPlace(path: finalPath)
                }
                if !folderIsThere(fileSystem, sourcePath) {
                    // Its source's disk isn't connected: whether the original is there is said once it is.
                    return .unreachable(
                        error: "The disk of \u{201C}\(sourcePath.name)\u{201D} isn\u{2019}t connected.")
                }
            }
            return .nothingLeft
        }
        let lstat = { (path: DiskPath) in try fileSystem.lstat(path) }
        if errorCode(error) == .errno(ENOENT), folderIsGoneForGood(lstat, stagingPath, disk: entry.disk, options.diskId)
        {
            // A copy went with its folder, and its original is where it was. A moved item was the only one, and a
            // move's copy may be (its original may have gone since): the person is told where to look.
            return entry.moved || entry.movingCopy ? .folderGone : .nothingLeft
        }
        return .unreachable(error: describeCopyPasteError(error))
    }
    // The hidden name was made for this Replace alone (see isStagingName): what is there is its.
    if !isStagingName(stagingPath.name) {
        return .nothingLeft
    }
    let finalTaken = captureFingerprint(fileSystem, finalPath).exists
    if entry.moved {
        // The staged item is the only copy of what was moved: it is never removed.
        if !finalTaken {
            try moveUnlocked(fileSystem, stagingPath, finalPath)
            return .finished(path: finalPath)
        }
        // Back where it came from, while its folder is there: one gone since leaves it visible beside where it went,
        // never hidden as the only copy.
        if !captureFingerprint(fileSystem, sourcePath).exists, folderIsThere(fileSystem, sourcePath) {
            try moveUnlocked(fileSystem, stagingPath, sourcePath)
            return .restored(path: sourcePath)
        }
        let visiblePath = try resolveDuplicateName(
            finalPath.name, in: finalPath.parent, fileSystem,
            options: .init(
                isDirectory: isDirectory,
                // The staged item's hidden name has no package extension: its source tells.
                isPackage: isDirectory && isPackageFolder(fileSystem, sourcePath)))
        try moveUnlocked(fileSystem, stagingPath, visiblePath)
        return .keptVisible(path: visiblePath)
    }
    if entry.movingCopy {
        return try setAsideMovingCopy(entry, isDirectory, finalTaken, fileSystem)
    }
    // A copy: the original is still in place. Only a complete copy whose old item already went to the Trash is
    // worth keeping. A folder put in place here goes without its own tags and dates, which it would have had once
    // named (see metadataLaterFor).
    if entry.staged && !finalTaken {
        try moveUnlocked(fileSystem, stagingPath, finalPath, aCopy: true)
        return .finished(path: finalPath)
    }
    // Only a copy to take away: left at start, removed otherwise by `removeLeftCopy`, in a write alone of its own.
    return .copyLeftForLater
}

/// A move to another disk by copy, its copy never given its name. Its originals go only once the copy has its name and
/// is written out, so with the copy still under its hidden name its original is whole at its source and the move
/// didn't happen. A copy not written down as whole is taken away quietly, as any copy cut short. One written down as
/// whole is whole only if its disk kept everything it was given: a disk pulled out, or a power cut, before the copy was
/// written out may have cut it short. It goes to the Trash, never in place, and the person is told: the Trash, not
/// removal, as a disk that says it wrote out what it didn't may have let originals go, and the copy may then hold the
/// only one of some of them. With its original gone from its source (that disk, or someone who removed it since), the
/// copy, whole as written down or not, is kept beside its place under a visible name, never its own, as when the
/// Trash refuses it (a disk without one, a locked copy).
///
/// It is done at start, before any window can write, as a moved item is put in place: put off to the retry, the person
/// could take its original away, recreate it or move its folder meanwhile, and what was decided would no longer hold.
private func setAsideMovingCopy(
    _ entry: ReplaceJournalEntry, _ isDirectory: Bool, _ finalTaken: Bool, _ fileSystem: some WriteServiceFileSystem
) throws -> ReplaceRecoveryOutcome {
    let (stagingPath, finalPath, sourcePath) = (entry.stagingPath, entry.finalPath, entry.sourcePath)
    let source: NodeFingerprint
    do {
        source = try captureFingerprintStrictly(fileSystem, sourcePath)
    } catch {
        // Its source can't be read just now: whether its original is there is found out once it can be.
        return .unreachable(error: describeCopyPasteError(error))
    }
    if !source.exists && !folderIsThere(fileSystem, sourcePath)
        && sourceDiskMayBeAway(sourcePath, { try fileSystem.lstat($0) })
    {
        // Its source's disk isn't connected yet: nothing is touched until it is.
        return .unreachable(error: diskNotConnected(sourcePath))
    }
    if source.exists && !entry.staged {
        return .copyLeftForLater
    }
    // A folder is made its owner's alone before anyone else can see it: its own access rules come with its metadata,
    // which only its going in place gives it (see metadataLaterFor), and the folder it copied may have kept others out.
    // Unlocked first (a locked folder's mode can't change), its own access rules taken off; a disk without permissions
    // (FAT, exFAT) takes the change without a word. One that refuses it fails the recovery: the copy stays hidden,
    // written down, and the person is told, never shown to others.
    if isDirectory {
        _ = try unlockForMove(fileSystem, stagingPath)
        try? fileSystem.setAcl(entry.stagingPath, nil)
        try fileSystem.chmod(entry.stagingPath, 0o700)
    }
    let asidePath = try resolveDuplicateName(
        finalPath.name, in: finalPath.parent, fileSystem,
        options: .init(
            isDirectory: isDirectory,
            // The copy's hidden name has no package extension: its source tells.
            isPackage: isDirectory && isPackageFolder(fileSystem, sourcePath)))
    try moveUnlocked(fileSystem, stagingPath, asidePath, aCopy: true)
    guard source.exists else {
        return .copyKeptAside(path: asidePath, sourceThere: false, placeFree: !finalTaken)
    }
    do {
        _ = try fileSystem.trash(asidePath)
        return .copyTrashed(placeFree: !finalTaken)
    } catch {
        // On a disk without a Trash, an item it was replacing went for good, as the person agreed: not in the Trash.
        return .copyKeptAside(
            path: asidePath, sourceThere: true, placeFree: !finalTaken && errorCode(error) != .noTrash)
    }
}

/// Whether the folder a source was in may be on a disk that isn't connected, rather than gone from one that is: only
/// for a path on a disk under /Volumes whose own folder there is missing. Anywhere else (the startup disk, a disk that
/// is mounted) the folder was taken away, and a copy waiting for it would wait, unseen, for good.
func sourceDiskMayBeAway(_ path: DiskPath, _ lstat: (DiskPath) throws -> WriteServiceStats) -> Bool {
    // The disk's own folder, its path cut at each slash's byte: a disk whose name starts with a combining mark is
    // still a folder of /Volumes, where cutting by `Character` glues the mark to the slash before it.
    let volumes: DiskPath = "/Volumes"
    // A damaged entry's path may be empty or relative, which has no top to stop at.
    guard path.isAbsolute else { return false }
    var disk = path
    while !disk.isRoot, disk.parent != volumes { disk = disk.parent }
    guard disk.parent == volumes, path.isInside(disk) else { return false }
    return (try? lstat(disk)) == nil
}

private func folderIsThere(_ fileSystem: some IdentityFileSystem, _ path: DiskPath) -> Bool {
    (try? fileSystem.lstat(path.parent).isDirectory) ?? false
}

/// Whether the folder that held the hidden item at `path` is now on another disk than the one the entry was written
/// for (`disk`): a second disk of the same name is where the first was, or a folder was left where it was mounted.
/// What isn't found in it may still be on its own disk, which is away. Not so when either disk isn't known (an entry
/// from before it was kept, a disk without an id).
func folderIsOnAnotherDisk(_ path: DiskPath, disk: String?, _ diskId: (DiskPath) -> String?) -> Bool {
    guard let disk, let found = diskId(path.parent) else { return false }
    return found != disk
}

/// What is said of an item whose own disk is away.
private func diskNotConnected(_ path: DiskPath) -> String {
    "The disk of \u{201C}\(path.name)\u{201D} isn\u{2019}t connected."
}

/// Whether the folder that held the hidden item at `path` is gone though its disk is connected: nothing is at the
/// folder's path, and the nearest folder above it that is still there is on the very disk the entry was written
/// for (`disk`). Then the item isn't waiting for a disk to come back, and the entry has nothing left to do. Not so
/// when the disk isn't known (an entry from before it was kept, a disk without an id), when another disk of the
/// same name is in its place, or when a disk mounted somewhere of its own is away (what is found there is then on
/// the disk around it).
func folderIsGoneForGood(
    _ lstat: (DiskPath) throws -> WriteServiceStats, _ path: DiskPath, disk: String?, _ diskId: (DiskPath) -> String?
) -> Bool {
    guard let disk else { return false }
    var folder = path.parent
    while true {
        do {
            // The first one looked at is the item's own folder: there, the item is only gone from it.
            guard try lstat(folder).isDirectory, folder != path.parent else { return false }
            return diskId(folder) == disk
        } catch {
            let above = folder.parent
            guard errorCode(error) == .errno(ENOENT), above != folder else { return false }
            folder = above
        }
    }
}

/// A copy of a locked item is locked, and a locked item can't be renamed: unlocked for the move and locked again
/// after. `aCopy`: the item is a copy, whose rule against deleting it, from its source, comes off for the move too
/// (`moveCopyExclusive`); a moved item's rule is its owner's.
private func moveUnlocked(
    _ fileSystem: some WriteServiceFileSystem, _ from: DiskPath, _ to: DiskPath, aCopy: Bool = false
) throws {
    let flags = try unlockForMove(fileSystem, from)
    // A read-only folder is opened for the move, as the paste opens it (a disk may refuse to rename it otherwise).
    let mode: UInt32?
    do {
        mode = try openForMove(fileSystem, from)
    } catch {
        restoreAfterMove(fileSystem, from, nil, flags)
        throw error
    }
    do {
        if aCopy {
            try moveCopyExclusive(fileSystem, from, to)
        } else {
            try moveExclusive(fileSystem, from, to)
        }
    } catch {
        restoreAfterMove(fileSystem, from, mode, flags)
        throw error
    }
    restoreAfterMove(fileSystem, to, mode, flags)
}
