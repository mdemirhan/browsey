// What the app shell needs of the explorer windows
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import os

/// Screen places as `app-state.json` keeps them: from the top left of the main screen, y growing down.
@MainActor
enum ScreenGeometry {
    private static var primaryHeight: CGFloat { NSScreen.screens.first?.frame.height ?? 0 }

    static func bounds(of frame: NSRect) -> WindowBounds {
        WindowBounds(
            x: Double(frame.minX), y: Double(primaryHeight - frame.maxY), width: Double(frame.width),
            height: Double(frame.height))
    }

    static func frame(of bounds: WindowBounds) -> NSRect {
        NSRect(
            x: bounds.x, y: Double(primaryHeight) - bounds.y - bounds.height, width: bounds.width,
            height: bounds.height)
    }

    /// Where a stored window goes; one with no place is centered on the main screen.
    static func frame(for stored: StoredWindowState) -> NSRect {
        if let x = stored.x, let y = stored.y {
            return frame(of: WindowBounds(x: x, y: y, width: stored.width, height: stored.height))
        }
        let screen = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame ?? .zero
        return NSRect(
            x: (screen.midX - stored.width / 2).rounded(), y: (screen.midY - stored.height / 2).rounded(),
            width: stored.width, height: stored.height)
    }

    /// The usable area of the screen a window at `bounds` is on.
    static func workArea(for bounds: WindowBounds) -> WindowBounds {
        let frame = frame(of: bounds)
        let center = NSPoint(x: frame.midX, y: frame.midY)
        let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main ?? NSScreen.screens.first
        return self.bounds(of: screen?.visibleFrame ?? frame)
    }

    nonisolated static func isFolder(_ path: DiskPath) -> Bool {
        var isDirectory: ObjCBool = false

        return FileManager.default.fileExists(atPath: path.string, isDirectory: &isDirectory) && isDirectory.boolValue
    }

    /// Which of `paths` may stay as waiting tabs: a folder, or one whose disk did not answer within `wait` seconds.
    /// They are looked at side by side off the main thread, so a tab on a disk that stopped answering (a network
    /// share gone quiet) holds up the window at most `wait`, not until the disk gives up; such a tab is kept, and
    /// goes to the nearest folder that is there when it is shown.
    ///
    /// The looks go through the app's lane of blocking work, so a launch of many windows on such a share holds no
    /// more threads than any other reads would (`BlockingWork`); those that haven't begun when the wait is over are
    /// never begun. `looksEnded` hears when every look has ended or been dropped, after the answer.
    static func keepsWaitingTabs(
        _ paths: [DiskPath], wait: Double = 0.5,
        isFolder: @escaping @Sendable (DiskPath) -> Bool = { ScreenGeometry.isFolder($0) },
        looksEnded: (@Sendable () -> Void)? = nil
    ) -> [Bool] {
        guard !paths.isEmpty else {
            looksEnded?()
            return []
        }
        let answers = OSAllocatedUnfairLock<[Bool?]>(initialState: Array(repeating: nil, count: paths.count))
        let looked = DispatchGroup()
        let looks = paths.enumerated().map { index, path in
            looked.enter()
            return Task.detached(priority: .userInitiated) {
                if let folder = await BlockingWork.runUnlessCancelled(qos: .userInitiated, { isFolder(path) }) {
                    answers.withLock { $0[index] = folder }
                }
                looked.leave()
            }
        }
        _ = looked.wait(timeout: .now() + wait)
        for look in looks { look.cancel() }
        if let looksEnded { looked.notify(queue: .global(qos: .userInitiated), execute: looksEnded) }
        return answers.withLock { $0.map { $0 ?? true } }
    }
}

/// A notice a window shows.
enum WindowNotice: Equatable {
    /// "A window can have up to 25 tabs".
    case tabLimit
    /// A tab view applied with folders that are gone.
    /// A tab view's folders, or those a window view's tab keeps of its own (`ownTab`), were gone.
    case tabViewFoldersGone(panes: Int, ownTab: Bool = false)
    /// Merge All Windows left windows where they are, for files edited in them and not saved.
    case notMergedForUnsavedFiles(windows: Int)

    var title: String {
        switch self {
        case .tabLimit: "A window can have up to \(AppPreferenceLimits.openTabsLimit) tabs"
        case .tabViewFoldersGone(let panes, let ownTab):
            "The \(ownTab ? "tab" : "tab view")\u{2019}s " + (panes == 1 ? "folder is gone" : "folders are gone")
        case .notMergedForUnsavedFiles(let windows):
            windows == 1
                ? "A window with unsaved changes wasn\u{2019}t merged"
                : "\(FormatLocale.count(windows)) windows with unsaved changes weren\u{2019}t merged"
        }
    }

    /// The line under the title, where the notice has one.
    var message: String? {
        switch self {
        case .tabViewFoldersGone(let panes, _):
            panes == 1 ? "Showing the folder above it" : "Showing folders above them"
        case .tabLimit, .notMergedForUnsavedFiles: nil
        }
    }
}

