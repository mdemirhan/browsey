import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// The app shell: it starts the app's services and windows, and answers the system about the app's lifetime and the
/// items other apps open with it.
@MainActor
public final class AppDelegate: NSObject, NSApplicationDelegate {
    public override init() {
        super.init()
        openFiles = OpenFileEntryPoint(
            describe: { Self.describeOpened($0) },
            open: { [weak self] request in self?.openFromOtherApp(request) })
    }

    // MARK: Services

    public private(set) var logger: AppLogger?
    public private(set) var store: AppStateStore?
    /// One directory service for the app, and the one folder watch the windows share.
    public let directoryService = DirectoryService()
    public private(set) var folderWatches: FolderWatches?

    /// The theme and accent every window draws with; a change reaches every window at once.
    public let appearance = AppearanceModel.shared
    /// Settings, Help and About; nil until the services start (`startServices`).
    public private(set) var pageWindows: PageWindows?
    /// What a window changes of the preferences goes through here: it is stored, and told to the appearance, to every
    /// explorer window and to the menu. The toolbar and Settings change the look through it.
    public private(set) var preferenceChannel: WindowPreferenceChannel?

    /// Quit and close while busy. The write coordinator fills `quit.hooks.activeOperation` and `shutDown`.
    public let quit = QuitCoordinator()
    /// The file operations: the crash journal's recovery, the write coordinator, each window's side.
    private(set) var writeOperations: AppWriteOperations?
    private var userDataDirectory: URL?

    /// The explorer windows, made once the state store is open. An event that comes before (a click on the Dock icon
    /// while a second copy hands over, or while a launch stops to say a path can't be used) finds none.
    private(set) var explorerWindows: ExplorerWindows?
    var host: (any ExplorerWindowHost)? { explorerWindows }

    private var openFiles: OpenFileEntryPoint!
    private var diskImages: DiskImageOpener?
    private var mainMenu: MainMenu?
    private var templatesWatch: TemplatesFolderWatch?
    private var activationObserver: (any NSObjectProtocol)?
    private var dockMenu: NSMenu?
    private var isSecondInstance = false
    private var secondInstanceObserver: (any NSObjectProtocol)?
    private var readyToTerminate = false
    private var windowVisibility: WindowVisibilityMonitor?

    // MARK: Launch

    /// The dates' minute timer rests while no window can be seen, and they are read again on the way back.
    private func followWindowVisibility() {
        let clock = RelativeClock.shared
        clock.isWindowVisible = { WindowVisibilityMonitor.anExplorerWindowCanBeSeen() }
        windowVisibility = WindowVisibilityMonitor(
            isVisible: { WindowVisibilityMonitor.anExplorerWindowCanBeSeen() },
            changed: { clock.windowStateDidChange() })
    }

