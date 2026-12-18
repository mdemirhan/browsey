import BrowseyFoundation
import Foundation

/// The folder sizes changed in place by what the app did, instead of forgotten: an item deleted is taken off the
/// folders that held it, an item made is added to them, and a folder measured again gives them the difference, each
/// where their measurement is known to have counted the place it changed, and with what. Anything uncertain is
/// forgotten and measured again when next asked for.
public enum FolderSizeAdjust {
    private enum Counted {
        case yes, no, unknown
    }

    private struct Contribution {
        var sizeBytes: Int64
        var diskBytes: Int64
        var fileCount: Int
        var folderCount: Int
    }

    public static func adjustForRemovals(
        _ cache: FolderSizeCache, _ removals: [RemovedItem], _ homeTrash: HomeTrash
    ) {
        var removedFolders: [DiskPath] = []
        for removal in removals {
            adjustForRemoval(cache, removal, homeTrash)
            removedFolders.append(removal.path)
        }
        cache.forgetAtOrInside(removedFolders)
    }

    /// After a write made new items (`AddedItem`): each measured folder above one takes it in, when its measurement
    /// is known to have counted the folder it went into, on the item's disk, and is left as it is when its measurement
    /// stopped at another disk before it. Anything uncertain is forgotten, and measured again when next asked for. A
    /// folder made is stored as empty, under the measurement of the folder holding it when that one has a size from
    /// the same disk, so the folders above count it as a folder, and what is made in it later is taken in the same
    /// way. What was stored at and inside an item's path before (of an item that had the name) is forgotten first.
    public static func adjustForAdditions(_ cache: FolderSizeCache, _ additions: [AddedItem]) {
        for addition in additions {
            let path = addition.path
            let item = addition.item
            cache.forgetAtOrInside([path])
            let parent = path.parent
            if item.kind == .folder, let holder = cache.get(parent), holder.dev == item.dev {
                cache.set(
                    path,
                    FolderSizeStats(
                        sizeBytes: 0, diskBytes: 0, fileCount: 0, folderCount: 0, dev: item.dev,
                        measurement: holder.measurement))
            }
            // Decided against the sizes as they were, then applied.
            var changes: [(folder: DiskPath, change: Contribution?)] = []
            for folder in ancestorsOf(path) where cache.has(folder) {
                switch countedIn(cache, parent, folder) {
                case .no: continue
                case .unknown: changes.append((folder, nil))
                // Counted, but on another disk than the item's: one mounted on the folder since it was measured.
                case .yes where cache.get(folder)?.dev != item.dev: changes.append((folder, nil))
                case .yes:
                    changes.append((folder, contributionTo(cache, path, item, folder, sameMeasurement: true)))
                }
            }
            apply(cache, changes)
        }
    }

    /// `path` was measured again, `old` its size before (nil when not known) and `new` the size now: each measured
    /// folder holding it takes the difference, when its measurement is known to have counted `old` (the same
    /// measurement all the way down, on the same disk). Anything uncertain is forgotten, and measured again when next
    /// asked for. A folder on another disk holds it only as a folder, which hasn't changed. Returns the folders
    /// forgotten.
    @discardableResult
    public static func adjustForRemeasure(
        _ cache: FolderSizeCache, _ path: DiskPath, old: FolderSizeStats?, new: FolderSizeStats
    ) -> [DiskPath] {
        var forgotten: [DiskPath] = []
        for folder in ancestorsOf(path) {
            guard let holder = cache.get(folder) else { continue }
            if let holderDev = holder.dev, let newDev = new.dev, holderDev != newDev { continue }
            guard let old, old.dev != nil, old.dev == holder.dev, old.measurement == holder.measurement,
                countedIn(cache, path.parent, folder) == .yes
            else {
                cache.delete(folder)
                forgotten.append(folder)
                continue
            }
            let change = Contribution(
                sizeBytes: new.sizeBytes - old.sizeBytes, diskBytes: new.diskBytes - old.diskBytes,
                fileCount: new.fileCount - old.fileCount, folderCount: new.folderCount - old.folderCount)
            guard var next = add(holder, change) else {
                cache.delete(folder)
                forgotten.append(folder)
                continue
            }
            next.partial.formUnion(new.partial)
            // Noted as stored, like the size it took the difference from: during a write, the walk may have missed
            // what the write moved, and the write forgets what was stored meanwhile of the folders it touched.
            cache.store(folder, next)
        }
        return forgotten
    }

    private static func adjustForRemoval(_ cache: FolderSizeCache, _ removal: RemovedItem, _ homeTrash: HomeTrash) {
        let path = removal.path
        let item = removal.item
        // Every measured folder whose total can change: those that held the item, and, for an item moved to
        // the home folder's Trash, the Trash and those that hold it.
        var holders: [DiskPath] = []
        var seen = Set<DiskPath>()
        func addHolder(_ folder: DiskPath) {
            if cache.has(folder), seen.insert(folder).inserted {
                holders.append(folder)
            }
        }
        for folder in ancestorsOf(path) {
            addHolder(folder)
        }
        let trashPath: DiskPath? = removal.intoHomeTrash == false ? nil : homeTrash.path
        if let trashPath {
            for folder in [trashPath] + ancestorsOf(trashPath) {
                addHolder(folder)
            }
        }

        // Decided against the sizes as they were, then applied.
        var changes: [(folder: DiskPath, change: Contribution?)] = []
        for folder in holders {
            let left: Counted
            if isInside(path, folder) {
                left = item != nil ? countedIn(cache, path.parent, folder) : .unknown
            } else {
                left = .no
            }
            let arrived = trashPath.map { isSameOrInside($0, folder) } ?? false
            let landed: Counted
            if !arrived {
                landed = .no
            } else if removal.intoHomeTrash == nil {
                landed = .unknown
            } else if folder == trashPath {
                landed = .yes
            } else if homeTrash.counted == nil {
                landed = .unknown
            } else if homeTrash.counted == true, let trashPath {
                landed = countedIn(cache, trashPath.parent, folder)
            } else {
                landed = .no
            }
            if left == .unknown || landed == .unknown {
                changes.append((folder, nil))
                continue
            }
            let sign = (left == .yes ? -1 : 0) + (landed == .yes ? 1 : 0)
            if sign == 0 {
                continue
            }
            // Taken off, it is what this folder's measurement counted of it; added (it landed in the Trash),
            // it brings its own size as last measured.
            let contribution = item.flatMap { contributionTo(cache, path, $0, folder, sameMeasurement: sign < 0) }
            changes.append((folder, contribution.map { scale($0, sign) }))
        }

        apply(cache, changes)
    }

