import BrowseyFoundation
import Darwin
import Foundation

/// The folders that make up the one Trash Finder shows: the home folder's, and on each other disk this user's folder
/// in its ".Trashes". What is trashed on a disk stays on that disk, so these go and come with the disks. Only local
/// disks count: a network share has no Trash (`makeDiskHasTrash`), and reading one may stall.
public struct TrashFolders: Sendable {
    /// The home folder's Trash by its real path, which the one Trash is known by: what a folder's listing gives.
    public let homeTrash: DiskPath
    /// The same as the system spells the home folder (/tmp for /private/tmp, a link to a home elsewhere).
    private let homeAsSpelled: DiskPath
    private let uid: UInt32
    private let listMounts: @Sendable () -> [Mount]

    public init(
        homePath: DiskPath = DiskPath(NSHomeDirectory()), uid: UInt32 = getuid(),
        listMounts: @escaping @Sendable () -> [Mount] = MountTable.list
    ) {
        homeAsSpelled = homePath.appending(".Trash")
        homeTrash = (try? MountTable.realPath(homeAsSpelled)) ?? homeAsSpelled
        self.uid = uid
        self.listMounts = listMounts
    }

    /// The home folder's Trash, as `realpath` spells it.
    public var home: DiskPath { homeTrash }

    /// This user's Trash on each disk mounted now, whether the disk has made it yet or not.
    public var onOtherDisks: [DiskPath] {
        listMounts().filter(\.isLocal).map { $0.path.appending(".Trashes").appending(String(uid)) }
            .filter(isOnOtherDisk).sorted()
    }

    /// Whether `path` is this user's Trash on another disk.
    public func isOnOtherDisk(_ path: DiskPath) -> Bool {
        guard let parts = Self.parts(of: path) else { return false }
        return parts.count == 4 && isTrashes(parts) && Self.equal(parts[3], String(uid))
    }

    /// Whether `path` is inside the Trash: the home folder's, by either of its two paths, or this user's on another
    /// disk. Byte for byte, as paths are told apart.
    public func holds(_ path: DiskPath) -> Bool {
        if path.isInside(homeTrash) || path.isInside(homeAsSpelled) { return true }
        guard let parts = Self.parts(of: path) else { return false }
        return parts.count > 4 && isTrashes(parts) && Self.equal(parts[3], String(uid))
    }

    /// Whether `path` is a disk's ".Trashes", which holds one Trash per user. macOS makes it so that no one can list
    /// it, Full Disk Access or not (mode d-wx--x--t); only this user's folder in it can be read.
    func isTrashesOfDisk(_ path: DiskPath) -> Bool {
        guard let parts = Self.parts(of: path) else { return false }
        return parts.count == 3 && isTrashes(parts)
    }

    /// Whether the parts start /Volumes/<disk>/.Trashes, the disk named neither "." nor "..".
    private func isTrashes(_ parts: [Substring.UTF8View]) -> Bool {
        Self.equal(parts[0], "Volumes") && !Self.equal(parts[1], ".") && !Self.equal(parts[1], "..")
            && Self.equal(parts[2], ".Trashes")
    }

    /// The names of an absolute path, cut at each slash by bytes: a name that starts with a combining mark stays a
    /// name of its own, where cut by `Character` it would join the slash before it. Nil for a path that isn't
    /// absolute.
    private static func parts(of path: DiskPath) -> [Substring.UTF8View]? {
        let text = Substring(path.string)
        guard text.utf8.first == UInt8(ascii: "/") else { return nil }
        return text.utf8.split(separator: UInt8(ascii: "/"))
    }

    private static func equal(_ part: Substring.UTF8View, _ name: String) -> Bool {
        part.elementsEqual(name.utf8)
    }

    /// The Trash folders, which are never listed, with hidden files shown or not, as in Finder: the Trash is reached by
    /// its own row. A folder of that name anywhere else is a folder like any other. The name is looked at first, as
    /// this is asked of every item of every folder.
    func isAlwaysHidden(_ name: String, in folder: DiskPath) -> Bool {
        switch name {
        case ".Trash":
            return isHome(folder.appending(name))
        case ".Trashes":
            return isTrashesOfDisk(folder.appending(name))
        default:
            return false
        }
    }

    /// This user's Trash in the disk's ".Trashes" `path`; any other path as it is.
    func ownFolder(for path: DiskPath) -> DiskPath {
        isTrashesOfDisk(path) ? path.appending(String(uid)) : path
    }

    /// The folder that is listed for `path`: a disk's own Trash is shown as part of the one Trash, as is its ".Trashes"
    /// when its path is typed.
    func listedFolder(for path: DiskPath) -> DiskPath {
        path == homeAsSpelled || isOnOtherDisk(path) || isTrashesOfDisk(path) ? homeTrash : path
    }

    /// The folders listed along with `path`.
    public func listedWith(_ path: DiskPath) -> [DiskPath] {
        isHome(path) && !isOnOtherDisk(path) && !isTrashesOfDisk(path) ? onOtherDisks : []
    }

    /// Whether `path` is the home folder's Trash, by either of its two paths, byte for byte.
    private func isHome(_ path: DiskPath) -> Bool {
        path == homeTrash || path == homeAsSpelled
    }

    /// The disk a Trash from `onOtherDisks` is on.
    static func disk(of trash: DiskPath) -> DiskPath {
        trash.parent.parent
    }
}
