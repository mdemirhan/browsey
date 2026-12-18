import Foundation

/// Where a drag comes from: the file list, search results, or Finder and other apps.
public enum DragSourceSurface: String, Sendable, Codable {
    case content, search, external
}

/// What takes a drop: a row or the background of the file list, a folder of the tree,
/// a favorite or a location, a tab.
public enum DropTargetSurface: String, Sendable, Codable {
    case content, tree, favorite, tab
}

/// What a drop does with the dragged items, and the cursor it shows.
public enum DropOperation: String, Sendable, Codable {
    case move, copy
}

/// Why a drop is refused.
public enum DropRefusal: String, Sendable, Codable {
    case blocked, empty
    case targetMissing = "target_missing"
    case invalidTarget = "invalid_target"
    case targetSelected = "target_selected"
    case samePath = "same_path"
    case alreadyInTarget = "already_in_target"
    case parentIntoChild = "parent_into_child"
}

public struct DragItem: Equatable, Sendable, Codable {
    public var path: DiskPath
    public var kind: EntryKind

    public init(path: DiskPath, kind: EntryKind) {
        self.path = path
        self.kind = kind
    }
}

/// A drag going on. The facts its drag-overs ask about are worked out once, with it.
public final class DragSession: Sendable {
    public let sourceSurface: DragSourceSurface
    public let sourceItems: [DragItem]
    public let leadPath: DiskPath
    public let leadKind: EntryKind
    public let facts: DragFacts

    public init(sourceSurface: DragSourceSurface, sourceItems: [DragItem], leadPath: DiskPath, leadKind: EntryKind) {
        self.sourceSurface = sourceSurface
        self.sourceItems = sourceItems
        self.leadPath = leadPath
        self.leadKind = leadKind
        facts = DragFacts(sourceItems)
    }
}

public struct DragFacts: Sendable {
    public let sourcePaths: [DiskPath]
    let paths: Set<DiskPath>
    /// The folders whose disks decide a move.
    public let folderPaths: [DiskPath]
    /// The folder each item is in; a NUL character stands for none (an item that is "/" itself).
    let parentPaths: Set<DiskPath>
    let parentCount: Int
    /// The folders, apps and packages among the items, which can't go into themselves.
    let containerPaths: Set<DiskPath>
    /// The disks the items are on, by their paths.
    let volumeRoots: Set<DiskPath>

    init(_ items: [DragItem]) {
        sourcePaths = items.map(\.path)
        paths = Set(sourcePaths)
        folderPaths = DragRules.sourceFolderPaths(items)
        let parents = Set(sourcePaths.map { Paths.parentDirectoryPath($0) ?? "\u{0}" })
        parentPaths = parents
        parentCount = parents.count
        containerPaths = Set(
            items.filter { $0.kind == .directory || $0.kind == .bundle }.map(\.path))
        volumeRoots = Set(sourcePaths.map(VolumePaths.volumeRootPath))
    }

    func holdsParent(_ path: DiskPath) -> Bool { parentPaths.contains(path) }
    func holds(_ path: DiskPath) -> Bool { paths.contains(path) }
}

/// Finder's rules for a drag of files.
public enum DragRules {

    /// The whole selection (in view order) when the dragged row is part of it,
    /// otherwise only the dragged row; nil when the dragged entry isn't known.
    public static func session(
        sourceSurface: DragSourceSurface, draggedPath: DiskPath, selectedPathsInViewOrder: [DiskPath],
        kindOf: (DiskPath) -> EntryKind?
    ) -> DragSession? {
        guard let leadKind = kindOf(draggedPath) else { return nil }
        let paths = selectedPathsInViewOrder.contains(draggedPath) ? selectedPathsInViewOrder : [draggedPath]
        let items = paths.compactMap { path in kindOf(path).map { DragItem(path: path, kind: $0) } }
        guard !items.isEmpty else { return nil }
        return DragSession(sourceSurface: sourceSurface, sourceItems: items, leadPath: draggedPath, leadKind: leadKind)
    }

