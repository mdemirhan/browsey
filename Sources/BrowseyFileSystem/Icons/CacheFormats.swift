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
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: parent.string) else { return [] }
        return names.sorted().compactMap { child in
            let path = parent.appending(child)
            var info = stat()
            guard lstat(path.string, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
            if child == name { return path }
            let prefix = name + "-"
            guard child.hasPrefix(prefix), let number = Int(child.dropFirst(prefix.count)),
                String(number) == child.dropFirst(prefix.count), number >= 0, number < format
            else { return nil }
            return path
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
