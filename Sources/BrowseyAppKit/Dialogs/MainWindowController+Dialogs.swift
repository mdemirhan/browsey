// The Go To, Move To and Extract To boxes of a tab
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations

/// What a path typed in Go To names on disk: a folder to open, or a file (or package) to reveal in its folder.
enum GoToTarget: Equatable {
    case folder(String)
    case file(folder: String, item: String)
}

enum GoToOutcome: Equatable {
    case opened
    /// The folder couldn't be read: the read's message.
    case failed(String)
    /// Another navigation replaced it.
    case superseded
}

extension MainWindowController {
    /// Where the opened folders are kept (the app's state store); a window in a test names its own.
    static var visitStore: @MainActor () -> AppStateStore? = { (NSApp.delegate as? AppDelegate)?.store }
    /// The timers of the boxes' completion requests; a test moves them by hand.
    static var dialogTimers: any TimerScheduling = TaskTimerScheduler()
    /// The system's folder picker, from a path; nil when it was cancelled.
    static var pickDirectory: @MainActor (_ defaultPath: String?, _ window: NSWindow?) async -> String? = {
        path, window in
        let choice = await SystemPickers.pickDirectory(defaultPath: path, window: window)
        return choice.canceled ? nil : choice.path
    }

    // MARK: Dialogs up

    /// The dialogs drawn over the tab's window, the one in front last.
    var dialogs: [DialogScrim] { DialogScrim.all(in: window) }
    var goToBox: GoToFolderBox? { dialogs.lazy.compactMap { $0.panel as? GoToFolderBox }.first }
    var frontAlert: AlertCard? { dialogs.last?.panel as? AlertCard }
    /// Whether a box or an alert is up: the tab's commands and keys wait.
    var isDialogOpen: Bool { !dialogs.isEmpty }

    // MARK: Command palette

    var commandPaletteBox: CommandPaletteBox? { dialogs.lazy.compactMap { $0.panel as? CommandPaletteBox }.first }

    /// Shows the command palette over the tab with `entries`; `run` is told the command chosen once the box has gone
    /// and the keyboard is back where it was. Nil when a dialog is up already.
    @discardableResult
    func presentCommandPalette(
        _ entries: [CommandPaletteEntry], recent: [String], ownKeys: [String],
        run: @escaping (CommandPaletteEntry) -> Void
    ) -> CommandPaletteBox? {
        guard let window, !isDialogOpen else { return nil }
        AppMenuPresenter.shared.close()
        let box = CommandPaletteBox(entries: entries, recent: recent, ownKeys: ownKeys)
        let scrim = DialogScrim(panel: box, placement: .sheet)
        scrim.onScrimPress = { [weak box] in box?.onClose() }
        box.onClose = { [weak scrim] in scrim?.dismiss() }
        box.onRun = { [weak scrim] entry in
            scrim?.dismiss()
            run(entry)
        }
        scrim.present(in: window)
        return box
    }

    // MARK: Paths that were typed

    /// The folder to go to at a path that was typed, by its path as the disk spells it (`DiskPath.asOnDisk`), which is
    /// how the folder on screen and the rows spell theirs: every link followed, "." and ".." and a slash at the end
    /// resolved, and each name with its accents and letter case as its folder holds it. One that isn't there keeps
    /// the spelling given, and shows its error by it; so does a path that isn't absolute. The disk is asked off the
    /// main thread.
    nonisolated static func typedPlaceAsOnDisk(_ path: String) async -> String {
        guard path.hasPrefix("/") else { return path }
        return await BlockingWork.run { access(path, F_OK) == 0 ? DiskPath(path).asOnDisk().string : path }
    }

