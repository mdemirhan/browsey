import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations

/// The right-click menus of one tab: it builds a menu for a click on the file list, its background, a sidebar row, the
/// file a pane shows or its filmstrip, and carries out what is chosen. File operations (cut, paste, rename, trash and the rest) go to `fileOperation`, which
/// Takes over; everything else is done here.
@MainActor
final class ContextMenuCoordinator: ContextMenuResponder {
    unowned let tab: MainWindowController

    var notices: any ActionNoticePresenting = InWindowNoticePresenter()
    var opener: SystemOpener = .workspace
    /// Makes an app what a kind of file opens in; tests give their own, so they leave this Mac's defaults alone.
    var setDefaultApplication: @MainActor (_ appPath: String, _ contentType: String) async -> OperationResult = {
        await SystemActions.setDefaultApplication(applicationPath: $0, contentType: $1)
    }
    /// Where Copy Path puts the paths; tests give it a private pasteboard.
    var pasteboard: NSPasteboard = SystemClipboard.appPasteboard
    /// A file operation chosen in a menu (cut, copy, paste, move, rename, duplicate, new folder, trash, delete
    /// immediately, empty trash). The window carries it out for what the menu acts on.
    var fileOperation: (ContextMenuActionID, ContextMenuSubject) -> Void = { _, _ in }
    var revealSearchResult: (String) -> Void = { _ in }
    /// Get Info for a path: the tab points its Info panel at it. Without one, the panel only opens.
    var showInfo: ((String) -> Void)?
    /// What the clipboard holds, for Paste (the window fills it; the app's shared clipboard by default).
    var clipboardSourcePaths: () -> [DiskPath] = { [] }
    private(set) var current: ContextMenuSession?

    init(tab: MainWindowController) {
        self.tab = tab
        liveTab = tab
    }

    /// The tab while it is still there: what runs after it may have closed (a write of the Tags popover, which goes on
    /// though the popover and its window close) asks this, as `tab` is unowned.
    private weak var liveTab: MainWindowController?

    func install() {
        install(on: tab.activePane)
        tab.sidebarController.contextMenuProvider = { [weak self] request in self?.sidebarMenu(for: request) }
    }

    /// A pane's list: a right-click there makes it the active pane first, so the menu acts on it.
    func install(on pane: BrowserPane) {
        pane.content.contextMenuProvider = { [weak self, weak pane] entries in
            guard let self, let pane else { return nil }
            self.tab.activate(pane)
            return self.contentMenu(for: entries)
        }
    }

    // MARK: Building

    private var home: String { DiskPath.home.string }

    func contentMenu(for entries: [DirectoryEntry]?) -> NSMenu? {
        let search = tab.searchRootPath != nil
        let folder = tab.shownFolderPath
        let subject: ContextMenuSubject
        if let entries, !entries.isEmpty {
            // Inside the Trash, items get the full content menu plus "Delete Immediately".
            let surface: ContextMenuSurface =
                search ? .search : (Paths.isInsideTrash(folder, homePath: home) ? .trash : .content)
            subject = ContextMenuSubject(
                // path-border
                surface: surface, scope: .selection, paths: entries.map(\.path),
                targetPath: entries[0].path.string,
                entries: entries.map(Self.commandEntry))
        } else {
            // Empty space: a short menu for the folder on screen; under search results, which have no one folder
            // behind them, only how they are shown.
            if !search, folder.isEmpty { return nil }
            subject = ContextMenuSubject(surface: .background, scope: .background)
        }
        return menu(for: subject)
    }

    func sidebarMenu(for request: SidebarContextMenuRequest) -> NSMenu? {
        guard let path = request.item.path else { return nil }
        let surface: ContextMenuSurface = request.kind == .favorite ? .favorite : .treeFolder
        // Eject “Backup”, naming the disk as Finder does; only for a disk that can be ejected.
        let volumes = SidebarVolumes.shared.volumes
        let disk = surface == .favorite && EjectPlanning.isEjectablePath(volumes, path: path.string)  // path-border
        let subject = ContextMenuSubject(
            surface: surface, scope: .selection, paths: [path], targetPath: path.string,  // path-border
            entries: [CommandEntry(path: path, kind: .directory)],
            ejectableDiskName: disk ? (volumes.first { $0.path == path.string }?.name ?? "") : nil,  // path-border
            isLocation: request.item.kind == .location)
        return menu(for: subject)
    }

    static func commandEntry(_ entry: DirectoryEntry) -> CommandEntry {
        CommandEntry(path: entry.path, kind: AliasOriginals.shared.commandKind(entry))
    }

    /// An item of the Viewer view's filmstrip right-clicked, `entry`, selected: the list's menu for what is selected,
    /// as in a list, its items doing what they do there, Open in Viewer left out, as the Viewer shows it. The keys
    /// shown are those that would act on the same items now (`viewerKeys`).
    func filmstripMenu(for entry: DirectoryEntry, in pane: BrowserPane) -> NSMenu? {
        tab.activate(pane)
        let selected = pane.content.selectedEntries
        let entries = selected.contains { $0.path == entry.path } ? selected : [entry]
        return viewerViewSession(for: entries, target: entry.path.string, in: pane)?.menu  // path-border
    }

