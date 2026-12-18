import Foundation

/// An item of a finished operation, as far as `WriteEffects` looks at it.
public protocol WrittenItem {
    var sourcePath: DiskPath? { get }
    var destinationPath: DiskPath? { get }
    var status: WriteItemEndStatus { get }
    /// In a paste that copied some items and moved others: whether this one was copied or moved. Nil when the whole
    /// write did one thing, as its action and mode say.
    var mode: ClipboardMode? { get }
}

extension WrittenItem {
    public var mode: ClipboardMode? { nil }
}

public struct WriteEffectItem: WrittenItem, Equatable, Sendable {
    public var sourcePath: DiskPath?
    public var destinationPath: DiskPath?
    public var status: WriteItemEndStatus
    public var mode: ClipboardMode?

    public init(
        sourcePath: DiskPath?, destinationPath: DiskPath?, status: WriteItemEndStatus = .completed,
        mode: ClipboardMode? = nil
    ) {
        self.sourcePath = sourcePath
        self.destinationPath = destinationPath
        self.status = status
        self.mode = mode
    }
}

/// What a finished file operation changed, for whatever was worked out from the folders it touched
/// (folder sizes). Paths are compared by their exact bytes; Swift's `==` on `String` would take NFC and NFD as equal.
public enum WriteEffects {
    private static let slash = UInt8(ascii: "/")

    /// The path's bytes up to `end`, not including it: a folder holding it, as the walks up below cut it at a slash.
    fileprivate static func path(_ bytes: [UInt8], upTo end: Int) -> DiskPath {
        DiskPath(String(decoding: bytes[..<end], as: UTF8.self))
    }

    /// Whether `folder` is the path's bytes up to `end`, compared in place: nothing is made for the path.
    fileprivate static func isFolder(_ folder: DiskPath, of bytes: [UInt8], end: Int) -> Bool {
        var text = folder.string
        return text.withUTF8 { known in
            guard known.count == end else { return false }
            guard end > 0, let knownStart = known.baseAddress else { return true }
            return bytes.withUnsafeBufferPointer { memcmp($0.baseAddress!, knownStart, end) == 0 }
        }
    }

    /// The path's bytes through `end`: the folder written with its "/" ("/a/" holds "/a/b" as "/a" does).
    fileprivate static func path(_ bytes: [UInt8], through end: Int) -> DiskPath {
        DiskPath(String(decoding: bytes[...end], as: UTF8.self))
    }

    /// What a finished operation changed: the items it moved, made, renamed or removed, the folder it
    /// wrote into, and where in the Trash the items it replaced went. Anything at, inside or around
    /// these paths may be different now. A path inside another is left out.
    public static func pathsChangedByWrite(
        targetPath: DiskPath? = nil, destinationDirectoryPath: DiskPath? = nil,
        items: [(sourcePath: DiskPath?, destinationPath: DiskPath?)], trashedPaths: [DiskPath] = []
    ) -> [DiskPath] {
        var seen = Set<DiskPath>()
        var ordered: [DiskPath] = []
        func add(_ path: DiskPath?) {
            guard let path, !path.string.isEmpty else { return }
            if seen.insert(path).inserted {
                ordered.append(path)
            }
        }
        add(targetPath)
        add(destinationDirectoryPath)
        for item in items {
            add(item.sourcePath)
            add(item.destinationPath)
        }
        for path in trashedPaths {
            add(path)
        }
        return outermostPaths(ordered, set: seen)
    }

    /// Whether a write names every item it puts in a folder (`targetPath`, or the paste's folder), so the folder sizes
    /// need not forget what was already in that folder.
    private static func namesEveryItem(_ action: WriteOperationAction) -> Bool {
        switch action {
        case .paste, .copyTo, .moveTo, .duplicate, .compress, .extract, .convertImages, .makeAlias, .makeSymbolicLink,
            .batchRename:
            true
        case .trash, .deleteImmediately, .rename, .newFolder, .newFolderWithSelection, .pasteAsFile, .newFile,
            .changePermissions, .changeTags, .undo, .redo:
            false
        }
    }

