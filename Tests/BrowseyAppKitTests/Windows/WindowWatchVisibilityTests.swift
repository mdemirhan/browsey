import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
private final class WatchManualScheduler: FolderWatchScheduler {
    private struct Timer {
        let id: Int
        let due: Double
        let work: @MainActor () -> Void
    }

    private(set) var time = 0.0
    private var timers: [Timer] = []
    private var nextID = 0

    func now() -> Double { time }

    func schedule(afterMilliseconds milliseconds: Double, _ work: @escaping @MainActor () -> Void) -> () -> Void {
        nextID += 1
        let id = nextID
        timers.append(Timer(id: id, due: time + milliseconds, work: work))
        return { [weak self] in
            MainActor.assumeIsolated { self?.timers.removeAll { $0.id == id } }
        }
    }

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

/// File-system wrapper that can hold and/or fail directory reads on chosen paths for deterministic interleaving tests.
private final class GatedWatchFileSystem: ExplorerFileSystem, @unchecked Sendable {
    private struct Refused: Error {}

    private let real = NativeFileSystem()
    private let condition = NSCondition()
    private var heldPaths: Set<DiskPath> = []
    private var waitingPaths: Set<DiskPath> = []
    private var refusedPaths: Set<DiskPath> = []
    private var readCounts: [DiskPath: Int] = [:]

    /// How many times `path` was listed.
    func reads(of path: String) -> Int {
        let key = ((try? real.realpath(DiskPath(path))) ?? DiskPath(path))
        return condition.withLock { readCounts[key] ?? 0 }
    }

    func hold(_ path: String, refuseOnRelease: Bool = false) {
        let key = ((try? real.realpath(DiskPath(path))) ?? DiskPath(path))
        condition.withLock {
            heldPaths.insert(key)
            if refuseOnRelease { refusedPaths.insert(key) } else { refusedPaths.remove(key) }
        }
    }

    func isWaiting(on path: String) -> Bool {
        let key = ((try? real.realpath(DiskPath(path))) ?? DiskPath(path))
        return condition.withLock { waitingPaths.contains(key) }
    }

    func release(_ path: String) {
        let key = ((try? real.realpath(DiskPath(path))) ?? DiskPath(path))
        condition.withLock {
            heldPaths.remove(key)
            condition.broadcast()
        }
    }

    func releaseAll() {
        condition.withLock {
            heldPaths.removeAll()
            refusedPaths.removeAll()
            condition.broadcast()
        }
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        let path = path.string
        let key = ((try? real.realpath(DiskPath(path))) ?? DiskPath(path))
        try condition.withLock {
            while heldPaths.contains(key) {
                waitingPaths.insert(key)
                condition.wait()
            }
            waitingPaths.remove(key)
            readCounts[key, default: 0] += 1
            if refusedPaths.remove(key) != nil {
                throw Refused()
            }
        }
        return try real.readDirectory(DiskPath(path))
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(path) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try real.realpath(path) }
}

@MainActor
private final class WatchIntegrationRig {
    let folder: TemporaryDirectory
    let store: AppStateStore
    let scheduler = WatchManualScheduler()
    let cache = ResponseCache()
    let windows: ExplorerWindows
    let watches: FolderWatches
    let services: ExplorerServices

    var holdsStarts = false
    var activeWatches: [DiskPath: Int] = [:]
    var pendingStarts: [(path: DiskPath, start: @MainActor () -> Void)] = []
    var startCount = 0
    var stopCount = 0
    var forgotten: [(path: DiskPath, changed: [DiskPath]?)] = []

