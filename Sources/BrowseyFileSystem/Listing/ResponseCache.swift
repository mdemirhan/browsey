import BrowseyFoundation
import Foundation

/// What a cached directory snapshot answers: the request, which names the folder. The folder's path is told from
/// another byte for byte, so two folders whose names differ only in how an accent is spelled each have their listing.
public struct ListingKey: Sendable, Hashable {
    public var path: DiskPath
    public var includeHidden: Bool
    public var sortBy: DirectorySortKey
    public var sortDirection: SortDirection
    public var foldersFirst: Bool
    public var groupRead: DirectoryGroupRead
    /// The items' tags' names are read with them (`DirectoryEntry.tagNames`).
    public var tagNames: Bool
    /// The time zone Date Taken is read in, when the listing reads it (its order or its groups): one read in another
    /// zone answers another key, so a time zone change never gets the old zone's listing back. Nil otherwise.
    public var timeZoneID: String?

    public init(
        path: String, includeHidden: Bool = false, sortBy: DirectorySortKey = .name,
        sortDirection: SortDirection = .ascending, foldersFirst: Bool = true, groupRead: DirectoryGroupRead = .none,
        tagNames: Bool = false, timeZoneID: String? = nil
    ) {
        self.path = DiskPath(path)
        self.includeHidden = includeHidden
        self.sortBy = sortBy
        self.sortDirection = sortDirection
        self.foldersFirst = foldersFirst
        self.groupRead = groupRead
        self.tagNames = tagNames
        self.timeZoneID = timeZoneID
    }
}

public struct TreeKey: Sendable, Hashable {
    public var path: DiskPath
    public var includeHidden: Bool

    public init(path: String, includeHidden: Bool = false) {
        self.path = DiskPath(path)
        self.includeHidden = includeHidden
    }
}

/// A cache whose entries all live as long, oldest first: lookups and stores sweep expired entries from the head,
/// and storing sweeps any beyond the cap. Re-inserting a key moves it to the newest position.
struct TTLCache<Key: Hashable, Value> {
    private struct Slot {
        var expiresAt: Double
        var value: Value
        var sequence: Int
        var loadOrdinal: Int
    }

    private var slots: [Key: Slot] = [:]
    // Keys in the order they were stored; one whose slot has a newer sequence was stored again since.
    private var order: [(sequence: Int, key: Key)] = []
    private var head = 0
    private var nextSequence = 0
    let maxEntries: Int
    let ttl: Double

    init(maxEntries: Int, ttl: Double) {
        self.maxEntries = maxEntries
        self.ttl = ttl
    }

    var count: Int { slots.count }

    /// Sweeps expired entries from the oldest end of `order` (and, when `enforceCap`, any beyond `maxEntries`),
    /// stopping at the first entry kept.
    mutating func sweepExpired(now: Double, enforceCap: Bool = false) {
        while head < order.count {
            let (sequence, key) = order[head]
            guard let slot = slots[key], slot.sequence == sequence else {
                head += 1
                continue
            }
            if slot.expiresAt > now && (!enforceCap || slots.count <= maxEntries) { break }
            slots[key] = nil
            head += 1
        }
        if head > 1024 && head * 2 > order.count {
            order.removeFirst(head)
            head = 0
        }
    }

    /// Returns the fresh value for `key`, removing the slot if it has already expired.
    mutating func value(for key: Key, now: Double) -> Value? {
        guard let slot = slots[key] else { return nil }
        guard slot.expiresAt > now else {
            slots[key] = nil
            return nil
        }
        return slot.value
    }

    /// Stores the entries read at `readAt` (from load `loadOrdinal`), rejecting entries already expired at `now` and
    /// preventing an older load from overwriting a fresher cached entry for the same key, then sweeps once at `now`.
    mutating func store(
        _ entries: some Sequence<(Key, Value)>, readAt: Double, loadOrdinal: Int, now: Double
    ) {
        let expiresAt = readAt + ttl
        if expiresAt > now {
            for (key, value) in entries {
                if let existing = slots[key], existing.expiresAt > now,
                    existing.expiresAt > expiresAt
                        || (existing.expiresAt == expiresAt && existing.loadOrdinal > loadOrdinal)
                {
                    continue
                }
                nextSequence += 1
                slots[key] = Slot(
                    expiresAt: expiresAt, value: value, sequence: nextSequence, loadOrdinal: loadOrdinal)
                order.append((nextSequence, key))
            }
        }
        sweepExpired(now: now, enforceCap: true)
    }