    /// A right-click on the Viewer view's large area: the list's menu for `entries` (the selection, as a right-click on
    /// a selected item in a list, else the item clicked), as a list's for its items, below `own`, the viewer's items
    /// for what it shows (Compare's moves, the turns, a text's or a PDF's own).
    func viewerViewMenu(for entries: [DirectoryEntry], target: String, adding own: NSMenu?, in pane: BrowserPane)
        -> NSMenu?
    {
        tab.activate(pane)
        guard let session = viewerViewSession(for: entries, target: target, in: pane) else { return own }
        return session.adding(to: own)
    }

    /// The list's menu for items of the Viewer view's folder: Open in Viewer left out, as the Viewer shows them. New
    /// Folder with Selection names its folder in the Rename dialog, as there is no row to name it in. The keys shown
    /// are those that would act on the same items now (`viewerKeys`).
    private func viewerViewSession(for entries: [DirectoryEntry], target: String, in pane: BrowserPane)
        -> ContextMenuSession?
    {
        let folder = pane.shownFolderPath
        let surface: ContextMenuSurface =
            tab.searchRootPath != nil ? .search : (Paths.isInsideTrash(folder, homePath: home) ? .trash : .content)
        let subject = ContextMenuSubject(
            surface: surface, scope: .selection, paths: entries.map(\.path), targetPath: target,
            entries: entries.map(Self.commandEntry))
        return session(for: subject, hidden: [.openInViewer], keyShown: viewerKeys(for: subject.paths))
    }

    /// The keys a menu of the Viewer view shows: those the window would run now on the same items as the menu's,
    /// `paths` (the selection, `selectedPaths`, as anywhere); ⌘C beside Copy where it copies the files; and R and ⇧R,
    /// the viewer's own.
    private func viewerKeys(for paths: [DiskPath]) -> (ShortcutCommandID) -> Bool {
        let canRun = tab.commandAvailability()
        let actsOnThem = Set(paths) == Set(tab.selectedPaths)
        // ⌘C copies the files where nothing is selected in the file shown (`copiesWhatIsSelected`): over a picture,
        // several shown, a card, a movie, text, a page or a PDF with nothing selected; over a selection it copies that.
        // Text being edited, or a field with the keyboard, copies its text.
        let fieldHasKeyboard = tab.isTextFieldEditing
        let copiesFile = !fieldHasKeyboard && tab.activePane.viewer.map { !$0.copiesWhatIsSelected } ?? false
        return { command in
            if command == .viewerRotateLeft || command == .viewerRotateRight { return true }
            guard actsOnThem else { return false }
            switch command {
            case .copy: return copiesFile
            case .cut: return !fieldHasKeyboard && canRun(.cutSelection)
            // Paste shows over one folder, pasting into it, where ⌘V pastes into the folder on screen.
            case .paste: return false
            default: return AppCommand(rawValue: command.rawValue).map(canRun) ?? false
            }
        }
    }

    /// `hidden`: what the window leaves out besides the rules; `keyShown`: which keys show, in place of the list's
    /// rules (`ContextMenuRequest.keyShown`).
    func menu(
        for subject: ContextMenuSubject, hidden: Set<ContextMenuActionID> = [],
        keyShown: ((ShortcutCommandID) -> Bool)? = nil
    ) -> NSMenu? {
        session(for: subject, hidden: hidden, keyShown: keyShown)?.menu
    }

    private func session(
        for subject: ContextMenuSubject, hidden: Set<ContextMenuActionID>,
        keyShown: ((ShortcutCommandID) -> Bool)?
    ) -> ContextMenuSession? {
        // What another app copied is taken in behind the menu, for the button and the marks; its Paste looks first.
        if tab.services.clipboard.hasUnlookedChange { tab.services.clipboard.lookRequested() }
        var world = ContextMenuWorld(
            homePath: home, currentPath: tab.shownFolderPath, isSearchMode: tab.searchRootPath != nil,
            favoritePaths: tab.sidebarController.model.favorites.map(\.path.string),  // path-border
            writeLocked: isWriteOperationLocked, showsTwoPanes: tab.showsTwoPanes)
        let destination = ContextMenuRules.pasteDestination(
            subject, world, clipboardSourcePaths: clipboardSourcePaths())
        world.hasPasteDestination = destination != nil
        world.canPaste = clipboardHasItems && destination != nil
        world.pasteAsFileKind = tab.systemClipboard.kind
        world.clipboardCutPaths = tab.services.clipboard.contents.cutPaths
        world.clipboardCopiedPaths = tab.services.clipboard.contents.copiedPaths
        // Whether the Trash has anything to empty matters only where Empty Trash could show. The menu goes by what the
        // tab last read, as reading the Trashes here would hold the menu up behind a slow disk; it is read again behind
        // the menu, for the Trash's bar and the next menu.
        if showsEmptyTrash(subject, world) {
            world.trashIsEmpty = tab.trashIsEmpty
            tab.refreshTrashState()
        }
        let preferences = tab.preferences
        let isTree = subject.surface == .treeFolder || subject.surface == .favorite
        var shortcutContext = ShortcutContext(
            focusedPane: isTree ? .tree : .content,
            selectedTreeTargetKind: isTree ? (subject.surface == .favorite ? .favorite : .filesystemFolder) : nil)
        shortcutContext.mainView = .explorer
        var request = ContextMenuRequest(
            subject: subject, world: world, shortcutContext: shortcutContext,
            shortcuts: ShortcutDisplay(
                shortcuts: ShortcutCommands.resolve(preferences.shortcutOverrides),
                // In the Viewer view Return is the file's, not Rename's: Rename shows no Return there.
                returnKeyAction: tab.viewerInView != nil ? .viewer : preferences.returnKeyAction(in: tab.openingViews)),
            textEditorName: preferences.defaultTextEditor.appName,
            pinnedApps: preferences.openWithApplications,
            // The view on screen: search results' own, the folder's, or the Viewer view over either.
            viewMode: tab.activePane.shownViewMode,
            sortBy: tab.activePane.shownSortBy)
        if tab.showsTwoPanes { request.otherPane = otherPaneItems(subject, request.shortcuts, keyShown: keyShown) }
        if subject.surface == .background {
            if !world.isSearchMode { request.folderView = folderViewItems(request.shortcuts) }
            request.groupBy = groupByItems(request.shortcuts)
            if world.isSearchMode { request.resultsSortBy = resultsSortItems(request.shortcuts) }
        }
        if subject.surface == .background, let folder = MainWindowController.templatesFolderPath {
            request.templates = NewFileTemplates.names(in: folder)
        }
        request.hidden = hidden
        request.keyShown = keyShown
        let session = ContextMenuSession(request: request, responder: self)
        current = session
        return session
    }

