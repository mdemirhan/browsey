import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFileSystem

func stats(_ sizeBytes: Int64, fileCount: Int = 1, folderCount: Int = 0, dev: Int64 = 16, measurement: Int = 1)
    -> FolderSizeStats
{
    FolderSizeStats(
        sizeBytes: sizeBytes, diskBytes: sizeBytes, fileCount: fileCount, folderCount: folderCount, dev: dev,
        measurement: measurement)
}

/// A deterministic SplitMix64 generator, so a failure can be run again from its seed with unbiased low bits.
private struct RandomGenerator {
    var state: UInt64

    init(seed: Int) {
        state = UInt64(bitPattern: Int64(seed))
    }

    mutating func next(_ limit: Int) -> Int {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        z = z ^ (z >> 31)
        return Int(z % UInt64(limit))
    }
}

private func randomPaths(_ next: inout RandomGenerator, count: Int) -> [String] {
    let names = ["a", "b", "ab", "a b", ".Trash"]
    return (0..<count).map { _ in
        let depth = next.next(5)
        var path = ""
        for _ in 0..<depth {
            path += "/\(names[next.next(names.count)])"
        }
        // Now and then the odd forms a path can be written in.
        let form = next.next(12)
        return path.isEmpty ? "/" : form == 0 ? "\(path)/" : form == 1 ? "/\(path)" : path
    }
}

private func isAtOrInside(_ path: String, folder: String) -> Bool {
    let prefix = folder.hasSuffix("/") ? folder : "\(folder)/"
    return path == folder || path.hasPrefix(prefix)
}

private struct RandomCache {
    var cache = FolderSizeCache()
    var next: RandomGenerator

    /// The sizes kept, after random stores, changes and deletes of 60 paths.
    init(seed: Int) {
        next = RandomGenerator(seed: seed)
        let paths = randomPaths(&next, count: 60)
        for step in 0..<80 {
            let path = paths[next.next(paths.count)]
            let action = next.next(10)
            if action < 7 {
                cache.store(path, stats(Int64(step)))
            } else if action < 8 {
                cache.set(path, stats(Int64(step)))
            } else {
                cache.delete(path)
            }
        }
    }

    var kept: [String] { cache.entries().map(\.path).sorted() }
}

@Suite struct FolderSizeCacheTests {
    @Test func forgetsWhatAChangeTouchedAsLookingAtEverySizeDoes() {
        for seed in 1...300 {
            var random = RandomCache(seed: seed)
            let changed = randomPaths(&random.next, count: 1 + (seed % 6))
            let expected = random.kept.filter { !WriteEffects.isAffectedByChange($0, changedPaths: changed) }

            random.cache.forgetAffected(changed)

            #expect(random.kept == expected, "seed \(seed), \(changed)")
        }
    }

    @Test func forgetsWhatIsAtOrInsidePathsAsLookingAtEverySizeDoes() {
        for seed in 1...300 {
            var random = RandomCache(seed: seed)
            let removed = randomPaths(&random.next, count: 1 + (seed % 4))
            let expected = random.kept.filter { path in !removed.contains { isAtOrInside(path, folder: $0) } }

            random.cache.forgetAtOrInside(removed)

            #expect(random.kept == expected, "seed \(seed), \(removed)")
        }
    }

    @Test func findsWhatIsInsideAFolderAgainAfterSizesComeAndGo() {
        let cache = FolderSizeCache()
        cache.store("/Users/demo/a/b/c", stats(1))
        cache.store("/Users/demo/a", stats(2))
        cache.delete("/Users/demo/a")
        cache.store("/Users/demo/a/b", stats(3))
        cache.delete("/Users/demo/a/b/c")
        cache.store("/Users/demo/a/b/c/d", stats(4))
        cache.set("/Users/demo/x", stats(5))

        cache.forgetAffected(["/Users/demo/a"])

        #expect(cache.entries().map(\.path) == ["/Users/demo/x"])
        cache.forgetAffected(["/"])
        #expect(cache.size == 0)
    }

    // A home folder's walk stores 176,000 sizes. With a limit of 100,000, the folders it finished first (small
    // ones directly in the home folder among them) were let go, and showed no size until the home folder was
    // measured again. 120,000 sizes are more than that limit kept, and the bound is for that many.
    @Test func keepsEverySizeStoredQuickly() {
        let cache = FolderSizeCache()
        let (_, seconds) = CPUTime.measureThread {
            for index in 0..<120_000 {
                cache.store("/Users/demo/Library/c\(index % 400)/d\(index)", stats(Int64(index)))
            }
        }
        // Well under a second on a laptop.
        #expect(seconds < 1.5, "took \(seconds) s of CPU time")
        #expect(cache.size == 120_000)
        #expect(cache.has("/Users/demo/Library/c0/d0"))
    }

    @Test func keepsNormalizationVariantsOfAPathApart() {
        let cache = FolderSizeCache()
        let composed = "/Users/demo/caf\u{E9}"
        let decomposed = "/Users/demo/cafe\u{301}"
        cache.store(composed, stats(1))
        cache.store(decomposed, stats(2))

        #expect(cache.size == 2)
        #expect(cache.get(composed)?.sizeBytes == 1)
        #expect(cache.get(decomposed)?.sizeBytes == 2)
        cache.delete(composed)
        #expect(cache.get(decomposed)?.sizeBytes == 2)
    }

    // Every size let go: none is found, by itself or by walking from a folder that held one, and what is stored
    // after is kept and found as before; a write under way notes only what is stored from then on.
    @Test func lettingEverySizeGoLeavesNothingToFindAndKeepsWhatComesAfter() {
        let cache = FolderSizeCache()
        cache.store("/a", stats(3))
        cache.store("/a/b", stats(2))
        cache.store("/a/b/c", stats(1))
        cache.startRecording()
        cache.store("/x", stats(9))
        cache.removeAll()
        #expect(cache.size == 0 && cache.entries().isEmpty && cache.recordedCount == 0)
        #expect(!cache.has("/a") && !cache.has("/a/b/c") && !cache.has("/x"))
        cache.forgetAtOrInside(["/a"])
        cache.store("/a/b", stats(5))
        #expect(cache.recordedCount == 1)
        cache.forgetAffected(["/a/b/new.txt"])
        #expect(!cache.has("/a/b") && cache.size == 0)
        cache.stopRecording()
    }

