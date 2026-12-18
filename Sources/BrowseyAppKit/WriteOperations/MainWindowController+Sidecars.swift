// Which pane says whether a write carries a picture's sidecars
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

extension MainWindowController {
    /// The sidecars a write on `paths` takes with them (`ListingSidecars.carried`). For the items of each folder, the
    /// first pane that shows that folder decides: this tab's active pane, where the command came from, then its other
    /// pane, then the other windows' panes, each window's active one first (a drag whose pane is gone). A drag asks the
    /// pane it came from instead (`TabDragDrop.sidecars`). Only a pane that shows the folder in the Previews view with
    /// its sidecars folded, or in the Viewer view with the Viewer's own sidecar choice folded, carries them
    /// (`foldsSidecars`): the active pane showing it in another view or as files carries none, whatever another pane on
    /// the same folder does. Search results in the active pane decide alone, as their own choice says: folded, they
    /// carry their pictures' sidecars whatever folders they are in; as files, none. A folder no pane shows carries
    /// none.
    func sidecarsCarried(with paths: [String], onlyWhenAllGo: Bool) -> [DirectoryEntry] {
        byDecidingPane(paths) { $0.sidecarsCarried(with: $1, onlyWhenAllGo: onlyWhenAllGo) }
    }

    /// The sidecars folded into the pictures among `paths`, each with every picture it belongs to, as the pane that
    /// decides for their folder has them (`sidecarsCarried`). A sidecar among `paths` too is one of them.
    func sidecarsWithPictures(of paths: [String]) -> [(sidecar: DirectoryEntry, pictures: [DiskPath])] {
        byDecidingPane(paths) { $0.sidecarsWithPictures(of: $1) }
    }

    /// What a move of `paths` takes with them (`sidecarsCarried`), parted: the sidecars that go with them, and those a
    /// picture of theirs that stays shares, copied instead, so each keeps one (a JPEG moved away from the RAW it
    /// shares `IMG_0138.xmp` with takes a copy).
    func sidecarsCarriedByMove(_ paths: [String]) -> (moved: [String], copied: [String]) {
        let carried = sidecarsCarried(with: paths, onlyWhenAllGo: false).map(\.path)
        guard !carried.isEmpty else { return ([], []) }
        let whole = Set(sidecarsCarried(with: paths, onlyWhenAllGo: true).map(\.path))
        // path-border
        return (
            carried.filter { whole.contains($0) }.map(\.string), carried.filter { !whole.contains($0) }.map(\.string)
        )
    }

    /// `ask` of the pane that decides for each folder `paths` are in, given that folder's paths, the answers in the
    /// order the folders first come.
    private func byDecidingPane<T>(_ paths: [String], _ ask: (ContentPaneController, [String]) -> [T]) -> [T] {
        guard !paths.isEmpty else { return [] }
        // Search results in the active pane decide alone, as their own choice says, whatever folders they are in.
        if activePane.showsSearchResults {
            let results = activePane.content
            return results.foldsSidecars ? ask(results, paths) : []
        }
        let others = (NSApp.delegate as? AppDelegate)?.explorerWindows?.allTabs.filter { $0 !== self } ?? []
        let candidates =
            [activePane] + panes.filter { $0 !== activePane }
            + others.flatMap { tab in [tab.activePane] + tab.panes.filter { $0 !== tab.activePane } }
        // Only a pane that folds can carry anything: with none (Show as Files, the default), nothing is grouped, so a
        // write of thousands of items from many folders pays nothing here.
        guard candidates.contains(where: { !$0.showsSearchResults && $0.content.foldsSidecars }) else { return [] }
        let showing = candidates.filter { !$0.showsSearchResults }
        // The items by their folder, in the order given, keyed by the folder's spelling in one encoding: one pass,
        // where matching each against every folder seen took seconds for thousands of folders.
        var order: [String] = []
        var byFolder: [String: (folder: String, paths: [String])] = [:]
        for path in paths {
            let folder = NodePath.dirname(path)
            let key = folder.decomposedStringWithCanonicalMapping
            if byFolder[key] == nil {
                order.append(key)
                byFolder[key] = (folder, [])
            }
            byFolder[key]?.paths.append(path)
        }
        var answers: [T] = []
        for key in order {
            guard let (folder, inFolder) = byFolder[key],
                let pane = showing.first(where: { NameKeys.pathsMatchIgnoringEncoding($0.content.folderPath, folder) }),
                pane.content.foldsSidecars
            else { continue }
            answers += ask(pane.content, inFolder)
        }
        return answers
    }
}