    private func showsEmptyTrash(_ subject: ContextMenuSubject, _ world: ContextMenuWorld) -> Bool {
        switch subject.surface {
        case .background: Paths.isInsideTrash(world.currentPath, homePath: home)
        case .favorite: subject.targetPath == FavoriteLabel.trashPath(homePath: DiskPath(home)).string  // path-border
        default: false
        }
    }

    // MARK: What the window knows

    /// A file operation is running, in this window or another: asked of the window each time, so a tab opened while
    /// one runs knows it too.
    var isWriteOperationLocked: Bool { tab.isWriteLocked }
    /// The clipboard holds items, or the system's clipboard holds files a look would take in: a right-click on a
    /// window of an app not in front opens its menu without Browsey becoming active, so it hasn't looked yet. Paste
    /// looks first.
    var clipboardHasItems: Bool {
        let clipboard = tab.services.clipboard
        return clipboard.contents.hasItems || clipboard.mayHaveFilesToTakeIn
    }

    // MARK: ContextMenuResponder

    func contextMenuDidOpen() {
        // Changes made outside the app wait while a menu is open.
        tab.holdFolderChanges(.menu, true)
    }

    func contextMenuDidClose() {
        tab.holdFolderChanges(.menu, false)
        // The right-clicked row's ring goes with the menu.
        tab.sidebarController.model.menuTarget = nil
        current = nil
    }

    func contextMenu(setViewMode mode: ExplorerViewMode) {
        tab.setMode(mode)
    }

    func contextMenu(sortBy field: SortByPreference) {
        tab.sort(by: field)
    }

    func contextMenu(newFile choice: NewFileChoice) {
        switch choice {
        case .textFile: _ = tab.performWriteCommand(.newTextFile)
        case .template(let name): tab.newFileFromTemplate(named: name)
        case .openTemplatesFolder: tab.openTemplatesFolder()
        }
    }

    /// The Other Pane submenu for what the menu is for: Open, Copy and Move for items of the list, and for the list's
    /// background Show This Folder and Go to Its Folder. What can't run now is dimmed, so the submenu keeps its shape.
    /// A folder of the tree or the favorites has one thing to do there, so its menu has Open in Other Pane itself.
    /// `keyShown`: which keys show, as for the menu's other items.
    private func otherPaneItems(
        _ subject: ContextMenuSubject, _ shortcuts: ShortcutDisplay, keyShown: ((ShortcutCommandID) -> Bool)?
    ) -> [OtherPaneMenuItem] {
        func key(_ command: AppCommand) -> MenuKeyEquivalent? {
            guard let id = ShortcutCommandID(rawValue: command.rawValue), keyShown?(id) ?? true else { return nil }
            return shortcuts.written(id).flatMap(MenuKeyEquivalent.parse)
        }
        func item(_ title: String, _ command: AppCommand, _ enabled: Bool) -> OtherPaneMenuItem {
            OtherPaneMenuItem(title: title, command: command, enabled: enabled, key: key(command))
        }
        let other = tab.otherPane
        switch subject.surface {
        case .background:
            let folder = tab.shownFolderPath
            let otherFolder = other?.shownFolderPath ?? ""
            return [
                item("Show This Folder", .showFolderInOtherPane, !folder.isEmpty),
                item("Go to Its Folder", .goToOtherPaneFolder, !otherFolder.isEmpty && otherFolder != folder),
            ]
        case .treeFolder, .favorite:
            return []
        case .content, .search, .trash:
            // One folder shows there; one item the viewer shows (a file, an app, an alias) shows there in the Viewer
            // view.
            let oneFolder =
                subject.entries.count == 1
                && (subject.entries[0].kind.opensAsFolder || subject.entries[0].kind.isViewerFile)
            // Into the folder the other pane shows: not when it shows none, search results, the Trash, or this list's
            // folder.
            let destination = other.flatMap(tab.otherPaneDestination) ?? ""
            let fromHere = tab.searchRootPath != nil || destination != tab.shownFolderPath
            let canSend = !subject.paths.isEmpty && !destination.isEmpty && fromHere && !isWriteOperationLocked
            return [
                item("Open", .openSelectionInOtherPane, oneFolder),
                item("Copy", .copyToOtherPane, canSend),
                item("Move", .moveToOtherPane, canSend),
            ]
        }
    }

