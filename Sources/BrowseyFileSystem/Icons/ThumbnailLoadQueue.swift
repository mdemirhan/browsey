import BrowseyFoundation
import Foundation

/// Previews wanted at once are loaded a few at a time, so one scrolled past before its turn can still be
/// dropped from the queue. Those asked for ahead of need (the next page of the Previews view) wait behind every
/// one wanted now, and move up among them once one is wanted after all. One scrolled past once it started is told to
/// stop (its task is cancelled), and its place goes to the next once it has; one that hasn't a while later is on a disk
/// that stopped answering, and its place goes to the next all the same.
@MainActor
public final class ThumbnailLoadQueue {
    public nonisolated static let maxConcurrentLoads = 4
    /// The Icons view's previews are small (64 to 256 pixels) and a screen at its smallest size shows hundreds: this
    /// many are asked at once, so a folder's previews arrive sooner when Quick Look makes them anew. Quick Look
    /// limits its own work to a few cores however many are asked, so more costs no more CPU; past 16 the gain is
    /// within the runs' spread. The Previews view's large pictures keep `maxConcurrentLoads`. Measurements:
    /// docs/records/preview-loads-and-cache/README.md.
    public nonisolated static let iconLoads = 16

    private final class Node {
        let id: Int
        var isAhead: Bool
        let work: @MainActor () async -> Void
        var prev: Node?
        var next: Node?

        init(id: Int, isAhead: Bool, work: @escaping @MainActor () async -> Void) {
            self.id = id
            self.isAhead = isAhead
            self.work = work
        }
    }

    private struct NodeList {
        var head: Node?
        var tail: Node?
        var count = 0

        mutating func append(_ node: Node) {
            node.prev = tail
            node.next = nil
            if let tail {
                tail.next = node
            } else {
                head = node
            }
            tail = node
            count += 1
        }

        mutating func popFirst() -> Node? {
            guard let first = head else { return nil }
            remove(first)
            return first
        }

        mutating func remove(_ node: Node) {
            if let prev = node.prev {
                prev.next = node.next
            } else {
                head = node.next
            }
            if let next = node.next {
                next.prev = node.prev
            } else {
                tail = node.prev
            }
            node.prev = nil
            node.next = nil
            count -= 1
        }

        mutating func removeAll() {
            var current = head
            while let node = current {
                current = node.next
                node.prev = nil
                node.next = nil
            }
            head = nil
            tail = nil
            count = 0
        }
    }

    private let maxConcurrent: Int
    /// O(1) FIFO queues for immediate and ahead-of-need jobs, indexed by job id for O(1) cancellation and promotion.
    private var nowQueue = NodeList()
    private var aheadQueue = NodeList()
    private var nodesByID: [Int: Node] = [:]
    private var active = 0
    private var nextID = 0
    /// The jobs started, by their numbers.
    private var running: [Int: Task<Void, Never>] = [:]
    /// Cancelled in-flight jobs awaiting return before their abandonment deadline, serviced by one coalesced sweep timer.
    private var stoppingDeadlines: [Int: ContinuousClock.Instant] = [:]
    private var abandonSweep: DispatchWorkItem?
    private var abandonSweepDeadline: ContinuousClock.Instant?

    public init(maxConcurrent: Int = ThumbnailLoadQueue.maxConcurrentLoads) {
        self.maxConcurrent = maxConcurrent
    }

    isolated deinit {
        abandonSweep?.cancel()
        nowQueue.removeAll()
        aheadQueue.removeAll()
        nodesByID.removeAll()
    }

    public var activeCount: Int { active }
    public var queuedCount: Int { nowQueue.count + aheadQueue.count }
    /// How many of those queued were asked for ahead of need.
    public var queuedAheadCount: Int { aheadQueue.count }

    /// Queues `work`; the handle takes it out of the queue again if it has not started yet, and tells it to stop if it
    /// has.
    @discardableResult
    public func enqueue(_ work: @escaping @MainActor () async -> Void) -> LoadHandle {
        let id = add(ahead: false, work)
        return LoadHandle { [weak self] in
            guard let self, !self.remove(id) else { return }
            self.stop(id)
        }
    }

    /// Queues `work`, after every job wanted now when `ahead` (it is asked for ahead of need), and gives the job's
    /// number for `remove` and `wantNow`.
    func add(ahead: Bool, _ work: @escaping @MainActor () async -> Void) -> Int {
        nextID += 1
        let node = Node(id: nextID, isAhead: ahead, work: work)
        nodesByID[node.id] = node
        if ahead {
            aheadQueue.append(node)
        } else {
            nowQueue.append(node)
        }
        startQueued()
        return node.id
    }

