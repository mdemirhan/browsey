// A pane's Viewer view: the file its selection leads with, or, with Follow, what the other pane selects (Open in Other
// Pane on a file)
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import UniformTypeIdentifiers

extension MainWindowController {
    private func leadPath(of pane: BrowserPane) -> DiskPath? {
        let selection = pane.content.selection
        return selection.leadPath ?? selection.paths.first
    }

    /// The one file selected in the active pane, when it is one a viewer shows: what Open in Other Pane shows there.
    var selectedViewableFile: DiskPath? { selectedFile(of: activePane) }

    // MARK: Open in Viewer

    /// Reveal in Folder, from the Viewer view: the pane goes back to the view it was in before, the file selected in
    /// it (after asking about edits), its folder opened first where the pane shows search results.
    func revealFileShown(_ path: DiskPath) {
        let pane = activePane
        guard pane.viewer != nil else { return revealSearchResult(path) }
        // Over search results the result's folder opens first, the Viewer view left there (`revealSearchResult`): left
        // over the results, it would change the view they show in.
        if pane.searchStore?.showsResults == true { return revealSearchResult(path, leavingViewer: true) }
        Task { [weak self] in
            guard let self, await self.closeViewer(in: pane) else { return }
            guard pane.content.listedEntry(at: path) != nil, pane.searchRootPath == nil else {
                activate(pane)
                return revealSearchResult(path)
            }
            pane.content.select(paths: [path])
            focusPane(pane)
        }
    }

    /// The tags of the file at `path`, as the lists know them now: the viewer's own pane's first.
    private func tags(of path: DiskPath, in pane: BrowserPane) -> (colors: [FinderTagColor], names: [String]) {
        ([pane] + panes.filter { $0 !== pane }).lazy.compactMap { $0.content.tagsNow(at: path) }.first ?? (
            [], []
        )
    }

    /// Tags were read again in a pane: every viewer's bar says its file's as they are now.
    func viewersTagsRead() {
        for pane in panes {
            guard let viewer = pane.viewer else { continue }
            viewer.refreshChrome()
            // The tags on the pictures too: Info over the picture, Compare's panels, the dots of several shown.
            viewer.labelPicture()
            viewer.lookSeveral()
        }
    }

    /// Whether something is at `path` that isn't a folder.
    private static func isFile(_ path: DiskPath) -> Bool {
        var isFolder: ObjCBool = false
        return FileManager.default.fileExists(atPath: path.string, isDirectory: &isFolder) && !isFolder.boolValue
    }

    // MARK: Links in Markdown's Preview

    /// The schemes of the links that open at once: a web page and an email address, which open a page or a message to
    /// write. Any other is another app's to act on (`x-apple-systempreferences:`, `ssh://`, an app's own), which a file
    /// from anywhere could have it do with a click.
    static let linksOpenedAtOnce: Set<String> = ["http", "https", "mailto"]

    /// Opens `url`, of a link in a Preview: a web page or an email address at once, a link to another app once the
    /// person said to, Cancel the default. One no app opens beeps.
    func openOtherLink(_ url: URL) {
        if let scheme = url.scheme?.lowercased(), Self.linksOpenedAtOnce.contains(scheme) { return openFile(url) }
        guard let app = linkApp(url), let window = InWindowAlerts.host(window) else { return NSSound.beep() }
        let address = url.absoluteString
        let shown = address.count > 200 ? String(address.prefix(200)) + "\u{2026}" : address
        Task { [weak self] in
            let answer = await InWindowAlerts.ask(
                title: "Open This Link in \u{201C}\(app)\u{201D}?", message: shown,
                buttons: AlertButtons.confirmation("Open", destructive: false, cancelIsDefault: true), escape: .cancel,
                in: window)
            guard answer == .confirm, let self else { return }
            self.openFile(url)
        }
    }

    /// A link clicked in the Preview of `viewer`, the viewer of `pane`. A web page or an email address opens in the
    /// app the system has for it; a link of another kind, which another app acts on, is asked about first
    /// (`openOtherLink`). A file is selected and shown at the heading the link names, its own folder opened
    /// first if it is in another, a step of Back; a Viewer view following the other pane stops following it. A folder
    /// opens in the pane as a step of Back, and a package is selected in its folder, never opened. One that isn't there
    /// says so, as does one the folder doesn't show. A file with edits not saved is asked about first.
    func openLink(_ link: MarkdownLink, from viewer: ViewerController, in pane: BrowserPane) {
        switch link {
        case .heading:
            return
        case .other(let url):
            openOtherLink(url)
        case .disk(let path, let heading):
            // The file the link was clicked in: another one shown meanwhile, or the viewer put away, doesn't follow it.
            let showing = viewer.showingNumber
            Task { [weak self] in
                let found = await BlockingWork.run { () -> (path: DiskPath, isFolder: Bool)? in
                    let named = path.itemAsOnDisk()
                    var isFolder: ObjCBool = false
                    guard FileManager.default.fileExists(atPath: named.string, isDirectory: &isFolder) else {
                        return nil
                    }
                    return (named, isFolder.boolValue)
                }
                guard let self, pane.viewer === viewer, viewer.showingNumber == showing else { return }
                guard let found else { return self.showLinkMissing(path) }
                // A file in the folder shown that it doesn't list says so before the edits are asked about.
                if !found.isFolder,
                    found.path.parent == pane.shownFolderPath,
                    pane.searchRootPath == nil, pane.content.listedEntry(at: found.path) == nil
                {
                    return self.showLinkNotShown(found.path)
                }
                guard await viewer.confirmLeave(), pane.viewer === viewer else { return }
                if self.activePane !== pane { self.activate(pane) }
                if found.isFolder && NSWorkspace.shared.isFilePackage(atPath: found.path.string) {
                    self.revealOriginal(found.path)
                } else if found.isFolder {
                    self.go(to: found.path)
                } else {
                    await self.showLinkedFile(found.path, heading: heading, in: viewer, of: pane)
                }
            }
        }
    }

    private func showLinkedFile(
        _ path: DiskPath, heading: String?, in viewer: ViewerController, of pane: BrowserPane
    ) async {
        let parent = path.parent
        // In its own folder, gone to first where the pane shows another, or search results: a step of Back, the Viewer
        // view staying there over the folder's own view; selected, and shown at its heading. Following the other pane
        // would take it away again.
        guard parent == pane.shownFolderPath, pane.searchRootPath == nil else {
            viewer.follows = false
            let notShown: () -> Void = { [weak self] in self?.showLinkNotShown(path) }
            let atHeading: () -> Void = { [weak self, weak pane] in
                guard let heading, let self, let pane, let viewer = self.viewerOfView(in: pane),
                    !pane.content.listsUnreadableName(among: [path])
                else { return }
                viewer.show(path, focus: true, heading: heading)
            }
            selectInViewerView(path, of: pane, missing: notShown, then: atHeading)
            return
        }
        viewer.follows = false
        guard pane.content.listedEntry(at: path) != nil else { return showLinkNotShown(path) }
        // Selected alone, a row whose name can't be read shows why in place of the file.
        if !pane.content.listsUnreadableName(among: [path]) { viewer.show(path, focus: true, heading: heading) }
        pane.content.select(paths: [path])
    }

    /// The file a link leads to is there, but the folder doesn't list it: hidden, or a sidecar folded into its picture.
    private func showLinkNotShown(_ path: DiskPath) {
        showNotice(
            title: "The Linked File Isn\u{2019}t Shown",
            message:
                "\u{201C}\(path.name)\u{201D} is in this folder, but the folder doesn\u{2019}t show it: it is hidden, or a sidecar shown with its picture."
        )
    }

    private func showLinkMissing(_ path: DiskPath) {
        showNotice(
            title: "The Linked Item Can\u{2019}t Be Found",
            message:
                "\u{201C}\(path.name)\u{201D} isn\u{2019}t there. It may have been moved or deleted, or be on a disk or a server that isn\u{2019}t connected."
        )
    }

    /// The sidecars of the pictures at `paths` changed on disk, as a pane's folder read again found: what the loader
    /// made of them is forgotten, whether or not a viewer shows them now (one being opened asked for them with the
    /// pairing before, and is asked again), and each viewer of the window that shows one of them, its filmstrip or the
    /// items it shows together show it anew, whichever pane's list told.
    func sidecarsChanged(_ paths: [DiskPath]) {
        for path in paths { PictureLoader.shared.forget(path) }
        for pane in panes { pane.viewer?.sidecarsChanged(paths) }
    }

    // MARK: In the other pane

    /// The pane that shows what `pane` selects: the other of two panes, in the Viewer view with Follow on.
    func follower(of pane: BrowserPane) -> BrowserPane? {
        // A pane closed meanwhile (a follow it asked for, waiting) has no other: the one left isn't its.
        guard showsTwoPanes, panes.contains(where: { $0 === pane }), let other = panes.first(where: { $0 !== pane }),
            viewerOfView(in: other)?.follows == true
        else { return nil }
        return other
    }