    /// Launch order: a copy started by hand hands over to the one running; otherwise the logger and the state store,
    /// the appearance, the services (the window host among them), the menu and the Dock menu, the startup windows,
    /// then the items that came before them.
    public func applicationDidFinishLaunching(_ notification: Notification) {
        StallLog.start()
        #if DEBUG
            if StallLog.isOn { MeasuredRun.leaveTheFront() }
        #endif
        AppClock.start()
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard !handOverToRunningInstance(arguments) else { return }

        startLogger(arguments)
        let preferences = store?.preferences() ?? AppPreferences.defaults(theme: .auto)
        // Read before the first window sets up the favorites, which marks the launch as no longer the first.
        let showsWelcome = Self.showsWelcome(preferences: preferences, arguments: arguments)
        let running = Self.runningRelease(info: Bundle.main.infoDictionary)
        let updateNote = Self.updateNote(
            preferences: preferences, arguments: arguments, running: running, firstLaunch: showsWelcome)
        // A run driven by a script keeps the app's blue for System, so its pictures are the same on every Mac.
        if !Self.isDrivenRun(arguments) { appearance.followSystemAccent() }
        appearance.apply(theme: preferences.theme, accent: preferences.accent)
        appearance.startFollowingSystem()
        let (explorerWindows, pageWindows) = startServices()
        // The Previews view's budgets, and the walk of its cache on disk a while later.
        PreviewThumbnails.start(preferences.memoryForSpeed)
        // Whether the viewer's pictures are made with HDR, the app's, before any window asks for one.
        PictureLoader.shared.showsHDR = preferences.viewerShowsHDR
        PictureLoader.shared.autoAdjust = preferences.viewerAutoAdjust.options
        followWindowVisibility()
        buildMenus(explorerWindows)
        let flagValues = Set(
            Self.pathFlags.compactMap {
                Self.value(after: $0, in: arguments)
            })
        let launchArguments = arguments.filter { !flagValues.contains($0) }
        let home = DiskPath.home
        // The folder Browsey was launched with, by its path as the disk spells it, which is how the tabs kept from
        // the last run spell theirs: it is looked for among them. The disk is asked here, where it was just asked
        // whether the folder is there, before any window is open.
        let requested = LaunchContext.resolveStartupFolderPath(
            argv: launchArguments,
            cwd: LaunchContext.resolveWorkingDirectory(
                envPWD: ProcessInfo.processInfo.environment["PWD"], cwd: FileManager.default.currentDirectoryPath),
            homePath: home, appPath: Bundle.main.bundlePath
        ).map { DiskPath($0).asOnDisk() }

        #if DEBUG
            let automation = AutomationRunner.options(from: arguments).map { options in
                AutomationRunner(options: options) { [weak self] in
                    self?.explorerWindows?.front as? MainWindowController
                }
            }
            if let scenario = automation?.load(), !scenario.front { AutomationFocus.stayBehind() }
            let start = (automation?.startFolder).map { DiskPath($0).asOnDisk() } ?? requested
        #else
            let start = requested
        #endif

        // The windows open as they were at quit; the folder Browsey was launched with goes to the one in front.
        // A scenario that starts on the home folder starts as a launch with no folder does.
        explorerWindows.openStartupWindows(
            folder: requested == nil && start == home ? nil : start)
        writeOperations?.showStartupNotices()
        // Items Browsey was launched to open go to the window in front.
        openFiles.startupWindowsOpened()
        // A copy that runs beside the others leaves a second launch to the copy it would have handed over to.
        if !Self.runsBesideOthers(arguments, environment: ProcessInfo.processInfo.environment),
            let bundleID = Bundle.main.bundleIdentifier
        {
            secondInstanceObserver = SecondInstance.listen(bundleID: bundleID) { [weak self] in
                guard let self, let host = self.host else { return }
                SecondInstance.arrived(shutdownInProgress: self.quit.shutdownInProgress, host: host)
            }
        }
        #if DEBUG
            if !AutomationFocus.leavesTheFront { NSApp.activate() }
        #else
            if !StallLog.isOn { NSApp.activate() }
        #endif
        if showsWelcome {
            pageWindows.openWelcome(over: explorerWindows.front?.window)
        } else if let updateNote {
            pageWindows.openUpdateNote(version: updateNote, over: explorerWindows.front?.window)
        }
        // The version that ran, for the next launch to tell an update by.
        if let running, !Self.isDrivenRun(arguments), preferences.lastRunVersion != running {
            _ = preferenceChannel?.update(from: nil) { $0.apply { $0.lastRunVersion = running } }
        }
        guard let controller = explorerWindows.front as? MainWindowController else { return }

        #if DEBUG
            if let automation {
                Task { await automation.run() }
                return
            }
        #endif

        if let given = Self.value(after: "--snapshot", in: arguments),
            let snapshot = LaunchContext.launchFlagPath(
                given, currentDirectory: FileManager.default.currentDirectoryPath)
        {
            Task { await WindowSnapshot.write(controller, to: DiskPath(snapshot).url(isDirectory: false)) }
        }
    }

    /// The Welcome window comes at the first launch only: before the first window has set up the favorites, which it
    /// does at once. A run driven by a script starts from nothing every time and never shows it.
    static func showsWelcome(preferences: AppPreferences, arguments: [String]) -> Bool {
        !preferences.favoritesInitialized && !isDrivenRun(arguments)
    }

    /// The release this build is, as "3.0.0"; nil for a run without the build's `Info.plist` (`swift run`).
    static func runningRelease(info: [String: Any]?) -> String? {
        BuildInfo.version(from: info).flatMap(UpdateNote.release(of:))
    }

