// One tab's side of the app's clipboard
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations

/// One tab's clipboard: the marks on its rows and their flash, the list under the toolbar's button, what Copy takes
/// from its panes and where Paste puts it, Clear, Reveal and the right-click menu's clipboard commands; the gathering
/// commands are in ClipboardShelfActions.swift.
@MainActor
final class TabClipboard {
    private(set) weak var tab: MainWindowController?
    private var flash = ClipboardFlashTracker()
    private(set) var menu: ClipboardMenuView?
    private var list: ToolbarListPopover?
    /// The list was opened by a click on the button: a key typed then shows the button's keyboard ring.
    private var openedByClick = false

    init(tab: MainWindowController) {
        self.tab = tab
    }

    // MARK: Marks

    /// The marks the rows show now, without a flash.
    var marks: ClipboardMarks? {
        guard let tab else { return nil }
        return ClipboardMarks(tab.services.clipboard.contents, enabled: tab.preferences.markClipboardItems)
    }

    /// The clipboard or the setting changed: the rows mark it again, and flash: every mark for a new Copy, Cut or Put
    /// Back, the marks an Add put on or switched for an Add.
    func marksChanged() {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        let contents = clipboard.contents
        // Files another app copied are marked without a flash: the flash says "you just did this", and the person
        // did nothing here.
        let changed = flash.changed(to: contents)
        let flashing: ClipboardFlashTracker.Flash = clipboard.isTakingIn ? .none : changed
        let marks = marks?.flashing(flashing.paths)
        let flashes = flashing != .none && marks != nil
        for pane in tab.panes { pane.content.clipboardMarksChanged(marks, flash: flashes) }
        tab.sidebarController.clipboardMarksChanged(marks, flash: flashes)
        // An emptied clipboard closes its list (and a later Copy doesn't open it again).
        if let menu {
            if let summary = ClipboardRules.describe(contents) {
                menu.showsPutBackDot = clipboard.offersPutBack
                menu.update(summary, putBackCount: putBackCount, offersCopyAgain: clipboard.isOnlyHere)
                list?.setSize(menu.fittingSize(viewportWidth: Double(tab.window?.contentView?.bounds.width ?? 0)))
            } else {
                close()
            }
        }
    }

    // MARK: The list

    var isOpen: Bool { menu != nil }

    func toggle(from button: NSView) {
        if isOpen {
            close()
        } else {
            // What another app copied since is taken in first, so the list shows what ⌘V pastes.
            afterLookingAtSystemClipboard { [weak self, weak button] in
                guard let self, let button, !isOpen else { return }
                open(from: button)
                openedByClick = isOpen
            }
        }
    }

    /// Show Clipboard: only while the clipboard holds something. With the button taken off the toolbar, the list
    /// opens under the top right of the window.
    func show() {
        guard tab != nil, !isOpen else { return }
        afterLookingAtSystemClipboard { [weak self] in
            guard let self, let tab = self.tab, !isOpen else { return }
            open(from: tab.explorerToolbar.button(.clipboard) ?? NSView())
        }
    }

    private func open(from button: NSView) {
        guard let tab, let window = tab.window, let host = window.contentView,
            let summary = ClipboardRules.describe(tab.services.clipboard.contents)
        else { return }
        tab.undoHistoryUI.close()
        AppMenuPresenter.shared.close()
        let hint = pasteKeyLabel.map { "Paste with \($0)" } ?? "Ready to paste"
        let view = ClipboardMenuView(
            summary: summary, pasteHint: hint, putBackCount: putBackCount,
            offersCopyAgain: tab.services.clipboard.isOnlyHere)
        view.iconStore = tab.services.iconStore
        view.showsPutBackDot = tab.services.clipboard.offersPutBack
        view.onReveal = { [weak self] path in
            self?.close()
            self?.revealClipboardItem(path)
        }
        view.onRemove = { [weak self] path in self?.remove(path) }
        view.onClear = { [weak self] in self?.clearClipboard() }
        view.onPutBack = { [weak self] in self?.putBackClipboard() }
        view.onCopyAgain = { [weak self] in self?.copyClipboardAgainForOtherApps() }
        view.onSetMode = { [weak self] path, mode in self?.setClipboardMode([path], to: mode) }
        view.onKeepName = { [weak self] path in self?.keepClipboardName(of: path) }
        menu = view
        let list = ToolbarListPopover(
            content: view, size: view.fittingSize(viewportWidth: Double(host.bounds.width)),
            key: { [weak self] event in self?.key(event) ?? false }, dismiss: { [weak self] in self?.close() })
        self.list = list
        list.show(from: button, in: window)
    }

