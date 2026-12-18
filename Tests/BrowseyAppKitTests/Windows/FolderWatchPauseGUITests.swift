// A window on screen pauses its folder's watch once it has been minimized past the grace period, and restored it
// resumes and reads its folder once, lightly
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// The disk as it is, with the listings of each folder counted.
private final class ListingsCounted: ExplorerFileSystem, @unchecked Sendable {
    private let real = NativeFileSystem()
    private let lock = NSLock()
    private var counts: [DiskPath: Int] = [:]

    func listings(of path: String) -> Int {
        let key = (try? real.realpath(DiskPath(path))) ?? DiskPath(path)
        return lock.withLock { counts[key] ?? 0 }
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        let key = (try? real.realpath(path)) ?? path
        lock.withLock { counts[key, default: 0] += 1 }
        return try real.readDirectory(path)
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(path) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try real.realpath(path) }
}

/// Puts a window on screen and minimizes it: only with BROWSEY_GUI_TESTS=1. Nothing takes the keyboard: the window is
/// shown without the app coming to the front, and no event is made.
@MainActor
@Suite(.serialized, .holdsMainLoop, .enabled(if: ProcessInfo.processInfo.environment["BROWSEY_GUI_TESTS"] == "1"))
struct FolderWatchPauseGUITests {
    @Test func aMinimizedWindowPausesItsWatchAndRestoredReadsItsFolderOnceLightly() async throws {
        let harness = try ExplorerHarness(onScreen: true)
        let disk = ListingsCounted()
        let directoryService = DirectoryService(fileSystem: disk)
        harness.services = ExplorerServices(
            directoryService: directoryService, iconStore: TestServices.icons, clipboard: harness.windows.clipboard,
            preferences: harness.channel)
        let windows = harness.windows
        var changes: [FolderChange] = []
        // The app's watches: FSEvents streams, the folder's time by `stat`, and the listings let go of in the cache the
        // window reads through.
        windows.folderWatches = FolderWatches(
            .app(cache: directoryService.cache) { [weak windows] windowID, change in
                changes.append(change)
                windows?.folderChanged(windowID: windowID, change)
            })
        // Whether a window can be seen is the system's to say, by its occlusion, and other apps' windows on this Mac
        // can cover the test's at any moment: here it is seen while it is on screen and not minimized.
        windows.isGroupVisibleForWatching = { group in
            group.selected?.window.map { $0.isVisible && !$0.isMiniaturized } ?? false
        }
        let alpha = harness.folder.appending("Alpha")
        let note = alpha.appendingPathComponent("note.txt")
        try "note".write(to: note, atomically: true, encoding: .utf8)
        let tab = try await harness.open(alpha.path)
        let pane = tab.activePane
        let group = try #require(tab.group)
        let groupID = ObjectIdentifier(group)
        let window = try #require(tab.window)
        let notePath = try #require(pane.content.listed.first { $0.name == "note.txt" }?.path.string)
        #expect(await waitUntil { windows.folderWatches?.watchedPaths[pane.watchID] != nil })
        #expect(await waitUntil { pane.folderChangeGateIsIdle })

        // Minimized, the window waits out the grace period before its watch stops.
        window.miniaturize(nil)
        #expect(await waitUntil { windows.watchVisibility.state(for: groupID) != .active })
        let waitBegan = ContinuousClock.now
        #expect(windows.folderWatches?.watchedPaths[pane.watchID] != nil)
        #expect(await waitUntil { windows.watchVisibility.isPaused(groupID) })
        #expect(ContinuousClock.now - waitBegan >= .milliseconds(WindowWatchVisibility.pauseDelayMilliseconds * 0.9))
        #expect(windows.folderWatches?.watchedPaths[pane.watchID] == nil)

        // A file grows in place while nothing watches: the folder's own time stays as it was.
        let handle = try FileHandle(forWritingTo: note)
        handle.seekToEndOfFile()
        handle.write(Data(repeating: 0x2A, count: 300))
        try handle.close()

        // Restored, the watch runs again, and the folder is read once, naming nothing as changed: it is compared with
        // what is shown, and the file's new size shows.
        changes = []
        let listingsBefore = disk.listings(of: alpha.path)
        group.restore()
        #expect(await waitUntil { !windows.watchVisibility.isPaused(groupID) })
        #expect(await waitUntil { windows.folderWatches?.watchedPaths[pane.watchID] != nil })
        #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notePath))?.sizeBytes == 304 })
        #expect(await waitUntil { pane.folderChangeGateIsIdle })
        try await Task.sleep(for: .milliseconds(500))
        #expect(changes.map(\.changedPaths) == [[]])
        #expect(disk.listings(of: alpha.path) == listingsBefore + 1)
        #expect(pane.pendingWatchReconciliation == nil)

        await harness.close()
    }
}
