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

    /// The space the files in `folder`, and in the folders in it, take on disk, whole blocks; 0 for one not there.
    /// Walks it: off the main thread.
    public static func bytes(in folder: DiskPath) -> Int {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        guard
            let walk = FileManager.default.enumerator(
                at: folder.url(isDirectory: true), includingPropertiesForKeys: keys, options: [])
        else { return 0 }
        var total = 0
        for case let url as URL in walk {
            guard let values = try? url.resourceValues(forKeys: Set(keys)), values.isRegularFile == true else {
                continue
            }
            total += values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
        }
        return total
    }

    /// Removes everything in `folder`, leaving it: a cache's writes make the folders in it again as they need them.
    public static func empty(_ folder: DiskPath) {
        for child in (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? [] {
            try? FileManager.default.removeItem(atPath: folder.appending(child).string)
        }
    }

    /// When `folder` was last written: its own time, or one of its folders' (an entry put in one changes its time),
    /// the latest.
    static func lastWritten(_ folder: DiskPath) -> TimeInterval {
        func modified(_ path: String) -> TimeInterval? {
            var info = stat()
            guard lstat(path, &info) == 0 else { return nil }
            return TimeInterval(info.st_mtimespec.tv_sec) + TimeInterval(info.st_mtimespec.tv_nsec) / 1e9
        }
        var latest = modified(folder.string) ?? 0
        for child in (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? [] {
            let path = folder.appending(child).string
            var info = stat()
            guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { continue }
            latest = max(latest, modified(path) ?? 0)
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
            guard now - lastWritten(folder) > leftFor else { return false }
            return (try? FileManager.default.removeItem(atPath: folder.string)) != nil
        }
    }
}
