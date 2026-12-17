import BrowseyFoundation
import Foundation
import os

/// What the journal recovery reads and writes: the entries kept, and taking one out or putting it back.
public protocol RecoverableWriteJournal: WriteJournal {
    func entries() -> [WriteJournalEntry]
}

extension FileWriteJournal: RecoverableWriteJournal {}

public struct RecoveryReport: Equatable, Sendable {
    /// What the person must know: items left under a hidden name, or waiting for their disk.
    public var notices: [String] = []
    /// Items that waited for their disk and are in place now.
    public var finished: [String] = []

    public init(notices: [String] = [], finished: [String] = []) {
        self.notices = notices
        self.finished = finished
    }
}

/// Where recovery says what it did (the app's log): a line, and its details.
public struct RecoveryLogger: Sendable {
    public var info: @Sendable (_ message: String, _ details: [String: String]) -> Void
    public var error: @Sendable (_ message: String, _ error: String) -> Void

    public init(
        info: @escaping @Sendable (String, [String: String]) -> Void,
        error: @escaping @Sendable (String, String) -> Void
    ) {
        self.info = info
        self.error = error
    }
}

/// What a recovery that put things in place, back, or took them away forgets: folder listings and sizes read
/// before (a retry runs while the app is in use) are out of date there. The app passes the listings cache
/// (`ResponseCache.clear`) and the folder sizes (`FolderSizeWrites.forget`); either may be called on any thread.
public struct RecoveryCaches: Sendable {
    public var clearListings: @Sendable () -> Void
    public var forgetSizes: @Sendable (_ changedPaths: [String]) -> Void

    public init(
        clearListings: @escaping @Sendable () -> Void, forgetSizes: @escaping @Sendable ([String]) -> Void
    ) {
        self.clearListings = clearListings
        self.forgetSizes = forgetSizes
    }

    public static let none = RecoveryCaches(clearListings: {}, forgetSizes: { _ in })

    /// Clears the listings, and forgets the sizes of `changedPaths` when there are any.
    func clear(_ changedPaths: [String]) {
        clearListings()
        if !changedPaths.isEmpty {
            forgetSizes(changedPaths)
        }
    }
}

/// How long a disk has to answer at start, and on every retry.
public let recoveryAnswerWithinMs = 3_000

/// Finishes or undoes what an earlier run left half done. Entries that couldn't be dealt with stay for later
/// (see `RecoveryRetry`). Never throws: nothing here may keep the app from starting. `entryIds` limits it to those
/// entries (a retry of what was left at start, never a Replace running now). A retry passes `runWriteAlone`, so
/// its changes never happen alongside an operation the person started. Every try shares one `lookups`, so a folder
/// whose disk stopped answering keeps one lookup hanging on it, not one more at each try. At start the app passes
/// `leaveCopiesForLater` (see `RecoveryOptions`); a retry passes the `stop` quitting stops it with.
public func recoverWrites(
    _ journal: some RecoverableWriteJournal, _ fileSystem: some WriteServiceFileSystem, logger: RecoveryLogger,
    caches: RecoveryCaches = .none, entryIds: Set<String>? = nil, answerWithinMs: Int? = nil, retry: Bool = false,
    runWriteAlone: RunWriteAlone? = nil, lookups: DiskLookups = DiskLookups(), leaveCopiesForLater: Bool = false,
    stop: StopSignal? = nil
) -> RecoveryReport {
    var report = RecoveryReport()
    let entries = journal.entries().filter { entryIds == nil || entryIds?.contains($0.id) == true }
    var replaces: [ReplaceJournalEntry] = []
    var partialFiles: [PartialFileJournalEntry] = []
    var batchRenames: [BatchRenameJournalEntry] = []
    for entry in entries {
        switch entry {
        case .replace(let replace): replaces.append(replace)
        case .partialFile(let partial): partialFiles.append(partial)
        case .batchRename(let batchRename): batchRenames.append(batchRename)
        }
    }
    // This try's own signal: quitting stops it, and so does a removal that gives way to one of the person's writes,
    // which ends this try alone (the next one takes up what is left).
    let thisTry = StopSignal()
    let quitting = stop?.onStop { thisTry.stop() }
    if stop != nil && quitting == nil { thisTry.stop() }
    defer { stop?.removeHandler(quitting) }
    let options = RecoveryOptions(
        answerWithinMs: answerWithinMs, runWriteAlone: runWriteAlone, lookups: lookups,
        leaveCopiesForLater: leaveCopiesForLater, stop: thisTry)
    if !partialFiles.isEmpty {
        removePartialFiles(journal, partialFiles, fileSystem, logger, caches, options)
    }
    if !replaces.isEmpty {
        recoverReplaces(journal, replaces, fileSystem, logger, caches, options, retry: retry, &report)
    }
    for entry in batchRenames {
        putBackRenamedItems(journal, entry, fileSystem, logger, caches, options, &report)
    }
    return report
}

