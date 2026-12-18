// The shapes and exposures of a folder's pictures, read ahead off the main thread for the Previews view
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import os

/// The facts read of pictures and PDFs (their shape, exposure, pages), for the app: kept by path with the file's
/// modification time and size as the folder read gave them, so a file changed since is read again. Fifty thousand at
/// most, or a quarter more than the largest folder shown, up to 200,000; the least recently used let go first; what a
/// file has none of is kept too, so it isn't read again. A file in iCloud only has none for now, a picture whose
/// sidecar is has its own facts for now, and a file with no time and size (a link) has what was read of it for now:
/// each is read again by the next list of files to read that holds it.
@MainActor
final class PreviewFactsCache {
    static let shared = PreviewFactsCache()

    /// What the folder read says of the file and its sidecars: a file with another is read again.
    struct Stamp: Hashable, Sendable {
        var modifiedMs: Int64?
        var sizeBytes: Int64?
        /// Its sidecars' stamp (`PreviewFacts.sidecarsStamp`); 0 for none.
        var sidecars: UInt64

        init(_ entry: DirectoryEntry, sidecars: [DirectoryEntry] = []) {
            modifiedMs = entry.modifiedMs
            sizeBytes = entry.sizeBytes
            self.sidecars = PreviewFacts.sidecarsStamp(sidecars)
        }
    }

    private struct Kept {
        var stamp: Stamp
        var found: PreviewFacts.Found
    }

    static let capacity = 50_000
    /// The most it grows to for a folder of more files: a few hundred bytes each, path and all, so 60 MB at most,
    /// and only while such a folder was shown since launch.
    static let largestCapacity = 200_000
    private var kept = LRUCache<DiskPath, Kept>(capacity: PreviewFactsCache.capacity)

    /// How many files' facts it keeps at most now.
    var capacity: Int { kept.capacity }
    /// The most `makeRoom` grows it to (`largestCapacity`; a test's own, smaller).
    private(set) var largest = PreviewFactsCache.largestCapacity

    /// A pane takes in a folder of `count` files: the facts of all of them, and a quarter more of other folders', are
    /// kept, up to `largestCapacity`, so that a folder of more than 50,000 isn't read again whole each time it is read.
    func makeRoom(for count: Int) {
        let wanted = min(largest, count + count / 4)
        if wanted > kept.capacity { kept.capacity = wanted }
    }

    /// Keeps `capacity` files' facts at most, and grows to `largest` at most, for a test of a folder past them.
    func limit(to capacity: Int, largest: Int) {
        kept.capacity = capacity
        self.largest = largest
    }

    init() {
        // A few bytes each: half go when macOS is short of memory, however short.
        MemoryPressure.shared.subscribe(self) { [weak self] _ in
            guard let self else { return }
            self.kept.keepNewest(self.kept.count / 2)
        }
    }

    /// What is known of a file as it is now.
    enum Known {
        /// Read: its facts, nil when it has none.
        case read(PreviewFacts?)
        /// Read for now, to be read again by the next list of files that holds it: in iCloud only when it was looked
        /// at, the file or a sidecar of it, the picture's own facts for now (nil for a file in iCloud only); or with no
        /// time and size to tell a change by (a link, which a listing gives none), what was read of it.
        case forNow(PreviewFacts?)
        case unknown
    }

    /// What is known of the file as it is now (its stamp, with its sidecars'), now the most recently used: the folder on
    /// screen's are the last to go.
    func known(_ key: DiskPath, _ stamp: Stamp) -> Known {
        guard let found = kept.read(key), found.stamp == stamp else { return .unknown }
        // Without a time or a size, the stamp would match whatever became of the file: never final.
        if stamp.modifiedMs == nil && stamp.sizeBytes == nil { return .forNow(found.found.facts) }
        switch found.found {
        case .facts(let facts): return .read(facts)
        case .none: return .read(nil)
        case .inCloudOnly, .unanswered: return .forNow(nil)
        case .forNow(let facts): return .forNow(facts)
        }
    }