    /// View ▸ Folder View's items, as the menu bar has them now.
    private func folderViewItems(_ shortcuts: ShortcutDisplay) -> [OtherPaneMenuItem] {
        let canRun = tab.commandAvailability()
        let remembered = tab.activePane.shownFolderView?.isOwnSaved == true
        func item(_ title: String, _ command: AppCommand, checked: Bool = false) -> OtherPaneMenuItem {
            OtherPaneMenuItem(
                title: title, command: command, enabled: canRun(command),
                key: ShortcutCommandID(rawValue: command.rawValue).flatMap { shortcuts.written($0) }
                    .flatMap(MenuKeyEquivalent.parse),
                checked: checked)
        }
        return [
            item("Remember View for This Folder", .rememberFolderView, checked: remembered),
            item("Update Folder View", .updateFolderView), item("Revert to Saved View", .revertFolderView),
            .separator, item("Folder View Options…", .folderViewOptions), .separator,
            item("Reset Folder View", .resetFolderView), item("Manage Folder Views…", .manageFolderViews),
        ]
    }

    /// Sort By's items under search results: their own fields, Folder among them, checked as they are ordered.
    private func resultsSortItems(_ shortcuts: ShortcutDisplay) -> [OtherPaneMenuItem] {
        let current = tab.activePane.resultsSortBy
        return SearchResultsSortByPreference.menuOrder.map { field in
            OtherPaneMenuItem(
                title: field.title, command: field.command, enabled: true,
                key: ShortcutCommandID(rawValue: field.command.rawValue).flatMap { shortcuts.written($0) }
                    .flatMap(MenuKeyEquivalent.parse),
                checked: current == field)
        }
    }

    /// View ▸ Group By's items, as the menu bar has them now: a folder's, or search results' while they show.
    private func groupByItems(_ shortcuts: ShortcutDisplay) -> [OtherPaneMenuItem] {
        let canRun = tab.commandAvailability()
        let searching = tab.searchRootPath != nil
        let grouped = tab.activePane.activeGroupBy
        func item(_ title: String, _ command: AppCommand, checked: Bool = false) -> OtherPaneMenuItem {
            OtherPaneMenuItem(
                title: title, command: command, enabled: canRun(command),
                key: ShortcutCommandID(rawValue: command.rawValue).flatMap { shortcuts.written($0) }
                    .flatMap(MenuKeyEquivalent.parse),
                checked: checked)
        }
        let fields = searching ? GroupByPreference.searchMenuOrder : GroupByPreference.menuOrder
        return [item("None", .groupByNone, checked: grouped == .none), .separator]
            + fields.map { item($0.title, $0.command, checked: grouped == $0) }
            + [
                .separator,
                item("Reverse Group Order", .reverseGroupOrder, checked: tab.activePane.activeGroupReversed),
            ]
    }

    func contextMenu(otherPane command: AppCommand, subject: ContextMenuSubject) {
        switch command {
        case .openSelectionInOtherPane:
            guard let target = subject.targetPath ?? subject.paths.first?.string else { return }  // path-border
            if subject.entries.first?.kind.isViewerFile == true {
                tab.openFileInOtherPane(target)
            } else {
                tab.openSecondPane(at: target)
            }
        case .copyToOtherPane, .moveToOtherPane:
            tab.sendToOtherPane(subject.paths.map(\.string), copying: command == .copyToOtherPane)  // path-border
        default:
            tab.perform(command)
        }
    }

    func contextMenu(open paths: [String], with choice: OpenWithAction, kind: OpenWithKind?) {
        holdingTheTab { [self] in await openWith(paths: paths, choice: choice, kind: kind) }
    }

    /// A color of the row chosen: one Undo of its own.
    func contextMenu(toggleTag color: FinderTagColor, paths: [String]) {
        let name = color.systemName
        holdingTheTab { [self] in
            await writeTags(.color(color, name: name), paths: paths, visit: TagsVisit())
        }
    }

    /// A choice of the Tags popover: written as one Undo with the popover's other choices (`visit`), the items' tags
    /// read again for it, and what couldn't be written said. Nil when the tags couldn't be read again.
    func changeTags(_ change: TagChange, paths: [String], visit: TagsVisit) async -> FinderTagsOnItems? {
        let tagsChange: TagsChange =
            switch change {
            case .toggle(let tag): .tag(tag)
            case .removeAll: .removeAll
            }
        await writeTags(tagsChange, paths: paths, visit: visit)
        return await BlockingWork.run(qos: .userInitiated) { FinderTags.onItems(paths) }
    }

    /// A tag key pressed (its tag goes on the items, or comes off when they all have it) or Remove All Tags, as one
    /// Undo of its own. What the write did, or nil when it couldn't start.
    func writeTagKey(_ change: TagsChange, paths: [String]) async -> TagsWriteRun? {
        await writeTags(change, paths: paths, visit: TagsVisit())
    }