/// A rename of several a crash cut short: the items waiting under hidden names are put back, and the person is told
/// where. What can't be reached yet waits for the retry.
private func putBackRenamedItems(
    _ journal: some RecoverableWriteJournal, _ entry: BatchRenameJournalEntry,
    _ fileSystem: some WriteServiceFileSystem, _ logger: RecoveryLogger, _ caches: RecoveryCaches,
    _ options: RecoveryOptions, _ report: inout RecoveryReport
) {
    if options.stop?.isStopped == true {
        return
    }
    // Items renamed from search results can be in several folders, on several disks: each must answer, or the whole
    // entry waits, so nothing is put back while a look at a later folder still hangs (and the start with it).
    if let ms = options.answerWithinMs {
        var seen = Set<DiskPath>()
        let folders = entry.items.map(\.temporaryPath.parent).filter { seen.insert($0).inserted }
        if !allAnswerWithin(fileSystem, folders.map(\.string), ms, options.lookups) {  // path-border
            return
        }
    }
    let disk = RecoveryBatchRenameFileSystem(disk: fileSystem)
    let recovered = runAlone(options.runWriteAlone) {
        BatchRenameExecution.recover(entry, disk, diskId: options.diskId)
    }
    guard let recovery = recovered else {
        return
    }
    if !recovery.restored.isEmpty {
        caches.clear(recovery.restored.map(\.path))
        report.notices.append(describePutBack(recovery.restored))
    }
    do {
        if recovery.remaining.isEmpty {
            try journal.remove(entry.id)
        } else {
            // What is left keeps its disk, which tells it from another disk of the same name in its place later.
            try journal.add(
                .batchRename(BatchRenameJournalEntry(id: entry.id, items: recovery.remaining, disk: entry.disk)))
        }
    } catch {
        logger.error("[browsey] couldn't update the write journal", errorMessage(error))
    }
}

/// "A rename of several items was cut short when Browsey stopped. “a.txt” is back under its
/// old name. “b.txt” is named “c.txt”."
func describePutBack(_ restored: [BatchRenameRecovery.Restored]) -> String {
    let said = restored.prefix(3).map { item in
        sameText(item.path, item.originalPath)
            ? "\u{201C}\(basenameOf(item.originalPath))\u{201D} is back under its old name"
            : "\u{201C}\(basenameOf(item.originalPath))\u{201D} is named \u{201C}\(basenameOf(item.path))\u{201D}"
    }
    let more = restored.count - said.count
    let rest = more > 0 ? ["\(FormatLocale.count(more)) more \(more == 1 ? "item was" : "items were") put back"] : []
    let sentences = (said + rest).map { $0 + "." }.joined(separator: " ")
    return "A rename of several items was cut short when Browsey stopped. \(sentences)"
}

/// What putting back a rename of several needs of the recovery's file system: looking items up and exclusive renames.
private struct RecoveryBatchRenameFileSystem<Disk: WriteServiceFileSystem>: BatchRenameFileSystem {
    let disk: Disk

    func lstat(_ path: String) throws -> WriteServiceStats { try disk.lstat(path) }
    func renameExclusive(_ from: String, _ to: String) throws { try disk.renameExclusive(from, to) }
    func rename(_ from: String, _ to: String) throws { try disk.renameExclusive(from, to) }
    var readFolder: ((String) throws -> [String])? { nil }
    var readFlags: ((String) throws -> UInt32)? { nil }
    var caseSensitivity: ((String) throws -> Bool?)? { nil }
}

