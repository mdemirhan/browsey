import BrowseyFoundation
import Foundation

// The folder each window has on screen, watched so a change made outside the app (another app, Terminal, a
// download finishing) shows without a refresh. Only the folder in front is watched: a tab in the background
// reads its folder again when it comes back.
//
// On macOS a folder watch is an FSEvents stream: cheap to start and stop, so it simply follows the window
// from folder to folder.

/// Time for the watches: what the clock says, and a timer. Tests stand in for it with a manual one.
@MainActor
public protocol FolderWatchScheduler {
    /// Milliseconds on any steady clock.
    func now() -> Double
    /// Runs `work` after `milliseconds`; the returned function cancels it.
    func schedule(afterMilliseconds milliseconds: Double, _ work: @escaping @MainActor () -> Void) -> () -> Void
}

/// The timer of the app: the main queue.
@MainActor
public struct DispatchFolderWatchScheduler: FolderWatchScheduler {
    public init() {}

    public func now() -> Double { ProcessInfo.processInfo.systemUptime * 1000 }

    public func schedule(afterMilliseconds milliseconds: Double, _ work: @escaping @MainActor () -> Void) -> () -> Void
    {
        let item = DispatchWorkItem { MainActor.assumeIsolated { work() } }
        DispatchQueue.main.asyncAfter(deadline: .now() + milliseconds / 1000, execute: item)
        return { item.cancel() }
    }
}

@MainActor
public final class FolderWatches {
    // A burst of changes (an unzip, a build, a big copy) is told of once, when it settles…
    public static let settleMilliseconds = 250.0
    // …or once a second while it goes on, so a folder that keeps changing still updates.
    public static let maxWaitMilliseconds = 1_000.0
    // More changed items than this are told of as "anything may have changed".
    public static let maxChangedPaths = 1_000

    @MainActor
    public struct Dependencies {
        /// Calls `onChange` with the name of the item that changed, or nil when that isn't known,
        /// `onFail` when the watch stops by itself, and `onStart` once changes are told of from then on. Returns a
        /// function that stops watching, or nil when the watch can't start.
        public var watchFolder:
            @MainActor (
                _ path: String, _ onChange: @escaping @MainActor (String?) -> Void,
                _ onFail: @escaping @MainActor () -> Void, _ onStart: @escaping @MainActor () -> Void
            ) -> (@Sendable () -> Void)?
        /// The folder's modification time (milliseconds), or nil when it can't be read.
        public var readModifiedTime: @Sendable (String) async -> Double?
        public var onFolderChanged: @MainActor (_ windowID: Int, _ change: FolderChange) -> Void
        /// Lets go of the listings of `path` the window might otherwise be handed again, and of the details
        /// of `changedPaths` in it (nil: anything in it, or the folder itself, may have changed), before it
        /// is told.
        public var forgetCachedListings: @MainActor (_ path: String, _ changedPaths: [String]?) -> Void
        public var scheduler: any FolderWatchScheduler

        public init(
            watchFolder:
                @escaping @MainActor (
                    String, @escaping @MainActor (String?) -> Void, @escaping @MainActor () -> Void,
                    @escaping @MainActor () -> Void
                ) -> (@Sendable () -> Void)?,
            readModifiedTime: @escaping @Sendable (String) async -> Double?,
            onFolderChanged: @escaping @MainActor (Int, FolderChange) -> Void,
            forgetCachedListings: @escaping @MainActor (String, [String]?) -> Void,
            scheduler: any FolderWatchScheduler = DispatchFolderWatchScheduler()
        ) {
            self.watchFolder = watchFolder
            self.readModifiedTime = readModifiedTime
            self.onFolderChanged = onFolderChanged
            self.forgetCachedListings = forgetCachedListings
            self.scheduler = scheduler
        }
    }

