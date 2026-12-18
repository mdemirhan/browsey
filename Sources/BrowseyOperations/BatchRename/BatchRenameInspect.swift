import BrowseyFileSystem
import BrowseyFoundation
import Darwin
import Foundation

/// What the Rename sheet asks about the items it renames: their paths, and whether to read when the pictures and
/// movies among them were taken.
public struct BatchRenameInspectRequest: Equatable, Sendable {
    public var paths: [DiskPath]
    /// Whether to read when each picture or movie was taken: only the date settings that use it ask.
    public var includeDateTaken: Bool

    public init(paths: [DiskPath], includeDateTaken: Bool) {
        self.paths = paths
        self.includeDateTaken = includeDateTaken
    }
}

/// The items' dates, whether each can be renamed, every name in their folders, and whether the items are on more
/// than one disk.
public struct BatchRenameInspection: Equatable, Sendable {
    public struct Item: Equatable, Sendable {
        public var path: DiskPath
        public var createdAt: LocalDateTime?
        public var modifiedAt: LocalDateTime?
        public var takenAt: LocalDateTime?
        /// Why it can't be renamed, as a sentence; nil when it can.
        public var cannotRename: String?

        public init(
            path: DiskPath, createdAt: LocalDateTime?, modifiedAt: LocalDateTime?, takenAt: LocalDateTime?,
            cannotRename: String?
        ) {
            self.path = path
            self.createdAt = createdAt
            self.modifiedAt = modifiedAt
            self.takenAt = takenAt
            self.cannotRename = cannotRename
        }
    }

    public struct Folder: Equatable, Sendable {
        public var path: DiskPath
        /// Every name in it, hidden ones included; none when it can't be read.
        public var names: [String]
        public var caseSensitive: Bool

        public init(path: DiskPath, names: [String], caseSensitive: Bool) {
            self.path = path
            self.names = names
            self.caseSensitive = caseSensitive
        }
    }

    public var items: [Item]
    public var folders: [Folder]
    /// The items' folders are on more than one disk: a rename of several is of one disk, so none of them is renamed
    /// (`WriteCoordinator.assertOnOneDisk`).
    public var severalDisks: Bool

    public init(items: [Item], folders: [Folder], severalDisks: Bool = false) {
        self.items = items
        self.folders = folders
        self.severalDisks = severalDisks
    }
}

/// What the Rename sheet's checks need of the file system and the native module. Each
/// disk call blocks; `inspect` makes them off the caller's thread.
public struct BatchRenameInspectDeps: Sendable {
    public var lstat: @Sendable (DiskPath) throws -> WriteServiceStats
    public var readdir: @Sendable (DiskPath) throws -> [String]
    /// Whether names in the folder differ by case; nil when the disk doesn't say.
    public var isCaseSensitive: @Sendable (DiskPath) throws -> Bool?
    /// The disk the folder is on (its device), a link to the folder followed; nil when the disk doesn't say.
    public var folderDisk: @Sendable (DiskPath) throws -> Int64?
    public var getFlags: (@Sendable (DiskPath) throws -> UInt32)?
    /// Whether items in the folder can be renamed: it can be written to.
    public var canWriteFolder: @Sendable (DiskPath) throws -> Bool
    /// When each picture or movie was taken, from its own metadata, on this Mac's clock (`DatesTaken`); nil for one
    /// without, and anything else.
    public var readDatesTaken: @Sendable ([DiskPath]) async throws -> [String?]
    /// Refuses the folders that are never renamed (the startup disk, the home folder…).
    public var assertRenamable: @Sendable (DiskPath) throws -> Void
    public var homePath: DiskPath

    public init(
        lstat: @escaping @Sendable (DiskPath) throws -> WriteServiceStats,
        readdir: @escaping @Sendable (DiskPath) throws -> [String],
        isCaseSensitive: @escaping @Sendable (DiskPath) throws -> Bool?,
        folderDisk: @escaping @Sendable (DiskPath) throws -> Int64?,
        getFlags: (@Sendable (DiskPath) throws -> UInt32)?,
        canWriteFolder: @escaping @Sendable (DiskPath) throws -> Bool,
        readDatesTaken: @escaping @Sendable ([DiskPath]) async throws -> [String?],
        assertRenamable: @escaping @Sendable (DiskPath) throws -> Void, homePath: DiskPath
    ) {
        self.lstat = lstat
        self.readdir = readdir
        self.isCaseSensitive = isCaseSensitive
        self.folderDisk = folderDisk
        self.getFlags = getFlags
        self.canWriteFolder = canWriteFolder
        self.readDatesTaken = readDatesTaken
        self.assertRenamable = assertRenamable
        self.homePath = homePath
    }

    /// The disk itself. The app refuses the same folders as for a rename of
    /// one (`assertNotSystemLocation`).
    public static func native(homePath: DiskPath, assertRenamable: @escaping @Sendable (DiskPath) throws -> Void)
        -> BatchRenameInspectDeps
    {
        let disk = NativeWriteFileSystem()
        return BatchRenameInspectDeps(
            lstat: { try disk.lstat($0) }, readdir: { try disk.readdir($0) },
            isCaseSensitive: { try disk.isCaseSensitive($0) }, folderDisk: { try disk.stat($0).dev },
            getFlags: { try disk.getFlags($0) }, canWriteFolder: { access($0.string, W_OK) == 0 },
            readDatesTaken: { await DatesTaken.read($0.map(\.string)) },  // path-border
            assertRenamable: assertRenamable, homePath: homePath)
    }