/// What a crash left of large files being copied: only part of a copy, its original in place. Removed quietly;
/// one that can't be reached yet waits for the retry.
private func removePartialFiles(
    _ journal: some RecoverableWriteJournal, _ entries: [PartialFileJournalEntry],
    _ fileSystem: some WriteServiceFileSystem, _ logger: RecoveryLogger, _ caches: RecoveryCaches,
    _ options: RecoveryOptions
) {
    let outcomes = recoverPartialFiles(entries, fileSystem, options)
    let removed = outcomes.filter { $0.outcome == .removedCopy }
    if !removed.isEmpty {
        caches.clear(removed.map(\.entry.partialPath.string))  // path-border
    }
    for outcome in outcomes {
        switch outcome.outcome {
        case .unreachable(let error), .failed(let error):
            logger.info(
                "[browsey] an interrupted copy wasn't removed",
                ["partialPath": outcome.entry.partialPath.string, "error": error])
            continue
        case .deferred:
            continue
        case .nothingLeft, .removedCopy:
            break
        }
        do {
            try journal.remove(outcome.entry.id)
        } catch {
            logger.error("[browsey] couldn't update the write journal", errorMessage(error))
        }
    }
}

/// Replaces a crash cut short: finished or undone, and what the person must know is said.
private func recoverReplaces(
    _ journal: some RecoverableWriteJournal, _ entries: [ReplaceJournalEntry],
    _ fileSystem: some WriteServiceFileSystem, _ logger: RecoveryLogger, _ caches: RecoveryCaches,
    _ options: RecoveryOptions, retry: Bool, _ report: inout RecoveryReport
) {
    let outcomes = recoverInterruptedReplaces(entries, fileSystem, options, journal: journal)
    // Where items were put in place, back, or taken away: folder listings and sizes read before (a retry runs
    // while the app is in use) are out of date there.
    var changedPaths: [String] = []
    for outcome in outcomes {
        switch outcome.outcome {
        case .removedCopy, .copyTrashed:
            changedPaths.append(outcome.entry.stagingPath.string)  // path-border
        default:
            if let path = outcome.outcome.path {
                changedPaths += [outcome.entry.stagingPath.string, path]  // path-border
            }
        }
    }
    if !changedPaths.isEmpty {
        caches.clear(changedPaths)
    }
    for outcome in outcomes {
        let entry = outcome.entry
        let name = entry.finalPath.name
        switch outcome.outcome {
        case .failed(let error):
            logger.error(
                "[browsey] couldn't recover an interrupted replace", "\(entry.stagingPath): \(error)")
            // A move's copy is set aside at start: one whose disk came back since is first tried by a retry, and its
            // failure is told there too (each message is told once).
            if !retry || entry.movingCopy {
                report.notices.append(
                    "\u{201C}\(name)\u{201D} is still under the hidden name \u{201C}\(entry.stagingPath.name)\u{201D} in \u{201C}\(entry.stagingPath.parent.string)\u{201D}. \(error)"
                )
            }
            continue
        case .deferred:
            // An operation was running, or took the slot from a copy being removed, or the app is quitting: the entry
            // stays for the next try, and what is left of such a copy with it.
            continue
        case .copyLeftForLater:
            // Only a copy, its original in place: a retry removes it, off the main thread. A complete copy whose place
            // was taken is marked as not whole first, so what is decided now holds at every try after, this run's and
            // the next start's: an item taken away from its place meanwhile isn't the Replace's own going to the Trash,
            // and the copy is never put there. Unmarked (the journal can't be written), the next try decides again.
            if entry.staged {
                var notWhole = entry
                notWhole.staged = false
                do {
                    try journal.add(.replace(notWhole))
                } catch {
                    logger.error("[browsey] couldn't update the write journal", errorMessage(error))
                }
            }
            continue
        case .unreachable(let error):
            logger.info(
                "[browsey] an interrupted replace can't be reached",
                ["stagingPath": entry.stagingPath.string, "error": error])
            // A moved item there is the only copy of what was moved, kept under a hidden name: the person is told
            // once, at start, where to find it. An unfinished copy is only a copy (its original is in place) and
            // is cleared up quietly once the disk is back.
            if entry.moved && !retry {
                // path-border: `diskName` takes text.
                report.notices.append(
                    "\u{201C}\(name)\u{201D} was being moved onto \u{201C}\(diskName(entry.stagingPath.string))\u{201D}, which isn\u{2019}t connected. Connect \u{201C}\(diskName(entry.stagingPath.string))\u{201D}, and Browsey puts \u{201C}\(name)\u{201D} in place. Until then, \u{201C}\(name)\u{201D} is on \u{201C}\(diskName(entry.stagingPath.string))\u{201D} under the hidden name \u{201C}\(entry.stagingPath.name)\u{201D}."
                )
            }
            continue
        case .folderGone:
            // The item was the only one, and nothing is left to wait for: said once, and the entry is let go of.
            report.notices.append(
                "\u{201C}\(name)\u{201D} was being moved into \u{201C}\(entry.stagingPath.parent.name)\u{201D} when Browsey stopped, and that folder is no longer where it was. If the folder was moved or renamed, \u{201C}\(name)\u{201D} is in it under the hidden name \u{201C}\(entry.stagingPath.name)\u{201D}."
            )
        case .keptVisible(let path) where !retry:
            // Neither of its places was free: it is under a name of its own beside where it went, said at start, as it
            // isn't where the person would look. (At a retry, the line below names it.)
            report.notices.append(
                "\u{201C}\(name)\u{201D} was being moved into \u{201C}\(basenameOf(dirnameOf(path)))\u{201D} when Browsey stopped, and another item had its name there. It is in \u{201C}\(basenameOf(dirnameOf(path)))\u{201D} as \u{201C}\(basenameOf(path))\u{201D}."
            )
        case .nothingLeft, .finished, .restored, .keptVisible, .foundInPlace, .removedCopy, .copyTrashed,
            .copyKeptAside:
            break
        }
        var details = ["outcome": outcomeName(outcome.outcome), "stagingPath": entry.stagingPath.string]
        details["path"] = outcome.outcome.path
        logger.info("[browsey] recovered an interrupted replace", details)
        if retry && entry.moved, let path = outcome.outcome.path {
            // Named as it is now: one kept beside its taken name has a name of its own.
            report.finished.append(
                "\u{201C}\(basenameOf(path))\u{201D} is in place now, in \u{201C}\(basenameOf(dirnameOf(path)))\u{201D}."
            )
        }
        // An item moved to another disk by copy is never said to be in place: what its disk kept of the copy can't
        // be told (see foundInPlace, copyTrashed). The notice says what is known, and what to keep.
        if let notice = movingCopyNotice(entry, outcome.outcome) {
            report.notices.append(notice)
        }
        do {
            try journal.remove(entry.id)
        } catch {
            // The item was dealt with; the next start finds nothing left for this entry.
            logger.error("[browsey] couldn't update the write journal", errorMessage(error))
        }
    }
}

