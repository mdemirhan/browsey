import Darwin
import Foundation

// MARK: Deterministic PRNG

struct SplitMix64 {
    var state: UInt64
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
    mutating func unit() -> Double { Double(next() >> 11) / Double(1 << 53) }
    mutating func int(_ range: ClosedRange<Int>) -> Int {
        range.lowerBound + Int(next() % UInt64(range.upperBound - range.lowerBound + 1))
    }
    mutating func normal() -> Double {
        let u1 = max(unit(), 1e-12)
        let u2 = unit()
        return sqrt(-2 * log(u1)) * cos(2 * .pi * u2)
    }
}

// MARK: Synthetic home-folder tree

/// All paths, post-order (a folder after the folders inside it, as the walker hands them over), in one blob.
final class Tree {
    var blob: [UInt8] = []
    var offsets: [Int] = [0]
    /// For each folder (by post-order index), the indices of its direct children, siblings consecutive.
    var childLists: [[Int32]] = []
    var depths: [Int] = []
    var nameBytesTotal = 0
    var nameCount = 0
    var nonASCIINames = 0
    var longNames = 0
    var maxPathLen = 0

    var count: Int { offsets.count - 1 }

    func path(_ index: Int) -> String {
        blob.withUnsafeBufferPointer { buf in
            String(decoding: UnsafeBufferPointer(rebasing: buf[offsets[index]..<offsets[index + 1]]), as: UTF8.self)
        }
    }
}

let vocabulary: [String] = [
    "Library", "Caches", "Application Support", "Containers", "Group Containers", "Documents", "Desktop",
    "Downloads", "Pictures", "Movies", "Music", "Projects", "Developer", "node_modules", "src", "build", "dist",
    "Preferences", "Logs", "Saved Application State", "WebKit", "com.apple.Safari", "com.apple.mail",
    "com.microsoft.VSCode", "Xcode", "DerivedData", "Archives", "Data", "tmp", "assets", "images", "resources",
    "Photos Library.photoslibrary", "originals", "resources", "derivatives", "masters", "lib", "include", "tests",
    "Fixtures", "vendor", "packages", "site-packages", ".git", "objects", "refs", "hooks", "Mobile Documents",
    "CloudDocs", "Receipts", "Invoices", "Screenshots", "Backups", "Old Projects", "Archive", "Notes",
]

let lowerChars = Array("abcdefghijklmnopqrstuvwxyz".utf8)
let mixedChars = Array("abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_-.".utf8)
let hexChars = Array("0123456789abcdef".utf8)
// Accented pieces: NFC (precomposed) and NFD (base letter + combining mark), and a little CJK.
let nfcPieces: [[UInt8]] = [
    Array("é".precomposedStringWithCanonicalMapping.utf8), Array("ü".precomposedStringWithCanonicalMapping.utf8),
    Array("ñ".precomposedStringWithCanonicalMapping.utf8), Array("ç".precomposedStringWithCanonicalMapping.utf8),
]
let nfdPieces: [[UInt8]] = [
    Array("é".decomposedStringWithCanonicalMapping.utf8), Array("ü".decomposedStringWithCanonicalMapping.utf8),
    Array("ñ".decomposedStringWithCanonicalMapping.utf8), Array("ç".decomposedStringWithCanonicalMapping.utf8),
]
let cjkPiece: [UInt8] = Array("写真".utf8)

