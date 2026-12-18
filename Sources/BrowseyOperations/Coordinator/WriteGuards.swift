import BrowseyFoundation
import Foundation

/// What every write is checked against, whatever the window asks: the Trash folders, the system's folders, the home
/// folder and its own folders, whole disks.
public enum WriteGuards {
    public static let trashFolderRefusal = "The Trash itself can\u{2019}t be moved, renamed or deleted."

    /// A Trash folder itself, the home folder's or another disk's.
    public static func assertNotProtectedPath(_ paths: [DiskPath], homePath: DiskPath) throws {
        for path in paths where Paths.isTrashFolder(path.resolved, homePath: homePath) {
            throw WriteCoordinatorError(trashFolderRefusal)
        }
    }

    /// Nothing is pasted, dropped, duplicated or made in the Trash. `verb` is "pasted into",
    /// "made in"…
    public static func assertNotIntoTrash(_ destinationDirectoryPath: DiskPath, verb: String, homePath: DiskPath) throws
    {
        if Paths.isInsideTrash(destinationDirectoryPath.resolved, homePath: homePath) {
            throw WriteCoordinatorError("Nothing can be \(verb) the Trash.")
        }
    }

    /// Refuses items that are in the Trash already.
    public static func assertNotAlreadyInTrash(_ paths: [DiskPath], homePath: DiskPath) throws {
        for path in paths where Paths.isInsideTrash(path.resolved, homePath: homePath) {
            throw WriteCoordinatorError("\u{201C}\(path.name)\u{201D} is already in the Trash.")
        }
    }

    /// Refuses to delete, trash, move or rename the startup disk, a folder that holds the
    /// system, the apps or everyone's files, the home folder and its own folders, or a whole disk. The same folder
    /// can be reached by other paths ("/System/Volumes/Data/Users/me" is the home folder, "/USERS" is "/Users"), so
    /// besides the path, what is on disk is compared: the item's identity, and whether it is where a disk is
    /// mounted.
    public static func assertNotSystemLocation(
        _ paths: [DiskPath], verb: String, fileSystem: any IdentityFileSystem, homePath: DiskPath
    ) throws {
        let home = homePath.resolved
        var protectedIds: Set<String>?
        for path in paths {
            if let refusal = Paths.systemLocationRefusal(path: path, verb: verb, homePath: home) {
                throw WriteCoordinatorError(refusal)
            }
            let resolved = path.resolved
            // Only folders are protected; a file or a link is never one of them.
            guard let stats = try? fileSystem.lstat(resolved), stats.isDirectory else { continue }
            let ids = protectedIds ?? identities(of: Paths.protectedPaths(homePath: home), fileSystem)
            protectedIds = ids
            if let id = identity(of: stats), ids.contains(id) {
                throw WriteCoordinatorError("\u{201C}\(resolved.name)\u{201D} can\u{2019}t be \(verb).")
            }
            // A disk is mounted here when the folder is on a different disk than its parent. The parent is followed
            // when it is a link: a folder inside a disk reached through a link isn't the disk.
            if let parent = try? fileSystem.stat(resolved.parent), let parentDev = parent.dev,
                let dev = stats.dev, parentDev != dev
            {
                throw WriteCoordinatorError(
                    "\u{201C}\(resolved.name)\u{201D} is a disk, so it can\u{2019}t be \(verb).")
            }
        }
    }

    private static func identities(of paths: [DiskPath], _ fileSystem: any IdentityFileSystem) -> Set<String> {
        Set(paths.compactMap { path in (try? fileSystem.stat(path)).flatMap(identity(of:)) })
    }

    /// The system's own folders have ids too large to compare (see `fileIdOf`).
    private static func identity(of stats: WriteServiceStats) -> String? {
        guard let dev = stats.dev, let ino = fileIdOf(stats.ino) else { return nil }
        return "\(dev):\(ino)"
    }
}
