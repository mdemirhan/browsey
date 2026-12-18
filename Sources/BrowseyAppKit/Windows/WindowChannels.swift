// What knows which window is asking
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// What a window says when Merge All Windows asks for its tabs.
public struct WindowTabsAnswer: Equatable, Sendable {
    public var tabs: [OpenTabPreference]
    /// Something is open in it that closing would lose (a sheet, a dialog, a name being edited).
    public var busy: Bool

    public init(tabs: [OpenTabPreference], busy: Bool) {
        self.tabs = tabs
        self.busy = busy
    }
}

/// A preference change: the keys set that the whole app shares, and the window it came from.
public struct PreferencesChange: Equatable, Sendable {
    public var keys: Set<PreferenceKey>
    public var senderID: Int?
    /// Every key the change set, those the window keeps of its own among them, and a key set to the value it had too.
    /// Nil when that isn't known (a change made past the channel): everything is taken as set.
    public var written: Set<PreferenceKey>?
    /// The keys of `written` whose value is another now, as the window that set them sees its preferences or as the
    /// app keeps them. Nil when that isn't known: everything is taken as changed.
    public var changed: Set<PreferenceKey>?

    public init(
        keys: Set<PreferenceKey>, senderID: Int?, written: Set<PreferenceKey>? = nil,
        changed: Set<PreferenceKey>? = nil
    ) {
        self.keys = keys
        self.senderID = senderID
        self.written = written
        self.changed = changed
    }
}

/// Preferences as a window sees them: an explorer window sees the app's with its own session on top, and what it
/// changes of its session stays its own. Other windows (Settings) see and change the app's only. Only the keys the
/// whole app shares are told to the other windows.
@MainActor
public final class WindowPreferenceChannel {
    private let store: AppStateStore
    /// The id of the explorer window a window belongs to; nil for other windows.
    private let explorerWindowID: (Int?) -> String?
    /// Told of every change, with only the keys the whole app shares.
    public var onPreferencesChanged: (AppPreferences, PreferencesChange) -> Void

    public init(
        store: AppStateStore, explorerWindowID: @escaping (Int?) -> String?,
        onPreferencesChanged: @escaping (AppPreferences, PreferencesChange) -> Void = { _, _ in }
    ) {
        self.store = store
        self.explorerWindowID = explorerWindowID
        self.onPreferencesChanged = onPreferencesChanged
    }

    public func preferences(for senderID: Int?) -> AppPreferences {
        explorerWindowID(senderID).map(store.windowPreferences) ?? store.preferences()
    }

    /// A change made in the window `senderID` (`$0.theme = .dark`); every window is told of it, with the keys it set
    /// that the whole app shares.
    @discardableResult
    public func update(from senderID: Int?, _ change: (inout EditedPreferences) -> Void) -> AppPreferences {
        var written: [PreferenceKey] = []
        let windowID = explorerWindowID(senderID)
        let appBefore = store.preferences()
        let seenBefore = windowID.map(store.windowPreferences) ?? appBefore
        let preferences =
            if let windowID {
                store.updateWindow(windowID) {
                    change(&$0)
                    written = $0.written
                }
            } else {
                store.update {
                    change(&$0)
                    written = $0.written
                }
            }
        // What belongs to one window (its tabs, panels) stays with it.
        let shared = Set(written.filter { !$0.isWindowSessionKey })
        let app = store.preferences()
        // Only a key that was set can have another value now.
        let changed = written.filter {
            app.differs(in: $0, from: appBefore) || preferences.differs(in: $0, from: seenBefore)
        }
        onPreferencesChanged(
            app, PreferencesChange(keys: shared, senderID: senderID, written: Set(written), changed: Set(changed)))
        return preferences
    }

}

