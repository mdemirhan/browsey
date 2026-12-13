// A cache's folders by the format of what is in them, and the older ones removed
import BrowseyFoundation
import Darwin
import Foundation

/// A cache of the app's own (`~/Library/Caches`) keeps its entries in a folder named with their format, `<name>-<n>`, so
/// a build that writes another format starts an empty folder of its own and never reads or writes another's. A cache is
/// the app's working copy (`docs/decisions.md`, "Caches are not held to the two decisions above"): the older formats'
/// folders are removed in the background, so what a build can't use doesn't stay on disk.
public enum CacheFormats {
    /// The folder of the cache `name`'s entries of `format` in `parent`.
    public static func folder(_ name: String, format: Int, in parent: DiskPath) -> DiskPath {
        parent.appending("\(name)-\(format)")
    }

    /// How long a folder of an older format is left after its last write: an older build may be running beside this
    /// one, as a release beside a build being tried, and write it still.
    public static let leftFor: TimeInterval = 24 * 60 * 60

    /// The folders in `parent` of the cache `name` of a format older than `format`: the one named `name` alone, as
    /// they were before their formats were named, and each `<name>-<n>` with `n` below `format`. Never one of a newer
    /// format, which a newer build beside this one writes, nor anything else in `parent`.
    public static func olderFolders(_ name: String, format: Int, in parent: DiskPath) -> [DiskPath] {
        folders(name, in: parent).filter { folder in
            folder.name == name || (Self.format(of: folder.name, cache: name) ?? format) < format
        }
    }

    /// Every folder in `parent` of the cache `name`, of any format: the one named `name` alone and each `<name>-<n>`.
    public static func folders(_ name: String, in parent: DiskPath) -> [DiskPath] {
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: parent.string) else { return [] }
        return names.sorted().compactMap { child in
            guard child == name || format(of: child, cache: name) != nil else { return nil }
            let path = parent.appending(child)
            var info = stat()
            guard lstat(path.string, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
            return path
        }
    }

    /// The format a folder named `child` is of, as a folder of the cache `name`; nil for any other name.
    static func format(of child: String, cache name: String) -> Int? {
        let prefix = name + "-"
        guard child.hasPrefix(prefix) else { return nil }
        let digits = child.dropFirst(prefix.count)
        guard let number = Int(digits), number >= 0, String(number) == digits else { return nil }
        return number
    }

    /// The space the files in `folder`, and in the folders in it, take on disk, whole blocks: 0 for a folder that isn't
    /// there, nil for one that, or a folder in which, can't be read to its end. Walks it: off the main thread.
    public static func bytes(in folder: DiskPath) -> Int? {
        var info = stat()
        if lstat(folder.string, &info) != 0 { return errno == ENOENT ? 0 : nil }
        guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        var failed = false
        guard
            let walk = FileManager.default.enumerator(
                at: folder.url(isDirectory: true), includingPropertiesForKeys: keys, options: [],
                errorHandler: { _, _ in
                    failed = true
                    return true
                })
        else { return nil }
        var total = 0
        for case let url as URL in walk {
            guard let values = try? url.resourceValues(forKeys: Set(keys)) else {
                failed = true
                continue
            }
            guard values.isRegularFile == true else { continue }
            total += values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
        }
        return failed ? nil : total
    }

    /// Whether `name` is the name a cache gives one of its 256 folders of entries: two hex digits, `00` to `ff`.
    static func isBucket(_ name: String) -> Bool {
        let digits = Array(name.utf8)
        return digits.count == 2
            && digits.allSatisfy {
                (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
                    || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0)
            }
    }

    /// Removes a cache's entries from `folder`, leaving it: its 256 folders of entries (`isBucket`), each a folder of its
    /// own, never anything else in it, nor anything at all where `folder` itself isn't a folder (a link put in its
    /// place); a cache's writes make its folders again as they need them. Whether every one went: false where `folder`
    /// is no folder or can't be read, or a folder of entries couldn't be removed whole. One not there is empty.
    @discardableResult
    public static func empty(_ folder: DiskPath) -> Bool {
        var info = stat()
        if lstat(folder.string, &info) != 0 { return errno == ENOENT }
        guard info.st_mode & S_IFMT == S_IFDIR,
            let children = try? FileManager.default.contentsOfDirectory(atPath: folder.string)
        else { return false }
        var removedAll = true
        for child in children where isBucket(child) {
            let path = folder.appending(child).string
            var bucket = stat()
            guard lstat(path, &bucket) == 0, bucket.st_mode & S_IFMT == S_IFDIR else { continue }
            if (try? FileManager.default.removeItem(atPath: path)) == nil { removedAll = false }
        }
        return removedAll
    }

    /// When `folder` was last written: its own time, or one of its folders' (an entry put in one changes its time),
    /// the latest; nil where it, or a folder in it, can't be looked at.
    static func lastWritten(_ folder: DiskPath) -> TimeInterval? {
        func modified(_ info: stat) -> TimeInterval {
            TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9
        }
        var info = stat()
        guard lstat(folder.string, &info) == 0,
            let children = try? FileManager.default.contentsOfDirectory(atPath: folder.string)
        else { return nil }
        var latest = modified(info)
        for child in children {
            var childInfo = stat()
            guard lstat(folder.appending(child).string, &childInfo) == 0 else { return nil }
            if childInfo.st_mode & S_IFMT == S_IFDIR { latest = max(latest, modified(childInfo)) }
        }
        return latest
    }

    /// Removes the folders of the cache `name` in `parent` of formats older than `format` (`olderFolders`) that were
    /// last written more than `leftFor` before `now`; the folders removed. Removes files: off the main thread.
    @discardableResult
    public static func removeOlder(
        _ name: String, format: Int, in parent: DiskPath, now: TimeInterval = Date().timeIntervalSince1970
    ) -> [DiskPath] {
        olderFolders(name, format: format, in: parent).filter { folder in
            // A folder whose last write can't be told is left: a build may be writing it.
            guard let written = lastWritten(folder), now - written > leftFor else { return false }
            return (try? FileManager.default.removeItem(atPath: folder.string)) != nil
        }
    }
}
