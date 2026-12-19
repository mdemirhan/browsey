import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

/// A clock and timers the test moves by hand.
@MainActor
final class ManualScheduler: FolderWatchScheduler {
    private struct Timer {
        let id: Int
        let due: Double
        let work: @MainActor () -> Void
    }

    private(set) var time = 0.0
    private var timers: [Timer] = []
    private var nextID = 0
    /// How many timers were set.
    private(set) var scheduled = 0

    func now() -> Double { time }

    func schedule(afterMilliseconds milliseconds: Double, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        scheduled += 1
        nextID += 1
        let id = nextID
        timers.append(Timer(id: id, due: time + milliseconds, work: work))
        return { [weak self] in
            MainActor.assumeIsolated { self?.timers.removeAll { $0.id == id } }
        }
    }

    /// Runs the timers due within `milliseconds`, in order, each at its time.
    func advance(by milliseconds: Double) {
        let target = time + milliseconds
        while let next = timers.filter({ $0.due <= target }).min(by: { ($0.due, $0.id) < ($1.due, $1.id) }) {
            timers.removeAll { $0.id == next.id }
            time = max(time, next.due)
            next.work()
        }
        time = target
    }

    var pending: Int { timers.count }
}

/// Lets the tasks the watches start run (their reads of the modification time).
@MainActor
func drain() async {
    for _ in 0..<50 { await Task.yield() }
}

@MainActor
private final class Harness {
    let scheduler = ManualScheduler()
    var listeners: [String: @MainActor (String?) -> Void] = [:]
    var failures: [String: @MainActor () -> Void] = [:]
    var stopped: [String] = []
    // Folders a watch can't be started on.
    var unwatchable: Set<String> = []
    var started = 0
    // With this set, a watch runs only once the test says so (`run`), as a stream started off the main actor does.
    var holdsStarts = false
    var starts: [String: @MainActor () -> Void] = [:]
    var modifiedTimes: [String: Double] = [:]
    // Reads of the modification time held back until the test lets them go.
    var heldReads: [CheckedContinuation<Void, Never>]?
    // Reads of the modification time held back until the test answers each, in the order it likes (`answerRead`).
    var unansweredReads: [CheckedContinuation<Double?, Never>]?
    var changes: [(windowID: Int, change: FolderChange)] = []
    var forgotten: [(path: DiskPath, changed: [DiskPath]?)] = []
    var watches: FolderWatches!

    init() {
        watches = FolderWatches(
            FolderWatches.Dependencies(
                watchFolder: { [self] path, onChange, onFail, onStart in
                    if unwatchable.contains(path.string) { return nil }
                    started += 1
                    listeners[path.string] = onChange
                    failures[path.string] = onFail
                    if holdsStarts { starts[path.string] = onStart } else { onStart() }
                    return { [self] in
                        MainActor.assumeIsolated {
                            listeners[path.string] = nil
                            stopped.append(path.string)
                        }
                    }
                },
                readModifiedTime: { [self] path in await read(path.string) },
                onFolderChanged: { [self] windowID, change in changes.append((windowID, change)) },
                forgetCachedListings: { [self] path, changed in forgotten.append((path, changed)) },
                scheduler: scheduler))
    }

    private func read(_ path: String) async -> Double? {
        if unansweredReads != nil {
            return await withCheckedContinuation { unansweredReads?.append($0) }
        }
        if heldReads != nil {
            await withCheckedContinuation { heldReads?.append($0) }
        }
        return modifiedTimes[path]
    }

    var watched: [String] { listeners.keys.sorted() }

    /// The watch of `path`, held back, now runs.
    func run(_ path: String) { starts.removeValue(forKey: path)?() }

    func change(_ path: String, _ name: String?) { listeners[path]?(name) }

    /// The watch stops by itself on its first error.
    func fail(_ path: String) {
        listeners[path] = nil
        failures[path]?()
    }

    func holdReads() { heldReads = [] }

    /// The reads begun from now on wait for `answerRead`.
    func holdReadsForAnswers() { unansweredReads = [] }

    /// The read begun `index`-th among those waiting (from 0) ends, giving `time`.
    func answerRead(_ index: Int, with time: Double?) {
        unansweredReads?[index].resume(returning: time)
    }

    func releaseReads() {
        let held = heldReads ?? []
        heldReads = nil
        for continuation in held { continuation.resume() }
    }
}