    func close() {
        guard menu != nil else { return }
        menu = nil
        (list?.anchor as? ToolbarClipboardButton)?.showsKeyboardRing = false
        list?.close()
        list = nil
        openedByClick = false
    }

    /// A key the popover has: the list takes it, or lets it go on as a key of the window.
    func popoverKey(_ event: NSEvent) -> NSEvent? {
        guard let list else { return event }
        return list.popoverKey(event)
    }

    /// The window's events while the list is open: its keys go to it first, and a press outside it (and its button)
    /// closes it.
    func intercept(_ event: NSEvent) -> Bool {
        list?.intercept(event) ?? false
    }

    /// What a key does to the open list; true when the list took it.
    private func key(_ event: NSEvent) -> Bool {
        guard let menu else { return false }
        if openedByClick, event.modifierFlags.isDisjoint(with: [.command, .option, .control]) {
            (list?.anchor as? ToolbarClipboardButton)?.showsKeyboardRing = true
        }
        switch menu.key(event) {
        case .handled: return true
        case .close:
            close()
            return true
        case .closeAndPass:
            close()
            return false
        case .reveal(let path):
            close()
            revealClipboardItem(path)
            return true
        case .remove(let path):
            remove(path)
            return true
        case .clear:
            clearClipboard()
            return true
        case .putBack:
            putBackClipboard()
            return true
        case .copyAgain:
            copyClipboardAgainForOtherApps()
            return true
        }
    }

    /// How many items Put Back would bring back, or nil.
    private var putBackCount: Int? {
        tab?.services.clipboard.previous.map(\.picks.count)
    }

    /// The × of an item: only it goes; the list stays open.
    private func remove(_ path: String) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        // The same clipboard with an item fewer: what Put Back would bring back stays.
        clipboard.set(
            ClipboardRules.removeItem(clipboard.contents, path), follows: clipboard.contents.capturedAt,
            from: tab.windowID)
        tab.clipboardChanged()
    }
}

extension TabClipboard {
    /// Runs `then` once the clipboard holds what was copied last, in any app: at once when nothing was copied since the
    /// last look, as almost always (Browsey looks each time it becomes the active app); otherwise once files another
    /// app copied are taken in. Paste, Move Items Here, the Adds and the clipboard's list go through it; Clear looks
    /// too, quietly (`clearClipboard`).
    func afterLookingAtSystemClipboard(_ then: @escaping @MainActor () -> Void) {
        guard let clipboard = tab?.services.clipboard else { return }
        guard clipboard.hasUnlookedChange else {
            then()
            return
        }
        Task { @MainActor [weak self] in
            let taken = await clipboard.lookAtSystem()
            guard let self, tab != nil else { return }
            if let taken { clipboardTookIn(taken) }
            then()
        }
    }

    /// Files another app copied took the place of the list. Nothing is said, as the button and the marks show them,
    /// unless they replaced a list built with Add: the toast says so, with Put Back, while that list can still be put
    /// back (a Clear or a Copy while the look went on let it go).
    func clipboardTookIn(_ taken: SharedClipboard.TakenIn) {
        guard let tab else { return }
        let clipboard = tab.services.clipboard
        guard let kept = taken.kept, clipboard.offersPutBack, clipboard.previous == kept else { return }
        NotificationOverlay.push(
            .success, title: ClipboardTexts.takenInMessage(count: taken.count, replaced: kept.picks.count),
            in: tab.window, action: (ClipboardTexts.putBackButton, { [weak self] in self?.putBackClipboard() }))
    }

