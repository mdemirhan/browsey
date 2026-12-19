import Foundation
import os

/// Work that can block for long, run off the caller: reading a file on a disk that stopped answering (a network share,
/// a USB drive), or the system's clipboard while the app that copied makes what it promised. It runs on a global
/// dispatch queue, which starts more threads while some are blocked, rather than in Swift's shared pool, whose few
/// threads every task waits on: a blocked one stays blocked until the disk gives up, even once its result is no longer
/// wanted.
///
/// The queues' threads are many but not endless: macOS gives an app some 64 to 80 of them, shared by every priority
/// and by everything else the app puts on a dispatch queue, an eject and the file operations among them. So only so
/// many pieces of work run at once here (`limit`), the rest waiting their turn without a thread: a disk that never
/// answers keeps at most that many threads, and what waits behind it is more of the same, not the rest of the app.
/// What may wait behind the rest (`.utility`: the details and tags of the rows on screen) has a smaller share of its
/// own, so that a folder of thousands on such a disk can't keep a listing or a clipboard read from starting. The work
/// is handed over once, whole, so a long walk pays one hop.
///
/// Work whose answer is wanted only while its task is (a preview of a row that may be scrolled past) goes through
/// `runUnlessCancelled`: cancelled while it waits its turn, it is never begun, the caller has its nil at once, and its
/// place in line goes to the next.
public enum BlockingWork {
    /// `qos` is the priority the work runs at: `.utility` for what may wait behind the rest.
    public static func run<T: Sendable, Failure: Error>(
        qos: DispatchQoS.QoSClass = .userInitiated, _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T {
        try await run(in: lane(for: qos), qos: qos, work)
    }

    /// `run` in `lane`: the app's, or a test's own.
    static func run<T: Sendable, Failure: Error>(
        in lane: Lane, qos: DispatchQoS.QoSClass, _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T {
        let result: Result<T, Failure> = await withCheckedContinuation { continuation in
            lane.run(qos: qos) {
                continuation.resume(returning: Result { () throws(Failure) -> T in try work() })
            }
        }
        return try result.get()
    }

    /// `run`, unless the task is cancelled before the work begins: then the work is never begun and the answer is nil,
    /// given at once, while the work waits its turn or before it asks. Work begun runs to its end, cancelled or not, and
    /// gives its answer.
    public static func runUnlessCancelled<T: Sendable, Failure: Error>(
        qos: DispatchQoS.QoSClass = .userInitiated, _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T? {
        try await runUnlessCancelled(in: lane(for: qos), qos: qos, work)
    }

    /// `run` for the folder watches: starting one, and reading a watched folder's time. They have a lane of their own,
    /// so a share that stopped answering while the rows' details and tags were read from it (which fill the lane of
    /// what may wait) can't keep the watch of a folder on another disk from starting, or its time from being compared.
    /// A watched folder on such a share holds its own place here, and at most one time read at once
    /// (`FolderWatches`).
    public static func runForWatches<T: Sendable, Failure: Error>(
        _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T {
        try await run(in: watches, qos: .utility, work)
    }

    public static func runForWatchesUnlessCancelled<T: Sendable, Failure: Error>(
        _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T? {
        try await runUnlessCancelled(in: watches, qos: .utility, work)
    }

    /// `runUnlessCancelled` for the Viewer's reads of the file it shows. They have a lane of their own, a few wide:
    /// stepping through a folder on a share that stopped answering holds a read for each file stepped onto, and in the
    /// lane of what is asked for now they would come to hold every place, and with them the folders' listings, a
    /// rename's look at the names taken and a save. Here they hold at most these few; a read stepped past while it
    /// waits its turn is never begun. `disk`: the disk the work reads when it is one that may stop answering (a
    /// share), as the caller finds it; it holds at most `viewerLimitPerDisk` places, so one that stopped leaves the
    /// rest to the Viewer's reads of other disks. Nil for this Mac's own, which take any place.
    public static func runForViewerUnlessCancelled<T: Sendable, Failure: Error>(
        on disk: DiskPath? = nil, _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T? {
        try await runUnlessCancelled(in: viewer, qos: .userInitiated, key: disk, work)
    }

    /// How many of the Viewer's reads run at once.
    public static var viewerLimit: Int { viewer.limit }
    /// How many of the Viewer's reads of `disk` wait their turn, for a test.
    public static func viewerWaiting(on disk: DiskPath) -> Int { viewer.waiting(on: disk) }
    /// How many of the Viewer's reads of one disk that may stop answering run at once.
    public static var viewerLimitPerDisk: Int { viewer.perKey ?? viewer.limit }

    /// `runUnlessCancelled` in `lane`: the app's, or a test's own. `key`: the place it holds of `lane.perKey`.
    static func runUnlessCancelled<T: Sendable, Failure: Error>(
        in lane: Lane, qos: DispatchQoS.QoSClass, key: DiskPath? = nil,
        _ work: @escaping @Sendable () throws(Failure) -> T
    ) async throws(Failure) -> T? {
        let ticket = Ticket(work)
        let result: Result<T, Failure>? = await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                guard ticket.wait(continuation) else {
                    continuation.resume(returning: nil)
                    return
                }
                lane.run(qos: qos, key: key, skip: { ticket.isCancelled() }) {
                    guard let (waiting, work) = ticket.begin() else { return }
                    waiting.resume(returning: Result { () throws(Failure) -> T in try work() })
                }
            }
        } onCancel: {
            ticket.cancel()?.resume(returning: nil)
        }
        return try result?.get()
    }

    /// A piece of work's place in line: waiting for its turn (holding its caller's continuation and work closure),
    /// begun, or cancelled. Exactly one of beginning and cancelling takes the continuation and work; cancelling
    /// releases the work closure outside the lock so queued lane closures never retain cancelled captures.
    private final class Ticket<T: Sendable, Failure: Error>: Sendable {
        typealias Answer = Result<T, Failure>?
        typealias Work = @Sendable () throws(Failure) -> T

        private enum State {
            case waiting(CheckedContinuation<Answer, Never>?, Work?)
            case begun
            case cancelled
        }
        private let state: OSAllocatedUnfairLock<State>

        init(_ work: @escaping Work) {
            state = OSAllocatedUnfairLock(uncheckedState: .waiting(nil, work))
        }

        /// Holds the caller's continuation until the work begins; false when it was cancelled already.
        func wait(_ continuation: CheckedContinuation<Answer, Never>) -> Bool {
            state.withLock { state in
                guard case .waiting(_, let work) = state else { return false }
                state = .waiting(continuation, work)
                return true
            }
        }

        /// The work's turn came: the caller's continuation and work, unless it was cancelled first.
        func begin() -> (CheckedContinuation<Answer, Never>, Work)? {
            state.withLock { state in
                guard case .waiting(let continuation?, let work?) = state else { return nil }
                state = .begun
                return (continuation, work)
            }
        }

        /// Cancelled: the caller's continuation, when the work hasn't begun and the caller waits.
        func cancel() -> CheckedContinuation<Answer, Never>? {
            let (continuation, droppedWork): (CheckedContinuation<Answer, Never>?, Work?) = state.withLock { state in
                guard case .waiting(let continuation, let work) = state else { return (nil, nil) }
                state = .cancelled
                return (continuation, work)
            }
            _ = droppedWork
            return continuation
        }

        /// Whether it was cancelled before it began: the lane passes it over without a thread.
        func isCancelled() -> Bool {
            state.withLock { state in
                if case .cancelled = state { return true }
                return false
            }
        }
    }

    /// Runs `body` on up to `width` threads at once, for work already running here (inside `run`) that would go faster
    /// spread out, such as reading many small files' headers: the thread it is called on, and as many more as the
    /// priority's lane has free places now, each counted as a piece of work of its own until `body` ends everywhere. A
    /// full lane, or one with work waiting, lends none, and `body` runs on the calling thread alone. `body` is called
    /// once for each thread with its number and how many there are.
    public static func widened(
        to width: Int, qos: DispatchQoS.QoSClass = .userInitiated,
        _ body: @Sendable (_ worker: Int, _ workers: Int) -> Void
    ) {
        widened(in: lane(for: qos), to: width, body)
    }

    /// `widened` in `lane`: the app's, or a test's own.
    static func widened(in lane: Lane, to width: Int, _ body: @Sendable (_ worker: Int, _ workers: Int) -> Void) {
        let lent = lane.lend(upTo: width - 1)
        defer { lane.takeBack(lent) }
        let workers = 1 + lent
        if workers == 1 {
            body(0, 1)
        } else {
            DispatchQueue.concurrentPerform(iterations: workers) { body($0, workers) }
        }
    }

    /// How many pieces of work of the priority run at once.
    public static func limit(for qos: DispatchQoS.QoSClass) -> Int { lane(for: qos).limit }

    /// How many run and how many wait in each lane now: for a test that waited too long to say where its work was.
    public static var counts: String {
        let (nowRunning, nowWaiting) = now.counts
        let (laterRunning, laterWaiting) = later.counts
        let (watchesRunning, watchesWaiting) = watches.counts
        let (viewerRunning, viewerWaiting) = viewer.counts
        return "now \(nowRunning) running, \(nowWaiting) waiting; "
            + "later \(laterRunning) running, \(laterWaiting) waiting; "
            + "watches \(watchesRunning) running, \(watchesWaiting) waiting; "
            + "viewer \(viewerRunning) running, \(viewerWaiting) waiting"
    }

    /// Those asked for now run at once up to the cores and a few more, or 32; those that may wait, 16.
    private static let now = Lane(limit: max(32, ProcessInfo.processInfo.activeProcessorCount + 8))
    private static let later = Lane(limit: 16)
    /// Starting the folder watches and reading their folders' times: a watch is one per pane on screen, so a few.
    private static let watches = Lane(limit: 8)
    /// The Viewer's reads: one at a time for each Viewer on screen, as a file stepped past is no longer read; two of
    /// them at most for one share.
    private static let viewer = Lane(limit: 6, perKey: 2)

    private static func lane(for qos: DispatchQoS.QoSClass) -> Lane {
        switch qos {
        case .userInteractive, .userInitiated: now
        default: later
        }
    }

    /// Runs up to `limit` pieces of work at once, each on a thread of a global queue, and up to `perKey` of those
    /// given one key (a disk); the others wait in the order they came, holding no thread. One whose key holds all its
    /// places is passed over for the next, keeping its own place in line.
    final class Lane: Sendable {
        let limit: Int
        let perKey: Int?
        private struct Waiting {
            let qos: DispatchQoS.QoSClass
            let key: DiskPath?
            /// Whether the work is no longer wanted, so its turn goes to the next without a thread.
            let skip: (@Sendable () -> Bool)?
            let work: @Sendable () -> Void
        }
        private struct State {
            var running = 0
            var runningByKey: [DiskPath: Int] = [:]
            var waiting: [Waiting] = []
            var next = 0
        }
        private let state = OSAllocatedUnfairLock(initialState: State())

        init(limit: Int, perKey: Int? = nil) {
            self.limit = limit
            self.perKey = perKey
        }

        var counts: (running: Int, waiting: Int) {
            state.withLock { ($0.running, $0.waiting.count - $0.next) }
        }

        /// How many given `key` wait their turn, for a test.
        func waiting(on key: DiskPath) -> Int {
            state.withLock { state in state.waiting[state.next...].count { $0.key == key } }
        }

        /// Whether work given `key` may start now, as far as its key goes.
        private func hasRoom(for key: DiskPath?, in state: State) -> Bool {
            guard let key, let perKey else { return true }
            return state.runningByKey[key, default: 0] < perKey
        }

        func run(
            qos: DispatchQoS.QoSClass, key: DiskPath? = nil, skip: (@Sendable () -> Bool)? = nil,
            _ work: @escaping @Sendable () -> Void
        ) {
            let starts = state.withLock { state -> Bool in
                if state.running < limit, hasRoom(for: key, in: state) {
                    state.running += 1
                    if let key { state.runningByKey[key, default: 0] += 1 }
                    return true
                }
                state.waiting.append(Waiting(qos: qos, key: key, skip: skip, work: work))
                return false
            }
            if starts { start(qos: qos, key: key, work) }
        }

        /// The place is given back by the key it was taken with, whatever the caller would find now.
        private func start(qos: DispatchQoS.QoSClass, key: DiskPath?, _ work: @escaping @Sendable () -> Void) {
            DispatchQueue.global(qos: qos).async {
                work()
                self.finished(key)
            }
        }

        /// Takes up to `count` free places for work already running, without waiting: none while work waits its turn.
        func lend(upTo count: Int) -> Int {
            guard count > 0 else { return 0 }
            return state.withLock { state in
                guard state.next >= state.waiting.count else { return 0 }
                let lent = min(count, max(0, limit - state.running))
                state.running += lent
                return lent
            }
        }

        /// Gives back places `lend` took: each goes to the next waiting, as when a piece of work ends.
        func takeBack(_ count: Int) {
            for _ in 0..<count { finished(nil) }
        }

        /// One given `key` ended: the first of those waiting still wanted, whose key has room, takes its place; those
        /// no longer wanted are let go of as they are passed, and those whose key is full wait until it has room.
        private func finished(_ key: DiskPath?) {
            let next = state.withLock { state -> Waiting? in
                if let key {
                    let left = state.runningByKey[key, default: 1] - 1
                    state.runningByKey[key] = left > 0 ? left : nil
                }
                var index = state.next
                while index < state.waiting.count {
                    let waiting = state.waiting[index]
                    if waiting.skip?() == true {
                        // Behind one whose key is full, it would be passed again at each end of a piece of work.
                        if index == state.next {
                            state.next += 1
                            index += 1
                        } else {
                            state.waiting.remove(at: index)
                        }
                        continue
                    }
                    if hasRoom(for: waiting.key, in: state) { break }
                    index += 1
                }
                guard index < state.waiting.count else {
                    state.running -= 1
                    state.waiting.removeFirst(state.next)
                    state.next = 0
                    return nil
                }
                let next = state.waiting[index]
                if index == state.next {
                    state.next += 1
                } else {
                    state.waiting.remove(at: index)
                }
                if let key = next.key { state.runningByKey[key, default: 0] += 1 }
                // The ones that left are let go of once they are half of what is kept.
                if state.next > 64, state.next * 2 > state.waiting.count {
                    state.waiting.removeFirst(state.next)
                    state.next = 0
                }
                return next
            }
            if let next { start(qos: next.qos, key: next.key, next.work) }
        }
    }
}