    /// Takes the job out of the queue if it has not started yet, and says whether it had not.
    @discardableResult
    func remove(_ id: Int) -> Bool {
        guard let node = nodesByID.removeValue(forKey: id) else { return false }
        if node.isAhead {
            aheadQueue.remove(node)
        } else {
            nowQueue.remove(node)
        }
        return true
    }

    /// Tells the job to stop if it started: its task is cancelled, and its place goes to the next once its work returns.
    /// Work that hasn't returned `abandonAfter` later is reading a file on a disk that stopped answering, which no
    /// cancelling ends: its place is given up then, so that a few such files don't keep every preview of every folder
    /// waiting until the disk gives up. No more than `maxAbandoned` are let go of this way, each still holding a
    /// thread.
    func stop(_ id: Int) {
        guard let task = running[id] else { return }
        task.cancel()
        guard !abandoned.contains(id), stoppingDeadlines[id] == nil else { return }
        let deadline = ContinuousClock.now + .nanoseconds(Int64(max(0, abandonAfter) * 1_000_000_000))
        stoppingDeadlines[id] = deadline
        scheduleAbandonSweep()
    }

    private func scheduleAbandonSweep() {
        guard let earliest = stoppingDeadlines.values.min() else {
            abandonSweep?.cancel()
            abandonSweep = nil
            abandonSweepDeadline = nil
            return
        }
        if let scheduled = abandonSweepDeadline, scheduled <= earliest { return }
        abandonSweep?.cancel()
        abandonSweepDeadline = earliest
        let remaining = earliest - ContinuousClock.now
        let delaySeconds = max(
            0, Double(remaining.components.seconds) + Double(remaining.components.attoseconds) / 1e18)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.sweepAbandoned() }
        }
        abandonSweep = work
        DispatchQueue.main.asyncAfter(deadline: .now() + delaySeconds, execute: work)
    }

    private func sweepAbandoned() {
        abandonSweep = nil
        abandonSweepDeadline = nil
        let now = ContinuousClock.now
        var freed = false
        for (id, deadline) in stoppingDeadlines where deadline <= now {
            stoppingDeadlines.removeValue(forKey: id)
            guard running[id] != nil, !abandoned.contains(id), abandoned.count < Self.maxAbandoned else { continue }
            abandoned.insert(id)
            active -= 1
            freed = true
        }
        if freed { startQueued() }
        scheduleAbandonSweep()
    }

    /// How long a job told to stop has to return before its place is given up.
    var abandonAfter: TimeInterval = 2
    static let maxAbandoned = 16
    /// The jobs told to stop whose place was given up before their work returned.
    private var abandoned: Set<Int> = []
    /// How many of those there are, for a test.
    var abandonedCount: Int { abandoned.count }

    /// A job asked for ahead of need is wanted now: it goes after those wanted now, before the other ones ahead.
    func wantNow(_ id: Int) {
        guard let node = nodesByID[id], node.isAhead else { return }
        aheadQueue.remove(node)
        node.isAhead = false
        nowQueue.append(node)
        startQueued()
    }

    /// A job wanted now is wanted only ahead of need (its item went off screen, still made): if it has not started, it
    /// goes behind every job wanted now, after the others ahead. One started goes on.
    func wantLater(_ id: Int) {
        guard let node = nodesByID[id], !node.isAhead else { return }
        nowQueue.remove(node)
        node.isAhead = true
        aheadQueue.append(node)
    }

    public func removeAll() {
        nowQueue.removeAll()
        aheadQueue.removeAll()
        nodesByID.removeAll()
    }

    /// Those asked for ahead of need leave one load free for a preview wanted now, which then starts at once.
    private func startQueued() {
        while active < maxConcurrent {
            let next: Node
            if let immediate = nowQueue.popFirst() {
                next = immediate
            } else if active < max(1, maxConcurrent - 1), let ahead = aheadQueue.popFirst() {
                next = ahead
            } else {
                break
            }
            nodesByID.removeValue(forKey: next.id)
            active += 1
            let jobID = next.id
            let work = next.work
            running[jobID] = Task { [weak self] in
                await work()
                guard let self else { return }
                self.running[jobID] = nil
                if self.stoppingDeadlines.removeValue(forKey: jobID) != nil, self.stoppingDeadlines.isEmpty {
                    self.abandonSweep?.cancel()
                    self.abandonSweep = nil
                    self.abandonSweepDeadline = nil
                }
                // Its place was given up already when it was let go of.
                if self.abandoned.remove(jobID) == nil { self.active -= 1 }
                self.startQueued()
                if self.active == 0, self.queuedCount == 0 { StallLog.mark("previews", ["queue": self.maxConcurrent]) }
            }
        }
    }
}
