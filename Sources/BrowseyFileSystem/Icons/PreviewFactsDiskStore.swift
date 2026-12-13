// The facts of a folder's pictures kept on disk between launches: each folder's in one small file, beside the
// Previews view's pictures
import BrowseyFoundation
import Foundation
import os

/// The facts read of pictures and PDFs (`PreviewFacts`: their shape, exposure, pages and date taken) kept on disk, so a
/// folder seen in an earlier launch has its shapes at once: Rows lays it out once, before any header is read again.
///
/// - **Where**: `directory`, beside the Previews view's pictures: one file for each folder, named by a hash of the
///   folder's path, which the file holds too (another folder of the same hash is a miss).
/// - **What**: each file's name, its modification time and size as the folder read gave them, and what was found of
///   it: facts, or none. A file in iCloud only isn't kept, as it is read again once it may have come.
/// - **Checked**: a file whose time or size differs from what was kept is a miss, and read again.
/// - **Encrypted volumes**: nothing is kept for a folder on an encrypted volume other than the cache's own, as the
///   Previews view's pictures aren't (`PreviewDiskCache.keeps`).
/// - **Limit**: `limit` folders and `byteLimit` bytes of disk; past either, the least recently written or read first
///   out, down to 80% of both, in the background, a while after launch and after every 200 folders or 20 MB written.
///   A folder read sets its file's date at most once a day.
/// - **Robust**: a file is written to a temporary one and renamed into place; one that can't be read is a miss. Writes
///   wait until the facts stop coming for a second, or 30 seconds at most while a large folder is read, so a folder's
///   facts go in together, on a queue of their own at a low priority; what waits is written at quit too. A temporary
///   file a crash left is removed by the next trim.
public final class PreviewFactsDiskStore: Sendable {
    /// A file as the folder read gave it.
    public struct Stamp: Hashable, Sendable {
        public var modifiedMs: Int64?
        public var sizeBytes: Int64?
        /// The file's sidecars' stamp (`PreviewFacts.sidecarsStamp`); 0 for none.
        public var sidecars: UInt64

        public init(modifiedMs: Int64?, sizeBytes: Int64?, sidecars: UInt64 = 0) {
            self.modifiedMs = modifiedMs
            self.sizeBytes = sizeBytes
            self.sidecars = sidecars
        }
    }

    /// What is kept of a file.
    public struct Kept: Sendable, Hashable {
        public var stamp: Stamp
        public var found: PreviewFacts.Found

        public init(stamp: Stamp, found: PreviewFacts.Found) {
            self.stamp = stamp
            self.found = found
        }
    }

    /// The folder's file as written: its files in a list, each with its name, as a dictionary's keys would take two
    /// names that differ only in how an accent is written for one.
    private struct Folder: Codable {
        var version: Int
        var path: String
        var files: [File]

        /// The files by name, compared byte by byte.
        var byName: [DiskPath: File] {
            Dictionary(files.map { (DiskPath($0.name), $0) }, uniquingKeysWith: { _, last in last })
        }
    }

    private struct File: Codable {
        var name: String
        var modified: Int64?
        var size: Int64?
        var width: Double?
        var height: Double?
        var exposure: String?
        var pages: Int?
        var taken: Int64?
        var sidecars: UInt64?
        var rating: Int8?
        var turn: UInt8?

        init(name: String, _ kept: Kept) {
            self.name = name
            modified = kept.stamp.modifiedMs
            size = kept.stamp.sizeBytes
            sidecars = kept.stamp.sidecars == 0 ? nil : kept.stamp.sidecars
            if case .facts(let facts) = kept.found {
                width = facts.width
                height = facts.height
                exposure = facts.exposure
                pages = facts.pages
                taken = facts.takenClockMs
                rating = facts.rating?.byte
                turn = facts.sidecarTurn
            }
        }

        var kept: Kept {
            let found: PreviewFacts.Found =
                if let width, let height {
                    .facts(
                        PreviewFacts(
                            width: width, height: height, exposure: exposure, pages: pages, takenClockMs: taken,
                            rating: rating.flatMap(XMPRating.init(byte:)),
                            sidecarTurn: turn.flatMap { (1...8).contains($0) ? $0 : nil }))
                } else {
                    .none
                }
            return Kept(stamp: Stamp(modifiedMs: modified, sizeBytes: size, sidecars: sidecars ?? 0), found: found)
        }
    }