    /// A change of tags, written through the app's file operations (refused while another one runs, and said), kept
    /// for Undo with `visit`'s other changes; the panes read the items again, and what couldn't be changed is said.
    /// What the write did, or nil when it couldn't start.
    @discardableResult
    private func writeTags(_ change: TagsChange, paths: [String], visit: TagsVisit) async -> TagsWriteRun? {
        guard let coordinator = AppWriteOperations.current?.coordinator else { return nil }
        // The tab can have closed before this change's turn came, or close while the write runs (a choice is written
        // though Tags… closes): it is looked for again after (`liveTab`).
        weak let window = liveTab?.window
        do {
            // path-border
            let written = paths.map(DiskPath.init)
            let run = try await coordinator.changeTags(change, paths: written, visit: visit)
            liveTab?.content.tagsChanged(written)
            showTagFailures(run.failures, in: window)
            return run
        } catch {
            let message = errorMessage(error)
            notices.show(
                title: Self.tagsFailureTitle,
                message: message.contains(WriteServiceMessages.writeOperationBusy) ? WriteDialogs.busyMessage : message,
                in: window)
            return nil
        }
    }

    static let tagsFailureTitle = "Couldn\u{2019}t Change Tags"

    /// A change of the permissions popover: written through the app's file operations, as one Undo with the popover's
    /// other changes; the panes and the Info panel read the items again, and what couldn't be changed is said. The
    /// items read again for the popover; nil when nothing could be written.
    func changePermissions(_ change: PermissionsChange, paths: [String], visit: PermissionsVisit) async
        -> PermissionsRead?
    {
        guard let coordinator = AppWriteOperations.current?.coordinator else { return nil }
        // The tab can have closed before this change's turn came, or close while the write runs: it is looked for
        // again after (`liveTab`).
        weak let window = liveTab?.window
        let run: PermissionsWriteRun
        do {
            // path-border
            run = try await coordinator.changePermissions(change, paths: paths.map(DiskPath.init), visit: visit)
        } catch {
            let message = errorMessage(error)
            notices.show(
                title: Self.permissionsFailureTitle,
                message: message.contains(WriteServiceMessages.writeOperationBusy) ? WriteDialogs.busyMessage : message,
                in: window)
            return await BlockingWork.run(qos: .userInitiated) { PermissionsReader.read(paths) }
        }
        if !run.items.isEmpty { liveTab?.permissionsChanged(run.items.map(\.path.string)) }  // path-border
        if let first = run.failures.first {
            notices.show(
                title: Self.permissionsFailureTitle,
                message: "\(ClipboardSummary.leafName(first.path.string)): \(first.message)"  // path-border
                    + (run.failures.count > 1
                        ? " \(FormatLocale.count(run.failures.count - 1)) more couldn’t be changed." : ""),
                in: window)
        }
        return await BlockingWork.run(qos: .userInitiated) { PermissionsReader.read(paths) }
    }

    static let permissionsFailureTitle = "Couldn’t Change the Permissions"

    /// Asks before a change takes away your own Open of a folder of yours: `what` is the folder (“Projects”), or how
    /// many.
    /// `window`: the one the popover hangs from (the Info panel's own, when it is in a window of its own).
    func confirmLockOut(_ what: String, in window: NSWindow? = nil) async -> Bool {
        await notices.confirm(
            WriteQuestion(
                title: "Turn Off Open for You?",
                message: "You won\u{2019}t be able to open \(what) until it is turned back on.",
                confirmLabel: "Turn Off", destructive: false, cancelIsDefault: true),
            in: window ?? tab.window)
    }

    private func showTagFailures(_ failures: [FinderTagFailure], in window: NSWindow?) {
        guard let first = failures.first else { return }
        notices.show(
            title: Self.tagsFailureTitle,
            message: "\(ClipboardSummary.leafName(first.path)): \(first.message)"
                + (failures.count > 1
                    ? " \(FormatLocale.count(failures.count - 1)) more couldn’t be changed." : ""),
            in: window)
    }