    private func leads(_ path: DiskPath, in pane: BrowserPane) -> Bool {
        leadPath(of: pane).map { $0 == path } ?? false
    }

    /// Whether `follower` selects what `source` selects already, led by the same item, and shows it as it would: the
    /// card of a name that can't be read (`showNameUnreadable`) where `source` selects such an item, and only there.
    /// Nothing to follow.
    func mirrors(_ source: BrowserPane, in follower: BrowserPane) -> Bool {
        let unreadable = source.content.listsUnreadableName(among: source.content.selection.paths)
        return selectsTheSame(source, in: follower) && unreadable == showsTheUnreadableCard(follower)
    }

    /// Whether `follower` selects what `source` selects, led by the same item.
    private func selectsTheSame(_ source: BrowserPane, in follower: BrowserPane) -> Bool {
        let (from, to) = (source.content.selection, follower.content.selection)
        guard from.paths.count == to.paths.count else { return false }
        guard let lead = leadPath(of: source) else { return to.paths.isEmpty }
        return leads(lead, in: follower) && Set(from.paths) == Set(to.paths)
    }

    private func showsTheUnreadableCard(_ pane: BrowserPane) -> Bool {
        viewerOfView(in: pane)?.nothingSaysNameUnreadable == true
    }

    /// `pane`'s Viewer view shows the card of a name that can't be read for a selection it no longer follows, or one
    /// that is its own and unchanged (the item it already selected, nothing): no change of its selection will tell the
    /// viewer, so it shows that selection again now.
    func showOwnSelectionAgain(in pane: BrowserPane) {
        guard showsTheUnreadableCard(pane), !pane.content.listsUnreadableName(among: pane.content.selection.paths)
        else { return }
        viewerSelectionChanged(in: pane)
    }

    /// `follower` shows what `source` selects, as the Viewer shows a selection: the same items, led by the same one, in
    /// their folder (gone to first); nothing, saying so, where `source` selects nothing. Edits
    /// not saved there are asked about first, as any change of its selection asks.
    func showFollowed(_ source: BrowserPane, in follower: BrowserPane) {
        guard !mirrors(source, in: follower) else { return }
        // An item whose name can't be read is never gone to nor read: its path may lead into another folder of the
        // repaired name. The follower says so in place of its file, edits not saved there asked about first.
        if source.content.listsUnreadableName(among: source.content.selection.paths) {
            follower.followedSourceLead = nil
            guard let viewer = viewerOfView(in: follower) else { return }
            guard viewer.isDirty else { return showUnreadableCard(viewer, in: follower) }
            guard !follower.viewerAsking else { return }
            follower.viewerAsking = true
            Task { [weak self, weak viewer, weak follower, weak source] in
                let leaves = await viewer?.confirmLeave() ?? false
                follower?.viewerAsking = false
                // Still this viewer, still following, the source still on such an item, once the answer came.
                guard leaves, let self, let viewer, let follower, let source,
                    self.viewerOfView(in: follower) === viewer,
                    viewer.follows, source.content.listsUnreadableName(among: source.content.selection.paths)
                else { return }
                self.showUnreadableCard(viewer, in: follower)
            }
            return
        }
        guard let lead = leadPath(of: source) else {
            follower.followedSourceLead = nil
            changeViewerSelection(in: follower, to: .empty)
            return showOwnSelectionAgain(in: follower)
        }
        // Another set of more than twelve opens on its first page, as the Viewer view does on entering: ⌘A leaves the
        // lead on the last item. Within the same set, the lead moved is followed to its page; told again unmoved, it
        // moves nothing.
        let paths = source.content.selection.paths
        let sameSet =
            paths.count == follower.content.selection.paths.count
            && Set(paths) == Set(follower.content.selection.paths)
        if sameSet, let followed = follower.followedSourceLead, followed == lead { return }
        follower.followedSourceLead = lead
        // Over the card, a selection followed that leaves the follower's own as it was (the item it selected already,
        // one its filters hide or fold, one not listed) tells its viewer nothing: it shows that selection again.
        let again: () -> Void = { [weak self, weak follower] in
            guard let self, let follower else { return }
            self.showOwnSelectionAgain(in: follower)
        }
        selectInViewerView(
            lead, of: follower, following: true, along: paths,
            leadsWithFirst: paths.count > SeveralState.places && !sameSet, missing: again, then: again)
    }

    private func showUnreadableCard(_ viewer: ViewerController, in pane: BrowserPane) {
        viewer.showNameUnreadable()
        showStrip(of: viewer, in: pane)
    }

    /// `pane` shows the Viewer view (the pane Open in Other Pane sends a file to), the pane's view from now on as ⌘6
    /// makes it, the view it showed the one Esc goes back to.
    private func enterViewerView(_ pane: BrowserPane) {
        guard viewerOfView(in: pane) == nil else { return }
        pane.setMode(.viewer)
    }

    /// `pane`'s Viewer view follows the other pane, or not. One pane follows the other at most: turned on in one, it
    /// goes off in the other, so neither sends back what it was sent.
    private func link(_ pane: BrowserPane, follows: Bool) {
        guard let viewer = viewerOfView(in: pane) else { return }
        viewer.follows = follows
        if follows, let other = panes.first(where: { $0 !== pane }), let otherViewer = viewerOfView(in: other) {
            otherViewer.follows = false
            showOwnSelectionAgain(in: other)
        }
    }

    /// Open in Other Pane on a file: the other pane shows it in the Viewer view, selected in its own folder, following
    /// this pane's selection from then on as its Follow says. With one pane, the second opens first, as it does for a
    /// folder. The keyboard stays here. A path through a link is known by the folder the disk has it in, as the
    /// folder's listing names its items. A file there with edits not saved is asked about first, and Cancel leaves
    /// the pane as it was; an item the pane doesn't list (a sidecar its Viewer folds) beeps.
    func openFileInOtherPane(_ path: DiskPath) {
        let source = activePane
        let target = otherPane ?? openSecondPane(reopening: false)
        focusPane(source)
        Task { [weak self, weak target, weak source] in
            let item = await BlockingWork.run { path.itemAsOnDisk() }
            guard let self, let target, self.panes.contains(where: { $0 === target }) else { return }
            if let viewer = self.viewerOfView(in: target), viewer.isDirty, !Self.isShown(item, in: viewer) {
                guard await viewer.confirmLeave(), self.panes.contains(where: { $0 === target }) else { return }
            }
            self.selectInViewerView(item, of: target, missing: { NSSound.beep() }) {
                [weak self, weak target, weak source] in
                guard let self, let target else { return }
                self.enterViewerView(target)
                self.link(target, follows: target.viewerDefaults.follows)
                if let source, self.panes.contains(where: { $0 === source }) { self.focusPane(source) }
                self.notify(.panels)
            }
        }
    }

    /// `pane` selects the item at `path`, with those of `along` it lists there, `path` leading (the first of them in the
    /// list's order with `leadsWithFirst`): in its folder, gone to first where it shows another (a step of its Back),
    /// after asking about edits not saved; once the folder is read, in a pane still reading it (a second pane just
    /// opened on it). The Viewer view on screen stays there, whatever the folder's view keeps (`showingFileIn`). `then` runs once it is
    /// selected; `missing` when the pane, there, doesn't list it. Nothing for a pane that didn't arrive (Cancel to the
    /// edits' question, a folder that couldn't be read). `following`: Follow takes it there, a step of Back of its own
    /// only the first time (`BrowserPane.followedTo`).
    private func selectInViewerView(
        _ path: DiskPath, of pane: BrowserPane, following: Bool = false, along: [DiskPath] = [],
        leadsWithFirst: Bool = false, missing: (() -> Void)? = nil, then: (() -> Void)? = nil
    ) {
        let folder = Paths.parentDirectoryPath(path) ?? pane.shownFolderPath
        var followsThere = false
        if let folder, folder != pane.shownFolderPath || pane.searchRootPath != nil {
            var history = HistoryMove.push
            if following {
                pane.followingTo = folder
                if pane.followedTo == pane.folderPath, pane.searchRootPath == nil { history = .replace }
                followsThere = true
            }
            pane.showingFileIn = folder
            pane.go(to: folder, history: history, cause: .command)
        }
        // Nothing for a pane closed meanwhile (Two Panes), which may still finish its read.
        pane.whenNavigationSettles { [weak self, weak pane] in
            // Arrived or not (Cancel to the edits' question, a folder that couldn't be read): a later navigation there
            // is another's.
            if following { pane?.followingTo = nil }
            pane?.showingFileIn = nil
            guard let self, let pane, self.panes.contains(where: { $0 === pane }), pane.searchRootPath == nil,
                folder == pane.shownFolderPath
            else { return }
            // Arrived where Follow took it: the next folder it follows to takes this one's place in Back.
            if followsThere { pane.followedTo = folder }
            guard pane.content.listedEntry(at: path) != nil else {
                missing?()
                return
            }
            // Following, an item the pane's filters hide leaves the pane on its own selection, its filters kept, as one
            // missing does.
            if following, pane.content.position(of: path) == nil {
                missing?()
                return
            }
            let content = pane.content
            let others = along.filter { $0 != path && content.position(of: $0) != nil }
            if others.isEmpty {
                content.select(paths: [path])
            } else {
                let paths = Self.inListOrder(others + [path], in: content)
                content.selectionChanged(
                    ContentSelection(
                        paths: paths, anchorPath: paths.first, leadPath: leadsWithFirst ? paths.first : path))
            }
            then?()
        }
    }