    /// 2: the rating and the sidecar's turn, and the sidecars' stamp; a folder kept by 1 is read again once.
    /// 3: a camera's own rating of 0 no longer unrates a picture (`XMPSummary`): the ratings kept by 2 are read again.
    /// 4: the date taken is the camera's clock (`PreviewFacts.takenClockMs`), no longer a moment in the time zone it
    /// was read in: the dates kept by 3 are read again.
    /// 5: the files in a list, each with its name, told apart byte by byte: two names that differ only in how an
    /// accent is written each have their own facts.
    public static let formatVersion = 5
    /// How long writes wait after the last fact came, so a folder's facts go in together, and how long at most while
    /// they keep coming.
    let writeAfter: TimeInterval
    let writeWithin: TimeInterval
    /// How old a file read may be before its date is set again: at most once a day.
    static let touchAfter: TimeInterval = 24 * 60 * 60
    /// The share of the limit a trim leaves.
    static let trimTarget = 0.8
    /// How many folders are written between looks at the count.
    static let checkEvery = 200
    /// How many bytes of facts are written between looks at the size.
    static let checkEveryBytes = 20 << 20

    private struct State {
        var limit: Int
        /// The facts waiting to be written, by folder, then by file name.
        var pending: [DiskPath: [DiskPath: Kept]] = [:]
        /// Those being written now, which a load in the meantime finds as it would the file written.
        var writing: [DiskPath: [DiskPath: Kept]] = [:]
        var writeWaits = false
        /// When the first and the last of the facts waiting came (system uptime).
        var firstPending: TimeInterval = 0
        var lastPending: TimeInterval = 0
        var writtenSinceCheck = 0
        var bytesSinceCheck = 0
        var trimWaits = false
    }

    public let directory: DiskPath
    /// The space the folders' files take on disk at most, beside their count.
    let byteLimit: Int
    private let state: OSAllocatedUnfairLock<State>
    private let queue: DispatchQueue
    private let now: @Sendable () -> TimeInterval
    private let givenVolume: String?
    private let encrypted: (@Sendable (String) -> Bool)?
    private let onLocalDisk: @Sendable (String) -> Bool?
    private let firstWalkAfter: TimeInterval