/// What the person is told of an item moved to another disk by copy, cut short: "“F” was being moved into “dst”
/// when Browsey stopped, and wasn’t moved: it is still in “src”. What had been copied is in the Trash."
private func movingCopyNotice(_ entry: ReplaceJournalEntry, _ outcome: ReplaceRecoveryOutcome) -> String? {
    // The original by its own name, the copy by the one it was to have (another, after Keep Both).
    let name = "\u{201C}\(entry.sourcePath.name)\u{201D}"
    let placed = "\u{201C}\(entry.finalPath.name)\u{201D}"
    let into = "\u{201C}\(entry.finalPath.parent.name)\u{201D}"
    let source = "\u{201C}\(entry.sourcePath.parent.name)\u{201D}"
    let cutShort = "\(name) was being moved into \(into) when Browsey stopped"
    let notMoved = "\(cutShort), and wasn\u{2019}t moved: it is still in \(source)."
    // A Replace's old item goes just before the copy takes its name: with the place empty, it may be in the Trash
    // (or deleted, where there is none and the person agreed). The journal doesn't say which, nor that it was a Replace.
    func replaced(_ placeFree: Bool) -> String {
        placeFree ? " If it was replacing an item in \(into), that item may be in the Trash." : ""
    }
    switch outcome {
    case .foundInPlace:
        return
            "\(cutShort). Keep what is in \(source) until you\u{2019}ve checked \(placed) in \(into), which may not be complete."
    case .copyTrashed(let placeFree):
        return "\(notMoved) What had been copied is in the Trash.\(replaced(placeFree))"
    case .copyKeptAside(let path, let sourceThere, let placeFree):
        let kept = "What had been copied is in \(into) as \u{201C}\(basenameOf(path))\u{201D}, and may not be complete."
        return sourceThere
            ? "\(notMoved) \(kept)\(replaced(placeFree))"
            : "\(cutShort), and couldn\u{2019}t be found in \(source). \(kept)\(replaced(placeFree))"
    default:
        return nil
    }
}