    /// The facts read of the file as it is now: nil while they aren't known, `.some(nil)` when it has none (a file in
    /// iCloud only, for now), and a picture's own facts while a sidecar of it is in iCloud only.
    func facts(of key: DiskPath, _ stamp: Stamp) -> PreviewFacts?? {
        switch known(key, stamp) {
        case .read(let facts): .some(facts)
        case .forNow(let facts): .some(facts)
        case .unknown: nil
        }
    }

    /// The facts last read of the file, as it is now or as it was before it changed; nil when never read, `.some(nil)`
    /// when it had none. What a filter keeps showing by while the file is read again.
    func lastFacts(of key: DiskPath) -> PreviewFacts?? {
        guard let found = kept.read(key) else { return nil }
        switch found.found {
        case .facts(let facts), .forNow(let facts): return .some(facts)
        case .none, .inCloudOnly, .unanswered: return .some(nil)
        }
    }

    func keep(_ found: PreviewFacts.Found, of key: DiskPath, stamp: Stamp) {
        _ = kept.write(Kept(stamp: stamp, found: found), for: key)
    }

    var count: Int { kept.count }

    func removeAll() { kept.removeAll() }
}

/// Reads the facts of a pane's pictures, off the main thread and outside Swift's shared pool (`BlockingWork`), as a
/// disk may stop answering. A list is looked up first in the facts kept on disk (`PreviewFactsDiskStore`), then read
/// in its order by two readers (`readersAtOnce`), a camera's RAWs as any other file. Another goes on with the list, up
/// to four, when a file holds every reader past `stuckAfter`, and what was read before it is told at once. The files to
/// read first (those in view, as the pane scrolls) go before the rest, at the pictures' priority, and are told a
/// frame's worth at a time; the rest at a low priority, told every tenth of a second. A new list takes the place of
/// what was left of the last, so what is read is always the folder on screen's; `pause` holds the list where it is
/// while the pane is out of sight, and `stop` ends it.
@MainActor
final class PreviewFactsReading {
    struct Wanted: Sendable {
        var key: DiskPath
        var path: String
        var stamp: PreviewFactsCache.Stamp
        /// Its sidecars' paths, read with it for its rating and turn.
        var sidecars: [String] = []
        /// A link, or a picture with a sidecar that is one, read through to the file it leads to: its facts aren't
        /// kept on disk nor looked up there, as that file may be on an encrypted disk other than the one the link is
        /// on, which the folder's look at its own disk wouldn't see.
        var isLink = false

        init(key: DiskPath, path: String, stamp: PreviewFactsCache.Stamp, sidecars: [String] = [], isLink: Bool = false)
        {
            self.key = key
            self.path = path
            self.stamp = stamp
            self.sidecars = sidecars
            self.isLink = isLink
        }

        /// The file `entry` of a folder's listing, with its sidecars, as every view asks for it.
        init(_ entry: DirectoryEntry, key: DiskPath, sidecars: [DirectoryEntry]) {
            self.init(
                // path-border
                key: key, path: entry.path.string, stamp: PreviewFactsCache.Stamp(entry, sidecars: sidecars),
                // path-border
                sidecars: sidecars.map(\.path.string), isLink: entry.isSymlink || sidecars.contains(where: \.isSymlink))
        }

        /// The file as the folder read gave it: one asked for again with another stamp (changed in place, or still
        /// being copied in when it was first read) is read again.
        var version: Version { Version(key: key, stamp: stamp) }
    }

    struct Version: Hashable, Sendable {
        var key: DiskPath
        var stamp: PreviewFactsCache.Stamp
    }

    /// What was found of a file, read or looked up on disk, for the version it was asked for: told as it was found, so
    /// a reader of many files has it whatever the facts kept for the app let go of since.
    struct Read: Sendable {
        var key: DiskPath
        var stamp: PreviewFactsCache.Stamp
        var found: PreviewFacts.Found
    }

    /// What is left to read, shared with the threads that read it: the list, and the files to read first.
    private final class Queue: Sendable {
        struct Lane {
            var items: [Wanted] = []
            var next = 0