    /// The changes decided against the sizes as they were: each folder takes its change, or is forgotten where it has
    /// none (not known) or would go below zero.
    private static func apply(_ cache: FolderSizeCache, _ changes: [(folder: DiskPath, change: Contribution?)]) {
        for (folder, change) in changes {
            guard let stats = cache.get(folder) else { continue }
            if let change, let next = add(stats, change) {
                cache.set(folder, next)
            } else {
                cache.delete(folder)
            }
        }
    }

    /// Whether the measurement of `folder` counted what is directly in `from` (inside it): it walked down to
    /// `from` when every folder on the way has a size it stored, from the same disk. A folder on the way
    /// without one may not have been readable (or had a volume mounted on it, or was a link to a folder), or
    /// was forgotten since; one stored by another measurement may hold more or less than this one counted of it.
    private static func countedIn(_ cache: FolderSizeCache, _ from: DiskPath, _ folder: DiskPath) -> Counted {
        guard let folderStats = cache.get(folder), let folderDev = folderStats.dev else { return .unknown }
        var current = from
        while true {
            guard let stats = cache.get(current), let dev = stats.dev else { return .unknown }
            if dev != folderDev {
                return .no
            }
            if stats.measurement != folderStats.measurement {
                return .unknown
            }
            if current == folder {
                return .yes
            }
            let parent = current.parent
            if parent == current {
                return .unknown
            }
            current = parent
        }
    }

    /// What the item added to the measurement of `folder`, which counted its parent folder. A folder's
    /// contents count as its own size, which with `sameMeasurement` must be the one `folder`'s measurement stored.
    private static func contributionTo(
        _ cache: FolderSizeCache, _ path: DiskPath, _ item: ItemSize, _ folder: DiskPath, sameMeasurement: Bool
    ) -> Contribution? {
        switch item.kind {
        case .file:
            return Contribution(
                sizeBytes: item.sizeBytes, diskBytes: item.diskBytes, fileCount: 1, folderCount: 0)
        case .other:
            return Contribution(sizeBytes: 0, diskBytes: 0, fileCount: 0, folderCount: 0)
        case .folder:
            break
        }
        let holder = cache.get(folder)
        // A folder on another disk is counted as a folder, and nothing inside it.
        if item.dev != holder?.dev {
            return Contribution(sizeBytes: 0, diskBytes: 0, fileCount: 0, folderCount: 1)
        }
        guard let own = cache.get(path), own.dev == item.dev,
            !(sameMeasurement && own.measurement != holder?.measurement)
        else { return nil }
        return Contribution(
            sizeBytes: own.sizeBytes, diskBytes: own.diskBytes, fileCount: own.fileCount,
            folderCount: own.folderCount + 1)
    }

    private static func scale(_ contribution: Contribution, _ sign: Int) -> Contribution {
        Contribution(
            sizeBytes: contribution.sizeBytes * Int64(sign), diskBytes: contribution.diskBytes * Int64(sign),
            fileCount: contribution.fileCount * sign, folderCount: contribution.folderCount * sign)
    }

    /// The sizes with the change made, or nil when they would go below zero: the measurement didn't count
    /// what it was thought to, so it is measured again.
    private static func add(_ stats: FolderSizeStats, _ change: Contribution) -> FolderSizeStats? {
        var next = stats
        next.sizeBytes += change.sizeBytes
        next.diskBytes += change.diskBytes
        next.fileCount += change.fileCount
        next.folderCount += change.folderCount
        return next.sizeBytes < 0 || next.diskBytes < 0 || next.fileCount < 0 || next.folderCount < 0 ? nil : next
    }

    private static func ancestorsOf(_ path: DiskPath) -> [DiskPath] {
        var ancestors: [DiskPath] = []
        var current = path
        while true {
            let parent = current.parent
            if parent == current {
                return ancestors
            }
            ancestors.append(parent)
            current = parent
        }
    }

    /// Inside by bytes, as `DiskPath.isInside` is, but a folder may end in "/" and "/a//b" is inside "/a": a removed
    /// item's path is as the write named it, not always as a listing spells it.
    private static func isInside(_ path: DiskPath, _ folder: DiskPath) -> Bool {
        var path = path.string
        var folder = folder.string
        return path.withUTF8 { path in
            folder.withUTF8 { folder in
                let slash = UInt8(ascii: "/")
                let length = folder.count
                let endsInSlash = length > 0 && folder[length - 1] == slash
                guard path.count > length || (endsInSlash && path.count == length) else { return false }
                guard endsInSlash || path[length] == slash else { return false }
                guard length > 0, let pathStart = path.baseAddress, let folderStart = folder.baseAddress else {
                    return true
                }
                return memcmp(pathStart, folderStart, length) == 0
            }
        }
    }

    private static func isSameOrInside(_ path: DiskPath, _ folder: DiskPath) -> Bool {
        path == folder || isInside(path, folder)
    }
}