@MainActor
struct FolderWatchesTests {
    @Test func followsEachWindowFromFolderToFolderAndStopsWhenAsked() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        harness.watches.watch(windowID: 2, path: "/b")
        #expect(harness.watched == ["/a", "/b"])

        // The same folder again keeps the watch it has.
        harness.watches.watch(windowID: 1, path: "/a")
        #expect(harness.stopped.isEmpty)

        harness.watches.watch(windowID: 1, path: "/c")
        #expect(harness.stopped == ["/a"])
        harness.watches.watch(windowID: 2, path: nil)
        #expect(harness.watched == ["/c"])

        harness.watches.stopAll()
        #expect(harness.watched.isEmpty)
    }

    @Test func aDiskComingOrGoingStartsTheWatchesOfTheTrashAgainAndReadsItAgain() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/trash")
        harness.watches.watch(windowID: 2, path: "/other")
        let started = harness.started

        harness.watches.restartWatches(of: "/trash")
        #expect(harness.stopped == ["/trash"])
        #expect(harness.started == started + 1)
        harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
        #expect(harness.changes.map(\.windowID) == [1])
        #expect(harness.changes.first?.change.changedPaths == nil)
        harness.watches.stopAll()
    }

    @Test func tellsOfABurstOfChangesOnceWhenItSettlesNamingWhatChanged() {
        let harness = Harness()
        harness.watches.watch(windowID: 7, path: "/a")
        harness.change("/a", "one.txt")
        harness.scheduler.advance(by: 100)
        harness.change("/a", "two.txt")
        harness.change("/a", "one.txt")
        harness.scheduler.advance(by: 200)
        #expect(harness.changes.isEmpty)

        harness.scheduler.advance(by: 50)
        #expect(harness.forgotten.count == 1)
        #expect(harness.forgotten.first?.path == "/a")
        #expect(harness.forgotten.first?.changed == ["/a/one.txt", "/a/two.txt"])
        #expect(harness.changes.count == 1)
        #expect(harness.changes.first?.windowID == 7)
        #expect(harness.changes.first?.change == FolderChange(path: "/a", changedPaths: ["/a/one.txt", "/a/two.txt"]))
    }

    // A burst of changes sets one timer, not one for each change: a change while it runs moves when the window is told,
    // as the timer is set again for what is left once it fires before the burst has settled.
    @Test func aBurstOfChangesSetsTheTimerOnce() {
        let harness = Harness()
        harness.watches.watch(windowID: 7, path: "/a")
        let before = harness.scheduler.scheduled
        for index in 0..<500 { harness.change("/a", "file-\(index % 50).txt") }
        #expect(harness.scheduler.scheduled == before + 1)
        harness.scheduler.advance(by: 200)
        harness.change("/a", "late.txt")
        // Due 250 ms after the first changes; the late one moves it to 250 ms after itself.
        harness.scheduler.advance(by: 100)
        #expect(harness.changes.isEmpty)
        #expect(harness.scheduler.scheduled == before + 2)
        harness.scheduler.advance(by: 150)
        #expect(harness.changes.count == 1)
        #expect(harness.changes.first?.change.changedPaths?.count == 51)
    }

    @Test func tellsOfAFolderThatKeepsChangingOnceASecond() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        var elapsed = 0.0
        while elapsed < 2_000 {
            harness.change("/a", "download.part")
            harness.scheduler.advance(by: 100)
            elapsed += 100
        }
        #expect(harness.changes.count == 2)
    }

    @Test func saysAnythingMayHaveChangedWhenAChangeHasNoName() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        harness.change("/a", "one.txt")
        harness.change("/a", nil)
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: nil))

        // The next burst names its items again.
        harness.change("/a", "two.txt")
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: ["/a/two.txt"]))
    }

    @Test func saysAnythingMayHaveChangedWhenMoreThanAThousandItemsChanged() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        for index in 0..<1_000 { harness.change("/a", "item \(index)") }
        // A name already noted, at the limit, is still one of the thousand.
        harness.change("/a", "item 0")
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change.changedPaths?.count == 1_000)

        for index in 0...1_000 { harness.change("/a", "item \(index)") }
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: nil))
    }

    @Test func dropsAChangeStillSettlingWhenTheWindowMovesOn() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        harness.change("/a", "one.txt")
        harness.watches.watch(windowID: 1, path: "/b")
        harness.scheduler.advance(by: 1_000)
        #expect(harness.changes.isEmpty)
    }

    @Test func catchesAChangeTheWatchMissedByTheFoldersModificationTime() async {
        let harness = Harness()
        harness.modifiedTimes["/share"] = 100
        harness.watches.watch(windowID: 1, path: "/share")
        await drain()

        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.isEmpty)

        harness.modifiedTimes["/share"] = 200
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.last?.change == FolderChange(path: "/share", changedPaths: nil))

        // Told once: the time it was told at is the one compared to next.
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.count == 1)
    }

    // A listing can be seconds old when it is shown (kept from an earlier read), and the watch tells only of what
    // changes once it runs: the folder's time at the listing's read is compared with its time once the watch runs.
    @Test func aChangeBetweenTheListingsReadAndTheWatchRunningIsTold() async {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        await drain()
        // Something is made in the folder before the watch runs: no event will say so.
        harness.modifiedTimes["/a"] = 200
        harness.run("/a")
        await drain()
        #expect(harness.changes.map(\.windowID) == [1])
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: nil))
        #expect(harness.forgotten.map(\.path) == ["/a"])

        // Told once: the time read after telling is the one compared to when the window comes back.
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.count == 1)
    }

    @Test func aFolderUnchangedSinceItsListingIsNotReadAgain() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        await drain()
        #expect(harness.changes.isEmpty)

        // The same folder asked for again keeps its watch, and compares nothing.
        harness.modifiedTimes["/a"] = 200
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        await drain()
        #expect(harness.changes.isEmpty)

        // A listing with no time (the folder couldn't be read), or a folder whose time can't be read now.
        harness.watches.watch(windowID: 2, path: "/b", listedModifiedTime: nil)
        harness.modifiedTimes["/c"] = nil
        harness.watches.watch(windowID: 3, path: "/c", listedModifiedTime: 100)
        await drain()
        #expect(harness.changes.isEmpty)
    }

    @Test func theFoldersTimeIsReadOnlyOnceTheWatchRuns() async {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        await drain()
        harness.modifiedTimes["/a"] = 200
        // The window comes to the front before the watch runs: nothing is known to compare with yet.
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.isEmpty)
        // Once it runs the time is read, and is another than the listing's: told once.
        harness.run("/a")
        await drain()
        #expect(harness.changes.count == 1)
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.count == 1)
    }

    @Test func aChangeToldByTheWatchMeanwhileIsNotToldTwice() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 200
        harness.holdReads()
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        await drain()
        harness.change("/a", "new.txt")
        harness.releaseReads()
        await drain()
        harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
        await drain()
        #expect(harness.changes.count == 1)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: ["/a/new.txt"]))
    }

    // The window brought to the front again and again while its folder's time is still being read (a share that
    // stopped answering): one read at a time, and one more once it ends, so the folder holds one of the watches' few
    // places, not one for each time.
    @Test func oneComparisonAtATimeAndOneMoreOnceItEnds() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()
        harness.holdReadsForAnswers()
        for _ in 0..<5 {
            harness.watches.checkForMissedChanges(windowID: 1)
            await drain()
        }
        #expect(harness.unansweredReads?.count == 1)
        // It ends unchanged: the one asked for meanwhile reads the folder as it is then.
        harness.answerRead(0, with: 100)
        await drain()
        #expect(harness.unansweredReads?.count == 2)
        harness.answerRead(1, with: 100)
        await drain()
        // None was asked for since: no more.
        #expect(harness.unansweredReads?.count == 2)
        #expect(harness.changes.isEmpty)
        harness.unansweredReads = nil
    }

    // A watch still starting (on a share that stopped answering, its stream not yet running) when its window comes
    // back: its folder's time is read once it runs, not as the window comes back, so it holds no more of the watches'
    // places meanwhile.
    @Test func aWatchStillStartingReadsItsFolderOnceItRunsNotWhenItsWindowComesBack() async {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()
        harness.holdReadsForAnswers()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.unansweredReads?.count == 0)
        harness.run("/a")
        await drain()
        #expect(harness.unansweredReads?.count == 1)
        harness.answerRead(0, with: 100)
        await drain()
        #expect(harness.changes.isEmpty)
        harness.unansweredReads = nil
    }

    // The window brought back while its first comparison waits, with no baseline yet: the first takes the baseline,
    // and the one asked for meanwhile, reading the folder later, tells of the change it finds.
    @Test func theComparisonAskedForMeanwhileReadsTheFolderAsItIsThen() async {
        let harness = Harness()
        // The folder's time can't be read as the watch starts: there is no baseline yet.
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()
        harness.holdReadsForAnswers()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.unansweredReads?.count == 1)
        harness.answerRead(0, with: 100)
        await drain()
        #expect(harness.changes.isEmpty)
        #expect(harness.unansweredReads?.count == 2)
        harness.answerRead(1, with: 200)
        await drain()
        #expect(harness.changes.count == 1)
        harness.unansweredReads = nil
    }

    // A comparison asked for while another finds a change waits for the time read once that change was told of, and
    // compares with it: the change is told once.
    @Test func aComparisonAfterAChangeWasToldDoesNotTellItAgain() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()
        harness.holdReadsForAnswers()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.unansweredReads?.count == 1)
        harness.answerRead(0, with: 200)
        await drain()
        #expect(harness.changes.count == 1)
        // The time read once the change was told of is the baseline; the comparison asked for waits for it.
        #expect(harness.unansweredReads?.count == 2)
        harness.answerRead(1, with: 200)
        await drain()
        #expect(harness.unansweredReads?.count == 3)
        harness.answerRead(2, with: 200)
        await drain()
        #expect(harness.changes.count == 1)
        harness.unansweredReads = nil
        harness.modifiedTimes["/a"] = 200
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.count == 1)
    }

    @Test func aWatchThatCantStartStillComparesTheListingsTime() async {
        let harness = Harness()
        harness.unwatchable = ["/share"]
        harness.modifiedTimes["/share"] = 200
        harness.watches.watch(windowID: 1, path: "/share", listedModifiedTime: 100)
        await drain()
        #expect(harness.changes.last?.change == FolderChange(path: "/share", changedPaths: nil))
    }

    @Test func tellsOfAFolderGoneWhenTheWindowComesBack() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()

        harness.modifiedTimes["/a"] = nil
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: nil))
    }

    @Test func tellsOfAChangeToTheFolderItselfAsAnythingMayHaveChanged() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a/Project")
        // The folder renamed or removed is told of by its own name.
        harness.change("/a/Project", "Project")
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a/Project", changedPaths: nil))
        #expect(harness.forgotten.last?.path == "/a/Project")
        #expect(harness.forgotten.last?.changed == nil)
    }

    @Test func startsAWatchAgainWhenTheWindowAsksForTheFolderAfterItFailed() {
        let harness = Harness()
        harness.watches.watch(windowID: 1, path: "/a")
        harness.fail("/a")
        // The window is told, so it reads the folder again.
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: nil))
        #expect(harness.watched.isEmpty)

        harness.watches.watch(windowID: 1, path: "/a")
        #expect(harness.started == 2)
        #expect(harness.watched == ["/a"])
    }

    @Test func startsAWatchAgainThatCouldNotStartOnceTheFolderCanBeWatched() {
        let harness = Harness()
        harness.unwatchable.insert("/a")
        harness.watches.watch(windowID: 1, path: "/a")
        #expect(harness.watched.isEmpty)

        harness.unwatchable.remove("/a")
        harness.watches.watch(windowID: 1, path: "/a")
        #expect(harness.started == 1)
        #expect(harness.watched == ["/a"])
    }

    @Test func startsAFailedWatchAgainWhenTheWindowComesBackToTheFront() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        harness.fail("/a")
        harness.scheduler.advance(by: 250)
        await drain()
        harness.changes.removeAll()

        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.watched == ["/a"])
        harness.change("/a", "one.txt")
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.last?.change == FolderChange(path: "/a", changedPaths: ["/a/one.txt"]))
    }

    @Test func tellsOfAChangeOnceWhenTheWindowComesToTheFrontWhileItIsStillNoted() async {
        let harness = Harness()
        harness.modifiedTimes["/a"] = 100
        harness.watches.watch(windowID: 1, path: "/a")
        await drain()

        harness.modifiedTimes["/a"] = 200
        harness.holdReads()
        harness.change("/a", "one.txt")
        harness.scheduler.advance(by: 250)
        #expect(harness.changes.count == 1)
        // The folder's new time is still being read when the window comes to the front.
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        harness.releaseReads()
        await drain()
        harness.releaseReads()
        await drain()
        #expect(harness.changes.count == 1)
    }

    /// What a change named: "all" (nil), "none" ([]), or the paths.
    private static func label(_ paths: [DiskPath]?) -> String {
        guard let paths else { return "all" }
        return paths.isEmpty ? "none" : paths.map(\.string).joined(separator: ",")
    }

    @Test func reconcileOnStartWaitsForStreamReadinessAndInvalidatesEvenWithUnchangedModifiedTime() async throws {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 500
        var order: [String] = []
        let watches = FolderWatches(
            FolderWatches.Dependencies(
                watchFolder: { path, onChange, onFail, onStart in
                    harness.started += 1
                    harness.listeners[path.string] = onChange
                    harness.failures[path.string] = onFail
                    harness.starts[path.string] = onStart
                    return {
                        MainActor.assumeIsolated {
                            harness.listeners[path.string] = nil
                            harness.stopped.append(path.string)
                        }
                    }
                },
                readModifiedTime: { path in await MainActor.run { harness.modifiedTimes[path.string] } },
                onFolderChanged: { windowID, change in
                    order.append("notify:\(windowID):\(Self.label(change.changedPaths))")
                    harness.changes.append((windowID, change))
                },
                forgetCachedListings: { path, changed in
                    order.append("forget:\(path):\(Self.label(changed))")
                    harness.forgotten.append((path, changed))
                },
                scheduler: harness.scheduler))

        watches.watch(windowID: 1, path: "/a", listedModifiedTime: 500, reconcileOnStart: true)
        await drain()
        // Nothing notified before the new stream confirms it is live.
        #expect(order.isEmpty)
        #expect(harness.changes.isEmpty)

        // Once the stream starts, the folder's listing is let go of before the window is told, even with identical
        // mtime, and the window is told that nothing in particular changed: it reads the folder and compares.
        harness.run("/a")
        await drain()
        #expect(order == ["forget:/a:none", "notify:1:none"])
        try #require(harness.changes.count == 1)
        #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        watches.stopAll()
    }

    @Test func ignoresStaleCallbacksFromSupersededStreamGeneration() async throws {
        let harness = Harness()
        var starts: [@MainActor () -> Void] = []
        var changes: [@MainActor (String?) -> Void] = []
        var fails: [@MainActor () -> Void] = []
        let watches = FolderWatches(
            FolderWatches.Dependencies(
                watchFolder: { _, onChange, onFail, onStart in
                    starts.append(onStart)
                    changes.append(onChange)
                    fails.append(onFail)
                    return {}
                },
                readModifiedTime: { _ in 100 },
                onFolderChanged: { windowID, change in harness.changes.append((windowID, change)) },
                forgetCachedListings: { path, changed in harness.forgotten.append((path, changed)) },
                scheduler: harness.scheduler))

        watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100, reconcileOnStart: true)
        // Restarting increments the stream generation while reusing the Watch object.
        watches.restartWatches(of: "/a")
        harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
        await drain()
        harness.changes.removeAll()

        // Stale callbacks from generation 1 must be ignored.
        starts[0]()
        changes[0]("stale.txt")
        fails[0]()
        harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
        await drain()
        #expect(harness.changes.isEmpty)

        // Generation 2's onStart still reconciles cleanly.
        starts[1]()
        await drain()
        try #require(harness.changes.count == 1)
        #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        watches.stopAll()
    }

    @Test func failedReconcileOnStartRefreshesNowAndStillReconcilesAfterSuccessfulRetry() async throws {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 100
        harness.unwatchable.insert("/a")

        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100, reconcileOnStart: true)
        await drain()
        // Immediate fallback refresh ran because the stream could not start yet.
        try #require(harness.changes.count == 1)
        #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        harness.changes.removeAll()

        // Once watchable again, retrying starts the stream and still reconciles when `onStart` fires.
        harness.unwatchable.remove("/a")
        harness.watches.checkForMissedChanges(windowID: 1)
        await drain()
        #expect(harness.changes.isEmpty)

        harness.run("/a")
        await drain()
        try #require(harness.changes.count == 1)
        #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        harness.watches.stopAll()
    }

    @Test func onFailBeforeStartPreservesReconcileOnStartAcrossRetry() async throws {
        let harness = Harness()
        harness.holdsStarts = true
        harness.modifiedTimes["/a"] = 100

        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100, reconcileOnStart: true)
        harness.fail("/a")
        harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
        await drain()
        #expect(harness.changes.count == 1)
        harness.changes.removeAll()

        // Retry starts a fresh stream; its `onStart` still reconciles because the previous stream never became live.
        var reconciled: [(Int, DiskPath)] = []
        harness.watches.onStreamReconciled = { reconciled.append(($0, $1)) }
        harness.watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100, reconcileOnStart: false)
        harness.run("/a")
        await drain()
        try #require(harness.changes.count == 1)
        #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        #expect(reconciled.count == 1 && reconciled[0].0 == 1 && reconciled[0].1 == "/a")
        harness.watches.stopAll()
    }

    @Test func failedWatchRetryViaFocusAndWatchReconcilesAfterDelayedStart() async throws {
        // 1. Retry via `checkForMissedChanges` with delayed `onStart` and a change landing during the startup delay.
        do {
            let harness = Harness()
            harness.modifiedTimes["/a"] = 100
            harness.watches.watch(windowID: 1, path: "/a")
            await drain()

            harness.fail("/a")
            harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
            await drain()
            harness.changes.removeAll()
            harness.forgotten.removeAll()

            // Change happens during downtime AND another change happens while the replacement stream is starting.
            harness.holdsStarts = true
            harness.modifiedTimes["/a"] = 200
            harness.watches.checkForMissedChanges(windowID: 1)
            await drain()
            // Does not prematurely compare or notify before the replacement stream is live.
            #expect(harness.changes.isEmpty)

            harness.modifiedTimes["/a"] = 300
            harness.run("/a")
            await drain()
            #expect(harness.watched == ["/a"])
            try #require(harness.changes.count == 1)
            #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
            #expect(harness.forgotten.contains { $0.path == "/a" && $0.changed == [] })

            // Baseline is now 300, so a subsequent focus check sees no duplicate change.
            harness.watches.checkForMissedChanges(windowID: 1)
            await drain()
            #expect(harness.changes.count == 1)
            harness.watches.stopAll()
        }

        // 2. Retry via `watch(windowID:path:)` (e.g. `syncWatches`) with delayed `onStart` and a change during delay.
        do {
            let harness = Harness()
            harness.modifiedTimes["/a"] = 100
            harness.watches.watch(windowID: 1, path: "/a")
            await drain()

            harness.fail("/a")
            harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
            await drain()
            harness.changes.removeAll()
            harness.forgotten.removeAll()

            harness.holdsStarts = true
            harness.modifiedTimes["/a"] = 200
            harness.watches.watch(windowID: 1, path: "/a")
            await drain()
            #expect(harness.changes.isEmpty)

            harness.modifiedTimes["/a"] = 300
            harness.run("/a")
            await drain()
            #expect(harness.watched == ["/a"])
            try #require(harness.changes.count == 1)
            #expect(harness.changes[0].change == FolderChange(path: "/a", changedPaths: []))
            #expect(harness.forgotten.contains { $0.path == "/a" && $0.changed == [] })
            harness.watches.stopAll()
        }

        // 3. When retry still fails (unwatchable share), `checkForMissedChanges` preserves baseline and catches mtime.
        do {
            let harness = Harness()
            harness.modifiedTimes["/share"] = 100
            harness.watches.watch(windowID: 1, path: "/share")
            await drain()

            harness.unwatchable.insert("/share")
            harness.fail("/share")
            harness.scheduler.advance(by: FolderWatches.settleMilliseconds)
            await drain()
            harness.changes.removeAll()

            harness.modifiedTimes["/share"] = 200
            harness.watches.checkForMissedChanges(windowID: 1)
            await drain()
            #expect(harness.watched.isEmpty)
            try #require(harness.changes.count == 1)
            #expect(harness.changes[0].change == FolderChange(path: "/share", changedPaths: nil))
            harness.watches.stopAll()
        }
    }

    @Test func pauseEvictsCachedListingsWhenLastActiveWatchStopsOrChangeWasPending() {
        let scheduler = ManualScheduler()
        var listeners: [Int: @MainActor (String?) -> Void] = [:]
        var nextStreamID = 0
        var forgotten: [(path: DiskPath, changed: [DiskPath]?)] = []
        let watches = FolderWatches(
            FolderWatches.Dependencies(
                watchFolder: { _, onChange, _, onStart in
                    nextStreamID += 1
                    let streamID = nextStreamID
                    listeners[streamID] = onChange
                    onStart()
                    return {
                        MainActor.assumeIsolated { _ = listeners.removeValue(forKey: streamID) }
                    }
                },
                readModifiedTime: { _ in nil },
                onFolderChanged: { _, _ in },
                forgetCachedListings: { path, changed in forgotten.append((path, changed)) },
                scheduler: scheduler))

        watches.watch(windowID: 1, path: "/a")
        watches.watch(windowID: 2, path: "/a")
        forgotten.removeAll()

        // Pausing window 1 while window 2 still actively watches `/a` (and no pending timer) keeps cache warm.
        watches.pause(windowID: 1)
        #expect(watches.watchedPaths == [2: "/a"])
        #expect(forgotten.isEmpty)

        // Pausing the last active watch on `/a` evicts `/a`'s cached listings immediately.
        watches.pause(windowID: 2)
        #expect(watches.watchedPaths.isEmpty)
        #expect(forgotten.count == 1 && forgotten[0].path == "/a" && forgotten[0].changed == nil)

        // Pausing an already-paused window is a no-op and does not evict again.
        forgotten.removeAll()
        watches.pause(windowID: 2)
        #expect(forgotten.isEmpty)

        // When a debounced change was pending at the instant of pause, evict even if another watch still runs.
        watches.watch(windowID: 1, path: "/a")
        let window1StreamID = nextStreamID
        watches.watch(windowID: 2, path: "/a")
        listeners[window1StreamID]?("edited.txt")
        forgotten.removeAll()
        watches.pause(windowID: 1)
        #expect(forgotten.count == 1 && forgotten[0].path == "/a" && forgotten[0].changed == nil)
        watches.stopAll()
    }

    @Test func pauseEvictsCacheAndArmsReconcileWhenPeerWatchIsStillStarting() {
        @MainActor final class State {
            var holdsStarts = false
            var pendingStarts: [Int: @MainActor () -> Void] = [:]
            var nextStreamID = 0
            var changes: [(windowID: Int, change: FolderChange)] = []
            var forgotten: [(path: DiskPath, changed: [DiskPath]?)] = []
        }
        let state = State()
        let scheduler = ManualScheduler()
        let watches = FolderWatches(
            FolderWatches.Dependencies(
                watchFolder: { _, _, _, onStart in
                    state.nextStreamID += 1
                    let streamID = state.nextStreamID
                    if state.holdsStarts {
                        state.pendingStarts[streamID] = onStart
                    } else {
                        onStart()
                    }
                    return {
                        MainActor.assumeIsolated { _ = state.pendingStarts.removeValue(forKey: streamID) }
                    }
                },
                readModifiedTime: { _ in 100 },
                onFolderChanged: { windowID, change in state.changes.append((windowID, change)) },
                forgetCachedListings: { path, changed in state.forgotten.append((path, changed)) },
                scheduler: scheduler))

        // Window 1 is confirmed live; Window 2 starts watching `/a` with delayed `onStart`.
        watches.watch(windowID: 1, path: "/a", listedModifiedTime: 100)
        state.holdsStarts = true
        watches.watch(windowID: 2, path: "/a", listedModifiedTime: 100)
        let window2StreamID = state.nextStreamID
        state.forgotten.removeAll()
        state.changes.removeAll()

        // Pausing Window 1 must NOT treat startup-pending Window 2 as live coverage: evict cache immediately and
        // arm Window 2 for reconciliation once its stream confirms `onStart`.
        watches.pause(windowID: 1)
        #expect(state.forgotten.count == 1 && state.forgotten[0].path == "/a" && state.forgotten[0].changed == nil)
        #expect(state.changes.isEmpty)

        // When Window 2's stream confirms readiness, it reconciles even with unchanged directory mtime (100).
        state.forgotten.removeAll()
        state.pendingStarts[window2StreamID]?()
        #expect(state.changes.count == 1 && state.changes[0].windowID == 2)
        #expect(state.changes[0].change == FolderChange(path: "/a", changedPaths: []))
        #expect(state.forgotten.count == 1 && state.forgotten[0].path == "/a" && state.forgotten[0].changed == [])
        watches.stopAll()
    }
}