    func contextMenu(perform action: ContextMenuActionID, subject: ContextMenuSubject) {
        // A running operation blocks the others (the menu left them out, unless it began after the menu opened; a key
        // can still ask), and says so. This comes before the actions, some of which ask a
        // question first. A lock this tab hears of late is no refusal: the action goes ahead.
        if ContextMenuRules.writeLockedActions.contains(action), isWriteOperationLocked {
            guard let actions = tab.writeActions, !actions.refuseWhileBusy(busyAction(action, actions)) else { return }
        }
        if subject.surface == .background, ContextMenuRules.backgroundFolderActions.contains(action) {
            backgroundFolderAction(action)
            return
        }
        switch action {
        // From the Viewer view, as its key does: the view before the Viewer, the file selected in its folder.
        case .revealInFolder where tab.viewerInView != nil:
            // path-border
            if let file = subject.targetPath ?? subject.paths.first?.string { tab.revealFileShown(file) }
        case .revealInFolder:
            if let first = subject.paths.first { revealSearchResult(first.string) }  // path-border
        case .showOriginal:
            // From the Viewer view, as File ▸ Show Original and the card's button: the view before, then the original.
            guard let first = subject.paths.first else { break }
            if tab.viewerInView != nil {
                tab.runCardAction(.link, on: first.string)
            } else {
                tab.showOriginal(of: first.string)
            }  // path-border
        case .copyPath:
            copyPath(subject.paths.map(\.string))  // path-border
        case .copyContents:
            if let first = subject.paths.first {
                holdingTheTab { [tab] in await tab.contentsCopier.copy(first.string) }
            }  // path-border
        case .convertImages:
            tab.openConvertImagesSheet(subject.paths.map(\.string))  // path-border
        case .share:
            tab.share(subject.paths.map(\.string))  // path-border
        case .tags:
            tab.editTags(subject.paths.map(\.string))  // path-border
        case .open:
            holdingTheTab { [self] in await openPaths(subject) }
        case .quickLook:
            if let first = subject.paths.first { tab.quickLook(path: first.string) }  // path-border
        case .openInViewer:
            if let first = subject.paths.first { tab.openInViewer(first) }
        case .edit:
            holdingTheTab { [self] in await edit(subject) }
        case .showInfo:
            if let first = subject.paths.first { showInfoPanel(for: first.string) }  // path-border
        case .calculateSize:
            calculateSize(subject)
        case .toggleFavorite:
            if let first = subject.paths.first { toggleFavorite(first.string, subject: subject) }  // path-border
        case .changeIcon:
            // path-border
            if let first = subject.paths.first { tab.sidebarController.changeIcon(ofFavorite: first) }
        case .revealInTree:
            // path-border
            if let first = subject.paths.first { tab.sidebarController.revealFavoriteInTree(first) }
        case .rootTreeHere:
            if let target = subject.targetPath ?? subject.paths.first?.string {
                tab.sidebarController.rootTree(at: DiskPath(target))  // path-border
            }  // path-border
        case .openInNewTab, .openInNewWindow:
            if let target = subject.targetPath ?? subject.paths.first?.string {  // path-border
                openFolder(target, subject: subject, inWindow: action == .openInNewWindow)
            }
        case .openInOtherPane:
            contextMenu(otherPane: .openSelectionInOtherPane, subject: subject)
        case .showPackageContents:
            if let first = subject.paths.first { tab.go(to: first.string) }  // path-border
        case .terminal:
            // path-border
            if let first = subject.paths.first { holdingTheTab { [self] in await openTerminal(first.string) } }
        case .showInFinder:
            // path-border
            if !subject.paths.isEmpty { holdingTheTab { [self] in await showInFinder(subject.paths.map(\.string)) } }
        case .eject:
            // path-border
            if let target = subject.targetPath ?? subject.paths.first?.string {
                tab.sidebarController.eject(DiskPath(target))
            }  // path-border
        case .cut, .copy, .paste, .pasteAsFile, .pasteAsFileIntoFolder, .move, .rename, .duplicate, .makeAlias,
            .makeSymbolicLink, .newFolder,
            .newFolderWithSelection, .trash, .deleteImmediately, .emptyTrash, .compress, .extract, .extractTo,
            .saveAsTemplate:
            fileOperation(action, subject)
        case .addToCopied, .addToCut, .switchClipboardMode, .removeFromClipboard:
            tab.clipboardUI.contextMenuClipboardAction(action, subject)
        case .openWith, .viewAs, .sortBy, .otherPane, .newFile, .folderView, .groupBy:
            break
        }
    }

    /// The operation a blocked item would have started, which the notice is titled for.
    private func busyAction(_ action: ContextMenuActionID, _ actions: WindowWriteActions) -> WriteStartAction {
        switch action {
        case .paste:
            if actions.session.clipboard?.contents.mode == .cut { return .operation(.moveTo) }
            return .operation(.paste)
        case .move: return .operation(.moveTo)
        case .rename: return .operation(.rename)
        case .duplicate: return .operation(.duplicate)
        case .makeAlias: return .operation(.makeAlias)
        case .makeSymbolicLink: return .operation(.makeSymbolicLink)
        case .convertImages: return .operation(.convertImages)
        case .newFolder: return .operation(.newFolder)
        case .newFolderWithSelection: return .operation(.newFolderWithSelection)
        case .saveAsTemplate: return .operation(.copyTo)
        case .pasteAsFile, .pasteAsFileIntoFolder: return .operation(.pasteAsFile)
        case .compress: return .operation(.compress)
        case .extract, .extractTo: return .operation(.extract)
        case .trash: return .operation(.trash)
        case .deleteImmediately: return .operation(.deleteImmediately)
        case .tags: return .operation(.changeTags)
        default: return .emptyTrash
        }
    }

    // MARK: The folder on screen

    /// The background's actions act on the folder on screen, which the menu does not carry as a path.
    private func backgroundFolderAction(_ action: ContextMenuActionID) {
        let folder = tab.shownFolderPath
        guard !folder.isEmpty else { return }
        switch action {
        case .showInfo: showInfoPanel(for: folder)
        case .calculateSize:
            // With nothing selected the status bar shows the folder on screen's size.
            tab.folderSizes.recalculate(folder)
        case .copyPath: copyPath([folder])
        case .terminal: holdingTheTab { [self] in await openTerminal(folder) }
        default: holdingTheTab { [self] in await showInFinder([folder]) }
        }
    }

    // MARK: Actions