            /// The next file not read or being read, those before it passed; nil when there is none.
            mutating func peek(_ taken: Set<Version>) -> Wanted? {
                while next < items.count, taken.contains(items[next].version) { next += 1 }
                return next < items.count ? items[next] : nil
            }

            /// The next file not read or being read, taken from it.
            mutating func take(_ taken: Set<Version>) -> Wanted? {
                guard let one = peek(taken) else { return nil }
                next += 1
                return one
            }

            /// Whether files wait in it, read or not: a look that costs nothing.
            var hasMore: Bool { next < items.count }

            /// What is left of it, from its next file.
            var left: Lane { Lane(items: Array(items[next...]), next: 0) }
        }

        struct State {
            /// Which list is being read: a hop of an earlier one stops at its next file, and what it read is dropped.
            var generation = 0
            var list = Lane()
            var first = Lane()
            /// Those read or being read, of this list, each as it was asked for.
            var taken = Set<Version>()
            var paused = false
            /// The files still to be looked up on disk before any file is read: the list, or files added to it.
            var toLookUp: [Wanted] = []
            /// A reader looks them up now: no file is read until it is done.
            var lookingUp = false
            /// The readers reading a file now: which, and since when.
            var busy: [Int: (since: ContinuousClock.Instant, key: DiskPath)] = [:]
            /// What was read and not yet told, of this list.
            var read: [(Wanted, PreviewFacts.Found)] = []
            /// The newest version asked for of each file of this list: a read of an older one, which another reader
            /// may end after the newer one's (a sidecar changed meanwhile), isn't told.
            var latest: [DiskPath: PreviewFactsCache.Stamp] = [:]

            /// Notes `wanted` as the newest versions asked for.
            mutating func asked(_ wanted: [Wanted]) {
                for item in wanted { latest[item.key] = item.stamp }
            }

            /// Whether files are to be looked up on disk, or are being: none is read until they are.
            var looksUp: Bool { lookingUp || !toLookUp.isEmpty }

            /// Whether a file is left to read, of those to read first or the list.
            mutating func hasOne() -> Bool {
                let taken = self.taken
                return first.peek(taken) != nil || list.peek(taken) != nil
            }
        }

        let state = OSAllocatedUnfairLock(initialState: State())

        var generation: Int { state.withLock { $0.generation } }

        /// The next file of `generation` to read, and whether it is one to read first; nil once there is none, or the
        /// list was replaced, paused or stopped.
        func take(_ generation: Int) -> (wanted: Wanted, first: Bool)? {
            state.withLock { state in
                // Files added to be looked up on disk are, before any is read: the reader goes back to look them up.
                guard state.generation == generation, !state.paused, !state.looksUp else { return nil }
                let taken = state.taken
                let next: Wanted
                let first: Bool
                if let one = state.first.take(taken) {
                    (next, first) = (one, true)
                } else if let one = state.list.take(taken) {
                    (next, first) = (one, false)
                } else {
                    return nil
                }
                state.taken.insert(next.version)
                return (next, first)
            }
        }

        /// Whether a reader has work of `generation` now: files to look up on disk that no reader is looking up, or a
        /// file to read.
        func hasWork(_ generation: Int) -> Bool {
            state.withLock { state in
                guard state.generation == generation, !state.paused, !state.lookingUp else { return false }
                return !state.toLookUp.isEmpty || state.hasOne()
            }
        }

        /// How many readers `generation` reads with now: `readers` while files are left, and one while files are
        /// looked up on disk.
        func readersWanted(_ generation: Int, readers: Int) -> Int {
            state.withLock { state in
                guard state.generation == generation, !state.paused else { return 0 }
                if state.looksUp { return 1 }
                return state.hasOne() ? readers : 0
            }
        }

        /// Whether the files to read first are all read or being read.
        func firstAreTaken() -> Bool {
            state.withLock { state in
                let taken = state.taken
                return state.first.peek(taken) == nil
            }
        }