    private final class Watch {
        // The folder watched, told from another byte for byte: a window that goes to a folder whose name differs only
        // in how an accent is spelled watches that one.
        let path: DiskPath
        // Nil while not watching: the watch failed, or could not start.
        var stop: (@Sendable () -> Void)?
        var cancelTimer: (() -> Void)?
        var burstStartedAt: Double?
        // When the latest change of the burst came: the timer, set once for the burst, is set again for what is left
        // of the wait when it fires before the changes have settled, rather than at every change.
        var lastChangeAt: Double?
        // Nil once more changed than is worth naming.
        var changedNames: [String]? = []
        // The names in `changedNames`, byte for byte: two items named alike but for an accent's spelling both changed.
        var changedNameSet = Set<BrowseyFoundation.NameKeys.Exact>()
        var modifiedTime: Double?
        // The modification time being read after the window was told of a change.
        var modifiedTimeRead: Task<Void, Never>?
        var readCount = 0
        // The comparisons of the folder's time begun (`compareModifiedTime`): of two under way, only the one begun last
        // may answer, as its `stat` is the later.
        var comparisonCount = 0
        // A comparison of the folder's time is under way, and whether another was asked for meanwhile: one runs at a
        // time, and one more once it ends, so a folder on a share that stopped answering holds one read, not one for
        // each time its window came back.
        var comparing = false
        var comparesAgain = false
        // The folder's time when the listing on screen was read, until it is compared with the time once the watch
        // runs.
        var listedModifiedTime: Double?
        // The folder's time isn't read yet: it is once the watch runs.
        var awaitsFirstRead = true
        // Monotonic per-stream counter so callbacks from a replaced/stopped stream are ignored even if the same
        // `Watch` instance is restarted (e.g. `restartWatches(of:)` or failed-start retry).
        var streamGeneration = 0
        // Set when nothing watched the folder for a while (the window paused, the watch failed or couldn't start): once
        // the new stream runs (`onStart`), the window reads the folder again and compares it with what it shows, item by
        // item (`tell` with no names: `changedPaths: []`), so what changed meanwhile is found, an edit in place too,
        // which leaves the folder's time as it was.
        var reconcileOnStart = false

        init(path: DiskPath) { self.path = path }

        var hasTimer: Bool { cancelTimer != nil }
    }

    private let dependencies: Dependencies
    private var watches: [Int: Watch] = [:]

    /// Called once a live watch stream asks for its `reconcileOnStart` read of `(windowID, path)`, just before the
    /// window is told. Callers tracking pause obligations clear the obligation only here, so deselection, re-pause, or
    /// stream failure before startup never loses the owed read.
    public var onStreamReconciled: ((_ windowID: Int, _ path: String) -> Void)?

    public init(_ dependencies: Dependencies) {
        self.dependencies = dependencies
    }

    /// Watches `path` for the window, in place of what it watched before; nil stops.
    ///
    /// `listedModifiedTime` is the folder's time when the listing the window shows was read
    /// (`DirectorySnapshot.modifiedTime`). The watch tells only of what changes once it runs, and the listing was read
    /// before that, seconds before when it came from the cache: once the watch runs the folder's time is read, as it
    /// is anyway, and when it is another the window is told that anything may have changed, and reads the folder
    /// again. One `stat` for each folder opened, and nothing after.
    ///
    /// When `reconcileOnStart` is true (resuming a paused watch), once the new stream confirms it is live the folder's
    /// cached listing is let go of and the window is told with `changedPaths: []`, even if the folder's modification
    /// time did not change: it reads the folder again and compares it with what it shows, as a tab coming back does,
    /// which finds an edit in place by the file's date and size. Only what changed is drawn and checked again.
    public func watch(
        windowID: Int, path: String?, listedModifiedTime: Double? = nil, reconcileOnStart: Bool = false
    ) {
        let path = path.map(DiskPath.init)
        if let path, let current = watches[windowID], current.path == path {
            if current.stop == nil {
                retryStoppedWatch(windowID, current, requestedReconcile: reconcileOnStart)
            } else if reconcileOnStart {
                if current.awaitsFirstRead {
                    current.reconcileOnStart = true
                } else {
                    onStreamReconciled?(windowID, current.path.string)
                    tell(windowID, current)
                }
            }
            return
        }
        stop(windowID)
        guard let path else { return }
        let watch = Watch(path: path)
        watch.listedModifiedTime = listedModifiedTime
        watch.reconcileOnStart = reconcileOnStart
        watches[windowID] = watch
        start(windowID, watch)
        // A watch that couldn't start never runs: the time is read now, for when the window comes back to the front.
        if watch.stop == nil { firstRead(windowID, watch, streamRunning: false) }
    }

