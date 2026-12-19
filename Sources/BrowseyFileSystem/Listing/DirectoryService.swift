import BrowseyFoundation
import Foundation

/// Reading folders: snapshot listing with sort and folders-first, tree children, item details, path
/// suggestions and resolve, with the response cache the windows' behavior depends on.
///
/// Folders are read in one call each (getattrlistbulk) and sorted off the main thread. Requests run side by side and
/// share nothing but the cache, so a folder whose read stalls (a network share that stopped answering) holds up only
/// those asking for it, not every window. Each request reads the disk in one piece of `BlockingWork`, out of Swift's
/// shared pool, so however many reads a disk holds, the app's other tasks still run. Item details, which the window
/// asks for as rows scroll into view, run at a lower priority and never hold up a listing.
public final class DirectoryService: Sendable {
    private let fileSystem: any ExplorerFileSystem
    private let kinds: KindLabeler
    private let trash: TrashFolders
    private let order: NameOrder
    /// Shared with the folder watch, which tells it what changed outside the app.
    public let cache: ResponseCache

    public init(
        fileSystem: any ExplorerFileSystem = NativeFileSystem(), cache: ResponseCache = ResponseCache(),
        kinds: KindLabeler = .system, trash: TrashFolders = TrashFolders(), order: NameOrder = .current
    ) {
        self.fileSystem = fileSystem
        self.cache = cache
        self.kinds = kinds
        self.trash = trash
        self.order = order
    }

    /// The children of a folder that are folders (or links to folders), by name.
    @concurrent
    public func treeChildren(path: DiskPath, includeHidden: Bool = false) async throws -> TreeChildren {
        let fileSystem = fileSystem
        let trash = trash
        let order = order
        return try await cache.treeChildren(TreeKey(path: path, includeHidden: includeHidden)) {
            try await BlockingWork.run {
                try ExplorerListing.treeChildren(
                    path: path, includeHidden: includeHidden, trash: trash, fileSystem, order: order)
            }
        }
    }

    /// The Trash is listed as Finder shows it, with what is in the Trash of every disk, and a disk's own Trash is the
    /// same folder by another name, as is its ".Trashes". Without Full Disk Access, when only the home folder's is
    /// refused, a disk's own Trash can still be opened as itself.
    @concurrent
    public func snapshot(
        path: DiskPath, includeHidden: Bool = false, sortBy: DirectorySortKey = .name,
        sortDirection: SortDirection = .ascending, foldersFirst: Bool = true, groupRead: DirectoryGroupRead = .none,
        tagNames: Bool = false
    ) async throws -> DirectorySnapshot {
        let listed = trash.listedFolder(for: path)
        func read(_ path: DiskPath, alsoListing: [DiskPath]) async throws -> DirectorySnapshot {
            let fileSystem = fileSystem
            let kinds = kinds
            let trash = trash
            let order = order
            // Date Taken is read in the zone of the moment, named in the key so another zone's listing never answers.
            let zone = TimeZone.current
            let key = ListingKey(
                path: path, includeHidden: includeHidden, sortBy: sortBy, sortDirection: sortDirection,
                foldersFirst: foldersFirst, groupRead: groupRead, tagNames: tagNames,
                timeZoneID: ExplorerListing.readsDateTaken(sortBy: sortBy, groupRead: groupRead) ? zone.identifier : nil
            )
            return try await cache.directorySnapshot(key) {
                try await BlockingWork.run {
                    try ExplorerListing.snapshot(
                        path: path, includeHidden: includeHidden, sortBy: sortBy, sortDirection: sortDirection,
                        foldersFirst: foldersFirst, groupRead: groupRead, tagNames: tagNames,
                        alsoListing: alsoListing, trash: trash, fileSystem, kinds: kinds, order: order, timeZone: zone)
                }
            }
        }
        do {
            return try await read(listed, alsoListing: trash.listedWith(listed))
        } catch  where listed != path {
            return try await read(trash.ownFolder(for: path), alsoListing: [])
        }
    }

    /// The value of `field` for each of `paths`, in their order, read off the main thread: what search results
    /// ordered or grouped by that field need, and nothing more.
    @concurrent
    public func values(of paths: [DiskPath], field: ItemValueField) async -> [ItemValue] {
        let fileSystem = fileSystem
        let kinds = kinds
        return await BlockingWork.runUnlessCancelled(qos: .utility) {
            ExplorerListing.values(paths, field: field, fileSystem, kinds: kinds)
        } ?? []
    }

    /// Reads a filter-bar date field the folder's listing didn't give for `paths` off the main thread, honouring
    /// `cancel` mid-run.
    @concurrent
    public func filterDates(
        for paths: [DiskPath], field: DateFilterField, timeZone: TimeZone, cancel: ReadCancel
    ) async -> [Int64?]? {
        let fileSystem = fileSystem
        return await BlockingWork.runUnlessCancelled(qos: .utility) {
            ExplorerListing.filterDates(paths, field: field, timeZone: timeZone, cancel: cancel, fileSystem)
        } ?? nil
    }