func makeName(_ rng: inout SplitMix64) -> (bytes: [UInt8], nonASCII: Bool) {
    var name: [UInt8] = []
    let kind = rng.unit()
    // Length 5...40, skewed short (mean about 16), a few longer.
    func length() -> Int {
        let roll = rng.unit()
        if roll < 0.002 { return rng.int(121...255) }
        if roll < 0.03 { return rng.int(41...120) }
        let u = rng.unit()
        return 5 + Int(35 * u * u)
    }
    if kind < 0.25 {
        name = Array(vocabulary[rng.int(0...(vocabulary.count - 1))].utf8)
    } else if kind < 0.28 {
        // A UUID-like name.
        for i in 0..<36 { name.append([8, 13, 18, 23].contains(i) ? UInt8(ascii: "-") : hexChars[rng.int(0...15)]) }
    } else if kind < 0.45 {
        // Words with spaces ("Project Notes 2023").
        let target = length()
        while name.count < target {
            if !name.isEmpty { name.append(UInt8(ascii: " ")) }
            name.append(lowerChars[rng.int(0...25)] - 32)
            for _ in 0..<rng.int(2...8) { name.append(lowerChars[rng.int(0...25)]) }
        }
        if name.count > target + 3 { name.removeLast(name.count - target) }
    } else {
        let target = length()
        for _ in 0..<target { name.append(mixedChars[rng.int(0...(mixedChars.count - 1))]) }
    }
    var nonASCII = false
    let accent = rng.unit()
    if accent < 0.04 {
        nonASCII = true
        let position = rng.int(0...name.count)
        let piece: [UInt8]
        if accent < 0.018 {
            piece = nfcPieces[rng.int(0...3)]
        } else if accent < 0.036 {
            piece = nfdPieces[rng.int(0...3)]
        } else {
            piece = cjkPiece
        }
        name.insert(contentsOf: piece, at: position)
    }
    // No leading dot-only or slash issues: names never contain "/".
    return (name, nonASCII)
}

func buildTree(folders: Int, seed: UInt64) -> Tree {
    var rng = SplitMix64(state: seed)
    let tree = Tree()
    tree.blob.reserveCapacity(folders * 140)
    tree.offsets.reserveCapacity(folders + 1)
    tree.childLists.reserveCapacity(folders)
    tree.depths.reserveCapacity(folders)
    var pathBuf: [UInt8] = Array("/Users/alex".utf8)
    let maxDepth = Int(ProcessInfo.processInfo.environment["MAXD"] ?? "14")!
    let sigma = Double(ProcessInfo.processInfo.environment["SIGMA"] ?? "0.9")!
    let cont = Double(ProcessInfo.processInfo.environment["CONT"] ?? "0.8")!
    let wide = Double(ProcessInfo.processInfo.environment["WIDE"] ?? "0.07")!

    // Returns the post-order index of the folder emitted.
    func gen(depth: Int, budget: Int) -> Int32 {
        var childIndices: [Int32] = []
        let rest = budget - 1
        if rest > 0 {
            var k: Int
            if depth == 2 {
                k = rng.int(25...40)
            } else if rng.unit() < wide {
                // A wide folder (caches, node_modules, photo masters).
                k = Int(exp(log(20.0) + rng.unit() * (log(400.0) - log(20.0))))
            } else {
                // 1 + geometric, mean about 3.
                k = 1
                while rng.unit() < cont && k < 40 { k += 1 }
            }
            // Keep depth bounded: enough children that the budget fits in the levels left.
            let levelsLeft = max(1, maxDepth - depth)
            let needed = Int(ceil(pow(Double(rest), 1.0 / Double(levelsLeft))))
            k = min(rest, max(k, needed))

            // Split `rest` among k children, heavy-tailed.
            var weights = [Double](repeating: 0, count: k)
            var total = 0.0
            for i in 0..<k {
                weights[i] = exp(sigma * rng.normal())
                total += weights[i]
            }
            var shares = [Int](repeating: 1, count: k)
            let extra = rest - k
            var assigned = 0
            for i in 0..<k {
                let s = Int(Double(extra) * weights[i] / total)
                shares[i] += s
                assigned += s
            }
            var left = extra - assigned
            var i = 0
            while left > 0 {
                shares[i % k] += 1
                left -= 1
                i += 1
            }

            var seen = Set<[UInt8]>()
            for share in shares {
                var (name, nonASCII) = makeName(&rng)
                if !seen.insert(name).inserted {
                    var n = 2
                    while true {
                        let candidate = name + Array(" \(n)".utf8)
                        if seen.insert(candidate).inserted {
                            name = candidate
                            break
                        }
                        n += 1
                    }
                }
                tree.nameBytesTotal += name.count
                tree.nameCount += 1
                if nonASCII { tree.nonASCIINames += 1 }
                if name.count > 40 { tree.longNames += 1 }
                let saved = pathBuf.count
                pathBuf.append(UInt8(ascii: "/"))
                pathBuf.append(contentsOf: name)
                childIndices.append(gen(depth: depth + 1, budget: share))
                pathBuf.removeLast(pathBuf.count - saved)
            }
        }
        tree.blob.append(contentsOf: pathBuf)
        tree.offsets.append(tree.blob.count)
        tree.childLists.append(childIndices)
        tree.depths.append(depth)
        tree.maxPathLen = max(tree.maxPathLen, pathBuf.count)
        return Int32(tree.count - 1)
    }
    _ = gen(depth: 2, budget: folders)
    return tree
}