    /// A tab view's viewer that follows: `pane` shows the Viewer view, read or edited as `setting` says, following
    /// what `list` selects, or on its own selection with Follow off. The keyboard stays in the list.
    func showTabViewViewer(_ setting: PaneViewer, in pane: BrowserPane, beside list: BrowserPane) {
        showTabViewViewerInPlace(setting, in: pane)
        guard viewerOfView(in: pane) != nil else { return }
        link(pane, follows: setting.follows)
        if setting.follows { showFollowed(list, in: pane) }
        focusPane(list)
        commandsChanged()
    }

    /// A tab view's Viewer view on the pane's own selection, the pane's view since the tab view gave it
    /// (`BrowserPane.takeTabViewSettings`), read or edited as `setting` says. A Viewer view the pane showed already
    /// stays, with its file and its edits.
    func showTabViewViewerInPlace(_ setting: PaneViewer, in pane: BrowserPane) {
        guard let viewer = viewerOfView(in: pane) else { return }
        // On its own selection now, read or edited as the tab view says (its edits asked about before).
        viewer.follows = false
        showOwnSelectionAgain(in: pane)
        // The folder's view keeping the Viewer's Read or Edit has the last word, as over the pane's own.
        let editing = pane.folderViewer?.editing ?? setting.editing
        if viewer.isEditing != editing, !viewer.isDirty { viewer.setEditing(editing) }
        notify(.panels)
    }

    /// The one file `pane` selects, when it is one a viewer shows.
    private func selectedFile(of pane: BrowserPane) -> DiskPath? {
        guard pane.content.selection.paths.count == 1, let path = leadPath(of: pane),
            let entry = pane.content.listedEntry(at: path),
            AliasOriginals.shared.commandKind(entry).isViewerFile
        else { return nil }
        return path
    }

    /// How long after the last change of selection the Viewer view following it selects the same items
    /// (`ViewerCoordinator.followDelay`).
    static var followDelay: TimeInterval { ViewerCoordinator.followDelay }

    /// The selection of `pane` changed: the Viewer view following it follows (`ViewerCoordinator.followSelection`).
    func followSelection(of pane: BrowserPane) {
        viewerCoordinator.followSelection(of: pane)
    }

    /// Follow, in the bar of a Viewer view beside another pane: on shows what the other pane selects, from then on;
    /// off leaves the pane on its own selection. The pane's from then on: Open in Other Pane starts the same way.
    private func setFollow(_ on: Bool, viewer: ViewerController) {
        guard let pane = panes.first(where: { $0.viewer === viewer }) else { return }
        // Turned on over a file's edits not saved, what the other pane selects taking its place (another file,
        // several, or nothing): asked first, and Cancel leaves Follow off.
        if on, viewer.isDirty, let source = panes.first(where: { $0 !== pane }), !mirrors(source, in: pane),
            source.content.selection.paths.count != 1
                || !(leadPath(of: source).map { Self.isShown($0, in: viewer) } ?? false)
        {
            Task { [weak self, weak viewer] in
                guard let viewer else { return }
                guard await viewer.confirmLeave() else { return }
                self?.setFollow(true, viewer: viewer)
            }
            return
        }
        pane.setViewSize { $0.viewerFollows = on }
        group?.tabChanged(self)
        link(pane, follows: on)
        if on, let source = panes.first(where: { $0 !== pane }) { showFollowed(source, in: pane) }
        if !on { showOwnSelectionAgain(in: pane) }
        commandsChanged()
        viewersChanged()
    }

    // MARK: The card

    /// The card's button, on the file it shows: what the command it names does. Extract takes the archive apart
    /// beside it, as File ▸ Extract does; Show Original selects the original in its folder, the Viewer view giving
    /// way to the view before first; the rest open the file
    /// as ⌘O does (an app launches, a disk image is mounted, a web link opens in the browser, any other file in its
    /// app).
    func runCardAction(_ card: ViewerCard, on path: DiskPath) {
        if refusesUnreadableNames([path]) { return }
        switch card {
        case .archive:
            // As ⌘O and a double-click extract it.
            guard let actions = writeActions, !actions.refuseWhileBusy(.operation(.extract)) else { return }
            extractToOpen([path])
        case .link:
            // The original is selected in a list: the Viewer view gives way to the view before first, as Reveal in
            // Folder does; over search results in the original's folder, so the results' view stays as it is.
            let pane = activePane
            guard pane.viewer != nil else { return showOriginal(of: path) }
            if pane.searchStore?.showsResults == true { return showOriginal(of: path, leavingViewer: true) }
            Task { [weak self] in
                guard let self, await self.closeViewer(in: pane) else { return }
                self.showOriginal(of: path)
            }
        case .app, .diskImage, .installer, .webLink, .other:
            openFileShown(path)
        case .folder:
            // Into it as any command goes to a folder, after asking about edits of another pane's file it isn't:
            // with Close the Viewer when opening another folder on, the pane leaves the Viewer view.
            go(to: path)
        }
    }

    /// Why the card's button can't run now: Extract while another file operation runs, as the menus dim it then.
    func cardActionUnavailable(_ card: ViewerCard) -> String? {
        guard card == .archive, isWriteLocked else { return nil }
        return "Extract waits until the file operation running now ends."
    }

    /// ⌘O, the card's button and the viewer's Open, on the file a pane shows: it opens as the list opens it.
    func openFileShown(_ path: DiskPath) {
        let listed = panes.lazy.compactMap { $0.content.listedEntry(at: path) }.first
        let entry =
            listed.map { CommandEntry(path: $0.path, kind: AliasOriginals.shared.commandKind($0)) }
            ?? CommandEntry(path: path, kind: Self.isFile(path) ? .file : .bundle)
        perform(OpenItems.openPlan([entry], limit: preferences.openItemLimit))
    }

    // MARK: Making and closing