    /// Details of items in one folder, in the order asked; a folder's size is deferred. The folder is named as
    /// asked, not resolved, and only the items not kept are checked to be in it. `listedAdded` has the Date Added the
    /// folder read gave each item that came from a listing (`DirectoryEntry.addedMs`), which is shown as it is; an
    /// item not in it is asked for its own. `listedKinds` has what the folder read made of each (`DirectoryEntry.kind`),
    /// so no folder is asked again whether it is a package.
    @concurrent
    public func metadata(
        directoryPath: DiskPath, paths: [DiskPath], listedAdded: [DiskPath: Int64?] = [:],
        listedKinds: [DiskPath: EntryKind] = [:]
    ) async throws -> MetadataBatch {
        let fileSystem = fileSystem
        let kinds = kinds
        let kept = try await cache.metadata(for: paths) { missing in
            let loaded = try await BlockingWork.runUnlessCancelled(qos: .utility) {
                try ExplorerListing.metadataBatch(
                    directoryPath: directoryPath, paths: missing, listedAdded: listedAdded,
                    listedKinds: listedKinds,
                    fileSystem, kinds: kinds
                ).items
            }
            guard let loaded else { throw CancellationError() }
            return loaded
        }
        // Details kept from a moment ago hold the Date Added they were read with: a row shows the one its listing
        // gives now, the one it is sorted by, also when the file was replaced since.
        let items =
            listedAdded.isEmpty
            ? kept
            : kept.map { item in
                guard let listed = listedAdded[item.path] else { return item }
                var item = item
                item.addedAt = listed.flatMap(FileTime.date(milliseconds:))
                return item
            }
        return MetadataBatch(directoryPath: directoryPath, items: items)
    }

    /// Where the item at `path` really is, as a listing would give its path (links followed, every part named as
    /// its folder holds it); nil when nothing is there. For telling whether a path saved under another spelling
    /// names a folder just listed.
    @concurrent
    public func realPath(_ path: DiskPath) async -> DiskPath? {
        let fileSystem = fileSystem
        return await BlockingWork.run { try? fileSystem.realpath(path) }
    }

    /// `realPath`, nil where the item at `path` is itself a link (`lstat`, the last part not followed): for a path
    /// saved under another spelling of a folder, which a link named as the folder's twin would lead to as well.
    @concurrent
    public func realPathUnlessLink(_ path: DiskPath) async -> DiskPath? {
        let fileSystem = fileSystem
        return await BlockingWork.run { () -> DiskPath? in
            guard (try? fileSystem.lstat(path))?.isSymbolicLink != true else { return nil }
            return try? fileSystem.realpath(path)
        }
    }

    /// The item at `path` named as a listing of its folder names it, a link at the end not followed (as
    /// `DiskPath.itemAsOnDisk()` asks): its folder's real path (`realPath`), then its own name as that folder holds
    /// it, or as given where the disk names none (no such item, or a file where the folder would be). nil when the
    /// folder's path can't be resolved: nothing there, a link that leads nowhere, or a folder on the way that can't be
    /// read. nil too when the task is cancelled before the disk is asked.
    @concurrent
    public func itemPath(_ path: DiskPath) async -> DiskPath? {
        let fileSystem = fileSystem
        // Not begun for a look no longer wanted, so it holds no place in the lane.
        return await BlockingWork.runUnlessCancelled { () -> DiskPath? in
            guard let folder = try? fileSystem.realpath(path.parent) else { return nil }
            return folder.appending(path.name).namedAsOnDisk()
        } ?? nil
    }

    /// Whether the item itself has the flag that hides it, for telling a hidden folder from its path alone.
    @concurrent
    public func hasHiddenFlag(path: DiskPath) async -> Bool {
        let fileSystem = fileSystem
        return await BlockingWork.run { (try? fileSystem.lstat(path))?.hasHiddenFlag == true }
    }

    @concurrent
    public func itemProperties(
        path: DiskPath, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) async -> ItemProperties {
        let fileSystem = fileSystem
        let kinds = kinds
        return await BlockingWork.run {
            ExplorerListing.itemProperties(path: path, fileSystem, kinds: kinds, startupDiskName: startupDiskName)
        }
    }

    @concurrent
    public func pathSuggestions(
        inputPath: String, includeHidden: Bool = false, includeFiles: Bool = false, preserveWhitespace: Bool = false,
        limit: Int = 12
    ) async throws -> PathSuggestions {
        let fileSystem = fileSystem
        let trash = trash
        let order = order
        let suggestions = try await BlockingWork.runUnlessCancelled {
            try ExplorerListing.pathSuggestions(
                inputPath: inputPath, includeHidden: includeHidden, includeFiles: includeFiles,
                preserveWhitespace: preserveWhitespace, limit: limit, trash: trash, fileSystem, order: order)
        }
        guard let suggestions else { throw CancellationError() }
        return suggestions
    }
}
