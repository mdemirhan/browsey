import BrowseyFoundation
import Darwin
import Foundation

/// What the folders' views ask the disk: whether a folder listed in Folder Views is there, and where a folder
/// that took its view along really is. A folder's view is found by its path alone, so opening a folder asks nothing
/// here.
public enum FolderIdentity {
    /// The path with its links resolved (`/tmp` is `/private/tmp`), as a folder's listing gives it; the path as it is
    /// when nothing is there to resolve.
    public static func realPath(_ path: DiskPath) -> DiskPath {
        guard let resolved = Darwin.realpath(path.string, nil) else { return path }
        defer { free(resolved) }
        return DiskPath(String(cString: resolved))
    }

    public static func isFolder(_ path: DiskPath) -> Bool {
        var info = stat()
        guard stat(path.string, &info) == 0 else { return false }
        return (info.st_mode & S_IFMT) == S_IFDIR
    }
}
