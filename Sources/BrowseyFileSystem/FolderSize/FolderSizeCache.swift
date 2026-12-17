import Darwin
import Foundation

/// The folder sizes known. All are kept, with no cap: a measurement's sizes are what the folders inside it show,
/// and one let go would show none until the folder holding it is measured again. Only when macOS says memory is
/// very short are they all let go (`removeAll`, which `FolderSizeJobs` asks for).
///
/// Measuring a home folder stores about 176,000 sizes, and a large disk a million or more, all kept while the app
/// runs, so how they are kept is most of what folder sizes cost in memory. They are kept as a tree of folder names
/// in a few large blocks of memory, not as a path string for each folder. Kept as a dictionary from each path to
/// its size, with a set of the paths directly inside each folder to walk down from it, 1,000,000 folders like a
/// home folder's (paths of 163 bytes on average, 10 folders deep) took 507 MB in use and 572 MB of the process's
/// footprint; kept here, 85 MB and 93 MB, about 6 times less (176,000 folders: 73 MB to 13 MB; 100,000: 51 MB to
/// 8 MB). Of the dictionary's 507 MB, 278 MB were path strings, one for each folder and another for each folder
/// holding one (made as the key of its set), 160 MB the dictionary of sizes, and 68 MB the sets and their own
/// dictionary. Storing a million is 3.3 times as fast here (1.98 s to 0.61 s). One `get` is a quarter to a third
/// slower (0.43 µs against 0.32 µs), as it hashes the path one name at a time; `forEachPresent`, which answers what
/// the views ask for (`FolderSizeJobs.probeMany`, the folders of a listing), is a fifth faster (0.24 µs a folder
/// against 0.29 µs). The measurement, how it was made and what could skew it are in `docs/records/folder-size-cache/`.
///
/// What each part buys:
/// - A folder is a node of 64 bytes, its size, the device and the links to its parent, its children, its
///   siblings and the next node of its hash bucket, in blocks of 16,384 nodes (1 MiB) allocated as the cache
///   grows: nothing allocated for each folder. A node is named by its index, 32 bits, so a link takes 4 bytes,
///   and a folder's children are a list linked through its nodes, from which a child is taken in constant time.
/// - A node keeps its own name only, not its path, in a slab of names in 1 MiB blocks with no string object for
///   each; a path is put together again by walking up its parents (`entries`). A name let go leaves its bytes
///   dead in the slab; once more than 1 MiB of them are dead, and more than are live, the live names are copied
///   into new blocks and the old ones freed (`compactSlabIfNeeded`), so measuring again and again doesn't grow it.
/// - One hash table from a parent and a name to the node, chained through the nodes themselves (`hashNext`), with
///   4-byte buckets: no dictionary keyed by strings, and no set of children for each folder. It doubles when
///   three quarters full (`rehashIfNeeded`).
/// - A write's recording (`startRecording`) is a generation number stamped in each node stored while it runs,
///   not a set of paths: a new write adds one to the number, and a size is the write's when the two are equal.
/// - What doesn't fit a node's fields (counts past 4 billion, a device number or measurement past 32 bits, a
///   partial reason past the three known) goes to `wideStats`, and a name over 65,535 bytes to `oversizedNames`:
///   nothing is lost, and the node stays 64 bytes for every ordinary folder.
/// - `forEachPresent` keeps the folder it last found (a parent cursor), so a listing's folders, siblings one after
///   another, are each found by hashing their own name only; that is why it is faster though one `get` is slower.
/// - When the last size is forgotten, the blocks, the buckets and the free list grown are given back
///   (`resetEmptyStorageIfNeeded`), as `removeAll` gives them back.
public final class FolderSizeCache {
    // 64-byte fixed node record: zero heap allocations per folder and O(1) sibling unlinking.
    private struct Node {
        var sizeBytes: Int64 = 0
        var diskBytes: Int64 = 0
        var fileCount: UInt32 = 0
        var folderCount: UInt32 = 0
        var dev: Int32 = 0
        var measurement: Int32 = 0
        var parent: Int32 = -1
        var firstChild: Int32 = -1
        var prevSibling: Int32 = -1
        var nextSibling: Int32 = -1
        var hashNext: Int32 = -1
        /// Packed `(chunkIndex << 20) | byteOffset` into `slabChunks` when `!hasOversizedName`.
        var nameOffset: UInt32 = 0
        var nameLen: UInt16 = 0
        /// Matches `recordingGeneration` when this node was stored during the active write recording.
        var recordedGen: UInt16 = 0
        var flags: UInt32 = 0
    }

    private static let flagHasSize: UInt32 = 1 << 0
    private static let flagHasDev: UInt32 = 1 << 1
    private static let flagLive: UInt32 = 1 << 2
    private static let flagHasWideStats: UInt32 = 1 << 3
    private static let flagHasOversizedName: UInt32 = 1 << 4
    private static let partialShift: UInt32 = 8
    private static let partialInlineMask: Int32 = 0x7

    private static let nodeChunkShift = 14  // 16,384 nodes per chunk (~1 MiB)
    private static let nodeChunkSize = 1 << nodeChunkShift
    private static let nodeChunkMask = nodeChunkSize - 1

    private static let slabChunkShift = 20  // 1 MiB per name slab chunk
    private static let slabChunkSize = 1 << slabChunkShift
    private static let slabChunkMask = slabChunkSize - 1
    private static let maxSlabChunks = 1 << (32 - slabChunkShift)  // 4,096 chunks = 4 GiB

