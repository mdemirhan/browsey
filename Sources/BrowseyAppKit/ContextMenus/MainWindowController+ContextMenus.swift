import AppKit
import BrowseyFoundation
@preconcurrency import Quartz

extension MainWindowController {
    var notifications: NotificationOverlay? { NotificationOverlay.overlay(for: window) }

    /// Puts the right-click menus, the notifications and the progress card, and Space for Quick Look on the tab.
    func installMenusAndNotifications() {
        contextMenus.install()
        contextMenus.clipboardSourcePaths = { [weak self] in
            self?.services.clipboard.contents.sourcePaths ?? []
        }
        _ = NotificationOverlay.install(
            in: workspace,
            bars: { [weak self] in
                guard let shell = self?.content.contentShell else { return [] }
                return [shell.pathBarRow]
            })
        notifications?.progress.currentPath = { [weak self] in self?.folderPath }
        guard let window else { return }
        WindowEventRouting.add(window) { [weak self] event in self?.handleSpaceKey(event) ?? false }
        // After the open menu, the popovers and the toolbar's customizing have had the press, as it acts on it itself.
        WindowEventRouting.add(window, last: true) { [weak self] event in self?.handleViewerRightClick(event) ?? false }
    }

    /// A right-click, or a Control-click, on HTML's or SVG's Preview, Quick Look's preview or the player in a pane's
    /// viewer: they make menus of their own, which come before a view of the app's is asked, so the file's menu shows
    /// in their place here. A web page is asked first whether it has text selected; its menu opens once it has
    /// answered, if nothing changed meanwhile and no later right-click came.
    func handleViewerRightClick(_ event: NSEvent) -> Bool {
        let isRightClick =
            event.type == .rightMouseDown || (event.type == .leftMouseDown && event.modifierFlags.contains(.control))
        guard isRightClick, !blocksViewerMenu, panes.contains(where: { $0.viewer != nil }),
            let content = window?.contentView,
            let hit = content.hitTest(
                content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow),
            let viewer = panes.lazy.compactMap(\.viewer).first(where: { $0.makesItsOwnMenu(at: hit) })
        else { return false }
        // The pane and the viewer take the keyboard first, as a press there does, so the keys shown are theirs.
        viewerPressed(viewer.view)
        let request = viewerCoordinator.pageRequests.begin()
        guard let page = viewer.page(at: hit) else {
            guard let menu = viewer.fileMenuInPlaceOfTheirs(at: hit) else { return false }
            popUpViewerMenu(menu, event, hit)
            return true
        }
        let shown = viewer.path
        Task { @MainActor [weak self, weak viewer, weak hit] in
            let selected = await viewer?.askPageSelection(page)
            // Opened from the run loop, not from this task: a menu open inside a task holds the main actor until it
            // closes, and the file's menu fills in its Open With and its tags' colors by tasks of their own.
            // In the run loop's default mode: a menu of the menu bar's, a drag or a modal panel tracking meanwhile is
            // done before it opens.
            let main = CFRunLoopGetMain()
            CFRunLoopPerformBlock(main, CFRunLoopMode.defaultMode.rawValue) {
                MainActor.assumeIsolated {
                    guard let self, let viewer, let hit, self.viewerCoordinator.pageRequests.isCurrent(request),
                        viewer.path == shown,
                        viewer.page(at: hit) === page, hit.window === self.window, !self.blocksViewerMenu,
                        self.panes.contains(where: { $0.viewer === viewer }),
                        let menu = viewer.pageMenu(page, selected: selected)
                    else { return }
                    self.popUpViewerMenu(menu, event, hit)
                }
            }
            CFRunLoopWakeUp(main)
        }
        return true
    }

    // MARK: Space and Quick Look

    /// Space opens the selected file in the viewer, or previews the selected item while it is Quick Look's key, while
    /// the file list has the keyboard (`quickLook` in the key table), unless a filter is being typed: then Space is
    /// part of its text ("my doc") until Esc ends it, and the list takes it. A pinned filter leaves Space to its
    /// command. The Viewer shows whatever is selected, several together, or with nothing selected says so;
    /// Quick Look needs something selected. Any other key chosen for either goes through the list's keys.
    private func handleSpaceKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, event.keyCode == 49,
            event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty,
            let command = ShortcutCommands.resolve(preferences.shortcutOverrides).commandByShortcut["Space"],
            command == .viewFile || command == .quickLookSelection,
            window?.attachedSheet == nil, DialogScrim.front(in: window) == nil, !(window?.firstResponder is NSText),
            focusedPane == .content,
            // A file a pane shows takes Space itself: a PDF or a document scrolls, a movie plays.
            !panes.contains(where: { $0.viewer?.hasKeyboard == true }),
            command == .viewFile || !content.selection.isEmpty,
            !content.listFilter.isActive
        else { return false }
        if command == .quickLookSelection {
            quickLookSelection()
        } else if !viewFile() {
            NSSound.beep()
        }
        return true
    }

    /// `quickLookSelection`: the lead item of the selection, or the selected item.
    func quickLookSelection() {
        let selection = content.selection
        guard let path = selection.leadPath ?? selection.paths.first else { return }
        quickLook(path: path)
    }

    func quickLook(path: DiskPath) {
        if refusesUnreadableNames([path]) { return }
        if let showQuickLook {
            showQuickLook(path)
            return
        }
        let content = content
        QuickLookController.shared.toggle(path, from: window) { path in
            QuickLookItemFrame.picture(of: path, entries: content.entries, in: content.view)
        }
    }

    override nonisolated func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool { true }

    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated {
            panel.dataSource = QuickLookController.shared
            panel.delegate = QuickLookController.shared
            quickLookTakenOver()
        }
    }

    /// The panel open as this window comes forward was another window's, which let go of its item: it shows what is
    /// selected here, as Finder's does, or closes with nothing to show.
    func quickLookTakenOver() {
        let quickLook = QuickLookController.shared
        guard quickLook.panel.isVisible, quickLook.path == nil else { return }
        let selection = content.selection
        guard let path = selection.leadPath ?? selection.paths.first, !content.unreadableNamePaths.contains(path)
        else { return quickLook.close() }
        let content = content
        quickLook.show(path, from: window) { path in
            QuickLookItemFrame.picture(of: path, entries: content.entries, in: content.view)
        }
    }

    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { QuickLookController.shared.ended() }
    }
}
