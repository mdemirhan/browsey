// Navigation, new tabs, folder children and path suggestions
import BrowseyFileSystem
import BrowseyFoundation
import Foundation

extension MainWindowController {
    /// Connects the path bar to the window: what it opens, and the folders and suggestions it asks for.
    func wirePathBar(_ pane: BrowserPane) {
        let bar = pane.content.contentShell.pathBarRow
        bar.startupDiskName = { [weak self] in self?.services.startupDisk.name ?? VolumePaths.defaultStartupDiskName }
        bar.namesChanged()
        bar.path = pane.folderPath
        // The bar acts in its own pane, which it makes the active one.
        let navigateFolder: @MainActor (String) -> Void = { [weak self, weak pane] path in
            guard let self, let pane else { return }
            self.activate(pane)
            self.navigate(to: path, target: .push)
        }
        let navigate: @MainActor (String) -> Void = { [weak self, weak pane] path in
            guard let self, let pane else { return }
            self.activate(pane)
            // In search results the bar ends with the selected result, which opens as a double-click would open it.
            if let result = self.selectedSearchResult, result.path.string == path {  // path-border
                self.open([result])
                return
            }
            self.navigate(to: path, target: .push)
        }
        bar.onNavigate = navigate
        // Highlighted suggestions carry their exact disk path and open strictly as folders.
        bar.onTypedRow = navigateFolder
        // A path typed in the bar comes from no listing: surrounding quotes are unwrapped, "~" is the home folder, a
        // path that doesn't start at the top starts where the app was started, and the folder is gone to by its path as
        // the disk spells it (with unquoted shell backslash-escape fallback only when the literal path is absent).
        // Typed path-bar submissions stay folder-only even when a search result is selected.
        bar.onTyped = { [weak bar] typed in
            let home = bar?.editor.homePath ?? ""
            let parsed = PathText2.parseTypedPath(typed)
            let cwd = FileManager.default.currentDirectoryPath
            func resolvePath(_ raw: String) -> String {
                let expanded = PathText2.expandHome(raw, homePath: home)
                return expanded.utf8.first == UInt8(ascii: "/") ? expanded : NodePath.join(cwd, expanded)
            }
            let literal = resolvePath(parsed.literal)
            let unescapedFallback = parsed.unescapedFallback.map(resolvePath)
            Task {
                let chosen: String
                if let unescapedFallback {
                    chosen = await BlockingWork.run {
                        Self.literalIsAbsent(literal) && !Self.literalIsAbsent(unescapedFallback)
                            ? unescapedFallback : literal
                    }
                } else {
                    chosen = literal
                }
                navigateFolder(await Self.typedPlaceAsOnDisk(chosen))
            }
        }
        bar.onOpenInNewTab = { [weak self] path in
            guard let self else { return }
            self.navigate(to: path, target: .newTab)
        }
        bar.onFocusContent = { [weak self, weak pane] in
            guard let self, let pane else { return }
            self.activate(pane)
            self.perform(.focusContentPane)
        }
        bar.requestFolders = { [weak self, weak pane] path in
            guard let self, let pane else { return [] }
            let hidden = pane.includeHidden
            // path-border
            let children = try await self.services.directoryService.treeChildren(
                path: DiskPath(path), includeHidden: hidden)
            return children.children.map { PathbarFolder(path: $0.path.string, name: $0.name) }  // path-border
        }
        bar.requestSuggestions = { [weak self, weak pane] input in
            guard let self, let pane else { return [] }
            let hidden = pane.includeHidden
            let answer = try? await self.services.directoryService.pathSuggestions(
                inputPath: input, includeHidden: hidden, preserveWhitespace: true, limit: InfoMetrics.suggestionLimit)
            // path-border
            return (answer?.suggestions ?? []).map { PathSuggestionRow(path: $0.path.string, name: $0.name) }
        }
        bar.editor.homePath = DiskPath.home.string
    }

    /// The selected search result while results show: the selection's lead, or else the first selected.
    private var selectedSearchResult: DirectoryEntry? {
        guard searchRootPath != nil else { return nil }
        let selected = content.selectedEntries
        let lead = content.selection.leadPath.map(DiskPath.init)
        return selected.first { $0.path == lead } ?? selected.first
    }

    /// The active pane's path bar (`BrowserPane.updatePathBar`).
    func updatePathBar() {
        activePane.updatePathBar()
    }
}