/// The explorer windows of the app, on native window tabs: each explorer window is a tab group, each tab a
/// window. It plugs `ExplorerWindowController` into AppKit and is the app shell's `ExplorerWindowHost`.
@MainActor
final class ExplorerWindows: ExplorerWindowHost, ExplorerWindowListing {
    let store: AppStateStore
    private(set) var controller: ExplorerWindowController<ExplorerTabGroup>!
    /// What Copy or Cut put on the clipboard, which every window pastes.
    let clipboard = SharedClipboard()
    private var groups: [ExplorerTabGroup] = []
    /// The window opened last.
    var newestGroup: ExplorerTabGroup? { groups.last }
    private var nextGroupNumber = 1_000_000
    private var reconcileScheduled = false

    /// The one folder watch of the app: each window watches its front tab's folder while visible.
    var folderWatches: FolderWatches? {
        didSet {
            folderWatches?.onStreamReconciled = { [weak self] windowID, path in
                guard let self else { return }
                let diskPath = path
                self.watchVisibility.markReconciled(watchID: windowID, path: diskPath)
                self.pane(watchID: windowID)?.noteWatchReconciliationDispatched(for: diskPath)
            }
        }
    }
    /// Per-window-group pause/resume policy for folder watches when windows are off-screen or occluded.
    let watchVisibility: WindowWatchVisibility
    /// Injectable visibility check for tests. When nil, defaults to on-screen visibility when `presentsWindows` is
    /// true, and always visible in headless tests (`presentsWindows == false`).
    var isGroupVisibleForWatching: ((ExplorerTabGroup) -> Bool)?
    /// Something the menu shows changed: which windows are open, which is in front, whether they are on screen.
    var onWindowsChanged: () -> Void = {}
    /// What a tab says the menu should show.
    var onMenuState: (_ windowID: Int, ApplicationMenuState) -> Void = { _, _ in }
    /// Mounts a disk image, opened in the app or from another one.
    var mountDiskImage: (DiskPath) async -> DiskImageOpenResponse = { _ in DiskImageOpenResponse(status: .failed) }
    /// Shows a notice in a window: by default a notification, or a beep when none can show.
    var showNotice: (WindowNotice, NSWindow?) -> Void = { notice, window in
        if !NotificationOverlay.push(.info, title: notice.title, message: notice.message, in: window) {
            NSSound.beep()
        }
    }
    /// A beep: a window view's window doesn't replace one while something is open in it.
    var beep: () -> Void = { NSSound.beep() }
    /// An explorer window closed, and a tab got the keyboard: the file operations follow (`AppWriteOperations`).
    var onExplorerWindowClosed: (ExplorerTabGroup) -> Void = { _ in }
    var onTabFocused: (MainWindowController) -> Void = { _ in }
    /// Off in tests that check a window without putting it on screen: its tabs are made and read, never shown.
    var presentsWindows = true
    /// On in tests whose windows never go on screen: a window is made in the window server only once it is shown, so
    /// nothing is drawn for one never shown, while its views are made and laid out as ever (a fifth of what the
    /// windowless tests cost). A sheet needs the window made, and an animation to run its time: a test of either
    /// leaves this off.
    var defersWindows = false

    /// Where a tab with nowhere else to go opens.
    var home = DiskPath.home {
        didSet {
            if home != oldValue {
                cachedTrashHome = nil
                trashResolveGeneration &+= 1
                trashResolveInFlightGeneration = nil
                resolveTrashHomeInBackground()
            }
        }
    }
    /// Cached real and spelled paths of `home`'s Trash so `syncWatches` never calls `realpath` on the main actor.
    private var cachedTrashHome: (real: DiskPath, spelled: DiskPath)?
    private var trashResolveGeneration: UInt64 = 0
    private var trashResolveInFlightGeneration: UInt64?

    var isTrashHomeResolved: Bool { cachedTrashHome != nil }

    /// Supplies the already-resolved Trash home path (e.g. shared from `AppDelegate`'s `TrashFolders`) so pausing
    /// never needs a main-actor `realpath` call.
    func setResolvedTrashHome(_ realPath: DiskPath) {
        cachedTrashHome = (real: realPath, spelled: home.appending(".Trash"))
        trashResolveInFlightGeneration = nil
    }

    private func resolveTrashHomeInBackground() {
        guard cachedTrashHome == nil, trashResolveInFlightGeneration != trashResolveGeneration else { return }
        let homePath = home
        let generation = trashResolveGeneration
        trashResolveInFlightGeneration = generation
        Task { [weak self] in
            let real = await BlockingWork.run(qos: .utility) { TrashFolders(homePath: homePath).home }
            guard let self, self.trashResolveGeneration == generation else { return }
            self.cachedTrashHome = (real: real, spelled: homePath.appending(".Trash"))
            self.trashResolveInFlightGeneration = nil
            for group in self.liveGroups where self.watchVisibility.isPaused(ObjectIdentifier(group)) {
                self.syncWatches(for: group)
            }
        }
    }
    /// Which disk a path is on: `/Volumes/<name>`, or `/`.
    var volumeRoot: (DiskPath) -> DiskPath = { ExplorerTabs.volumeRootPath($0) }
    private var observers: [any NSObjectProtocol] = []
    private var stopInfoOwnerObserver: (() -> Void)?
    private var volumesToken: SidebarVolumes.Token?
    private var mountedDiskPaths: Set<DiskPath> = []