    /// The window came back to the front: a change the watch could not see (on a network share, say) is
    /// caught by the folder's modification time, and a watch that failed is started again.
    public func checkForMissedChanges(windowID: Int) {
        guard let watch = watches[windowID] else { return }
        if watch.stop == nil {
            retryStoppedWatch(windowID, watch, requestedReconcile: false)
            if watch.stop != nil {
                // The replacement stream reconciles once `onStart` confirms it is live (or already did on
                // synchronous start), avoiding both a stale mtime overwrite and a pre-readiness comparison gap.
                return
            }
        }
        // Still starting: its folder's time is read once it runs (`firstRead`), and a read now, with nothing to
        // compare it to, would only hold one more of the watches' places on a share that stopped answering.
        if watch.awaitsFirstRead { return }
        if watch.comparing {
            watch.comparesAgain = true
            return
        }
        watch.comparing = true
        Task {
            repeat {
                watch.comparesAgain = false
                await compareModifiedTime(windowID, watch)
            } while watch.comparesAgain && watches[windowID] === watch
            watch.comparing = false
        }
    }

    /// Single recovery path for retrying a failed or previously unwatchable stream from either `watch(...)` or
    /// `checkForMissedChanges(...)`: once the replacement stream confirms `onStart`, the window reads the folder again
    /// and compares it with what it shows, so changes during downtime or async startup cannot be missed.
    private func retryStoppedWatch(_ windowID: Int, _ watch: Watch, requestedReconcile: Bool) {
        if requestedReconcile { watch.reconcileOnStart = true }
        let hadRequestedReconcile = watch.reconcileOnStart
        watch.reconcileOnStart = true
        watch.awaitsFirstRead = true
        start(windowID, watch)
        if watch.stop == nil {
            // Still unable to start: restore `reconcileOnStart` so repeated retries while unwatchable don't
            // spuriously reload, while preserving any existing `modifiedTime` baseline for focus checks.
            watch.reconcileOnStart = hadRequestedReconcile
            if hadRequestedReconcile || watch.modifiedTime == nil {
                firstRead(windowID, watch, streamRunning: false)
            } else {
                watch.awaitsFirstRead = false
            }
        }
    }

    /// What watching `path` covers changed (a disk came or went, with its part of the Trash): the watches of it start
    /// again, and the windows read it again.
    public func restartWatches(of path: String) {
        let path = DiskPath(path)
        for (windowID, watch) in watches where watch.path == path {
            watch.stop?()
            watch.awaitsFirstRead = true
            start(windowID, watch)
            noteChange(windowID, watch, name: nil)
        }
    }

    public func stopAll() {
        for windowID in Array(watches.keys) {
            stop(windowID)
        }
    }

    /// Stops watching `windowID`'s folder because its window paused. When a debounced change was already waiting or no
    /// other confirmed-live watch still covers that folder, evicts its shared cached listings so another window opening
    /// the folder within the cache TTL cannot inherit a snapshot that missed edits around or during the pause, and
    /// marks any startup-pending watch on that folder to read it again once its stream becomes live. The window
    /// itself, when it comes back, lets go of the folder's listing again just before its own read (`firstRead`), so
    /// what it reads never comes from a listing kept while nothing watched.
    public func pause(windowID: Int) {
        guard let watch = watches[windowID] else { return }
        let path = watch.path
        let hadPendingChange = watch.hasTimer
        stop(windowID)
        let stillWatchedElsewhere = watches.values.contains {
            $0.path == path && $0.stop != nil && !$0.awaitsFirstRead
        }
        if hadPendingChange || !stillWatchedElsewhere {
            dependencies.forgetCachedListings(path.string, nil)
            for other in watches.values where other.path == path && other.stop != nil && other.awaitsFirstRead {
                other.reconcileOnStart = true
            }
        }
    }