    private static let compactionThresholdBytes = 1 << 20  // 1 MiB minimum dead bytes before compacting
    private static let initialBucketCount = 64

    /// Virtual root for `""` and parent of every absolute path starting with `'/'`.
    private static let absoluteRoot: Int32 = 0
    /// Virtual parent of every non-empty relative path not starting with `'/'`.
    private static let relativeRoot: Int32 = 1

    private static let slash = UInt8(ascii: "/")

    private var nodeChunks: [UnsafeMutablePointer<Node>] = []
    private var nodeCount: Int = 2  // 0 = absoluteRoot (""), 1 = relativeRoot
    private var liveNodeCount: Int = 0
    private var freeList: [Int32] = []

    private var slabChunks: [UnsafeMutablePointer<UInt8>] = []
    private var slabUsedInLast: Int = 0
    private var slabLiveBytes: Int = 0
    private var slabDeadBytes: Int = 0
    private(set) var slabCompactionCount: Int = 0

    private var buckets: [Int32] = Array(repeating: -1, count: initialBucketCount)
    private let hashSeed: UInt64 = UInt64.random(in: 1...UInt64.max)

    /// Rare lossless side storage for stats whose counts/dev/measurement/partial exceed compact inline widths.
    private var wideStats: [Int32: FolderSizeStats] = [:]
    /// Rare lossless side storage for component names longer than `UInt16.max` (or if slab exceeds 4 GiB).
    private var oversizedNames: [Int32: [UInt8]] = [:]

    private(set) public var size: Int = 0

    private var recordingActive = false
    private var recordingGeneration: UInt16 = 0
    /// How many sizes are noted (see `startRecording`): never more than are kept.
    private(set) public var recordedCount: Int = 0
    /// Monotonically incremented whenever node allocation, release, or storage reset changes node identity.
    private var structuralVersion: UInt64 = 0

    public init() {
        allocateInitialStorage()
    }

    deinit {
        deallocateAllChunks()
    }

    private func allocateInitialStorage() {
        let firstNodes = UnsafeMutablePointer<Node>.allocate(capacity: Self.nodeChunkSize)
        firstNodes.advanced(by: Int(Self.absoluteRoot)).initialize(to: Node(flags: Self.flagLive))
        firstNodes.advanced(by: Int(Self.relativeRoot)).initialize(to: Node(flags: Self.flagLive))
        nodeChunks = [firstNodes]
        nodeCount = 2
        liveNodeCount = 0
        freeList = []

        slabChunks = [UnsafeMutablePointer<UInt8>.allocate(capacity: Self.slabChunkSize)]
        slabUsedInLast = 0
        slabLiveBytes = 0
        slabDeadBytes = 0

        buckets = Array(repeating: -1, count: Self.initialBucketCount)
        wideStats = [:]
        oversizedNames = [:]
    }

    private func deallocateAllChunks() {
        for chunk in nodeChunks { chunk.deallocate() }
        for chunk in slabChunks { chunk.deallocate() }
        nodeChunks = []
        slabChunks = []
    }

    // MARK: Public API

    public func has(_ path: String) -> Bool {
        let id = findNode(path)
        guard id >= 0 else { return false }
        return (nodePtr(id).pointee.flags & Self.flagHasSize) != 0
    }

    public func get(_ path: String) -> FolderSizeStats? {
        let id = findNode(path)
        guard id >= 0 else { return nil }
        return readStats(id)
    }

    /// Visits every path in `paths` that currently has a stored size, reusing the resolved parent node across
    /// consecutive siblings (the common pattern in folder-listing probes) without exposing internal node IDs.
    func forEachPresent(in paths: [String], _ body: (String, FolderSizeStats) -> Void) {
        var cachedParentBytes: [UInt8] = []
        var cachedParentID: Int32 = -1
        var hasCachedParent = false
        var cachedVersion = structuralVersion

        for path in paths {
            if hasCachedParent && structuralVersion != cachedVersion {
                hasCachedParent = false
            }
            var copy = path
            let id: Int32 = copy.withUTF8 { buf in
                guard let base = buf.baseAddress else { return Self.absoluteRoot }
                let count = buf.count
                if count > 1 && base[0] == Self.slash {
                    var lastSlash = count - 1
                    while lastSlash > 0 && base[lastSlash] != Self.slash {
                        lastSlash -= 1
                    }
                    if lastSlash > 0 {
                        let parentMatches: Bool
                        if hasCachedParent && cachedParentBytes.count == lastSlash {
                            parentMatches = cachedParentBytes.withUnsafeBufferPointer { cached in
                                memcmp(cached.baseAddress!, base, lastSlash) == 0
                            }
                        } else {
                            parentMatches = false
                        }
                        if !parentMatches {
                            cachedParentID = findNode(utf8: base, count: lastSlash)
                            cachedParentBytes.removeAll(keepingCapacity: true)
                            cachedParentBytes.append(contentsOf: UnsafeBufferPointer(start: base, count: lastSlash))
                            hasCachedParent = true
                            cachedVersion = structuralVersion
                        }
                        guard cachedParentID >= 0 else { return -1 }
                        let childStart = lastSlash + 1
                        let childLen = count - childStart
                        let childPtr = childLen > 0 ? (base + childStart) : base
                        return lookupChild(parent: cachedParentID, ptr: childPtr, len: childLen)
                    }
                }
                return findNode(utf8: base, count: count)
            }
            if id >= 0, let stats = readStats(id) {
                body(path, stats)
            }
        }
    }