    /// The version the note after an update names (`UpdateNote`), or nil for none. A run driven by a script never shows
    /// it, as it never shows the Welcome.
    static func updateNote(preferences: AppPreferences, arguments: [String], running: String?, firstLaunch: Bool)
        -> String?
    {
        guard let running, !isDrivenRun(arguments) else { return nil }
        return UpdateNote.version(running: running, lastRun: preferences.lastRunVersion, firstLaunch: firstLaunch)
    }

    private static func value(after flag: String, in arguments: [String]) -> String? {
        arguments.firstIndex(of: flag).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
    }

    /// One Browsey runs at a time: LaunchServices keeps it so for the bundle, and a copy started by hand hands over to
    /// the one running. The second launch ignores its arguments and only brings a window forward, restoring or opening
    /// one if it has to (`SecondInstance`).
    private func handOverToRunningInstance(_ arguments: [String]) -> Bool {
        guard !Self.runsBesideOthers(arguments, environment: ProcessInfo.processInfo.environment),
            let bundleID = Bundle.main.bundleIdentifier,
            let running = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
                .first(where: { $0 != NSRunningApplication.current })
        else { return false }
        running.activate()
        SecondInstance.announce(bundleID: bundleID)
        isSecondInstance = true
        NSApp.terminate(nil)
        return true
    }