    /// The paths being watched, for tests and logs.
    public var watchedPaths: [Int: String] { watches.mapValues(\.path.string) }

    // MARK: Inside

    /// The watch runs (or never will): the folder's time is read for the first time, and compared with the time its
    /// listing was read at (or, when resuming from a pause, the window reads the folder again once the stream is live,
    /// told what changed if the stream named anything meanwhile, else nothing, `changedPaths: []`).
    private func firstRead(_ windowID: Int, _ watch: Watch, streamRunning: Bool) {
        guard watches[windowID] === watch, watch.awaitsFirstRead else { return }
        watch.awaitsFirstRead = false
        if watch.reconcileOnStart {
            if streamRunning { watch.reconcileOnStart = false }
            watch.listedModifiedTime = nil
            // Told before the window is, so what notes the read owed sees it asked for before it is begun.
            if streamRunning {
                onStreamReconciled?(windowID, watch.path.string)
            }
            tell(windowID, watch)
            return
        }
        let listed = watch.listedModifiedTime
        watch.listedModifiedTime = nil
        recordModifiedTime(windowID, watch)
        guard let listed, let read = watch.modifiedTimeRead else { return }
        Task { @MainActor [weak self, weak watch] in
            await read.value
            guard let self, let watch, self.watches[windowID] === watch else { return }
            // A change already on its way is told of anyway, and one told of since had the folder read again.
            guard !watch.hasTimer, watch.readCount == 1, let now = watch.modifiedTime, now != listed else { return }
            watch.changedNames = nil
            watch.changedNameSet = []
            self.tell(windowID, watch)
        }
    }

    private func recordModifiedTime(_ windowID: Int, _ watch: Watch) {
        watch.readCount += 1
        let number = watch.readCount
        let generation = watch.streamGeneration
        let read = dependencies.readModifiedTime
        let path = watch.path.string
        // `read` is awaited off the main actor; the answer is applied here only if still the latest read of the
        // current stream generation so an older slow `stat` cannot overwrite a newer baseline.
        watch.modifiedTimeRead = Task { @MainActor [weak self, weak watch] in
            let modifiedTime = await read(path)
            guard let self, let watch else { return }
            if self.watches[windowID] === watch, watch.readCount == number, watch.streamGeneration == generation {
                watch.modifiedTime = modifiedTime
            }
            if watch.readCount == number {
                watch.modifiedTimeRead = nil
            }
        }
    }

    private func tell(_ windowID: Int, _ watch: Watch) {
        watch.cancelTimer?()
        watch.cancelTimer = nil
        watch.burstStartedAt = nil
        watch.lastChangeAt = nil
        let names = watch.changedNames
        watch.changedNames = []
        watch.changedNameSet = []
        recordModifiedTime(windowID, watch)
        let path = watch.path.string
        let changedPaths = names.map { $0.map { NodePath.join(path, $0) } }
        dependencies.forgetCachedListings(path, changedPaths)
        dependencies.onFolderChanged(windowID, FolderChange(path: path, changedPaths: changedPaths))
    }

    private func noteChange(_ windowID: Int, _ watch: Watch, name: String?) {
        guard watches[windowID] === watch else { return }
        if watch.changedNames != nil {
            if let name, !name.isEmpty,
                // The folder itself renamed or removed is told of by its own name. An item inside it with
                // the same name can't be told apart, and is read again with everything else. The names are compared
                // as text, which takes the two spellings of an accent as one: a name that may be the folder's own
                // has everything read again, which is never wrong.
                name != watch.path.name
            {
                // A name already noted adds nothing, at the limit too; only another one past it has everything read.
                let key = BrowseyFoundation.NameKeys.Exact(name)
                if !watch.changedNameSet.contains(key) {
                    if watch.changedNames?.count ?? 0 < Self.maxChangedPaths {
                        watch.changedNameSet.insert(key)
                        watch.changedNames?.append(name)
                    } else {
                        watch.changedNames = nil
                        watch.changedNameSet = []
                    }
                }
            } else {
                watch.changedNames = nil
                watch.changedNameSet = []
            }
        }
        let time = dependencies.scheduler.now()
        if watch.burstStartedAt == nil { watch.burstStartedAt = time }
        watch.lastChangeAt = time
        // One timer for the burst: a change while it runs moves only when the burst has settled.
        if !watch.hasTimer { scheduleTell(windowID, watch, at: time) }
    }

