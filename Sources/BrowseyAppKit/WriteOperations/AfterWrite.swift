// What follows a write: the folder read again, what is selected, where the tree goes, and what left the folder
import BrowseyFoundation
import BrowseyOperations
import Foundation

/// What a window does after a write: which folder it reads again, what it selects, where the tree selection goes and
/// which branches it reads again.
enum AfterWrite {
    static func isUndoOrRedo(_ action: WriteOperationAction) -> Bool {
        action == .undo || action == .redo
    }

    /// `movedItems`: a write that gave items new paths, a rename or move, or a paste that moved what was cut.
    static func movedItems(_ result: WriteOperationResult) -> Bool {
        result.movedItems
    }

    /// The folder the items a write made are selected in: a rename's,
    /// a new folder's or file's, a zip's, what an archive gave or an Undo's is the folder of the first; a paste's is
    /// where it pasted.
    static func selectionDirectoryPath(_ result: WriteOperationResult, selectedPaths: [DiskPath]) -> DiskPath? {
        guard let first = selectedPaths.first, !first.string.isEmpty else { return nil }
        if result.action == .rename || result.action == .batchRename || result.action == .newFolder
            || result.action == .pasteAsFile || result.action == .newFile || result.action == .compress
            || result.action == .extract
            || isUndoOrRedo(result.action)
        {
            return Paths.parentDirectoryPath(first)
        }
        return result.targetPath
    }

    /// The folder on screen after a write: where a folder renamed or moved went,
    /// the folder holding one trashed or deleted. Nil with no folder on screen.
    static func refreshPath(_ result: WriteOperationResult, currentPath: DiskPath?) -> DiskPath? {
        refreshPlace(result, currentPath: currentPath).path
    }

    /// `refreshPath`, and whether it is the folder on screen itself, renamed or moved (or one it is inside), followed
    /// to its new place: the same folder still, as opposed to the folder holding one trashed or deleted.
    static func refreshPlace(_ result: WriteOperationResult, currentPath: DiskPath?) -> (
        path: DiskPath?, followsMove: Bool
    ) {
        guard let currentPath else { return (nil, false) }
        if result.action == .trash || result.action == .deleteImmediately {
            guard let impacted = deepestMatchingPath(sourcePaths(result.items), currentPath) else {
                return (currentPath, false)
            }
            return (Paths.parentDirectoryPath(impacted) ?? currentPath, false)
        }
        // An Undo may have moved the folder on screen to the Trash (a New Folder undone).
        if isUndoOrRedo(result.action), let removed = deepestMatchingPath(trashedByUndo(result), currentPath) {
            return (Paths.parentDirectoryPath(removed) ?? currentPath, false)
        }
        // A folder renamed or moved (by Move To, a drag, or Cut and Paste) is followed.
        if movedItems(result) {
            guard let impacted = deepestMatchingSourceItem(result.items, currentPath) else {
                return (currentPath, false)
            }
            return (replacePathPrefix(currentPath, impacted.source, impacted.destination), true)
        }
        return (currentPath, false)
    }

    /// Where the tree selection goes after a write; nil to leave it.
    static func treeSelectionPath(_ result: WriteOperationResult, selectedTreePath: DiskPath?) -> DiskPath? {
        guard let selected = selectedTreePath, !selected.string.isEmpty else { return nil }
        if result.action == .trash || result.action == .deleteImmediately {
            return deepestMatchingPath(sourcePaths(result.items), selected).flatMap(Paths.parentDirectoryPath)
        }
        if isUndoOrRedo(result.action), let removed = deepestMatchingPath(trashedByUndo(result), selected) {
            return Paths.parentDirectoryPath(removed)
        }
        if movedItems(result) {
            guard let impacted = deepestMatchingSourceItem(result.items, selected) else { return nil }
            return replacePathPrefix(selected, impacted.source, impacted.destination)
        }
        return nil
    }

    /// `pathsLeftByWrite`: what a write took out of the folder it was in: what it moved to the Trash or deleted, and
    /// what it moved into another folder (not what it renamed in place).
    static func pathsLeftByWrite(_ result: WriteOperationResult) -> [DiskPath] {
        var left = WriteEffects.removedPaths(
            result.action, items: result.items.map(\.effect), replacedPaths: result.replacedPaths ?? [])
        var inLeft = Set(left)
        if movedItems(result) {
            for move in WriteEffects.followedMoves(result.action, items: result.items.map(\.effect))
            where Paths.parentDirectoryPath(move.from) != Paths.parentDirectoryPath(move.to)
                && inLeft.insert(move.from).inserted
            {
                left.append(move.from)
            }
        }
        return left
    }

