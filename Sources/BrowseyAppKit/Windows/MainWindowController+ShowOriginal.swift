import AppKit
import BrowseyFileSystem
import BrowseyFoundation

extension MainWindowController {
    /// Show Original: the original of a symbolic link or an alias is selected in its folder and scrolled to, and the
    /// list has the keyboard. Its folder opens in the pane, as a step of Back, unless it is the folder on screen.
    /// `leavingViewer`: the link was shown in the Viewer view over search results, which goes on in the original's
    /// folder as it does in any folder gone to, and is then left there (`revealOriginal`).
    func showOriginal(of linkPath: String, leavingViewer: Bool = false) {
        AppMenuPresenter.shared.close()
        // The pane the command came from, before the link is looked up: another made active meanwhile isn't sent.
        let pane = activePane
        Task {
            guard let original = await BlockingWork.run({ Links.original(of: linkPath) }) else {
                return showOriginalMissing(linkPath)
            }
            guard pane === activePane else { return }
            revealOriginal(original, leavingViewer: leavingViewer)
        }
    }

    /// `original` selected in its folder: Show Original, and the Original row of Get Info. The original is spelled as
    /// its disk spells it (`Links.original`, `realpath`), which is how the folder on screen and its rows are known.
    /// `leavingViewer`: the Viewer view that goes on into the original's folder is left there, the original selected in
    /// the view the pane goes back to, as Show Original leaves the Viewer view first elsewhere.
    func revealOriginal(_ original: String, leavingViewer: Bool = false) {
        // A disk has no folder to be selected in: it opens.
        // The pane the command came from: another made active meanwhile isn't the one to leave its Viewer view.
        let pane = activePane
        if original == "/" || VolumePaths.isVolumeRootPath(original) {
            guard leavingViewer else { return go(to: original) }
            Task {
                guard await navigate(to: original, history: .push), pane === activePane else { return }
                _ = await closeViewer(in: pane)
            }
            return
        }
        let parent = DiskPath(original).parent.string
        let onScreen =
            searchRootPath == nil && !activePane.folderLetGo && samePath(parent, folderPath)
        guard !onScreen else {
            guard leavingViewer else { return selectOriginal(original) }
            // The search ended while the original was looked up: the Viewer view is left here, after asking about
            // edits not saved, as no folder change asked.
            Task {
                guard await closeViewer(in: pane), pane === activePane else { return }
                selectOriginal(original)
            }
            return
        }
        Task {
            guard await navigate(to: parent, history: .push), pane === activePane else { return }
            // Edits not saved were asked about as the pane went there; `closeViewer` asks only where they are still.
            if leavingViewer { guard await closeViewer(in: pane), pane === activePane else { return } }
            selectOriginal(original)
        }
    }

    private func selectOriginal(_ original: String) {
        // The row spelled exactly so; one whose name is spelled so only when no row's path is (the folder listed under
        // another spelling of its path).
        let name = NodePath.basename(original)
        guard
            let row = content.listedEntry(at: original)
                ?? content.listed.first(where: { $0.name.utf16.elementsEqual(name.utf16) })
        else {
            // Hidden while hidden items aren't shown: what is selected couldn't be seen.
            notifications?.toasts.push(
                .info, title: "The Original Is Hidden",
                message: "\u{201C}\(name)\u{201D} is hidden. View \u{25B8} Hidden Files shows it.")
            content.focusList()
            return
        }
        // A filter that leaves it out gives the whole list back, so it can be seen.
        if !content.entryPaths.contains(where: { samePath($0, row.path) }) { content.clearFilter() }
        content.select(paths: [row.path])
        content.focusList()
    }
}