    public func entries() -> [(path: String, stats: FolderSizeStats)] {
        var result: [(path: String, stats: FolderSizeStats)] = []
        result.reserveCapacity(size)
        for index in 0..<nodeCount {
            let id = Int32(index)
            guard let stats = readStats(id) else { continue }
            result.append((path: reconstructPath(of: id), stats: stats))
        }
        return result
    }

    /// A size measured.
    public func store(_ path: String, _ stats: FolderSizeStats) {
        let id = ensureNode(path)
        writeStats(id, stats, markRecorded: true)
    }

    /// A size changed where it is kept (something taken off it), not as one measured.
    public func set(_ path: String, _ stats: FolderSizeStats) {
        let id = findNode(path)
        if id >= 0 && (nodePtr(id).pointee.flags & Self.flagHasSize) != 0 {
            writeStats(id, stats, markRecorded: false)
        } else {
            store(path, stats)
        }
    }

    @discardableResult
    public func delete(_ path: String) -> Bool {
        let id = findNode(path)
        guard id >= 0 else { return false }
        return deleteNode(id)
    }

    /// The sizes a change at `changedPaths` may have made wrong: of the folders holding one, and of what is
    /// at or inside one (as `WriteEffects.isAffectedByChange`). Each folder holding a change is looked at
    /// once, and only the sizes inside a change are walked. Returns the folders holding a change, and the changes,
    /// whose sizes were forgotten.
    @discardableResult
    public func forgetAffected(_ changedPaths: [String]) -> [String] {
        var looked = Set<PathKey>()
        var forgotten: [String] = []
        for changed in changedPaths {
            Self.forEachHolder(of: changed, looked: &looked) { holder in
                if delete(holder) { forgotten.append(holder) }
            }
            if has(changed) { forgotten.append(changed) }
            forgetAtOrInsideOne(changed)
        }
        return forgotten
    }

    /// Every size let go, as when macOS is very short of memory: each folder is measured again when next asked for. A
    /// write that runs goes on noting what is stored from now on.
    public func removeAll() {
        deallocateAllChunks()
        size = 0
        recordedCount = 0
        allocateInitialStorage()
        structuralVersion &+= 1
    }

    /// The sizes of `paths` and of everything inside them.
    public func forgetAtOrInside(_ paths: [String]) {
        for path in paths {
            forgetAtOrInsideOne(path)
        }
    }

    /// Items renamed, each within its folder (`from` and `to` hold the same folder, spelled the same): the sizes at and
    /// inside `from` are at and inside `to` now, and what was stored at and inside `to` before is forgotten (left from
    /// an item that had the name before). Each folder keeps its size and measurement, and the folders inside it follow
    /// it whatever their number, as it is only renamed where it is kept. Several are moved through names no item can
    /// have (they hold a NUL), so names swapped among them, or going round, move each size once. When a pair's two
    /// paths aren't two names in one folder, or a path of one pair is inside a path of another (where the inner one
    /// went then depends on the order they were renamed in), every pair is forgotten at both paths.
    public func rename(_ moves: [(from: String, to: String)]) {
        guard moves.allSatisfy({ Self.isRenameInOneFolder($0.from, $0.to) }) else {
            forgetAtOrInside(moves.flatMap { [$0.from, $0.to] })
            return
        }
        let valid = moves
        if valid.count > 1 {
            let paths = valid.flatMap { [$0.from, $0.to] }
            let named = Set(paths.map(PathKey.init))
            let nested = paths.contains { path in
                var inside = false
                var none = Set<PathKey>()
                Self.forEachHolder(of: path, looked: &none) { holder in
                    if !inside, named.contains(PathKey(holder)) { inside = true }
                }
                return inside
            }
            if nested {
                forgetAtOrInside(valid.flatMap { [$0.from, $0.to] })
                return
            }
        }
        if valid.count == 1 {
            relabel(valid[0].from, to: valid[0].to)
            return
        }
        // Each aside in the folder of its item: "<folder>/\0<n>".
        let aside = valid.enumerated().map { index, move in
            let folder = move.from.utf8[...move.from.utf8.lastIndex(of: Self.slash)!]
            return String(decoding: folder, as: UTF8.self) + "\u{0}\(index)"
        }
        for (move, path) in zip(valid, aside) {
            relabel(move.from, to: path)
        }
        for (move, path) in zip(valid, aside) {
            relabel(path, to: move.to)
        }
    }

    /// Whether `from` and `to` are two names in one folder, spelled the same in both, neither ending in "/".
    private static func isRenameInOneFolder(_ from: String, _ to: String) -> Bool {
        guard let fromEnd = from.utf8.lastIndex(of: slash), let toEnd = to.utf8.lastIndex(of: slash),
            from.utf8.last != slash, to.utf8.last != slash, !from.utf8.elementsEqual(to.utf8)
        else { return false }
        return from.utf8[..<fromEnd].elementsEqual(to.utf8[..<toEnd])
    }

