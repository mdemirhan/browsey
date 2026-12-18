// What a finished write does to search results it acted on: what it removed, what it renamed, what it put inside
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations

/// What a write did, as search results take it. Results change only when the write acted on them: one of its items
/// was a result, or it put items into a folder found. Then what it removed or moved to another folder leaves them,
/// what it renamed is renamed in them, and what it put inside the folder searched is not added: the results say
/// they may be missing something instead. Nothing is searched again.
struct SearchAfterWrite: Equatable {
    /// What the write took away: moved to the Trash, deleted, or moved into another folder.
    var removed: [DiskPath] = []
    /// What it renamed in its own folder, a folder renamed with it taking it along.
    var renamed: [SearchResultRename] = []
    /// What it put somewhere, outside the Trash: what it copied, moved into another folder, made or brought back.
    var arrived: [DiskPath] = []
    /// The items it acted on, and the folders it put items into.
    private var items: [DiskPath] = []
    private var targets: [DiskPath] = []

    init(_ result: WriteOperationResult, homePath: String) {
        // What a write did is told as text (`WriteEffects`): each path becomes a `DiskPath` where it is taken.
        let effects = result.items.map(\.effect)
        let completed = effects.filter { $0.status == .completed }
        var renamedTo = Set<DiskPath>()
        if AfterWrite.movedItems(result) {
            // The shallowest first: a folder renamed with items inside it is known before they are, so an item
            // whose folder took it along under its new name is renamed (or stays as it is) rather than moved away.
            let moves = WriteEffects.followedMoves(result.action, items: effects)
                .sorted { $0.from.utf8.count < $1.from.utf8.count }
            var renames = SearchResultRenames()
            for move in moves {
                let (from, to) = (DiskPath(move.from), DiskPath(move.to))  // path-border
                let folder = from.parent
                let folderNow = renames.path(folder) ?? folder
                if folderNow == to.parent {
                    let rename = SearchResultRename(from: from, to: to)
                    renamed.append(rename)
                    renames.add(rename)
                    renamedTo.insert(to)
                } else {
                    removed.append(from)
                }
            }
        }
        // What a Replace removed has another item at its path now: its result stays.
        // path-border
        removed += WriteEffects.removedPaths(result.action, items: effects, replacedPaths: []).map(DiskPath.init)
        arrived = completed.compactMap { item in
            guard let text = item.destinationPath, !text.isEmpty else { return nil }
            let path = DiskPath(text)  // path-border
            guard !renamedTo.contains(path), !Paths.isInsideTrash(text, homePath: homePath) else { return nil }
            return path
        }
        // path-border
        items = effects.compactMap { $0.sourcePath.flatMap { $0.isEmpty ? nil : DiskPath($0) } }
        // path-border
        targets = completed.compactMap { $0.destinationPath.flatMap { $0.isEmpty ? nil : DiskPath($0).parent } }
        if let target = result.targetPath, !target.string.isEmpty { targets.append(target) }
    }

    /// What another app took away from a drag out of the results, or that was gone after it.
    init(draggedAway gone: [DiskPath]) {
        removed = gone
        items = gone
    }

    /// Whether the write acted on results at `paths`: one of its items is one of them, or it put items into one.
    func actsOn(_ paths: Set<DiskPath>) -> Bool {
        items.contains { paths.contains($0) } || targets.contains { paths.contains($0) }
    }

    func putsInto(_ folders: Set<DiskPath>) -> Bool {
        !folders.isEmpty && targets.contains { folders.contains($0) }
    }

    /// Whether it put something inside `rootPath`, which a search there may find.
    func addsInside(_ rootPath: DiskPath?) -> Bool {
        guard let rootPath, !rootPath.string.isEmpty else { return false }
        return arrived.contains { SearchResults.isAtOrInside($0, rootPath) }
    }
}