    /// The Viewer view's viewer of `pane`, made by the view itself (`makeViewerPane`).
    func makeViewer(in pane: BrowserPane) -> ViewerController {
        let viewer = ViewerController(
            settings: pane.viewerSettings(preferences), opensForEditing: pane.viewerDefaults.editing,
            opensPreview: pane.viewerOpensPreview)
        viewer.setTimers(clock)
        if let watchFolder = viewerCoordinator.watchFolder { viewer.watchFolder = watchFolder }
        _ = viewer.view
        viewer.filmstrip.iconStore = services.iconStore
        viewer.pictures.listedSidecars = { [weak pane] in pane?.content.listedSidecars(of: $0) }
        // Copy of Select Area's area says it is under way where it takes a while, then what it took, or that it
        // couldn't; the toast saying it was under way goes as it ends.
        var copyingToast: String?
        viewer.pictures.onAreaCopy = { [weak self] event in
            guard let toasts = self?.notifications?.toasts else { return }
            if event == .slow {
                if let shown = copyingToast { toasts.dismiss(shown) }
                copyingToast = toasts.push(.info, title: CopyContents.copyingTitle, message: nil)
                return
            }
            if let shown = copyingToast { toasts.dismiss(shown) }
            copyingToast = nil
            switch event {
            case .copied(let size):
                _ = toasts.push(
                    .success, title: CopyContents.copiedAreaTitle, message: CopyContents.copiedAreaMessage(size))
            case .failed: _ = toasts.push(.info, title: CopyContents.areaNotCopiedTitle, message: nil)
            case .slow, .dropped: break
            }
        }
        viewer.onClose = { [weak self, weak pane] in
            guard let self, let pane else { return }
            Task { await self.closeViewer(in: pane) }
        }
        viewer.onChromeLookChange = { [weak pane, weak viewer] dark in
            guard let pane, let viewer, pane.viewer === viewer else { return }
            pane.content.viewerChromeIsDark(dark)
        }
        viewer.onPrevious = { [weak self] in self?.stepFile(by: -1) }
        viewer.onNext = { [weak self] in self?.stepFile(by: 1) }
        viewer.onStepToEnd = { [weak self] last in self?.stepFile(by: last ? 1 : -1, toEnd: true) }
        viewer.onFollowChange = { [weak self, weak viewer] on in
            guard let viewer else { return }
            self?.setFollow(on, viewer: viewer)
        }
        // Follow applies with two panes: the Viewer view shows what the other pane selects.
        viewer.canFollow = { [weak self] in self?.showsTwoPanes == true }
        // A picture in full screen has the screen to itself, the window's toolbar hidden, only in a pane alone.
        viewer.hasScreenToItself = { [weak self] in self?.showsTwoPanes == false }
        viewer.onStateChange = { [weak self, weak pane, weak viewer] in
            // A viewer put away, not the pane's now: nothing of the window's follows it (a theme changed meanwhile).
            guard let self, let pane, let viewer, pane.viewer === viewer else { return }
            self.commandsChangedSoon()
            self.viewersChanged()
            self.infoController?.viewerMayHaveChanged()
        }
        viewer.onSettingsChange = { [weak self, weak pane] settings in
            // The picture tools and the RAW options are the pane's, and the app's as chosen last, or the folder's
            // view's where it keeps the Viewer's; Read or Edit the same (`onEditingChosen`). The text's size, Wrap
            // Lines and Line Numbers are the pane's, and the app's as chosen last; no folder's view keeps them. The
            // theme and the appearance are the app's.
            guard let self else { return }
            // The tools and the pointer tool each go where their own line is kept.
            let shown = pane?.viewerSettings(self.preferences).pictureTools
            if let pane, let shown, settings.pictureTools.with(pointer: shown.pointer) != shown {
                if pane.folderViewKeeps(.pictureTools) {
                    pane.changeShownFolderView { $0.viewer?.pictureTools = settings.pictureTools }
                } else {
                    pane.changeOwnSettings {
                        $0.pictureTools = settings.pictureTools.with(pointer: $0.pictureTools.pointer)
                    }
                }
                self.group?.tabChanged(self)
            }
            if let pane, let shown, settings.pictureTools.pointer != shown.pointer {
                if pane.folderViewKeeps(.pointerTool) {
                    pane.changeShownFolderView { $0.viewer?.pointerTool = settings.pictureTools.pointer }
                } else {
                    pane.changeOwnSettings { $0.pictureTools.pointer = settings.pictureTools.pointer }
                }
                self.group?.tabChanged(self)
            }
            if let pane, settings.rawFiles != pane.viewerSettings(self.preferences).rawFiles {
                if pane.folderViewKeeps(.rawFiles) {
                    pane.changeShownFolderView { $0.viewer?.rawFiles = settings.rawFiles }
                } else {
                    pane.changeOwnSettings { $0.rawFiles = settings.rawFiles }
                }
                self.group?.tabChanged(self)
            }
            if let pane, settings.text != pane.viewerSettings(self.preferences).text {
                pane.changeOwnSettings { $0.viewerText = settings.text }
                self.group?.tabChanged(self)
            }
            self.updatePreferences {
                let text = $0.textViewerSettings.text
                let editing = $0.textViewerSettings.opensForEditing
                let preview = $0.textViewerSettings.opensPreview
                let tools = $0.textViewerSettings.pictureTools
                let raw = $0.textViewerSettings.rawFiles
                $0.textViewerSettings = settings
                $0.textViewerSettings.opensForEditing = editing
                $0.textViewerSettings.opensPreview = preview
                $0.textViewerSettings.pictureTools = tools
                $0.textViewerSettings.rawFiles = raw
                $0.textViewerSettings.text = text
            }
        }
        viewer.onEditingChosen = { [weak self, weak pane] editing in
            guard let pane else { return }
            if pane.folderViewKeeps(.viewerEditing) {
                pane.changeShownFolderView { $0.viewer?.editing = editing }
            } else {
                pane.changeOwnSettings { $0.viewerEditing = editing }
            }
            if let self { self.group?.tabChanged(self) }
        }
        viewer.keysChooseEditing = { [weak pane] editing in
            guard let pane, pane.folderViewKeeps(.viewerEditing) else { return true }
            return pane.folderView?.saved.viewer?.editing == editing
        }
        // Source or Preview chosen by hand: the pane's, and the app's as chosen last, never a folder's or a tab view's.
        viewer.onPreviewChosen = { [weak self, weak pane] preview in
            guard let pane else { return }
            pane.changeOwnSettings { $0.viewerPreview = preview }
            if let self { self.group?.tabChanged(self) }
        }
        viewer.onOpenInEditor = { [weak self] path in self?.openInTextEditor(path) }
        viewer.refusesPath = { [weak self] path in self?.refusesUnreadableNames([path]) ?? false }
        viewer.onFocusChange = { [weak self] in self?.commandsChanged() }
        viewer.onMoved = { [weak self, weak pane] old, new in
            guard let self, let pane else { return }
            self.viewerFileMoved(in: pane, from: old, to: new)
        }
        viewer.onGone = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, pane.viewer === viewer else { return }
            viewer.position = nil
            self.commandsChanged()
        }
        viewer.onLink = { [weak self, weak pane, weak viewer] link in
            guard let self, let pane, let viewer else { return }
            self.openLink(link, from: viewer, in: pane)
        }
        viewer.onStatusChange = { [weak self, weak pane] _ in
            guard let self, let pane else { return }
            self.showViewerStatus(of: pane)
        }
        viewer.onTab = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.tabKeyPressed(from: pane)
        }
        viewer.commandForKey = { [weak self] event in
            guard let self else { return nil }
            // The viewer's own letters and arrows too, which are no other command's.
            return self.windowShortcuts.shortcuts.viewerCommand(for: ContentKeyboard.shortcutEvent(event))
        }
        // The background behind pictures, the Viewer view's own, which follows it; and the captions several shown take
        // from it.
        pane.content.onViewerLookChanged = { [weak pane] in
            guard let pane, let viewer = pane.viewer else { return }
            viewer.pictureBackground = pane.content.pictureBackground
            viewer.filmstrip.look = pane.content.viewerFilmstrip
            viewer.lookSeveral()
        }
        // Its edge dragged, the strip shows each size as it goes, and the pane keeps the one let go at.
        viewer.filmstrip.onResize = { [weak pane] size, done in
            guard let content = pane?.content else { return }
            // The size said in the status bar as it goes, as a view's size is while its slider moves.
            content.contentShell.pathBarRow.flashFileNote("Filmstrip: \(size) pt")
            guard done else { return }
            var look = content.viewerFilmstrip
            look.size = size
            content.viewerFilmstripChanged(look)
        }
        viewer.onFilmstripSide = { [weak pane] side in
            guard let content = pane?.content else { return }
            var look = content.viewerFilmstrip
            look.side = side
            content.viewerFilmstripChanged(look)
        }
        viewer.onShowsNextAfterTagKeyChange = { [weak self] on in
            self?.updatePreferences { $0.selectNextAfterTagKey = on }
        }
        viewer.onAutoExposureChosen = { [weak self] exposure in
            self?.updatePreferences { $0.viewerAutoAdjust.exposure = exposure }
        }
        viewer.onOpenAutoAdjustSettings = {
            (NSApp.delegate as? AppDelegate)?.pageWindows?.openSettings(section: .autoAdjust)
        }
        viewer.onCompare = { [weak self, weak pane, weak viewer] begins in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            self.compare(begins, in: pane)
        }
        viewer.onCompareBegun = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            self.showStrip(of: viewer, in: pane)
        }
        viewer.onSeveralLead = { [weak self, weak pane, weak viewer] path in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            self.leadSeveral(with: path, in: pane)
        }
        viewer.onSeveralTakeOut = { [weak self, weak pane, weak viewer] path in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            self.takeOutOfSelection(path, in: pane)
        }
        // The icon of an item shown with others that isn't a picture, as the lists draw it: from the window's store at
        // once where it is kept, else its kind's while it is read.
        viewer.pictures.iconOf = { [weak self, weak pane] path, ready in
            let fallback = NSWorkspace.shared.icon(
                for: UTType(filenameExtension: String(path.ext.dropFirst())) ?? .data)
            guard let self, let store = self.services.iconStore,
                let entry = pane?.content.listedEntry(at: path)
            else {
                return fallback
            }
            // Always rasterize at least 2× Retina (`256 px` for 128 pt tiles) so a tile created on a 1× display stays
            // sharp if the window moves to a Retina screen, while sharing the 256 px cache slot with the Info panel.
            let iconSide: () -> Int = { [weak self] in
                let scale = max(2, self?.window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2)
                return IconPictureView.quantizedPixelSide(Int(ceil(SeveralLayout.iconSide * scale)))
            }
            let request = IconRequest(entry: entry.iconEntry)
            if case .image(let image) = store.lookup(request) { return NativeIconPixels.image(image, side: iconSide()) }
            store.load(request) { image in
                if let image { ready(NativeIconPixels.image(image, side: iconSide())) }
            }
            return entry.isDirectoryLike ? NSWorkspace.shared.icon(for: .folder) : fallback
        }
        viewer.onExtendSelection = { [weak self, weak pane, weak viewer] forward in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return false }
            return self.extendViewerSelection(forward: forward, in: pane)
        }
        // Over every kind of item, as ← and → step: text being read and a PDF too. Text being edited and the find bar
        // keep the keys, which select in them (`keyStaysWithText`). Nothing selected, one item is enough to begin.
        viewer.canExtendSelection = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return false }
            let items = self.viewerStrip(of: pane).count
            return viewer.path == nil && viewer.shownCard != .folder ? items > 0 : items > 1
        }
        viewer.onCompareMove = { [weak self, weak pane, weak viewer] move in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            self.moveCompare(move, in: pane)
        }
        // The captions of several shown are the Viewer's own, as the pane or the folder's view keeps them.
        viewer.placeCaptions = { [weak pane] in
            let captions = pane?.content.viewerCaptions ?? ViewerKeeps.firstCaptions
            return (captions.caption, captions.place)
        }
        viewer.pictures.lastZoom = { [weak pane] in pane?.viewerLastZoom }
        viewer.pictures.onZoomChosen = { [weak pane] zoom in pane?.viewerLastZoom = zoom }
        viewer.pictures.lastPlace = { [weak pane] in pane?.viewerLastPlace }
        viewer.pictures.onPlaceRested = { [weak pane] middle in pane?.viewerLastPlace = middle }
        viewer.listedSize = { [weak pane] path in
            guard let content = pane?.content, let entry = content.listedEntry(at: path) else { return nil }
            return content.sizeBytes(of: entry)
        }
        viewer.selectsTwoPictures = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return false }
            return self.selectsTwoPictures(in: pane)
        }
        viewer.canCompare = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return false }
            return self.viewerStrip(of: pane).pictures.count > 1
        }
        viewer.canMakeSelect = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return false }
            return self.canMakeSelect(in: pane)
        }
        viewer.onFilmstripChoice = { [weak self, weak pane] index, click in
            guard let self, let pane else { return }
            self.filmstripChose(index, click: click, in: pane)
        }
        // The tags of the strip's places on screen, read as the lists read theirs (search results come without them).
        viewer.onFilmstripShown = { [weak self, weak pane, weak viewer] range in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return }
            let entries = pane.content.entries
            let shown = range.clamped(to: entries.indices)
            pane.content.requestTags(for: entries[shown].map(\.path))
        }
        viewer.onFilmstripDrag = { [weak self, weak pane] index, event, selected in
            guard let self, let pane else { return false }
            return self.filmstripDragged(index, event: event, wasSelected: selected, in: pane)
        }
        // Items cut or copied are marked in the strip as in the list.
        viewer.filmstrip.clipboardMark = { [weak pane] path in pane?.content.clipboardMark(for: path) }
        viewer.onFilmstripOpen = { [weak self, weak pane] index, option in
            guard let self, let pane else { return }
            self.filmstripOpened(index, option: option, in: pane)
        }
        // The strip's empty part, and the large area with no item shown: the list's background menu (New Folder,
        // Paste, View As, Sort By), as the list's own.
        viewer.onBackgroundMenu = { [weak self, weak pane, weak viewer] in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return nil }
            self.activate(pane)
            return pane.content.contextMenu(for: nil)
        }
        viewer.onFilmstripMenu = { [weak self, weak pane] index in
            guard let self, let pane else { return nil }
            return self.filmstripMenu(index, in: pane)
        }
        viewer.fileMenu = { [weak self, weak pane, weak viewer] path, own in
            guard let self, let pane, let viewer, self.viewerOfView(in: pane) === viewer else { return own }
            // The list's menu: for the selection, as a right-click on a selected item in a list, however many show,
            // Compare too; else for the item clicked.
            let content = pane.content
            guard let clicked = content.listedEntry(at: path) else { return own }
            let selected = content.selection.paths.contains(path)
            let entries = selected ? content.selectedEntries : [clicked]
            return self.contextMenus.viewerViewMenu(for: entries, target: path, adding: own, in: pane)
        }
        viewer.onCardAction = { [weak self] card, path in self?.runCardAction(card, on: path) }
        viewer.cardUnavailable = { [weak self] card in self?.cardActionUnavailable(card) }
        viewer.tagsOf = { [weak self, weak pane] path in
            guard let self, let pane else { return ([], []) }
            return self.tags(of: path, in: pane)
        }
        viewer.sizeOf = { [weak pane] path in pane?.content.listedEntry(at: path)?.sizeBytes }
        viewer.keyLabel = { [weak self] id in
            guard let self else { return nil }
            return self.windowShortcuts.display.label(id)
        }
        takeUp(viewer, in: pane)
        return viewer
    }

    /// `viewer`, made now or kept from the pane's last Viewer view, is `pane`'s viewer, with what the pane and the app
    /// say now: the picture tools, Read or Edit, Source or Preview, the background behind pictures, the memory to use,
    /// Show Next File After a Tag Key.
    func takeUp(_ viewer: ViewerController, in pane: BrowserPane) {
        viewer.settings = pane.viewerSettings(preferences)
        viewer.opensForEditing = pane.viewerDefaults.editing
        viewer.opensPreview = pane.viewerOpensPreview
        viewer.readFile = readViewerFile
        viewer.pictureBackground = pane.content.pictureBackground
        // The filmstrip's size and captions, the Viewer's own as the pane or the folder's view keeps them: changed
        // while a kept Viewer was away (a folder's view, a tab view), it comes back with them.
        viewer.filmstrip.look = pane.content.viewerFilmstrip
        viewer.showsNextAfterTagKey = preferences.selectNextAfterTagKey
        viewer.pictures.memory = preferences.memoryForSpeed
        viewer.pictures.zoomUsesPhysicalPixels = preferences.viewerZoomPhysicalPixels
        pane.viewer = viewer
        // The bars' look was told before the pane had the viewer: the status bar takes it now.
        pane.content.viewerChromeIsDark(viewer.chromeIsDark)
        commandsChanged()
    }

    /// Closes the viewer of `pane`, after asking about edits: the Viewer view goes back to the view the pane was in
    /// before. False on Cancel.
    @discardableResult
    func closeViewer(in pane: BrowserPane) async -> Bool {
        guard let viewer = pane.viewer else { return true }
        guard await viewer.confirmLeave() else { return false }
        guard pane.viewer === viewer else { return true }
        closeViewerLeft(viewer, in: pane)
        return true
    }

    /// Closes `viewer`, the viewer of `pane`, whose edits were asked about already (Save or Don't Save), as
    /// `closeViewer` does after asking: the pane goes back to the view it was in before (`BrowserPane.leaveViewer`).
    func closeViewerLeft(_ viewer: ViewerController, in pane: BrowserPane) {
        guard pane.viewer === viewer, viewerOfView(in: pane) === viewer else { return }
        pane.leaveViewer()
    }

    /// Whether every pane's file may be left: each with edits asks in turn, until none has any, a pane's edited while
    /// another's question or save was waited for too, or one asked about already edited again.
    func confirmLeavingViewers() async -> Bool {
        await Self.confirmLeaving { [weak self] in self?.panes.compactMap(\.viewer) ?? [] }
    }

    /// Asks about each viewer with edits of those `viewers` lists as it is now, in turn, until none has any; `before`
    /// runs before each is asked about. A viewer let go of with its edits (one in no window says yes without asking)
    /// isn't asked again: the rest are, edited again while another was waited for. True once all are saved or dropped,
    /// false on Cancel or a save that failed.
    static func confirmLeaving(
        _ viewers: () -> [ViewerController], before: (ViewerController) -> Void = { _ in }
    ) async -> Bool {
        var letGoDirty: [ViewerController] = []
        while let viewer = viewers().first(where: { viewer in
            viewer.isDirty && !letGoDirty.contains { $0 === viewer }
        }) {
            before(viewer)
            guard await viewer.confirmLeave() else { return false }
            if viewer.isDirty { letGoDirty.append(viewer) }
        }
        return true
    }

    var hasUnsavedViewer: Bool { panes.contains { $0.viewer?.isDirty == true } }

    /// The tabs of `window` (nil: of every window) with a file whose edits aren't saved.
    static func tabsWithUnsavedFiles(in window: NSWindow?) -> [MainWindowController] {
        let windows = window.map { $0.tabbedWindows ?? [$0] } ?? NSApp.windows
        return windows.compactMap { ($0 as? ExplorerTabWindow)?.explorerTab }.filter(\.hasUnsavedViewer)
    }

    /// Asks about each file with edits in `window`'s tabs (nil: every window's), its tab brought forward: true once all
    /// are saved or dropped, false on Cancel.
    static func confirmUnsavedFiles(in window: NSWindow?) async -> Bool {
        // Every viewer of those tabs, as they are at each turn: a file edited while another's question or save was
        // waited for is asked about too, in whichever tab.
        // A window's tabs as its tab group has them at each turn: the tab the window was closed from may close
        // meanwhile, and its window no longer lists the others.
        let group = window.flatMap { ($0 as? ExplorerTabWindow)?.explorerTab?.group }
        var tabOf: [ObjectIdentifier: MainWindowController] = [:]
        return await confirmLeaving(
            {
                let tabs = group.map { $0.tabs.filter(\.hasUnsavedViewer) } ?? tabsWithUnsavedFiles(in: window)
                return tabs.flatMap { tab in
                    tab.panes.compactMap(\.viewer).map { viewer in
                        tabOf[ObjectIdentifier(viewer)] = tab
                        return viewer
                    }
                }
            },
            before: { viewer in
                guard let tab = tabOf[ObjectIdentifier(viewer)] else { return }
                // A window in the Dock comes out, so its question is seen: the tab group's, whichever of its tabs asks.
                if let group = tab.group, group.isMinimized { group.restore() }
                tab.window?.makeKeyAndOrderFront(nil)
            })
    }

    /// The keys every command has, as Settings → Shortcuts sets them, and as the menus write them: resolved once for
    /// each change of what was set, as every key pressed while a viewer is on screen asks for them, and its bar and
    /// its menu for each of their keys.
    var windowShortcuts: (shortcuts: ResolvedShortcuts, display: ShortcutDisplay) {
        let overrides = preferences.shortcutOverrides
        if let kept = keptShortcuts, kept.overrides == overrides { return (kept.shortcuts, kept.display) }
        let shortcuts = ShortcutCommands.resolve(overrides)
        let display = ShortcutDisplay(shortcuts: shortcuts)
        keptShortcuts = (overrides, shortcuts, display)
        return (shortcuts, display)
    }

    /// A key for a PDF or Quick Look's preview a viewer shows with the keyboard in it, taken before the view with the
    /// keyboard sees it (`ViewerController.pagesKey`).
    func viewerPagesKey(_ event: NSEvent) -> Bool {
        guard !isDialogOpen else { return false }
        if viewerTagKey(event) { return true }
        return panes.contains { $0.viewer?.pagesKey(event) == true }
    }

    /// A tag key pressed while a viewer has the keyboard, or the viewer's own key of a tag key or of Remove All Tags
    /// (Settings → Shortcuts → Viewer), which may be a letter on its own: the file it shows is tagged (`pressTagKey`),
    /// or has its tags taken off, before the view with the keyboard takes the key. Text being edited keeps ⌥ and a
    /// letter, and a letter on its own, which type a character there; a function key types nothing, and tags.
    private func viewerTagKey(_ event: NSEvent) -> Bool {
        let keyEvent = ContentKeyboard.shortcutEvent(event)
        guard event.type == .keyDown, let viewer = panes.first(where: { $0.viewer?.hasKeyboard == true })?.viewer,
            let pressed = Shortcuts.fromKeyboardEvent(keyEvent),
            let command = windowShortcuts.shortcuts.viewerCommand(for: keyEvent)
        else { return false }
        let slotCommand = TagKeys.slotCommand(of: command)
        // The window's Remove All Tags (⌃0) as well as the viewer's own row, as the window's tag keys are.
        let removesAll = command == .removeAllTags || command == .viewerRemoveAllTags
        guard slotCommand != nil || removesAll else { return false }
        if let text = viewer.view.window?.firstResponder as? NSTextView, text.isEditable,
            event.modifierFlags.intersection([.command, .control]).isEmpty, !Shortcuts.isFunctionKeyShortcut(pressed)
        {
            return false
        }
        if !event.isARepeat {
            if let slotCommand { pressTagKey(slotCommand) } else { removeAllTagsByKey() }
        }
        return true
    }

    /// A key let go reaches every viewer: one gliding with an arrow held down eases to a stop. It goes on as it would.
    func viewerKeyUp(_ event: NSEvent) {
        for pane in panes { pane.viewer?.arrowKeyUp(event) }
    }

    /// A press in the viewer whose view is `root`: its pane becomes the active one, and the viewer takes the keyboard
    /// unless something in it (its text, its find bar) has it already.
    func viewerPressed(_ root: NSView) {
        guard let pane = panes.first(where: { $0.viewer?.view === root }), let viewer = pane.viewer else { return }
        activate(pane)
        if !viewer.hasKeyboard { window?.makeFirstResponder(viewer.keyboardView) }
    }

    // MARK: Commands

    /// The viewer the window's commands reach: the one with the keyboard, else the active pane's.
    var commandViewer: ViewerController? {
        if let pane = panes.first(where: { $0.viewer?.hasKeyboard == true }) { return pane.viewer }
        return activePane.viewer
    }

    /// Save File's key (⌘S unless Settings changes it): the file the active pane shows, while it has edits; the viewer
    /// with the keyboard is in that pane. False for any other key, in a pane showing a folder, and with no edits, so
    /// the key goes on as it would.
    func saveViewerKey(_ event: NSEvent) -> Bool {
        guard event.type == .keyDown, !isDialogOpen,
            let pressed = Shortcuts.fromKeyboardEvent(ContentKeyboard.shortcutEvent(event)),
            windowShortcuts.shortcuts.command(pressed: pressed) == .saveViewerFile
        else { return false }
        guard let viewer = activePane.viewer, viewer.isDirty else { return false }
        viewer.save()
        return true
    }

    /// Esc with the keyboard in a viewer: in the find bar over its source the bar closes, and the viewer stays in Edit,
    /// or open in Read; held down, it does no more than its press did (`ViewerController.escapeKey`).
    func viewerEscape(_ event: NSEvent) -> Bool {
        guard !isDialogOpen else { return false }
        return panes.contains { $0.viewer?.escapeKey(event) == true }
    }

    /// ⌘F from the menu while the viewer's text has the keyboard: the find bar over the text.
    func findInViewer() -> Bool {
        guard let viewer = commandViewer, viewer.findTakesKeyboard else { return false }
        viewer.showFind()
        return true
    }

    /// Go ▸ Go to Page…: asks for a page of the PDF, or a slide of the presentation, the pane shows, and shows it. A
    /// number it doesn't have is refused under the field.
    func goToPage() {
        guard let viewer = commandViewer, viewer.pageCount > 1, let window else { return }
        let noun = viewer.showsSlides ? "Slide" : "Page"
        let count = viewer.pageCount
        let prompt = NamePrompt(
            title: "Go to \(noun)", message: "\(noun) 1 to \(FormatLocale.count(count))", label: noun,
            submitLabel: "Go", initialName: "\((viewer.pageIndex ?? 0) + 1)", selectsAll: true)
        Task { [weak viewer] in
            await InWindowAlerts.askName(prompt, in: window) { text in
                guard let number = Int(text.trimmingCharacters(in: .whitespaces)), (1...count).contains(number) else {
                    return .refuse("Type a number from 1 to \(FormatLocale.count(count)).")
                }
                viewer?.goToPage(number - 1)
                return .close
            }
            if let viewer { window.makeFirstResponder(viewer.keyboardView) }
        }
    }

    /// Esc in the sidebar while the active pane is in the Viewer view: it gives way to the view before it, as Close
    /// Viewer does. False in any other view.
    func leaveViewerView() -> Bool {
        guard activePane.viewer != nil else { return false }
        let pane = activePane
        Task { await closeViewer(in: pane) }
        return true
    }

    /// Every viewer of the tab takes the viewer's settings and its keys as they now are.
    func viewerSettingsChanged() {
        for pane in panes {
            pane.viewer?.settings = pane.viewerSettings(preferences)
            pane.viewer?.showsNextAfterTagKey = preferences.selectNextAfterTagKey
            // Its ⋯ menu writes the keys Settings → Shortcuts has now.
            pane.viewer?.refreshChrome()
        }
    }

    /// Runs `action` once the viewer of `pane`, if it has edits, may be left.
    func afterLeavingViewer(of pane: BrowserPane?, _ action: @escaping (MainWindowController) -> Void) {
        afterLeavingViewer(of: { [weak pane] _ in pane }, action)
    }

    /// Runs `action` once the viewer of the pane `pane` names, if it has edits, may be left. The pane is named again
    /// once the question is answered, or a save waited for, as the panes may have changed meanwhile (the other pane
    /// focused, or the two swapped): a viewer with edits it names then is asked about in turn. One let go of with its
    /// edits (in no window, which says yes without asking) isn't asked again (`letGoDirty`).
    func afterLeavingViewer(
        of pane: @escaping (MainWindowController) -> BrowserPane?, _ action: @escaping (MainWindowController) -> Void,
        letGoDirty: [ViewerController] = []
    ) {
        guard let viewer = pane(self)?.viewer, viewer.isDirty, !letGoDirty.contains(where: { $0 === viewer }) else {
            action(self)
            return
        }
        Task { [weak self] in
            guard await viewer.confirmLeave(), let self else { return }
            self.afterLeavingViewer(of: pane, action, letGoDirty: viewer.isDirty ? letGoDirty + [viewer] : letGoDirty)
        }
    }

    /// Opens `path` in the text editor chosen in Settings.
    func openInTextEditor(_ path: DiskPath) {
        if refusesUnreadableNames([path]) { return }
        perform(OpenItems.editPlan([path], limit: preferences.openItemLimit))
    }

    // MARK: Saved with the tab

    /// A viewer opened, closed, or shows another file or shows it another way: the window's session is saved once what
    /// it keeps of its viewers differs, so the next launch brings back the viewers as they are, and none that was
    /// closed. Quitting doesn't save the windows again. `always`: saved even where what it keeps looks the same, as
    /// a file a pane came back on is let go of: another tab's save may have written it since this one last saved.
    func viewersChanged(always: Bool = false) {
        let now = panes.map { savedViewer(of: $0) }
        guard always || now != viewerCoordinator.keptViewers else { return }
        viewerCoordinator.keptViewers = now
        group?.saveSession()
    }

    /// What the pane keeps of its viewer in a saved tab, a workspace, Reopen Closed Tab and a pane closed with ⌘\.
    func savedViewer(of pane: BrowserPane) -> ViewerPreference? {
        // The pane's Viewer view not on screen (search results over it in a view of their own, which aren't brought
        // back): it comes back over the folder with nothing selected, going back to the view it had before.
        let panesOwn = pane.viewMode == .viewer ? ViewerPreference(path: nil, before: pane.viewToGoBackTo) : nil
        guard let viewer = pane.viewer else { return panesOwn }
        // Search results aren't brought back: nor is the Viewer view over them, whose file the folder may not list.
        if viewerOfView(in: pane) === viewer, pane.searchStore?.showsResults == true { return panesOwn }
        // Come back and not read yet (a tab in the background), or its file's row still asked of the disk: as it came
        // back. Saying nothing is selected: with no file, so it comes back saying so, following as it did.
        if viewer.path == nil, let back = pane.viewerComingBack { return back }
        // Nothing shown yet (a pane just opened, its folder not read): the pane's own, following as it does.
        guard viewer.path != nil || viewer.showsNothing else {
            return panesOwn.map { ViewerPreference(follows: viewer.follows, path: nil, before: $0.before) }
        }
        // The view it goes back to: the pane's, the view under a folder's own Viewer as much as one before ⌘6.
        return ViewerPreference(
            follows: viewer.follows, path: viewer.path, preview: viewer.showsPreview,
            editing: viewer.path != nil && viewer.isEditing, before: pane.viewToGoBackTo)
    }

    /// A pane comes back with the file it showed, read or edited as it was (`restoreViewerView`); a Viewer view that
    /// followed the other pane follows it again, showing what it selects now where the pane comes back beside another
    /// in use (`beside`, Two Panes after it was closed).
    func restoreViewer(_ saved: ViewerPreference, in pane: BrowserPane, beside list: BrowserPane? = nil) {
        // Not read yet (a tab in the background): what is saved of it meanwhile is what came back.
        let waitsForRead = !pane.firstReadFinished
        restoreViewerView(saved, in: pane)
        var followsList = false
        if saved.follows, viewerOfView(in: pane) != nil {
            link(pane, follows: true)
            // What the list selects now, nothing too, in place of the file it showed: once the pane has read its
            // folder, as its read brings back the selection it had.
            if let list {
                // Not its own file meanwhile either: a session saved before the pane is read keeps none.
                pane.viewerComingBack = nil
                pane.whenFirstReadFinished { [weak self, weak pane, weak list] _ in
                    guard let self, let pane, let list, self.panes.contains(where: { $0 === pane }),
                        self.viewerOfView(in: pane)?.follows == true
                    else { return }
                    self.showFollowed(list, in: pane)
                }
                followsList = true
            }
        }
        lookForRestoredFile(saved, in: pane, waitsForRead: waitsForRead, selectsFile: !followsList)
    }

    /// The pane saved in the Viewer view comes back in it, going back to the view it had before as it is left. One an
    /// earlier version saved as a passing look over another view (the pane's view not the Viewer) comes back with the
    /// Viewer as its view, as a look is no more. A selection carried with the tab is kept, the
    /// file leading it.
    private func restoreViewerView(_ saved: ViewerPreference, in pane: BrowserPane) {
        if pane.viewMode != .viewer {
            // Saved over another view: a folder's own Viewer, or an earlier version's look. The pane's own view is
            // the one it goes back to, whatever was saved as the view before (which may be a folder's).
            pane.keepViewerAsPanesView()
            pane.content.setMode(pane.shownViewMode)
            pane.folderViewChanged()
        } else if let before = saved.before, before != .viewer {
            pane.viewBeforeViewer = before
        }
        // Not read yet (a tab in the background): what is saved of it meanwhile is what came back.
        if !pane.firstReadFinished { pane.viewerComingBack = saved }
        // The file read or edited as it was; the files after it as the pane's own choice has them, which its saved
        // settings bring back.
        if let path = saved.path, let viewer = viewerOfView(in: pane) {
            viewer.editingWhenShown = (path, saved.editing)
            viewer.previewWhenShown = (path, saved.preview)
        }
    }

    /// The file the pane came back on is selected once it has read its folder (`restoreViewer`): by its bytes there,
    /// or, for one spelled otherwise or in another folder, once the disk has said where it is (`restoredFileLook`),
    /// what is saved of the pane meanwhile keeping it. `waitsForRead`: the pane wasn't read as it came back, so what
    /// it holds of it (`viewerComingBack`) is the file, moved with its folder or let go of since. A file an earlier
    /// version showed beside the other pane, in another folder than the pane's own, is gone to, the Viewer view
    /// staying over the other folder's own view. `selectsFile`: false where the pane follows what the other pane
    /// selects now, which it shows in place of its file.
    private func lookForRestoredFile(
        _ saved: ViewerPreference, in pane: BrowserPane, waitsForRead: Bool, selectsFile: Bool
    ) {
        let itemPath = services.directoryService.itemPath
        pane.whenFirstReadFinished { [weak self, weak pane] read in
            guard let self, let pane else { return }
            var saved = saved
            if waitsForRead {
                // Let go of before the read (the pane sent elsewhere, its folder moved or its disk ejected while its
                // tab was in the background): it isn't held again, nor its file looked for. Its file is the one a
                // move carried it to.
                guard let back = pane.viewerComingBack else { return }
                saved = back
                pane.viewerComingBack = nil
            }
            // What came back is saved as the pane has it now, unless its file is selected (which saves) or still
            // asked of the disk (which saves once answered).
            var saves = waitsForRead
            defer { if saves { self.viewersChanged(always: true) } }
            guard read, selectsFile, let path = saved.path else { return }
            // A file in another folder isn't looked for among the pane's own rows. A move that carries the pane's
            // folder before its read carries the file in it too (`viewersFollow`), so it stays in its own folder. The
            // folder as read: a tab saved under another spelling of its folder (renamed by case meanwhile) has its
            // file in the folder by that spelling, which the disk is asked to name.
            let inOwnFolder = Paths.parentDirectoryPath(path) == pane.folderPath
            // The file by its bytes, at once, as the read finishes; the disk is asked only for one spelled otherwise.
            if pane.content.listedEntry(at: path) != nil {
                saves = false
                return self.selectRestored(path, saved, in: pane)
            }
            // In its own folder, the disk is asked only for a name spelled otherwise; in another, it names the folder
            // first (one look), as that may be the pane's own saved under another spelling: then it is selected there,
            // and the folder isn't read again by the saved spelling.
            guard !inOwnFolder || path.string.utf8.contains(where: { $0 >= 0x80 }) else { return }
            // What is done while the disk is asked wins: another file chosen, the filter changed, another folder or a
            // search shown, the Viewer view left, its file edited. The folder read again changes none of it.
            let selection = pane.content.selection
            let filter = (pane.content.filter, pane.content.filterMode)
            let filters = pane.content.paneFilters
            let folder = pane.shownFolderPath
            let unchanged: @MainActor () -> Bool = { [weak self, weak pane] in
                guard !Task.isCancelled, let self, let pane, self.panes.contains(where: { $0 === pane }) else {
                    return false
                }
                return pane.content.selection == selection && pane.content.filter == filter.0
                    && pane.content.filterMode == filter.1
                    && pane.content.paneFilters == filters && pane.shownFolderPath == folder
                    && !pane.opensAnotherFolder && pane.searchRootPath == nil && pane.viewMode == .viewer
                    && self.viewerOfView(in: pane)?.isDirty != true
            }
            guard unchanged() else { return }
            // A session saved before the disk answers keeps the file the pane came back on, until the pane leaves its
            // folder or the Viewer view (`letGoOfViewerComingBack`).
            pane.viewerComingBack = saved
            saves = false
            pane.restoredFileLook?.cancel()
            pane.restoredFileLook = Task { [weak self, weak pane] in
                // In its own folder, its row; in another, the item as the disk names it (`itemPath`), none where that
                // folder can't be found.
                let found =
                    inOwnFolder
                    ? await Self.restoredFile(saved: path, in: pane?.content, itemPath: itemPath) : await itemPath(path)
                // A navigation asked for meanwhile (the folder opened again, perhaps by another spelling: a link, a
                // favorite spelled otherwise; another chosen) is waited for, from the moment it is asked, before it is
                // under way: decided once the pane has arrived, whatever its arrival selects, and once any asked for as
                // it settled has too. `unchanged` says whether it is still the folder.
                await Self.navigationsSettled { pane }
                var selected = false
                var goneTo: DiskPath?
                if let found, unchanged(), let self, let pane {
                    if inOwnFolder || found.parent == pane.shownFolderPath {
                        // The row may have gone with the folder read again.
                        if pane.content.listedEntry(at: found) != nil {
                            self.selectRestored(found, saved, in: pane)
                            selected = true
                        }
                    } else {
                        if found != path, let viewer = self.viewerOfView(in: pane) {
                            viewer.editingWhenShown = (found, saved.editing)
                            viewer.previewWhenShown = (found, saved.preview)
                        }
                        // Arrived there, the pane selects it and lets go of what it came back on
                        // (`letGoOfViewerComingBack`), which ends this look; a folder that can't be opened lets go of
                        // it below.
                        self.selectInViewerView(found, of: pane)
                        goneTo = found
                    }
                }
                if let goneTo {
                    await Self.navigationsSettled { pane }
                    selected = pane?.content.selection.paths.contains(goneTo) == true
                }
                // A session saved meanwhile is saved again, without the file when none was selected; a look called off
                // leaves what the pane came back with to the look after it.
                if !Task.isCancelled, let pane, pane.viewerComingBack == saved {
                    pane.viewerComingBack = nil
                    self?.viewersChanged(always: true)
                }
                return selected
            }
        }
    }

    /// Once the navigations asked for of the pane `pane` gives, and any asked for as they settle, have settled; at
    /// once without any, for a pane gone, or for a task cancelled. The pane is looked up each time, not held while
    /// waiting, so one let go of meanwhile ends the wait.
    private static func navigationsSettled(in pane: () -> BrowserPane?) async {
        while !Task.isCancelled, let navigating = pane().map({ $0.navigationsAsked > 0 || $0.isNavigating }), navigating
        {
            await settled { settle in
                guard let pane = pane() else { return settle() }
                pane.whenNavigationSettles(settle)
            }
        }
    }

    /// Once the action `register` is given runs (a pane's `whenNavigationSettles`, holding the pane weakly); at once
    /// if the wait is let go of unrun (the pane gone: only the action holds it) or the task is cancelled.
    private static func settled(registering register: (@escaping () -> Void) -> Void) async {
        final class Resume: @unchecked Sendable {
            private let lock = NSLock()
            private var waiting: CheckedContinuation<Void, Never>?
            init(_ continuation: CheckedContinuation<Void, Never>) { waiting = continuation }
            func now() {
                let waiting = lock.withLock {
                    defer { self.waiting = nil }
                    return self.waiting
                }
                waiting?.resume()
            }
            deinit { waiting?.resume() }
        }
        /// The wait, for a cancel to end it, without keeping it.
        final class Cancel: @unchecked Sendable {
            private let lock = NSLock()
            private weak var resume: Resume?
            private var cancelled = false
            func hold(_ resume: Resume) -> Bool {
                lock.withLock {
                    if cancelled { return false }
                    self.resume = resume
                    return true
                }
            }
            func now() {
                let resume = lock.withLock {
                    cancelled = true
                    return self.resume
                }
                resume?.now()
            }
        }
        let cancel = Cancel()
        await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                let resume = Resume(continuation)
                guard cancel.hold(resume) else { return resume.now() }
                register { resume.now() }
            }
        } onCancel: {
            cancel.now()
        }
    }

    /// The row of the file a tab saved its Viewer view on: by its bytes, or, for a path with an accent that has none
    /// (saved by a launch that spelled it otherwise, or a FAT disk holding the name the other way now), the row the
    /// disk says the saved spelling is (`itemPath`, one look: its folder's real path and its name as the folder holds
    /// it, so a link is the link, not where it leads). None when the disk names no row: a twin a disk keeps, whose
    /// saved file went, isn't taken for it.
    static func restoredFile(
        saved path: DiskPath, in content: ContentPaneController?, itemPath: (DiskPath) async -> DiskPath?
    ) async -> DiskPath? {
        guard let content else { return nil }
        if content.listedEntry(at: path) != nil { return path }
        guard path.string.utf8.contains(where: { $0 >= 0x80 }), let item = await itemPath(path) else { return nil }
        return content.listedEntry(at: item) != nil ? item : nil
    }

    /// The restored file selected, leading; saved under another spelling, shown first as its listing spells it.
    private func selectRestored(_ path: DiskPath, _ saved: ViewerPreference, in pane: BrowserPane) {
        if path != saved.path, let viewer = viewerOfView(in: pane) {
            viewer.editingWhenShown = (path, saved.editing)
            viewer.previewWhenShown = (path, saved.preview)
        }
        let content = pane.content
        guard content.selection.paths.contains(path) else {
            return content.select(paths: [path])
        }
        var selection = content.selection
        selection.leadPath = path
        content.selectionChanged(selection)
    }

    /// Browsey renamed or moved items: each pane's viewer follows its file (`ViewerController.follow`), and the
    /// Viewer view's selection its items, under their new names at once: several shown and Compare go on with them, rather
    /// than losing them until the folder read again lists them anew.
    /// An item moved out of the folder a Viewer view shows (Move To…, to the other pane) isn't followed there: it
    /// left, as one moved to the Trash leaves, the next file taking its place (`dropFromSelection`, `candidateLeft`).
    func viewersFollow(_ moves: [PathMove]) {
        for pane in panes {
            let folder = pane.shownFolderPath
            let moves =
                pane.searchRootPath != nil
                ? moves
                : moves.filter { move in
                    move.from.parent != folder || move.to.parent == folder
                }
            guard !moves.isEmpty else { continue }
            // The file it came back on, not read yet (a tab in the background), is where it is now, read or edited as
            // it was: the pane's folder moved with it keeps it (`BrowserPane.takePlace`).
            if let back = pane.viewerComingBack?.path {
                pane.viewerComingBack?.path = ExplorerTabs.followMovedPath(back, moves)
            }
            guard viewerOfView(in: pane) != nil else { continue }
            if let once = pane.viewer?.editingWhenShown {
                pane.viewer?.editingWhenShown = (ExplorerTabs.followMovedPath(once.path, moves), once.editing)
            }
            if let once = pane.viewer?.previewWhenShown {
                pane.viewer?.previewWhenShown = (ExplorerTabs.followMovedPath(once.path, moves), once.preview)
            }
            pane.viewer?.follow(moves)
            let selection = pane.content.selection
            var next = selection
            next.paths = selection.paths.map { ExplorerTabs.followMovedPath($0, moves) }
            next.anchorPath = selection.anchorPath.map { ExplorerTabs.followMovedPath($0, moves) }
            next.leadPath = selection.leadPath.map { ExplorerTabs.followMovedPath($0, moves) }
            guard next != selection else { continue }
            // The names aren't listed until the folder is read again: the Viewer waits for that read to show them.
            pane.viewerWaitsForRead = true
            pane.content.selectionChanged(next)
        }
    }
}

extension MainWindowController {
    /// Whether `viewer` shows the file at `path`, or shows nothing for nil: paths are told apart by their bytes, as
    /// two names that differ only in how an accent is spelled are two files.
    static func isShown(_ path: DiskPath?, in viewer: ViewerController) -> Bool {
        switch (path, viewer.path) {
        case (nil, nil): true
        case (let path?, let shown?): path == shown
        default: false
        }
    }
}

extension BrowseyFileSystem.EntryKind {
    /// A file, an app or another package, or a link to a file: a stop of the viewer's steps, which pass folders over.
    var isViewableFile: Bool { self == .file || self == .symlinkFile || self == .bundle }
}