    /// The node at `from` given the last name of `to`, in the same folder, after what is at and inside `to` is
    /// forgotten. Nothing stored at or inside `from` leaves `to` with nothing.
    private func relabel(_ from: String, to: String) {
        forgetAtOrInsideOne(to)
        let id = findNode(from)
        guard id > Self.relativeRoot else { return }
        let name = Array(to.utf8[to.utf8.index(after: to.utf8.lastIndex(of: Self.slash)!)...])
        unlinkFromHashTable(id)
        let np = nodePtr(id)
        if (np.pointee.flags & Self.flagHasOversizedName) != 0 {
            oversizedNames.removeValue(forKey: id)
            np.pointee.flags &= ~Self.flagHasOversizedName
        } else {
            slabLiveBytes -= Int(np.pointee.nameLen)
            slabDeadBytes += Int(np.pointee.nameLen)
        }
        let stored = name.withUnsafeBufferPointer { buffer in
            allocateName(buffer.baseAddress!, len: buffer.count, for: id)
        }
        np.pointee.nameOffset = stored.offset
        np.pointee.nameLen = stored.len
        if stored.oversized {
            np.pointee.flags |= Self.flagHasOversizedName
        }
        let bucket = Int(hashOfNode(id) & UInt64(buckets.count - 1))
        np.pointee.hashNext = buckets[bucket]
        buckets[bucket] = id
        structuralVersion &+= 1
        compactSlabIfNeeded()
    }

    /// From now on, what is stored is noted, until `stopRecording`: what was stored while a write ran may
    /// have been measured after it removed something.
    public func startRecording() {
        recordingActive = true
        recordedCount = 0
        if recordingGeneration == UInt16.max {
            for index in 0..<nodeCount {
                nodePtr(Int32(index)).pointee.recordedGen = 0
            }
            recordingGeneration = 1
        } else {
            recordingGeneration &+= 1
        }
    }

    public func stopRecording() {
        recordingActive = false
        recordedCount = 0
    }

    /// Of the sizes stored since `startRecording`, those of the folders holding one of `paths` (and of
    /// `paths` themselves, with `atToo`), forgotten.
    public func forgetRecordedHolding(_ paths: [String], atToo: Bool) {
        guard recordingActive, recordedCount > 0 else { return }
        var looked = Set<PathKey>()
        for path in paths {
            Self.forEachHolder(of: path, looked: &looked) { candidate in
                let id = findNode(candidate)
                if id >= 0, isRecorded(id) {
                    _ = deleteNode(id)
                }
            }
            if atToo {
                let id = findNode(path)
                if id >= 0, isRecorded(id) {
                    _ = deleteNode(id)
                }
            }
        }
    }

    /// Of the sizes stored since `startRecording`, those at and inside `paths`, forgotten.
    public func forgetRecordedAtOrInside(_ paths: [String]) {
        guard recordingActive, recordedCount > 0 else { return }
        for path in paths {
            let top = findNode(path)
            guard top > Self.relativeRoot else { continue }
            var recorded: [Int32] = []
            var stack = [top]
            while let id = stack.popLast() {
                if isRecorded(id) { recorded.append(id) }
                pushChildren(of: id, onto: &stack)
            }
            // Deepest first, so a folder emptied is let go before the one holding it is looked at.
            for id in recorded.reversed() {
                _ = deleteNode(id)
            }
        }
    }

    /// The stored sizes a walk of `path` can take instead of walking them: those inside it whose folder holding them
    /// has none, found by going down only through folders without a size. A size with no disk is left out, as a walk
    /// takes only sizes of its own disk. None for `/`, which no measurement made by itself walks.
    func frontier(inside path: String) -> [KnownFolderSize] {
        var folder = path
        while folder.utf8.count > 1 && folder.utf8.last == Self.slash { folder.removeLast() }
        guard !folder.isEmpty, folder != "/" else { return [] }
        let root = findNode(folder)
        guard root >= 0 else { return [] }
        var found: [KnownFolderSize] = []
        var stack: [Int32] = []
        pushChildren(of: root, onto: &stack)
        while let id = stack.popLast() {
            if let stats = readStats(id) {
                if let dev = stats.dev {
                    found.append(
                        KnownFolderSize(
                            path: reconstructPath(of: id),
                            totals: FolderTotals(
                                sizeBytes: stats.sizeBytes, diskBytes: stats.diskBytes, fileCount: stats.fileCount,
                                folderCount: stats.folderCount, partial: stats.partial),
                            dev: dev))
                }
            } else {
                pushChildren(of: id, onto: &stack)
            }
        }
        return found
    }

    private func pushChildren(of id: Int32, onto stack: inout [Int32]) {
        var child = nodePtr(id).pointee.firstChild
        while child != -1 {
            stack.append(child)
            child = nodePtr(child).pointee.nextSibling
        }
    }

    /// The sizes a walk took instead of walking (`paths`) join its measurement: each one still stored, and the sizes
    /// inside it stored under the same measurement as it, going down only through those, take `measurement`. The walk
    /// counted them whole, so a delete under one can be taken off the walk's total. Changed in place, not noted as
    /// stored during a write (they were stored before it).
    func joinMeasurement(_ paths: [String], _ measurement: Int) {
        var stack: [Int32] = []
        let inline = measurement >= Int(Int32.min) && measurement <= Int(Int32.max)
        for path in paths {
            let id = findNode(path)
            guard id >= 0, let stats = readStats(id), stats.measurement != measurement else { continue }
            let old = stats.measurement
            stack.append(id)
            while let current = stack.popLast() {
                let np = nodePtr(current)
                let flags = np.pointee.flags
                guard (flags & Self.flagHasSize) != 0 else { continue }
                // Most sizes are kept in the node itself: only the number changes, read and written in place.
                if inline && (flags & Self.flagHasWideStats) == 0 {
                    guard Int(np.pointee.measurement) == old else { continue }
                    np.pointee.measurement = Int32(measurement)
                } else {
                    guard var stats = readStats(current), stats.measurement == old else { continue }
                    stats.measurement = measurement
                    writeStats(current, stats, markRecorded: false)
                }
                pushChildren(of: current, onto: &stack)
            }
        }
    }