    func copyClipboardAgainForOtherApps() {
        tab?.services.clipboard.copyAgainForOtherApps()
    }

    /// Paste's key as the menus show it ("⌘V"), or nil when it has none.
    var pasteKeyLabel: String? { shortcutLabel(.paste) }

    /// Paste as File's key as the menus show it, for the toast of ⌘V with an image or text on the clipboard; nil
    /// when it has none.
    var pasteAsFileKeyLabel: String? { shortcutLabel(.pasteAsFile) }

    private func shortcutLabel(_ id: ShortcutCommandID) -> String? {
        guard let preferences = tab?.preferences else { return nil }
        return ShortcutDisplay(
            shortcuts: ShortcutCommands.resolve(preferences.shortcutOverrides),
            returnKeyAction: preferences.returnKeyAction
        ).label(id)
    }

    /// `clearClipboard`: the clipboard is emptied, in every window: what was copied last, files another app copied
    /// taken in first, so what Clear empties is what ⌘V would paste. The look is quiet: no toast offers to put back a
    /// list Clear is about to let go of. Something put on the clipboard while it looked (a Copy, an Add) is what was
    /// done last, and isn't cleared.
    func clearClipboard() {
        guard let clipboard = tab?.services.clipboard else { return }
        guard clipboard.hasUnlookedChange else {
            clearNow()
            return
        }
        let asked = clipboard.deliberateChanges
        Task { @MainActor [weak self] in
            _ = await clipboard.lookAtSystem()
            guard clipboard.deliberateChanges == asked else { return }
            self?.clearNow()
        }
    }

    private func clearNow() {
        guard let tab else { return }
        tab.services.clipboard.set(.empty, from: tab.windowID)
        tab.clipboardChanged()
    }

    /// `revealClipboardItem`: the item's folder opens (in place when it is on screen already) with the item selected,
    /// and the list has the keyboard.
    func revealClipboardItem(_ path: String) {
        guard let tab else { return }
        let parent = ClipboardRules.parentPath(path)
        let selectIt = { [weak tab] in
            guard let tab else { return }
            tab.content.select(paths: [path])
            tab.content.focusList()
        }
        if samePath(parent, tab.shownFolderPath) {
            selectIt()
            return
        }
        final class Once {
            var token: ExplorerWindowObservation?
        }
        let once = Once()
        once.token = tab.observe { [weak tab, once] change in
            guard change == .folder, let tab, let token = once.token, token.isValid else { return }
            token.invalidate()
            once.token = nil
            if samePath(tab.folderPath, parent) { selectIt() }
        }
        tab.go(to: parent)
    }

    /// What Copy records of each item: from the list, its kind, link and executable flags; from the tree,
    /// a folder.
    var clipboardSourceEntries: [DiskPath: ClipboardSourceEntry] {
        guard let tab else { return [:] }
        if tab.focusedPane == .tree {
            guard let path = tab.sidebarController.selectedTreeTargetPath else { return [:] }
            return [DiskPath(path): ClipboardSourceEntry(kind: .directory, isSymlink: false)]
        }
        var entries: [DiskPath: ClipboardSourceEntry] = [:]
        let selected = Set(tab.selectedPaths.map(PathBox.init))
        for entry in tab.content.entries where selected.contains(PathBox(entry.path)) {
            entries[DiskPath(entry.path)] = ClipboardSourceEntry(
                kind: entry.kind.rules, isSymlink: entry.isSymlink, isExecutable: entry.isExecutable)
        }
        return entries
    }

    /// Where a paste from the keyboard or the menu bar goes: the folder on screen, never search results
    /// or the Trash.
    var pasteDestinationPath: String? {
        guard let tab else { return nil }
        return PasteDestination.resolve(
            menu: nil, clipboardSourcePaths: tab.services.clipboard.contents.sourcePaths,
            currentPath: tab.shownFolderPath, isSearchMode: tab.searchRootPath != nil, homePath: DiskPath.home.string)
    }
}