    /// Whether `item` was copied, its original left as it was: as the item says, else as the write does.
    private static func wasCopied(_ item: some WrittenItem, _ action: WriteOperationAction, cut: Bool) -> Bool {
        item.mode.map { $0 == .copy } ?? !movedItems(action, cut: cut)
    }

    /// What a finished write changed of the folder sizes: as `pathsChangedByWrite`, but a write that names every item
    /// it put in a folder, with none failed or stopped and no folder merged into one already there, doesn't forget
    /// the sizes of what was already in that folder (only that folder's own size and those above it, as holding its
    /// items), an item it copied leaves the sizes of its original as they were, and an item skipped for a conflict
    /// changed nothing. A merge changes what is inside a folder already there, which may be stored under another
    /// spelling of its name than the one the write reports; a write cut short may have left behind what it doesn't
    /// name: those forget the folder written into, whole. `cut`: a paste of what was cut.
    public static func pathsChangedForFolderSizes(
        action: WriteOperationAction, cut: Bool = false, targetPath: DiskPath?, items: [some WrittenItem],
        trashedPaths: [DiskPath], replacedPaths: [DiskPath] = [], merged: Bool = false
    ) -> [DiskPath] {
        let whole = !items.contains { $0.status == .failed || $0.status == .cancelled }
        guard namesEveryItem(action), whole, !merged else {
            return pathsChangedByWrite(
                targetPath: targetPath, items: items.map { ($0.sourcePath, $0.destinationPath) },
                trashedPaths: trashedPaths + replacedPaths)
        }
        return pathsChangedByWrite(
            items: items.filter { $0.status != .skipped }.map { item in
                (wasCopied(item, action, cut: cut) ? nil : item.sourcePath, item.destinationPath)
            },
            trashedPaths: trashedPaths + replacedPaths)
    }

    /// The old and new path of each item a Rename, or a Rename of several, gave another name in its folder, which
    /// changes no folder's total above it: when every item finished, none was copied (a sidecar), and the names are
    /// renames the folder sizes can keep (`areRenamesWithinFolders`). Nil for any other write, or when an item failed,
    /// was stopped (it may be under another name than the one it was to take) or was skipped (it may have been moved
    /// aside a while and put back).
    public static func renamesWithinFolders(action: WriteOperationAction, items: [some WrittenItem]) -> [(
        from: DiskPath, to: DiskPath
    )]? {
        guard action == .rename || action == .batchRename, !items.isEmpty else { return nil }
        var moves: [(from: DiskPath, to: DiskPath)] = []
        for item in items {
            guard item.mode != .copy, item.status == .completed, let from = item.sourcePath, !from.string.isEmpty,
                let to = item.destinationPath, !to.string.isEmpty
            else { return nil }
            // A name that didn't change moves nothing.
            if from != to {
                moves.append((from, to))
            }
        }
        return areRenamesWithinFolders(moves) ? moves : nil
    }

    /// Whether the folder sizes can keep each old path's sizes under its new one: each is two different names in one
    /// folder, spelled the same in both, neither ending in "/"; no two from one path or to one path; and no path of one
    /// inside a path of another, as where the inner one went would then depend on the order they were renamed in.
    public static func areRenamesWithinFolders(_ moves: [(from: DiskPath, to: DiskPath)]) -> Bool {
        var sources = Set<DiskPath>()
        var destinations = Set<DiskPath>()
        for move in moves {
            let from = Array(move.from.string.utf8)
            let to = Array(move.to.string.utf8)
            guard let fromEnd = from.lastIndex(of: slash), let toEnd = to.lastIndex(of: slash),
                from.last != slash, to.last != slash, move.from != move.to, from[..<fromEnd] == to[..<toEnd],
                sources.insert(move.from).inserted, destinations.insert(move.to).inserted
            else { return false }
        }
        let named = sources.union(destinations)
        return !named.contains { path in foldersHolding(Array(path.string.utf8)) { named.contains($0) } }
    }