    /// Asks the system something for the tab. The window can close before the answer comes, and what follows the answer
    /// reads `tab`: the tab stays until then.
    private func holdingTheTab(_ work: @escaping @MainActor () async -> Void) {
        Task { @MainActor [tab] in
            await work()
            withExtendedLifetime(tab) {}
        }
    }

    private func showInfoPanel(for path: String) {
        if let showInfo {
            showInfo(path)
        } else {
            tab.updatePanels { $0.propertiesOpen = true }
        }
    }

    private func calculateSize(_ subject: ContextMenuSubject) {
        // The status bar shows the size as it comes in: the selection's, which a right-clicked item is part of.
        if subject.entries.count > 1 {
            tab.folderSizes.calculate(
                // path-border
                subject.entries.filter { $0.kind.isFolderSizeEligible }.map(\.path.string), recalculate: true)
            return
        }
        guard let target = subject.targetPath ?? subject.paths.first?.string else { return }  // path-border
        tab.folderSizes.recalculate(target)
        // A folder in the sidebar is not selected in the list, so the status bar shows it only when it is the folder on
        // screen, and the Size column only when it is a row there in the List. Anywhere else only the Info panel can
        // show its size.
        let isSidebarFolder = subject.surface == .treeFolder || subject.surface == .favorite
        let preferences = tab.preferences
        let shownInSizeColumn =
            tab.searchRootPath == nil && tab.activePane.shownMode == .details
            && tab.activePane.shownPreferences(preferences).detailColumns.size
            && tab.content.entries.contains { $0.path.string == target }  // path-border
        if isSidebarFolder, target != tab.shownFolderPath, !shownInSizeColumn {
            showInfoPanel(for: target)
        }
    }

    private func toggleFavorite(_ path: String, subject: ContextMenuSubject) {
        let wasFavorite = tab.sidebarController.isFavorite(DiskPath(path))  // path-border
        tab.sidebarController.toggleFavorite(DiskPath(path))  // path-border
        // Taking a favorite out from its own menu shows the folder in the tree.
        // path-border
        if wasFavorite, subject.surface == .favorite { tab.sidebarController.revealFavoriteInTree(DiskPath(path)) }
    }

    private func openFolder(_ path: String, subject: ContextMenuSubject, inWindow: Bool) {
        // A symbolic link or an alias of a folder opens the folder it leads to, as it does when it is opened in place.
        let kind = subject.entries.first { $0.path == DiskPath(path) }?.kind  // path-border
        let open: (String) -> Void = { [tab] folder in
            if inWindow {
                tab.group?.openNewWindow(from: tab, path: folder)
            } else {
                tab.group?.openTab(path: folder, from: tab)
            }
        }
        guard kind?.isLink == true else { return open(path) }
        // Where it leads, as the disk spells it, asked off the main thread: it may lead into a slow disk.
        holdingTheTab { [tab] in
            guard let original = await MainWindowController.original(of: path) else {
                return tab.showOriginalMissing(path)
            }
            if original.isFolder { open(original.path) }
        }
    }

    // MARK: Open, Edit, Open With

    private var openItemLimit: Int { tab.preferences.openItemLimit }

    /// `openPaths`: one item on screen goes through what it is; of several, the archives are extracted together and the
    /// rest, folders included, handed to the system item by item.
    private func openPaths(_ subject: ContextMenuSubject) async {
        let paths = subject.paths
        guard !paths.isEmpty else { return }
        if paths.count > openItemLimit {
            notices.show(
                title: "Too Many Items to Open",
                message: ActionNoticeText.openItemLimit("Open", selected: paths.count, limit: openItemLimit),
                in: tab.window)
            return
        }
        if paths.count == 1, let entry = tab.content.entries.first(where: { $0.path == paths[0] }) {
            await openEntry(entry)
            return
        }
        // A folder or a package named as an archive is isn't one: the system opens it with the rest.
        let folders = Set(subject.entries.filter(OpenItems.isFolderNamedAsArchive).map(\.path))
        let archives = paths.filter { ArchiveNames.isArchive($0.name) && !folders.contains($0) }
        for path in paths where !archives.contains(path) {
            // path-border
            if folders.contains(path) { await handToSystem(path.string) } else { await openExternally(path.string) }
        }
        tab.extractToOpen(archives.map(\.string))  // path-border
    }

    /// Opens one item: a folder, or a symbolic link or an alias of one, opens in the tab; anything else is handed to
    /// the system, a link or an alias as the item it leads to.
    private func openEntry(_ entry: DirectoryEntry) async {
        switch OpenItems.step(for: Self.commandEntry(entry)) {
        case .navigate, .resolveThenNavigate, .resolveThenFollow:
            // A folder is never edited, so the tab's own opening goes where this one does.
            tab.open([entry])
        case .resolveThenOpen(let path):
            guard let original = await MainWindowController.original(of: path.string) else {  // path-border
                return tab.showOriginalMissing(path.string)  // path-border
            }
            await openExternally(original.path)
        case .openExternally(let path):
            await openExternally(path.string)  // path-border
        case .handToSystem(let path):
            await handToSystem(path.string)  // path-border
        case .extract(let paths):
            tab.extractToOpen(paths.map(\.string))  // path-border
        }
    }