/// What Copy, Cut and the Adds put on the clipboard, in whichever window: every window pastes it. A clipboard built
/// up with Add that a Copy or Cut replaced is kept too, once, to be put back.
///
/// In the live app it keeps in step with the system's clipboard (`system`): what is done to put files on it (Copy,
/// Cut, the Adds, Put Back, Copy Again for Other Apps) is written there, so other apps paste it; what only tidies it
/// (an item taken off, followed to where it went, the list emptied or used up) is written only while the system's
/// clipboard still holds the list, so it never writes over something copied elsewhere since; and files another app
/// copied take its place, as a Copy would (`lookAtSystem`). Text or a picture copied elsewhere leaves it as it is.
@MainActor
public final class SharedClipboard {
    public private(set) var contents: CopyPasteClipboard = .empty
    /// The clipboard built with Add that the last Copy or Cut replaced: Put Back brings it back. Gone at the next
    /// Copy or Cut, a Clear Clipboard, or a quit.
    public private(set) var previous: CopyPasteClipboard? {
        didSet { if previous == nil { offersPutBack = false } }
    }
    /// A list was just kept to be put back, and hasn't been put back: the clipboard button's badge and the dot on Put
    /// Back's row show then. Put Back clears it, though the list it replaced can be put back in turn: the dot said the
    /// list could come back, and it has.
    public private(set) var offersPutBack = false
    /// Tells every window but the one that changed it.
    public var sendToOtherWindows: (_ senderID: Int?, CopyPasteClipboard) -> Void
    /// The system's clipboard it keeps in step with; nil in tests that don't ask for one, which leave this Mac's alone.
    var system: SystemFileClipboard? {
        didSet { system?.onWritesSettled = { [weak self] leftOut in self?.writesSettled(leftOut: leftOut) } }
    }
    /// Asks for a look at the system's clipboard, said by the window in front (`ExplorerWindows`): once Browsey's
    /// writes are done, as a look while they were under way found nothing new.
    var lookRequested: () -> Void = {}
    /// Browsey is the active app: only then does it look of its own accord, never in the background; becoming active
    /// looks anyway. Tests say; with no app (a test process that started none), it is not active.
    var isAppActive: () -> Bool = { NSApp?.isActive ?? false }
    /// Goes up each time something is done to put files on it (a Copy, a Cut, an Add, Put Back, Copy Again for Other
    /// Apps), not when files another app copied are taken in: a Clear that waited for a look clears only if nothing
    /// was put on meanwhile.
    private(set) var deliberateChanges = 0
    /// The windows are being told of files another app copied: their marks don't flash, as the person did nothing in
    /// Browsey.
    private(set) var isTakingIn = false
    /// The look under way, reading the files of the copy at its change count.
    private var looking: (task: Task<TakenIn?, Never>, changeCount: Int)?
    /// Whether a system-clipboard look or write is currently in flight, for deterministic tests.
    var hasPendingSystemWork: Bool { looking != nil || system?.hasPendingWrites == true }

    public init(sendToOtherWindows: @escaping (Int?, CopyPasteClipboard) -> Void = { _, _ in }) {
        self.sendToOtherWindows = sendToOtherWindows
    }

    /// Whether the system's clipboard writes it out when it changes (`set`).
    public enum SystemWrite: Equatable, Sendable {
        /// Something was done to put files on it (an Add): written whatever the system's clipboard holds.
        case always
        /// It was only tidied: written only while the system's clipboard holds its list, and only if its files changed.
        case whileHeld
    }

    /// Puts `clipboard` on it. With `follows`, only while it still holds what was captured then: the window that moved
    /// an item follows it on the clipboard, but not after another window copied something else. False when it
    /// didn't take it. An emptied clipboard has nothing to put back. `systemWrite` says whether the system's clipboard
    /// follows.
    @discardableResult
    public func set(
        _ clipboard: CopyPasteClipboard, follows: String? = nil, from senderID: Int?,
        systemWrite: SystemWrite = .whileHeld
    ) -> Bool {
        if let follows {
            guard let current = contents.capturedAt, current.utf16.elementsEqual(follows.utf16) else { return false }
        }
        let before = contents
        if !clipboard.hasItems && follows == nil { previous = nil }
        if systemWrite == .always { deliberateChanges += 1 }
        contents = clipboard
        writeOut(from: before, systemWrite)
        sendToOtherWindows(senderID, clipboard)
        return true
    }

    /// A Copy or Cut: `clipboard` takes the place of what is there, which is kept to be put back when it was built
    /// with Add. Answers what was kept, if anything. The system's clipboard holds it.
    @discardableResult
    public func replace(with clipboard: CopyPasteClipboard, from senderID: Int?) -> CopyPasteClipboard? {
        keep(contents)
        contents = clipboard
        deliberateChanges += 1
        system?.write(clipboard, deliberate: true)
        sendToOtherWindows(senderID, clipboard)
        return previous
    }

    /// Put Back: the clipboard kept takes the place of the one there now, which is kept in turn, so a second Put
    /// Back swaps them again. False with nothing kept. The system's clipboard holds what was put back.
    @discardableResult
    public func putBack(from senderID: Int?) -> Bool {
        guard let kept = previous else { return false }
        previous = contents.hasItems ? contents : nil
        offersPutBack = false
        contents = kept
        deliberateChanges += 1
        system?.write(kept, deliberate: true)
        sendToOtherWindows(senderID, kept)
        return true
    }

