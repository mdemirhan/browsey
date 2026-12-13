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
        (folders(name, in: parent)?.found ?? []).filter { folder in
            folder.name == name || (Self.format(of: folder.name, cache: name) ?? format) < format
        }
    }

    /// The folders in `parent` of the cache `name`, of any format: the one named `name` alone and each `<name>-<n>`, each
    /// a folder of its own, and whether that is all of them: false where one is a link (never followed, as nothing of
    /// another's is the cache's to measure or remove). None where `parent` isn't there; nil where it can't be listed or a
    /// name in it looked at.
    public static func folders(_ name: String, in parent: DiskPath) -> (found: [DiskPath], complete: Bool)? {
        var info = stat()
        if lstat(parent.string, &info) != 0 { return errno == ENOENT ? ([], true) : nil }
        // The caches' folder put in place by a link isn't followed.
        guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: parent.string) else {
            return access(parent.string, F_OK) != 0 && errno == ENOENT ? ([], true) : nil
        }
        var found: [DiskPath] = []
        var complete = true
        for child in names.sorted() where child == name || format(of: child, cache: name) != nil {
            let path = parent.appending(child)
            var childInfo = stat()
            guard lstat(path.string, &childInfo) == 0 else {
                // Gone since it was listed: removed by another clear or build.
                if errno == ENOENT { continue }
                return nil
            }
            switch childInfo.st_mode & S_IFMT {
            case S_IFDIR: found.append(path)
            case S_IFLNK: complete = false
            default: break
            }
        }
        return (found, complete)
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
    /// entries, named and placed as the cache writes them: what its walks, trims and clears take, and nothing else.
    public typealias IsEntry = @Sendable (_ bucket: String, _ name: String) -> Bool

    /// One of a cache's entries: where it is, the space it takes on disk (whole blocks), and when it was last used.
    public struct Entry: Sendable {
        public var path: String
        public var bytes: Int
        public var used: Int
    }

    /// A cache's own entries in `folder`: each file in its folders of entries (`isBucket`) whose name the cache gives
    /// its entries (`isEntry`); nothing else in `folder` is one. Nil where they can't all be found: `folder` isn't a
    /// folder (a link put in its place), a folder of entries is a link (the cache would write through it), or something
    /// can't be looked at. None where `folder` isn't there.
    public static func entries(in folder: DiskPath, isEntry: IsEntry) -> [Entry]? {
        var info = stat()
        if lstat(folder.string, &info) != 0 { return errno == ENOENT ? [] : nil }
        guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: folder.string) else {
            return access(folder.string, F_OK) != 0 && errno == ENOENT ? [] : nil
        }
        var found: [Entry] = []
        for child in children where isBucket(child) {
            let bucket = folder.appending(child)
            var bucketInfo = stat()
            guard lstat(bucket.string, &bucketInfo) == 0 else {
                // Gone since it was listed: emptied by another clear or build.
                if errno == ENOENT { continue }
                return nil
            }
            switch bucketInfo.st_mode & S_IFMT {
            case S_IFDIR: break
            case S_IFLNK: return nil
            default: continue
            }
            guard let names = try? FileManager.default.contentsOfDirectory(atPath: bucket.string) else {
                if access(bucket.string, F_OK) != 0, errno == ENOENT { continue }
                return nil
            }
            for name in names where isEntry(child, name) {
                let path = bucket.appending(name).string
                var entry = stat()
                guard lstat(path, &entry) == 0 else {
                    if errno == ENOENT { continue }
                    return nil
                }
                if entry.st_mode & S_IFMT == S_IFREG {
                    found.append(
                        Entry(path: path, bytes: Int(entry.st_blocks) * 512, used: Int(entry.st_mtimespec.tv_sec)))
                }
            }
        }
        return found
    }

    /// The space a cache's own entries in `folder` take on disk (`entries`); nil where it can't be told. Walks them: off
    /// the main thread.
    public static func bytes(in folder: DiskPath, isEntry: IsEntry) -> Int? {
        entries(in: folder, isEntry: isEntry)?.reduce(0) { $0 + $1.bytes }
    }

    /// Removes a cache's own entries from `folder` (`entries`), then each of its folders of entries left empty, never
    /// anything else; a cache's writes make its folders again as they need them. Whether every entry went: false where
    /// they can't all be found, or one couldn't be removed. Every one is tried.
    @discardableResult
    public static func empty(_ folder: DiskPath, isEntry: IsEntry) -> Bool {
        guard let found = entries(in: folder, isEntry: isEntry) else {
            // What can be found is still removed, folder by folder.
            emptyReadableBuckets(folder, isEntry: isEntry)
            return false
        }
        var removedAll = true
        for entry in found where unlink(entry.path) != 0 && errno != ENOENT { removedAll = false }
        for child in (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? [] where isBucket(child) {
            rmdir(folder.appending(child).string)
        }
        return removedAll
    }

    /// What `empty` removes where its entries can't all be found: the entries of each folder of entries that can be
    /// read, and the folder where it is then empty.
    private static func emptyReadableBuckets(_ folder: DiskPath, isEntry: IsEntry) {
        var info = stat()
        guard lstat(folder.string, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return }
        for child in (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? [] where isBucket(child) {
            let bucket = folder.appending(child)
            var bucketInfo = stat()
            guard lstat(bucket.string, &bucketInfo) == 0, bucketInfo.st_mode & S_IFMT == S_IFDIR else { continue }
            for name in (try? FileManager.default.contentsOfDirectory(atPath: bucket.string)) ?? []
            where isEntry(child, name) {
                let path = bucket.appending(name).string
                var entry = stat()
                if lstat(path, &entry) == 0, entry.st_mode & S_IFMT == S_IFREG { unlink(path) }
            }
            rmdir(bucket.string)
        }
    }

    /// Removes a whole folder of a cache's other format: its entries (`empty`), then the folder itself where nothing
    /// else is left in it. Whether every entry went.
    @discardableResult
    public static func remove(_ folder: DiskPath, isEntry: IsEntry) -> Bool {
        let emptied = empty(folder, isEntry: isEntry)
        rmdir(folder.string)
        return emptied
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
    /// last written more than `leftFor` before `now`, each by its entries (`remove`, the cache's entries named as
    /// `isEntry` says); the folders whose entries all went. Removes files: off the main thread.
    @discardableResult
    public static func removeOlder(
        _ name: String, format: Int, in parent: DiskPath, isEntry: IsEntry,
        now: TimeInterval = Date().timeIntervalSince1970
    ) -> [DiskPath] {
        olderFolders(name, format: format, in: parent).filter { folder in
            // A folder whose last write can't be told is left: a build may be writing it.
            guard let written = lastWritten(folder), now - written > leftFor else { return false }
            return remove(folder, isEntry: isEntry)
        }
    }
}