        /// The whole list to look up on disk, once, for `generation`; nil when it was looked up, or isn't to be.
        func takeLookUp(_ generation: Int) -> [Wanted]? {
            state.withLock { state in
                guard state.generation == generation, !state.lookingUp, !state.toLookUp.isEmpty else { return nil }
                defer {
                    state.toLookUp = []
                    state.lookingUp = true
                }
                return state.toLookUp
            }
        }

        /// The files taken to look up on disk for `generation` are looked up: files may be read again.
        func lookedUp(_ generation: Int) {
            state.withLock { state in
                guard state.generation == generation else { return }
                state.lookingUp = false
            }
        }

        /// Marks files found on disk as read for this list.
        func markTaken(_ versions: [Version], _ generation: Int) {
            state.withLock { state in
                guard state.generation == generation else { return }
                state.taken.formUnion(versions)
            }
        }

        /// `reader` reads a file from now; nil once it is done with it.
        func setBusy(_ reader: Int, _ file: (since: ContinuousClock.Instant, key: DiskPath)?) {
            state.withLock { $0.busy[reader] = file }
        }

        /// The files being read for longer than `limit`.
        func stuck(longerThan limit: Duration) -> Set<DiskPath> {
            state.withLock { state in
                let now = ContinuousClock.now
                return Set(state.busy.values.filter { now - $0.since > limit }.map(\.key))
            }
        }

        /// What a reader found of a file of `generation`, kept until it is told.
        func found(_ wanted: Wanted, _ found: PreviewFacts.Found, _ generation: Int) {
            state.withLock { state in
                guard state.generation == generation, state.latest[wanted.key].map({ $0 == wanted.stamp }) ?? true
                else { return }
                state.read.append((wanted, found))
            }
        }

        /// What was read and not yet told, now told.
        func takeRead() -> [(Wanted, PreviewFacts.Found)] {
            state.withLock { state in
                defer { state.read = [] }
                return state.read
            }
        }

        /// Whether each of the `readers` reading has been held by one file for longer than `limit`: one between two
        /// files is reading on.
        func allStuck(longerThan limit: Duration, readers: Int) -> Bool {
            state.withLock { state in
                let now = ContinuousClock.now
                return state.busy.count >= readers && state.busy.values.allSatisfy { now - $0.since > limit }
            }
        }

        /// Whether files to read first wait: those in view, which rows wait for.
        func firstWait() -> Bool {
            state.withLock { $0.first.hasMore }
        }

        /// Whether `generation` has files left to read, not read or being read, and isn't paused.
        func hasMore(_ generation: Int) -> Bool {
            state.withLock { state in
                guard state.generation == generation, !state.paused else { return false }
                return state.looksUp || state.hasOne()
            }
        }
    }

    private let cache: PreviewFactsCache
    /// Reads a file's facts, given its sidecars and whether its read is still wanted (a movie's waits on AVFoundation,
    /// and lets go once the list is replaced or stopped).
    typealias ReadFacts = @Sendable (String, [String], @escaping @Sendable () -> Bool) -> PreviewFacts.Found
    private let read: ReadFacts
    /// Where the facts read are kept between launches, looked up before any file is read; nil keeps none.
    private let disk: PreviewFactsDiskStore?
    /// Told what was found of the files read, in a batch.
    var onRead: ([Read]) -> Void = { _ in }
    private let queue = Queue()
    /// The readers, by number: `readersAtOnce` while files are left, and another for each that a file holds past
    /// `stuckAfter`.
    private var tasks: [Int: Task<Void, Never>] = [:]
    private var nextReader = 0
    /// How long a batch of what was read waits to be told, at most.
    nonisolated static let batchTime: Duration = .milliseconds(100)
    /// How long a batch of the files to read first waits, at most: a frame, so the rows in view come in as their
    /// shapes are read.
    nonisolated static let firstBatchTime: Duration = .milliseconds(16)
    /// How long a file may hold a reader before another goes on with the rest of the list (a disk or a share that
    /// stopped answering holds the first alone): sooner than a row gives up waiting for a file (`lateAfter`), so the
    /// files behind one stuck are read in time. And how many read at most.
    var stuckAfter: Duration = .milliseconds(300)
    static let mostReaders = 4
    /// How many read the list at once while no file holds them: two read a folder of RAWs about 1.7 times as fast as
    /// one. A test reads with one to see the order files are read in.
    var readersAtOnce = 2

