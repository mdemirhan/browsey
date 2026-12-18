import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct AutoFolderSizeControllerTests {
    let jobs = FakeJobs()
    let timers = TestTimers()
    let sizes: WindowFolderSizes
    let auto: AutoFolderSizeController

    init() {
        sizes = WindowFolderSizes(backend: jobs, owner: 1, homePath: "/Users/demo", scheduler: timers) { [timers] in
            timers.time
        }
        auto = AutoFolderSizeController(sizes: sizes, scheduler: timers)
    }

    /// Past the moment a folder has to stay selected.
    private func wait() {
        timers.advance(AutoFolderSize.delayMilliseconds / 1000 + 0.001)
    }

    /// Less than that moment.
    private func aMomentLater() {
        timers.advance(0.005)
    }

    // A folder that stays selected is measured, at low priority and not forced; it is stopped
    // when another is selected.
    @Test func measuresAFolderThatStaysSelectedAndStopsItWhenAnotherIsSelected() {
        auto.setPath("/Users/demo/a")
        wait()
        #expect(jobs.starts.count == 1)
        #expect(jobs.starts.first?.path == "/Users/demo/a")
        #expect(jobs.starts.first?.automatic == true && jobs.starts.first?.recalculate == false)
        auto.setPath("/Users/demo/b")
        #expect(jobs.cancels == ["job-1"])
        #expect(sizes.cachedEntry("/Users/demo/a") == .idle)
    }

    // Folders passed on the way are never measured.
    @Test func foldersPassedOnTheWayAreNotMeasured() {
        auto.setPath("/Users/demo/a")
        aMomentLater()
        auto.setPath("/Users/demo/b")
        aMomentLater()
        auto.setPath(nil)
        wait()
        #expect(jobs.starts.isEmpty)
    }

    // A known size is left alone; another folder being measured is neither waited for nor stopped: the jobs run
    // what was asked for first.
    @Test func knownSizesAreLeftAloneAndOtherCalculationsAreNotStopped() {
        jobs.known = ["/Users/demo/known": 5]
        _ = sizes.entry("/Users/demo/known")
        sizes.flushProbes()
        auto.setPath("/Users/demo/known")
        wait()
        #expect(jobs.starts.isEmpty)
        jobs.nextStart = FolderSizeStartResponse(jobId: "other", status: .running)
        sizes.calculate("/Users/demo/other")
        jobs.nextStart = FolderSizeStartResponse(jobId: "auto", status: .queued)
        auto.setPath("/Users/demo/fresh")
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/other", "/Users/demo/fresh"])
        #expect(jobs.starts.last?.automatic == true)
        #expect(jobs.cancels.isEmpty)
        // Left while it waits, it is taken back.
        auto.setPath(nil)
        #expect(jobs.cancels == ["auto"])
    }

    // A failed measurement is not run again by itself.
    @Test func aFailedFolderIsLeftAlone() {
        jobs.statuses["job-1"] = FolderSizeJob(jobId: "job-1", path: "/Users/demo/a", status: .error, error: "No")
        sizes.calculate("/Users/demo/a")
        timers.advance(WindowFolderSizes.pollInterval)
        auto.setPath("/Users/demo/a")
        wait()
        #expect(jobs.starts.count == 1)
    }

    // A calculation Calculate Size started is not stopped when the selection moves on.
    @Test func aCalculationStartedByCalculateSizeIsNotStopped() {
        sizes.calculate("/Users/demo/a")
        auto.setPath("/Users/demo/a")
        wait()
        #expect(jobs.starts.count == 1)
        auto.setPath(nil)
        #expect(jobs.cancels.isEmpty)
    }

    // Calculate Size on the folder being measured by itself joins that measurement, under the same job: asked for
    // now, it is not stopped when the selection moves on, nor when it is measured by itself again and left again.
    @Test func itsOwnCalculationAskedForSinceIsNotStopped() {
        auto.setPath("/Users/demo/a")
        wait()
        #expect(jobs.starts.map(\.automatic) == [true])
        sizes.calculate("/Users/demo/a")
        #expect(jobs.starts.map(\.automatic) == [true, false])
        #expect(sizes.isAskedFor("/Users/demo/a"))
        auto.setPath(nil)
        #expect(jobs.cancels.isEmpty)
        #expect(sizes.cachedEntry("/Users/demo/a") == .calculating(jobID: "job-1"))
        // Once it has ended, the next one the app starts is its own again.
        jobs.finish("job-1", "/Users/demo/a", size: 5)
        sizes.settled(jobId: "job-1")
        #expect(!sizes.isAskedFor("/Users/demo/a"))
    }

    // Nor is one Calculate Size started over the controller's own: only its own job is stopped.
    @Test func aCalculationStartedOverItsOwnIsNotStopped() {
        auto.setPath("/Users/demo/a")
        wait()
        #expect(jobs.starts.map(\.automatic) == [true])
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        sizes.calculate("/Users/demo/a", recalculate: true)
        auto.setPath(nil)
        #expect(jobs.cancels.isEmpty)
        #expect(sizes.cachedEntry("/Users/demo/a") == .calculating(jobID: "job-2"))
    }

    /// Ends the job measuring `path`, as the jobs say it has.
    private func finish(_ job: String, _ path: String) {
        jobs.finish(job, path, size: 5)
        sizes.settled(jobId: job)
        timers.advance(WindowFolderSizes.repaintInterval)
    }

    // Several folders selected are measured one after another, in the order given, each once the one before ends:
    // only one of its own runs or waits at a time.
    @Test func severalFoldersAreMeasuredOneAfterAnother() {
        auto.setPaths(["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"])
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a"])
        #expect(jobs.starts.allSatisfy { $0.automatic && !$0.recalculate })
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        finish("job-1", "/Users/demo/a")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-3", status: .running)
        finish("job-2", "/Users/demo/b")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"])
        finish("job-3", "/Users/demo/c")
        #expect(jobs.starts.count == 3)
        #expect(jobs.cancels.isEmpty)
    }

    // The next folder starts as the one before ends, not at the next repaint: while the run goes on, one of the
    // folders is always being measured, so the selection never reads as not measured between two of them (where the
    // status bar's stop ring would give way to Calculate size and wait its moment again), and Stop at any moment
    // ends the run.
    @Test func theNextFolderStartsAsTheOneBeforeEnds() {
        let paths = ["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"]
        auto.setPaths(paths.map(DiskPath.init))
        wait()
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        jobs.finish("job-1", "/Users/demo/a", size: 5)
        sizes.settled(jobId: "job-1")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
        let selection = SelectionSizing.summarize(
            paths.map { SelectionItem(path: DiskPath($0), isFolderSizeEligible: true) }, fileSize: { _ in nil },
            folderSize: { sizes.entryNow($0) })
        #expect(selection.folderSizeEntry == .calculating(jobID: "", waiting: false))
        sizes.cancel(paths.map(DiskPath.init))
        #expect(jobs.cancels == ["job-2"])
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-3", status: .running)
        timers.advance(WindowFolderSizes.repaintInterval)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
    }

    // Known sizes, failed folders and those being measured for Calculate Size are passed over.
    @Test func severalFoldersPassOverThoseKnownFailedOrBeingMeasured() {
        jobs.known = ["/Users/demo/known": 5]
        _ = sizes.entry("/Users/demo/known")
        sizes.flushProbes()
        jobs.statuses["failed"] = FolderSizeJob(
            jobId: "failed", path: "/Users/demo/failed", status: .error, error: "No")
        jobs.nextStart = FolderSizeStartResponse(jobId: "failed", status: .running)
        sizes.calculate("/Users/demo/failed")
        timers.advance(WindowFolderSizes.pollInterval)
        jobs.nextStart = FolderSizeStartResponse(jobId: "asked", status: .running)
        sizes.calculate("/Users/demo/asked")
        jobs.nextStart = FolderSizeStartResponse(jobId: "auto", status: .running)
        auto.setPaths(["/Users/demo/known", "/Users/demo/failed", "/Users/demo/asked", "/Users/demo/fresh"])
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/failed", "/Users/demo/asked", "/Users/demo/fresh"])
        #expect(jobs.starts.last?.automatic == true)
    }

    // A folder added to the selection leaves the one being measured going; one taken out of it, being measured,
    // is stopped, and the next is measured once the selection has stayed the moment.
    @Test func aChangedSelectionKeepsTheFolderBeingMeasuredWhileItIsStillSelected() {
        auto.setPaths(["/Users/demo/a", "/Users/demo/b"])
        wait()
        auto.setPaths(["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"])
        #expect(jobs.cancels.isEmpty)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a"])
        auto.setPaths(["/Users/demo/b", "/Users/demo/c"])
        #expect(jobs.cancels == ["job-1"])
        #expect(jobs.starts.count == 1)
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
        auto.setPaths([])
        #expect(jobs.cancels == ["job-1", "job-2"])
    }

    // Stop on its own measurement ends the rest: nothing more is measured by itself until the selection changes.
    @Test func stoppingItsOwnMeasurementEndsTheRest() {
        auto.setPaths(["/Users/demo/a", "/Users/demo/b"])
        wait()
        sizes.cancel(["/Users/demo/a", "/Users/demo/b"])
        timers.advance(WindowFolderSizes.repaintInterval)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a"])
        auto.setPaths(["/Users/demo/b"])
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
    }

    // The same folders in another order (another sort, a size arriving in a list sorted by size) are no other
    // folders: a Stop stays, nothing waits the moment again, and the rest are measured in the new order.
    @Test func theSameFoldersInAnotherOrderKeepAStopAndTheirPlace() {
        auto.setPaths(["/Users/demo/a", "/Users/demo/b"])
        wait()
        sizes.cancel(["/Users/demo/a", "/Users/demo/b"])
        timers.advance(WindowFolderSizes.repaintInterval)
        auto.setPaths(["/Users/demo/b", "/Users/demo/a"])
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a"])
        // Not stopped: reordered while one is measured, the next in the new order follows it, with no wait.
        auto.setPaths(["/Users/demo/c", "/Users/demo/d", "/Users/demo/e"])
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/c"])
        let cancels = jobs.cancels
        auto.setPaths(["/Users/demo/c", "/Users/demo/e", "/Users/demo/d"])
        #expect(jobs.cancels == cancels)
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-3", status: .running)
        finish("job-2", "/Users/demo/c")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/c", "/Users/demo/e"])
    }

    // Stop on a size asked for stays stopped: a folder whose size was known, measured again (the refresh button)
    // and stopped, isn't started again by itself.
    @Test func aRecalculationStoppedIsNotStartedAgainByItself() {
        jobs.known = ["/Users/demo/known": 5]
        _ = sizes.entry("/Users/demo/known")
        sizes.flushProbes()
        auto.setPath("/Users/demo/known")
        wait()
        #expect(jobs.starts.isEmpty)
        jobs.known = [:]
        jobs.nextStart = FolderSizeStartResponse(jobId: "asked", status: .running)
        sizes.recalculate("/Users/demo/known")
        jobs.nextStart = FolderSizeStartResponse(jobId: "again", status: .running)
        sizes.cancel("/Users/demo/known")
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(jobs.starts.map(\.automatic) == [false])
        // Selected again, it is measured as any folder without a size.
        auto.setPath(nil)
        auto.setPath("/Users/demo/known")
        wait()
        #expect(jobs.starts.map(\.automatic) == [false, true])
    }

    // Calculate Size on the selection, then Stop on the rest of it: the folder it measures itself is asked for first
    // and goes on, and the stopped ones aren't started, by the run or by itself, once that one ends.
    @Test func foldersAskedForAndStoppedAreNotStartedByItself() {
        auto.setPaths(["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"])
        wait()
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-1", status: .running)
        sizes.calculate(["/Users/demo/a", "/Users/demo/b", "/Users/demo/c"], recalculate: true)
        #expect(jobs.starts.map(\.automatic) == [true, false])
        sizes.cancel(["/Users/demo/b", "/Users/demo/c"])
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(jobs.cancels.isEmpty)
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-3", status: .running)
        finish("job-1", "/Users/demo/a")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/a"])
    }

    // A measurement the jobs say was stopped (Stop in the Activity list) ends the rest too.
    @Test func aMeasurementTheJobsStoppedEndsTheRest() {
        jobs.nextStart = FolderSizeStartResponse(jobId: "asked", status: .running)
        sizes.calculate("/Users/demo/a")
        jobs.nextStart = FolderSizeStartResponse(jobId: "auto", status: .running)
        auto.setPaths(["/Users/demo/a", "/Users/demo/b"])
        wait()
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
        jobs.statuses["asked"] = FolderSizeJob(jobId: "asked", path: "/Users/demo/a", status: .cancelled)
        sizes.settled(jobId: "asked")
        timers.advance(WindowFolderSizes.repaintInterval)
        finish("auto", "/Users/demo/b")
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/b"])
    }

    // A folder it measured, its size forgotten after a change under it, is measured again, as one whose size came
    // from another measurement is.
    @Test func aSizeForgottenAfterAChangeIsMeasuredAgain() {
        auto.setPath("/Users/demo/a")
        wait()
        finish("job-1", "/Users/demo/a")
        #expect(sizes.readySize("/Users/demo/a") == 5)
        jobs.nextStart = FolderSizeStartResponse(jobId: "job-2", status: .running)
        sizes.forgetChangedSizes(["/Users/demo/a/new.txt"], intoTrash: false)
        sizes.flushProbes()
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(jobs.starts.map(\.path.string) == ["/Users/demo/a", "/Users/demo/a"])
        #expect(jobs.starts.map(\.automatic) == [true, true])
    }

    // MARK: A size forgotten, kept until the automatic measurement replaces it

    private let home = "/Users/demo"

    private func ready(_ size: Int64) -> FolderSizeEntry {
        .ready(sizeBytes: size, diskBytes: size, fileCount: 1, folderCount: 0)
    }

    /// `path` shown with `size`, then forgotten by a paste inside it while the window measured nothing by itself.
    private func forgottenByAPaste(_ path: String, size: Int64 = 100) {
        jobs.known = [path: size]
        _ = sizes.entry(DiskPath(path))
        sizes.flushProbes()
        #expect(sizes.entry(DiskPath(path)) == ready(size))
        jobs.known = [:]
        sizes.forgetChangedSizes([DiskPath(path + "/z-tmp/new.txt")], intoTrash: false)
        sizes.flushProbes()
    }

    // Back in a folder whose size a paste inside it forgot, the Info panel measuring it by itself: its last size reads
    // as its size at once, for the panel and the status bar alike, through the moment before the measurement starts;
    // the measurement then replaces it. Nothing reads as not measured on the way.
    @Test func aForgottenSizeReadsAsItsLastUntilTheMeasurementReplacesIt() {
        forgottenByAPaste(home)
        #expect(sizes.entry(DiskPath(home)) == .idle)
        auto.setPath(DiskPath(home))
        #expect(sizes.entry(DiskPath(home)) == ready(100))
        #expect(sizes.entryNow(DiskPath(home)) == ready(100))
        aMomentLater()
        #expect(sizes.entryNow(DiskPath(home)) == ready(100))
        #expect(jobs.starts.isEmpty)
        wait()
        #expect(jobs.starts.map(\.path.string) == [home])
        #expect(jobs.starts.first?.automatic == true)
        #expect(sizes.entry(DiskPath(home)) == .calculating(jobID: "job-1"))
        finish("job-1", home)
        #expect(sizes.entry(DiskPath(home)) == .ready(sizeBytes: 5, diskBytes: 5, fileCount: 2, folderCount: 1))
        #expect(!sizes.needsMeasuring(DiskPath(home)))
    }

    // A folder the window doesn't measure by itself shows no size the store forgot: nothing would replace it. The
    // panel moving on before the measurement starts takes the last size off the screen again, with a repaint.
    @Test func aForgottenSizeReadsAsNoneWhereNothingWillMeasureIt() {
        forgottenByAPaste(home)
        var repaints = 0
        sizes.observe(jobs) { repaints += 1 }
        auto.setPath(DiskPath(home))
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(repaints == 1)
        #expect(sizes.entry(DiskPath(home)) == ready(100))
        auto.setPath(DiskPath(home + "/z-tmp"))
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(repaints == 2)
        #expect(sizes.entry(DiskPath(home)) == .idle)
        #expect(sizes.entryNow(DiskPath(home)) == .idle)
        #expect(sizes.readySize(DiskPath(home)) == nil)
        #expect(sizes.partial(DiskPath(home)) == nil)
    }

    // Stop on the measurement takes the last size away, as after any Stop, and what else the window was going to
    // measure by itself shows no last size either: nothing more is measured until the folders change.
    @Test func aStopTakesTheLastSizesAway() {
        forgottenByAPaste(home + "/a", size: 10)
        forgottenByAPaste(home + "/b", size: 20)
        auto.setPaths([home + "/a", home + "/b"].map(DiskPath.init))
        #expect(sizes.entry(DiskPath(home + "/b")) == ready(20))
        wait()
        #expect(jobs.starts.map(\.path.string) == [home + "/a"])
        sizes.cancel(DiskPath(home + "/a"))
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(sizes.entry(DiskPath(home + "/a")) == .idle)
        #expect(sizes.entry(DiskPath(home + "/b")) == .idle)
        #expect(jobs.starts.count == 1)
    }

    // A measurement that fails shows its failure, not the last size.
    @Test func aFailedMeasurementTakesTheLastSizeAway() {
        forgottenByAPaste(home)
        auto.setPath(DiskPath(home))
        wait()
        jobs.statuses["job-1"] = FolderSizeJob(jobId: "job-1", path: DiskPath(home), status: .error, error: "No")
        sizes.settled(jobId: "job-1")
        #expect(sizes.entry(DiskPath(home)) == .error(message: "No"))
    }

    // The folder itself renamed, moved or deleted: its last size goes, whatever measures it.
    @Test func aFolderThatChangedItselfKeepsNoLastSize() {
        forgottenByAPaste(home + "/a", size: 10)
        auto.setPath(DiskPath(home + "/a"))
        #expect(sizes.entry(DiskPath(home + "/a")) == ready(10))
        sizes.forgetChangedSizes([home + "/a"].map(DiskPath.init), intoTrash: false)
        #expect(sizes.cachedEntry(DiskPath(home + "/a")) == nil)
    }

    // The store knowing the size again (another window measured it) makes it current, even at the same size: it is
    // then not measured again by itself.
    @Test func aSizeTheStoreKnowsAgainIsNoLongerOutOfDate() {
        forgottenByAPaste(home)
        #expect(sizes.needsMeasuring(DiskPath(home)))
        jobs.known = [home: 100]
        sizes.sizesStored()
        timers.advance(WindowFolderSizes.storedInterval)
        sizes.flushProbes()
        #expect(!sizes.needsMeasuring(DiskPath(home)))
        #expect(sizes.entry(DiskPath(home)) == ready(100))
    }

    // Calculate on several folders measures one whose size is out of date, as one with no size.
    @Test func aRunOfSeveralFoldersMeasuresAnOutOfDateOne() {
        forgottenByAPaste(home + "/a", size: 10)
        sizes.calculate([home + "/a"].map(DiskPath.init))
        #expect(jobs.starts.map(\.path.string) == [home + "/a"])
    }

    // The window's automatic folders changing shows or hides a last size at once, not at the next repaint: the status
    // bar and the list read the folder before the Info panel names it.
    @Test func aLastSizeShowsAtOnceWhenThePanelNamesItsFolder() {
        forgottenByAPaste(home)
        var repaints = 0
        sizes.observe(jobs) { repaints += 1 }
        // The forget's repaint, just now: the next would wait for the interval.
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(repaints == 1)
        auto.setPath(DiskPath(home))
        #expect(repaints == 2)
    }

    // Sorting, grouping and the size bars count an out-of-date size as none, so a selected row doesn't move for it.
    @Test func anOutOfDateSizeIsntSortedBy() {
        forgottenByAPaste(home)
        auto.setPath(DiskPath(home))
        #expect(sizes.entry(DiskPath(home)) == ready(100))
        #expect(sizes.readySize(DiskPath(home)) == nil)
    }

    // What the status bar and the panel ask at once looks the folder up in the store even where the window keeps an
    // out-of-date size: the store may have measured it again.
    @Test func aSizeTheStoreHasAgainIsReadAtOnce() {
        forgottenByAPaste(home)
        jobs.known = [home: 7]
        #expect(sizes.entryNow(DiskPath(home)) == ready(7))
        #expect(!sizes.needsMeasuring(DiskPath(home)))
    }

    // Stop on one of the folders in the moment before they are measured ends what the others show waiting, then.
    @Test func aStopBeforeTheFoldersAreDueTakesTheLastSizesAway() {
        jobs.nextStart = FolderSizeStartResponse(jobId: "asked", status: .running)
        sizes.calculate(DiskPath(home + "/a"))
        forgottenByAPaste(home + "/b", size: 20)
        auto.setPaths([home + "/a", home + "/b"].map(DiskPath.init))
        #expect(sizes.entry(DiskPath(home + "/b")) == ready(20))
        aMomentLater()
        sizes.cancel(DiskPath(home + "/a"))
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(sizes.entry(DiskPath(home + "/b")) == .idle)
        wait()
        #expect(jobs.starts.map(\.path.string) == [home + "/a"])
    }

    // A folder moved away or replaced while it was measured: the sizes inside it the store no longer has go, even one
    // the window would have kept for its automatic measurement.
    @Test func theSizesInsideAFolderMovedAwayGo() {
        forgottenByAPaste(home + "/a/sub", size: 3)
        auto.setPath(DiskPath(home + "/a/sub"))
        #expect(sizes.entry(DiskPath(home + "/a/sub")) == ready(3))
        sizes.calculate(DiskPath(home + "/a"))
        // A weaker question asked first gives way to the stronger one.
        sizes.sizesForgotten([home + "/a/sub"].map(DiskPath.init))
        jobs.statuses["job-1"] = FolderSizeJob(
            jobId: "job-1", path: DiskPath(home + "/a"), status: .error, error: "Gone")
        sizes.settled(jobId: "job-1")
        sizes.flushProbes()
        #expect(sizes.cachedEntry(DiskPath(home + "/a/sub")) == nil)
    }

    // Moving on stops its own measurement, which isn't taken for a Stop: a folder still among the folders keeps its
    // last size throughout, at every repaint on the way.
    @Test func itsOwnStopOnMovingOnKeepsTheOthersLastSizes() {
        forgottenByAPaste(home + "/b", size: 20)
        auto.setPaths([home + "/a", home + "/b"].map(DiskPath.init))
        wait()
        #expect(jobs.starts.map(\.path.string) == [home + "/a"])
        // Long enough after the last repaint that the stop's repaints at once, calling back in.
        timers.advance(1)
        var seen: [FolderSizeEntry] = []
        sizes.observe(jobs) { [sizes, home] in seen.append(sizes.entry(DiskPath(home + "/b"))) }
        auto.setPaths([home + "/b"].map(DiskPath.init))
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(!seen.isEmpty)
        #expect(!seen.contains(.idle))
        #expect(sizes.entry(DiskPath(home + "/b")) == ready(20))
    }

    // A Stop on one of the folders repaints once in its turn, not again from within that repaint; what the others
    // showed waiting goes at the next.
    @Test func aStopRepaintsOnceThenTheLastSizesGo() {
        forgottenByAPaste(home + "/b", size: 20)
        auto.setPaths([home + "/a", home + "/b"].map(DiskPath.init))
        wait()
        timers.advance(1)
        var repaints = 0
        sizes.observe(jobs) { repaints += 1 }
        sizes.cancel(DiskPath(home + "/a"))
        #expect(repaints == 1)
        timers.advance(WindowFolderSizes.repaintInterval)
        #expect(repaints == 2)
        #expect(sizes.entry(DiskPath(home + "/b")) == .idle)
    }
}