    @Suite struct WhileAWriteRuns {
        @Test func forgetsOfTheSizesStoredMeanwhileThoseOfTheFoldersHoldingWhatItRemoved() {
            let cache = FolderSizeCache()
            cache.store("/Users/demo/Work", stats(1))
            cache.startRecording()
            for path in ["/Users/demo/Projects", "/Users/demo/Projects/app", "/Users/demo/Music"] {
                cache.store(path, stats(2))
            }

            cache.forgetRecordedHolding(["/Users/demo/Projects/app/a.txt", "/Users/demo/Work/b"], atToo: false)

            #expect(cache.entries().map(\.path).sorted() == ["/Users/demo/Music", "/Users/demo/Work"])
            cache.forgetRecordedHolding(["/Users/demo/Music"], atToo: true)
            #expect(!cache.has("/Users/demo/Music"))
        }

        // Every size stored after the first write was noted until the next one started: 70 MB for a million.
        @Test func notesOnlyWhatIsStoredUntilItEndsAndLetsGoOfWhatGoes() {
            let cache = FolderSizeCache()
            cache.store("/before", stats(1))
            cache.startRecording()
            for index in 0..<30 {
                cache.store("/f\(index)", stats(Int64(index)))
            }
            #expect(cache.recordedCount == 30)
            cache.delete("/f29")
            #expect(cache.recordedCount == 29)

            cache.stopRecording()
            cache.store("/after", stats(1))
            #expect(cache.recordedCount == 0)
            cache.forgetRecordedHolding(["/after/x"], atToo: false)
            #expect(cache.has("/after"))
        }
    }

    // MARK: - Differential Oracle & Arena Edge Cases

    /// What `FolderSizeCache` is to do, kept the plain way: a dictionary from each path to its size, a set of the
    /// paths stored while a write runs, and each change found by looking at every size. Paths are told apart byte
    /// for byte, as `DiskPath` compares them (a composed and a decomposed name are two); what is inside a folder is
    /// every path that begins with it and a "/"; the folders holding a path are those `forEachHolder` names; `set`
    /// changes a size kept without noting it for a write, and stores one where none is kept.
    private final class ReferenceOracle {
        var sizes: [DiskPath: FolderSizeStats] = [:]
        var recorded: Set<DiskPath>?

        var size: Int { sizes.count }
        var recordedCount: Int { recorded?.count ?? 0 }

        func store(_ path: String, _ stats: FolderSizeStats) {
            let key = DiskPath(path)
            sizes[key] = stats
            recorded?.insert(key)
        }

        func set(_ path: String, _ stats: FolderSizeStats) {
            let key = DiskPath(path)
            if sizes[key] != nil {
                sizes[key] = stats
            } else {
                store(path, stats)
            }
        }

        @discardableResult
        func delete(_ path: String) -> Bool {
            let key = DiskPath(path)
            guard sizes.removeValue(forKey: key) != nil else { return false }
            recorded?.remove(key)
            return true
        }

        func startRecording() { recorded = [] }
        func stopRecording() { recorded = nil }

        func removeAll() {
            sizes.removeAll()
            if recorded != nil { recorded = [] }
        }

        func forgetAtOrInside(_ paths: [String]) {
            for path in paths {
                _ = delete(path)
                let folder =
                    path.utf8.last == UInt8(ascii: "/")
                    ? String(path[..<path.utf8.index(before: path.utf8.endIndex)]) : path
                var prefix = folder + "/"
                let doomed = prefix.withUTF8 { prefix in
                    sizes.keys.filter { key in
                        var bytes = key.string
                        return bytes.withUTF8 { bytes in
                            bytes.count >= prefix.count
                                && memcmp(bytes.baseAddress!, prefix.baseAddress!, prefix.count) == 0
                        }
                    }
                }
                for key in doomed {
                    sizes.removeValue(forKey: key)
                    recorded?.remove(key)
                }
            }
        }

        /// As `FolderSizeCache.rename` says: each item's sizes taken out, then put back under its new path after what
        /// is there is forgotten; every pair forgotten at both paths when one isn't in one folder, or a path of one is
        /// inside a path of another.
        func rename(_ moves: [(from: String, to: String)]) {
            func inOneFolder(_ from: String, _ to: String) -> Bool {
                let slash = UInt8(ascii: "/")
                guard let fromEnd = from.utf8.lastIndex(of: slash), let toEnd = to.utf8.lastIndex(of: slash),
                    from.utf8.last != slash, to.utf8.last != slash, !from.utf8.elementsEqual(to.utf8)
                else { return false }
                return from.utf8[..<fromEnd].elementsEqual(to.utf8[..<toEnd])
            }
            func isInside(_ path: String, _ folder: String) -> Bool {
                Array(path.utf8).starts(with: Array(folder.utf8) + [UInt8(ascii: "/")])
            }
            let valid = moves
            let paths = valid.flatMap { [$0.from, $0.to] }
            if !moves.allSatisfy({ inOneFolder($0.from, $0.to) })
                || (valid.count > 1 && paths.contains(where: { path in paths.contains { isInside(path, $0) } }))
            {
                forgetAtOrInside(paths)
                return
            }
            var taken: [[(rest: [UInt8], stats: FolderSizeStats, recorded: Bool)]] = []
            for move in valid {
                let from = Array(move.from.utf8)
                var subtree: [(rest: [UInt8], stats: FolderSizeStats, recorded: Bool)] = []
                for (key, stats) in sizes {
                    let bytes = Array(key.string.utf8)
                    guard bytes == from || bytes.starts(with: from + [UInt8(ascii: "/")]) else { continue }
                    subtree.append((Array(bytes[from.count...]), stats, recorded?.contains(key) == true))
                    sizes[key] = nil
                    recorded?.remove(key)
                }
                taken.append(subtree)
            }
            for (move, subtree) in zip(valid, taken) {
                forgetAtOrInside([move.to])
                for entry in subtree {
                    let key = DiskPath(String(decoding: Array(move.to.utf8) + entry.rest, as: UTF8.self))
                    sizes[key] = entry.stats
                    if entry.recorded { recorded?.insert(key) }
                }
            }
        }