    /// Resolves a Go To submission off the main thread. A folder row picked from Recents, Favorites, subfolders or
    /// completions always opens as a folder (even when it is a package) without trimming its name; a file completion
    /// row reveals its exact disk path without trimming. Free-form typed text anchors relative paths without collapsing
    /// ".." lexically so directory symlinks resolve on disk before ".."; a valid file, alias, file symlink or package
    /// (without a trailing "/") reveals in its containing folder, while a package with a trailing "/" opens inside it.
    nonisolated static func typedGoToTarget(
        _ submission: GoToSubmission, homePath: String, currentPath: String
    ) async -> GoToTarget {
        switch submission {
        case .row(let path, isDirectory: true):
            return .folder(await typedPlaceAsOnDisk(path.string))  // path-border
        case .row(let path, isDirectory: false):
            guard path.string.hasPrefix("/") else { return .folder(path.string) }  // path-border
            return await BlockingWork.run {
                var info = stat()
                guard stat(path.string, &info) == 0 else { return .folder(path.string) }  // path-border
                let item = path.itemAsOnDisk().string
                let parent = DiskPath(item).parent.string
                return parent == item ? .folder(item) : .file(folder: parent, item: item)
            }
        case .typed(let raw):
            let parsed = PathText2.parseTypedPath(raw)
            let anchored = GoToBoxState.anchorExact(parsed.literal, homePath: homePath, currentPath: currentPath)
            let lexical = GoToBoxState.folderPathExact(parsed.literal, homePath: homePath, currentPath: currentPath)
            let unescapedAnchored = parsed.unescapedFallback.map {
                GoToBoxState.anchorExact($0, homePath: homePath, currentPath: currentPath)
            }
            return await BlockingWork.run {
                if let target = Self.resolveExistingGoToTarget(anchored) {
                    return target
                }
                if let unescapedAnchored, Self.literalIsAbsent(anchored),
                    let target = Self.resolveExistingGoToTarget(unescapedAnchored)
                {
                    return target
                }
                let slash = UInt8(ascii: "/")
                let stripped =
                    anchored.count > 1 && anchored.utf8.last == slash ? String(anchored.dropLast()) : anchored
                return .folder(Self.resolveDestinationPath(anchored: stripped, lexical: lexical))
            }
        }
    }

    /// Whether `path` is confirmed absent on disk (`ENOENT` or `ENOTDIR`), as opposed to existing (including a broken
    /// symlink) or failing with a permission/IO error (`EACCES`, `EPERM`, etc.) that must not silently fall back to an
    /// unescaped twin.
    nonisolated static func literalIsAbsent(_ path: String) -> Bool {
        let slash = UInt8(ascii: "/")
        let trimmed = path.count > 1 && path.utf8.last == slash ? String(path.dropLast()) : path
        guard trimmed.utf8.first == slash else { return false }
        var info = stat()
        if lstat(trimmed, &info) == 0 { return false }
        let err = errno
        return err == ENOENT || err == ENOTDIR
    }

    /// Whether an empty completion result for an unquoted `literalPath` may fall back to shell-unescaped completions.
    /// Existing literal folders (even when empty or hidden-only) and existing literal parents containing a backslash
    /// keep precedence over an unescaped twin.
    nonisolated static func shouldTryUnescapedCompletions(for literalPath: String) -> Bool {
        let slash = UInt8(ascii: "/")
        guard literalPath.utf8.first == slash else { return false }
        if literalPath.utf8.last == slash {
            return literalIsAbsent(literalPath)
        }
        guard literalIsAbsent(literalPath) else { return false }
        let parent = NodePath.dirname(literalPath)
        if parent.utf8.contains(UInt8(ascii: "\\")), !literalIsAbsent(parent) {
            return false
        }
        return true
    }

    /// Resolves `anchored` on disk so symlinks before ".." follow the disk rather than collapsing lexically. Non-existent
    /// paths keep unresolved "."/".." segments verbatim via `DiskPath.asOnDisk()` so single-leaf creation still works
    /// while invalid traversals (regular file + "/..", missing intermediate + "/..", ELOOP) are never silently redirected.
    nonisolated static func resolveDestinationPath(anchored: String, lexical: String) -> String {
        guard anchored.utf8.first == UInt8(ascii: "/") else { return lexical }
        return DiskPath(anchored).asOnDisk().string
    }

    /// Resolves `anchored` on disk when `stat` succeeds; nil when nothing exists there.
    nonisolated private static func resolveExistingGoToTarget(_ anchored: String) -> GoToTarget? {
        let slash = UInt8(ascii: "/")
        let explicitFolder = anchored.count > 1 && anchored.utf8.last == slash
        let path = explicitFolder ? String(anchored.dropLast()) : anchored
        guard path.utf8.first == slash else { return nil }
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        let isDirectory = (info.st_mode & S_IFMT) == S_IFDIR
        if isDirectory {
            let real = DiskPath(path).asOnDisk().string
            if explicitFolder || real == "/" || VolumePaths.isVolumeRootPath(real) {
                return .folder(real)
            }
            let item = DiskPath(path).itemAsOnDisk().string
            let isPackage = ItemNames.isPackageFolder(named: NodePath.basename(item)) {
                SystemPackages.answer(real)
            }
            if isPackage, !DiskPath(item).hasDotSegments {
                let parent = DiskPath(item).parent.string
                return parent == item ? .folder(real) : .file(folder: parent, item: item)
            }
            return .folder(real)
        }
        if explicitFolder { return .folder(anchored) }
        let item = DiskPath(path).itemAsOnDisk().string
        if DiskPath(item).hasDotSegments { return .folder(path) }
        let parent = DiskPath(item).parent.string
        return parent == item ? .folder(item) : .file(folder: parent, item: item)
    }

