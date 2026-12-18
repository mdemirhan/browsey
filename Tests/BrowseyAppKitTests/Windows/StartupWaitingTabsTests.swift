// The waiting tabs of every window a launch brings back looked at once, so a share that stopped answering holds the
// launch for one wait, not one for each window
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct StartupWaitingTabsTests {
        private func tab(_ path: String) -> OpenTabPreference {
            OpenTabPreference(
                path: DiskPath(path), treeRootPath: DiskPath(path), favoritePath: nil, viewMode: .list,
                searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
                locationsExpanded: true)
        }

        // Three windows each with a tab in front and two waiting: the waiting folders are looked at in one call, before
        // any window opens, each once however many windows wait on it, and each window keeps the waiting tabs that
        // answer, dropping the one gone.
        @Test func aLaunchLooksAtEveryWindowsWaitingTabsOnce() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-waiting")
            defer { folder.remove() }
            _ = NSApplication.shared
            TestServices.install()
            let store = AppStateStore(
                filePath: DiskPath(folder.appending("app-state.json").path), defaultTheme: .light,
                timer: HeldStateTimer())
            store.update { $0.restoreSessionOnStartup = true }
            let sub = folder.appending("Sub").path
            for index in 0..<3 {
                let session = store.createWindowSession {
                    $0.openTabs = [tab(folder.path), tab(sub), tab("/Volumes/Stalled-\(index)/gone")]
                    $0.activeTabIndex = 0
                }
                store.addExplorerWindow(
                    id: "window-\(index)", bounds: StoredWindowState(width: 900, height: 600, maximized: false),
                    session: session)
            }
            let quit = QuitCoordinator()
            let windows = ExplorerWindows(store: store, quit: quit)
            windows.presentsWindows = false
            windows.home = DiskPath(folder.path)
            var asked: [[String]] = []
            windows.keepsWaitingTabs = { paths in
                asked.append(paths.map(\.string))
                return paths.map { !$0.string.hasSuffix("/gone") }
            }
            let app = NativeApp(store: store, quit: quit, windows: windows)

            windows.openStartupWindows(folder: nil)

            #expect(asked.count == 1)
            #expect(asked.first?.sorted() == ([sub] + (0..<3).map { "/Volumes/Stalled-\($0)/gone" }).sorted())
            // Each window's tab in front and its waiting tab that answers, in order; the gone ones are dropped.
            #expect(windows.allTabs.count == 6)
            let groups = windows.allTabs.compactMap(\.group).reduce(into: [ExplorerTabGroup]()) { found, group in
                if !found.contains(where: { $0 === group }) { found.append(group) }
            }
            #expect(groups.count == 3)
            for group in groups {
                #expect(group.tabs.map { $0.folderPath } == [DiskPath(folder.path), DiskPath(sub)])
                #expect(group.selected === group.tabs.first)
            }
            await app.closeAll()
        }

        // A folder two windows wait on that answers no once is gone for both: one look, one answer, never a tab kept in
        // one window and dropped in the other for the same folder.
        @Test func aFolderWaitedOnInTwoWindowsHasOneAnswerForBoth() async throws {
            let folder = try NativeApp.folders(prefix: "browsey-waiting")
            defer { folder.remove() }
            _ = NSApplication.shared
            TestServices.install()
            let store = AppStateStore(
                filePath: DiskPath(folder.appending("app-state.json").path), defaultTheme: .light,
                timer: HeldStateTimer())
            store.update { $0.restoreSessionOnStartup = true }
            let shared = folder.appending("Shared").path
            for index in 0..<2 {
                let session = store.createWindowSession {
                    $0.openTabs = [tab(folder.path), tab(shared)]
                    $0.activeTabIndex = 0
                }
                store.addExplorerWindow(
                    id: "window-\(index)", bounds: StoredWindowState(width: 900, height: 600, maximized: false),
                    session: session)
            }
            let quit = QuitCoordinator()
            let windows = ExplorerWindows(store: store, quit: quit)
            windows.presentsWindows = false
            windows.home = DiskPath(folder.path)
            var asked: [DiskPath] = []
            // A share answering now and then: the first look says gone, any later one there.
            windows.keepsWaitingTabs = { paths in
                defer { asked += paths }
                return paths.map { path in asked.contains(path) }
            }
            let app = NativeApp(store: store, quit: quit, windows: windows)

            windows.openStartupWindows(folder: nil)

            #expect(asked == [DiskPath(shared)])
            #expect(windows.allTabs.count == 2)
            #expect(!windows.allTabs.contains { $0.folderPath == DiskPath(shared) })
            await app.closeAll()
        }
    }
}