    /// The paths not inside another of them. Each folder holding one is looked at once, so the files of
    /// one folder stop at the folder.
    private static func outermostPaths(_ ordered: [DiskPath], set paths: Set<DiskPath>) -> [DiskPath] {
        // Whether each folder looked at is one of the paths, or inside one.
        var insideOne: [DiskPath: Bool] = [:]
        func isInsideOne(_ whole: DiskPath) -> Bool {
            let path = Array(whole.string.utf8)
            var visited: [DiskPath] = []
            var inside = false
            var index = path.lastIndex(of: slash)
            while let end = index {
                // "/a/" holds "/a/b" as "/a" does, but not itself.
                if end + 1 < path.count && paths.contains(Self.path(path, through: end)) {
                    inside = true
                    break
                }
                let folder = Self.path(path, upTo: end)
                if let known = insideOne[folder] {
                    inside = known
                    break
                }
                visited.append(folder)
                if paths.contains(folder) {
                    inside = true
                    break
                }
                index = end == 0 ? nil : path[..<end].lastIndex(of: slash)
            }
            for folder in visited {
                insideOne[folder] = inside
            }
            return inside
        }
        return ordered.filter { !isInsideOne($0) }
    }

    /// Where a rename or move took an item, for a window to follow it there: only what really moved, and
    /// for a rename of several also an item put back under another name ("b 2").
    /// An item a paste copied, beside others it moved, stayed where it was.
    public static func isFollowedMove(_ item: some WrittenItem, action: WriteOperationAction) -> Bool {
        guard item.mode != .copy, let source = item.sourcePath, !source.string.isEmpty,
            let destination = item.destinationPath, !destination.string.isEmpty
        else { return false }
        return source != destination
            && (item.status == .completed || action == .batchRename)
    }

    // MARK: What a write moved or removed

    /// Whether a write gave items new paths: a rename, a move (Move To, an Undo or Redo), or a paste of what was cut.
    public static func movedItems(_ action: WriteOperationAction, cut: Bool) -> Bool {
        switch action {
        case .rename, .batchRename, .moveTo, .newFolderWithSelection, .undo, .redo: true
        case .paste, .copyTo, .duplicate, .trash, .deleteImmediately, .newFolder, .pasteAsFile, .newFile, .compress,
            .extract:
            cut
        case .convertImages, .makeAlias, .makeSymbolicLink, .changePermissions, .changeTags: false
        }
    }

    /// `movedItems`, for a write whose items say each what it did: a paste that copied some items and moved others
    /// moved some.
    public static func movedItems(_ action: WriteOperationAction, cut: Bool, items: [some WrittenItem]) -> Bool {
        movedItems(action, cut: cut) || items.contains { $0.mode == .cut }
    }

    public static func followedMoves(_ action: WriteOperationAction, items: [some WrittenItem])
        -> [(from: DiskPath, to: DiskPath)]
    {
        items.compactMap { item in
            guard isFollowedMove(item, action: action), let from = item.sourcePath, let to = item.destinationPath
            else { return nil }
            return (from, to)
        }
    }

    /// What a write removed: everything a Trash or delete was asked to remove and did, what an Undo or Redo moved to
    /// the Trash (done, and with nowhere else to be), and what a Replace removed (another item has its path now).
    public static func removedPaths(
        _ action: WriteOperationAction, items: [some WrittenItem], replacedPaths: [DiskPath]
    ) -> [DiskPath] {
        func source(_ item: some WrittenItem) -> DiskPath? {
            guard let path = item.sourcePath, !path.string.isEmpty else { return nil }
            return path
        }
        switch action {
        case .trash, .deleteImmediately:
            return items.compactMap { $0.status == .completed ? source($0) : nil }
        case .undo, .redo:
            return items.compactMap { $0.status == .completed && $0.destinationPath == nil ? source($0) : nil }
                + replacedPaths
        case .paste, .copyTo, .moveTo, .duplicate, .rename, .newFolder, .newFolderWithSelection, .pasteAsFile, .newFile,
            .batchRename, .compress, .extract, .convertImages, .makeAlias, .makeSymbolicLink, .changePermissions,
            .changeTags:
            return replacedPaths
        }
    }