    /// The folder items are sent to at a path that was typed or chosen in a panel, by its path as the disk spells
    /// it, which is how a write names what it made and how the folder on screen is known. One that isn't there yet,
    /// and may be made, is the folder it would be in as the disk spells it, with its name as typed. The disk is asked
    /// off the main thread.
    nonisolated static func typedDestinationAsOnDisk(_ path: String) async -> String {
        guard path.hasPrefix("/") else { return path }
        return await BlockingWork.run { DiskPath(path).asOnDisk().string }
    }

    // MARK: Go To

    /// `openLocationSheet` (⌘K, ⇧⌘G, the toolbar's Go To): the box opens empty over the explorer, and no pane has the
    /// keyboard while it is up.
    func openLocationSheet() {
        guard let window, !isDialogOpen else { return }
        AppMenuPresenter.shared.close()
        let box = presentGoToBox(.goTo(currentPath: shownFolderPath), in: window)
        box.onSubmit = { [weak self, weak box] submission in
            guard let self, let box else { return }
            self.submitGoTo(submission, box: box)
        }
        box.onSubmitInNewTab = { [weak self, weak box] submission in
            guard let self, let box else { return }
            self.submitGoToInNewTab(submission, box: box)
        }
    }

    /// Shows a Go To box over `window`, its places read and ranked as of now.
    @discardableResult
    func presentGoToBox(_ options: GoToBoxOptions, in window: NSWindow) -> GoToFolderBox {
        let includeFiles = options.purpose == .goTo
        let box = GoToFolderBox(
            places: placesNow(options.purpose), subfolders: subfoldersNow, options: options, timers: Self.dialogTimers,
            requestCompletions: { [weak self] input in
                await self?.pathCompletions(input, includeFiles: includeFiles)
            })
        let scrim = DialogScrim(panel: box, placement: .sheet)
        scrim.onScrimPress = { [weak box] in box?.onClose() }
        scrim.onWindowClose = { [weak box] in box?.closed() }
        box.onClose = { [weak box, weak scrim] in
            box?.closed()
            scrim?.dismiss()
        }
        box.onForget = { path in Self.visitStore()?.forgetVisitedFolder(DiskPath(path)) }  // path-border
        scrim.present(in: window)
        box.opened(in: window)
        return box
    }

    /// The folders the folder on screen lists now, as the box finds them by name: from the listing already read, so
    /// nothing is asked of the disk, and whole, as a filter of the list narrows what shows, not where to go; none over
    /// search results, whose folders are anywhere.
    private var subfoldersNow: [GoToCompletion] {
        guard searchRootPath == nil else { return [] }
        return content.listed.compactMap { entry in
            entry.kind == .directory || entry.kind == .symlinkDirectory
                ? GoToCompletion(path: entry.path, name: entry.name) : nil
        }
    }

    /// The `places` memo: the opened folders and the favorites, ranked as of now. A box choosing a folder for items
    /// also has the folders chosen before, and the other pane's folder first.
    private func placesNow(_ purpose: GoToPurpose) -> [Place] {
        let choosing = purpose == .chooseFolder
        return Places.build(
            visitedFolders: Self.visitStore()?.folders() ?? [], favoritePaths: preferences.favorites.map(\.path),
            currentPath: shownFolderPath, homePath: DiskPath.home,
            now: AppClock.now.timeIntervalSince1970 * 1000, startupDiskName: services.startupDisk.name,
            destinationFolders: choosing ? Self.visitStore()?.destinations() ?? [] : [],
            otherPanePath: choosing ? otherPane.flatMap(otherPaneDestination) : nil)
    }