    /// A folder no earlier run used: a process number comes round again, and the state left under it would bring back
    /// that run's windows.
    static func drivenUserDataDirectory() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("browsey-driven-\(UUID().uuidString)")
    }

    /// Whether this is a debug build, which alone has what drives the app by a script: `--automation`'s scenarios
    /// and `BROWSEY_ALLOW_MULTIPLE`.
    static let isDebugBuild: Bool = {
        #if DEBUG
            true
        #else
            false
        #endif
    }()

    /// A run driven by a script (automation, a snapshot): it starts from nothing, not from the windows of
    /// the last, and runs beside a Browsey already open instead of handing over to it. A release build has no
    /// scenarios to run, so `--automation` drives nothing there.
    static func drivenRunFlags(debugBuild: Bool = isDebugBuild) -> Set<String> {
        debugBuild ? ["--automation", "--snapshot"] : ["--snapshot"]
    }

    static func isDrivenRun(_ arguments: [String], debugBuild: Bool = isDebugBuild) -> Bool {
        let flags = drivenRunFlags(debugBuild: debugBuild)
        return arguments.contains { flags.contains($0) }
    }

    /// Whether this copy runs beside a Browsey already open instead of handing over to it, and leaves a second launch
    /// to that one: a run driven by a script, or a debug build told to with `BROWSEY_ALLOW_MULTIPLE=1`
    /// (`scripts/stalls.sh`, each run on a data folder of its own). Two copies on one data folder would write over
    /// each other's state and journal, so a release build never does it.
    static func runsBesideOthers(
        _ arguments: [String], environment: [String: String], debugBuild: Bool = isDebugBuild
    ) -> Bool {
        isDrivenRun(arguments, debugBuild: debugBuild) || (debugBuild && environment["BROWSEY_ALLOW_MULTIPLE"] == "1")
    }

    static let pathFlags = ["--user-data-dir", "--automation", "--out", "--elements", "--snapshot"]

    /// What the app says before it stops at launch: a path it was given that it can't use, and what to give instead.
    struct LaunchPathProblem: Equatable {
        var title: String
        var detail: String
    }

    /// The first path flag whose path names nothing from where the app was started (`LaunchContext.launchFlagPath`),
    /// or a scripted run with no `--out` started in `/`, where its report can't be written. Nil when every path can
    /// be followed.
    static func launchPathProblem(_ arguments: [String], currentDirectory: String) -> LaunchPathProblem? {
        for flag in pathFlags {
            guard let given = value(after: flag, in: arguments),
                LaunchContext.launchFlagPath(given, currentDirectory: currentDirectory) == nil
            else { continue }
            return LaunchPathProblem(
                title: "Browsey can\u{2019}t use \u{201C}\(given)\u{201D} for \(flag)",
                detail:
                    "A relative path is taken from the folder Browsey was started in, and the open command starts it in /. "
                    + "Give a full path, such as \"$PWD/\(given)\".")
        }
        if isDebugBuild, value(after: "--automation", in: arguments) != nil,
            value(after: "--out", in: arguments) == nil, currentDirectory == "/"
        {
            return LaunchPathProblem(
                title: "Browsey can\u{2019}t write the report of --automation in /",
                detail: "Give --out a full path: open starts Browsey in /, where the report would go without it.")
        }
        return nil
    }

    /// The folder `--user-data-dir` names (`LaunchContext.launchFlagPath`), made if it isn't there. Nil for a folder
    /// that can't be used, which the app says before it stops: a folder that can't be written made every copy of a
    /// folder fail later with "couldn't save its recovery information", and lost the settings.
    static func userDataFolder(_ given: String, currentDirectory: String) -> String? {
        guard let path = LaunchContext.launchFlagPath(given, currentDirectory: currentDirectory) else { return nil }
        try? FileManager.default.createDirectory(atPath: path, withIntermediateDirectories: true)
        return LaunchContext.isDirectoryOnDisk(path) && FileManager.default.isWritableFile(atPath: path) ? path : nil
    }

    /// Whether the app shows why it stops at launch in an alert: not in a run driven by a script, which nobody
    /// watches and which must never wait on a window, nor in a test process. The reason is written to standard error
    /// in every case.
    static func showsLaunchAlert(driven: Bool, testProcess: Bool = FormatLocale.isTestProcess) -> Bool {
        !driven && !testProcess
    }

    private static func stopAtLaunch(_ problem: LaunchPathProblem, driven: Bool) -> Never {
        FileHandle.standardError.write(Data("\(problem.title). \(problem.detail)\n".utf8))
        if showsLaunchAlert(driven: driven) {
            NSApp.activate()
            let alert = NSAlert()
            alert.messageText = problem.title
            alert.informativeText = problem.detail
            alert.runModal()
        }
        exit(2)
    }

    private func startLogger(_ arguments: [String]) {
        let driven = Self.isDrivenRun(arguments)
        let scratch = Self.drivenUserDataDirectory()
        let currentDirectory = FileManager.default.currentDirectoryPath
        if let problem = Self.launchPathProblem(arguments, currentDirectory: currentDirectory) {
            Self.stopAtLaunch(problem, driven: driven)
        }
        var given: URL?
        if let named = Self.value(after: "--user-data-dir", in: arguments) {
            guard let folder = Self.userDataFolder(named, currentDirectory: currentDirectory) else {
                Self.stopAtLaunch(
                    LaunchPathProblem(
                        title: "Browsey can\u{2019}t use the data folder \u{201C}\(named)\u{201D}",
                        detail: "It can\u{2019}t be made or written. Give --user-data-dir a folder that can be written."
                    ),
                    driven: driven)
            }
            given = DiskPath(folder).url(isDirectory: true)
        }
        let userData = given ?? (driven ? scratch : AppStatePaths.userDataDirectory())
        userDataDirectory = userData
        let logger = AppLogger(filePath: AppStatePaths.appLog(in: userData).path)
        self.logger = logger
        // Which build ran, and from where: a setting lost or changed can be traced to the version that wrote the file.
        // The full version says how far past a release a build is (macOS's own number shows only the release before).
        let info = Bundle.main.infoDictionary
        logger.info(
            "[browsey] app start",
            .context([
                "pid": .number(Double(ProcessInfo.processInfo.processIdentifier)),
                "version": .string(BuildInfo.version(from: info) ?? BuildInfo.fallbackVersion),
                "commit": .string(BuildInfo.commit(from: info) ?? "unknown"),
                "appPath": .string(Bundle.main.bundlePath),
                "userDataPath": .string(userData.path),
                "debugEnabled": .bool(logger.isDebugEnabled),
            ]))
        store = Self.stateStore(in: userData, logger: logger)
        quit.hooks.log = { [weak logger] message in logger?.info(.text("[browsey] \(message)")) }
    }

    /// The store of the app's state in `userData`, whose read and write errors go to the app's log (`app.log` in full,
    /// the unified log privately), or to the unified log alone without one.
    private static func stateStore(in userData: URL, logger: AppLogger?) -> AppStateStore {
        let path = AppStatePaths.appState(in: userData).path
        // The app's own file, in its own folder.
        guard let logger else { return AppStateStore(filePath: DiskPath(path)) }
        return AppStateStore(
            filePath: DiskPath(path),
            onReadError: { error in
                logger.error(.text("[browsey] failed reading app state \(String(describing: error))"))
            },
            onPersistError: { error in
                logger.error(.text("[browsey] failed persisting app state \(String(describing: error))"))
            })
    }

    private func startServices() -> (ExplorerWindows, PageWindows) {
        let store = store ?? Self.stateStore(in: AppStatePaths.userDataDirectory(), logger: logger)
        let windows = ExplorerWindows(store: store, quit: quit)
        explorerWindows = windows
        // Read off the main thread: the windows say "Macintosh HD" until it returns, then the name it read.
        StartupDisk.shared.start()
        let pages = PageWindows(preferences: { [weak self] in self?.store?.preferences() ?? .defaults() })
        pageWindows = pages
        let channel = WindowPreferenceChannel(
            store: store,
            explorerWindowID: { [weak windows] senderID in
                senderID.flatMap { windows?.tab(windowID: $0)?.group?.recordID }
            },
            onPreferencesChanged: { [weak self] preferences, change in self?.preferencesChanged(preferences, change) })
        preferenceChannel = channel
        // Settings reads and writes the app's preferences, not a window's: it asks the channel for no window.
        pages.loadPreferences = { [weak channel] in channel?.preferences(for: nil) ?? store.preferences() }
        pages.updatePreferences = { [weak channel] change in channel?.update(from: nil) { $0.apply(change) } }
        let trash = TrashFolders()
        windows.setResolvedTrashHome(trash.home)
        let folderWatches = FolderWatches(
            .app(cache: directoryService.cache, trash: trash) { [weak windows] windowID, change in
                windows?.folderChanged(windowID: windowID, change)
            })
        self.folderWatches = folderWatches
        windows.folderWatches = folderWatches
        DatesTaken.relievesMemoryPressure()
        directoryService.cache.relievesMemoryPressure()
        let iconStore = FileIconStore()
        // The icons nearly every folder shows are drawn while the first window opens.
        iconStore.preloadGenericIcons()
        iconStore.followSystemColors()
        let folderViews = SharedFolderViews(store: store)
        folderViews.onChanged = { [weak windows] senderID in windows?.folderViewsChanged(from: senderID) }
        windows.folderViews = folderViews
        ExplorerServices.installed = ExplorerServices(
            directoryService: directoryService, iconStore: iconStore, clipboard: windows.clipboard,
            preferences: preferenceChannel, folderViews: folderViews)
        // Copy, Cut and Paste of files go through the system's clipboard, so other apps paste what Browsey copies and
        // Browsey pastes what they copy.
        let systemClipboard = SystemClipboard.appPasteboard
        #if DEBUG
            // A scenario's own clipboard starts empty, so what one scene copied isn't taken in by the next.
            if systemClipboard.name.rawValue == SystemClipboard.scenarioPasteboardName {
                systemClipboard.clearContents()
            }
        #endif
        windows.clipboard.system = SystemFileClipboard(pasteboard: systemClipboard)
        // The sidebar lists a disk image's disk as soon as it is mounted, rather than when the disks' watcher settles.
        // An image being opened is listed in the Activity list, whose Stop ends it: one on a share that stopped
        // answering would otherwise hold it for good.
        let diskImages = DiskImageOpener(
            onMounted: { Task { @MainActor in SidebarVolumes.shared.refresh() } },
            // On the main queue, which keeps their order: an end never comes before its start.
            onOpening: { path, ended in
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { ActivityCenter.shared.diskImageOpening(path, ended: ended) }
                }
            },
            logError: { [weak logger] message in logger?.error(.text(message)) })
        ActivityCenter.shared.stopDiskImage = { path in Task { await diskImages.stop(path) } }
        self.diskImages = diskImages
        windows.mountDiskImage = { await diskImages.open($0) }

        // The journal's recovery runs before any window can write.
        let writes = AppWriteOperations(
            userData: userDataDirectory ?? AppStatePaths.userDataDirectory(), directoryService: directoryService,
            windows: windows, trash: .live(),
            emptyTrash: {
                let result = await TrashState.empty()
                return (result.ok, result.error)
            },
            log: { [weak logger] message in logger?.info(.text(message)) })
        writeOperations = writes
        windows.onExplorerWindowClosed = { [weak writes] group in writes?.explorerWindowClosed(group) }
        windows.onTabFocused = { [weak writes] tab in writes?.tabCameToFront(tab) }
        quit.hooks.activeOperation = { [weak writes] in writes?.busyKind }
        quit.hooks.hasUnsavedEdits = { window in !MainWindowController.tabsWithUnsavedFiles(in: window).isEmpty }
        quit.hooks.confirmUnsavedEdits = { window in await MainWindowController.confirmUnsavedFiles(in: window) }
        quit.hooks.anyWindowOpen = { NSApp.windows.contains { $0.isVisible || $0.isMiniaturized } }
        quit.hooks.frontWindow = { [weak self] in self?.host?.windows.front?.window }
        quit.hooks.recordAllBounds = { [weak windows] in windows?.controller.recordAllBounds() }
        quit.hooks.bringStopQuestionForward = { [weak self, weak windows] in
            // The question hangs from an explorer window, or from the window in front when quitting.
            if windows?.controller.bringStopQuestionForward() == true { return }
            guard let parent = self?.quit.stopQuestionParent else { return }
            if parent.isMiniaturized { parent.deminiaturize(nil) }
            parent.makeKeyAndOrderFront(nil)
        }
        quit.hooks.flushStore = { [weak self] in
            self?.store?.flush()
            // The facts of pictures read in the last moment, which wait to go in with the rest of their folder's.
            PreviewThumbnails.factsDisk.flush()
        }
        quit.hooks.shutDown = { [weak self] in
            // The running operation stops (not Empty Trash), waited for up to 15 s; the folder sizes stop measuring.
            await self?.writeOperations?.shutDown()
            // What was just copied reaches the system's clipboard, so other apps paste it after the quit; waited for
            // up to 3 s, a write of tens of thousands of files taking seconds.
            await self?.explorerWindows?.clipboard.system?.settled(within: .seconds(3))
            self?.explorerWindows?.watchVisibility.stopAll()
            self?.folderWatches?.stopAll()
            // No search goes on walking the disk while the app quits.
            SearchRuntime.shared.close()
            self?.logger?.info("[browsey] app stop", .context(["phase": .string("before-quit")]))
            self?.logger?.flush()
        }
        quit.hooks.showStopQuestion = { question, parent in await StopQuestionAlert.show(question, parent: parent) }
        quit.hooks.exit = { [weak self] in
            self?.readyToTerminate = true
            NSApp.reply(toApplicationShouldTerminate: true)
        }
        return (windows, pages)
    }

    private func buildMenus(_ explorerWindows: ExplorerWindows) {
        let menu = MainMenu(windows: explorerWindows)
        menu.connect(
            openAbout: { [weak self] in self?.pageWindows?.openAbout() },
            openSettings: { [weak self] in self?.pageWindows?.openSettings() },
            openHelp: { [weak self] topic in self?.pageWindows?.openHelp(topic: topic) },
            openOnlineHelp: { [weak self] in self?.pageWindows?.openOnlineHelp() },
            openWindowFor: { [weak self] command in
                // A window opened with none open runs the place chosen once it has opened.
                self?.host?.openDefaultWindow(initialCommand: command)
            },
            openNewWindowFromFront: { [weak self] in self?.host?.openNewWindowFromFront() },
            openWindowView: { [weak self] id, window in
                self?.explorerWindows?.openWindowView(id: id, inPlaceOf: window as? MainWindowController)
            },
            manageViews: { [weak self] pane in self?.explorerWindows?.manageViews(pane) })
        menu.shortcuts = { [weak self] in
            self?.store.map { ShortcutCommands.resolve($0.preferences().shortcutOverrides).bindings }
                ?? ShortcutCommands.defaultBindings
        }
        menu.textEditorName = { [weak self] in self?.store?.preferences().defaultTextEditor.appName }
        menu.returnKeyAction = { [weak self] views in self?.store?.preferences().returnKeyAction(in: views) ?? .rename }
        menu.tabViews = { [weak self] in
            (self?.store?.preferences().tabViews ?? []).map { SavedViewMenuEntry(id: $0.id, name: $0.name) }
        }
        menu.windowViews = { [weak self] in
            (self?.store?.preferences().windowViews ?? []).map { SavedViewMenuEntry(id: $0.id, name: $0.name) }
        }
        menu.tagKeys = { [weak self] in
            self?.store?.preferences().tagKeysInUse(colorNames: FinderTagColor.systemNames) ?? [:]
        }
        // File ▸ New File lists the Templates folder's files, and is built again when they change.
        let templatesPath = AppStatePaths.templates(in: userDataDirectory ?? AppStatePaths.userDataDirectory()).path
        // The app's own folder.
        MainWindowController.templatesFolderPath = DiskPath(templatesPath)
        let templates = TemplatesFolderWatch(path: DiskPath(templatesPath))
        templates.onChange = { [weak menu] in menu?.build() }
        templatesWatch = templates
        MainWindowController.templatesFolderOpened = { [weak templates] in templates?.folderMayExist() }
        activationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
        ) { [weak templates] _ in
            MainActor.assumeIsolated { templates?.folderMayExist() }
        }
        menu.templates = { [weak templates] in templates?.names ?? [] }
        menu.recentCommands = { [weak self] in self?.store?.recentCommands() ?? [] }
        menu.recordCommand = { [weak self] id in self?.store?.recordCommand(id) }
        menu.quitAwaitsAnswer = { [weak self] in self?.terminateReplies.owed ?? false }
        menu.build()
        menu.observeFocus()
        mainMenu = menu
        explorerWindows.onWindowsChanged = { [weak menu] in menu?.sync.windowsChanged() }
        explorerWindows.onMenuState = { [weak menu] windowID, state in
            menu?.sync.setWindowState(windowID: windowID, state)
        }

        dockMenu = ShellActions.makeDockMenu(target: self, action: #selector(dockNewWindow(_:)))
    }

    /// A preference changed, in a window or in Settings: the appearance follows a new theme or accent, every
    /// explorer window and Help are told, and the menu is built again with new keys or a new text editor.
    private func preferencesChanged(_ preferences: AppPreferences, _ change: PreferencesChange) {
        appearance.preferencesChanged(preferences, change)
        // The Previews view's budgets are the app's, followed with no window open too.
        if change.keys.contains(.memoryForSpeed) { PreviewThumbnails.apply(preferences.memoryForSpeed) }
        // So is whether the viewer's pictures are made with HDR, which every viewer shares.
        if change.keys.contains(.viewerShowsHDR) { PictureLoader.shared.showsHDR = preferences.viewerShowsHDR }
        // And how Auto-Adjust works: set before the windows hear of it, so what they ask for again is made so.
        if change.keys.contains(.viewerAutoAdjust) {
            PictureLoader.shared.autoAdjust = preferences.viewerAutoAdjust.options
        }
        explorerWindows?.preferencesChanged(preferences, change)
        pageWindows?.preferencesChanged(preferences, change)
        if change.keys.contains(.shortcutOverrides) || change.keys.contains(.defaultTextEditor)
            || change.keys.contains(.tabViews) || change.keys.contains(.windowViews)
            || change.keys.contains(.returnKeyAction) || change.keys.contains(.previewsReturnKeyAction)
        {
            mainMenu?.build()
        }
    }

    // MARK: The app's lifetime

    public func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    /// A click on the Dock icon. With no explorer window open one opens, even while Settings is open; with every explorer
    /// window minimized the one in front comes back, even into the app's icon, where AppKit counts it as visible.
    public func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        guard let host else { return false }
        logger?.info(
            "[browsey] app activate",
            .context([
                "explorerWindowCount": .number(Double(host.windows.count)),
                "explorerWindowOnScreen": .bool(host.windows.hasOneOnScreen), "hasVisibleWindows": .bool(flag),
            ]))
        ShellActions.activate(shutdownInProgress: quit.shutdownInProgress, host: host)
        return false
    }

    public func applicationDockMenu(_ sender: NSApplication) -> NSMenu? {
        dockMenu
    }

    @objc private func dockNewWindow(_ sender: Any?) {
        host?.openNewWindowFromFront()
    }

    /// Quitting always goes through the quit coordinator, which ends in `NSApp.reply`. A second ⌘Q while it waits for
    /// an operation to stop must not cut that wait short.
    public func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if isSecondInstance || readyToTerminate { return .terminateNow }
        let wasOwed = terminateReplies.asked()
        Task { @MainActor in
            let outcome = await quit.quit()
            if let answer = terminateReplies.answer(outcome, wasOwed: wasOwed) {
                NSApp.reply(toApplicationShouldTerminate: answer)
            }
        }
        return .terminateLater
    }

    private var terminateReplies = TerminateReplies()

    // MARK: Files from Finder

    /// An item opened with Browsey from Finder (Open With), a drop on the Dock icon or `open -a "Browsey" <path>`: a
    /// disk image opens as one opened in Browsey does, a folder opens in a new tab, and any other item is selected in
    /// its folder in a new tab. macOS sends it before the windows are open when it launches Browsey to open it: it
    /// waits for them.
    public func application(_ application: NSApplication, open urls: [URL]) {
        let taken = openFiles.open(Self.paths(ofOpened: urls))
        Task { [weak self] in
            for request in await taken.value {
                self?.logger?.info(
                    "[browsey] open file",
                    .context(["path": .string(request.path.string), "kind": .string(request.kind.rawValue)]))
            }
        }
    }

    /// The paths of the items among `urls`, each in its URL's own spelling, which may not be the disk's
    /// (`describeOpened` asks the disk). What isn't a file's URL is left out.
    nonisolated static func paths(ofOpened urls: [URL]) -> [DiskPath] {
        urls.compactMap { DiskPath(urlSpelling: $0) }
    }

    /// What Browsey does with the item another app opens, or it was launched to open, at `path`; nil for one that
    /// isn't there. The item is named as its disk has it (`DiskPath.itemAsOnDisk`), a link not followed: the system's
    /// URL may spell an accent the other way, and the item is found among its folder's rows, and opened or written to
    /// from there, byte for byte. It looks at the disk, so it is asked off the main thread (`OpenFileEntryPoint`).
    nonisolated static func describeOpened(_ path: DiskPath) -> OpenRequest? {
        LaunchContext.describeOpenedPath(path.itemAsOnDisk())
    }

    /// The window in front takes the item. With no window open, see `ShellActions.openFromOtherApp`; an error is shown on
    /// its own, with no window to show it in.
    private func openFromOtherApp(_ request: OpenRequest) {
        guard let diskImages, let host else { return }
        Task { @MainActor in
            await ShellActions.openFromOtherApp(
                request, shutdownInProgress: quit.shutdownInProgress, host: host,
                mount: { await diskImages.open($0) },
                showFailure: { title, message in
                    let alert = NSAlert()
                    alert.alertStyle = .warning
                    alert.messageText = title
                    alert.informativeText = message
                    alert.addButton(withTitle: "OK")
                    alert.runModal()
                })
        }
    }
}