    init(
        cache: PreviewFactsCache = .shared,
        read: @escaping ReadFacts = { PreviewFacts.find($0, sidecars: $1, isCancelled: $2) },
        disk: PreviewFactsDiskStore? = nil
    ) {
        self.cache = cache
        self.read = read
        self.disk = disk
    }

    /// Whether it is reading now, for a test.
    var isReading: Bool { !tasks.isEmpty }
    /// How many read at once now, for a test.
    var readers: Int { tasks.count }

    /// The files whose reads have taken longer than `limit` so far: a disk or a share slow to answer for them.
    func stuckFiles(longerThan limit: Duration) -> Set<DiskPath> { queue.stuck(longerThan: limit) }

    /// Whether every reader it may have is held by a file past `stuckAfter`: the files not read yet won't be until one
    /// comes back.
    var isHeld: Bool {
        tasks.count >= Self.mostReaders && queue.allStuck(longerThan: stuckAfter, readers: tasks.count)
    }
    /// Where the reading is, and how many batches it told: for a test that waited too long to say where it stopped.
    private(set) var stage = "not started"
    private var batchesTold = 0
    /// The reading as it is now, for a test that waited too long.
    var state: String {
        let left = queue.state.withLock { state in
            "generation \(state.generation), \(state.list.next) of \(state.list.items.count) taken, "
                + "\(state.first.next) of \(state.first.items.count) first, paused \(state.paused)"
        }
        return "\(stage) after \(batchesTold) batches; \(left); \(tasks.count) readers"
    }

    /// Reads `wanted`, in their order, in the place of what was left to read: those read before for this list are
    /// passed over. Held (`pause`), it waits for `resume`: a new list doesn't start a pane out of sight reading.
    func read(_ wanted: [Wanted]) {
        tasks = [:]
        let lookUp = disk != nil
        queue.state.withLock { state in
            state.generation += 1
            state.list = Queue.Lane(items: wanted)
            state.first = Queue.Lane()
            state.latest = [:]
            state.asked(wanted)
            state.taken = []
            state.toLookUp = lookUp ? wanted : []
            state.lookingUp = false
            state.busy = [:]
            state.read = []
        }
        start()
    }

    /// Reads `wanted` before the rest of the list, in the place of those to read first before: the files in view as
    /// the pane scrolls. Those already read as they are are passed over, and those of the list stay in it.
    func readFirst(_ wanted: [Wanted]) {
        queue.state.withLock { state in
            state.first = Queue.Lane(items: wanted)
            state.asked(wanted)
        }
        start()
    }

    /// Reads `wanted` too, before the rest of the list: files that came into the folder, or changed in it, which are
    /// read again though they were read before for this list. `lookingUp`: looked up on disk first, as a list is,
    /// files wanted that may have been read before (the Rating filter's).
    func add(_ wanted: [Wanted], lookingUp: Bool = false) {
        guard !wanted.isEmpty else { return }
        let lookUp = lookingUp && disk != nil
        queue.state.withLock { state in
            if lookUp { state.toLookUp.append(contentsOf: wanted) }
            // Files the Rating filter asks for are those whose facts aren't known: read before for this list, the facts
            // kept of them were let go of since (macOS short of memory), and they are read again.
            if lookingUp { state.taken.subtract(wanted.map(\.version)) }
            state.list.items.append(contentsOf: wanted)
            state.first = state.first.left
            state.first.items.append(contentsOf: wanted)
            state.asked(wanted)
        }
        start()
    }

    /// Holds the list where it is, after the file being read now: the pane is out of sight.
    func pause() {
        queue.state.withLock { $0.paused = true }
    }

    /// Goes on with the list where it was held.
    func resume() {
        queue.state.withLock { $0.paused = false }
        start()
    }