    /// The typed text unwrapped from quotes when quoted, trimmed, `~` expanded, a path from "./" or "../" taken from
    /// the folder on screen, hidden items only when the tab shows them, files included only for Go To, 12 at most. For
    /// unquoted shell-escaped paths, falls back to unescaping backslashes when the literal path matches nothing.
    func pathCompletions(_ input: String, includeFiles: Bool = false) async -> [GoToCompletion]? {
        let home = DiskPath.home.string
        let current = shownFolderPath
        let parsed = PathText2.parseTypedPath(input)
        let path = PathCompletionRequests.requestPathExact(parsed.literal, homePath: home, currentPath: current)
        let hidden = includeHidden
        guard
            let answer = try? await services.directoryService.pathSuggestions(
                inputPath: path, includeHidden: hidden, includeFiles: includeFiles, preserveWhitespace: true,
                limit: InfoMetrics.suggestionLimit)
        else { return nil }
        if answer.suggestions.isEmpty, let unescaped = parsed.unescapedFallback,
            await BlockingWork.run({ Self.shouldTryUnescapedCompletions(for: path) })
        {
            let fallbackPath = PathCompletionRequests.requestPathExact(unescaped, homePath: home, currentPath: current)
            if let fallback = try? await services.directoryService.pathSuggestions(
                inputPath: fallbackPath, includeHidden: hidden, includeFiles: includeFiles, preserveWhitespace: true,
                limit: InfoMetrics.suggestionLimit),
                !fallback.suggestions.isEmpty
            {
                return fallback.suggestions.map {
                    GoToCompletion(path: $0.path, name: $0.name, isDirectory: $0.isDirectory)
                }
            }
        }
        return answer.suggestions.map {
            GoToCompletion(path: $0.path, name: $0.name, isDirectory: $0.isDirectory)
        }
    }

    /// Opens the submitted path: a chosen row preserves its exact path and folder intent, while free-form text is
    /// resolved on disk (`typedGoToTarget`). A folder opens as a Go To visit; a valid file or package (without a
    /// trailing "/") opens its containing folder, scrolls to the item and selects it. Dismissing the box or switching
    /// panes while resolving cancels the submission. The box closes only if the folder opened; otherwise it shows the
    /// read's message. An opened folder chosen from the list that is gone is forgotten; one that only couldn't be
    /// opened is kept.
    func submitGoTo(_ submission: GoToSubmission, box: GoToFolderBox) {
        let home = DiskPath.home.string
        let pane = activePane
        let currentPath = box.options.currentPath
        let submittedPath = submission.path
        // path-border
        let wasVisited = box.state.places.contains { $0.isVisited && samePath($0.path.string, submittedPath) }
        box.setError(nil)
        box.setSubmitting(true)
        Task { @MainActor [weak self, weak box, weak pane] in
            guard let self else { return }
            let target = await Self.typedGoToTarget(submission, homePath: home, currentPath: currentPath)
            guard let box, let pane, self.goToBox === box, self.activePane === pane else { return }
            let outcome: GoToOutcome
            switch target {
            case .folder(let folder):
                outcome = await self.goToFolder(folder)
            case .file(let folder, let item):
                outcome = await self.goToFile(in: folder, item: item, pane: pane)
            }
            guard self.goToBox === box, self.activePane === pane else { return }
            box.setSubmitting(false)
            switch outcome {
            case .opened:
                box.onClose()
                if case .file(_, let item) = target {
                    await self.selectGoToFile(item, in: pane)
                }
                return
            case .failed(let message): box.setError(message)
            case .superseded: break
            }
            if wasVisited { await self.forgetIfGone(submittedPath, box: box) }
        }
    }