    mutating func removeAll() {
        slots.removeAll()
        order.removeAll()
        head = 0
    }

    mutating func remove(_ key: Key) {
        slots[key] = nil
    }

    mutating func removeAll(where shouldRemove: (Key) -> Bool) {
        for key in slots.keys where shouldRemove(key) {
            slots[key] = nil
        }
    }
}

/// Answers kept for a few seconds so a window asking again, or two windows asking for the same folder, read
/// the disk once. A load that started before a clear is still returned to whoever asked, but only kept if no
/// clear happened while it was loading; a load that started before a folder was forgotten is kept unless what it read
/// was forgotten with it, so a change in one folder doesn't cost another folder loading at that moment its listing.
public final class ResponseCache: @unchecked Sendable {
    public static let ttlMilliseconds: Double = 3_000
    public static let maxDirectorySnapshots = 64
    public static let maxTreeChildren = 256
    public static let maxDirectoryMetadata = 5_000

    private struct State {
        /// Counts the clears and the folders forgotten. A load notes it when it begins, and keeps what it read only
        /// where nothing it read was cleared or forgotten since: where the stamp below is no later than its own.
        var generation = 0
        /// Strictly increasing ordinal assigned when a load begins, breaking ties between overlapping loads started at
        /// the same clock timestamp so an earlier load never overwrites a later load's answer.
        var nextLoadOrdinal = 0
        /// The generation of the last `clear`, which drops everything.
        var clearedAt = 0
        /// For each folder forgotten while loads were under way, the generation it was forgotten at: its listings.
        var listingsForgotten: [DiskPath: Int] = [:]
        /// The details of these items...
        var detailsForgotten: [DiskPath: Int] = [:]
        /// ...and of the items in these folders, with the folder's own.
        var contentsForgotten: [DiskPath: Int] = [:]
        /// How many loads begun at each generation are under way. A stamp no later than the oldest of them can't
        /// matter to any, so the stamps are only kept while loads are under way, and only those that can.
        var loading: [Int: Int] = [:]
        var directory: TTLCache<ListingKey, DirectorySnapshot>
        var tree: TTLCache<TreeKey, TreeChildren>
        var metadata: TTLCache<DiskPath, EntryMetadata>

        /// A load begins: its invalidation generation and start-order ordinal.
        mutating func beginLoad() -> (generation: Int, ordinal: Int) {
            loading[generation, default: 0] += 1
            nextLoadOrdinal += 1
            return (generation, nextLoadOrdinal)
        }

        /// The load begun at `begun` has ended, kept or not: the stamps no load still under way can need go.
        mutating func endLoad(_ begun: Int) {
            if let count = loading[begun], count > 1 {
                loading[begun] = count - 1
            } else {
                loading[begun] = nil
            }
            guard !listingsForgotten.isEmpty || !detailsForgotten.isEmpty || !contentsForgotten.isEmpty else { return }
            guard let oldest = loading.keys.min() else {
                listingsForgotten.removeAll()
                detailsForgotten.removeAll()
                contentsForgotten.removeAll()
                return
            }
            listingsForgotten = listingsForgotten.filter { $0.value > oldest }
            detailsForgotten = detailsForgotten.filter { $0.value > oldest }
            contentsForgotten = contentsForgotten.filter { $0.value > oldest }
        }

        /// Whether a listing of `folder` read by a load begun at `begun` may be kept.
        func keepsListing(of folder: DiskPath, begunAt begun: Int) -> Bool {
            clearedAt <= begun && (listingsForgotten[folder] ?? 0) <= begun
        }

        /// Whether the details of `item` read by a load begun at `begun` may be kept.
        func keepsDetails(of item: DiskPath, begunAt begun: Int) -> Bool {
            clearedAt <= begun && (detailsForgotten[item] ?? 0) <= begun && (contentsForgotten[item] ?? 0) <= begun
                && (contentsForgotten[item.parent] ?? 0) <= begun
        }
    }