    func stop() {
        tasks = [:]
        queue.state.withLock { state in
            state.generation += 1
            state.list = Queue.Lane()
            state.first = Queue.Lane()
            state.latest = [:]
            state.taken = []
            state.toLookUp = []
            state.lookingUp = false
            state.busy = [:]
            state.read = []
        }
    }

    /// Reads, a batch a hop off the main thread, until the list is read, replaced, paused or stopped: the list looked
    /// up on disk first, then by two readers, and another for each file that holds the readers past `stuckAfter`.
    private func start() {
        guard queue.hasMore(queue.generation) else { return }
        addReaders()
        if !watching { watchForStuckReads() }
    }

    /// As many readers as the files left want (`Queue.readersWanted`): one may have stopped when there was nothing it
    /// could read.
    private func addReaders() {
        let generation = queue.generation
        while tasks.count < queue.readersWanted(generation, readers: readersAtOnce) { addReader() }
    }

    /// Whether the watch for stuck reads goes on: one at a time.
    private var watching = false

    private func addReader() {
        let queue = self.queue
        let generation = queue.generation
        let read = self.read
        let disk = self.disk
        let number = nextReader
        nextReader += 1
        tasks[number] = Task { [weak self] in
            while true {
                // What is to be looked up on disk first: the list, or files added to it since (`add(lookingUp:)`).
                if let disk, let list = queue.takeLookUp(generation) {
                    self?.stage = "looking up on disk"
                    let found = await BlockingWork.run(qos: .userInitiated) {
                        Self.lookUp(list, in: disk, queue: queue, generation: generation)
                    }
                    queue.lookedUp(generation)
                    guard let self else { return }
                    // A list replaced: the new list's readers start.
                    guard queue.generation == generation else { return self.start() }
                    self.keep(found, record: false)
                    // The readers the files left want, now that they may be read.
                    self.addReaders()
                    guard queue.hasWork(generation) else {
                        self.tasks[number] = nil
                        return
                    }
                }
                self?.stage = "waiting for a batch"
                // The files in view at the pictures' priority, as their rows wait for them: a disk read at a lower one
                // waits behind the pictures'. The rest of the folder at a low one.
                await BlockingWork.run(qos: queue.firstWait() ? .userInitiated : .utility) {
                    Self.readBatch(
                        queue: queue, generation: generation, reader: number, checksLinks: disk != nil, read: read)
                }
                guard let self else { return }
                guard queue.generation == generation else { return self.start() }
                self.stage = "keeping a batch"
                self.batchesTold += 1
                self.keep(queue.takeRead(), record: true)
                // Nothing left for it to read now: it stops, and the other reads on.
                guard queue.hasWork(generation) else {
                    self.tasks[number] = nil
                    return
                }
            }
        }
    }