    init(fileSystem: any ExplorerFileSystem = NativeFileSystem()) throws {
        _ = NSApplication.shared
        TestServices.install()
        folder = try TemporaryDirectory.shallow(prefix: "browsey-watch-vis")
        try FileManager.default.createDirectory(at: folder.appending("Alpha"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending("Beta"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: folder.appending(".Trash"), withIntermediateDirectories: true)
        try "hello".write(to: folder.appending("Alpha/note.txt"), atomically: true, encoding: .utf8)
        try "world".write(to: folder.appending("Beta/item.txt"), atomically: true, encoding: .utf8)

        store = AppStateStore(
            filePath: folder.appending("app-state.json").path, defaultTheme: .light, timer: HeldStateTimer())
        let windows = ExplorerWindows(store: store, quit: QuitCoordinator(), watchScheduler: scheduler)
        windows.presentsWindows = false
        windows.defersWindows = true
        windows.home = DiskPath(folder.path)
        self.windows = windows

        let directoryService = DirectoryService(fileSystem: fileSystem, cache: cache)
        services = ExplorerServices(
            directoryService: directoryService, iconStore: TestServices.icons, clipboard: windows.clipboard,
            preferences: nil)

        @MainActor final class WeakRigBox {
            weak var rig: WatchIntegrationRig?
        }
        let box = WeakRigBox()
        let deps = FolderWatches.Dependencies(
            watchFolder: { path, _, _, onStart in
                guard let rig = box.rig else { return {} }
                let key = path
                rig.startCount += 1
                rig.activeWatches[key, default: 0] += 1
                if rig.holdsStarts {
                    rig.pendingStarts.append((key, onStart))
                } else {
                    onStart()
                }
                var stopped = false
                return { [weak rig] in
                    MainActor.assumeIsolated {
                        guard let rig, !stopped else { return }
                        stopped = true
                        rig.stopCount += 1
                        let left = (rig.activeWatches[key] ?? 1) - 1
                        if left <= 0 {
                            rig.activeWatches.removeValue(forKey: key)
                        } else {
                            rig.activeWatches[key] = left
                        }
                    }
                }
            },
            readModifiedTime: { path in
                FolderModifiedTime.read(path, alsoListing: [], NativeFileSystem())
            },
            onFolderChanged: { [weak windows] windowID, change in
                windows?.folderChanged(windowID: windowID, change)
            },
            forgetCachedListings: { [weak cache] path, changedPaths in
                box.rig?.forgotten.append((path, changedPaths))
                cache?.forgetFolderListings(path, changedPaths: changedPaths)
            },
            scheduler: scheduler)
        watches = FolderWatches(deps)
        windows.folderWatches = watches
        box.rig = self
    }

    func openWindow(at path: String) async throws -> (group: ExplorerTabGroup, tab: MainWindowController) {
        windows.openWindowOnFolder(DiskPath(path))
        let group = try #require(windows.newestGroup)
        let tab = try #require(group.selected)
        tab.servicesOverride = services
        var read = false
        let existingReady = tab.onReady
        tab.onReady = {
            existingReady?()
            read = true
        }
        let loaded = await waitUntil { read && tab.workspace.isReady && self.windows.isTrashHomeResolved }
        #expect(loaded)
        return (group, tab)
    }

    func fireNextStart(for path: String) -> Bool {
        let key = DiskPath(path)
        guard let index = pendingStarts.firstIndex(where: { $0.path == key }) else { return false }
        let entry = pendingStarts.remove(at: index)
        entry.start()
        return true
    }

    func close() {
        watches.stopAll()
        windows.watchVisibility.stopAll()
        for group in windows.liveGroups { group.close() }
        folder.remove()
    }
}

// MARK: - Unit tests for WindowWatchVisibility

@MainActor
@Suite struct WindowWatchVisibilityPolicyTests {
    @MainActor private final class VisibilityFlag {
        var value = false
    }

    @Test func pausesOnlyAfterGracePeriodAndCancelsOnRapidFlicker() {
        let scheduler = WatchManualScheduler()
        let visibility = WindowWatchVisibility(scheduler: scheduler)
        let group = NSObject()
        let id = ObjectIdentifier(group)
        var events: [(ObjectIdentifier, Bool)] = []
        visibility.onPauseStateChanged = { events.append(($0, $1)) }

        let isVisible = VisibilityFlag()
        visibility.visibilityChanged(for: id, visible: false, isStillVisible: { isVisible.value })
        #expect(visibility.state(for: id) == .pendingPause)
        #expect(!visibility.isPaused(id))

        // Still inside grace period: stays pending, no pause yet.
        scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds - 100)
        #expect(visibility.state(for: id) == .pendingPause)
        #expect(events.isEmpty)

        // Rapid flicker back to visible cancels pause completely.
        isVisible.value = true
        let resumedFromFlicker = visibility.visibilityChanged(
            for: id, visible: true, isStillVisible: { isVisible.value })
        #expect(!resumedFromFlicker)
        #expect(visibility.state(for: id) == .active)
        scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds * 2)
        #expect(visibility.state(for: id) == .active)
        #expect(events.isEmpty)

        // Staying invisible past the grace period transitions to paused.
        isVisible.value = false
        visibility.visibilityChanged(for: id, visible: false, isStillVisible: { isVisible.value })
        scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
        #expect(visibility.state(for: id) == .paused)
        #expect(visibility.isPaused(id))
        #expect(events.count == 1 && events[0] == (id, true))

        // Resume is synchronous and idempotent (second call does not double-fire).
        #expect(visibility.resumeIfNeeded(id))
        #expect(!visibility.resumeIfNeeded(id))
        #expect(visibility.state(for: id) == .active)
        #expect(events.count == 2 && events[1] == (id, false))
    }

    @Test func pauseTimerRechecksVisibilityBeforePausing() {
        let scheduler = WatchManualScheduler()
        let visibility = WindowWatchVisibility(scheduler: scheduler)
        let id = ObjectIdentifier(NSObject())
        var pausedEvents = 0
        visibility.onPauseStateChanged = { _, paused in if paused { pausedEvents += 1 } }

        let actuallyVisible = VisibilityFlag()
        visibility.visibilityChanged(for: id, visible: false, isStillVisible: { actuallyVisible.value })
        // Window became visible again before the timer fired without an explicit callback.
        actuallyVisible.value = true
        scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
        #expect(visibility.state(for: id) == .active)
        #expect(pausedEvents == 0)
    }

    @Test func reentrantShowAndHideInsidePausePredicateDoesNotCutShortReplacementTimer() {
        let scheduler = WatchManualScheduler()
        let visibility = WindowWatchVisibility(scheduler: scheduler)
        let obj = NSObject()
        let id = ObjectIdentifier(obj)
        var pausedEvents = 0
        visibility.onPauseStateChanged = { _, paused in if paused { pausedEvents += 1 } }

        withExtendedLifetime(obj) {
            visibility.visibilityChanged(for: id, visible: false) {
                // Re-entrantly reveal and hide again while Timer A's predicate runs, starting Timer B.
                visibility.visibilityChanged(for: id, visible: true, isStillVisible: { true })
                visibility.visibilityChanged(for: id, visible: false, isStillVisible: { false })
                return false
            }

            // Timer A fires: must NOT pause the group because Timer B owns the current pending pause.
            scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(visibility.state(for: id) == .pendingPause)
            #expect(pausedEvents == 0)

            // Advancing halfway through Timer B's grace period still keeps it pending.
            scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds - 1)
            #expect(visibility.state(for: id) == .pendingPause)
            #expect(pausedEvents == 0)

            // Completing Timer B's full 1,500 ms pauses the group once.
            scheduler.advance(by: 1)
            #expect(visibility.state(for: id) == .paused)
            #expect(pausedEvents == 1)
        }
    }