    private let lock = NSLock()
    private var state: State
    private let clock: @Sendable () -> Double

    /// Milliseconds since the Mac started, the time it slept included.
    public static let monotonicMilliseconds: @Sendable () -> Double = {
        Double(clock_gettime_nsec_np(CLOCK_MONOTONIC)) / 1_000_000
    }

    /// `clock` tells the time in milliseconds; by default the time since the Mac started, its sleep counted
    /// (`CLOCK_MONOTONIC`, which a clock set back by hand or by the network doesn't move either), so a listing is never
    /// kept past its few seconds, nor counted fresh after a sleep of hours as the uptime, which stops in sleep, would.
    public init(clock: @escaping @Sendable () -> Double = ResponseCache.monotonicMilliseconds) {
        self.clock = clock
        state = State(
            directory: TTLCache(maxEntries: Self.maxDirectorySnapshots, ttl: Self.ttlMilliseconds),
            tree: TTLCache(maxEntries: Self.maxTreeChildren, ttl: Self.ttlMilliseconds),
            metadata: TTLCache(maxEntries: Self.maxDirectoryMetadata, ttl: Self.ttlMilliseconds))
    }

    private func withState<R>(_ body: (inout State) -> R) -> R {
        lock.lock()
        defer { lock.unlock() }
        return body(&state)
    }

    public func directorySnapshot(
        _ key: ListingKey, load: () async throws -> DirectorySnapshot
    ) async rethrows -> DirectorySnapshot {
        let now = clock()
        let (cached, loadInfo) = withState { state -> (DirectorySnapshot?, (generation: Int, ordinal: Int)?) in
            state.directory.sweepExpired(now: now)
            if let cached = state.directory.value(for: key, now: now) { return (cached, nil) }
            return (nil, state.beginLoad())
        }
        if let cached { return cached }
        let begun = loadInfo!
        let value: DirectorySnapshot
        do {
            value = try await load()
        } catch {
            withState { $0.endLoad(begun.generation) }
            throw error
        }
        withState { state in
            if state.keepsListing(of: key.path, begunAt: begun.generation) {
                state.directory.store([(key, value)], readAt: now, loadOrdinal: begun.ordinal, now: clock())
            }
            state.endLoad(begun.generation)
        }
        return value
    }

    public func treeChildren(
        _ key: TreeKey, load: () async throws -> TreeChildren
    ) async rethrows -> TreeChildren {
        let now = clock()
        let (cached, loadInfo) = withState { state -> (TreeChildren?, (generation: Int, ordinal: Int)?) in
            state.tree.sweepExpired(now: now)
            if let cached = state.tree.value(for: key, now: now) { return (cached, nil) }
            return (nil, state.beginLoad())
        }
        if let cached { return cached }
        let begun = loadInfo!
        let value: TreeChildren
        do {
            value = try await load()
        } catch {
            withState { $0.endLoad(begun.generation) }
            throw error
        }
        withState { state in
            if state.keepsListing(of: key.path, begunAt: begun.generation) {
                state.tree.store([(key, value)], readAt: now, loadOrdinal: begun.ordinal, now: clock())
            }
            state.endLoad(begun.generation)
        }
        return value
    }

    /// Item details are cached per path instead of per request because the views ask for overlapping ranges of
    /// rows as the user scrolls and changes layouts. `load` is handed the paths not kept.
    public func metadata(
        for paths: [String], load: ([String]) async throws -> [EntryMetadata]
    ) async rethrows -> [EntryMetadata] {
        let now = clock()
        let keys = paths.map(DiskPath.init)
        var found: [DiskPath: EntryMetadata] = [:]
        var missing: [String] = []
        let begun = withState { state -> (generation: Int, ordinal: Int)? in
            state.metadata.sweepExpired(now: now)
            for key in keys {
                if let cached = state.metadata.value(for: key, now: now) {
                    found[key] = cached
                } else {
                    missing.append(key.string)
                }
            }
            return missing.isEmpty ? nil : state.beginLoad()
        }
        if let begun {
            let items: [(DiskPath, EntryMetadata)]
            do {
                items = try await load(missing).map { (DiskPath($0.path), $0) }
            } catch {
                withState { $0.endLoad(begun.generation) }
                throw error
            }
            for (key, item) in items {
                found[key] = item
            }
            // Swept once for the whole batch: scrolling a large folder asks for one after another.
            withState { state in
                if state.clearedAt > begun.generation {
                    // Cleared since: nothing read is kept.
                } else if state.detailsForgotten.isEmpty && state.contentsForgotten.isEmpty {
                    state.metadata.store(items, readAt: now, loadOrdinal: begun.ordinal, now: clock())
                } else {
                    let kept = items.filter { state.keepsDetails(of: $0.0, begunAt: begun.generation) }
                    state.metadata.store(kept, readAt: now, loadOrdinal: begun.ordinal, now: clock())
                }
                state.endLoad(begun.generation)
            }
        }
        return keys.compactMap { found[$0] }
    }