extension TabClipboard {
    /// A file operation chosen in a right-click menu: Copy and Cut take the menu's items
    /// (the folder of a tree row or favorite), Paste goes where the menu says (into its folder, or the folder on
    /// screen from the background); the others are the matching commands.
    func contextMenuFileOperation(_ action: ContextMenuActionID, _ subject: ContextMenuSubject) {
        guard let actions = tab?.writeActions else { return }
        switch action {
        case .copy, .cut:
            guard !subject.paths.isEmpty else { return }
            actions.putOnClipboard(
                action == .cut ? .cut : .copy, paths: subject.paths, entries: contextMenuClipboardEntries(subject))
        case .paste:
            // What was copied last, in any app: files copied in Finder are taken in first.
            afterLookingAtSystemClipboard { [weak self] in
                guard let tab = self?.tab else { return }
                let home = DiskPath.home.string
                let world = ContextMenuWorld(
                    homePath: home, currentPath: tab.shownFolderPath, isSearchMode: tab.searchRootPath != nil,
                    writeLocked: tab.isWriteLocked)
                guard
                    let destination = ContextMenuRules.pasteDestination(
                        subject, world, clipboardSourcePaths: tab.services.clipboard.contents.sourcePaths)
                else { return }
                Task { await actions.pasteFromClipboard(into: destination) }
            }
        default: break
        }
    }

    /// What the right-click menu does with the clipboard: the Adds take the menu's items (the folder of a tree row),
    /// the other intent and Remove act on those of them on the clipboard.
    func contextMenuClipboardAction(_ action: ContextMenuActionID, _ subject: ContextMenuSubject) {
        guard let tab, !subject.paths.isEmpty else { return }
        switch action {
        case .addToCopied, .addToCut:
            let mode: ClipboardMode = action == .addToCut ? .cut : .copy
            let paths = subject.paths
            let entries = contextMenuClipboardEntries(subject)
            afterLookingAtSystemClipboard { [weak self] in
                self?.addToClipboard(mode, paths: paths, entries: entries)
            }
        case .switchClipboardMode:
            let contents = tab.services.clipboard.contents
            guard let mode = subject.paths.compactMap({ contents.pick(at: $0)?.mode }).first else { return }
            // A picture's folded sidecars switch with it, unless another of their pictures keeps the intent they had.
            let (carried, kept) = clipboardSidecars(
                with: subject.paths, keptBy: contents.picks.filter { $0.mode == mode }.map(\.path))
            setClipboardMode(
                subject.paths + carried.filter { !kept.contains(DiskPath($0)) }, to: mode == .cut ? .copy : .cut)
        case .removeFromClipboard:
            removeFromClipboard(subject.paths)
        default:
            break
        }
    }

    /// What Copy records of a right-click menu's items, by their paths.
    private func contextMenuClipboardEntries(_ subject: ContextMenuSubject) -> [DiskPath: ClipboardSourceEntry] {
        let tree = subject.surface == .treeFolder || subject.surface == .favorite
        var entries: [DiskPath: ClipboardSourceEntry] = [:]
        for entry in subject.entries {
            entries[DiskPath(entry.path)] = ClipboardSourceEntry(
                kind: tree ? .directory : entry.kind, isSymlink: false)
        }
        if !tree, let tab {
            let listed = Set(subject.paths.map(PathBox.init))
            for entry in tab.content.entries where listed.contains(PathBox(entry.path)) {
                entries[DiskPath(entry.path)] = ClipboardSourceEntry(
                    kind: entry.kind.rules, isSymlink: entry.isSymlink, isExecutable: entry.isExecutable)
            }
        }
        return entries
    }
}

extension WindowWriteActions {
    /// A copy-like start that found clashes goes to the review.
    func reviewIfAsked(_ outcome: CopyLikeOutcome, action: WriteOperationAction, clearsCutClipboard: String? = nil) {
        guard case .review(let report) = outcome else { return }
        PasteReview.presenter.review(report, action: action, clearsCutClipboard: clearsCutClipboard, actions: self)
    }
}