    /// When the window is told of the burst under way: once it has been quiet for `settleMilliseconds` since its latest
    /// change, and at most `maxWaitMilliseconds` after its first, so a folder that never stops changing is still told.
    private func tellDue(_ watch: Watch) -> Double? {
        guard let first = watch.burstStartedAt, let last = watch.lastChangeAt else { return nil }
        return min(last + Self.settleMilliseconds, first + Self.maxWaitMilliseconds)
    }

    /// Sets the timer for when the burst is due (`tellDue`), from `now`; as it fires, the window is told, or the timer
    /// set again for what is left if a change came meanwhile.
    private func scheduleTell(_ windowID: Int, _ watch: Watch, at now: Double) {
        guard let due = tellDue(watch) else { return }
        let scheduler = dependencies.scheduler
        watch.cancelTimer = scheduler.schedule(afterMilliseconds: max(0, due - now)) { [weak self, weak watch] in
            guard let self, let watch else { return }
            let now = scheduler.now()
            if let due = self.tellDue(watch), now < due {
                self.scheduleTell(windowID, watch, at: now)
            } else {
                self.tell(windowID, watch)
            }
        }
    }

    private func start(_ windowID: Int, _ watch: Watch) {
        watch.streamGeneration &+= 1
        let generation = watch.streamGeneration
        watch.stop = dependencies.watchFolder(
            watch.path.string,
            { [weak self, weak watch] name in
                guard let self, let watch, self.watches[windowID] === watch, watch.streamGeneration == generation
                else { return }
                self.noteChange(windowID, watch, name: name)
            },
            { [weak self, weak watch] in
                guard let self, let watch, self.watches[windowID] === watch, watch.streamGeneration == generation
                else { return }
                // Started again when the window next asks for the folder or comes to the front; meanwhile
                // it reads the folder again, which may be gone.
                // The stream is let go of first: FSEvents does not close it by itself.
                watch.stop?()
                watch.stop = nil
                self.noteChange(windowID, watch, name: nil)
            },
            { [weak self, weak watch] in
                guard let self, let watch, self.watches[windowID] === watch, watch.streamGeneration == generation
                else { return }
                self.firstRead(windowID, watch, streamRunning: true)
            })
    }

    private func compareModifiedTime(_ windowID: Int, _ watch: Watch) async {
        // The time read after the latest change was told of is the one compared to: compared to the one
        // before, that change would be told of twice.
        await watch.modifiedTimeRead?.value
        watch.comparisonCount += 1
        let comparison = watch.comparisonCount
        let generation = watch.streamGeneration
        let readCount = watch.readCount
        let known = watch.modifiedTime
        let modifiedTime = await dependencies.readModifiedTime(watch.path.string)
        // A change already on its way is told of anyway.
        guard watches[windowID] === watch, !watch.hasTimer else { return }
        // Late: the stream started again, the time was read again after a change was told of, or a comparison begun
        // since read the folder later. What it read is older than the baseline now, which it must not replace.
        guard watch.streamGeneration == generation, watch.readCount == readCount, watch.comparisonCount == comparison
        else { return }
        // Not read yet when the watch started (or unreadable then): nothing to compare to.
        guard let known else {
            watch.modifiedTime = modifiedTime
            return
        }
        if modifiedTime == known { return }
        watch.changedNames = nil
        watch.changedNameSet = []
        tell(windowID, watch)
    }

    private func stop(_ windowID: Int) {
        guard let watch = watches.removeValue(forKey: windowID) else { return }
        watch.cancelTimer?()
        watch.cancelTimer = nil
        watch.stop?()
    }
}