        func forgetAffected(_ changedPaths: [String]) {
            var looked = Set<DiskPath>()
            for changed in changedPaths {
                FolderSizeCache.forEachHolder(of: changed, looked: &looked) { holder in
                    _ = delete(holder)
                }
                forgetAtOrInside([changed])
            }
        }

        func forgetRecordedHolding(_ paths: [String], atToo: Bool) {
            guard let noted = recorded, !noted.isEmpty else { return }
            var looked = Set<DiskPath>()
            for path in paths {
                FolderSizeCache.forEachHolder(of: path, looked: &looked) { candidate in
                    if recorded?.contains(DiskPath(candidate)) == true {
                        _ = delete(candidate)
                    }
                }
                if atToo, recorded?.contains(DiskPath(path)) == true {
                    _ = delete(path)
                }
            }
        }
    }

    @Test func aRenameKeepsTheSizesAtAndInsideTheOldNameUnderTheNewOne() {
        let cache = FolderSizeCache()
        cache.store("/h", stats(100, measurement: 3))
        cache.store("/h/a", stats(40, measurement: 3))
        cache.store("/h/a/x", stats(10, measurement: 3))
        cache.store("/h/a/x/y", stats(5, measurement: 3))
        // Left from an item that had the new name before.
        cache.store("/h/b", stats(999))
        cache.store("/h/b/old", stats(9))

        cache.rename([(from: "/h/a", to: "/h/b")])

        #expect(cache.get("/h/b") == stats(40, measurement: 3))
        #expect(cache.get("/h/b/x")?.sizeBytes == 10 && cache.get("/h/b/x/y")?.sizeBytes == 5)
        #expect(cache.get("/h/b/old") == nil)
        #expect(cache.get("/h/a") == nil && cache.get("/h/a/x") == nil)
        #expect(cache.get("/h")?.sizeBytes == 100)
        #expect(cache.size == 4)
        var found: [String] = []
        cache.forEachPresent(in: ["/h/a", "/h/b", "/h/b/x"]) { path, _ in found.append(path) }
        #expect(found == ["/h/b", "/h/b/x"])
    }

