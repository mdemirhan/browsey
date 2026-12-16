import BrowseyFoundation
import Foundation

/// Measures the folders the Info panel points at once they have stayed the same for a moment, one
/// after another, leaving those whose size is known, being measured or failed. Another folder being measured is
/// never stopped for them: the jobs run what was asked for first. Only one measurement of its own runs or waits at a
/// time, so the window keeps one automatic request.
/// When the folders change, a calculation started here, running or waiting, is stopped unless its folder is still
/// among them; one started by Calculate Size is left alone. What it measured inside is kept. A measurement of any of
/// the folders stopped part way (Stop), its own or one asked for, ends the rest until the folders change: what was
/// stopped isn't started again behind the person's back. A folder whose size is forgotten after a change is measured
/// again. The window is told the folders it is going to measure, until a stop halts it: an out-of-date size of one of
/// them stays shown meanwhile (`WindowFolderSizes.measureByItself`).
@MainActor
final class AutoFolderSizeController {
    private let sizes: WindowFolderSizes
    private let delay: Double
    /// The folders it measures, in order.
    private(set) var paths: [String] = []
    private let scheduler: any TimerScheduling
    private var timer: TimerToken?
    /// The folders have stayed the same for the moment: they are measured.
    private var due = false
    /// A measurement of one of the folders was stopped part way: the rest wait for other folders.
    private var halted = false
    /// The window's count of stops when the folders last changed, and when it was last looked at.
    private var stopsAtChange = 0
    private var stopsSeen = 0
    /// While it starts or stops one of its own: what that repaints doesn't move it on, nor is its own stop taken for
    /// a Stop.
    private var starting = false
    private var startedPath: String?
    private var startedJob: String?

    init(
        sizes: WindowFolderSizes, delay: Double = AutoFolderSize.delayMilliseconds / 1000,
        scheduler: any TimerScheduling = TaskTimerScheduler()
    ) {
        self.sizes = sizes
        self.delay = delay
        self.scheduler = scheduler
        sizes.observe(self) { [weak self] in self?.advance() }
    }

    /// The folder to measure now (nil: none).
    func setPath(_ next: String?) { setPaths(next.map { [$0] } ?? []) }

    /// The folders to measure now, in order (empty: none). Called whenever they may have changed; only a change does
    /// anything.
    func setPaths(_ next: [String]) {
        // Another folder by its path's bytes: one whose name differs only in how an accent is spelled is another.
        let keys = next.map(DiskPath.init)
        let before = paths.map(DiskPath.init)
        guard keys != before else { return }
        // The same folders in another order (another sort, or a size arriving in a list sorted by size): the rest are
        // measured in the new order, with no wait again, and what was stopped stays stopped.
        if keys.count == before.count, Set(keys) == Set(before) {
            paths = next
            return
        }
        timer?.cancel()
        timer = nil
        if let startedPath, !keys.contains(DiskPath(startedPath)) { leave() }
        paths = next
        due = false
        halted = false
        // After its own stop above, which is not one of these folders'.
        stopsAtChange = sizes.stops
        stopsSeen = sizes.stops
        // Last: it may repaint, which comes back here (`advance`).
        sizes.measureByItself(next)
        guard !next.isEmpty else { return }
        timer = scheduler.schedule(after: delay) { [weak self] in
            guard let self else { return }
            self.timer = nil
            self.due = true
            self.advance()
        }
    }

    /// Stops its own measurement, unless asked for since (Calculate Size joins the measurement under way, under the
    /// same job): then it is no longer this one's to stop.
    private func leave() {
        starting = true
        defer { starting = false }
        if let startedPath, let startedJob, isOwn(startedPath, startedJob) {
            sizes.cancel(startedPath)
        }
        startedPath = nil
        startedJob = nil
    }

    private func isOwn(_ path: String, _ job: String) -> Bool {
        guard case .calculating(let running, _) = sizes.entry(path) else { return false }
        return running == job && !sizes.isAskedFor(path)
    }

    /// Once its own measurement is over, the next folder not known, not being measured and not failed.
    private func advance() {
        guard !halted, !starting else { return }
        // Stop on any of the folders, its own or one asked for: the one still being measured goes on, nothing more
        // is started. Looked at before the folders are due, so a stop in the moment before ends what they show waiting.
        if sizes.stops != stopsSeen {
            stopsSeen = sizes.stops
            if paths.contains(where: { sizes.wasStopped($0, since: stopsAtChange) }) {
                halt()
                return
            }
        }
        guard due else { return }
        if let path = startedPath, let job = startedJob {
            if isOwn(path, job) { return }
            startedPath = nil
            startedJob = nil
            // Stopped part way: the rest are left until the folders change.
            if case .idle = sizes.entry(path) {
                halt()
                return
            }
        }
        for path in paths {
            guard sizes.needsMeasuring(path) else { continue }
            starting = true
            sizes.calculate(path, recalculate: false, automatic: true)
            starting = false
            if case .calculating(let job, _) = sizes.entry(path), !job.isEmpty {
                startedPath = path
                startedJob = job
                // The next starts as this one ends, as in a run of Calculate Size, not at the next repaint: between
                // the two the selection would read as not measured, and the status bar's stop ring would give way
                // to Calculate size each time, where a Stop finds nothing to stop.
                sizes.whenEnded(path) { [weak self] _ in self?.advance() }
                return
            }
        }
    }

    /// A stop ends the rest until the folders change: none of them is going to be measured.
    /// Told from a repaint (`advance`): what the folders show waiting goes at the next one, not within this one.
    private func halt() {
        halted = true
        sizes.measureByItself([], repaintNow: false)
    }

    func stop() { setPaths([]) }
}