    // MARK: Test diagnostics

    var nodeChunkCount: Int { nodeChunks.count }
    var slabChunkCount: Int { slabChunks.count }
    var bucketCount: Int { buckets.count }
    var slabDeadByteCount: Int { slabDeadBytes }
    var wideStatsCount: Int { wideStats.count }
    var oversizedNameCount: Int { oversizedNames.count }

    func setRecordingGenerationForTesting(_ generation: UInt16) {
        recordingGeneration = generation
    }

    // MARK: Internal tree & arena operations

    @inline(__always)
    private func nodePtr(_ id: Int32) -> UnsafeMutablePointer<Node> {
        let index = Int(id)
        return nodeChunks[index >> Self.nodeChunkShift] + (index & Self.nodeChunkMask)
    }

    @inline(__always)
    private func slabNamePtr(_ packedOffset: UInt32) -> UnsafePointer<UInt8> {
        let chunkIdx = Int(packedOffset >> Self.slabChunkShift)
        let offset = Int(packedOffset & UInt32(Self.slabChunkMask))
        return UnsafePointer(slabChunks[chunkIdx] + offset)
    }

    @inline(__always)
    private func isRecorded(_ id: Int32) -> Bool {
        recordingActive && nodePtr(id).pointee.recordedGen == recordingGeneration
    }

    private func readStats(_ id: Int32) -> FolderSizeStats? {
        let node = nodePtr(id).pointee
        guard (node.flags & Self.flagHasSize) != 0 else { return nil }
        if (node.flags & Self.flagHasWideStats) != 0 {
            return wideStats[id]
        }
        return FolderSizeStats(
            sizeBytes: node.sizeBytes,
            diskBytes: node.diskBytes,
            fileCount: Int(node.fileCount),
            folderCount: Int(node.folderCount),
            dev: (node.flags & Self.flagHasDev) != 0 ? Int64(node.dev) : nil,
            measurement: Int(node.measurement),
            partial: FolderSizePartial(rawValue: Int32((node.flags >> Self.partialShift) & 0x7)))
    }

    private static func fitsInline(_ stats: FolderSizeStats) -> Bool {
        guard stats.fileCount >= 0 && stats.fileCount <= Int(UInt32.max),
            stats.folderCount >= 0 && stats.folderCount <= Int(UInt32.max),
            stats.measurement >= Int(Int32.min) && stats.measurement <= Int(Int32.max),
            (stats.partial.rawValue & ~partialInlineMask) == 0
        else { return false }
        if let dev = stats.dev, dev < Int64(Int32.min) || dev > Int64(Int32.max) {
            return false
        }
        return true
    }

    private func writeStats(_ id: Int32, _ stats: FolderSizeStats, markRecorded: Bool) {
        let np = nodePtr(id)
        let hadSize = (np.pointee.flags & Self.flagHasSize) != 0
        if !hadSize { size += 1 }

        // Preserve live/oversizedName bits while rewriting stats bits.
        var flags = (np.pointee.flags & (Self.flagLive | Self.flagHasOversizedName)) | Self.flagHasSize
        if Self.fitsInline(stats) {
            if (np.pointee.flags & Self.flagHasWideStats) != 0 {
                wideStats.removeValue(forKey: id)
            }
            np.pointee.sizeBytes = stats.sizeBytes
            np.pointee.diskBytes = stats.diskBytes
            np.pointee.fileCount = UInt32(stats.fileCount)
            np.pointee.folderCount = UInt32(stats.folderCount)
            if let dev = stats.dev {
                np.pointee.dev = Int32(dev)
                flags |= Self.flagHasDev
            } else {
                np.pointee.dev = 0
            }
            np.pointee.measurement = Int32(stats.measurement)
            flags |= UInt32(stats.partial.rawValue & Self.partialInlineMask) << Self.partialShift
        } else {
            flags |= Self.flagHasWideStats
            wideStats[id] = stats
        }
        np.pointee.flags = flags

        if markRecorded && recordingActive && np.pointee.recordedGen != recordingGeneration {
            np.pointee.recordedGen = recordingGeneration
            recordedCount += 1
        }
    }

    @inline(__always)
    private func hashKey(parent: Int32, ptr: UnsafePointer<UInt8>, len: Int) -> UInt64 {
        var h = hashSeed ^ UInt64(bitPattern: Int64(parent))
        h = (h ^ (h >> 30)) &* 0xBF58_476D_1CE4_E5B9
        for index in 0..<len {
            h ^= UInt64(ptr[index])
            h = h &* 0x0000_0100_0000_01B3
        }
        return h ^ (h >> 31)
    }

    private func nodeNameEquals(_ id: Int32, ptr: UnsafePointer<UInt8>, len: Int) -> Bool {
        let node = nodePtr(id).pointee
        if (node.flags & Self.flagHasOversizedName) != 0 {
            guard let bytes = oversizedNames[id], bytes.count == len else { return false }
            return len == 0 || bytes.withUnsafeBufferPointer { memcmp($0.baseAddress!, ptr, len) == 0 }
        }
        guard Int(node.nameLen) == len else { return false }
        return len == 0 || memcmp(slabNamePtr(node.nameOffset), ptr, len) == 0
    }