// MARK: Measuring

func footprint() -> (phys: Int, peak: Int) {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
        $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
            task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
        }
    }
    precondition(kr == KERN_SUCCESS)
    return (Int(info.phys_footprint), Int(info.ledger_phys_footprint_peak))
}

func mallocInUse() -> Int {
    var stats = malloc_statistics_t()
    malloc_zone_statistics(nil, &stats)
    return Int(stats.size_in_use)
}

func now() -> UInt64 { clock_gettime_nsec_np(CLOCK_UPTIME_RAW) }

func mb(_ bytes: Int) -> String { String(format: "%.1f", Double(bytes) / 1_048_576) }

func stats(for index: Int) -> FolderSizeStats {
    var r = SplitMix64(state: UInt64(index) &* 0x2545_F491_4F6C_DD1D)
    let size = Int64(r.next() % 20_000_000_000)
    return FolderSizeStats(
        sizeBytes: size, diskBytes: (size + 4095) & ~4095, fileCount: Int(r.next() % 50_000),
        folderCount: Int(r.next() % 5_000), dev: 16_777_234, measurement: 1,
        partial: r.next() % 100 == 0 ? .noAccess : [])
}

protocol Cache: AnyObject {
    func store(_ path: String, _ stats: FolderSizeStats)
    func get(_ path: String) -> FolderSizeStats?
    var size: Int { get }
    func probe(_ paths: [String]) -> Int
}

extension OldFolderSizeCache: Cache {
    // probeMany before the commit: compactMap over get.
    func probe(_ paths: [String]) -> Int { paths.reduce(0) { $0 + (get($1) != nil ? 1 : 0) } }
}

extension FolderSizeCache: Cache {
    func probe(_ paths: [String]) -> Int {
        var n = 0
        forEachPresent(in: paths) { _, _ in n += 1 }
        return n
    }
}

// MARK: Main

let args = CommandLine.arguments
guard args.count >= 3, let folders = Int(args[2]) else {
    print("usage: Bench old|new|none <folders> [pauseSeconds]")
    exit(2)
}
let impl = args[1]
let pauseSeconds = args.count >= 4 ? UInt32(args[3]) ?? 0 : 0

let tree = buildTree(folders: folders, seed: 0xB10_5E7)
precondition(tree.count == folders)

// Tree shape.
var depthSum = 0
var depthHist = [Int: Int]()
for d in tree.depths {
    depthSum += d
    depthHist[d, default: 0] += 1
}
let pathLenAvg = Double(tree.blob.count) / Double(folders)
let inRange = (4...12).reduce(0) { $0 + (depthHist[$1] ?? 0) }
let leaves = tree.childLists.reduce(0) { $0 + ($1.isEmpty ? 1 : 0) }
let maxDepth = depthHist.keys.max() ?? 0

// Listing order: one folder's children after another (siblings consecutive), as probeMany is asked.
var listingOrder: [Int32] = []
listingOrder.reserveCapacity(folders)
for list in tree.childLists { listingOrder.append(contentsOf: list) }

let cache: Cache?
switch impl {
case "old": cache = OldFolderSizeCache()
case "new": cache = FolderSizeCache()
default: cache = nil
}

_ = malloc_zone_pressure_relief(nil, 0)
let before = footprint()
let mallocBefore = mallocInUse()