    /// What an Undo or Redo moved to the Trash, a Replace's aside.
    private static func trashedByUndo(_ result: WriteOperationResult) -> [DiskPath] {
        WriteEffects.removedPaths(result.action, items: result.items.map(\.effect), replacedPaths: [])
    }

    /// The parents of what a write took and made, and what it made.
    static func treeReloadPaths(_ result: WriteOperationResult) -> [DiskPath] {
        let completed = result.items.filter { $0.status == .completed }
        let sourceRoots = collapseNestedPaths(completed.compactMap { nonEmpty($0.sourcePath) })
        let destinationRoots = collapseNestedPaths(completed.compactMap { nonEmpty($0.destinationPath) })
        let parents = uniqued((sourceRoots + destinationRoots).compactMap(Paths.parentDirectoryPath))
        return uniqued(parents + destinationRoots).sorted(by: shorterFirst)
    }

    /// `path` with `sourcePrefix` replaced by `destinationPrefix` when it is that folder or inside it (compared byte
    /// for byte); any other path as it is.
    static func replacePathPrefix(_ path: DiskPath, _ sourcePrefix: DiskPath, _ destinationPrefix: DiskPath) -> DiskPath
    {
        if path == sourcePrefix { return destinationPrefix }
        guard isAtOrInside(path, sourcePrefix) else { return path }
        let rest = path.string.utf8.dropFirst(sourcePrefix.string.utf8.count)
        return DiskPath(destinationPrefix.string + String(decoding: rest, as: UTF8.self))
    }

    /// What a write made, all in one folder.
    struct Arrived: Equatable, Sendable {
        var folder: DiskPath
        var paths: [DiskPath]
    }

    /// What the write made and the folder it is in, when it made something; nil for a write with nothing to select.
    static func arrived(_ result: WriteOperationResult) -> Arrived? {
        let made = result.items.compactMap { $0.status == .completed ? $0.destinationPath : nil }
        guard !made.isEmpty, let folder = selectionDirectoryPath(result, selectedPaths: made) else {
            return nil
        }
        return Arrived(folder: folder, paths: made)
    }

    /// What a write took and made, as a pane that didn't start it asks: whether its folder was touched.
    struct Touched: Equatable, Sendable {
        var targetPath: DiskPath?
        var items: [WriteEffectItem]
        /// What a Replace put aside, and where.
        var aside: [DiskPath]

        /// Whether a pane on `folder` may show something else after the write: an item was in it or went into it,
        /// whether or not it got there, or the folder is one of the items or inside one.
        func mayShow(in folder: DiskPath) -> Bool {
            func touches(_ path: DiskPath?) -> Bool {
                guard let path, !path.string.isEmpty else { return false }
                return Paths.parentDirectoryPath(path) == folder || AfterWrite.isAtOrInside(folder, path)
            }
            if let targetPath, targetPath == folder { return true }
            return items.contains { touches($0.sourcePath) || touches($0.destinationPath) }
                || aside.contains(where: touches)
        }
    }

    /// What `result` took and made. Nil for a write whose items don't say all it touched: one that moved items to
    /// the Trash, and an Undo or Redo.
    static func touched(_ result: WriteOperationResult) -> Touched? {
        if result.action == .trash || isUndoOrRedo(result.action) { return nil }
        return Touched(
            targetPath: result.targetPath, items: result.items.map(\.effect),
            aside: (result.replacedPaths ?? []) + (result.trashedPaths ?? []))
    }

    /// The selection a write leaves: the items it made or moved, when they are in the
    /// folder on screen, nothing is searched, and the person didn't pick something else meanwhile.
    ///
    /// The folder the write names is spelled as the rows it was started on, which is how the folder on screen is
    /// spelled too: the write respells only the names it made (`MadeNames`; HFS+ stores an accent decomposed), never
    /// their folder. One spelled only otherwise, its accents encoded another way, may be the folder on screen or a twin
    /// on a disk that keeps both: what it made is handed on, and the pane asks the disk which (`writeEndShown`).
    static func selection(
        _ result: WriteOperationResult, currentPath: DiskPath?, isSearching: Bool, selectionChanged: Bool
    ) -> [DiskPath]? {
        guard let currentPath else { return nil }
        // New Folder with Selection selects the folder it made, not what went into it.
        if result.action == .newFolderWithSelection {
            guard !isSearching, !selectionChanged, result.status == .completed || result.status == .partial,
                let folder = nonEmpty(result.targetPath),
                let parent = Paths.parentDirectoryPath(folder), mayBeShown(in: currentPath, parent)
            else { return nil }
            return [folder]
        }
        let made = result.items.compactMap { $0.status == .completed ? $0.destinationPath : nil }
        guard !isSearching, let folder = selectionDirectoryPath(result, selectedPaths: made),
            mayBeShown(in: currentPath, folder), !selectionChanged, !made.isEmpty
        else { return nil }
        return made
    }