    private func hashOfNode(_ id: Int32) -> UInt64 {
        let node = nodePtr(id).pointee
        if (node.flags & Self.flagHasOversizedName) != 0 {
            let bytes = oversizedNames[id] ?? []
            return bytes.withUnsafeBufferPointer { buf in
                guard let base = buf.baseAddress else {
                    return hashKey(parent: node.parent, ptr: slabChunks[0], len: 0)
                }
                return hashKey(parent: node.parent, ptr: base, len: buf.count)
            }
        }
        return hashKey(parent: node.parent, ptr: slabNamePtr(node.nameOffset), len: Int(node.nameLen))
    }

    @inline(__always)
    private func lookupChild(parent: Int32, ptr: UnsafePointer<UInt8>, len: Int) -> Int32 {
        let mask = buckets.count - 1
        let bucket = Int(hashKey(parent: parent, ptr: ptr, len: len) & UInt64(mask))
        var cur = buckets[bucket]
        while cur != -1 {
            let node = nodePtr(cur).pointee
            if node.parent == parent && nodeNameEquals(cur, ptr: ptr, len: len) {
                return cur
            }
            cur = node.hashNext
        }
        return -1
    }

    private func rehashIfNeeded() {
        guard liveNodeCount * 4 >= buckets.count * 3 else { return }
        let newCap = buckets.count * 2
        var newBuckets = Array(repeating: Int32(-1), count: newCap)
        let mask = newCap - 1
        for index in 2..<nodeCount {
            let id = Int32(index)
            let np = nodePtr(id)
            guard (np.pointee.flags & Self.flagLive) != 0 else { continue }
            let bucket = Int(hashOfNode(id) & UInt64(mask))
            np.pointee.hashNext = newBuckets[bucket]
            newBuckets[bucket] = id
        }
        buckets = newBuckets
    }

    private func allocateName(_ ptr: UnsafePointer<UInt8>, len: Int, for id: Int32) -> (
        offset: UInt32, len: UInt16, oversized: Bool
    ) {
        if len == 0 {
            return (0, 0, false)
        }
        if len > Int(UInt16.max) || len > Self.slabChunkSize {
            oversizedNames[id] = Array(UnsafeBufferPointer(start: ptr, count: len))
            return (0, 0, true)
        }
        if slabUsedInLast + len > Self.slabChunkSize {
            if slabChunks.count >= Self.maxSlabChunks {
                oversizedNames[id] = Array(UnsafeBufferPointer(start: ptr, count: len))
                return (0, 0, true)
            }
            slabChunks.append(UnsafeMutablePointer<UInt8>.allocate(capacity: Self.slabChunkSize))
            slabUsedInLast = 0
        }
        let chunkIdx = slabChunks.count - 1
        let offset = slabUsedInLast
        memcpy(slabChunks[chunkIdx] + offset, ptr, len)
        slabUsedInLast += len
        slabLiveBytes += len
        return (UInt32((chunkIdx << Self.slabChunkShift) | offset), UInt16(len), false)
    }

    private func insertChild(parent: Int32, ptr: UnsafePointer<UInt8>, len: Int) -> Int32 {
        rehashIfNeeded()
        let id: Int32
        let isFreshSlot: Bool
        if let reused = freeList.popLast() {
            id = reused
            isFreshSlot = false
        } else {
            precondition(nodeCount < Int(Int32.max), "FolderSizeCache node ID space exhausted")
            if nodeCount == nodeChunks.count * Self.nodeChunkSize {
                nodeChunks.append(UnsafeMutablePointer<Node>.allocate(capacity: Self.nodeChunkSize))
            }
            id = Int32(nodeCount)
            nodeCount += 1
            isFreshSlot = true
        }

        let nameStorage = allocateName(ptr, len: len, for: id)
        let mask = buckets.count - 1
        let bucket = Int(hashKey(parent: parent, ptr: ptr, len: len) & UInt64(mask))

        let parentPtr = nodePtr(parent)
        let oldFirst = parentPtr.pointee.firstChild
        let flags = Self.flagLive | (nameStorage.oversized ? Self.flagHasOversizedName : 0)
        let newNode = Node(
            parent: parent,
            firstChild: -1,
            prevSibling: -1,
            nextSibling: oldFirst,
            hashNext: buckets[bucket],
            nameOffset: nameStorage.offset,
            nameLen: nameStorage.len,
            recordedGen: 0,
            flags: flags)
        if isFreshSlot {
            nodePtr(id).initialize(to: newNode)
        } else {
            nodePtr(id).pointee = newNode
        }
        if oldFirst != -1 {
            nodePtr(oldFirst).pointee.prevSibling = id
        }
        parentPtr.pointee.firstChild = id
        buckets[bucket] = id
        liveNodeCount += 1
        structuralVersion &+= 1
        return id
    }

    private func findNode(_ path: String) -> Int32 {
        var copy = path
        return copy.withUTF8 { buf in
            guard let base = buf.baseAddress else { return Self.absoluteRoot }
            return findNode(utf8: base, count: buf.count)
        }
    }

