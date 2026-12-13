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
    /// format, which a newer build beside this one writes, nor anything else in `parent`, nor a link.
    public static func olderFolders(_ name: String, format: Int, in parent: DiskPath) -> [DiskPath] {
        guard isOwnFolder(parent), let names = try? FileManager.default.contentsOfDirectory(atPath: parent.string)
        else { return [] }
        return names.sorted().compactMap { child in
            guard child == name || (Self.format(of: child, cache: name) ?? format) < format else { return nil }
            let path = parent.appending(child)
            return isOwnFolder(path) ? path : nil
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

    /// Whether `name` is the name a cache gives one of its 256 folders of entries: two hex digits, `00` to `ff`.
    static func isBucket(_ name: String) -> Bool {
        let digits = Array(name.utf8)
        return digits.count == 2
            && digits.allSatisfy {
                (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0)
                    || (UInt8(ascii: "a")...UInt8(ascii: "f")).contains($0)
            }
    }

    /// Whether a file named `name` in a cache's folder of entries `bucket` (two hex digits) is one of the cache's own
    /// entries, named and placed as the cache writes them: what its trims and the removal of its older formats take,
    /// and nothing else.
    public typealias IsEntry = @Sendable (_ bucket: String, _ name: String) -> Bool

    /// One of a cache's entries: where it is, the space it takes on disk (whole blocks), and when it was last used.
    public struct Entry: Sendable {
        public var path: String
        public var bytes: Int
        public var used: Int
    }

    /// A cache's own entries in `folder`: the files in its folders of entries (`isBucket`) whose name and place say
    /// they are the cache's (`isEntry`). Nothing else in `folder` is one, and nothing is read through a link: none
    /// where `folder` is one, or isn't there. Walks them: off the main thread.
    public static func entries(in folder: DiskPath, isEntry: IsEntry) -> [Entry] {
        guard isOwnFolder(folder), let buckets = try? FileManager.default.contentsOfDirectory(atPath: folder.string)
        else { return [] }
        var found: [Entry] = []
        for bucket in buckets where isBucket(bucket) {
            let bucketPath = folder.appending(bucket)
            guard isOwnFolder(bucketPath),
                let names = try? FileManager.default.contentsOfDirectory(atPath: bucketPath.string)
            else { continue }
            for name in names where isEntry(bucket, name) {
                let path = bucketPath.appending(name).string
                var info = stat()
                guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { continue }
                found.append(Entry(path: path, bytes: Int(info.st_blocks) * 512, used: Int(info.st_mtimespec.tv_sec)))
            }
        }
        return found
    }

    /// Whether `path` is a folder of its own: not a link, which is never followed.
    private static func isOwnFolder(_ path: DiskPath) -> Bool {
        var info = stat()
        return lstat(path.string, &info) == 0 && info.st_mode & S_IFMT == S_IFDIR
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
    /// last written more than `leftFor` before `now`: each one's entries (`entries`, named as `isEntry` says), then its
    /// folders of entries and the folder itself where nothing else is left in them. The folders removed. Removes
    /// files: off the main thread.
    @discardableResult
    public static func removeOlder(
        _ name: String, format: Int, in parent: DiskPath, isEntry: IsEntry,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> [DiskPath] {
        olderFolders(name, format: format, in: parent).filter { folder in
            // A folder whose last write can't be told is left: a build may be writing it.
            guard let written = lastWritten(folder), now - written > leftFor else { return false }
            for entry in entries(in: folder, isEntry: isEntry) { unlink(entry.path) }
            // Only folders left empty go: `rmdir` removes nothing else, and no link.
            let children = (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? []
            for child in children where isBucket(child) { rmdir(folder.appending(child).string) }
            return rmdir(folder.string) == 0
        }
    }
}