    /// Option copies and Command moves, whatever the disks (Option-Command copies);
    /// otherwise the disks decide once they have answered, and the paths until then.
    public static func operation(
        _ facts: DragFacts, targetPath: DiskPath, option: Bool, command: Bool, onSameDisk: Bool? = nil
    ) -> DropOperation {
        if option { return .copy }
        if command { return .move }
        if let onSameDisk { return onSameDisk ? .move : .copy }
        let target = VolumePaths.volumeRootPath(targetPath)
        return facts.volumeRoots.allSatisfy { $0 == target } ? .move : .copy
    }

    /// `allowedBySource`: another app's drag that offers no move gets a copy, without a question.
    public static func allowedBySource(_ operation: DropOperation, offersMove: Bool) -> DropOperation {
        operation == .move && !offersMove ? .copy : operation
    }

    /// The folders holding the items, once each, and dragged folders themselves (never
    /// aliases): a disk's own folder is on that disk.
    public static func sourceFolderPaths(_ items: [DragItem]) -> [DiskPath] {
        var seen = Set<DiskPath>()
        var paths: [DiskPath] = []
        func add(_ path: DiskPath) {
            if seen.insert(path).inserted { paths.append(path) }
        }
        for item in items {
            let units = Array(item.path.string.utf16)
            if let slash = JSString.lastIndex(of: 0x2F, in: units), slash > 0 {
                add(DiskPath(JSString.string(units[..<slash])))
            } else {
                add("/")
            }
            if item.kind == .directory { add(item.path) }
        }
        return paths
    }

    /// Whether the items' folders and the target are all on one disk, with the ids known so far looked up by `diskId`
    /// (nil: not answered; `.some(nil)`: unreadable); nil while one is unknown or can't be read.
    public static func onSameDisk(sourceFolderPaths: [DiskPath], targetPath: DiskPath, diskId: (DiskPath) -> Int64??)
        -> Bool?
    {
        guard let targetEntry = diskId(targetPath), let target = targetEntry else { return nil }
        var same = true
        for folder in sourceFolderPaths {
            guard let entry = diskId(folder), let id = entry else { return nil }
            same = same && id == target
        }
        return same
    }

    /// Nil when the drop is allowed, else why not; the first failure in this order wins.
    public static func validate(
        session: DragSession?, blocked: Bool, targetSurface: DropTargetSurface, targetPath: DiskPath?,
        targetSupportsMove: Bool, targetIsSelected: Bool = false, operation: DropOperation = .move
    ) -> DropRefusal? {
        if blocked { return .blocked }
        guard let session, !session.sourceItems.isEmpty else { return .empty }
        guard let targetPath, !targetPath.string.isEmpty else { return .targetMissing }
        if !targetSupportsMove { return .invalidTarget }
        if targetSurface == .content, targetIsSelected { return .targetSelected }
        let facts = session.facts
        if facts.holds(targetPath) { return .samePath }
        // Moving items into their own folder does nothing; copying them there makes "name copy" duplicates.
        if operation == .move, facts.parentCount == 1, facts.holdsParent(targetPath) { return .alreadyInTarget }
        if isInsideAny(targetPath, facts.containerPaths) { return .parentIntoChild }
        return nil
    }

    /// Whether `path` is one of the folders or inside one, looked up along its own path.
    static func isInsideAny(_ path: DiskPath, _ folders: Set<DiskPath>) -> Bool {
        guard !folders.isEmpty else { return false }
        if folders.contains(path) { return true }
        var text = path.string
        return text.withUTF8 { bytes in
            // A cut before a slash is a whole character's end, so each folder up the way is whole text.
            for index in bytes.indices.dropFirst() where bytes[index] == UInt8(ascii: "/") {
                if folders.contains(DiskPath(String(decoding: bytes[..<index], as: UTF8.self))) { return true }
            }
            return false
        }
    }
}