    /// Opens the submitted folder in a new tab after this one, or the folder of the submitted file with the file
    /// selected as Go To selects it (`selectGoToFile`), resolved as `submitGoTo` resolves it. A folder that isn't there,
    /// or can't be opened, stays in the box with Go To's own error, and no tab opens: a new tab that can't read its
    /// folder would open the one above it instead. The box closes first, as a dialog up holds the tabs; at the tab
    /// limit the notice says why no tab opened.
    func submitGoToInNewTab(_ submission: GoToSubmission, box: GoToFolderBox) {
        let home = DiskPath.home.string
        let currentPath = box.options.currentPath
        let submittedPath = submission.path
        // path-border
        let wasVisited = box.state.places.contains { $0.isVisited && samePath($0.path.string, submittedPath) }
        box.setError(nil)
        box.setSubmitting(true)
        Task { @MainActor [weak self, weak box] in
            guard let self else { return }
            let target = await Self.typedGoToTarget(submission, homePath: home, currentPath: currentPath)
            let folder: String
            let item: OpenedItem
            switch target {
            case .folder(let path):
                folder = path
                item = .goToFolder
            case .file(let parent, let path):
                folder = parent
                item = .goToItem(path)
            }
            let missing = await BlockingWork.run { Self.unopenableFolderMessage(folder) }
            guard let box, self.goToBox === box else { return }
            box.setSubmitting(false)
            if let missing {
                box.setError(missing)
                if wasVisited { await self.forgetIfGone(submittedPath, box: box) }
                return
            }
            box.onClose()
            // A file made since the folder was read is listed, as `goToFile` makes sure for this tab.
            if case .goToItem(let path) = item {
                // path-border
                self.services.directoryService.cache.forgetFolderListings(
                    DiskPath(folder), changedPaths: [DiskPath(path)])
            }
            self.group?.openTab(path: folder, from: self, openedItem: item)
        }
    }