    @Test func tracksTwoGroupsIndependentlyAndPreservesByteExactPaneReconciliations() {
        let scheduler = WatchManualScheduler()
        let visibility = WindowWatchVisibility(scheduler: scheduler)
        let objA = NSObject()
        let objB = NSObject()
        let idA = ObjectIdentifier(objA)
        let idB = ObjectIdentifier(objB)
        withExtendedLifetime((objA, objB)) {
            visibility.visibilityChanged(for: idA, visible: false, isStillVisible: { false })
            scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(visibility.isPaused(idA))
            #expect(!visibility.isPaused(idB))

            let composed = DiskPath("/x/caf\u{E9}")
            let decomposed = DiskPath("/x/cafe\u{301}")
            visibility.markPausedPane(watchID: 1, path: composed)
            visibility.markPausedPane(watchID: 2, path: DiskPath("/other"))

            // Decomposed spelling does not match composed obligation (and clears the stale entry).
            #expect(!visibility.needsReconciliation(watchID: 1, path: decomposed))
            #expect(visibility.pendingReconciliationWatchIDs == [2])

            // Re-marking and checking is non-destructive until `markReconciled` confirms live stream delivery.
            visibility.markPausedPane(watchID: 1, path: composed)
            #expect(visibility.needsReconciliation(watchID: 1, path: composed))
            #expect(visibility.needsReconciliation(watchID: 1, path: composed))
            visibility.markReconciled(watchID: 1, path: decomposed)  // wrong spelling does not clear
            #expect(visibility.needsReconciliation(watchID: 1, path: composed))
            visibility.markReconciled(watchID: 1, path: composed)
            #expect(!visibility.needsReconciliation(watchID: 1, path: composed))

            // Sibling pane obligation remains intact.
            #expect(visibility.needsReconciliation(watchID: 2, path: DiskPath("/other")))
            visibility.markReconciled(watchID: 2, path: DiskPath("/other"))
            #expect(visibility.pendingReconciliationWatchIDs.isEmpty)
        }
    }
}

// MARK: - End-to-end ExplorerWindows + FolderWatches + ResponseCache scenarios