private func outcomeName(_ outcome: ReplaceRecoveryOutcome) -> String {
    switch outcome {
    case .nothingLeft: "nothing_left"
    case .finished: "finished"
    case .restored: "restored"
    case .keptVisible: "kept_visible"
    case .foundInPlace: "found_in_place"
    case .removedCopy: "removed_copy"
    case .copyTrashed: "copy_trashed"
    case .copyKeptAside: "copy_kept_aside"
    case .folderGone: "folder_gone"
    case .unreachable: "unreachable"
    case .deferred: "deferred"
    case .copyLeftForLater: "copy_left_for_later"
    case .failed: "failed"
    }
}

/// "/Volumes/Backup/x/.y" is on "Backup"; anything else on the disk that holds its folder.
func diskName(_ path: String) -> String {
    let prefix = "/Volumes/"
    if startsWith(path, prefix) {
        let rest = path.unicodeScalars.dropFirst(prefix.unicodeScalars.count)
        let name = rest.prefix { $0 != "/" }
        if !name.isEmpty {
            return String(String.UnicodeScalarView(name))
        }
    }
    return basenameOf(dirnameOf(path))
}

// MARK: Retry

public let recoveryRetryIntervalMs = 60_000

/// A repeating timer: `tick` every `intervalMs` until the returned cancel is called. Injected so a test can tick
/// it by hand.
public typealias RecoveryTimer =
    @Sendable (_ intervalMs: Int, _ tick: @escaping @Sendable () -> Void) -> (@Sendable () -> Void)

/// A dispatch timer on a queue of its own.
public let dispatchRecoveryTimer: RecoveryTimer = { intervalMs, tick in
    let source = DispatchSource.makeTimerSource(queue: DispatchQueue(label: "app.browsey.recovery-retry"))
    source.schedule(deadline: .now() + .milliseconds(intervalMs), repeating: .milliseconds(intervalMs))
    source.setEventHandler(handler: tick)
    source.resume()
    return { source.cancel() }
}

/// Tries the entries left at start again every minute, while no operation runs, until none of them is left; and
/// those an operation leaves behind while the app runs (`watch`: a moved item left under its hidden name because
/// its disk went away), so they are put right once their disk is back, not only at the next start.
/// Tells what was put in place, and what the person must know of what it found (a move found in place, a rename put
/// back), each message once: an entry whose record can't be removed is found again at every try.
public final class RecoveryRetry: Sendable {
    private struct State {
        var waiting: Set<String>
        var running = false
        /// Ends the timer; nil while none runs (nothing waits).
        var cancel: (@Sendable () -> Void)?
        /// A timer is being made.
        var starting = false
        var stopped = false
        /// The messages already told, at start or by an earlier try.
        var told: Set<String>
    }

    private let state: OSAllocatedUnfairLock<State>
    private let recover: @Sendable (Set<String>) -> RecoveryReport
    private let remainingIds: @Sendable () -> Set<String>
    private let isBusy: @Sendable () -> Bool
    private let onReport: @Sendable (RecoveryReport) -> Void
    private let intervalMs: Int
    private let timer: RecoveryTimer
    /// What the tries are stopped with (see `stop`).
    private let stopSignal: StopSignal?