    /// What a write or another app did to the items follows on the clipboard kept as well (`ClipboardRules`), so it
    /// is put back where its items are now.
    public func followKept(_ follow: (CopyPasteClipboard) -> CopyPasteClipboard) {
        guard let kept = previous else { return }
        let followed = follow(kept)
        let next = followed.hasItems ? followed : nil
        guard next != kept else { return }
        previous = next
        // The windows' buttons and an open list show what can be put back: the badge goes with the last item.
        sendToOtherWindows(nil, contents)
    }

    private func keep(_ replaced: CopyPasteClipboard) {
        previous = replaced.isGrown ? replaced : nil
        offersPutBack = previous != nil
    }

    private func writeOut(from before: CopyPasteClipboard, _ systemWrite: SystemWrite) {
        guard let system else { return }
        switch systemWrite {
        case .always:
            system.write(contents, deliberate: true)
        case .whileHeld:
            if system.holdsList, ClipboardRules.changesSystemItems(from: before, to: contents) {
                system.write(contents, deliberate: false)
            }
        }
    }

    // MARK: The system's clipboard

    /// Something other than files was copied, in Browsey or another app, since its list was last on the system's
    /// clipboard: ⌘V pastes the list here, other apps paste what was copied (the list's "Pastes in Browsey only").
    var isOnlyHere: Bool {
        guard let system, contents.hasItems else { return false }
        return !system.holdsList
    }

    /// Something was copied, in some app, since the system's clipboard was last looked at, or a look at it is under
    /// way: what Paste and the Adds act on may change.
    var hasUnlookedChange: Bool {
        guard let system else { return false }
        return looking != nil || system.hasUnlookedChange || system.mayBeOvertaken
    }

    /// The system's clipboard holds files that a look would take in, from what kinds of things it holds, nothing read:
    /// Paste is offered for them before the look, which it does first.
    var mayHaveFilesToTakeIn: Bool {
        guard let system, hasUnlookedChange, system.canRead() else { return false }
        let types = system.pasteboard.types ?? []
        return types.contains(.fileURL) || types.contains(SystemFileClipboard.legacyFilenames)
    }

    /// Copy Again for Other Apps: the list goes on the system's clipboard again, in place of what was copied since.
    func copyAgainForOtherApps() {
        guard let system, contents.hasItems else { return }
        deliberateChanges += 1
        system.write(contents, deliberate: true)
        sendToOtherWindows(nil, contents)
    }

    /// Browsey's writes are done. One another app copied ahead of left the list pasting in Browsey only, which an open
    /// list says; and what was copied meanwhile is looked at now, as looks found nothing new while the writes ran.
    private func writesSettled(leftOut: Bool) {
        if leftOut, contents.hasItems { sendToOtherWindows(nil, contents) }
        if hasUnlookedChange, isAppActive() { lookRequested() }
    }

    /// Files another app copied, taken in.
    struct TakenIn: Equatable {
        var count: Int
        /// The clipboard built with Add that they replaced, kept to be put back.
        var kept: CopyPasteClipboard?
    }

    /// Looks at the system's clipboard: files another app copied since the last look take the place of the list, as a
    /// Copy would, each to be copied, the list kept to be put back when it was built with Add; anything else
    /// copied leaves it as it is. The files are read and made into the list off the main thread, and a copy made
    /// meanwhile is looked at in turn, so what ⌘V pastes after this is what was copied last. Every window is told.
    /// A look of the same copy already under way is waited for; one of an older copy is left to give way.
    /// Answers what this look took in, to the caller that started it: one that only waited gets nil, so the toast that
    /// may follow is said once.
    @discardableResult
    func lookAtSystem() async -> TakenIn? {
        var taken: TakenIn?
        // A copy made while the files of the one before were read is looked at too; a few in a row is the most a
        // person makes in that time.
        for _ in 0..<3 {
            guard let system else { return taken }
            // Something may have been copied ahead of Browsey's writes under way: once they are done, the clipboard
            // is what was copied last, and is looked at as it is then.
            if system.mayBeOvertaken { await system.settled() }
            if let looking, looking.changeCount == system.changeCount {
                _ = await looking.task.value
                continue
            }
            let found = system.look()
            if found == .somethingElse, contents.hasItems {
                // The list now pastes in Browsey only: an open list says so, and offers to copy it again.
                sendToOtherWindows(nil, contents)
            }
            guard case .files(let changeCount) = found else { return taken }
            let name = system.pasteboard.name
            let hold = system.beforeRead
            let stamp = WindowWriteActions.clipboardStamp()
            let task = Task { @MainActor [weak self] () -> TakenIn? in
                let list = await BlockingWork.run {
                    Self.list(SystemFileClipboard.items(onPasteboardNamed: name, hold: hold), stamp: stamp)
                }
                guard let self else { return nil }
                // Done before anyone waiting on it goes on, so the next look is a look of its own; a newer look under
                // way is left as it is.
                if self.looking?.changeCount == changeCount { self.looking = nil }
                return takeIn(list, at: changeCount)
            }
            looking = (task, changeCount)
            if let found = await task.value { taken = found }
        }
        return taken
    }