// Fill: each path is made fresh from the blob (as the walker hands over a String(cString:) per folder)
// and dropped after the store, so whatever the cache keeps of it is the cache's own.
let fillStart = now()
if let cache {
    for i in 0..<folders {
        let path = tree.path(i)
        cache.store(path, stats(for: i))
    }
} else {
    // Baseline: the same string making and stats work, nothing kept.
    var sink = 0
    for i in 0..<folders {
        let path = tree.path(i)
        sink &+= path.utf8.count &+ Int(stats(for: i).sizeBytes & 1)
    }
    if sink == 42 { print("") }
}
let fillNs = now() - fillStart

let afterRaw = footprint()
let mallocAfter = mallocInUse()
_ = malloc_zone_pressure_relief(nil, 0)
let after = footprint()

if pauseSeconds > 0 {
    // Paused right after filling (before the lookups make their own strings), for footprint/heap.
    FileHandle.standardError.write(
        Data("pid \(getpid()) physDelta \(mb(after.phys - before.phys)) pausing \(pauseSeconds)s\n".utf8))
    sleep(pauseSeconds)
    withExtendedLifetime(cache) {}
    exit(0)
}

// Lookups: every path once (post-order), with fresh strings made beforehand.
var lookupNs: UInt64 = 0
var probeNs: UInt64 = 0
var found = 0
var probed = 0
if let cache {
    var paths: [String] = []
    paths.reserveCapacity(folders)
    for i in 0..<folders { paths.append(tree.path(i)) }
    let t0 = now()
    var checksum: Int64 = 0
    for p in paths {
        if let s = cache.get(p) {
            found += 1
            checksum &+= s.sizeBytes
        }
    }
    lookupNs = now() - t0
    if checksum == 42 { print("") }

    var listing: [String] = []
    listing.reserveCapacity(listingOrder.count)
    for i in listingOrder { listing.append(tree.path(Int(i))) }
    let t1 = now()
    probed = cache.probe(listing)
    probeNs = now() - t1
    precondition(found == folders && probed == listingOrder.count && cache.size == folders)
}

let result: [String: Any] = [
    "impl": impl, "folders": folders,
    "physDeltaMB": mb(after.phys - before.phys),
    "physDeltaRawMB": mb(afterRaw.phys - before.phys),
    "mallocDeltaMB": mb(mallocAfter - mallocBefore),
    "peakBefore": mb(before.peak), "peakAfter": mb(after.peak), "physBefore": mb(before.phys),
    "peakDeltaMB": mb(max(0, after.peak - before.phys)),
    "bytesPerFolderPhys": (after.phys - before.phys) / folders,
    "bytesPerFolderMalloc": (mallocAfter - mallocBefore) / folders,
    "fillMs": Double(fillNs) / 1e6, "lookupMs": Double(lookupNs) / 1e6, "probeMs": Double(probeNs) / 1e6,
    "avgDepth": Double(depthSum) / Double(folders), "maxDepth": maxDepth,
    "fracDepth4to12": Double(inRange) / Double(folders),
    "avgPathBytes": pathLenAvg, "maxPathBytes": tree.maxPathLen,
    "avgNameBytes": Double(tree.nameBytesTotal) / Double(max(1, tree.nameCount)),
    "nonASCIINames": tree.nonASCIINames, "longNames": tree.longNames,
    "leafFraction": Double(leaves) / Double(folders),
]
let data = try! JSONSerialization.data(withJSONObject: result, options: [.sortedKeys])
print(String(decoding: data, as: UTF8.self))
if impl == "new" || impl == "old" {
    var hist = ""
    for d in depthHist.keys.sorted() { hist += "\(d):\(depthHist[d]!) " }
    FileHandle.standardError.write(Data("depths \(hist)\n".utf8))
}
if pauseSeconds > 0 {
    FileHandle.standardError.write(Data("pid \(getpid()) pausing \(pauseSeconds)s\n".utf8))
    sleep(pauseSeconds)
}
withExtendedLifetime(cache) {}
withExtendedLifetime(tree) {}
