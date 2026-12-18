import BrowseyFoundation
import Foundation

/// What a tab does for an item opened from another app.
enum OpenedItem {
    /// The list gets the keyboard.
    case folder
    /// The items, of the tab's folder, are selected there, and the list gets the keyboard.
    case selecting([String])
    /// What a write made, of the tab's folder: selected there even when another tab has been shown since, as several
    /// open at once, and the list gets the keyboard when the tab is the one shown.
    case made([String])
    /// A folder Go To names in a new tab (⌘↩): the list gets the keyboard, and the visit counts as Go To's.
    case goToFolder
    /// A file Go To names in a new tab: selected there as Go To selects it, or a toast says why it isn't listed; the
    /// visit to its folder counts as Go To's.
    case goToItem(String)

    /// It shows items in their folder, rather than the folder alone: a tab or window opened for it keeps the Viewer.
    var showsAnItem: Bool {
        switch self {
        case .folder, .goToFolder: false
        case .selecting, .made, .goToItem: true
        }
    }

    /// It was picked in the Go To box.
    var isGoTo: Bool {
        switch self {
        case .goToFolder, .goToItem: true
        case .folder, .selecting, .made: false
        }
    }
}

extension MainWindowController {
    /// Carried out once the tab has read its folder. Not when another tab has been shown since, or the folder is gone or
    /// another one has opened instead (the first read then says it didn't show it).
    func showOpenedItem(_ item: OpenedItem) {
        whenFirstReadFinished { [weak self] read in
            guard let self, read else { return }
            let shown = self.group?.selected === self
            switch item {
            case .folder, .goToFolder: break
            case .selecting(let paths): if shown { self.selectOpenedItems(paths) }
            case .made(let paths): self.selectOpenedItems(paths)
            case .goToItem(let path):
                if shown { Task { await self.selectGoToFile(path, in: self.activePane) } }
            }
            if shown { self.content.focusList() }
        }
    }

    /// Each by its name in the folder opened, if not by its path: the listing gives its rows the folder's real path,
    /// which may be spelled otherwise than the one the other app sent (/private/tmp for /tmp). One item with no row
    /// (a hidden item, hidden items off) is selected all the same: the selection asks nothing of the listing, and the
    /// Info panel describes it. Of several, those with rows are. The row spelled exactly as the item comes first,
    /// where the folder holds the name with its accent spelled both ways; one spelled the other way only when no row
    /// is spelled so.
    private func selectOpenedItems(_ paths: [String]) {
        let rows = paths.compactMap { path in
            let name = NodePath.basename(path)
            return content.listedEntry(at: DiskPath(path))  // path-border
                ?? content.listed.first { $0.name.utf16.elementsEqual(name.utf16) }
                ?? content.listed.first { $0.path.string == path }
        }
        if !rows.isEmpty {
            content.select(paths: rows.map(\.path))
        } else if paths.count == 1 {
            content.selectionChanged(.single(DiskPath(paths[0])))  // path-border
        }
    }
}