    private func findNode(utf8 base: UnsafePointer<UInt8>, count: Int) -> Int32 {
        if count == 0 { return Self.absoluteRoot }
        var cur: Int32
        var compStart: Int
        if base[0] == Self.slash {
            cur = Self.absoluteRoot
            compStart = 1
        } else {
            cur = Self.relativeRoot
            compStart = 0
        }
        var index = compStart
        while index <= count {
            if index == count || base[index] == Self.slash {
                let len = index - compStart
                let ptr = len > 0 ? (base + compStart) : base
                cur = lookupChild(parent: cur, ptr: ptr, len: len)
                if cur == -1 { return -1 }
                compStart = index + 1
            }
            index += 1
        }
        return cur
    }

    private func ensureNode(_ path: String) -> Int32 {
        var copy = path
        return copy.withUTF8 { buf in
            guard let base = buf.baseAddress else { return Self.absoluteRoot }
            let count = buf.count
            if count == 0 { return Self.absoluteRoot }
            var cur: Int32
            var compStart: Int
            if base[0] == Self.slash {
                cur = Self.absoluteRoot
                compStart = 1
            } else {
                cur = Self.relativeRoot
                compStart = 0
            }
            var index = compStart
            while index <= count {
                if index == count || base[index] == Self.slash {
                    let len = index - compStart
                    let ptr = len > 0 ? (base + compStart) : base
                    let next = lookupChild(parent: cur, ptr: ptr, len: len)
                    cur = next != -1 ? next : insertChild(parent: cur, ptr: ptr, len: len)
                    compStart = index + 1
                }
                index += 1
            }
            return cur
        }
    }

    private func unlinkFromHashTable(_ id: Int32) {
        let mask = buckets.count - 1
        let bucket = Int(hashOfNode(id) & UInt64(mask))
        var prev: Int32 = -1
        var cur = buckets[bucket]
        while cur != -1 {
            if cur == id {
                let next = nodePtr(id).pointee.hashNext
                if prev == -1 {
                    buckets[bucket] = next
                } else {
                    nodePtr(prev).pointee.hashNext = next
                }
                return
            }
            prev = cur
            cur = nodePtr(cur).pointee.hashNext
        }
    }

    private func releaseStructuralNode(_ id: Int32) {
        let np = nodePtr(id)
        unlinkFromHashTable(id)
        if (np.pointee.flags & Self.flagHasOversizedName) != 0 {
            oversizedNames.removeValue(forKey: id)
        } else {
            let len = Int(np.pointee.nameLen)
            slabLiveBytes -= len
            slabDeadBytes += len
        }
        if (np.pointee.flags & Self.flagHasWideStats) != 0 {
            wideStats.removeValue(forKey: id)
        }
        np.pointee.flags = 0
        np.pointee.recordedGen = 0
        np.pointee.parent = -1
        np.pointee.firstChild = -1
        np.pointee.prevSibling = -1
        np.pointee.nextSibling = -1
        np.pointee.hashNext = -1
        liveNodeCount -= 1
        freeList.append(id)
        structuralVersion &+= 1
    }

    private func deleteNode(_ id: Int32) -> Bool {
        let np = nodePtr(id)
        guard (np.pointee.flags & Self.flagHasSize) != 0 else { return false }
        np.pointee.flags &= ~Self.flagHasSize
        size -= 1
        if recordingActive && np.pointee.recordedGen == recordingGeneration {
            np.pointee.recordedGen = 0
            recordedCount -= 1
        }
        if (np.pointee.flags & Self.flagHasWideStats) != 0 {
            wideStats.removeValue(forKey: id)
            np.pointee.flags &= ~Self.flagHasWideStats
        }
        if id > Self.relativeRoot && np.pointee.firstChild == -1 {
            pruneUpIfEmpty(id)
        }
        if size == 0 && liveNodeCount == 0 {
            resetEmptyStorageIfNeeded()
        } else {
            compactSlabIfNeeded()
        }
        return true
    }

    private func pruneUpIfEmpty(_ startID: Int32) {
        var cur = startID
        while cur > Self.relativeRoot {
            let np = nodePtr(cur)
            if (np.pointee.flags & Self.flagHasSize) != 0 || np.pointee.firstChild != -1 {
                return
            }
            let parent = np.pointee.parent
            let prev = np.pointee.prevSibling
            let next = np.pointee.nextSibling
            // O(1) doubly linked unlink.
            if prev != -1 {
                nodePtr(prev).pointee.nextSibling = next
            } else {
                nodePtr(parent).pointee.firstChild = next
            }
            if next != -1 {
                nodePtr(next).pointee.prevSibling = prev
            }
            releaseStructuralNode(cur)
            cur = parent
        }
    }

    private func forgetAtOrInsideOne(_ path: String) {
        _ = delete(path)
        // What is inside "/a/" is what is inside "/a"; what is inside "/" is every non-empty absolute path (under "").
        let folder: String
        if path.utf8.last == Self.slash {
            folder = String(path[..<path.utf8.index(before: path.utf8.endIndex)])
        } else {
            folder = path
        }
        let folderID = findNode(folder)
        guard folderID >= 0 else { return }

        let firstChild = nodePtr(folderID).pointee.firstChild
        guard firstChild != -1 else { return }

        // Detach the entire descendant forest in O(1) and reclaim iteratively (no recursion limit).
        nodePtr(folderID).pointee.firstChild = -1
        var stack: [Int32] = []
        var sibling = firstChild
        while sibling != -1 {
            let next = nodePtr(sibling).pointee.nextSibling
            stack.append(sibling)
            sibling = next
        }
        while let current = stack.popLast() {
            let np = nodePtr(current)
            var child = np.pointee.firstChild
            while child != -1 {
                let next = nodePtr(child).pointee.nextSibling
                stack.append(child)
                child = next
            }
            if (np.pointee.flags & Self.flagHasSize) != 0 {
                size -= 1
                if recordingActive && np.pointee.recordedGen == recordingGeneration {
                    recordedCount -= 1
                }
            }
            releaseStructuralNode(current)
        }

        if folderID > Self.relativeRoot {
            pruneUpIfEmpty(folderID)
        }
        if size == 0 && liveNodeCount == 0 {
            resetEmptyStorageIfNeeded()
        } else {
            compactSlabIfNeeded()
        }
    }

