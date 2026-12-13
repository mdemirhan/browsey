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
    /// a folder of its own (spelled with other capitals on a disk that ignores case: by the name the cache gives it),
    /// and whether that is all of them: false where one is a link (never followed, as nothing of another's is the
    /// cache's to measure or remove) or can't be looked at. None where `parent` isn't there; nil where `parent` isn't a
    /// folder of its own or can't be listed.
    public static func folders(_ name: String, in parent: DiskPath) -> (found: [DiskPath], complete: Bool)? {
        var info = stat()
        if lstat(parent.string, &info) != 0 { return errno == ENOENT ? ([], true) : nil }
        // The caches' folder put in place by a link isn't followed.
        guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
        guard let names = try? FileManager.default.contentsOfDirectory(atPath: parent.string) else {
            var gone = stat()
            return lstat(parent.string, &gone) != 0 && errno == ENOENT ? ([], true) : nil
        }
        var found: [DiskPath] = []
        var complete = true
        for child in names.sorted() {
            // Its name as the cache gives it; spelled with other capitals, the same folder on a disk that ignores case.
            let spelled: String
            if child == name || format(of: child, cache: name) != nil {
                spelled = child
            } else if let canonical = canonicalSpelling(of: child, cache: name) {
                switch sameFolder(parent.appending(child), parent.appending(canonical)) {
                case true?: spelled = canonical
                case false?: continue
                case nil:
                    complete = false
                    continue
                }
            } else {
                continue
            }
            let path = parent.appending(child)
            var childInfo = stat()
            guard lstat(path.string, &childInfo) == 0 else {
                // Gone since it was listed (removed by another clear or build); else not all, the others still found.
                if errno != ENOENT { complete = false }
                continue
            }
            switch childInfo.st_mode & S_IFMT {
            case S_IFDIR: if !found.contains(parent.appending(spelled)) { found.append(parent.appending(spelled)) }
            case S_IFLNK: complete = false
            default: break
            }
        }
        return (found, complete)
    }

    /// The name the cache `name` gives a folder that `child` spells with other capitals; nil for any other name.
    private static func canonicalSpelling(of child: String, cache name: String) -> String? {
        let lowered = child.lowercased()
        if lowered == name.lowercased() { return name }
        let prefix = name.lowercased() + "-"
        guard lowered.hasPrefix(prefix) else { return nil }
        let candidate = name + "-" + lowered.dropFirst(prefix.count)
        return format(of: candidate, cache: name) != nil ? candidate : nil
    }

    /// A name as the caches write their entries' names: each run shaped as a UUID in capitals, the rest in small letters
    /// (`<UUID>-2f2b3fe-1024`, `c6b27df8fdfa6703.facts`, `.tmp-<UUID>`).
    static func writerSpelling(_ name: String) -> String {
        var spelled = name.lowercased()
        for match in spelled.matches(of: uuidShape).reversed() {
            spelled.replaceSubrange(match.range, with: spelled[match.range].uppercased())
        }
        return spelled
    }

    private nonisolated(unsafe) static let uuidShape =
        /[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/

    /// Whether two paths are the one file, as on a disk that ignores case; nil where that can't be told.
    private static func sameFile(_ one: String, _ other: String) -> Bool? {
        sameFolder(DiskPath(one), DiskPath(other))
    }

    /// Whether two paths are the one folder (a disk that ignores case); nil where that can't be told.
    private static func sameFolder(_ one: DiskPath, _ other: DiskPath) -> Bool? {
        var first = stat()
        var second = stat()
        guard lstat(one.string, &first) == 0 else { return errno == ENOENT ? false : nil }
        guard lstat(other.string, &second) == 0 else { return errno == ENOENT ? false : nil }
        return first.st_dev == second.st_dev && first.st_ino == second.st_ino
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

    /// What a walk of a cache's entries found: its entries, and whether that is all of them.
    public struct Inventory: Sendable {
        public var entries: [Entry]
        /// False where a folder of entries is a link (the cache would write through it), or one, or an entry, can't be
        /// looked at: its entries may be more.
        public var complete: Bool
    }

    /// A cache's own entries in `folder`: each file in its folders of entries (`isBucket`, or the same folder spelled in
    /// capitals on a disk that ignores case) whose name and place say it is the cache's (`isEntry`); nothing else in
    /// `folder` is one. Nil where `folder`, or the folder it is in, isn't a folder of its own (a link put in its place,
    /// never followed), or `folder` can't be listed; none where it isn't there.
    public static func entries(in folder: DiskPath, isEntry: IsEntry) -> Inventory? {
        var parentInfo = stat()
        if lstat(folder.parent.string, &parentInfo) == 0 {
            guard parentInfo.st_mode & S_IFMT == S_IFDIR else { return nil }
        } else if errno != ENOENT {
            return nil
        }
        var info = stat()
        if lstat(folder.string, &info) != 0 { return errno == ENOENT ? Inventory(entries: [], complete: true) : nil }
        guard info.st_mode & S_IFMT == S_IFDIR else { return nil }
        guard let children = try? FileManager.default.contentsOfDirectory(atPath: folder.string) else {
            var gone = stat()
            return lstat(folder.string, &gone) != 0 && errno == ENOENT ? Inventory(entries: [], complete: true) : nil
        }
        var found: [Entry] = []
        var complete = true
        for child in children {
            let bucket: String
            switch bucketName(child, in: folder) {
            case .named(let name): bucket = name
            case .no: continue
            case .unknown:
                complete = false
                continue
            }
            let path = folder.appending(child)
            var bucketInfo = stat()
            guard lstat(path.string, &bucketInfo) == 0 else {
                // Gone since it was listed: emptied by another clear or build.
                if errno != ENOENT { complete = false }
                continue
            }
            switch bucketInfo.st_mode & S_IFMT {
            case S_IFDIR: break
            case S_IFLNK:
                complete = false
                continue
            default: continue
            }
            // Walked again, from the start, where the folder changed while it was walked (an entry written or
            // renamed into place meanwhile, as by another build): changed again, what the second walk found is kept,
            // and the inventory isn't all.
            for pass in 0..<2 {
                // The folder's times as looked at without following a link: one put in its place since isn't it, and
                // nothing is read through it.
                var current = bucketInfo
                if pass == 1 {
                    guard lstat(path.string, &current) == 0 else {
                        if errno != ENOENT { complete = false }
                        break
                    }
                    guard current.st_mode & S_IFMT == S_IFDIR else {
                        complete = false
                        break
                    }
                }
                let before = FolderStamp(current)
                guard let names = try? FileManager.default.contentsOfDirectory(atPath: path.string) else {
                    var gone = stat()
                    if !(lstat(path.string, &gone) != 0 && errno == ENOENT) { complete = false }
                    break
                }
                let walked = bucketEntries(names, in: path, bucket: bucket, isEntry: isEntry)
                let after = ownStamp(path)
                // A name listed and gone before it was looked at says a write renamed it, though the folder's times
                // may not (HFS+ keeps them to the second).
                if after == before, !walked.vanished {
                    found += walked.entries
                    complete = complete && walked.complete
                    break
                }
                if pass == 1 {
                    // Kept only from the same folder, still the cache's own (not one put in its place); not all either way.
                    if let after, after.device == before.device, after.inode == before.inode { found += walked.entries }
                    complete = false
                }
            }
        }
        return Inventory(entries: found, complete: complete)
    }

    /// The cache's own entries among `names`, the files of its folder of entries `path` (`bucket`), and whether that is
    /// all of them.
    private static func bucketEntries(
        _ names: [String], in path: DiskPath, bucket: String, isEntry: IsEntry
    ) -> (entries: [Entry], complete: Bool, vanished: Bool) {
        let listed = Set(names)
        var found: [Entry] = []
        var complete = true
        var vanished = false
        for name in names {
            let entryPath = path.appending(name).string
            if !isEntry(bucket, name) {
                // Spelled with other capitals, on a disk that ignores case: the cache's own file all the same, where
                // the writer's spelling isn't a name of its own in the folder (a second link to it).
                let spelled = writerSpelling(name)
                guard spelled != name, !listed.contains(spelled), isEntry(bucket, spelled) else { continue }
                switch sameFile(entryPath, path.appending(spelled).string) {
                case true?: break
                case false?: continue
                case nil:
                    complete = false
                    continue
                }
            }
            var entry = stat()
            guard lstat(entryPath, &entry) == 0 else {
                // Gone since it was listed: renamed or removed meanwhile, which the walk looks at again.
                if errno == ENOENT { vanished = true } else { complete = false }
                continue
            }
            switch entry.st_mode & S_IFMT {
            case S_IFREG:
                found.append(
                    Entry(path: entryPath, bytes: Int(entry.st_blocks) * 512, used: Int(entry.st_mtimespec.tv_sec)))
            case S_IFLNK:
                // An entry replaced by a link, which the cache would read through: never followed, and not all.
                complete = false
            default: break
            }
        }
        return (found, complete, vanished)
    }

    /// The folder at `path` as it is, looked at without following a link; nil where it isn't a folder of its own.
    private static func ownStamp(_ path: DiskPath) -> FolderStamp? {
        var info = stat()
        guard lstat(path.string, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return FolderStamp(info)
    }

    /// The bucket a folder named `child` in `folder` is (`isBucket`): its own name, or, for one spelled in capitals
    /// (`AB`), the name the cache writes (`ab`) where that is the same folder, as on a disk that ignores case. `.no` for
    /// any other name, or one spelled otherwise that is another folder; `.unknown` where that can't be told.
    private enum Bucket: Equatable {
        case named(String)
        case no
        case unknown
    }

    private static func bucketName(_ child: String, in folder: DiskPath) -> Bucket {
        if isBucket(child) { return .named(child) }
        let lowered = child.lowercased()
        guard isBucket(lowered) else { return .no }
        switch sameFolder(folder.appending(child), folder.appending(lowered)) {
        case true?: return .named(lowered)
        case false?: return .no
        case nil: return .unknown
        }
    }

    /// The space a cache's own entries in `folder` take on disk (`entries`); nil where it can't all be told. Walks them:
    /// off the main thread.
    public static func bytes(in folder: DiskPath, isEntry: IsEntry) -> Int? {
        guard let inventory = entries(in: folder, isEntry: isEntry), inventory.complete else { return nil }
        return inventory.entries.reduce(0) { $0 + $1.bytes }
    }

    /// Removes a cache's own entries from `folder` (`entries`), every one that can be found, then each of its folders
    /// of entries left empty, never anything else; a cache's writes make its folders again as they need them. Whether
    /// every entry went: false where they couldn't all be found, or one couldn't be removed.
    @discardableResult
    public static func empty(_ folder: DiskPath, isEntry: IsEntry) -> Bool {
        guard let inventory = entries(in: folder, isEntry: isEntry) else { return false }
        var removedAll = inventory.complete
        for entry in inventory.entries where unlink(entry.path) != 0 && errno != ENOENT { removedAll = false }
        // What came meanwhile (another build writing an older format's folder) is taken in a second look, once.
        // Where that look can't be made, or isn't all, the clear can't say everything went.
        if let again = entries(in: folder, isEntry: isEntry) {
            for entry in again.entries where unlink(entry.path) != 0 && errno != ENOENT { removedAll = false }
            removedAll = removedAll && again.complete
        } else {
            removedAll = false
        }
        for child in (try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? [] {
            guard case .named = bucketName(child, in: folder) else { continue }
            var info = stat()
            if lstat(folder.appending(child).string, &info) == 0, info.st_mode & S_IFMT == S_IFDIR {
                rmdir(folder.appending(child).string)
            }
        }
        return removedAll
    }

    /// Removes a whole folder of a cache's other format: its entries (`empty`), then the folder itself where nothing
    /// else is left in it. Whether every entry went.
    @discardableResult
    public static func remove(_ folder: DiskPath, isEntry: IsEntry) -> Bool {
        let emptied = empty(folder, isEntry: isEntry)
        // Only a folder whose entries were all found and went: nothing is removed through a link.
        if emptied { rmdir(folder.string) }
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