    /// The system opens it, whatever its name. A failure is only logged.
    private func handToSystem(_ path: String) async {
        tab.onFolderUsed?()
        ActionNoticeText.logOpenFailure(await SystemActions.openPath(path, opener: opener))
    }

    /// A failure is only logged.
    private func openExternally(_ path: String) async {
        if tab.noteUseAndOpenDiskImage(path) { return }
        if ArchiveNames.isArchive(NodePath.basename(path)) {
            tab.extractToOpen([path])
            return
        }
        ActionNoticeText.logOpenFailure(await SystemActions.openPath(path, opener: opener))
    }

    private func edit(_ subject: ContextMenuSubject) async {
        guard !subject.paths.isEmpty, subject.entries.count == subject.paths.count,
            subject.entries.allSatisfy({ $0.kind.isEditableFile })
        else { return }
        if subject.paths.count > openItemLimit {
            notices.show(
                title: "Too Many Items to Edit",
                message: ActionNoticeText.openItemLimit("Edit", selected: subject.paths.count, limit: openItemLimit),
                in: tab.window)
            return
        }
        let editor = tab.preferences.defaultTextEditor
        await openPaths(subject.paths.map(\.string), with: editor.appPath.string, name: editor.appName)  // path-border
    }

    /// An app of the Open With list was chosen: Other… asks which app; Always Open With asks first, as Finder does.
    private func openWith(paths: [String], choice: OpenWithAction, kind: OpenWithKind?) async {
        guard !paths.isEmpty else { return }
        let selection: (path: String, name: String)
        let always: Bool
        switch choice {
        case .application(_, _, let appPath, let appName, let isAlways):
            selection = (appPath, appName)
            always = isAlways
        case .other(_, _, _, let isAlways):
            let picked = await SystemPickers.pickApplication(window: tab.window)
            guard !picked.canceled, let path = picked.appPath, let name = picked.appName else { return }
            selection = (path, name)
            always = isAlways
        }
        if always, let kind, !kind.isFolder {
            guard await notices.confirmAlwaysOpenWith(appName: selection.name, kindName: kind.name, in: tab.window)
            else { return }
            let result = await setDefaultApplication(selection.path, kind.contentType)
            guard result.ok else {
                notices.show(
                    title: "Couldn’t Change the Default App",
                    message:
                        "\(kind.name.map { "\($0) files" } ?? "These files") still open in the same app as before. \(result.error ?? "macOS refused the change.")",
                    in: tab.window)
                return
            }
            OpenWithCatalog.shared.forget()
        }
        await openPaths(paths, with: selection.path, name: selection.name)
    }

    private func openPaths(_ paths: [String], with appPath: String, name: String) async {
        tab.onFolderUsed?()
        let result = await SystemActions.openPaths(paths, withApplication: appPath, opener: opener)
        guard !result.ok else { return }
        notices.show(
            title: ActionNoticeText.openFailureTitle(name),
            message: ActionNoticeText.openFailureMessage(
                paths: paths, appName: name, detail: result.error ?? "\(name) didn’t answer."),
            in: tab.window)
    }

    func openInTerminal(_ path: String) {
        holdingTheTab { [self] in await openTerminal(path) }
    }

    func revealInFinder(_ paths: [String]) {
        holdingTheTab { [self] in await showInFinder(paths) }
    }

    private func openTerminal(_ path: String) async {
        tab.onFolderUsed?()
        let result = await SystemActions.openInTerminal(
            path: path, terminalApp: tab.preferences.terminalApp, opener: opener)
        guard !result.ok else { return }
        notices.show(
            title: ActionNoticeText.terminalFailureTitle, message: ActionNoticeText.terminalFailureMessage,
            in: tab.window)
    }

    private func showInFinder(_ paths: [String]) async {
        let result = await SystemActions.openPaths(
            paths, withApplication: ApplicationPaths.finderAppPath, opener: opener)
        guard !result.ok else { return }
        notices.show(
            title: ActionNoticeText.finderFailureTitle,
            message: ActionNoticeText.finderFailureMessage(paths: paths, detail: result.error),
            in: tab.window)
    }

    // MARK: Copy Path

    /// The paths, one to a line and shell-quoted where they have whitespace, on the pasteboard.
    func copyPath(_ paths: [String]) {
        guard !paths.isEmpty else { return }
        let text = paths.map(formatPathForShell).joined(separator: "\n")
        pasteboard.clearContents()
        guard pasteboard.setString(text, forType: .string) else {
            notices.show(
                title: paths.count == 1 ? "Couldn’t Copy the Path" : "Couldn’t Copy the Paths",
                message: "Browsey couldn’t put \(paths.count == 1 ? "it" : "them") on the clipboard.", in: tab.window)
            return
        }
        tab.notifications?.toasts.push(
            .success, title: paths.count == 1 ? "Copied path" : "Copied paths",
            message: ClipboardSummary.summary(paths))
    }
}

/// The first name, and how many more.
enum ClipboardSummary {
    static func summary(_ paths: [String]) -> String {
        guard let first = paths.first else { return "item" }
        let name = leafName(first)
        return paths.count <= 1 ? name : "\(name) and \(FormatLocale.count(paths.count - 1)) more"
    }

    static func leafName(_ path: String) -> String {
        ProgressCardText.leafName(path)
    }
}
