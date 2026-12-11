// One field of items read for each of them, for search results ordered or grouped by it
import BrowseyFoundation
import Foundation

/// A field of an item that its listing or search result doesn't carry: what an order or groups by it read.
public enum ItemValueField: String, Sendable, Hashable, CaseIterable {
    case modified, created, added, lastOpened, dateTaken, size, tags, kind
}

/// An item's value of a field: a time in milliseconds since 1970 or a size in bytes; or its tags' names A to Z, one
/// line a name (`TagNameList`), or its kind as the system calls it and the Kind column shows it. Nil where the item has
/// none (never opened, a folder's size, no tags) or can't be read.
public enum ItemValue: Sendable, Hashable {
    case number(Int64?)
    case text(String?)

    public var number: Int64? {
        if case .number(let value) = self { return value }
        return nil
    }

    public var text: String? {
        if case .text(let value) = self { return value }
        return nil
    }
}

/// Minimal listing facts needed to resolve a slow date filter field (`lastOpened` or `dateTaken`) for one item.
public struct FilterDateItem: Sendable, Hashable {
    public var path: String
    public var isSymlink: Bool
    public var createdMs: Int64?

    public init(path: String, isSymlink: Bool, createdMs: Int64?) {
        self.path = path
        self.isSymlink = isSymlink
        self.createdMs = createdMs
    }
}

extension ExplorerListing {
    /// Reads a slow date field (`dateTaken` or `lastOpened`) for `items`, checking `cancel` between steps and
    /// returning nil if cancelled so partial results are never published as known nils.
    static func filterDates(
        _ items: [FilterDateItem], field: DateFilterField, timeZone: TimeZone, cancel: ReadCancel,
        _ fileSystem: any ExplorerFileSystem
    ) -> [Int64?]? {
        if cancel.isCancelled { return nil }
        switch field {
        case .lastOpened:
            let reader = fileSystem.lastOpenedReader()
            var out: [Int64?] = []
            out.reserveCapacity(items.count)
            for item in items {
                if cancel.isCancelled { return nil }
                out.append(reader(item.path))
            }
            return cancel.isCancelled ? nil : out
        case .dateTaken:
            let paths = items.map(\.path)
            guard
                let taken = DatesTaken.readMillisecondsIfNotCancelled(
                    paths, timeZone: timeZone, qos: .utility, cancel: cancel)
            else { return nil }
            var out: [Int64?] = []
            out.reserveCapacity(items.count)
            for (item, photoMs) in zip(items, taken) {
                if cancel.isCancelled { return nil }
                if let photoMs {
                    out.append(photoMs)
                } else if let created = item.createdMs {
                    out.append(created)
                } else if item.isSymlink {
                    let fallback = ((try? fileSystem.stat(item.path)) ?? (try? fileSystem.lstat(item.path)))?
                        .birthtimeMs
                    out.append(fallback)
                } else {
                    out.append(nil)
                }
            }
            return cancel.isCancelled ? nil : out
        case .modified, .created:
            var out: [Int64?] = []
            out.reserveCapacity(items.count)
            for item in items {
                if cancel.isCancelled { return nil }
                let stats = (try? fileSystem.stat(item.path)) ?? (try? fileSystem.lstat(item.path))
                out.append(field == .modified ? stats?.mtimeMs : stats?.birthtimeMs)
            }
            return cancel.isCancelled ? nil : out
        case .added:
            return items.map(\.createdMs)
        }
    }

    /// The value of `field` for each of `paths`, in their order. Only what the field needs is read: one look at each
    /// item for its times or size (a link's are what it leads to, as its columns show; its own when it leads nowhere),
    /// Date Added and Date Last Opened from their own attributes, the tags from theirs. A folder has no size of its
    /// own: its size is measured.
    static func values(
        _ paths: [String], field: ItemValueField, _ fileSystem: any ExplorerFileSystem, kinds: KindLabeler = .system
    ) -> [ItemValue] {
        switch field {
        case .modified, .created, .size:
            return paths.map { path in
                let stats = (try? fileSystem.stat(path)) ?? (try? fileSystem.lstat(path))
                switch field {
                case .modified: return .number(stats?.mtimeMs)
                case .created: return .number(stats?.birthtimeMs)
                default:
                    guard let stats else { return .number(nil) }
                    guard stats.type == .directory else { return .number(stats.size) }
                    // A link to a folder has the link's own size, as its Size column shows; a folder has none.
                    let own = try? fileSystem.lstat(path)
                    return .number(own?.isSymbolicLink == true ? own?.size : nil)
                }
            }
        case .added:
            return paths.map { .number(fileSystem.addedMs($0)) }
        case .lastOpened:
            let reader = fileSystem.lastOpenedReader()
            return paths.map { .number(reader($0)) }
        case .dateTaken:
            let taken = DatesTaken.readMilliseconds(paths, qos: .utility)
            return zip(paths, taken).map { path, ms in
                if let ms { return .number(ms) }
                let created = ((try? fileSystem.stat(path)) ?? (try? fileSystem.lstat(path)))?.birthtimeMs
                return .number(created)
            }
        case .tags:
            return paths.map { .text(TagNameList.sorted(fileSystem.tagNames($0), order: .current)) }
        case .kind:
            // As the Kind column shows it, asked of the system once for each extension.
            return paths.map { .text(kindLabel(path: $0, fileSystem, kinds: kinds)) }
        }
    }
}