    init(
        store: AppStateStore, quit: QuitCoordinator,
        watchScheduler: any FolderWatchScheduler = DispatchFolderWatchScheduler()
    ) {
        self.store = store
        self.watchVisibility = WindowWatchVisibility(scheduler: watchScheduler)
        // The app's own tab commands open tabs; macOS doesn't make windows into tabs by itself.
        NSWindow.allowsAutomaticWindowTabbing = false
        var host = ExplorerWindowController<ExplorerTabGroup>.Host(
            store: store,
            createWindow: { [unowned self] record, launch in makeGroup(record, launch: launch) },
            workArea: { ScreenGeometry.workArea(for: $0) })
        host.homePath = { [unowned self] in home }
        // The waiting tabs of every window a launch brings back are looked at together, side by side off the main
        // thread, before any window opens: a share that stopped answering holds the launch `keepsWaitingTabs`'s wait
        // once, not once for each window.
        host.openingStartupWindows = { [unowned self] records, startupFolderPath, open in
            let paths = records.enumerated().flatMap { index, record in
                StartupTabs.askedPaths(
                    waitingStartups(
                        record,
                        launch: ExplorerLaunchContext(startupFolderPath: index == 0 ? startupFolderPath : nil)
                    ).waiting)
            }
            startupAnswers = waitingAnswersByFolder(paths)
            defer { startupAnswers = nil }
            open()
        }
        host.windowsChanged = { [unowned self] in onWindowsChanged() }
        controller = ExplorerWindowController(host: host, quit: quit)
        watchVisibility.onPauseStateChanged = { [weak self] groupID, _ in
            guard let self,
                let group = self.groups.first(where: { ObjectIdentifier($0) == groupID && !$0.isDestroyed })
            else { return }
            self.syncWatches(for: group)
        }
        // Copy or Cut in one window is told to the others: their marks and buttons follow; a window opened later finds
        // it there.
        clipboard.sendToOtherWindows = { [unowned self] senderID, _ in
            for tab in allTabs where tab.windowID != senderID { tab.clipboardChanged() }
        }
        clipboard.lookRequested = { [weak self] in self?.lookAtSystemClipboard() }
        // What another app copied is looked at when Browsey becomes the active app, and when the menu bar opens (a
        // copy made by a tool in the background while Browsey was in front), so the clipboard button, the marks and
        // Paste show what ⌘V pastes. Nothing is read when nothing was copied since.
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.lookAtSystemClipboard() }
            })
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didHideNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.allGroupsVisibilityChanged() }
            })
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSApplication.didUnhideNotification, object: nil, queue: .main
            ) { [weak self] _ in
                MainActor.assumeIsolated { self?.allGroupsVisibilityChanged() }
            })
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification, object: nil, queue: .main
            ) { [weak self] notification in
                let window = notification.object as? NSWindow
                MainActor.assumeIsolated { self?.windowOcclusionChanged(window) }
            })
        stopInfoOwnerObserver = InfoPopOut.shared.observeOwnerChanged { [weak self] previous, current in
            guard let self else { return }
            if let group = previous?.group { self.groupVisibilityChanged(group) }
            if let group = current?.group, group !== previous?.group { self.groupVisibilityChanged(group) }
        }
        observers.append(
            NotificationCenter.default.addObserver(
                forName: NSMenu.didBeginTrackingNotification, object: nil, queue: .main
            ) { [weak self] notification in
                let menu = (notification.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated {
                    guard let menu, let bar = NSApp.mainMenu, menu == ObjectIdentifier(bar) else { return }
                    self?.lookAtSystemClipboard()
                }
            })
        observers.append(
            NSWorkspace.shared.notificationCenter.addObserver(
                forName: NSWorkspace.didUnmountNotification, object: nil, queue: .main
            ) { [weak self] notification in
                let volume = notification.userInfo?[NSWorkspace.volumeURLUserInfoKey] as? URL
                MainActor.assumeIsolated { self?.diskUnmounted(at: volume) }
            })
        volumesToken = SidebarVolumes.shared.observe { [weak self] in self?.volumesChanged($0) }
        observers.append(
            NotificationCenter.default.addObserver(forName: StartupDisk.nameChanged, object: nil, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    for group in self?.groups ?? [] { group.startupDiskNameChanged() }
                }
            })
    }

    isolated deinit {
        watchVisibility.stopAll()
        stopInfoOwnerObserver?()
        for observer in observers {
            NotificationCenter.default.removeObserver(observer)
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
    }

    // MARK: Tabs that follow the disk

    /// The disks listed changed: one listed before and not now is gone from where it was, unmounted or renamed (a
    /// rename is /Volumes/Old going and /Volumes/New coming).
    private func volumesChanged(_ volumes: [Volume]) {
        let mounted = Set(volumes.map(\.path))
        let unmounted = mountedDiskPaths.subtracting(mounted)
        let changed = mounted != mountedDiskPaths
        mountedDiskPaths = mounted
        disksUnmounted(unmounted)
        // Each disk has its part of the Trash.
        if changed { folderWatches?.restartWatches(of: TrashFolders(homePath: home).home) }
    }

    /// The system says the disk mounted at `volume` went. Its notice spells the folder the disk was mounted at as a
    /// URL does, with an accent taken apart whatever the folder is named, and the clipboard's items are compared with
    /// it byte for byte. A folder in /Volumes is taken as the mount table spelled it while the disk was there
    /// (`mountedSpelling`), which is how the disk's items are spelled. A disk mounted at a folder of the user's own
    /// leaves that folder behind: it is asked how it is spelled, off the main thread.
    func diskUnmounted(at volume: URL?) {
        guard let told = volume.flatMap(DiskPath.init(urlSpelling:)) else { return }
        if let known = Self.mountedSpelling(of: told, among: mountedDiskPaths) { return disksUnmounted([known]) }
        Task { [weak self] in
            let path = await BlockingWork.run { told.asOnDisk() }
            self?.disksUnmounted([path])
        }
    }

    /// The folder in /Volumes a notice names, as the mount table spelled it while the disk was there: the disk's items
    /// are spelled so, which the notice may not be. Matched as Eject matches a disk's folder, by its text: one folder
    /// in /Volumes can't be spelled two ways, so this can't take one disk for another. Nil outside /Volumes, and for a
    /// disk the mount table didn't have.
    static func mountedSpelling(of told: DiskPath, among mounted: Set<DiskPath>) -> DiskPath? {
        guard told.isInside("/Volumes") else { return nil }
        if mounted.contains(told) { return told }
        return mounted.first { NameKeys.pathsMatchIgnoringEncoding($0, told) }
    }

    /// Disks just unmounted, by the folders they were mounted at: every window lets go of them, and the
    /// clipboard of what was on them, each item on its own; the window in front names the cut ones in a notification.
    func disksUnmounted(_ mountPaths: Set<DiskPath>) {
        guard !mountPaths.isEmpty else { return }
        for group in groups where !group.isDestroyed {
            group.disksUnmounted(mountPaths, homePath: home, volumeRoot: volumeRoot)
        }
        let before = clipboard.contents
        let gone = Array(mountPaths)
        let followed = ClipboardRules.followThroughRemoval(before, gone)
        clipboard.followKept { ClipboardRules.followThroughRemoval($0, gone) }
        if followed != before {
            clipboard.set(followed, follows: before.capturedAt, from: nil)
            CutItemsLeftNotice.show(from: before, to: followed, in: controller.frontWindow()?.selected?.window)
        }
    }

    /// Takes in files another app copied since the last look (`SharedClipboard.lookAtSystem`); the window in front
    /// says so when they replaced a list built with Add.
    func lookAtSystemClipboard() {
        guard clipboard.hasUnlookedChange else { return }
        Task { [weak self] in
            guard let taken = await self?.clipboard.lookAtSystem() else { return }
            self?.controller.frontWindow()?.selected?.clipboardUI.clipboardTookIn(taken)
        }
    }

    /// A file operation's progress, from whichever window ran it, reaches every window: once one that renamed or moved
    /// folders has ended, every window's tabs follow them.
    /// The write coordinator sends every progress event here (`AppWriteOperations`).
    func writeOperationProgress(_ event: WriteOperationProgress) {
        let moves = ExplorerTabs.followedMoves(event)
        // The folders' views go along first, so the tabs that follow find them at the new place.
        folderViews?.followMoves(moves)
        itemsMoved(moves)
    }

    /// Every folder's view (`SharedFolderViews`), which follows the folders the app renames and moves.
    var folderViews: SharedFolderViews?

    /// A folder's view was saved, changed or removed: every pane on a folder it covers shows it.
    func folderViewsChanged(from senderID: Int?) {
        for tab in allTabs { tab.folderViewsChanged() }
    }

    /// Folders renamed or moved: every window's tabs follow them.
    private func itemsMoved(_ moves: [PathMove]) {
        guard !moves.isEmpty else { return }
        for group in groups where !group.isDestroyed {
            group.followMovedItems(moves)
        }
    }

    // MARK: ExplorerWindowHost

    var windows: any ExplorerWindowListing { self }

    func openStartupWindows(folder: DiskPath?) {
        controller.openStartupWindows(folder: folder)
    }

    func openDefaultWindow(initialCommand: AppCommand?) {
        controller.openDefaultWindow(initialCommand: initialCommand)
    }

    func openNewWindowFromFront() {
        controller.openNewWindowFromFront()
    }

    func bringToFront() {
        controller.bringToFront()
    }

    func openFromOtherApp(_ request: OpenRequest) -> Bool {
        controller.openFromOtherApp(request)
    }

    func openWindowOnFolder(_ path: DiskPath, selecting selectPath: DiskPath? = nil) {
        controller.openWindowOnFolder(path, selecting: selectPath)
    }

    // MARK: ExplorerWindowListing

    /// The tab in front of the explorer window in front.
    var front: (any ExplorerWindowHandle)? { controller.frontWindow()?.selected }
    var count: Int { controller.windows.count }
    var hasOneOnScreen: Bool { liveGroups.contains { $0.isVisible && !$0.isMinimized } }

    /// The explorer tab a window is part of: its own, a sheet's or a popover's (Tags…, the permissions), or the one
    /// the Info panel in a window of its own describes, so the menus act on that tab while those have the keyboard.
    func handle(for window: NSWindow) -> (any ExplorerWindowHandle)? { Self.tab(for: window) }

    /// The same, for what asks without the app's windows at hand (the File menu's row of tag colors).
    static func tab(for window: NSWindow) -> MainWindowController? {
        var current: NSWindow? = window
        while let candidate = current {
            if let tab = (candidate as? ExplorerTabWindow)?.explorerTab, tab.group != nil { return tab }
            if candidate is InfoPopOutWindow {
                guard let owner = InfoPopOut.shared.owner, owner.group != nil else { return nil }
                return owner
            }
            current = candidate.sheetParent ?? candidate.parent
        }
        return nil
    }

    func handle(windowID: Int) -> (any ExplorerWindowHandle)? {
        tab(windowID: windowID)
    }

    /// The explorer windows still open: the tab groups not yet closed, oldest first.
    var liveGroups: [ExplorerTabGroup] { groups.filter { !$0.isDestroyed } }

    /// Every open tab, window by window.
    var allTabs: [MainWindowController] { groups.flatMap(\.tabs) }

    func tab(windowID: Int) -> MainWindowController? {
        allTabs.first { $0.windowID == windowID }
    }

    // MARK: Preferences

    /// A preference changed in any window: every explorer window that follows preferences is told.
    func preferencesChanged(_ preferences: AppPreferences, _ change: PreferencesChange) {
        for tab in allTabs {
            tab.preferencesChanged(change)
        }
        // Saved, renamed, removed or put in another order: Layout lists them again, and the Views window.
        if change.keys.contains(.tabViews) || change.keys.contains(.windowViews)
            || change.keys.contains(.newTabViewID)
        {
            for group in liveGroups { group.reportMenuStates() }
            ViewsWindowController.savedViewsChanged()
        }
    }

    // MARK: Running operations

    /// The tab in front of the window a running operation goes to when its own window closes; nil for a
    /// window closed with Stop and Close, or with no other window open. The write coordinator asks it.
    func successor(ofExplorerWindow windowID: Int) -> MainWindowController? {
        controller.successor(of: windowID)?.selected
    }

    // MARK: Opening

    /// Whether each of `paths` may stay as a waiting tab (`ScreenGeometry.keepsWaitingTabs`); a test gives its own.
    var keepsWaitingTabs: ([DiskPath]) -> [Bool] = { ScreenGeometry.keepsWaitingTabs($0) }
    /// While a launch opens its windows, what was found of their waiting tabs' folders, all looked at once
    /// (`Host.openingStartupWindows`), by their bytes.
    private var startupAnswers: [DiskPath: Bool]?

    /// `keepsWaitingTabs` for `paths`, as found for the launch where it was looked at, the rest looked at now.
    private func waitingAnswers(_ paths: [DiskPath]) -> [Bool] {
        let known = startupAnswers ?? [:]
        let missing = paths.filter { known[$0] == nil }
        let found = missing.isEmpty ? [:] : waitingAnswersByFolder(missing)
        return paths.map { known[$0] ?? found[$0] ?? true }
    }

    /// `keepsWaitingTabs` asked once for each folder of `paths`, by its bytes: tabs waiting on one folder, in one
    /// window or several, are one look, and have one answer.
    private func waitingAnswersByFolder(_ paths: [DiskPath]) -> [DiskPath: Bool] {
        var seen = Set<DiskPath>()
        let folders = paths.filter { seen.insert($0).inserted }
        return Dictionary(uniqueKeysWithValues: zip(folders, keepsWaitingTabs(folders)))
    }

    /// The tabs `record` opens with, as `launch` resolves them, the one in front among them, and those that wait.
    private func waitingStartups(_ record: StoredExplorerWindow, launch: ExplorerLaunchContext) -> (
        startups: [StartupTab], active: Int, waiting: [StartupTab], waitingIndexes: [Int]
    ) {
        let preferences = store.windowPreferences(record.id)
        let resolved = StartupTabs.resolve(
            preferences, homePath: home, startupFolderPath: launch.startupFolderPath, restoreTabs: launch.restoreTabs,
            savedHome: BrowserPane.savedHome)
        let startups = resolved.tabs.map {
            StartupTabs.withoutRemovedFavorite($0, preferences, savedHome: BrowserPane.savedHome)
        }
        let waiting = startups.indices.filter { $0 != resolved.activeIndex }
        return (startups, resolved.activeIndex, waiting.map { startups[$0] }, waiting)
    }

    private func makeGroup(_ record: StoredExplorerWindow, launch: ExplorerLaunchContext) -> ExplorerTabGroup {
        let preferences = store.windowPreferences(record.id)
        // A waiting tab whose folder is gone is dropped, unless its second pane's folder is there: then it waits with
        // that pane alone. The one in front reads its own, and opens Home if it can't.
        let opening = waitingStartups(record, launch: launch)
        let startups = opening.startups
        let waiting = opening.waitingIndexes
        let kept = StartupTabs.waitingTabs(opening.waiting, homePath: home) { waitingAnswers($0) }
        let waits = Dictionary(uniqueKeysWithValues: zip(waiting, kept))
        var tabs: [StartupTab] = []
        var active = 0
        for (index, startup) in startups.enumerated() {
            if index == opening.active {
                active = tabs.count
                tabs.append(startup)
            } else if let waitingTab = waits[index] ?? nil {
                tabs.append(waitingTab)
            }
        }
        let frame = ScreenGeometry.frame(for: record.bounds)
        nextGroupNumber += 1
        let group = ExplorerTabGroup(
            windowID: nextGroupNumber, recordID: record.id, session: TabGroupSession(preferences.windowSession),
            frame: frame, host: self)
        let controllers = tabs.enumerated().map { index, startup in
            MainWindowController(
                tab: startup, frame: frame, loadNow: index == active, startsTheWindow: index == active,
                defersWindow: defersWindows)
        }
        let shown = controllers[active]
        shown.onReady = { [weak group, weak shown] in
            group?.events.readyToShow()
            if let command = launch.initialCommand { shown?.perform(command) }
        }
        group.start(with: controllers, active: active)
        groups.append(group)
        if launch.newTab { shown.applyNewTabView() }
        return group
    }

    /// Items opened from another app wait for the window in front. A folder opens in a new tab, and any other item is
    /// selected in its folder in a new tab, with the list given the keyboard. A disk image is mounted and its disk opens in a
    /// new window, or a new tab as Settings says (`openDiskImage`).
    func openRequestsWaiting(in group: ExplorerTabGroup) {
        for request in controller.takeOpenRequests(group.windowID) {
            let path = request.path
            guard request.kind != .diskImage else {
                openDiskImage(path, in: group)
                continue
            }
            guard let tab = group.selected else { continue }
            if request.kind == .folder {
                group.openTab(path: path, from: tab, openedItem: .folder)
                continue
            }
            guard let folder = Paths.parentDirectoryPath(path) else { continue }
            if request.kind == .reveal {
                group.openTab(path: folder, from: tab, openedItem: .selecting([path]))
            } else if tab.shownFolderPath == folder {
                // A window opened on the item's folder for it: by the spelling given until its first read.
                tab.showOpenedItem(.selecting([path]))
            } else {
                // By its real path after, looked up off the main thread: on a disk that stopped answering the look
                // doesn't come back, and the window must not wait for it.
                Task { [weak tab] in
                    let real = await BlockingWork.run { try? NativeFileSystem().realpath(folder) }
                    guard let tab, let real, tab.shownFolderPath == real else { return }
                    tab.showOpenedItem(.selecting([path]))
                }
            }
        }
    }

    /// `openDiskImage`: mounted, and its disk opens in a new window, or a new tab as Settings says. A failure is told in
    /// the window's dialog; one that asks for a password or a licence went to DiskImageMounter, which asks.
    func openDiskImage(_ path: DiskPath, in group: ExplorerTabGroup) {
        Task {
            let response = await mountDiskImage(path)
            guard let tab = group.selected else { return }
            if response.status == .opened, let volumePath = response.volumePath {
                if store.preferences().diskImageOpensIn == .tab {
                    group.openTab(path: volumePath, from: tab)
                } else {
                    group.openNewWindow(from: tab, path: volumePath)
                }
            } else if response.status == .failed {
                // The window's alert.
                let notice = DiskImageNames.describeFailure(path: path, reason: response.reason)
                tab.showNotice(title: notice.title, message: notice.message)
            }
        }
    }

    func tellTabLimit(in window: NSWindow?) {
        showNotice(.tabLimit, window)
    }

    /// Merge All Windows left `windows` windows where they are, for their files not saved: a notification says so, as
    /// there is no other sign that some weren't merged.
    func tellNotMerged(windows: Int, in window: NSWindow?) {
        showNotice(.notMergedForUnsavedFiles(windows: windows), window)
    }

    // MARK: What the windows tell it

    func groupClosed(_ group: ExplorerTabGroup) {
        watchVisibility.groupGone(ObjectIdentifier(group))
        groups.removeAll { $0 === group }
        // An operation it ran goes on in the window in front, or stops.
        onExplorerWindowClosed(group)
    }

    /// A tab closed: its folder is no longer watched, and the menu forgets what it said.
    func tabGone(_ tab: MainWindowController) {
        // The Info panel in a window of its own goes with the tab it describes, until another tab takes it.
        InfoPopOut.shared.ownerGone(tab)
        for pane in tab.panes {
            folderWatches?.watch(windowID: pane.watchID, path: nil)
            watchVisibility.paneGone(watchID: pane.watchID)
        }
        FolderSizeService.shared.forget(windowID: tab.windowID)
    }

    /// The tab got the keyboard: a paused watch resumes, and its folder is read again once the watch runs, as on any
    /// return; otherwise a change its watch could not see is looked for.
    func tabFocused(_ tab: MainWindowController) {
        onTabFocused(tab)
        // The Info panel in a window of its own describes the tab in front.
        InfoPopOut.shared.follow(tab)
        let resumed = tab.group.map { ensureWatchingIfPaused(for: $0) } ?? false
        if !resumed {
            for pane in tab.panes { folderWatches?.checkForMissedChanges(windowID: pane.watchID) }
        }
        tabNavigated(tab)
    }

    /// Only the folder of a visible window's front tab is watched; a tab in the background or in a paused hidden
    /// window reads its folder again when it comes back.
    func tabNavigated(_ tab: MainWindowController) {
        if let group = tab.group {
            syncWatches(for: group)
        }
        reportMenuState(tab)
    }

    /// Reconciles `folderWatches` for every tab and pane in `group` according to selection, loaded state, and pause
    /// state. Separated from `tabNavigated` so visibility transitions do not spuriously re-report menu state.
    func syncWatches(for group: ExplorerTabGroup) {
        guard !group.isDestroyed, let watches = folderWatches else { return }
        let paused = watchVisibility.isPaused(ObjectIdentifier(group))
        let front = group.selected
        let trashPaths = paused ? cachedTrashHome : nil
        if paused && trashPaths == nil {
            resolveTrashHomeInBackground()
        }
        for other in group.tabs {
            for pane in other.panes {
                // A pane that let go of its folder shows nothing that could change.
                guard other === front && pane.loaded, let rawPath = pane.shownFolderPath else {
                    watches.watch(windowID: pane.watchID, path: nil)
                    continue
                }
                let diskPath = rawPath
                // Exempt unified Trash (which runs independent secondary streams on external disks without per-stream
                // `onStart` readiness) so resuming cannot race with late volume streams. While Trash resolution is
                // still running off-main on a freshly changed home path, conservatively keep watching until it lands.
                let isUnifiedTrash = trashPaths.map { diskPath == $0.real || diskPath == $0.spelled } ?? true
                if paused && !isUnifiedTrash {
                    watchVisibility.markPausedPane(watchID: pane.watchID, path: diskPath)
                    watches.pause(windowID: pane.watchID)
                } else {
                    let reconcile = watchVisibility.needsReconciliation(watchID: pane.watchID, path: diskPath)
                    watches.watch(
                        windowID: pane.watchID, path: rawPath, listedModifiedTime: pane.listedModifiedTime,
                        reconcileOnStart: reconcile)
                }
            }
            // A second pane closed since stops being watched.
            if let closed = other.closedPaneWatchID {
                watches.watch(windowID: closed, path: nil)
                watchVisibility.paneGone(watchID: closed)
                other.closedPaneWatchID = nil
            }
        }
    }

    /// Re-evaluates whether `group`'s folder watches should stay active, wait out the pause grace period, or resume.
    func groupVisibilityChanged(_ group: ExplorerTabGroup) {
        guard !group.isDestroyed else { return }
        let visible = groupIsVisibleForWatching(group)
        watchVisibility.visibilityChanged(for: ObjectIdentifier(group), visible: visible) { [weak self, weak group] in
            guard let self, let group, !group.isDestroyed else { return true }
            return self.groupIsVisibleForWatching(group)
        }
    }

    /// O(1) fast check used by interaction hooks before resolving `group.selected`.
    func isGroupWatchPausedOrPending(_ group: ExplorerTabGroup) -> Bool {
        !group.isDestroyed && watchVisibility.isPausedOrPending(ObjectIdentifier(group))
    }

    /// Safety valve: O(1) check called on user interaction (focus, click, scroll, key, drag-enter) so a paused watch
    /// immediately resumes even if an OS occlusion notification was missed. It does nothing unless the window is paused
    /// or about to be; a return goes on as the window coming back into view would (`onPauseStateChanged`,
    /// `syncWatches`): each front pane's folder is read again, lightly, once its watch runs.
    @discardableResult
    func ensureWatchingIfPaused(for group: ExplorerTabGroup) -> Bool {
        guard !group.isDestroyed else { return false }
        let groupID = ObjectIdentifier(group)
        guard watchVisibility.isPausedOrPending(groupID) else { return false }
        return watchVisibility.resumeIfNeeded(groupID)
    }

    /// Refresh (⌘R): a paused window resumes by the same path as any return, every paused pane's read owed staying until
    /// its replacement stream confirms it is live; in a window not paused, a watch that failed is started again. The
    /// tab's own read of the folder, in full, is `MainWindowController.refresh`'s.
    func resumeWatchesForManualRefresh(in tab: MainWindowController) {
        guard let group = tab.group, !group.isDestroyed else { return }
        let resumed = watchVisibility.resumeIfNeeded(ObjectIdentifier(group))
        if !resumed {
            syncWatches(for: group)
        }
    }

    private func allGroupsVisibilityChanged() {
        for group in liveGroups {
            groupVisibilityChanged(group)
        }
    }

    private func windowOcclusionChanged(_ window: NSWindow?) {
        if let tabWindow = window as? ExplorerTabWindow, let group = tabWindow.explorerTab?.group {
            groupVisibilityChanged(group)
        } else if window is InfoPopOutWindow || window == nil {
            allGroupsVisibilityChanged()
        }
    }

    private func groupIsVisibleForWatching(_ group: ExplorerTabGroup) -> Bool {
        if let custom = isGroupVisibleForWatching {
            return custom(group)
        }
        guard presentsWindows else { return true }
        return Self.isGroupVisibleOnScreen(group)
    }

    /// Whether `group` or a visible floating Info panel describing its front tab can currently be seen on screen.
    static func isGroupVisibleOnScreen(_ group: ExplorerTabGroup) -> Bool {
        guard group.isMaterialized, !group.isDestroyed else { return true }
        if NSApp.isHidden { return false }
        if let window = group.selected?.window,
            window.isVisible, !window.isMiniaturized, window.occlusionState.contains(.visible)
        {
            return true
        }
        if let owner = InfoPopOut.shared.owner, owner === group.selected,
            let infoWindow = InfoPopOut.shared.window,
            infoWindow.isVisible, !infoWindow.isMiniaturized, infoWindow.occlusionState.contains(.visible)
        {
            return true
        }
        return false
    }

    func reportMenuState(_ tab: MainWindowController) {
        onMenuState(tab.windowID, tab.menuState)
    }

    /// A folder a window watches changed.
    func folderChanged(windowID: Int, _ change: FolderChange) {
        // Only the folder on screen matters: one left behind may still be telling of a change.
        guard let pane = pane(watchID: windowID) else { return }
        if change.path == pane.folderPath { pane.reload(changedPaths: change.changedPaths) }
    }

    private func pane(watchID: Int) -> BrowserPane? {
        for tab in allTabs {
            if let pane = tab.panes.first(where: { $0.watchID == watchID }) { return pane }
        }
        return nil
    }

    // MARK: Tabs the system moved

    /// Tabs dragged between windows by the system's tab bar: once the move is over, each native tab group is one
    /// explorer window again. Without it, the saved sessions and each window's tab limit (`openTabsLimit`) would go by
    /// windows the tabs are no longer in.
    func scheduleReconcile() {
        guard !reconcileScheduled else { return }
        reconcileScheduled = true
        DispatchQueue.main.async {
            MainActor.assumeIsolated {
                self.reconcileScheduled = false
                self.reconcile()
            }
        }
    }

    private func reconcile() {
        let live = groups.filter { $0.isMaterialized && !$0.isDestroyed && !$0.isArranging }
        guard live.count == groups.filter({ !$0.isDestroyed }).count else {
            // A window is opening or closing its tabs: once it is done.
            return
        }
        let liveIDs = Set(live.map(ObjectIdentifier.init))
        var seen = Set<ObjectIdentifier>()
        var sets: [[MainWindowController]] = []
        for group in live {
            for tab in group.tabs where !seen.contains(ObjectIdentifier(tab)) {
                guard let window = tab.window else { continue }
                let peers = (window.tabbedWindows ?? [window]).compactMap { ($0 as? ExplorerTabWindow)?.explorerTab }
                    .filter { $0.group.map { liveIDs.contains(ObjectIdentifier($0)) } ?? false }
                for peer in peers { seen.insert(ObjectIdentifier(peer)) }
                if !peers.isEmpty { sets.append(peers) }
            }
        }
        if sets.count == live.count,
            zip(sets, live).allSatisfy({ $0.map(ObjectIdentifier.init) == $1.tabs.map(ObjectIdentifier.init) })
        {
            return
        }
        if sendBackSurplusTabs(sets, live) { return }
        // The largest set keeps a window's identity; a set no window can claim becomes a window of its own.
        var claimed = Set<ObjectIdentifier>()
        for set in sets.sorted(by: { $0.count > $1.count }) {
            let owners = live.filter { group in !claimed.contains(ObjectIdentifier(group)) }
                .map { group in (group, set.filter { $0.group === group }.count) }
                .filter { $0.1 > 0 }
                .sorted { $0.1 > $1.1 }
            if let owner = owners.first?.0 {
                claimed.insert(ObjectIdentifier(owner))
                owner.replaceTabs(set)
            } else {
                adopt(set)
            }
        }
        for group in live where !claimed.contains(ObjectIdentifier(group)) {
            controller.absorb(group)
            group.finishAbsorbed()
        }
        // Finalize watch visibility and streams for surviving and newly adopted groups after ownership settles.
        for group in liveGroups {
            groupVisibilityChanged(group)
            syncWatches(for: group)
        }
    }

    /// A window keeps at most its tab limit (`openTabsLimit`): tabs the system dropped on a full one leave it again,
    /// each for a window of its own as if dragged out, and the notice says why in the window of the last one, where the
    /// tab now is. The tab group's change brings the next pass, which makes the windows one again. False when none
    /// left: a tab the system wouldn't take out joins the window, and only the first `openTabsLimit` are saved.
    private func sendBackSurplusTabs(_ sets: [[MainWindowController]], _ live: [ExplorerTabGroup]) -> Bool {
        var sentBack = false
        for set in sets {
            // The window that keeps the set is the one most of its tabs are in; the others arrived.
            let owner = live.max { first, second in
                set.filter { $0.group === first }.count < set.filter { $0.group === second }.count
            }
            let limit = owner?.tabLimit ?? AppPreferenceLimits.openTabsLimit
            guard set.count > limit else { continue }
            let arrived = set.filter { $0.group !== owner }
            var leftWindow: NSWindow?
            for tab in arrived.suffix(set.count - limit) {
                (tab.window as? ExplorerTabWindow)?.leaveTabGroup()
                if (tab.window?.tabbedWindows?.count ?? 1) <= 1 { leftWindow = tab.window }
            }
            guard let leftWindow else { continue }
            tellTabLimit(in: leftWindow)
            sentBack = true
        }
        return sentBack
    }

    @discardableResult
    func adopt(_ tabs: [MainWindowController]) -> ExplorerTabGroup? {
        guard let first = tabs.first, let source = first.group else { return nil }
        nextGroupNumber += 1
        let id = controller.host.newWindowID()
        // The panels of the window it came from, and none of its closed tabs.
        let group = ExplorerTabGroup(
            windowID: nextGroupNumber, recordID: id,
            session: TabGroupSession(store.windowPreferences(source.recordID).windowSession),
            frame: first.window?.frame ?? .zero, host: self)
        group.session.update { $0 = source.session.panels }
        groups.append(group)
        controller.adopt(group, id: id, from: source.windowID)
        group.start(adopting: tabs)
        groupVisibilityChanged(group)
        syncWatches(for: group)
        return group
    }
}