    /// The app's own: the disk, refusing what the write coordinator refuses to rename.
    public static func native(homePath: DiskPath) -> BatchRenameInspectDeps {
        let disk = NativeWriteFileSystem()
        return native(homePath: homePath) { path in
            try WriteGuards.assertNotSystemLocation([path], verb: "renamed", fileSystem: disk, homePath: homePath)
        }
    }
}

public enum BatchRenameInspect {
    /// The items' dates, whether each can be renamed, every name in their folders, and whether those folders are on
    /// more than one disk.
    public static func inspect(_ request: BatchRenameInspectRequest, _ deps: BatchRenameInspectDeps) async
        -> BatchRenameInspection
    {
        let paths = request.paths.map(\.resolved)
        let datesTaken: [String?]
        if request.includeDateTaken {
            datesTaken = (try? await deps.readDatesTaken(paths)) ?? paths.map { _ in nil }
        } else {
            datesTaken = paths.map { _ in nil }
        }
        return await LocalOperations.onDisk { inspectOnDisk(paths, datesTaken, deps) }
    }

    private struct FolderLook {
        var folder: BatchRenameInspection.Folder
        /// The disk it is on; nil when it can't be read.
        var disk: Int64?
        var writable: Bool
        var locked: Bool
    }

    private static func inspectOnDisk(_ paths: [DiskPath], _ datesTaken: [String?], _ deps: BatchRenameInspectDeps)
        -> BatchRenameInspection
    {
        var seen = Set<DiskPath>()
        let folderPaths = paths.map(\.parent).filter { seen.insert($0).inserted }
        let trashPath = lowercased(deps.homePath.appending(".Trash").resolved.string)
        let folders = folderPaths.map { path in
            FolderLook(
                folder: .init(
                    path: path, names: (try? deps.readdir(path)) ?? [],
                    caseSensitive: ((try? deps.isCaseSensitive(path)) ?? nil) == true),
                disk: (try? deps.folderDisk(path)) ?? nil, writable: (try? deps.canWriteFolder(path)) ?? false,
                locked: isLocked(deps.getFlags, path))
        }
        var folderByPath: [DiskPath: FolderLook] = [:]
        for folder in folders {
            folderByPath[folder.folder.path] = folder
        }
        let items = paths.enumerated().map { index, path -> BatchRenameInspection.Item in
            let stats = try? deps.lstat(path)
            let folder = folderByPath[path.parent]
            var cannotRename: String?
            if stats == nil {
                cannotRename = "\u{201C}\(path.name)\u{201D} no longer exists."
            } else if lowercased(path.string).unicodeScalars.elementsEqual(trashPath.unicodeScalars) {
                cannotRename = "The Trash can\u{2019}t be renamed."
            } else if folder?.locked == true {
                cannotRename = lockedMessage(path.parent)
            } else if let folder, !folder.writable {
                cannotRename =
                    "You don\u{2019}t have permission to rename items in \u{201C}\(path.parent.name)\u{201D}."
            } else if isLocked(deps.getFlags, path) {
                cannotRename = lockedMessage(path)
            } else {
                do {
                    try deps.assertRenamable(path)
                } catch {
                    cannotRename = errorMessage(error)
                }
            }
            let taken = index < datesTaken.count ? datesTaken[index] : nil
            return BatchRenameInspection.Item(
                path: path, createdAt: stats.flatMap { localDateTimeOrNil($0.birthtimeMs) },
                modifiedAt: stats.flatMap { localDateTimeOrNil($0.mtimeMs) },
                takenAt: taken.flatMap { isLocalDateTime($0) ? $0 : nil }, cannotRename: cannotRename)
        }
        // A folder whose disk can't be read says nothing: its items have their own reason.
        return BatchRenameInspection(
            items: items, folders: folders.map(\.folder), severalDisks: Set(folders.compactMap(\.disk)).count > 1)
    }

    /// A date the disk doesn't really have (no birth time on some disks) is left out.
    static func localDateTimeOrNil(_ milliseconds: Double?) -> LocalDateTime? {
        guard let milliseconds, milliseconds.isFinite, milliseconds > 0 else { return nil }
        // Dates keep whole milliseconds.
        let local = BatchRename.toLocalDateTime(Date(timeIntervalSince1970: milliseconds.rounded(.down) / 1000))
        return isLocalDateTime(local) ? local : nil
    }

    /// `/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}$/u`.
    static func isLocalDateTime(_ text: String) -> Bool {
        let scalars = Array(text.unicodeScalars)
        guard scalars.count == 19 else { return false }
        for (index, scalar) in scalars.enumerated() {
            switch index {
            case 4, 7: if scalar != "-" { return false }
            case 10: if scalar != "T" { return false }
            case 13, 16: if scalar != ":" { return false }
            default: if !("0"..."9").contains(scalar) { return false }
            }
        }
        return true
    }

    private static func lowercased(_ text: String) -> String {
        text.lowercased(with: nil)
    }
}