    /// After a write: listings are read again.
    public func clear() {
        withState { state in
            state.generation += 1
            state.clearedAt = state.generation
            state.directory.removeAll()
            state.tree.removeAll()
            state.metadata.removeAll()
        }
    }

    /// Drops transient cached responses when macOS signals memory pressure.
    public func relieve(_ level: MemoryPressureLevel) {
        clear()
    }

    /// Signs the cache up with `pressure` so transient snapshots are dropped when memory is short.
    @MainActor public func relievesMemoryPressure(_ pressure: MemoryPressure = .shared) {
        pressure.subscribe(self) { [weak self] level in self?.relieve(level) }
    }

    /// After a change made outside the app to the folder at `folderPath`: its listings are read again, and
    /// the details of `changedPaths` in it. Nil says anything in it may have changed, or the folder itself
    /// (renamed or removed): the details of all in it are read again, and the listing of the folder holding
    /// it too. The listings of other folders, which other windows may be showing, are kept: a file growing
    /// in one folder doesn't slow every window. A folder is told from another byte for byte: one whose name differs
    /// only in how an accent is spelled is another folder, and keeps its listings.
    public func forgetFolderListings(_ folderPath: String, changedPaths: [String]?) {
        let folder = DiskPath(folderPath)
        let parent = folder.parent
        var listed: Set<DiskPath> = [folder]
        if changedPaths == nil && parent != folder {
            listed.insert(parent)
        }
        let changed = changedPaths?.map(DiskPath.init)
        withState { state in
            state.generation += 1
            // Loads under way keep what they read unless it was forgotten here; with none, nothing needs noting.
            if !state.loading.isEmpty {
                let stamp = state.generation
                for path in listed { state.listingsForgotten[path] = stamp }
                if let changed {
                    for path in changed { state.detailsForgotten[path] = stamp }
                } else {
                    state.contentsForgotten[folder] = stamp
                }
            }
            state.directory.removeAll { listed.contains($0.path) }
            state.tree.removeAll { listed.contains($0.path) }
            if let changed {
                for path in changed {
                    state.metadata.remove(path)
                }
            } else {
                state.metadata.removeAll { $0 == folder || $0.parent == folder }
            }
        }
    }

    /// The details kept of `paths` go, and a read of them under way keeps nothing: a read of their folder found them
    /// changed, though no change named them. The folder's listing, which that read made, stays.
    public func forgetDetails(of paths: [String]) {
        guard !paths.isEmpty else { return }
        let changed = paths.map(DiskPath.init)
        withState { state in
            state.generation += 1
            if !state.loading.isEmpty {
                let stamp = state.generation
                for path in changed { state.detailsForgotten[path] = stamp }
            }
            for path in changed { state.metadata.remove(path) }
        }
    }

    public struct Sizes: Sendable, Equatable {
        public var directorySnapshots: Int
        public var directoryMetadata: Int
        public var treeChildren: Int
    }

    public var sizes: Sizes {
        withState {
            Sizes(
                directorySnapshots: $0.directory.count, directoryMetadata: $0.metadata.count,
                treeChildren: $0.tree.count)
        }
    }

    /// How many folders and items forgotten are noted for loads under way, and how many loads are, for a test.
    var notedForLoads: (forgotten: Int, loading: Int) {
        withState {
            (
                $0.listingsForgotten.count + $0.detailsForgotten.count + $0.contentsForgotten.count,
                $0.loading.values.reduce(0, +)
            )
        }
    }
}