    /// The items of a finished operation that windows other than its own need, out of what can be
    /// 100,000. Those windows forget or measure again the folder sizes the operation changed
    /// (`pathsChangedByWrite`, `ChangeMatcher`) and follow a moved folder in their tabs
    /// (`isFollowedMove`; the first move holding a path wins). An item is left out when neither tells it
    /// apart from the items kept before it: each of its paths is at or inside one of theirs, in a folder
    /// that holds one of theirs, and it either didn't move or a move kept before it holds it.
    public static func itemsForOtherWindows<T: WrittenItem>(
        action: WriteOperationAction, targetPath: DiskPath? = nil, items: [T]
    ) -> [T] {
        // As ChangeMatcher tells what is at or inside a change ("/a/" holds "/a/b" too).
        let changed = PathSet(withTrailingSlash: true)
        // Every folder holding a kept path (written without a trailing "/").
        var holders = Set<DiskPath>()
        // As a tab follows a move: the path moved, or what starts with it and a "/".
        let movedFrom = PathSet(withTrailingSlash: false)
        // The last folder whose every item was found covered, for sources and for destinations.
        var coveredFolders: [DiskPath?] = [nil, nil]

        func isCovered(_ path: DiskPath?, side: Int) -> Bool {
            guard let path, !path.string.isEmpty else { return true }
            let bytes = Array(path.string.utf8)
            guard let end = bytes.lastIndex(of: slash) else { return changed.isAtOrInside(path) }
            // The folder of the item before, by bytes: most of a large write's items are in one folder, and nothing
            // is made for them.
            if let known = coveredFolders[side], Self.isFolder(known, of: bytes, end: end) {
                return true
            }
            let folder = Self.path(bytes, upTo: end)
            // Both only ever become true as more items are kept.
            if holders.contains(folder) && changed.isFolderAtOrInside(folder) {
                coveredFolders[side] = folder
                return true
            }
            return changed.isAtOrInside(path) && holders.contains(folder)
        }
        func addChanged(_ path: DiskPath?) {
            guard let path, !path.string.isEmpty else { return }
            let bytes = Array(path.string.utf8)
            changed.add(path)
            // Up from its folder, until a folder already there: the ones above it are too.
            var index = bytes.lastIndex(of: slash)
            while let end = index {
                let folder = Self.path(bytes, upTo: end)
                if holders.contains(folder) {
                    break
                }
                holders.insert(folder)
                if end == 0 {
                    break
                }
                index = bytes[..<end].lastIndex(of: slash)
            }
        }

        addChanged(targetPath)
        var kept: [T] = []
        for item in items {
            let movedFromPath = isFollowedMove(item, action: action) ? item.sourcePath : nil
            if isCovered(item.sourcePath, side: 0) && isCovered(item.destinationPath, side: 1)
                && (movedFromPath.map { movedFrom.isAtOrInside($0) } ?? true)
            {
                continue
            }
            kept.append(item)
            addChanged(item.sourcePath)
            addChanged(item.destinationPath)
            if let movedFromPath {
                movedFrom.add(movedFromPath)
            }
        }
        return kept
    }

    /// Paths, and whether a path is one of them or inside one: in time for the path's length, and at
    /// once for another path in a folder already known to be inside one.
    private final class PathSet {
        let withTrailingSlash: Bool
        private var paths = Set<DiskPath>()
        // Folders found to be at or inside one of the paths; with more paths, they still are.
        private var foldersInside = Set<DiskPath>()

        init(withTrailingSlash: Bool) {
            self.withTrailingSlash = withTrailingSlash
        }

        func add(_ path: DiskPath) {
            paths.insert(path)
        }

