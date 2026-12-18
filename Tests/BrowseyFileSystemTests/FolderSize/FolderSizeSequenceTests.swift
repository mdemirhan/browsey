import BrowseyFoundation
import BrowseyTestSupport
import CBrowsey
import Foundation
import Testing

@testable import BrowseyFileSystem

/// A deterministic SplitMix64 generator: a failure names its seed and step, which run it again.
private struct Seeded {
    var state: UInt64

    mutating func next(_ limit: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return Int((z ^ (z >> 31)) % UInt64(limit))
    }

    mutating func pick<T>(_ items: [T]) -> T { items[next(items.count)] }
}

private func itemSize(_ path: String) throws -> ItemSize {
    var item = browsey_item_size()
    let errnum = browsey_item_size_of(path, &item)
    if errnum != 0 { throw POSIXError(POSIXErrorCode(rawValue: errnum) ?? .EIO) }
    let kind: ItemSize.Kind =
        item.kind == BROWSEY_ITEM_FILE ? .file : item.kind == BROWSEY_ITEM_FOLDER ? .folder : .other
    return ItemSize(kind: kind, sizeBytes: item.size_bytes, diskBytes: item.disk_bytes, dev: item.dev)
}

private func checked(_ result: Int32) throws {
    if result != 0 { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
}

/// What is on the disk under the root, read again each step.
private struct Tree {
    var folders: [String] = []
    var files: [String] = []

    init(_ root: String) {
        var stack = [root]
        while let folder = stack.popLast() {
            folders.append(folder)
            let names = (try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? []
            for name in names.sorted() {
                let path = folder + "/" + name
                var isFolder: ObjCBool = false
                _ = FileManager.default.fileExists(atPath: path, isDirectory: &isFolder)
                if isFolder.boolValue { stack.append(path) } else { files.append(path) }
            }
        }
    }

    func items(in folder: String) -> [String] {
        (folders + files).filter { NodePath.dirname($0) == folder && $0 != folder }
    }
}

extension RealWalks {
    /// The sizes the app keeps through its own writes, against the disk: on a real folder of a few dozen items, a
    /// seeded random sequence of renames of one item, renames of several in one folder (names swapped or going round),
    /// new folders, new files, deletes and folders measured again, each done on the disk and told to the store as the
    /// app tells it (`FolderSizeCache.rename`, `FolderSizeAdjust`). After each step every size the store holds is
    /// checked against a walk of the whole folder: a size may be missing, never wrong. What a rename or a new item
    /// should keep is checked to be kept, so it can't pass by forgetting.
    @MainActor @Suite struct FolderSizeSequenceTests {
        private let names = ["a", "b", "c", "caf\u{E9}", "x y", "Z"]

        @Test(arguments: 1...6)
        func everySizeKeptThroughRenamesAndNewItemsIsTheDisks(seed: Int) async throws {
            try await withTemporaryDirectory(prefix: "folder-size-sequence") { directory in
                let root = directory.path
                var random = Seeded(state: UInt64(seed))
                try makeTree(root, &random)
                let cache = FolderSizeCache()
                var measurement = 0
                try await measureAgain(root, cache, &measurement)
                var remeasured = false
                var kept = 0

                for step in 1...40 {
                    let tree = Tree(root)
                    // Deletes can empty it: then something new, told as New File.
                    guard tree.folders.count + tree.files.count > 1 else {
                        try write(root + "/f\(step)", 10)
                        FolderSizeAdjust.adjustForAdditions(
                            cache,
                            [AddedItem(path: DiskPath(root + "/f\(step)"), item: try itemSize(root + "/f\(step)"))])
                        continue
                    }
                    let before = Dictionary(uniqueKeysWithValues: cache.entries().map { ($0.path, $0.stats) })
                    let place = "seed \(seed) step \(step)"
                    switch random.next(7) {
                    case 0, 1:
                        // One item renamed, in its folder.
                        let from = random.pick(Array(tree.folders.dropFirst()) + tree.files)
                        let upper = NodePath.basename(from).uppercased()
                        // Now and then only the case of the name, on a disk that ignores case.
                        let to = NodePath.join(
                            NodePath.dirname(from),
                            random.next(4) == 0 && upper != NodePath.basename(from)
                                ? upper : freeName(NodePath.dirname(from), &random))
                        try checked(Darwin.rename(from, to))
                        cache.rename([(from: DiskPath(from), to: DiskPath(to))])
                        if let had = before[DiskPath(from)] {
                            #expect(cache.get(DiskPath(to)) == had, "\(place): \(from) → \(to)")
                            kept += 1
                        }
                        expectHoldersKept(from, before, cache, place)
                    case 2:
                        // Several in one folder, their names going round.
                        let folder = random.pick(tree.folders)
                        let items = Array(tree.items(in: folder).prefix(3))
                        guard items.count >= 2 else { continue }
                        let aside = items.map { NodePath.join(NodePath.dirname($0), ".aside-\(NodePath.basename($0))") }
                        for (item, hidden) in zip(items, aside) { try checked(Darwin.rename(item, hidden)) }
                        let moves = items.indices.map { (from: items[$0], to: items[($0 + 1) % items.count]) }
                        for (index, move) in moves.enumerated() { try checked(Darwin.rename(aside[index], move.to)) }
                        cache.rename(moves.map { (from: DiskPath($0.from), to: DiskPath($0.to)) })
                        for move in moves {
                            if let had = before[DiskPath(move.from)] {
                                #expect(cache.get(DiskPath(move.to)) == had, "\(place)")
                            }
                        }
                        expectHoldersKept(items[0], before, cache, place)
                    case 3, 4:
                        // New Folder or New File.
                        let parent = random.pick(tree.folders)
                        let path = NodePath.join(parent, freeName(parent, &random))
                        if random.next(2) == 0 {
                            try checked(mkdir(path, 0o755))
                        } else {
                            try write(path, random.next(3) == 0 ? 0 : random.next(20_000))
                        }
                        FolderSizeAdjust.adjustForAdditions(
                            cache, [AddedItem(path: DiskPath(path), item: try itemSize(path))])
                        if before[DiskPath(parent)] != nil {
                            #expect(cache.has(DiskPath(parent)), "\(place): \(parent) forgotten for \(path)")
                            kept += 1
                        }
                        if !remeasured { expectHoldersKept(path, before, cache, place) }
                    case 5:
                        // Deleted for good.
                        let path = random.pick(Array(tree.folders.dropFirst()) + tree.files)
                        let item = try itemSize(path)
                        try FileManager.default.removeItem(atPath: path)
                        FolderSizeAdjust.adjustForRemovals(
                            cache, [RemovedItem(path: DiskPath(path), item: item, intoHomeTrash: false)],
                            HomeTrash(path: DiskPath(root + "/.no-trash"), counted: nil))
                    default:
                        // A folder measured again on its own, walking everything or, as the app does by itself,
                        // taking the sizes stored inside it.
                        let folder = random.pick(Array(tree.folders.dropFirst()) + [root])
                        try await measureAgain(folder, cache, &measurement, reusing: random.next(2) == 0)
                        remeasured = remeasured || folder != root
                    }
                    try await expectEverySizeTrue(root, cache, place)
                }
                #expect(kept > 5, "seed \(seed): only \(kept) sizes kept where they should be")
            }
        }

        private func makeTree(_ root: String, _ random: inout Seeded) throws {
            for first in ["d0", "d1", "d2"] {
                try checked(mkdir(root + "/" + first, 0o755))
                for second in ["e0", "e1"] {
                    let folder = root + "/" + first + "/" + second
                    try checked(mkdir(folder, 0o755))
                    for index in 0..<(1 + random.next(3)) {
                        try write(folder + "/f\(index)", random.next(30_000))
                    }
                }
                try write(root + "/" + first + "/top", random.next(5_000))
            }
        }

        private func freeName(_ folder: String, _ random: inout Seeded) -> String {
            var name = random.pick(names)
            while FileManager.default.fileExists(atPath: NodePath.join(folder, name)) {
                name += "\(random.next(10))"
            }
            return name
        }

        /// As a measurement stores what it walked (`FolderSizeJobs.measured`): the folders inside as they finish, then
        /// the folder, the folders holding it taking the difference.
        private func measureAgain(
            _ folder: String, _ cache: FolderSizeCache, _ measurement: inout Int, reusing: Bool = false
        ) async throws {
            measurement += 1
            let known = reusing ? cache.frontier(inside: DiskPath(folder)) : []
            let walk = try await measure(NativeFolderSize(), folder, background: reusing, known: known)
            for batch in walk.allBatches {
                for dir in batch.dirs {
                    cache.store(
                        dir.path,
                        FolderSizeStats(
                            sizeBytes: dir.totals.sizeBytes, diskBytes: dir.totals.diskBytes,
                            fileCount: dir.totals.fileCount, folderCount: dir.totals.folderCount, dev: batch.dev,
                            measurement: measurement, partial: dir.totals.partial))
                }
            }
            let result = walk.result
            let stats = FolderSizeStats(
                sizeBytes: result.total, diskBytes: result.diskTotal, fileCount: result.fileCount,
                folderCount: result.folderCount, dev: result.dev, measurement: measurement, partial: result.partial)
            FolderSizeAdjust.adjustForRemeasure(cache, DiskPath(folder), old: cache.get(DiskPath(folder)), new: stats)
            cache.store(DiskPath(folder), stats)
            if !known.isEmpty {
                cache.joinMeasurement(result.taken, measurement)
            }
        }

        private func expectEverySizeTrue(_ root: String, _ cache: FolderSizeCache, _ place: String) async throws {
            let walk = try await measure(NativeFolderSize(), root)
            var truth = walk.dirs.mapValues {
                [$0.sizeBytes, $0.diskBytes, Int64($0.fileCount), Int64($0.folderCount)]
            }
            let result = walk.result
            truth[DiskPath(root)] = [
                result.total, result.diskTotal, Int64(result.fileCount), Int64(result.folderCount),
            ]
            for (path, stats) in cache.entries() {
                let kept = [stats.sizeBytes, stats.diskBytes, Int64(stats.fileCount), Int64(stats.folderCount)]
                #expect(
                    kept == truth[path], "\(place): \(path) holds \(kept), the disk \(String(describing: truth[path]))"
                )
            }
        }

        /// The folders above `path` that had a size have one still.
        private func expectHoldersKept(
            _ path: String, _ before: [DiskPath: FolderSizeStats], _ cache: FolderSizeCache, _ place: String
        ) {
            var folder = DiskPath(path).parent
            while before[folder] != nil {
                #expect(cache.has(folder), "\(place): \(folder) forgotten")
                folder = folder.parent
            }
        }
    }
}
