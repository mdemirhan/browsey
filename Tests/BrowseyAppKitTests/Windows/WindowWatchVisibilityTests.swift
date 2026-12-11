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
    var forgotten: [(path: String, changed: [String]?)] = []

    init() throws {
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
        windows.home = folder.path
        self.windows = windows

        let directoryService = DirectoryService(cache: cache)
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
                let key = DiskPath(path)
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
        windows.openWindowOnFolder(path)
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

@MainActor
@Suite(.serialized) struct WindowWatchVisibilityIntegrationTests {
    @Test func inPlaceFileEditWhilePausedIsPickedUpAfterDelayedStreamStartEvenWithWarmCache() async throws {
        let rig = try WatchIntegrationRig()
        defer { rig.close() }

        let alphaPath = rig.folder.appending("Alpha").path
        let notePath = rig.folder.appending("Alpha/note.txt").path
        let (group, tab) = try await rig.openWindow(at: alphaPath)
        let alphaKey = DiskPath(tab.shownFolderPath)

        // Confirm watching initially and snapshot warm in ResponseCache.
        #expect(rig.activeWatches[alphaKey] == 1)
        #expect(rig.cache.sizes.directorySnapshots >= 1)
        let initialSize = tab.activePane.content.listedEntry(at: notePath)?.sizeBytes

        // Hide the window past the grace period: watch stops.
        var visible = false
        rig.windows.isGroupVisibleForWatching = { _ in visible }
        rig.windows.groupVisibilityChanged(group)
        rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
        #expect(rig.activeWatches[alphaKey] == nil)
        #expect(rig.windows.watchVisibility.isPaused(ObjectIdentifier(group)))

        // Edit existing direct-child file in-place (parent directory mtime stays identical!).
        let mtimeBefore = FolderModifiedTime.read(alphaPath, alsoListing: [], NativeFileSystem())
        let handle = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
        handle.seekToEndOfFile()
        handle.write(Data(repeating: 0x5A, count: 512))
        try handle.close()
        let mtimeAfter = FolderModifiedTime.read(alphaPath, alsoListing: [], NativeFileSystem())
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
        #expect(rig.fireNextStart(for: tab.shownFolderPath))
        #expect(rig.forgotten.contains { DiskPath($0.path) == alphaKey && $0.changed == nil })
        let updated = await waitUntil {
            tab.activePane.content.listedEntry(at: notePath)?.sizeBytes == (initialSize ?? 0) + 512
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
        let alphaKey = DiskPath(tab.shownFolderPath)

        // Pause the window.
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
        let initialSize = tab.activePane.content.listedEntry(at: notePath)?.sizeBytes ?? 0
        tab.toggleTwoPanes()
        #expect(tab.panes.count == 2)
        let secondPane = tab.panes[1]
        let expectedBeta = try NativeFileSystem().realpath(betaPath)
        secondPane.go(to: betaPath, cause: .command)
        let secondLoaded = await waitUntil {
            DiskPath(secondPane.shownFolderPath) == DiskPath(expectedBeta) && !secondPane.isNavigating
        }
        #expect(secondLoaded)

        let alphaKey = DiskPath(tab.activePane.shownFolderPath)
        let betaKey = DiskPath(secondPane.shownFolderPath)
        #expect(rig.activeWatches[alphaKey] == 1)
        #expect(rig.activeWatches[betaKey] == 1)

        // Pause both panes.
        rig.windows.isGroupVisibleForWatching = { _ in false }
        rig.windows.groupVisibilityChanged(group)
        rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
        #expect(rig.activeWatches.isEmpty)

        // Edit #1 while paused (+128 bytes): used to prove the immediate manual refresh read actually completed.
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
            tab.activePane.content.listedEntry(at: notePath)?.sizeBytes == initialSize + 128
        }
        #expect(sawFirstEdit)

        // Edit #2 (+256 bytes, total +384) lands in-place while `onStart` is STILL held.
        let handle2 = try FileHandle(forWritingTo: URL(fileURLWithPath: notePath))
        handle2.seekToEndOfFile()
        handle2.write(Data(repeating: 0x4D, count: 256))
        try handle2.close()

        // Releasing both streams' `onStart` reconciles both panes and picks up Edit #2.
        #expect(rig.fireNextStart(for: tab.activePane.shownFolderPath))
        #expect(rig.fireNextStart(for: secondPane.shownFolderPath))
        #expect(rig.forgotten.contains { DiskPath($0.path) == alphaKey && $0.changed == nil })
        #expect(rig.forgotten.contains { DiskPath($0.path) == betaKey && $0.changed == nil })
        let updated = await waitUntil {
            tab.activePane.content.listedEntry(at: notePath)?.sizeBytes == initialSize + 384
        }
        #expect(updated)
    }

    @Test func tabSwitchDuringDelayedStartupPreservesReconciliationObligationAcrossGenerations() async throws {
        let rig = try WatchIntegrationRig()
        defer { rig.close() }

        let alphaPath = rig.folder.appending("Alpha").path
        let betaPath = rig.folder.appending("Beta").path
        let notePath = rig.folder.appending("Alpha/note.txt").path
        let (group, tabA) = try await rig.openWindow(at: alphaPath)
        let initialSize = tabA.activePane.content.listedEntry(at: notePath)?.sizeBytes ?? 0
        group.addTabs([tab(betaPath)])
        let tabB = try #require(group.tabs.first { $0 !== tabA })
        tabB.servicesOverride = rig.services
        let alphaKey = DiskPath(tabA.shownFolderPath)

        // Pause Tab A.
        var visible = false
        rig.windows.isGroupVisibleForWatching = { _ in visible }
        rig.windows.groupVisibilityChanged(group)
        rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)
        #expect(rig.activeWatches.isEmpty)

        // Edit file in-place while paused.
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
        #expect(rig.fireNextStart(for: tabA.shownFolderPath))
        #expect(rig.forgotten.contains { DiskPath($0.path) == alphaKey && $0.changed == nil })
        #expect(!rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))
        let updated = await waitUntil {
            tabA.activePane.content.listedEntry(at: notePath)?.sizeBytes == initialSize + 128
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
        let trashKey = DiskPath(tab.shownFolderPath)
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
        #expect(secondLoaded)
        let secondWatchID = tabA.panes[1].watchID

        let alphaKey = DiskPath(tabA.activePane.shownFolderPath)
        let betaKey = DiskPath(tabB.activePane.shownFolderPath)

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
        let initialSize = tab.activePane.content.listedEntry(at: notePath)?.sizeBytes ?? 0

        // Pause window.
        var visible = false
        rig.windows.isGroupVisibleForWatching = { _ in visible }
        rig.windows.groupVisibilityChanged(group)
        rig.scheduler.advance(by: WindowWatchVisibility.pauseDelayMilliseconds)

        // In-place edit while paused.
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
        #expect(tab.activePane.content.listedEntry(at: notePath)?.sizeBytes == initialSize)

        // Releasing the hold drains the queued reconciliation and updates the file size.
        tab.holdFolderChanges(.dialog, false)
        let updated = await waitUntil {
            tab.activePane.content.listedEntry(at: notePath)?.sizeBytes == initialSize + 256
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
        let alphaKey = DiskPath(tabA.shownFolderPath)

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
        let betaKey = DiskPath(tabB.shownFolderPath)
        #expect(rig.activeWatches.isEmpty)
        #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))
        #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabB.activePane.watchID))

        // Reveal window: Tab B starts watching and reconciles /Beta; Tab A still owes reconciliation for /Alpha.
        rig.forgotten.removeAll()
        visible = true
        rig.windows.groupVisibilityChanged(group)
        #expect(rig.activeWatches[betaKey] == 1)
        #expect(rig.forgotten.contains { DiskPath($0.path) == betaKey && $0.changed == nil })
        #expect(rig.windows.watchVisibility.pendingReconciliationWatchIDs.contains(tabA.activePane.watchID))

        // Later switching back to Tab A consumes Tab A's owed reconciliation on /Alpha.
        rig.forgotten.removeAll()
        group.select(tabA)
        rig.windows.syncWatches(for: group)
        #expect(rig.activeWatches[alphaKey] == 1)
        #expect(rig.forgotten.contains { DiskPath($0.path) == alphaKey && $0.changed == nil })
    }

    @Test func infoPopOutOwnerRetargetingReevaluatesBothWindowGroups() async throws {
        let rig = try WatchIntegrationRig()
        defer { rig.close() }

        let alphaPath = rig.folder.appending("Alpha").path
        let betaPath = rig.folder.appending("Beta").path
        let (groupA, tabA) = try await rig.openWindow(at: alphaPath)
        let (groupB, tabB) = try await rig.openWindow(at: betaPath)

        let alphaKey = DiskPath(tabA.shownFolderPath)
        let betaKey = DiskPath(tabB.shownFolderPath)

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
        let alphaKey = DiskPath(tab.shownFolderPath)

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
        let betaKey = DiskPath(tabB.shownFolderPath)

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
        #expect(rig.forgotten.contains { DiskPath($0.path) == betaKey && $0.changed == nil })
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
}