// They are windowless explorer suites: one test at a time in a process with the others (`ExplorerWindowlessTests`).
// Beside a suite that runs file operations, their windows would take its writes for writes in another window of
// theirs (`AppWriteOperations.current` is the process's), wait for those to end and never hear that they did.
extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct WindowWatchVisibilityIntegrationTests {
        @Test func inPlaceFileEditWhilePausedIsPickedUpAfterDelayedStreamStartEvenWithWarmCache() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tab.shownFolderPath)

            // Confirm watching initially and snapshot warm in ResponseCache.
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.cache.sizes.directorySnapshots >= 1)
            let initialSize = tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes

            // Hide the window past the grace period: watch stops.
            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches[alphaKey] == nil)
            #expect(rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))

            // Edit existing direct-child file in-place (parent directory mtime stays identical!).
            let mtimeBefore = FolderModifiedTime.read(DiskPath(alphaPath), alsoListing: [], NativeFileSystem())
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle.seekToEndOfFile()
            handle.write(Data(repeating: 0x5A, count: 512))
            try handle.close()
            let mtimeAfter = FolderModifiedTime.read(DiskPath(alphaPath), alsoListing: [], NativeFileSystem())
            #expect(mtimeBefore == mtimeAfter)

            // Hold `onStart` so we verify stream-before-scan ordering!
            rig.holdsStarts = true
            rig.forgotten.removeAll()
            visible = true
            rig.windows.groupVisibilityChanged(group)

            // Watch was requested, but before `onStart` confirms the stream is live, no stale reload ran.
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.forgotten.isEmpty)

            // Now stream confirms it is live -> cache is evicted and pane reloads with the new in-place file size!
            #expect(rig.fireNextStart(for: (tab.shownFolderPath?.string ?? "")))
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == alphaKey && $0.changed == [] })
            let updated = await waitUntil {
                tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == (initialSize ?? 0) + 512
            }
            #expect(updated)
        }

        @Test func interactionSafetyValveResumesPausedWatchWithoutVisibilityNotificationAndAvoidsDoubleRefresh()
            async throws
        {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tab.shownFolderPath)

            rig.windows.isGroupVisibleForWatching = { _ in false }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches[alphaKey] == nil)

            // Even though visibility predicate still reports false (missed OS notification), direct user interaction
            // resumes immediately and reconciles once.
            rig.forgotten.removeAll()
            tab.userInteracted()
            #expect(!rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.forgotten.count == 1)

            // A second interaction immediately after is a no-op (no double refresh).
            tab.userInteracted()
            #expect(rig.forgotten.count == 1)
        }

        @Test func manualRefreshKeepsPostStartReconciliationSoEditBeforeStreamReadyIsNotMissed() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let initialSize = tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes ?? 0
            tab.toggleTwoPanes()
            #expect(tab.panes.count == 2)
            let secondPane = tab.panes[1]
            let expectedBeta = try NativeFileSystem().realpath(DiskPath(betaPath))
            secondPane.go(to: DiskPath(betaPath), cause: .command)
            let secondLoaded = await waitUntil {
                secondPane.shownFolderPath == expectedBeta && !secondPane.isNavigating
            }
            #expect(secondLoaded)

            let alphaKey = try #require(tab.activePane.shownFolderPath)
            let betaKey = try #require(secondPane.shownFolderPath)
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.activeWatches[betaKey] == 1)

            rig.windows.isGroupVisibleForWatching = { _ in false }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)

            // Edit #1 while paused (+128 bytes): the immediate manual refresh read is proved complete below.
            let handle1 = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle1.seekToEndOfFile()
            handle1.write(Data(repeating: 0x41, count: 128))
            try handle1.close()

            // Manual refresh (⌘R) with delayed stream startup: both watches start, and BOTH panes keep their
            // post-`onStart` reconciliation obligation until their replacement streams confirm readiness.
            rig.holdsStarts = true
            rig.forgotten.removeAll()
            tab.refresh()
            #expect(!rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.activeWatches[betaKey] == 1)

            // Wait until the manual refresh displays Edit #1, proving the immediate read finished BEFORE Edit #2.
            let sawFirstEdit = await waitUntil {
                tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 128
            }
            #expect(sawFirstEdit)

            // Edit #2 (+256 bytes, total +384) lands in-place while `onStart` is STILL held.
            let handle2 = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle2.seekToEndOfFile()
            handle2.write(Data(repeating: 0x4D, count: 256))
            try handle2.close()

            // Releasing both streams' `onStart` reconciles both panes and picks up Edit #2.
            #expect(rig.fireNextStart(for: (tab.activePane.shownFolderPath?.string ?? "")))
            #expect(rig.fireNextStart(for: (secondPane.shownFolderPath?.string ?? "")))
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == alphaKey && $0.changed == [] })
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == betaKey && $0.changed == [] })
            let updated = await waitUntil {
                tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 384
            }
            #expect(updated)
        }

        // Refresh (⌘R) reads everything again, in a window paused or not: the listings kept are thrown away, and the read
        // it asks for names nothing as changed (`changedPaths: nil`), so every row's details are read again and every
        // preview is checked against its file (`ReviewRowWidthTests.aFullReadKeepsEveryRowsDetails`). A paused window's
        // return, by contrast, asks for the light read once its watch runs (`changedPaths: []`).
        @Test func refreshReadsEverythingAgainInALiveAndAPausedWindow() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tab.activePane.shownFolderPath)
            let pane = tab.activePane

            // A live window.
            #expect(rig.cache.sizes.directorySnapshots >= 1)
            pane.holdFolderChanges(.dialog, true)
            tab.refresh()
            #expect(rig.cache.sizes.directorySnapshots == 0)
            #expect(pane.pendingChange == FolderChangeGate.Pending(path: alphaKey, changedPaths: nil))
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle })
            #expect(rig.cache.sizes.directorySnapshots >= 1)

            // A paused window: the same full read, and the watch resumes, its own read once it runs being the light one.
            rig.windows.isGroupVisibleForWatching = { _ in false }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            rig.holdsStarts = true
            pane.holdFolderChanges(.dialog, true)
            tab.refresh()
            #expect(!rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            #expect(rig.cache.sizes.directorySnapshots == 0)
            #expect(pane.pendingChange == FolderChangeGate.Pending(path: alphaKey, changedPaths: nil))
            rig.forgotten.removeAll()
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(rig.forgotten.map(\.changed) == [[]])
            // Merged with the full read waiting, it stays a full one.
            #expect(pane.pendingChange == FolderChangeGate.Pending(path: alphaKey, changedPaths: nil))
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle })
        }

        // A window coming back asks for the folder to be read once its watch runs, naming nothing as changed: the folder is
        // compared with what is shown, item by item, and only what changed is drawn and checked again.
        @Test func aReturnAsksForTheLightReadOnceTheWatchRuns() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tab.activePane.shownFolderPath)
            let pane = tab.activePane

            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)

            rig.holdsStarts = true
            pane.holdFolderChanges(.dialog, true)
            visible = true
            rig.windows.groupVisibilityChanged(group)
            #expect(pane.pendingChange == nil)
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(pane.pendingChange == FolderChangeGate.Pending(path: alphaKey, changedPaths: []))
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle })
            #expect(pane.pendingWatchReconciliation == nil)
        }

        @Test func tabSwitchDuringDelayedStartupPreservesReconciliationObligationAcrossGenerations() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (group, tabA) = try await rig.openWindow(at: alphaPath)
            let initialSize = tabA.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes ?? 0
            group.addTabs([tab(betaPath)])
            let tabB = try #require(group.tabs.first { $0 !== tabA })
            tabB.servicesOverride = rig.services
            let alphaKey = try #require(tabA.shownFolderPath)

            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)

            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle.seekToEndOfFile()
            handle.write(Data(repeating: 0x33, count: 128))
            try handle.close()

            // Reveal Tab A with startup delayed (`holdsStarts = true`): A's watch is starting, not yet live.
            rig.holdsStarts = true
            rig.forgotten.removeAll()
            visible = true
            rig.windows.groupVisibilityChanged(group)
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.pendingStarts.count == 1)
            let staleGen1Start = rig.pendingStarts.removeFirst().start

            // Switch to Tab B BEFORE Tab A's gen-1 stream finishes starting!
            group.select(tabB)
            let tabBLoaded = await waitUntil { tabB.workspace.isReady }
            #expect(tabBLoaded)
            rig.windows.syncWatches(for: group)

            // Stale gen-1 `onStart` arriving late is ignored and does NOT clear Tab A's obligation!
            staleGen1Start()
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))

            // Return to Tab A: its gen-2 stream starts WITH `reconcileOnStart: true` and reconciles on `onStart`!
            group.select(tabA)
            rig.windows.syncWatches(for: group)
            #expect(rig.fireNextStart(for: (tabA.shownFolderPath?.string ?? "")))
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == alphaKey && $0.changed == [] })
            #expect(!rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))
            let updated = await waitUntil {
                tabA.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 128
            }
            #expect(updated)
        }

        @Test func testRigDeallocatesCleanlyWithoutRetainCycle() async throws {
            weak var weakRig: WatchIntegrationRig?
            do {
                let rig = try WatchIntegrationRig()
                weakRig = rig
                _ = try await rig.openWindow(at: rig.folder.appending("Alpha").path)
                rig.close()
            }
            #expect(weakRig == nil)
        }

        @Test func unifiedTrashIsExemptFromPausingWhenWindowIsHidden() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let trashPath = rig.folder.appending(".Trash").path
            let (group, tab) = try await rig.openWindow(at: trashPath)
            let trashKey = try #require(tab.shownFolderPath)
            #expect(rig.activeWatches[trashKey] == 1)

            rig.windows.isGroupVisibleForWatching = { _ in false }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            // Unified Trash stays watched while paused.
            #expect(rig.activeWatches[trashKey] == 1)
        }

        @Test func twoWindowsPauseIndependentlyAndClosingSplitPaneCleansUpPendingReconciliation() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let (groupA, tabA) = try await rig.openWindow(at: alphaPath)
            let (groupB, tabB) = try await rig.openWindow(at: betaPath)

            // Open a second pane in groupA, then pause groupA only.
            tabA.toggleTwoPanes()
            let secondLoaded = await waitUntil { tabA.panes.count == 2 && tabA.panes[1].loaded }
            try #require(secondLoaded)
            let secondWatchID = tabA.panes[1].watchID

            let alphaKey = try #require(tabA.activePane.shownFolderPath)
            let betaKey = try #require(tabB.activePane.shownFolderPath)

            rig.windows.isGroupVisibleForWatching = { $0 === groupB }
            rig.windows.groupVisibilityChanged(groupA)
            rig.windows.groupVisibilityChanged(groupB)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)

            // Group A paused, Group B untouched.
            #expect(rig.activeWatches[alphaKey] == nil)
            #expect(rig.activeWatches[betaKey] == 1)
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(secondWatchID))

            // Close second pane while paused: its owed reconciliation is removed.
            tabA.toggleTwoPanes()
            #expect(!rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(secondWatchID))
        }

        @Test func resumeReconciliationRespectsFolderChangeGateHoldAndRunsOnceHoldReleases() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let initialSize = tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes ?? 0

            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)

            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle.seekToEndOfFile()
            handle.write(Data(repeating: 0x42, count: 256))
            try handle.close()

            // Hold folder changes (simulating an open dialog/sheet) while resuming.
            tab.holdFolderChanges(.dialog, true)
            visible = true
            rig.windows.groupVisibilityChanged(group)
            // Reload is queued in the gate, not applied yet while held.
            #expect(tab.pendingChange != nil)
            #expect(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize)

            // Releasing the hold drains the queued reconciliation and updates the file size.
            tab.holdFolderChanges(.dialog, false)
            let updated = await waitUntil {
                tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 256
            }
            #expect(updated)
        }

        @Test func hiddenTabSwitchKeepsBothUnwatchedUntilRevealAndReconcilesBothTabsOnReturn() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let (group, tabA) = try await rig.openWindow(at: alphaPath)
            group.addTabs([tab(betaPath)])
            let tabB = try #require(group.tabs.first { $0 !== tabA })
            tabB.servicesOverride = rig.services
            let alphaKey = try #require(tabA.shownFolderPath)

            // Pause while Tab A is selected.
            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))

            // Switch to Tab B while still hidden: both tabs remain unwatched.
            group.select(tabB)
            let tabBLoaded = await waitUntil { tabB.workspace.isReady }
            #expect(tabBLoaded)
            rig.windows.syncWatches(for: group)
            let betaKey = try #require(tabB.shownFolderPath)
            #expect(rig.activeWatches.isEmpty)
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabB.activePane.watchID))

            // Reveal window: Tab B starts watching and reconciles /Beta; Tab A still owes reconciliation for /Alpha.
            rig.forgotten.removeAll()
            visible = true
            rig.windows.groupVisibilityChanged(group)
            #expect(rig.activeWatches[betaKey] == 1)
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == betaKey && $0.changed == [] })
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))

            // Later switching back to Tab A consumes Tab A's owed reconciliation on /Alpha.
            rig.forgotten.removeAll()
            group.select(tabA)
            rig.windows.syncWatches(for: group)
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == alphaKey && $0.changed == [] })
        }

        @Test func infoPopOutOwnerRetargetingReevaluatesBothWindowGroups() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let (groupA, tabA) = try await rig.openWindow(at: alphaPath)
            let (groupB, tabB) = try await rig.openWindow(at: betaPath)

            let alphaKey = try #require(tabA.shownFolderPath)
            let betaKey = try #require(tabB.shownFolderPath)

            // Simulate both explorer windows covered, with only InfoPopOut visible and describing its selected owner.
            InfoPopOut.shared.follow(tabA)
            rig.windows.isGroupVisibleForWatching = { group in InfoPopOut.shared.owner === group.selected }
            rig.windows.groupVisibilityChanged(groupA)
            rig.windows.groupVisibilityChanged(groupB)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)

            // Group A stays active via InfoPopOut; Group B is paused.
            #expect(rig.activeWatches[alphaKey] == 1)
            #expect(rig.activeWatches[betaKey] == nil)

            // Retarget InfoPopOut to tabB: Group B immediately resumes, and Group A pauses after the grace period!
            InfoPopOut.shared.follow(tabB)
            #expect(rig.activeWatches[betaKey] == 1)
            #expect(rig.windows.watchVisibility.state(for: ObjectIdentifier(groupA)) == .pendingPause)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches[alphaKey] == nil)
            #expect(rig.activeWatches[betaKey] == 1)
            InfoPopOut.shared.ownerGone(tabB)
        }

        @Test func headlessDefaultVisibilityNeverPausesExistingWindowlessTests() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tab.shownFolderPath)

            // With `presentsWindows == false` and no custom override, visibility stays true even after notifications.
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds * 2)
            #expect(!rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))
            #expect(rig.activeWatches[alphaKey] == 1)
        }

        @Test func adoptingPausedTabIntoVisibleGroupResumesWatchAndReconciles() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let (sourceGroup, tabA) = try await rig.openWindow(at: alphaPath)
            sourceGroup.addTabs([tab(betaPath)])
            let tabB = try #require(sourceGroup.tabs.first { $0 !== tabA })
            tabB.servicesOverride = rig.services
            sourceGroup.select(tabB)
            let tabBLoaded = await waitUntil { tabB.workspace.isReady }
            #expect(tabBLoaded)
            let betaKey = try #require(tabB.shownFolderPath)

            // Pause the source group while Tab B is front so Tab B owes reconciliation.
            var pausedGroups: Set<ObjectIdentifier> = [ObjectIdentifier(sourceGroup)]
            rig.windows.isGroupVisibleForWatching = { !pausedGroups.contains(ObjectIdentifier($0)) }
            rig.windows.groupVisibilityChanged(sourceGroup)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)
            #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabB.activePane.watchID))

            // Dragging Tab B out into an adopted visible window starts its watch and reconciles it.
            rig.forgotten.removeAll()
            sourceGroup.replaceTabs([tabA])
            let adopted = try #require(rig.windows.adopt([tabB]))
            #expect(adopted.selected === tabB)
            #expect(rig.activeWatches[betaKey] == 1)
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == betaKey && $0.changed == [] })
            #expect(!rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabB.activePane.watchID))

            // Merging a group back into a paused group pauses its watch and cancels/cleans up the absorbed group.
            pausedGroups.insert(ObjectIdentifier(adopted))
            rig.windows.groupVisibilityChanged(adopted)
            #expect(rig.windows.watchVisibility.state(for: ObjectIdentifier(adopted)) == .pendingPause)
            sourceGroup.replaceTabs([tabA, tabB])
            adopted.finishAbsorbed()
            rig.windows.groupVisibilityChanged(sourceGroup)
            rig.windows.syncWatches(for: sourceGroup)
            #expect(rig.activeWatches.isEmpty)
            #expect(rig.windows.watchVisibility.state(for: ObjectIdentifier(adopted)) == .active)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.windows.watchVisibility.state(for: ObjectIdentifier(adopted)) == .active)
        }

        @Test func resumedWatchReconciliationSurvivesOverlappingFailedNavigation() async throws {
            // Case A: replacement watch confirms `onStart` while navigation to `/Beta` is in flight (`FolderChangeGate`
            // discards the pending refresh because `.anotherFolder` is opening), and `/Beta` then fails.
            do {
                let disk = GatedWatchFileSystem()
                let rig = try WatchIntegrationRig(fileSystem: disk)
                defer {
                    disk.releaseAll()
                    rig.close()
                }

                let alphaPath = rig.folder.appending("Alpha").path
                let betaPath = rig.folder.appending("Beta").path
                let notePath = rig.folder.appending("Alpha/note.txt").path
                let (group, tab) = try await rig.openWindow(at: alphaPath)
                let initialSize = try #require(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes)

                // Pause the window and make an in-place edit (directory mtime unchanged).
                var visible = false
                rig.windows.isGroupVisibleForWatching = { _ in visible }
                rig.windows.groupVisibilityChanged(group)
                rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
                #expect(rig.activeWatches.isEmpty)

                let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
                handle.seekToEndOfFile()
                handle.write(Data(repeating: 0x61, count: 256))
                try handle.close()

                // Return with delayed stream startup, start navigating to `/Beta` (held to fail), and fire `/Alpha`'s
                // `onStart` while `/Beta` is still navigating so the gate discards `/Alpha`'s initial refresh.
                rig.holdsStarts = true
                visible = true
                rig.windows.groupVisibilityChanged(group)

                disk.hold(betaPath, refuseOnRelease: true)
                tab.activePane.go(to: DiskPath(betaPath), cause: .command)
                let betaWaiting = await waitUntil { disk.isWaiting(on: betaPath) && tab.activePane.isNavigating }
                #expect(betaWaiting)

                #expect(rig.fireNextStart(for: (tab.activePane.shownFolderPath?.string ?? "")))
                #expect(!rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tab.activePane.watchID))

                // Fail `/Beta`: pane settles back on `/Alpha`, replays the mandatory reconciliation, shows +256 B, AND
                // preserves the failed-navigation read error banner so the user still sees why `/Beta` did not open.
                disk.release(betaPath)
                let updated = await waitUntil {
                    !tab.activePane.isNavigating
                        && tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 256
                }
                #expect(updated)
                #expect(tab.activePane.content.readError != nil)
            }

            // Case B: replacement watch fires `onStart` and starts `quietRead` first, then navigation to `/Beta` starts
            // before `quietRead` returns (causing `quietRead` to discard its snapshot), and `/Beta` then fails.
            do {
                let disk = GatedWatchFileSystem()
                let rig = try WatchIntegrationRig(fileSystem: disk)
                defer {
                    disk.releaseAll()
                    rig.close()
                }

                let alphaPath = rig.folder.appending("Alpha").path
                let betaPath = rig.folder.appending("Beta").path
                let notePath = rig.folder.appending("Alpha/note.txt").path
                let (group, tab) = try await rig.openWindow(at: alphaPath)
                let initialSize = try #require(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes)

                var visible = false
                rig.windows.isGroupVisibleForWatching = { _ in visible }
                rig.windows.groupVisibilityChanged(group)
                rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
                #expect(rig.activeWatches.isEmpty)

                let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
                handle.seekToEndOfFile()
                handle.write(Data(repeating: 0x62, count: 384))
                try handle.close()

                // Hold `/Alpha`'s quietRead, fire `onStart` so `quietRead` starts, then start held failing `/Beta`.
                disk.hold(alphaPath, refuseOnRelease: false)
                visible = true
                rig.windows.groupVisibilityChanged(group)
                let alphaWaiting = await waitUntil { disk.isWaiting(on: alphaPath) }
                #expect(alphaWaiting)

                disk.hold(betaPath, refuseOnRelease: true)
                tab.activePane.go(to: DiskPath(betaPath), cause: .command)
                let betaWaiting = await waitUntil { disk.isWaiting(on: betaPath) && tab.activePane.isNavigating }
                #expect(betaWaiting)

                // Let `quietRead` finish and wait until the folder-change gate fully drains to idle WHILE `/Beta` is still
                // held, proving deterministically that `quietRead` discarded its snapshot due to `isNavigating`.
                disk.release(alphaPath)
                let quietDiscarded = await waitUntil { tab.activePane.folderChangeGateIsIdle }
                #expect(quietDiscarded)
                #expect(tab.activePane.isNavigating)
                #expect(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize)

                // Now fail `/Beta`: settling back on `/Alpha` retries reconciliation and displays +384 B.
                disk.release(betaPath)
                let updated = await waitUntil {
                    !tab.activePane.isNavigating
                        && tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 384
                }
                #expect(updated)
                #expect(tab.activePane.content.readError != nil)
            }

            // Case C: a change naming only another file, queued behind a hold while `/Beta` fails, is a read of the folder
            // too: it compares every item with what is shown, so it answers the read the watch owed, and no other follows.
            do {
                let disk = GatedWatchFileSystem()
                let rig = try WatchIntegrationRig(fileSystem: disk)
                defer {
                    disk.releaseAll()
                    rig.close()
                }

                let alphaPath = rig.folder.appending("Alpha").path
                let betaPath = rig.folder.appending("Beta").path
                let notePath = rig.folder.appending("Alpha/note.txt").path
                let otherPath = rig.folder.appending("Alpha/other.txt").path
                try "other".write(to: URL(fileURLWithPath: otherPath), atomically: true, encoding: .utf8)

                let (group, tab) = try await rig.openWindow(at: alphaPath)
                let initialSize = try #require(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes)

                // Pause, then grow `note.txt` in place.
                var visible = false
                rig.windows.isGroupVisibleForWatching = { _ in visible }
                rig.windows.groupVisibilityChanged(group)
                rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
                #expect(rig.activeWatches.isEmpty)
                let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
                handle.seekToEndOfFile()
                handle.write(Data(repeating: 0x63, count: 64))
                try handle.close()

                // Resume with delayed start, overlap held failing `/Beta`, and fire `/Alpha`'s `onStart` (gate drops it).
                rig.holdsStarts = true
                visible = true
                rig.windows.groupVisibilityChanged(group)

                disk.hold(betaPath, refuseOnRelease: true)
                tab.activePane.go(to: DiskPath(betaPath), cause: .command)
                #expect(await waitUntil { disk.isWaiting(on: betaPath) && tab.activePane.isNavigating })
                #expect(rig.fireNextStart(for: (tab.activePane.shownFolderPath?.string ?? "")))
                #expect(tab.activePane.pendingWatchReconciliation != nil)

                // Hold the gate (a context menu, a dialog) and queue a change naming only `other.txt`.
                tab.activePane.holdFolderChanges(.dialog, true)
                tab.activePane.reload(changedPaths: [otherPath].map(DiskPath.init))

                // Fail `/Beta`: the change waiting for `/Alpha` will read it, so nothing more is asked for.
                disk.release(betaPath)
                #expect(await waitUntil { !tab.activePane.isNavigating })
                #expect(tab.activePane.pendingChange?.changedPaths == [DiskPath(otherPath)])

                // Release the hold: that read shows `note.txt` grown, and answers the read owed.
                let readsBefore = disk.reads(of: alphaPath)
                tab.activePane.holdFolderChanges(.dialog, false)
                #expect(
                    await waitUntil {
                        tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 64
                            && tab.activePane.folderChangeGateIsIdle
                    })
                #expect(tab.activePane.pendingWatchReconciliation == nil)
                await settle()
                #expect(disk.reads(of: alphaPath) - readsBefore == 1)
            }
        }

        /// The folder at `path` as a listing spells it.
        private func real(_ path: String) throws -> DiskPath { try NativeFileSystem().realpath(DiskPath(path)) }

        /// A rig on a disk whose reads the test holds, its window paused while `note.txt` grows in place, then shown again
        /// with its watch's start held: the window's pane owes a read of `/Alpha` once that start is let go.
        private func pausedAndGrown(by bytes: Int) async throws -> (
            rig: WatchIntegrationRig, disk: GatedWatchFileSystem, tab: MainWindowController, initialSize: Int64
        ) {
            let disk = GatedWatchFileSystem()
            let rig = try WatchIntegrationRig(fileSystem: disk)
            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (group, tab) = try await rig.openWindow(at: alphaPath)
            let initialSize = try #require(tab.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes)
            var visible = false
            rig.windows.isGroupVisibleForWatching = { _ in visible }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches.isEmpty)
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle.seekToEndOfFile()
            handle.write(Data(repeating: 0x64, count: bytes))
            try handle.close()
            rig.holdsStarts = true
            visible = true
            rig.windows.groupVisibilityChanged(group)
            return (rig, disk, tab, initialSize)
        }

        // The read owed is answered by a navigation that goes elsewhere: the pane no longer shows the folder.
        @Test func aNavigationElsewhereEndsTheReadOwed() async throws {
            let (rig, disk, tab, _) = try await pausedAndGrown(by: 32)
            defer {
                disk.releaseAll()
                rig.close()
            }
            let pane = tab.activePane
            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            disk.hold(betaPath)
            pane.go(to: DiskPath(betaPath), cause: .command)
            #expect(await waitUntil { disk.isWaiting(on: betaPath) && pane.isNavigating })
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(try pane.pendingWatchReconciliation == real(alphaPath))
            let alphaReads = disk.reads(of: alphaPath)

            disk.release(betaPath)
            #expect(await waitUntil { !pane.isNavigating && pane.folderChangeGateIsIdle })
            #expect(try pane.shownFolderPath == real(betaPath))
            #expect(pane.pendingWatchReconciliation == nil)
            await settle()
            #expect(disk.reads(of: alphaPath) == alphaReads)
        }

        // Two navigations in a row, the second taking over from the first: the one that arrives ends the read owed, and
        // the folder left isn't read again.
        @Test func twoNavigationsInARowEndTheReadOwed() async throws {
            let (rig, disk, tab, _) = try await pausedAndGrown(by: 32)
            defer {
                disk.releaseAll()
                rig.close()
            }
            let pane = tab.activePane
            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let gammaPath = rig.folder.appending("Gamma").path
            try FileManager.default.createDirectory(atPath: gammaPath, withIntermediateDirectories: true)
            disk.hold(betaPath, refuseOnRelease: true)
            pane.go(to: DiskPath(betaPath), cause: .command)
            #expect(await waitUntil { disk.isWaiting(on: betaPath) && pane.isNavigating })
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(pane.pendingWatchReconciliation != nil)
            let alphaReads = disk.reads(of: alphaPath)

            disk.hold(gammaPath)
            pane.go(to: DiskPath(gammaPath), cause: .command)
            #expect(await waitUntil { disk.isWaiting(on: gammaPath) })
            disk.release(betaPath)
            disk.release(gammaPath)
            #expect(await waitUntil { !pane.isNavigating && pane.folderChangeGateIsIdle })
            #expect(try pane.shownFolderPath == real(gammaPath))
            #expect(pane.pendingWatchReconciliation == nil)
            await settle()
            #expect(disk.reads(of: alphaPath) == alphaReads)
        }

        // Sent back to the folder it owes a read of while another is being opened, the pane reads it, which answers the
        // read owed: the edit made while paused shows, and the folder isn't read once more when the navigations settle.
        @Test func aNavigationBackToTheSameFolderAnswersTheReadOwed() async throws {
            let (rig, disk, tab, initialSize) = try await pausedAndGrown(by: 48)
            defer {
                disk.releaseAll()
                rig.close()
            }
            let pane = tab.activePane
            let alphaPath = rig.folder.appending("Alpha").path
            let betaPath = rig.folder.appending("Beta").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            disk.hold(betaPath)
            pane.go(to: DiskPath(betaPath), cause: .command)
            #expect(await waitUntil { disk.isWaiting(on: betaPath) && pane.isNavigating })
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(pane.pendingWatchReconciliation != nil)

            // Held, the gate keeps any read asked for waiting, where the test sees it.
            pane.holdFolderChanges(.dialog, true)
            pane.go(to: DiskPath(alphaPath), cause: .command)
            #expect(
                await waitUntil {
                    pane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 48
                        && pane.pendingWatchReconciliation == nil
                })
            disk.release(betaPath)
            #expect(await waitUntil { !pane.isNavigating })
            await settle()
            #expect(pane.pendingChange == nil)
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle })
        }

        // The read under way that answers the read owed ends it even though a change naming an item arrived meanwhile; a
        // change saying anything may have changed, waiting for the folder, keeps it owed until that full read is made.
        @Test func theReadThatAnswersEndsTheReadOwedThoughAChangeNamingAnItemArrived() async throws {
            let (rig, disk, tab, initialSize) = try await pausedAndGrown(by: 16)
            defer {
                disk.releaseAll()
                rig.close()
            }
            let pane = tab.activePane
            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let otherPath = rig.folder.appending("Alpha/other.txt").path

            // A change naming an item arrives while the read the watch asked for is under way.
            disk.hold(alphaPath)
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(await waitUntil { disk.isWaiting(on: alphaPath) })
            pane.reload(changedPaths: [otherPath].map(DiskPath.init))
            #expect(pane.pendingChange?.changedPaths == [DiskPath(otherPath)])
            pane.holdFolderChanges(.dialog, true)
            disk.release(alphaPath)
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 16 })
            #expect(await waitUntil { pane.pendingWatchReconciliation == nil })
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle })

            // Paused and back again, a full change arriving meanwhile keeps the read owed until it is read.
            let group = try #require(tab.group)
            rig.windows.isGroupVisibleForWatching = { _ in false }
            rig.windows.groupVisibilityChanged(group)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            rig.windows.isGroupVisibleForWatching = { _ in true }
            rig.windows.groupVisibilityChanged(group)
            disk.hold(alphaPath)
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(await waitUntil { disk.isWaiting(on: alphaPath) })
            pane.reload(changedPaths: nil)
            pane.holdFolderChanges(.dialog, true)
            let readsBefore = disk.reads(of: alphaPath)
            disk.release(alphaPath)
            #expect(await waitUntil { disk.reads(of: alphaPath) == readsBefore + 1 })
            await settle()
            #expect(pane.pendingChange?.changedPaths == nil)
            #expect(pane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 16)
            #expect(pane.pendingWatchReconciliation != nil)
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle && pane.pendingWatchReconciliation == nil })
        }

        // A read begun before the watch asked doesn't answer it: what changed between its start and the watch running
        // could be missed by it.
        @Test func aReadBegunBeforeTheWatchAskedDoesNotAnswerIt() async throws {
            let (rig, disk, tab, _) = try await pausedAndGrown(by: 8)
            defer {
                disk.releaseAll()
                rig.close()
            }
            let pane = tab.activePane
            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path

            disk.hold(alphaPath)
            pane.reload(changedPaths: [notePath].map(DiskPath.init))
            #expect(await waitUntil { disk.isWaiting(on: alphaPath) })
            #expect(rig.fireNextStart(for: (pane.shownFolderPath?.string ?? "")))
            #expect(pane.pendingWatchReconciliation != nil)
            // The watch's read waits behind the one under way; holding the gate keeps it waiting once that ends.
            pane.holdFolderChanges(.dialog, true)
            let readsBefore = disk.reads(of: alphaPath)
            disk.release(alphaPath)
            #expect(await waitUntil { disk.reads(of: alphaPath) == readsBefore + 1 && pane.pendingChange != nil })
            await settle()
            #expect(pane.pendingWatchReconciliation != nil)
            pane.holdFolderChanges(.dialog, false)
            #expect(await waitUntil { pane.folderChangeGateIsIdle && pane.pendingWatchReconciliation == nil })
        }

        @Test func pausingWatchEvictsSharedWarmCacheSoSecondWindowSeesInPlaceEdit() async throws {
            let rig = try WatchIntegrationRig()
            defer { rig.close() }

            let alphaPath = rig.folder.appending("Alpha").path
            let notePath = rig.folder.appending("Alpha/note.txt").path
            let (groupA, tabA) = try await rig.openWindow(at: alphaPath)
            let alphaKey = try #require(tabA.shownFolderPath)
            let initialSize = try #require(tabA.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes)
            #expect(rig.cache.sizes.directorySnapshots >= 1)

            // Pause Window A: stops watch AND evicts `/Alpha` from the shared warm ResponseCache.
            rig.forgotten.removeAll()
            rig.windows.isGroupVisibleForWatching = { $0 !== groupA }
            rig.windows.groupVisibilityChanged(groupA)
            rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
            #expect(rig.activeWatches[alphaKey] == nil)
            #expect(rig.forgotten.contains { DiskPath($0.path.string) == alphaKey && $0.changed == nil })

            // Edit `note.txt` in-place (parent directory mtime unchanged) within the 3 s cache TTL.
            let mtimeBefore = FolderModifiedTime.read(DiskPath(alphaPath), alsoListing: [], NativeFileSystem())
            let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
            handle.seekToEndOfFile()
            handle.write(Data(repeating: 0x63, count: 512))
            try handle.close()
            let mtimeAfter = FolderModifiedTime.read(DiskPath(alphaPath), alsoListing: [], NativeFileSystem())
            #expect(mtimeBefore == mtimeAfter)

            // Window B opens `/Alpha` right away and sees the fresh size instead of A's stale cached snapshot.
            let (_, tabB) = try await rig.openWindow(at: alphaPath)
            #expect(tabB.activePane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == initialSize + 512)
        }
    }
}