    /// A store in `directory` of `limit` folders at most, taking `byteLimit` bytes of disk at most. `now` is the clock its dates are read by; `ownVolume` the
    /// token of the volume it is on (found from `directory` when nil); `encrypted` says whether a folder's volume is
    /// encrypted (a test's stands for one); `onLocalDisk` whether a folder is on a disk of this Mac's rather than a
    /// share, nil when that can't be told (by the mount table when nil); `firstWalkAfter` how long after `walkSoon` the first trim waits.
    public init(
        directory: DiskPath, limit: Int = 20_000, byteLimit: Int = 100 << 20,
        now: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 }, ownVolume: String? = nil,
        encrypted: (@Sendable (String) -> Bool)? = nil,
        onLocalDisk: (@Sendable (String) -> Bool?)? = nil, firstWalkAfter: TimeInterval = 30,
        writeAfter: TimeInterval = 1, writeWithin: TimeInterval = 30
    ) {
        self.writeAfter = writeAfter
        self.writeWithin = writeWithin
        self.directory = directory
        self.byteLimit = byteLimit
        state = OSAllocatedUnfairLock(initialState: State(limit: limit))
        queue = DispatchQueue(label: "browsey.previews.facts", qos: .utility)
        self.now = now
        givenVolume = ownVolume
        self.encrypted = encrypted
        self.onLocalDisk = onLocalDisk ?? { VolumeTokens.localness($0) }
        self.firstWalkAfter = firstWalkAfter
    }

    /// The folders kept at most.
    public var limit: Int {
        get { state.withLock { $0.limit } }
        set { state.withLock { $0.limit = newValue } }
    }

    // MARK: Reading

    /// What is kept of the folder's files, by name (a `DiskPath` of the name alone, told apart byte by byte); nothing
    /// for a folder not kept or not seen. Reads a file: off the main thread.
    public func load(folder: String) -> [DiskPath: Kept] {
        guard keeps(folder: folder) else { return [:] }
        let key = DiskPath(folder)
        let file = filePath(folder: folder)
        var kept: [DiskPath: Kept] = [:]
        if let stored = read(file, folder: key) {
            touch(file)
            kept.reserveCapacity(stored.files.count)
            for file in stored.files { kept[DiskPath(file.name)] = file.kept }
        }
        // Written since, not yet on disk, or being written: the newer, those waiting the newest.
        let (writing, pending) = state.withLock { ($0.writing[key] ?? [:], $0.pending[key] ?? [:]) }
        for (name, file) in writing { kept[name] = file }
        for (name, file) in pending { kept[name] = file }
        return kept
    }

    // MARK: Writing

    /// Keeps what was found of a file of `folder`, a moment later with the rest of what was found then. A file in
    /// iCloud only is passed over, and so are facts for now, read while a sidecar was.
    public func record(folder: String, name: String, _ kept: Kept) {
        switch kept.found {
        case .inCloudOnly, .forNow: return
        case .facts, .none: break
        }
        let uptime = ProcessInfo.processInfo.systemUptime
        let start = state.withLock { state -> Bool in
            state.pending[DiskPath(folder), default: [:]][DiskPath(name)] = kept
            state.lastPending = uptime
            guard !state.writeWaits else { return false }
            state.writeWaits = true
            state.firstPending = uptime
            return true
        }
        guard start else { return }
        writeOnceQuiet(after: writeAfter)
    }

    /// Writes what waits once nothing has come for `writeAfter`, or `writeWithin` after the first came.
    private func writeOnceQuiet(after delay: TimeInterval) {
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self else { return }
            let now = ProcessInfo.processInfo.systemUptime
            let wait = state.withLock { state -> TimeInterval in
                let quiet = state.lastPending + writeAfter - now
                let latest = state.firstPending + writeWithin - now
                return min(quiet, latest)
            }
            if wait > 0.001 { writeOnceQuiet(after: wait) } else { writePending() }
        }
    }

    /// Removes every folder's facts, those waiting to be written too; facts found after it are kept again. On the
    /// store's queue, after the writes under way. Whether every one went (`CacheFormats.empty`).
    public func clear() async -> Bool {
        await withCheckedContinuation { (done: CheckedContinuation<Bool, Never>) in
            queue.async {
                self.state.withLock {
                    $0.pending = [:]
                    $0.writing = [:]
                    $0.writtenSinceCheck = 0
                    $0.bytesSinceCheck = 0
                }
                done.resume(returning: CacheFormats.empty(self.directory, isEntry: Self.isEntry))
            }
        }
    }

    /// Whether facts wait to be written, or are being written: the store holds more than its files say.
    public var hasUnwritten: Bool { state.withLock { !$0.pending.isEmpty || !$0.writing.isEmpty } }

    /// The space the folders' files take on disk; nil where it can't be read. Not on the store's queue, which quit
    /// flushes and waits on: a walk of thousands of files holds nothing up.
    public func bytesOnDisk() async -> Int? {
        let directory = self.directory
        return await Task.detached(priority: .utility) {
            CacheFormats.bytes(in: directory, isEntry: Self.isEntry)
        }.value
    }

    /// Writes what waits now, on the calling thread: for a test, and at quit.
    public func flush() {
        queue.sync { writePending() }
    }

    private func writePending() {
        let pending = state.withLock { state -> [DiskPath: [DiskPath: Kept]] in
            state.writeWaits = false
            state.writing = state.pending
            defer { state.pending = [:] }
            return state.pending
        }
        guard !pending.isEmpty else { return }
        var written = 0
        for (folder, files) in pending where keeps(folder: folder.string) {
            written += write(folder: folder, files: files)
        }
        let bytes = written
        state.withLock { $0.writing = [:] }
        let trim = state.withLock { state -> Bool in
            state.writtenSinceCheck += pending.count
            state.bytesSinceCheck += bytes
            guard state.writtenSinceCheck >= Self.checkEvery || state.bytesSinceCheck >= Self.checkEveryBytes
            else { return false }
            state.writtenSinceCheck = 0
            state.bytesSinceCheck = 0
            return true
        }
        if trim { trimNow() }
    }

    /// The file of `folder` at `file`, as this version writes it.
    private func read(_ file: DiskPath, folder: DiskPath) -> Folder? {
        guard let data = try? Data(contentsOf: file.url(isDirectory: false)),
            let stored = try? PropertyListDecoder().decode(Folder.self, from: data),
            stored.version == Self.formatVersion, DiskPath(stored.path) == folder
        else { return nil }
        return stored
    }

    /// Writes the facts of `folder`'s `files` into its file, with what it kept of the others; the bytes written.
    @discardableResult
    private func write(folder: DiskPath, files: [DiskPath: Kept]) -> Int {
        let file = filePath(folder: folder.string)
        var byName = read(file, folder: folder)?.byName ?? [:]
        // Files gone from the folder since go, so a folder whose files come and go doesn't keep every one it ever held.
        // Only on a disk of this Mac's: the folder is listed on the queue quit waits on, and a share that stopped
        // answering would hold quit there; a share's folder keeps what it had, within the store's limit.
        if !byName.isEmpty, onLocalDisk(folder.string) == true, let names = Self.names(inFolder: folder.string) {
            byName = byName.filter { names.contains($0.key.string) }
        }
        for (name, kept) in files { byName[name] = File(name: name.string, kept) }
        let stored = Folder(version: Self.formatVersion, path: folder.string, files: Array(byName.values))
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let data = try? encoder.encode(stored) else { return 0 }
        let bucket = file.parent
        try? FileManager.default.createDirectory(at: bucket.url(isDirectory: true), withIntermediateDirectories: true)
        let temporary = bucket.appending(".\(file.name).\(UUID().uuidString)")
        guard (try? data.write(to: temporary.url(isDirectory: false))) != nil else { return 0 }
        if rename(temporary.string, file.string) != 0 {
            try? FileManager.default.removeItem(atPath: temporary.string)
            return 0
        }
        return data.count
    }

    /// The names in `folder` now, as its listing gives them; nil when it can't be listed to its end (gone, or a disk
    /// that stopped answering), so nothing kept is let go on a guess. Compared as `String`s, a name written with its
    /// accents another way is the same: a file is let go only once nothing in its folder may be it.
    static func names(inFolder folder: String) -> Set<String>? {
        guard let listing = opendir(folder) else { return nil }
        defer { closedir(listing) }
        var names = Set<String>()
        while true {
            // Set before each read: readdir says the end and a failure alike, with errno telling them apart.
            errno = 0
            guard let item = readdir(listing) else { break }
            let name = withUnsafeBytes(of: item.pointee.d_name) { bytes in
                String(decoding: bytes.prefix(Int(item.pointee.d_namlen)), as: UTF8.self)
            }
            if name != "." && name != ".." { names.insert(name) }
        }
        return errno == 0 ? names : nil
    }

    // MARK: Which folders

    /// Whether a folder's facts are kept: not those of an encrypted volume other than the store's own, whose facts
    /// would otherwise stay readable on this one after it is ejected. Asked each time a folder is read or written, as
    /// the volume at a path can change (another disk of the same name, a volume encrypted while mounted). A share's
    /// folder is kept without a look at its volume: a share is no encrypted volume of this Mac's, and a `statfs` of
    /// one that stopped answering waits for it, on the queue quit waits on (`onLocalDisk` asks the mount table). A
    /// folder the mount table can't place is looked at, as any disk of this Mac's.
    func keeps(folder: String) -> Bool {
        if onLocalDisk(folder) == false { return true }
        if let encrypted { return !encrypted(folder) || folderVolume(folder) == ownVolume }
        guard let volume = VolumeTokens.volume(ofPath: folder) else { return false }
        return !volume.encrypted || volume.token == ownVolume
    }

    private func folderVolume(_ folder: String) -> String? { VolumeTokens.token(ofPath: folder) }

    private var ownVolume: String? {
        if let givenVolume { return givenVolume }
        var folder = directory
        while true {
            if let token = VolumeTokens.token(ofPath: folder.string) { return token }
            let parent = folder.parent
            guard parent != folder else { return nil }
            folder = parent
        }
    }

    // MARK: Files

    /// Whether `name`, in the folder of entries `bucket`, is one of the store's files as it writes them (`filePath`):
    /// `<hash>.facts`, the hash 16 hex digits whose last two name the folder it is in, or a write's temporary file
    /// (`.<hash>.facts.<UUID>`). What its trims and clears take, and nothing else.
    public static func isEntry(bucket: String, name: String) -> Bool {
        let hash: Substring
        if let match = name.wholeMatch(of: fileName) {
            hash = match.output.1
        } else if let match = name.wholeMatch(of: temporaryName) {
            hash = match.output.1
        } else {
            return false
        }
        return hash.suffix(2) == bucket
    }

    private nonisolated(unsafe) static let fileName = /([0-9a-f]{16})\.facts/
    private nonisolated(unsafe) static let temporaryName =
        /\.([0-9a-f]{16})\.facts\.[0-9A-F]{8}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{4}-[0-9A-F]{12}/

    /// The folder's file: in one of 256 folders by its hash, so none holds tens of thousands.
    func filePath(folder: String) -> DiskPath {
        let hash = Self.hash(folder)
        return directory.appending(String(format: "%02x", hash & 0xff))
            .appending(String(format: "%016llx", hash) + ".facts")
    }

    func fileURL(folder: String) -> URL { filePath(folder: folder).url(isDirectory: false) }

    static func hash(_ text: String) -> UInt64 {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash = hash &* 0x100_0000_01b3
        }
        return hash
    }

    /// Sets a file read's date, at most once a day, so the folders read often are the last to go.
    private func touch(_ file: DiskPath) {
        let at = now()
        guard
            let modified = (try? FileManager.default.attributesOfItem(atPath: file.string))?[.modificationDate]
                as? Date,
            at - modified.timeIntervalSince1970 > Self.touchAfter
        else { return }
        try? FileManager.default.setAttributes(
            [.modificationDate: Date(timeIntervalSince1970: at)], ofItemAtPath: file.string)
    }

    // MARK: Trimming

    /// The first trim, at launch, a while on.
    public func walkSoon() {
        let start = state.withLock { state -> Bool in
            guard !state.trimWaits else { return false }
            state.trimWaits = true
            return true
        }
        guard start else { return }
        queue.asyncAfter(deadline: .now() + firstWalkAfter) { [weak self] in
            guard let self else { return }
            state.withLock { $0.trimWaits = false }
            trimNow()
        }
    }

    /// Removes the least recently written or read folders past `limit`, or past `byteLimit` of disk, down to
    /// `trimTarget` of both: on the store's queue. A file's size is the space it takes on disk, whole blocks.
    func trimNow() {
        // Only the store's own files, in its folders of entries, as a clear takes them: nothing else under its folder,
        // whatever it is named. Those it finds are trimmed, all of them found or not.
        guard let found = CacheFormats.entries(in: directory, isEntry: Self.isEntry)?.entries else { return }
        let stale = Int(now()) - 60 * 60
        var files: [CacheFormats.Entry] = []
        var total = 0
        for entry in found {
            if NodePath.basename(entry.path).hasPrefix(".") {
                // A temporary file a crash left mid-write.
                if entry.used < stale { unlink(entry.path) }
                continue
            }
            files.append(entry)
            total += entry.bytes
        }
        let limit = self.limit
        guard files.count > limit || total > byteLimit else { return }
        files.sort { $0.used < $1.used }
        let (keepCount, keepBytes) = (Int(Double(limit) * Self.trimTarget), Int(Double(byteLimit) * Self.trimTarget))
        var (count, bytes) = (files.count, total)
        for file in files {
            guard count > keepCount || bytes > keepBytes else { break }
            // Only what went counts: a file that can't be removed leaves the others to go in its place.
            guard unlink(file.path) == 0 else { continue }
            count -= 1
            bytes -= file.bytes
        }
    }
}