    /// While it reads, or files wait, looks every tenth of a second whether one file holds every reader: then another
    /// goes on. The files left get the readers they want, one having stopped with nothing it could read.
    private func watchForStuckReads() {
        watching = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                let generation = self.queue.generation
                guard !self.tasks.isEmpty || self.queue.hasMore(generation) else {
                    self.watching = false
                    return
                }
                if !self.tasks.isEmpty, self.queue.allStuck(longerThan: self.stuckAfter, readers: self.tasks.count) {
                    // What the stuck readers read before the file that holds them is told now, not after it.
                    self.keep(self.queue.takeRead(), record: true)
                    if self.tasks.count < Self.mostReaders, self.queue.hasMore(generation) { self.addReader() }
                }
                self.addReaders()
                self.watchForStuckReads()
            }
        }
    }

    /// The files of `list` whose facts were kept on disk for the version the folder read gives, marked read.
    private nonisolated static func lookUp(
        _ list: [Wanted], in disk: PreviewFactsDiskStore, queue: Queue, generation: Int
    ) -> [(Wanted, PreviewFacts.Found)] {
        // By folder, told apart byte by byte as the facts on disk are.
        var byFolder: [DiskPath: [Wanted]] = [:]
        // A link's facts aren't looked up: kept by an earlier version, they may be of a file on an encrypted disk.
        for wanted in list where !wanted.isLink {
            byFolder[DiskPath(NodePath.dirname(wanted.path)), default: []].append(wanted)
        }
        var found: [(Wanted, PreviewFacts.Found)] = []
        for (folder, files) in byFolder {
            guard queue.generation == generation else { return [] }
            let kept = disk.load(folder: folder.string)
            guard !kept.isEmpty else { continue }
            for wanted in files {
                guard let entry = kept[DiskPath(NodePath.basename(wanted.path))],
                    entry.stamp == PreviewFactsDiskStore.Stamp(wanted.stamp)
                else { continue }
                found.append((wanted, entry.found))
            }
        }
        queue.markTaken(found.map(\.0.version), generation)
        return found
    }

    /// Reads files of the list until a tenth of a second has gone, the files to read first are read, or there are no
    /// more: on a thread of its own, which a disk that stops answering holds alone.
    /// `checksLinks`: each file and its sidecars are looked at as they are read, for a link the folder's listing
    /// didn't show (a file replaced by one since), whose facts aren't kept on disk.
    private nonisolated static func readBatch(
        queue: Queue, generation: Int, reader: Int, checksLinks: Bool, read: ReadFacts
    ) {
        let began = ContinuousClock.now
        // When the first file to read first was taken.
        var firstSince: ContinuousClock.Instant?
        while let next = queue.take(generation) {
            if next.first, firstSince == nil { firstSince = .now }
            queue.setBusy(reader, (.now, next.wanted.key))
            var wanted = next.wanted
            let found = read(wanted.path, wanted.sidecars) { queue.generation != generation }
            // Looked at for a link only where what was found may be kept on disk, and still wanted.
            if checksLinks, !wanted.isLink, found.mayBeKept, queue.generation == generation,
                ([wanted.path] + wanted.sidecars).contains(where: isLink)
            {
                wanted.isLink = true
            }
            queue.setBusy(reader, nil)
            queue.found(wanted, found, generation)
            // The files in view are told of at once, or a frame's worth at a time while they are many.
            if let firstSince, queue.firstAreTaken() || ContinuousClock.now - firstSince > firstBatchTime { break }
            if ContinuousClock.now - began > batchTime { break }
        }
    }

    /// Whether the item at `path` itself is a link.
    private nonisolated static func isLink(_ path: String) -> Bool {
        var info = stat()
        return lstat(path, &info) == 0 && info.st_mode & S_IFMT == S_IFLNK
    }

    /// Keeps what was found, in memory and, read from the files (`record`), on disk too, and tells the pane.
    private func keep(_ batch: [(Wanted, PreviewFacts.Found)], record: Bool) {
        guard !batch.isEmpty else { return }
        for (item, found) in batch {
            cache.keep(found, of: item.key, stamp: item.stamp)
            // A file with no time and no size (one the search's walk couldn't read) would match its record whatever
            // became of it: it isn't kept on disk, nor put in the place of its folder's record.
            // Nor a link's: what it leads to may be on an encrypted disk (`Wanted.isLink`).
            if record, let disk, !item.isLink, item.stamp.modifiedMs != nil || item.stamp.sizeBytes != nil {
                disk.record(
                    folder: NodePath.dirname(item.path), name: NodePath.basename(item.path),
                    .init(stamp: PreviewFactsDiskStore.Stamp(item.stamp), found: found))
            }
        }
        onRead(batch.map { Read(key: $0.0.key, stamp: $0.0.stamp, found: $0.1) })
    }

    isolated deinit {
        queue.state.withLock { $0.generation += 1 }
    }
}

extension PreviewFactsDiskStore.Stamp {
    /// A file's stamp as the facts in memory have it.
    init(_ stamp: PreviewFactsCache.Stamp) {
        self.init(modifiedMs: stamp.modifiedMs, sizeBytes: stamp.sizeBytes, sidecars: stamp.sidecars)
    }
}