    @Test func namesSwappedOrGoingRoundMoveEachSizeOnce() {
        let cache = FolderSizeCache()
        for (name, size) in [("a", 1), ("b", 2), ("c", 3), ("d", 4), ("e", 5)] {
            cache.store("/h/\(name)", stats(Int64(size)))
            cache.store("/h/\(name)/in", stats(Int64(size * 10)))
        }

        cache.rename([
            (from: "/h/a", to: "/h/b"), (from: "/h/b", to: "/h/a"),
            (from: "/h/c", to: "/h/d"), (from: "/h/d", to: "/h/e"), (from: "/h/e", to: "/h/c"),
        ])

        let sizes = Dictionary(uniqueKeysWithValues: cache.entries().map { ($0.path, $0.stats.sizeBytes) })
        #expect(
            sizes == [
                "/h/b": 1, "/h/b/in": 10, "/h/a": 2, "/h/a/in": 20, "/h/d": 3, "/h/d/in": 30, "/h/e": 4, "/h/e/in": 40,
                "/h/c": 5, "/h/c/in": 50,
            ])
    }

    @Test func aRenameItCantPlaceIsForgottenAtBothNames() {
        let cache = FolderSizeCache()
        for path in ["/h/a", "/h/a/b", "/h/c", "/i/d", "/h/z"] {
            cache.store(path, stats(1))
        }
        // Into another folder: not a rename it is told of.
        cache.rename([(from: "/i/d", to: "/h/d")])
        #expect(cache.get("/i/d") == nil)
        // One inside another: where the inner one went depends on which went first.
        cache.rename([(from: "/h/a", to: "/h/A"), (from: "/h/a/b", to: "/h/a/B")])
        #expect(cache.entries().map(\.path).sorted() == ["/h/c", "/h/z"])
        // With one it can't place, none is moved.
        cache.rename([(from: "/h/c", to: "/h/C"), (from: "/h/z/in", to: "/i/in")])
        #expect(cache.entries().map(\.path) == ["/h/z"])
    }

    @Test func aRenameKeepsALongNameTheOneItHadAndWhatWasNotedDuringAWrite() {
        let cache = FolderSizeCache()
        let long = String(repeating: "n", count: Int(UInt16.max) + 10)
        cache.store("/h/\(long)", stats(7))
        cache.store("/h/short", stats(8))
        cache.startRecording()
        cache.store("/h/noted", stats(9))

        cache.rename([
            (from: "/h/\(long)", to: "/h/s"), (from: "/h/short", to: "/h/\(long)2"), (from: "/h/noted", to: "/h/n"),
        ])

        #expect(cache.get("/h/s")?.sizeBytes == 7 && cache.get("/h/\(long)2")?.sizeBytes == 8)
        #expect(cache.get("/h/\(long)") == nil && cache.get("/h/short") == nil)
        // Stored during the write, it is still: what holds it is forgotten, and it with them.
        cache.forgetRecordedHolding(["/h/n/inner"], atToo: false)
        #expect(cache.get("/h/n") == nil && cache.recordedCount == 0)
        #expect(cache.size == 2)
    }

    @Test func differentialOracleMatchesAcrossAllOperationsAndOddPathForms() {
        let pool = [
            "", "/", "//", "/a", "/a/", "//a", "/a/b", "/a/b/", "/a//b", "/a/b/c", "/ab", "/ab/c",
            "/caf\u{E9}", "/cafe\u{301}", "/caf\u{E9}/sub", "/cafe\u{301}/sub",
            "rel", "rel/", "rel/sub", "rel/sub/deep",
        ]
        var atTooTrueCount = 0
        var atTooFalseCount = 0
        var renameCount = 0
        for seed in 1...250 {
            var rng = RandomGenerator(seed: seed)
            let cache = FolderSizeCache()
            let oracle = ReferenceOracle()
            var step = 0

            for _ in 0..<90 {
                step += 1
                let path = pool[rng.next(pool.count)]
                let op = rng.next(15)
                let devVal: Int64? =
                    op % 4 == 0 ? nil : (op % 4 == 1 ? 0 : (op % 4 == 2 ? 16 : Int64(Int32.max) + Int64(step)))
                let entry = FolderSizeStats(
                    sizeBytes: Int64(step * 100), diskBytes: Int64(step * 128),
                    fileCount: op == 1 ? -1 : step, folderCount: step % 7, dev: devVal,
                    measurement: step, partial: FolderSizePartial(rawValue: Int32(step % 9)))

                switch op {
                case 0...4:
                    cache.store(path, entry)
                    oracle.store(path, entry)
                case 5...6:
                    cache.set(path, entry)
                    oracle.set(path, entry)
                case 7:
                    let r1 = cache.delete(path)
                    let r2 = oracle.delete(path)
                    #expect(r1 == r2, "delete mismatch seed=\(seed) step=\(step) path=\(path.debugDescription)")
                case 8:
                    cache.startRecording()
                    oracle.startRecording()
                case 9:
                    cache.stopRecording()
                    oracle.stopRecording()
                case 10:
                    let targets = [pool[rng.next(pool.count)], pool[rng.next(pool.count)]]
                    let atToo = rng.next(2) == 0
                    if atToo { atTooTrueCount += 1 } else { atTooFalseCount += 1 }
                    cache.forgetRecordedHolding(targets, atToo: atToo)
                    oracle.forgetRecordedHolding(targets, atToo: atToo)
                case 11:
                    let targets = [pool[rng.next(pool.count)]]
                    cache.forgetAtOrInside(targets)
                    oracle.forgetAtOrInside(targets)
                case 12:
                    let targets = [pool[rng.next(pool.count)]]
                    cache.forgetAffected(targets)
                    oracle.forgetAffected(targets)
                case 13:
                    // Mostly names in one folder, among the pool's and new ones, swapped or not; now and then a pair
                    // that isn't.
                    let names = ["a", "b", "x", "sub", "caf\u{E9}"]
                    let moves = (0..<(1 + rng.next(3))).map { _ -> (from: String, to: String) in
                        let from = pool[rng.next(pool.count)]
                        guard rng.next(5) > 0, let end = from.utf8.lastIndex(of: UInt8(ascii: "/")) else {
                            return (from, pool[rng.next(pool.count)])
                        }
                        return (from, String(from.utf8[...end])! + names[rng.next(names.count)])
                    }
                    renameCount += 1
                    cache.rename(moves)
                    oracle.rename(moves)
                default:
                    cache.removeAll()
                    oracle.removeAll()
                }

                #expect(cache.size == oracle.size, "size mismatch seed=\(seed) step=\(step)")
                #expect(cache.recordedCount == oracle.recordedCount, "recorded mismatch seed=\(seed) step=\(step)")
            }

            let actualMap = Dictionary(uniqueKeysWithValues: cache.entries().map { (DiskPath($0.path), $0.stats) })
            #expect(actualMap == oracle.sizes, "final entries mismatch seed=\(seed)")
            for p in pool {
                #expect(
                    cache.get(p) == oracle.sizes[DiskPath(p)], "get mismatch seed=\(seed) path=\(p.debugDescription)")
            }
        }
        #expect(atTooTrueCount > 100 && atTooFalseCount > 100)
        #expect(renameCount > 1000)
    }

    /// The same comparison on a pool large enough that the cache's storage changes as a home folder's sizes make it
    /// change: its hash table grows again and again, a second block of nodes is taken, the names let go are
    /// compacted, and the cache, emptied by forgetting, gives its storage back, each in the middle of a sequence
    /// that goes on, and checked against the dictionary after every step. Each of those is counted, so a change
    /// to the cache's sizes that stops this test from reaching one fails it.
    @Test func differentialOracleMatchesAsStorageGrowsCompactsAndEmpties() {
        // 20 folders of 1,000 folders each, 20,020 nodes. Half of them have names of about 200 bytes, 2 MB in all,
        // so that once all but about 2,000 sizes are forgotten (see `shrink`) more than 1 MiB of names is dead, and
        // more than is live; the other half have short names, as a name is hashed a byte at a time, slowly in a
        // debug build.
        let filler = String(repeating: "abcdefghijklmnopqrstuvwxyz", count: 8).prefix(190)
        var tops: [String] = []
        var pool: [String] = []
        for top in 0..<20 {
            tops.append("/t\(top)")
            pool.append("/t\(top)")
            for child in 0..<1_000 {
                pool.append(top % 2 == 0 ? "/t\(top)/n\(child)-\(filler)" : "/t\(top)/n\(child)")
            }
        }
        let odd = [
            "", "/", "//", "/t0/", "//t1", "/t2//x", "/t3/n7-\(filler)/", "rel", "rel/sub", "/caf\u{E9}",
            "/cafe\u{301}", "/caf\u{E9}/\(filler)",
        ]
        let everything = pool + odd

        var operations = [String: Int]()
        var largestBucketCount = 0
        var largestNodeChunkCount = 0
        var largestSlabChunkCount = 0
        var resetsByForgetting = 0

        // One seed, as one takes about a second and a half in a debug build; another runs by changing it here.
        for seed in [1] {
            var rng = RandomGenerator(seed: seed)
            let cache = FolderSizeCache()
            let oracle = ReferenceOracle()
            var step = 0

            func entry() -> FolderSizeStats {
                let wide = rng.next(100) == 0
                return FolderSizeStats(
                    sizeBytes: Int64(step * 100), diskBytes: Int64(step * 128), fileCount: wide ? -1 : step,
                    folderCount: step % 7, dev: step % 3 == 0 ? nil : 16, measurement: step,
                    partial: FolderSizePartial(rawValue: Int32(step % 9)))
            }
            func anyPath() -> String { everything[rng.next(everything.count)] }

            /// One step, done to both and compared; false once they differ, which ends the seed.
            func run(_ name: String, _ body: () -> Void) -> Bool {
                step += 1
                operations[name, default: 0] += 1
                let bucketsBefore = cache.bucketCount
                body()
                largestBucketCount = max(largestBucketCount, cache.bucketCount)
                largestNodeChunkCount = max(largestNodeChunkCount, cache.nodeChunkCount)
                largestSlabChunkCount = max(largestSlabChunkCount, cache.slabChunkCount)
                if name != "removeAll" && bucketsBefore > 64 && cache.size == 0 && cache.bucketCount == 64
                    && cache.nodeChunkCount == 1 && cache.slabChunkCount == 1
                {
                    resetsByForgetting += 1
                }
                guard cache.size == oracle.size, cache.recordedCount == oracle.recordedCount else {
                    let sizes = "size \(cache.size) against \(oracle.size)"
                    let recorded = "recorded \(cache.recordedCount) against \(oracle.recordedCount)"
                    Issue.record("seed \(seed) step \(step) \(name): \(sizes), \(recorded)")
                    return false
                }
                return true
            }

            func probe() -> Bool {
                let first = 1 + rng.next(tops.count) * 1_001 + rng.next(984)
                let paths = [tops[rng.next(tops.count)]] + pool[first..<(first + 16)] + [anyPath(), anyPath()]
                var visited: [(DiskPath, FolderSizeStats)] = []
                var good = run("forEachPresent") {
                    cache.forEachPresent(in: paths) { visited.append((DiskPath($0), $1)) }
                }
                let expected = paths.compactMap { path in oracle.sizes[DiskPath(path)].map { (DiskPath(path), $0) } }
                if !visited.elementsEqual(expected, by: { $0.0 == $1.0 && $0.1 == $1.1 }) {
                    Issue.record(
                        "seed \(seed) step \(step): forEachPresent found \(visited.count), not \(expected.count)")
                    good = false
                }
                return good
            }

            func agrees(_ when: String) -> Bool {
                let actual = Dictionary(uniqueKeysWithValues: cache.entries().map { (DiskPath($0.path), $0.stats) })
                guard actual == oracle.sizes else {
                    Issue.record("seed \(seed) \(when): \(actual.count) entries against \(oracle.sizes.count)")
                    return false
                }
                for path in stride(from: 0, to: everything.count, by: 97).map({ everything[$0] }) + odd
                where cache.get(path) != oracle.sizes[DiskPath(path)] {
                    Issue.record("seed \(seed) \(when): get \(path.debugDescription)")
                    return false
                }
                return true
            }

            /// Mostly stores, going through the pool, with every other change mixed in; `removeAllAt` lets every
            /// size go once on the way.
            func grow(through count: Int, removeAllAt: Int?) -> Bool {
                var cursor = 0
                while cursor < count {
                    let roll = rng.next(1_000)
                    let ok: Bool
                    if cursor == removeAllAt {
                        cursor += 1
                        ok = run("removeAll") {
                            cache.removeAll()
                            oracle.removeAll()
                        }
                    } else if roll < 750 {
                        let path: String
                        if rng.next(10) == 0 {
                            path = anyPath()
                        } else {
                            path = pool[cursor]
                            cursor += 1
                        }
                        let stats = entry()
                        ok = run("store") {
                            cache.store(path, stats)
                            oracle.store(path, stats)
                        }
                    } else if roll < 830 {
                        let path = anyPath()
                        let stats = entry()
                        ok = run("set") {
                            cache.set(path, stats)
                            oracle.set(path, stats)
                        }
                    } else if roll < 900 {
                        let path = pool[rng.next(max(1, cursor))]
                        ok = run("delete") {
                            if cache.delete(path) != oracle.delete(path) {
                                Issue.record("seed \(seed) step \(step): delete \(path.debugDescription)")
                            }
                        }
                    } else {
                        ok = mixed(rng.next(100))
                    }
                    if !ok { return false }
                }
                return true
            }

            /// The rest of the changes, for a roll of 0 to 99: forgetting what is at or inside a path, which the
            /// dictionary does by looking at every size, the rarest.
            func mixed(_ roll: Int) -> Bool {
                if roll < 25 { return probe() }
                if roll < 70 {
                    let paths = [anyPath(), anyPath() + "/new"]
                    let atToo = rng.next(2) == 0
                    return run("forgetRecordedHolding") {
                        cache.forgetRecordedHolding(paths, atToo: atToo)
                        oracle.forgetRecordedHolding(paths, atToo: atToo)
                    }
                }
                if roll < 82 {
                    return run("startRecording") {
                        cache.startRecording()
                        oracle.startRecording()
                    }
                }
                if roll < 92 {
                    return run("stopRecording") {
                        cache.stopRecording()
                        oracle.stopRecording()
                    }
                }
                let path = anyPath()
                if roll < 96 {
                    return run("forgetAtOrInside") {
                        cache.forgetAtOrInside([path])
                        oracle.forgetAtOrInside([path])
                    }
                }
                return run("forgetAffected") {
                    cache.forgetAffected([path + "/changed"])
                    oracle.forgetAffected([path + "/changed"])
                }
            }

            /// Folders forgotten a whole one at a time, with every other change mixed in, until nothing is kept.
            func shrink() -> Bool {
                var left = 20_000
                while cache.size > 0 || oracle.size > 0 {
                    left -= 1
                    if left == 0 {
                        Issue.record("seed \(seed): \(cache.size) sizes still kept after shrinking")
                        return false
                    }
                    let roll = rng.next(1_000)
                    let ok: Bool
                    if roll < 300 {
                        let top = tops[rng.next(tops.count)]
                        let changed = rng.next(2) == 0
                        ok = run(changed ? "forgetAffected" : "forgetAtOrInside") {
                            if changed {
                                cache.forgetAffected([top])
                                oracle.forgetAffected([top])
                            } else {
                                cache.forgetAtOrInside([top + "/"])
                                oracle.forgetAtOrInside([top + "/"])
                            }
                        }
                    } else if roll < 550 {
                        let path = cache.size < 200 ? anyPath() : pool[rng.next(pool.count)]
                        ok = run("delete") {
                            if cache.delete(path) != oracle.delete(path) {
                                Issue.record("seed \(seed) step \(step): delete \(path.debugDescription)")
                            }
                        }
                    } else if roll < 600 {
                        let path = anyPath()
                        let stats = entry()
                        ok = run("store") {
                            cache.store(path, stats)
                            oracle.store(path, stats)
                        }
                    } else if roll < 650 {
                        let path = anyPath()
                        let stats = entry()
                        ok = run("set") {
                            cache.set(path, stats)
                            oracle.set(path, stats)
                        }
                    } else if roll < 700 && cache.size < 2_000 {
                        // What is left in the odd places, once most of the pool is gone.
                        let path = ["", "/", "rel", "/caf\u{E9}"][rng.next(4)]
                        ok = run("forgetAtOrInside") {
                            cache.forgetAtOrInside([path])
                            oracle.forgetAtOrInside([path])
                        }
                    } else {
                        ok = mixed(rng.next(100))
                    }
                    if !ok { return false }
                }
                return true
            }

            // Grown through the whole pool, then emptied by forgetting; grown again through a quarter of it, every
            // size let go on the way, and emptied again.
            let removeAllAt = rng.next(pool.count / 4)
            let agreed =
                grow(through: pool.count, removeAllAt: nil) && agrees("after growing")
                && shrink() && agrees("after emptying")
                && grow(through: pool.count / 4, removeAllAt: removeAllAt) && agrees("after regrowing")
                && shrink() && agrees("after emptying again")
            guard agreed else { break }
            #expect(cache.slabCompactionCount >= 1, "seed \(seed): the names were never compacted")
        }

        // Grown well past its first size: 64 buckets, doubled to 32,768 for more than 12,288 nodes.
        #expect(largestBucketCount >= 32_768, "the hash table grew to \(largestBucketCount) buckets only")
        #expect(largestNodeChunkCount >= 2, "a second block of nodes was never taken")
        #expect(largestSlabChunkCount >= 2, "the names never took a second block")
        #expect(resetsByForgetting >= 2, "the storage was given back on emptying \(resetsByForgetting) times only")
        for name in [
            "store", "set", "delete", "forgetAtOrInside", "forgetAffected", "startRecording", "stopRecording",
            "forgetRecordedHolding", "removeAll", "forEachPresent",
        ] {
            #expect(operations[name, default: 0] >= 1, "\(name) ran \(operations[name, default: 0]) times")
        }
    }

    @Test func exactInvalidationContractForRootEmptyTrailingSlashAndMissingPaths() {
        // 1. forgetAtOrInside(["/"]) removes all nonempty absolute paths, preserves "" and relative paths.
        do {
            let cache = FolderSizeCache()
            for p in ["", "/", "/a", "/a/b", "//a", "rel", "rel/sub"] { cache.store(p, stats(1)) }
            cache.forgetAtOrInside(["/"])
            #expect(cache.entries().map(\.path).sorted() == ["", "rel", "rel/sub"])
        }

        // 2. forgetAtOrInside([""]) also removes stored ""; relative paths survive.
        do {
            let cache = FolderSizeCache()
            for p in ["", "/", "/a", "/a/b", "rel", "rel/sub"] { cache.store(p, stats(1)) }
            cache.forgetAtOrInside([""])
            #expect(cache.entries().map(\.path).sorted() == ["rel", "rel/sub"])
        }

        // 3. forgetAtOrInside(["/a/"]) removes /a/, /a/b, /a//b; preserves /a.
        do {
            let cache = FolderSizeCache()
            for p in ["/a", "/a/", "/a/b", "/a//b", "/ab"] { cache.store(p, stats(1)) }
            cache.forgetAtOrInside(["/a/"])
            #expect(cache.entries().map(\.path).sorted() == ["/a", "/ab"])
        }

        // 4. forgetAffected(["/a/missing"]) invalidates stored holders /a/, /a, /, "" even when missing has no node.
        do {
            let cache = FolderSizeCache()
            for p in ["", "/", "/a", "/a/", "/b"] { cache.store(p, stats(1)) }
            cache.forgetAffected(["/a/missing"])
            #expect(cache.entries().map(\.path).sorted() == ["/b"])
        }

        // 5. delete("/a") clears only /a while descendants survive; returns false on structural-only node.
        do {
            let cache = FolderSizeCache()
            cache.store("/a/b/c", stats(1))
            #expect(!cache.delete("/a"))
            cache.store("/a", stats(2))
            #expect(cache.delete("/a"))
            #expect(!cache.delete("/a"))
            #expect(cache.get("/a/b/c") == stats(1))
        }
    }

    @Test func wideParentArbitraryDeletionsStayLinearTime() {
        let cache = FolderSizeCache()
        let count = 25_000
        for i in 0..<count {
            cache.store("/wide/child_\(i)", stats(Int64(i)))
        }
        #expect(cache.size == count)

        let (_, seconds) = CPUTime.measureThread {
            // Adverse order: delete in strided/middle-out order to expose any O(siblings) unlinking.
            var idx = 0
            for _ in 0..<count {
                idx = (idx + 7_919) % count
                _ = cache.delete("/wide/child_\(idx)")
            }
        }
        #expect(cache.size == 0)
        #expect(seconds < 1.0, "wide-parent deletion took \(seconds) s")
    }

    @Test func deepPathIterativeTraversalDoesNotOverflowStack() {
        let cache = FolderSizeCache()
        let depth = 3_000
        let deepPath = String(repeating: "/d", count: depth)
        cache.store(deepPath, stats(42))
        #expect(cache.get(deepPath) == stats(42))
        #expect(cache.entries().map(\.path) == [deepPath])
        cache.forgetAtOrInside(["/d"])
        #expect(cache.size == 0)
    }

    @Test func preservesWideStatsLosslesslyAndCleansUpSideTable() {
        let cache = FolderSizeCache()
        let extreme = FolderSizeStats(
            sizeBytes: Int64.max - 5, diskBytes: Int64.max - 1,
            fileCount: Int(UInt32.max) + 123, folderCount: -7,
            dev: Int64(Int32.max) + 999, measurement: Int.min,
            partial: FolderSizePartial(rawValue: 0x105))
        cache.store("/extreme", extreme)
        #expect(cache.get("/extreme") == extreme)
        #expect(cache.wideStatsCount == 1)

        // Overwrite with narrow stats frees wide side entry.
        let narrow = stats(50, fileCount: 2, folderCount: 1, dev: 0, measurement: 3)
        cache.store("/extreme", narrow)
        #expect(cache.get("/extreme") == narrow)
        #expect(cache.wideStatsCount == 0)

        // Delete removes wide side entry too.
        cache.store("/extreme", extreme)
        #expect(cache.wideStatsCount == 1)
        #expect(cache.delete("/extreme"))
        #expect(cache.wideStatsCount == 0)

        // Distinguishes dev == nil from dev == 0 cleanly.
        let nilDev = FolderSizeStats(sizeBytes: 1, diskBytes: 1, fileCount: 0, folderCount: 0, dev: nil, measurement: 1)
        let zeroDev = FolderSizeStats(sizeBytes: 1, diskBytes: 1, fileCount: 0, folderCount: 0, dev: 0, measurement: 1)
        cache.store("/nil-dev", nilDev)
        cache.store("/zero-dev", zeroDev)
        #expect(cache.get("/nil-dev")?.dev == nil)
        #expect(cache.get("/zero-dev")?.dev == 0)
        #expect(cache.wideStatsCount == 0)
    }

    @Test func handlesOversizedComponentNamesAndReclaimsStorage() {
        let cache = FolderSizeCache()
        let hugeComponent = String(repeating: "x", count: 70_000)
        let hugePath = "/root/\(hugeComponent)/leaf"
        cache.store(hugePath, stats(77))
        #expect(cache.oversizedNameCount == 1)
        #expect(cache.get(hugePath) == stats(77))
        #expect(cache.entries().map(\.path) == [hugePath])

        cache.forgetAtOrInside(["/root"])
        #expect(cache.size == 0)
        #expect(cache.oversizedNameCount == 0)
    }

    @Test func slabCompactionReclaimsDeadNameBytesAndPreservesLiveEntries() {
        let cache = FolderSizeCache()
        let longSuffix = String(repeating: "a", count: 200)
        // Store 8,000 entries (~1.6 MB of component names -> >= 2 slab chunks).
        for i in 0..<8_000 {
            cache.store("/pool/item_\(i)_\(longSuffix)", stats(Int64(i)))
        }
        let chunksBefore = cache.slabChunkCount
        #expect(chunksBefore >= 2)

        // Keep 100 entries, delete the other 7,900 -> triggers automatic slab compaction.
        for i in 100..<8_000 {
            _ = cache.delete("/pool/item_\(i)_\(longSuffix)")
        }
        #expect(cache.size == 100)
        #expect(cache.slabCompactionCount >= 1)
        #expect(cache.slabDeadByteCount < 1 << 20)
        #expect(cache.slabChunkCount == 1)
        for i in 0..<100 {
            #expect(cache.get("/pool/item_\(i)_\(longSuffix)") == stats(Int64(i)))
        }

        // removeAll frees node chunks as well while preserving active recording.
        cache.startRecording()
        cache.removeAll()
        #expect(cache.size == 0 && cache.nodeChunkCount == 1 && cache.slabChunkCount == 1)
        cache.store("/after-clear", stats(9))
        #expect(cache.recordedCount == 1)
        cache.stopRecording()
    }

    @Test func recordingHandlesNodeIDReuseOverwriteAndSetSemantics() {
        let cache = FolderSizeCache()
        cache.store("/existing", stats(1))
        cache.startRecording()

        // `set` on an existing unrecorded entry does not mark it recorded.
        cache.set("/existing", stats(2))
        #expect(cache.recordedCount == 0)
        cache.forgetRecordedHolding(["/existing"], atToo: true)
        #expect(cache.get("/existing") == stats(2))

        // `store` overwriting an existing unrecorded entry marks it recorded.
        cache.store("/existing", stats(3))
        #expect(cache.recordedCount == 1)

        // Delete & reuse slot IDs within the same recording.
        for i in 0..<200 {
            cache.store("/tmp/d\(i)", stats(Int64(i)))
            #expect(cache.delete("/tmp/d\(i)"))
        }
        #expect(cache.recordedCount == 1)
        cache.store("/tmp/fresh", stats(99))
        #expect(cache.recordedCount == 2)
        cache.forgetRecordedHolding(["/tmp/fresh"], atToo: true)
        #expect(!cache.has("/tmp/fresh"))
        #expect(cache.recordedCount == 1)
        cache.stopRecording()
    }

    @Test func forEachPresentBatchCursorMatchesDirectGetAcrossMixedParentsAndAccents() {
        let cache = FolderSizeCache()
        let stored = [
            "", "/", "/a", "/parent/one", "/parent/two", "/parent/caf\u{E9}", "/parent/cafe\u{301}",
            "/other/x", "rel", "rel/child",
        ]
        for (i, p) in stored.enumerated() {
            cache.store(p, stats(Int64(i + 1)))
        }

        let query = [
            "/parent/one", "/parent/missing", "/parent/two", "/parent/caf\u{E9}", "/parent/cafe\u{301}",
            "/unmeasured/a", "/unmeasured/b", "/other/x", "/", "", "rel", "rel/child", "/a",
        ]
        var batch: [(DiskPath, FolderSizeStats)] = []
        cache.forEachPresent(in: query) { path, s in
            batch.append((DiskPath(path), s))
        }
        let expected: [(DiskPath, FolderSizeStats)] = query.compactMap { p in
            cache.get(p).map { (DiskPath(p), $0) }
        }
        #expect(batch.count == expected.count)
        for (lhs, rhs) in zip(batch, expected) {
            #expect(lhs.0 == rhs.0 && lhs.1 == rhs.1)
        }
    }

    @Test func emptyingGrownCacheViaSubtreeInvalidationReclaimsNodeAndSlabChunks() {
        let cache = FolderSizeCache()
        let suffix = String(repeating: "z", count: 80)
        // Grow past 1 node chunk (>16,384 nodes), 1 slab chunk (>1 MiB), and initial buckets.
        for i in 0..<18_000 {
            cache.store("/big/dir_\(i)_\(suffix)", stats(Int64(i)))
        }
        #expect(cache.nodeChunkCount >= 2)
        #expect(cache.slabChunkCount >= 2)
        #expect(cache.bucketCount > 64)

        cache.startRecording()
        cache.forgetAtOrInside(["/big"])
        #expect(cache.size == 0)
        #expect(cache.nodeChunkCount == 1)
        #expect(cache.slabChunkCount == 1)
        #expect(cache.bucketCount == 64)
        #expect(cache.slabDeadByteCount == 0)

        // Small regrowth after reclamation works cleanly and preserves active recording.
        cache.store("/small/one", stats(42))
        #expect(cache.size == 1 && cache.recordedCount == 1)
        #expect(cache.get("/small/one") == stats(42))
        cache.forgetRecordedHolding(["/small/one"], atToo: true)
        #expect(cache.size == 0 && cache.recordedCount == 0)
        cache.stopRecording()
    }

    @Test func forEachPresentInvalidatesParentCursorWhenCallbackMutatesCache() {
        let cache = FolderSizeCache()
        cache.store("/a/one", stats(1))
        cache.store("/a/two", stats(2))

        var visited: [(String, FolderSizeStats)] = []
        cache.forEachPresent(in: ["/a/one", "/a/two"]) { path, s in
            visited.append((path, s))
            if path == "/a/one" {
                // Wipe /a and immediately allocate /b/two so node IDs get recycled.
                cache.removeAll()
                cache.store("/b/two", stats(99))
            }
        }
        #expect(visited.count == 1)
        #expect(visited[0].0 == "/a/one" && visited[0].1 == stats(1))
        #expect(cache.get("/b/two") == stats(99))
    }

    @Test func recordingGenerationRolloverPreservesRecordingSemanticsAcrossLiveAndRecycledSlots() {
        let cache = FolderSizeCache()

        // Record `/gen1-old` during the ORIGINAL generation 1 so its stored `recordedGen == 1` would collide with
        // the post-rollover generation 1 if the rollover clearing loop were missing or incomplete.
        cache.startRecording()
        cache.store("/gen1-old", stats(1))
        #expect(cache.recordedCount == 1)
        cache.stopRecording()

        // Advance near rollover (`UInt16.max`) and delete a recorded node into `freeList`.
        cache.setRecordingGenerationForTesting(UInt16.max - 1)
        cache.startRecording()
        cache.store("/will-recycle", stats(20))
        #expect(cache.recordedCount == 1)
        #expect(cache.delete("/will-recycle"))
        #expect(cache.recordedCount == 0)

        // Next `startRecording` rolls `UInt16.max -> 1` and clears all existing `recordedGen` fields to 0.
        cache.startRecording()
        #expect(cache.recordedCount == 0)

        // Record a fresh entry (reusing the recycled slot) so `recordedCount > 0` and `forgetRecordedHolding` does
        // not short-circuit on an empty recording.
        cache.store("/fresh-recycled", stats(30))
        #expect(cache.recordedCount == 1)

        // `/gen1-old` was stamped in the original generation 1 and MUST survive after rollover.
        cache.forgetRecordedHolding(["/gen1-old"], atToo: true)
        #expect(cache.get("/gen1-old") == stats(1))
        #expect(cache.recordedCount == 1)

        // The fresh entry in the recycled slot IS recorded in the new generation 1 and is forgotten properly.
        cache.forgetRecordedHolding(["/fresh-recycled"], atToo: true)
        #expect(!cache.has("/fresh-recycled"))
        #expect(cache.recordedCount == 0)

        // Overwriting `/gen1-old` in the new generation 1 marks it recorded now.
        cache.store("/gen1-old", stats(40))
        #expect(cache.recordedCount == 1)
        cache.forgetRecordedHolding(["/gen1-old"], atToo: true)
        #expect(!cache.has("/gen1-old"))
        cache.stopRecording()
    }
}