    /// What Go To says when nothing is at `path`, it isn't a folder, or it can't be opened; nil when it opens.
    nonisolated static func unopenableFolderMessage(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return ExplorerError.system(code: ENOENT, path: path).message }
        var info = stat()
        guard stat(path, &info) == 0 else { return ExplorerError.system(code: errno, path: path, call: "stat").message }
        guard (info.st_mode & S_IFMT) == S_IFDIR else { return ExplorerError.notADirectory(path).message }
        guard let folder = opendir(path) else {
            return ExplorerError.system(code: errno, path: path, call: "opendir").message
        }
        closedir(folder)
        return nil
    }

    /// An opened folder chosen from the list that is gone is forgotten: it leaves the list of the box, still up with
    /// the error (`forgetPlace`). One that only couldn't be opened is kept.
    private func forgetIfGone(_ path: String, box: GoToFolderBox) async {
        let exists = await BlockingWork.run { FileManager.default.fileExists(atPath: path) }
        guard !exists else { return }
        Self.visitStore()?.forgetVisitedFolder(DiskPath(path))  // path-border
        if goToBox === box { box.setPlaces(placesNow(box.options.purpose)) }
    }

    /// Opens the folder at `path` for Go To: the folder on screen stays when it can't be read.
    func goToFolder(_ path: String) async -> GoToOutcome {
        var failure: String?
        if await navigate(to: path, history: .push, goToFailure: { failure = $0 }) { return .opened }
        return failure.map(GoToOutcome.failed) ?? .superseded
    }

    /// Opens `folder` for Go To so `item` can be selected in it: skips reloading when `folder` is settled on screen
    /// and already lists `item` (or holds it as a folded sidecar, or it is hidden while Hidden Files is off), clearing
    /// any recoverable read error from an earlier failed Go To and asking about unsaved Viewer edits before switching
    /// files there. Otherwise refreshes or opens `folder` from disk without pushing a duplicate history step.
    private func goToFile(in folder: String, item: String, pane: BrowserPane) async -> GoToOutcome {
        let settledOnScreen =
            !pane.isNavigating && pane.searchRootPath == nil && !pane.folderLetGo && samePath(folder, pane.folderPath)
        if settledOnScreen {
            let listed = pane.content.listedEntry(at: DiskPath(item)) != nil  // path-border
            let foldedSidecar = pane.content.sidecars.picturesOf[DiskPath(item)]?.isEmpty == false
            if listed || foldedSidecar {
                if listed, let viewer = pane.viewer, viewer.isDirty,
                    viewer.path.map({ !samePath($0, item) }) ?? true
                {
                    guard await viewer.confirmLeave() else { return .superseded }
                }
                pane.content.clearReadError()
                return .opened
            }
            if !pane.includeHidden, await isHiddenItem(item) {
                pane.content.clearReadError()
                return .opened
            }
            // A visible file created since the folder was read: refresh the folder in place without pushing history.
            // path-border
            services.directoryService.cache.forgetFolderListings(DiskPath(folder), changedPaths: [DiskPath(item)])
            var failure: String?
            if await navigate(to: folder, history: .none, goToFailure: { failure = $0 }) { return .opened }
            return failure.map(GoToOutcome.failed) ?? .superseded
        }
        // path-border
        services.directoryService.cache.forgetFolderListings(DiskPath(folder), changedPaths: [DiskPath(item)])
        let sameFolder = !pane.folderLetGo && samePath(folder, pane.folderPath)
        let move: HistoryMove = sameFolder ? (pane.searchRootPath != nil ? .replace : .none) : .push
        var failure: String?
        if await navigate(to: folder, history: move, goToFailure: { failure = $0 }) { return .opened }
        return failure.map(GoToOutcome.failed) ?? .superseded
    }

    /// Selects and scrolls to `item` by exact full-path identity after Go To opened its folder, and gives the list the
    /// keyboard. When the folder doesn't list it, says why in a toast (folded sidecar, hidden item, or no longer
    /// present).
    func selectGoToFile(_ item: String, in pane: BrowserPane) async {
        guard activePane === pane else { return }
        if let row = pane.content.listedEntry(at: DiskPath(item)) {  // path-border
            pane.content.select(paths: [row.path], revealing: true)
            pane.content.focusList()
            return
        }
        let name = NodePath.basename(item)
        if let pictures = pane.content.sidecars.picturesOf[DiskPath(item)], !pictures.isEmpty {
            notifications?.toasts.push(
                .info, title: "Folded into its picture",
                message: "View \u{25B8} Sidecar Files \u{25B8} Show as Files")
        } else if !pane.includeHidden, await isHiddenItem(item) {
            guard activePane === pane else { return }
            notifications?.toasts.push(
                .info, title: "\u{201C}\(name)\u{201D} is hidden", message: hiddenFilesHint)
        } else {
            guard activePane === pane else { return }
            notifications?.toasts.push(
                .info, title: "\u{201C}\(name)\u{201D} isn\u{2019}t in this folder")
        }
        pane.content.focusList()
    }

    /// Whether the item at `path` is hidden by its name or by its Finder hidden flag on disk.
    private func isHiddenItem(_ path: String) async -> Bool {
        if ItemNames.isHidden(NodePath.basename(path)) { return true }
        return await services.directoryService.hasHiddenFlag(path: DiskPath(path))  // path-border
    }

    // MARK: Move To and Extract To

    /// `openMoveDialog`: the Move To box, on the folder shown now. The busy notice was said before it opens.
    func openMoveDialog(_ paths: [String], _ actions: WindowWriteActions) {
        guard !paths.isEmpty, let window, !isDialogOpen else { return }
        AppMenuPresenter.shared.close()
        let options = GoToBoxOptions.moveTo(paths, currentPath: shownFolderPath, browse: browseFolder(window))
        let box = presentGoToBox(options, in: window)
        box.onSubmit = { [weak self, weak box] destination in
            guard let self, let box else { return }
            self.submitChosenFolder(
                destination, box: box, actions: actions, verb: "Move",
                refusal: { Self.alreadyThere(paths, in: $0) ?? Self.insideItself(paths, folder: $0) },
                // A file's edits not saved in a Viewer view among them are asked about once the folder is chosen,
                // before a folder typed there is made.
                mayStart: { [weak self] in await self?.editsMayGo(of: paths) ?? false },
                start: { [weak self] folder in
                    guard let self else { return .cancelled }
                    return await self.startMove(paths, to: folder, actions)
                },
                started: { actions.reviewIfAsked($0, action: .moveTo) })
        }
    }

    /// The Extract To box, on the folder shown now: the archives are taken apart into the folder chosen. The busy
    /// notice was said before it opens.
    func openExtractToDialog(_ paths: [String], _ actions: WindowWriteActions) {
        guard !paths.isEmpty, let window, !isDialogOpen else { return }
        AppMenuPresenter.shared.close()
        let options = GoToBoxOptions.extractTo(paths, currentPath: shownFolderPath, browse: browseFolder(window))
        let box = presentGoToBox(options, in: window)
        box.onSubmit = { [weak self, weak box] destination in
            guard let self, let box else { return }
            self.submitChosenFolder(
                destination, box: box, actions: actions, verb: "Extract",
                start: { folder in await actions.extract(paths, into: folder, reportsRefusals: false) })
        }
    }

    /// Choose…: the system's folder picker, starting at the path typed or the exact folder last picked.
    private func browseFolder(_ window: NSWindow) -> @MainActor (GoToSubmission) async -> String? {
        let current = shownFolderPath
        let home = DiskPath.home.string
        return { [weak window] start in
            let defaultPath: String?
            switch start {
            case .row(let path, _):
                defaultPath = path.string.isEmpty ? nil : path.string  // path-border
            case .typed(let text):
                defaultPath = text.isEmpty ? nil : GoToBoxState.folderPath(text, homePath: home, currentPath: current)
            }
            return await Self.pickDirectory(defaultPath, window)
        }
    }

    /// The items go into the folder typed in a Move To or Extract To box, by its path as the disk spells it
    /// (`typedDestinationAsOnDisk`): the write is sent there and the folder remembered by that spelling. Queued or sent
    /// to the review, the box closes and the folder is remembered as a destination; cancelled, it stays as it was;
    /// refused, it says why under the field. A folder that doesn't exist yet, in one that does, is offered to be made
    /// first: the box's button says "Create and Move" (or Extract), and the next submit makes it.
    func submitChosenFolder(
        _ destination: GoToSubmission, box: GoToFolderBox, actions: WindowWriteActions, verb: String,
        refusal: @escaping @MainActor (String) -> String? = { _ in nil },
        mayStart: @escaping @MainActor () async -> Bool = { true },
        start: @escaping @MainActor (String) async -> CopyLikeOutcome,
        started: @escaping @MainActor (CopyLikeOutcome) -> Void = { _ in }
    ) {
        let home = DiskPath.home.string
        let currentPath = box.options.currentPath
        let creates = box.state.createsFolder
        let confirmedCreatePath = creates ? box.state.folderToCreate?.path : nil
        let submitted = box.state.text
        let submittedRevision = box.state.editRevision
        box.setError(nil)
        box.setSubmitting(true)
        Task { @MainActor [weak self, weak box] in
            guard let self else { return }
            let folder: String
            if let confirmed = confirmedCreatePath, !confirmed.isEmpty {
                // Revalidate the exact destination that was offered to create rather than re-probing unescaped twins.
                folder = confirmed
            } else {
                switch destination {
                case .row(let path, _):
                    folder = await Self.typedDestinationAsOnDisk(path.string)  // path-border
                case .typed(let typed):
                    let parsed = PathText2.parseTypedPath(typed)
                    let slash = UInt8(ascii: "/")
                    func stripTrailingSlash(_ s: String) -> String {
                        s.count > 1 && s.utf8.last == slash ? String(s.dropLast()) : s
                    }
                    let anchoredLiteral = stripTrailingSlash(
                        GoToBoxState.anchorExact(parsed.literal, homePath: home, currentPath: currentPath))
                    let lexicalLiteral = GoToBoxState.folderPathExact(
                        parsed.literal, homePath: home, currentPath: currentPath)
                    let anchoredFallback = parsed.unescapedFallback.map {
                        stripTrailingSlash(GoToBoxState.anchorExact($0, homePath: home, currentPath: currentPath))
                    }
                    let lexicalFallback = parsed.unescapedFallback.map {
                        GoToBoxState.folderPathExact($0, homePath: home, currentPath: currentPath)
                    }
                    folder = await BlockingWork.run {
                        if let anchoredFallback, let lexicalFallback,
                            Self.literalIsAbsent(anchoredLiteral), !Self.literalIsAbsent(anchoredFallback)
                        {
                            return Self.resolveDestinationPath(anchored: anchoredFallback, lexical: lexicalFallback)
                        }
                        return Self.resolveDestinationPath(anchored: anchoredLiteral, lexical: lexicalLiteral)
                    }
                }
            }
            let isStillActive: @MainActor () -> Bool = { [weak self, weak box] in
                guard let self, let box else { return false }
                return self.goToBox === box && box.state.editRevision == submittedRevision
            }
            var recordedFolder = folder
            let outcome = await self.sendToChosenFolder(
                folder, creates: creates, actions: actions, verb: verb, refusal: refusal, mayStart: mayStart,
                isStillActive: isStillActive,
                start: { destination in
                    recordedFolder = destination
                    return await start(destination)
                },
                offer: { [weak box] notice, targetPath in
                    box?.offerToCreate(notice: notice, for: submitted, path: targetPath, revision: submittedRevision)
                })
            guard let box else { return }
            switch outcome {
            case .queued, .review:
                Self.visitStore()?.recordDestination(DiskPath(recordedFolder))  // path-border
                box.onClose()
                started(outcome)
            case .cancelled:
                box.setSubmitting(false)
            case .blocked(let message):
                box.setSubmitting(false)
                if box.state.editRevision == submittedRevision {
                    box.setError(message)
                }
            case .error(let message):
                box.setSubmitting(false)
                box.setError(message)
            }
        }
    }

    /// The folder checked, made when that was offered, and the items started into it.
    private func sendToChosenFolder(
        _ folder: String, creates: Bool, actions: WindowWriteActions, verb: String,
        refusal: @MainActor (String) -> String?, mayStart: @MainActor () async -> Bool,
        isStillActive: @MainActor () -> Bool,
        start: @MainActor (String) async -> CopyLikeOutcome, offer: @MainActor (String, String) -> Void
    ) async -> CopyLikeOutcome {
        if folder.utf8.first != UInt8(ascii: "/") { return .blocked(message: "Choose a destination folder.") }
        if DiskPath(folder).hasDotSegments { return .blocked(message: "Destination must be an existing folder.") }
        if actions.session.isWriteLocked { return .blocked(message: WriteDialogs.busyMessage) }
        if let message = refusal(folder) { return .blocked(message: message) }
        // Before a folder is made for them: nothing is made in the Trash.
        if Paths.isInsideTrash(folder, homePath: trashHomePath) {
            return .blocked(message: "Items can\u{2019}t be \(verb == "Move" ? "moved" : "extracted") into the Trash.")
        }
        guard let refused = await TabDragDrop.destinationRefusal(folder, services.directoryService) else {
            guard isStillActive() else { return .cancelled }
            guard await mayStart(), isStillActive() else { return .cancelled }
            return await start(folder)
        }
        // A folder that isn't there, in one that is, can be made first.
        let parent = NodePath.dirname(folder)
        let isMissing = await BlockingWork.run { Self.literalIsAbsent(folder) }
        guard isMissing, !samePath(parent, folder),
            await TabDragDrop.destinationRefusal(parent, services.directoryService) == nil
        else { return .blocked(message: refused) }
        if let nameError = ItemNames.error(for: NodePath.basename(folder), preserveWhitespace: true) {
            return .blocked(message: nameError)
        }
        guard creates else {
            offer(
                "There\u{2019}s no folder \u{201C}\(NodePath.basename(folder))\u{201D} yet. "
                    + "Create and \(verb) makes it, then \(verb == "Move" ? "moves" : "extracts") the items.",
                folder)
            return .cancelled
        }
        guard isStillActive() else { return .cancelled }
        guard await mayStart(), isStillActive() else { return .cancelled }
        switch await actions.makeFolder(at: folder) {
        case .made(let made):
            guard isStillActive() else { return .cancelled }
            return await start(made)
        case .failed(let message):
            return isStillActive() ? .error(message: message) : .cancelled
        case .cancelled:
            return .cancelled
        }
    }

    /// Why a move into `folder` can't be: it is inside one of the items. Said before a folder typed there is made,
    /// which would otherwise be left behind inside the item when the move is refused. Byte for byte: a folder whose
    /// path differs from an item's only in how an accent is stored is another folder, and takes the item.
    static func insideItself(_ paths: [String], folder: String) -> String? {
        guard let item = paths.first(where: { folder.utf8.starts(with: ($0 + "/").utf8) }) else { return nil }
        return "\u{201C}\(NodePath.basename(item))\u{201D} can\u{2019}t be moved into itself."
    }

    /// Why a move into `folder` would do nothing: every item is in it already, by its path's bytes.
    static func alreadyThere(_ paths: [String], in folder: String) -> String? {
        let folder = DiskPath(folder)
        guard !paths.isEmpty, paths.allSatisfy({ DiskPath($0).parent == folder }) else { return nil }
        return paths.count == 1
            ? "\u{201C}\(NodePath.basename(paths[0]))\u{201D} is already in this folder."
            : "These items are already in this folder."
    }

    /// A move from the Move To box into a folder checked already.
    private func startMove(_ paths: [String], to destination: String, _ actions: WindowWriteActions) async
        -> CopyLikeOutcome
    {
        await actions.copyLike(
            mode: .cut, sources: paths, destination: destination, action: .moveTo, initiator: .moveDialog,
            reportsRefusals: false)
    }

    // MARK: Alerts

    /// A notice with one OK over the tab's window, its detail list under the message.
    func showNotice(title: String, message: String, detailLines: [String] = []) {
        guard let window else { return }
        InWindowAlerts.notice(title: title, message: message, detailLines: detailLines, in: window)
    }
}
