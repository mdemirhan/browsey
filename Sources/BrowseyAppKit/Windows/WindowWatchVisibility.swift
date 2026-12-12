// Per-window-group pause/resume policy for folder watches when windows are off-screen or occluded
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// Tracks each explorer window group's visibility state (`active`, `pendingPause`, `paused`) so folder watches
/// can pause after a short grace period while hidden/minimized/occluded, and remembers per pane which folders
/// owe a read once their watch restarts (`reconcileOnStart`): the folder read again and compared with what is shown,
/// item by item, as a tab coming back does.
@MainActor
final class WindowWatchVisibility {
    /// How long a window must stay continuously invisible before pausing its folder watches.
    /// Absorbs transient occlusion during Space switches, Mission Control, and native tab drags.
    static let pauseDelayMilliseconds = 1_500.0

    enum State: Equatable {
        case active
        case pendingPause
        case paused
    }

    private struct GroupEntry {
        var state: State = .active
        var pendingToken: UInt64 = 0
        var cancelPauseTimer: (() -> Void)?
    }

    private let scheduler: any FolderWatchScheduler
    private var nextPauseToken: UInt64 = 0
    private var groups: [ObjectIdentifier: GroupEntry] = [:]
    /// Per pane `watchID`, the exact folder path whose watch was paused and therefore owes a read once a live watch
    /// stream starts on that path again.
    private var owedReconciliations: [Int: DiskPath] = [:]

    /// Called when a group enters `.paused` (after the grace period) or resumes from `.paused` to `.active`.
    var onPauseStateChanged: ((ObjectIdentifier, Bool) -> Void)?

    init(scheduler: any FolderWatchScheduler = DispatchFolderWatchScheduler()) {
        self.scheduler = scheduler
    }

    func state(for groupID: ObjectIdentifier) -> State {
        groups[groupID]?.state ?? .active
    }

    /// O(1) fast check used by interaction safety valves before inspecting tabs.
    func isPaused(_ groupID: ObjectIdentifier) -> Bool {
        groups[groupID]?.state == .paused
    }

    /// O(1) fast check: true when `groupID` is either waiting out the pause grace period or already paused.
    func isPausedOrPending(_ groupID: ObjectIdentifier) -> Bool {
        guard let state = groups[groupID]?.state else { return false }
        return state != .active
    }

    /// Updates visibility for `groupID`.
    /// - When `visible` is true: cancels any pending pause timer immediately; if paused, synchronously clears
    ///   `.paused` and notifies `onPauseStateChanged(groupID, false)`.
    /// - When `visible` is false: if currently `.active`, schedules a grace timer that re-checks `isStillVisible()`
    ///   before transitioning to `.paused` and notifying `onPauseStateChanged(groupID, true)`.
    /// Returns `true` iff the group transitioned out of `.paused`.
    @discardableResult
    func visibilityChanged(
        for groupID: ObjectIdentifier, visible: Bool, isStillVisible: @escaping @MainActor () -> Bool
    ) -> Bool {
        if visible {
            return resumeIfNeeded(groupID)
        }
        var entry = groups[groupID] ?? GroupEntry()
        guard entry.state == .active else { return false }
        nextPauseToken &+= 1
        let token = nextPauseToken
        entry.state = .pendingPause
        entry.pendingToken = token
        groups[groupID] = entry
        let cancel = scheduler.schedule(afterMilliseconds: Self.pauseDelayMilliseconds) { [weak self] in
            self?.pauseTimerFired(for: groupID, token: token, isStillVisible: isStillVisible)
        }
        if var current = groups[groupID], current.state == .pendingPause, current.pendingToken == token {
            current.cancelPauseTimer = cancel
            groups[groupID] = current
        } else {
            cancel()
        }
        return false
    }

    /// Cancels any pending pause timer and, if paused, transitions synchronously to `.active`.
    /// Returns `true` iff the group transitioned from `.paused` to `.active`.
    @discardableResult
    func resumeIfNeeded(_ groupID: ObjectIdentifier) -> Bool {
        guard var entry = groups[groupID] else { return false }
        entry.cancelPauseTimer?()
        entry.cancelPauseTimer = nil
        entry.pendingToken = 0
        let wasPaused = entry.state == .paused
        entry.state = .active
        groups[groupID] = entry
        if wasPaused {
            onPauseStateChanged?(groupID, false)
        }
        return wasPaused
    }

    private func pauseTimerFired(for groupID: ObjectIdentifier, token: UInt64, isStillVisible: @MainActor () -> Bool) {
        guard var entry = groups[groupID], entry.state == .pendingPause, entry.pendingToken == token else { return }
        entry.cancelPauseTimer = nil
        groups[groupID] = entry
        let visibleNow = isStillVisible()
        guard var current = groups[groupID], current.state == .pendingPause, current.pendingToken == token else {
            return
        }
        current.pendingToken = 0
        if visibleNow {
            current.state = .active
            groups[groupID] = current
            return
        }
        current.state = .paused
        groups[groupID] = current
        onPauseStateChanged?(groupID, true)
    }

    /// Records that `watchID` (showing `path`) is currently held unwatched because its window is paused.
    func markPausedPane(watchID: Int, path: DiskPath) {
        owedReconciliations[watchID] = path
    }

    /// Non-destructively checks whether `watchID` currently owes a read of `path`.
    /// If the pane moved to a different folder meanwhile, the stale obligation is cleared and `false` is returned.
    /// Otherwise the obligation stays recorded until `markReconciled(watchID:path:)` confirms a live stream ran.
    func needsReconciliation(watchID: Int, path: DiskPath) -> Bool {
        guard let owed = owedReconciliations[watchID] else { return false }
        if owed == path { return true }
        owedReconciliations.removeValue(forKey: watchID)
        return false
    }

    /// Clears the read owed by `watchID` once a live watch stream asks for it on `path`.
    func markReconciled(watchID: Int, path: DiskPath) {
        guard owedReconciliations[watchID] == path else { return }
        owedReconciliations.removeValue(forKey: watchID)
    }

    func paneGone(watchID: Int) {
        owedReconciliations.removeValue(forKey: watchID)
    }

    func groupGone(_ groupID: ObjectIdentifier) {
        groups.removeValue(forKey: groupID)?.cancelPauseTimer?()
    }

    func stopAll() {
        for entry in groups.values {
            entry.cancelPauseTimer?()
        }
        groups.removeAll()
        owedReconciliations.removeAll()
    }

    /// Watch IDs currently waiting to reconcile (for tests).
    var pendingReconciliationWatchIDs: Set<Int> { Set(owedReconciliations.keys) }
}