    /// The list made of the files another app copied, as read: each to be copied (`ClipboardRules.takeIn`).
    private nonisolated static func list(_ items: [DraggedInItem], stamp: String) -> CopyPasteClipboard {
        var entries: [DiskPath: ClipboardSourceEntry] = [:]
        for item in items {
            entries[DiskPath(item.path)] = ClipboardSourceEntry(
                kind: item.kind.rules, isSymlink: item.kind == .symlinkFile || item.kind == .symlinkDirectory)
        }
        return ClipboardRules.takeIn(items.map { DiskPath($0.path) }, entries: entries, stamp: stamp)  // path-border
    }

    /// The list read for a look at `changeCount` takes the place of Browsey's, unless something was copied since (the
    /// next look takes that), Browsey put something on its clipboard meanwhile (its write is under way, and what the
    /// person did last), or none of the files is there.
    private func takeIn(_ list: CopyPasteClipboard, at changeCount: Int) -> TakenIn? {
        guard let system, system.changeCount == changeCount, !system.hasPendingWrites, list.hasItems else {
            return nil
        }
        keep(contents)
        contents = list
        system.tookIn(at: changeCount)
        isTakingIn = true
        sendToOtherWindows(nil, list)
        isTakingIn = false
        return TakenIn(count: list.picks.count, kept: previous)
    }
}

/// Every folder's view, as every window sees it (View ▸ Folder View): saved in the store, and told to every window when
/// it changes, so a pane on a folder whose view was saved elsewhere shows it.
@MainActor
public final class SharedFolderViews {
    private let store: AppStateStore?
    public private(set) var views: FolderViews
    /// Told of every change, with the window it came from.
    public var onChanged: (_ senderID: Int?) -> Void = { _ in }
    /// Posted after every change, for what isn't a window (Settings' list).
    public static let didChange = Notification.Name("BrowseyFolderViewsChanged")
    /// Where a folder that took a view along really is, its links resolved (`followMoves`); a test gives its own.
    private let realPath: (String) -> String

    /// With no store, as in tests, the views are kept for the run only.
    public init(store: AppStateStore? = nil, realPath: @escaping (String) -> String = FolderIdentity.realPath) {
        self.store = store
        self.realPath = realPath
        views = store?.folderViews() ?? FolderViews()
    }

    /// Changes the views; every window is told, when something changed.
    @discardableResult
    public func update(from senderID: Int?, _ change: (inout FolderViews) -> Void) -> FolderViews {
        var changed = views
        change(&changed)
        guard changed != views else { return views }
        views = store?.updateFolderViews { $0 = changed } ?? changed
        onChanged(senderID)
        NotificationCenter.default.post(name: Self.didChange, object: self)
        return views
    }

    /// The view the folder at `path` uses, found by the path alone: a look in memory, with no call to the disk, so
    /// opening a folder costs nothing more however many views are saved.
    public func use(for path: String) -> FolderViewUse? {
        guard !views.isEmpty, !path.isEmpty else { return nil }
        return views.use(for: DiskPath(path))  // path-border
    }

    /// Folders renamed or moved by the app (and by its Undo): their views, and the views inside them, go along, to
    /// another disk too, as nothing ties a view to a disk. A view is found by its folder's real path, and a move may
    /// name where it went through a link (a folder dropped on a link to a folder): where a view goes along, the disk
    /// is asked once where that is. A move that carries no view asks nothing.
    public func followMoves(_ moves: [PathMove]) {
        guard !moves.isEmpty else { return }
        update(from: nil) { views in
            // path-border
            views.moved(
                moves.map { (from: DiskPath($0.from), to: DiskPath($0.to)) },
                destination: { DiskPath(realPath($0.string)) })
        }
    }
}
