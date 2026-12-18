import BrowseyFoundation
import Darwin
import Foundation

/// A mount in the mount table: where it is mounted, and whether it is a local disk.
public struct Mount: Equatable, Sendable {
    public var path: DiskPath
    public var isLocal: Bool

    public init(path: DiskPath, isLocal: Bool) {
        self.path = path
        self.isLocal = isLocal
    }
}

public enum MountTable {
    /// The mounted file systems, from the table the system keeps (`MNT_NOWAIT`: no file system is asked, so a network
    /// share that stopped answering can't hold this up).
    public static func list() -> [Mount] {
        let count = getfsstat(nil, 0, MNT_NOWAIT)
        guard count > 0 else { return [] }
        var buffer = [Darwin.statfs](repeating: Darwin.statfs(), count: Int(count))
        let size = Int32(MemoryLayout<statfs>.stride * buffer.count)
        let filled = getfsstat(&buffer, size, MNT_NOWAIT)
        guard filled > 0 else { return [] }
        return buffer.prefix(Int(filled)).map { entry in
            var entry = entry
            let path = withUnsafePointer(to: &entry.f_mntonname) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(MAXPATHLEN)) { String(cString: $0) }
            }
            // The table's text is where the disk is: the path, by the table's own spelling.
            return Mount(path: DiskPath(path), isLocal: entry.f_flags & UInt32(MNT_LOCAL) != 0)
        }
    }

    /// The mount of `mounts` that holds `path`, as spelled: the one with the longest mount path that is the path or a
    /// folder above it, compared ignoring case as the startup disk does. Nothing is asked of a disk, so a share that
    /// stopped answering can't hold this up; a path through a link to another disk is told by where the link is.
    public static func mount(holding path: DiskPath, in mounts: [Mount]) -> Mount? {
        let key = path.string.lowercased()
        var holding: Mount?
        for mount in mounts {
            let mountKey = mount.path.string.lowercased()
            let inside = key == mountKey || key.hasPrefix(mountKey.hasSuffix("/") ? mountKey : mountKey + "/")
            // The longest mount path holds it, lengths counted in UTF-16 units.
            if inside && (holding == nil || mount.path.string.utf16.count > (holding?.path.string.utf16.count ?? 0)) {
                holding = mount
            }
        }
        return holding
    }

    /// The path with every link followed and every "." and ".." resolved, as `realpath` gives it; throws when it
    /// can't be.
    public static func realPath(_ path: DiskPath) throws -> DiskPath {
        guard let resolved = realpath(path.string, nil) else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
        defer { free(resolved) }
        return DiskPath(String(cString: resolved))
    }
}

/// Whether the disk holding a path has a Trash, for telling if copies made there can be undone. macOS can't be asked
/// without making a Trash folder on the disk, so this goes by the kind of disk: a network share is taken to have
/// none (Finder deletes there at once), anything else to have one. The path is followed through symlinks first
/// (~/NAS may be /Volumes/NAS), and compared with every mount, wherever it is mounted, ignoring case as the startup
/// disk does.
public func makeDiskHasTrash(
    listMounts: @escaping @Sendable () -> [Mount] = MountTable.list,
    realPath: @escaping @Sendable (DiskPath) throws -> DiskPath = MountTable.realPath
) -> @Sendable (DiskPath) -> Bool {
    { path in
        // The mount table is searched ignoring case (`MountTable.mount(holding:in:)`).
        MountTable.mount(holding: realPathOf(path, realPath), in: listMounts())?.isLocal ?? true
    }
}

/// Where a path really is: the nearest part of it that exists, followed through symlinks, with the rest added back.
private func realPathOf(_ path: DiskPath, _ realPath: (DiskPath) throws -> DiskPath) -> DiskPath {
    var rest: [String] = []
    var current = path
    while true {
        do {
            return join(try realPath(current), rest)
        } catch {
            let parent = current.parent
            if parent == current { return path }
            rest.insert(current.name, at: 0)
            current = parent
        }
    }
}

private func join(_ base: DiskPath, _ rest: [String]) -> DiskPath {
    guard !rest.isEmpty else { return base }
    let parts = ([base.string] + rest).joined(separator: "/")
    return DiskPath(ApplicationPaths.normalize(parts))
}