    /// Whether `folder` is the folder on screen, or spelled only otherwise, which the disk is asked about.
    private static func mayBeShown(in currentPath: DiskPath, _ folder: DiskPath) -> Bool {
        folder == currentPath || NameKeys.pathsMatchIgnoringEncoding(folder, currentPath)
    }

    /// Whether `path` is `folder` or starts with it and a "/", byte for byte: "/" holds only itself. Asked of every
    /// item's source and destination as a write ends, on the main thread, so it reads the bytes in place.
    static func isAtOrInside(_ path: DiskPath, _ folder: DiskPath) -> Bool {
        if path == folder { return true }
        var path = path.string
        var folder = folder.string
        return path.withUTF8 { path in
            folder.withUTF8 { folder in
                guard path.count > folder.count, path[folder.count] == UInt8(ascii: "/") else { return false }
                guard let start = folder.baseAddress, !folder.isEmpty else { return true }
                return memcmp(path.baseAddress!, start, folder.count) == 0
            }
        }
    }

    private static func sourcePaths(_ items: [WriteOperationItem]) -> [DiskPath] {
        items.compactMap { nonEmpty($0.sourcePath) }
    }

    private static func deepestMatchingPath(_ paths: [DiskPath], _ currentPath: DiskPath) -> DiskPath? {
        paths.filter { isAtOrInside(currentPath, $0) }.max { $0.string.utf8.count < $1.string.utf8.count }
    }

    private static func deepestMatchingSourceItem(_ items: [WriteOperationItem], _ currentPath: DiskPath)
        -> (source: DiskPath, destination: DiskPath)?
    {
        items.compactMap { item -> (source: DiskPath, destination: DiskPath)? in
            guard let source = nonEmpty(item.sourcePath), let destination = nonEmpty(item.destinationPath),
                isAtOrInside(currentPath, source)
            else { return nil }
            return (source, destination)
        }
        .max { $0.source.string.utf8.count < $1.source.string.utf8.count }
    }

    /// The paths with no other of them above them, shorter first. A path is looked up by each folder above it, so
    /// the cost grows with the paths times their depth, not with the square of their number.
    private static func collapseNestedPaths(_ paths: [DiskPath]) -> [DiskPath] {
        var roots: [DiskPath] = []
        var rootKeys = Set<DiskPath>()
        for path in uniqued(paths).sorted(by: shorterFirst) where !hasAncestor(path, in: rootKeys) {
            roots.append(path)
            rootKeys.insert(path)
        }
        return roots
    }

    /// Whether a folder above `path` is in `keys`: each start of it that ends before a "/", the leading one aside,
    /// as `isAtOrInside` takes a folder to hold what starts with it and a "/".
    private static func hasAncestor(_ path: DiskPath, in keys: Set<DiskPath>) -> Bool {
        let bytes = Array(path.string.utf8)
        var index = bytes.count - 1
        while index > 0 {
            if bytes[index] == UInt8(ascii: "/"),
                keys.contains(DiskPath(String(decoding: bytes[..<index], as: UTF8.self)))
            {
                return true
            }
            index -= 1
        }
        return false
    }

    /// Each path once, at its first place; paths are the same only when spelled the same, NFC and NFD apart.
    private static func uniqued(_ paths: [DiskPath]) -> [DiskPath] {
        var seen = Set<DiskPath>()
        return paths.filter { seen.insert($0).inserted }
    }

    /// Shorter first; of the same length, in the current locale's order.
    private static func shorterFirst(_ left: DiskPath, _ right: DiskPath) -> Bool {
        let leftCount = left.string.utf16.count
        let rightCount = right.string.utf16.count
        if leftCount != rightCount { return leftCount < rightCount }
        return left.string.compare(right.string, options: [], range: nil, locale: .current) == .orderedAscending
    }

    private static func nonEmpty(_ path: DiskPath?) -> DiskPath? {
        guard let path, !path.string.isEmpty else { return nil }
        return path
    }
}