        func isFolderAtOrInside(_ folder: DiskPath) -> Bool {
            if foldersInside.contains(folder) || paths.contains(folder)
                || (withTrailingSlash && paths.contains(DiskPath(folder.string + "/")))
            {
                foldersInside.insert(folder)
                return true
            }
            let bytes = Array(folder.string.utf8)
            guard let end = bytes.lastIndex(of: WriteEffects.slash),
                isFolderAtOrInside(WriteEffects.path(bytes, upTo: end))
            else { return false }
            foldersInside.insert(folder)
            return true
        }

        func isAtOrInside(_ path: DiskPath) -> Bool {
            if paths.contains(path) { return true }
            let bytes = Array(path.string.utf8)
            guard let end = bytes.lastIndex(of: WriteEffects.slash) else { return false }
            return isFolderAtOrInside(WriteEffects.path(bytes, upTo: end))
        }
    }

    /// Whether `path` is one of `changedPaths`, holds one (so what it holds changed), or is inside one
    /// (so it was moved, removed or replaced).
    public static func isAffectedByChange(_ path: DiskPath, changedPaths: [DiskPath]) -> Bool {
        changedPaths.contains { isSameOrInside(path, folder: $0) || isSameOrInside($0, folder: path) }
    }

    /// Inside by bytes, as `DiskPath.isInside` is, but a folder may end in "/" and "/a//b" is inside "/a": a write
    /// names its items as it was asked, not always as a listing spells them.
    fileprivate static func isSameOrInside(_ path: DiskPath, folder: DiskPath) -> Bool {
        if path == folder { return true }
        var path = path.string
        var folder = folder.string
        return path.withUTF8 { path in
            folder.withUTF8 { folder in
                let slash = UInt8(ascii: "/")
                let length = folder.count
                let endsInSlash = length > 0 && folder[length - 1] == slash
                guard path.count > length || (endsInSlash && path.count == length) else { return false }
                guard endsInSlash || path[length] == slash else { return false }
                guard length > 0, let pathStart = path.baseAddress, let folderStart = folder.baseAddress else {
                    return true
                }
                return memcmp(pathStart, folderStart, length) == 0
            }
        }
    }

    /// Calls `visit` with every folder that holds `path` by `isSameOrInside`, until it answers true: each
    /// part of the path before a "/", with and without that "/" ("/a" and "/a/" hold "/a/b"), and "" before
    /// a leading "/". Not the path itself, when it ends in "/": nothing holds itself.
    fileprivate static func foldersHolding(_ path: [UInt8], _ visit: (DiskPath) -> Bool) -> Bool {
        var from = 0
        while let index = path[from...].firstIndex(of: slash) {
            if visit(Self.path(path, upTo: index)) {
                return true
            }
            if index + 1 < path.count && visit(Self.path(path, through: index)) {
                return true
            }
            from = index + 1
        }
        return false
    }
}

/// What a set of changes touched, for asking about many paths at once (every cached folder size after
/// a write): each answer takes time in the length of the path asked about, not in the number of
/// changes, which can be tens of thousands.
public struct ChangeMatcher: Sendable {
    private let changed: Set<DiskPath>
    // Every folder holding a change, as the paths are written.
    private let holders: Set<DiskPath>

    public init(changedPaths: [DiskPath]) {
        let changed = Set(changedPaths)
        var holders = Set<DiskPath>()
        for path in changed {
            _ = WriteEffects.foldersHolding(Array(path.string.utf8)) { folder in
                holders.insert(folder)
                return false
            }
        }
        self.changed = changed
        self.holders = holders
    }

    public func holdsChange(_ path: DiskPath) -> Bool {
        holders.contains(path)
    }

    public func isAtOrInsideChange(_ path: DiskPath) -> Bool {
        changed.contains(path) || WriteEffects.foldersHolding(Array(path.string.utf8)) { changed.contains($0) }
    }

    /// Either: as `WriteEffects.isAffectedByChange`.
    public func isAffected(_ path: DiskPath) -> Bool {
        holdsChange(path) || isAtOrInsideChange(path)
    }
}