/// Whether a quit asked of AppKit ("terminate later") still waits for its answer. Each is answered once: a second ⌘Q
/// that comes while the first waits for an operation to stop leaves the answer to the first, and one that only brings
/// forward a question asked for another reason (the last window closing) is answered at once, or AppKit would wait for
/// good.
struct TerminateReplies {
    private(set) var owed = false

    /// A quit was asked of AppKit: whether one was waiting for its answer already.
    mutating func asked() -> Bool {
        defer { owed = true }
        return owed
    }

    /// What to answer AppKit once the quit ended with `outcome`, or nil for nothing (the app exits, or the quit before
    /// answers). `wasOwed` is what `asked` said.
    mutating func answer(_ outcome: QuitCoordinator.Outcome, wasOwed: Bool) -> Bool? {
        switch outcome {
        case .keptWorking:
            owed = false
            return false
        case .questionBroughtForward:
            guard !wasOwed else { return nil }
            owed = false
            return false
        case .exited, .alreadyShuttingDown:
            return nil
        }
    }
}

#if DEBUG
    /// A run measured by scripts/stalls.sh never keeps the front, so the keyboard stays with whatever the person at the
    /// Mac is using: each time the app is made active, the front goes back to the app that last had it.
    @MainActor
    enum MeasuredRun {
        /// The other app in front last.
        private static var before: NSRunningApplication?
        private static var observers: [NSObjectProtocol] = []

        static func leaveTheFront() {
            let front = NSWorkspace.shared.frontmostApplication
            if front != NSRunningApplication.current { before = front }
            observers.append(
                NSWorkspace.shared.notificationCenter.addObserver(
                    forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
                ) { note in
                    let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
                    MainActor.assumeIsolated {
                        if let app, app != NSRunningApplication.current { before = app }
                    }
                })
            observers.append(
                NotificationCenter.default.addObserver(
                    forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main
                ) { _ in
                    MainActor.assumeIsolated { _ = before?.activate() }
                })
        }
    }
#endif