    private init(
        _ waiting: Set<String>, told: Set<String>, recover: @escaping @Sendable (Set<String>) -> RecoveryReport,
        remainingIds: @escaping @Sendable () -> Set<String>, isBusy: @escaping @Sendable () -> Bool,
        onReport: @escaping @Sendable (RecoveryReport) -> Void, intervalMs: Int, timer: @escaping RecoveryTimer,
        stop: StopSignal?
    ) {
        state = OSAllocatedUnfairLock(initialState: State(waiting: waiting, told: told))
        self.recover = recover
        self.remainingIds = remainingIds
        self.isBusy = isBusy
        self.onReport = onReport
        self.intervalMs = intervalMs
        self.timer = timer
        stopSignal = stop
    }

    /// `told` is what recovery at start already said, so a try that finds the same is quiet about it. `stop` is what
    /// `recover` passes on to the recovery (`recoverWrites(stop:)`): `stop()` stops it, so a try running then ends
    /// too, a copy being removed left for a later try.
    @discardableResult
    public static func start(
        leftoverIds: Set<String>, told: [String] = [],
        recover: @escaping @Sendable (_ entryIds: Set<String>) -> RecoveryReport,
        remainingIds: @escaping @Sendable () -> Set<String>, isBusy: @escaping @Sendable () -> Bool,
        onReport: @escaping @Sendable (_ report: RecoveryReport) -> Void, intervalMs: Int = recoveryRetryIntervalMs,
        timer: @escaping RecoveryTimer = dispatchRecoveryTimer, stop: StopSignal? = nil
    ) -> RecoveryRetry {
        let retry = RecoveryRetry(
            leftoverIds, told: Set(told), recover: recover, remainingIds: remainingIds, isBusy: isBusy,
            onReport: onReport, intervalMs: intervalMs, timer: timer, stop: stop)
        retry.startTimerIfNeeded()
        return retry
    }

    /// The entries an operation that just ended left in the journal (`ids`: all that are in it now, with none
    /// running): tried again like those left at start. Nothing once stopped.
    public func watch(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        state.withLock { $0.waiting.formUnion(ids) }
        startTimerIfNeeded()
    }

    /// The timer runs while something waits.
    private func startTimerIfNeeded() {
        let start = state.withLock { state -> Bool in
            guard !state.stopped, !state.starting, state.cancel == nil, !state.waiting.isEmpty else { return false }
            state.starting = true
            return true
        }
        guard start else { return }
        // Held by the timer, as an interval keeps going whether or not anyone holds it; let go once it is ended.
        let cancel = timer(intervalMs) { self.tick() }
        let endNow = state.withLock { state -> Bool in
            state.starting = false
            if state.stopped || state.waiting.isEmpty { return true }
            state.cancel = cancel
            return false
        }
        if endNow {
            cancel()
        }
    }

    /// No try starts after it, and the one running, if any, is stopped (`stop` given to `start`).
    public func stop() {
        let cancel = state.withLock { state -> (@Sendable () -> Void)? in
            state.stopped = true
            defer { state.cancel = nil }
            return state.cancel
        }
        cancel?()
        stopSignal?.stop()
    }

    private func tick() {
        let waiting = state.withLock { state -> Set<String>? in
            if state.running || state.stopped {
                return nil
            }
            state.running = true
            return state.waiting
        }
        guard let waiting else { return }
        if isBusy() {
            state.withLock { $0.running = false }
            return
        }
        let report = recover(waiting)
        let remaining = remainingIds()
        let (untold, cancel) = state.withLock { state -> (RecoveryReport, (@Sendable () -> Void)?) in
            let untold = RecoveryReport(
                notices: report.notices.filter { state.told.insert($0).inserted },
                finished: report.finished.filter { state.told.insert($0).inserted })
            // Those tried, as far as they are still in the journal; and any that came to wait meanwhile.
            state.waiting = state.waiting.filter { remaining.contains($0) || !waiting.contains($0) }
            state.running = false
            guard state.waiting.isEmpty else { return (untold, nil) }
            // Nothing waits: the timer ends, until an operation leaves something again.
            defer { state.cancel = nil }
            return (untold, state.cancel)
        }
        if untold != RecoveryReport() {
            onReport(untold)
        }
        cancel?()
    }
}