    /// Releases grown chunks, buckets, and free-list capacity when the cache empties completely via deletions or
    /// subtree invalidations, without resetting active write-recording state.
    private func resetEmptyStorageIfNeeded() {
        if nodeChunks.count > 1 || slabChunks.count > 1 || buckets.count > Self.initialBucketCount {
            deallocateAllChunks()
            allocateInitialStorage()
            structuralVersion &+= 1
        } else if nodeCount > 2 || slabUsedInLast > 0 {
            nodeCount = 2
            freeList.removeAll(keepingCapacity: false)
            slabUsedInLast = 0
            slabLiveBytes = 0
            slabDeadBytes = 0
            structuralVersion &+= 1
        }
    }

    private func compactSlabIfNeeded() {
        guard slabDeadBytes >= Self.compactionThresholdBytes && slabDeadBytes > slabLiveBytes else { return }
        var newChunks = [UnsafeMutablePointer<UInt8>.allocate(capacity: Self.slabChunkSize)]
        var usedInLast = 0
        var newLiveBytes = 0

        for index in 2..<nodeCount {
            let id = Int32(index)
            let np = nodePtr(id)
            let flags = np.pointee.flags
            guard (flags & Self.flagLive) != 0, (flags & Self.flagHasOversizedName) == 0 else { continue }
            let len = Int(np.pointee.nameLen)
            if len == 0 {
                np.pointee.nameOffset = 0
                continue
            }
            if usedInLast + len > Self.slabChunkSize {
                newChunks.append(UnsafeMutablePointer<UInt8>.allocate(capacity: Self.slabChunkSize))
                usedInLast = 0
            }
            let chunkIdx = newChunks.count - 1
            memcpy(newChunks[chunkIdx] + usedInLast, slabNamePtr(np.pointee.nameOffset), len)
            np.pointee.nameOffset = UInt32((chunkIdx << Self.slabChunkShift) | usedInLast)
            usedInLast += len
            newLiveBytes += len
        }

        for old in slabChunks { old.deallocate() }
        slabChunks = newChunks
        slabUsedInLast = usedInLast
        slabLiveBytes = newLiveBytes
        slabDeadBytes = 0
        slabCompactionCount += 1
    }

    private func reconstructPath(of id: Int32) -> String {
        if id == Self.absoluteRoot { return "" }
        var chain: [Int32] = []
        var cur = id
        var totalBytes = 0
        while cur != Self.absoluteRoot && cur != Self.relativeRoot {
            chain.append(cur)
            let node = nodePtr(cur).pointee
            if (node.flags & Self.flagHasOversizedName) != 0 {
                totalBytes += oversizedNames[cur]?.count ?? 0
            } else {
                totalBytes += Int(node.nameLen)
            }
            cur = node.parent
        }
        let isAbsolute = cur == Self.absoluteRoot
        totalBytes += isAbsolute ? chain.count : max(0, chain.count - 1)

        var bytes: [UInt8] = []
        bytes.reserveCapacity(totalBytes)
        for index in stride(from: chain.count - 1, through: 0, by: -1) {
            if isAbsolute || index < chain.count - 1 {
                bytes.append(Self.slash)
            }
            let nodeID = chain[index]
            let node = nodePtr(nodeID).pointee
            if (node.flags & Self.flagHasOversizedName) != 0 {
                if let name = oversizedNames[nodeID] { bytes.append(contentsOf: name) }
            } else {
                let len = Int(node.nameLen)
                if len > 0 {
                    bytes.append(contentsOf: UnsafeBufferPointer(start: slabNamePtr(node.nameOffset), count: len))
                }
            }
        }
        return String(decoding: bytes, as: UTF8.self)
    }

    /// Calls `visit` with the folders holding `path` by `isSameOrInside`, nearest first (as
    /// `ChangeMatcher.holdsChange`: each part before a "/", with and without it), leaving out those in
    /// `looked` and what holds them, which were visited already. Adds those it visits to `looked`.
    static func forEachHolder(of path: String, looked: inout Set<PathKey>, visit: (String) -> Void) {
        let bytes = Array(path.utf8)
        var index = bytes.lastIndex(of: slash)
        while let current = index {
            // Not the path itself, when it ends in "/".
            if current + 1 < bytes.count {
                visit(String(decoding: bytes[...current], as: UTF8.self))
            }
            let folder = String(decoding: bytes[..<current], as: UTF8.self)
            let key = PathKey(folder)
            if looked.contains(key) {
                return
            }
            looked.insert(key)
            visit(folder)
            index = current == 0 ? nil : bytes[..<current].lastIndex(of: slash)
        }
    }
}
