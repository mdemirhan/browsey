// Checks window views opened and saved, Tab View Options and Window View Options saving, and the Views window's tab
// views and window views, on the app's own windows, never shown
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Holds the listing of one folder, once read, until the test lets it go, as a slow disk would: a pane sent there is
/// on its way for as long as the test needs.
private final class HeldListing: ExplorerFileSystem, @unchecked Sendable {
    private let held: String
    private let real = NativeFileSystem()
    private let condition = NSCondition()
    private var isHeld = true
    private var reads = 0

    init(_ held: String) { self.held = held }

    /// How many reads of the folder held have begun.
    var readsOfHeld: Int { condition.withLock { reads } }

    func letGo() {
        condition.withLock {
            isHeld = false
            condition.broadcast()
        }
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        let path = path.string
        let records = try real.readDirectory(DiskPath(path))
        guard (try? real.realpath(DiskPath(path)))?.string == held else { return records }
        condition.withLock {
            reads += 1
            while isHeld { condition.wait() }
        }
        return records
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(path) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try real.realpath(path) }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct WindowViewTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            let path = name.isEmpty ? harness.folder.path : harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        private func opens(_ harness: ExplorerHarness, _ name: String) -> TabView {
            TabView(
                id: "tab-\(name)", name: "Open \(name)",
                keeps: TabViewKeeps(
                    pane: PaneKeeps(folder: DiskPath(real(harness, name)), view: FolderViewKeeps(view: .details)))
            )
        }

        // MARK: Opening

        @Test func aSlotPastTheEndOpensNothingAndOneInItOpensItsWindowViewsTabs() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let alpha = opens(harness, "Alpha")
            let beta = opens(harness, "Beta")
            tab.updatePreferences {
                $0.tabViews = [alpha, beta]
                $0.windowViews = [
                    WindowView(id: "w1", name: "Work", tabs: [.tabView(alpha.id), .plain, .tabView(beta.id)])
                ]
            }
            harness.windows.openWindowView(slot: 1)
            harness.windows.openWindowView(slot: 4, inPlaceOf: tab)
            await settle()
            #expect(harness.windows.count == 1)

            harness.windows.openWindowView(slot: 0)
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            try #require(opened.tabs.count == 3)
            // The tab in front takes its tab view once its first folder is read.
            let front = try #require(opened.selected)
            #expect(await waitUntil { front.activePane.folderPath == DiskPath(real(harness, "Alpha")) })
            #expect(front.activePane.viewMode == .details)
            // A tab with no tab view opens where the window it was opened from is.
            #expect(opened.tabs[1].panes[0].folderPath == tab.activePane.folderPath)
            // The others take theirs as they are first shown.
            opened.select(opened.tabs[2])
            opened.tabs[2].ensureLoaded()
            #expect(await waitUntil { opened.tabs[2].activePane.folderPath == DiskPath(real(harness, "Beta")) })
        }

        // A tab kept as it is opens as it was: its folder, its view and its order, with no tab view.
        @Test func aTabKeptAsItIsOpensAsItWas() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let alpha = opens(harness, "Alpha")
            tab.updatePreferences { $0.tabViews = [alpha] }
            tab.applyTabView(id: alpha.id)
            #expect(await waitUntil { tab.activePane.folderPath == DiskPath(real(harness, "Alpha")) })
            tab.activePane.sort(by: .size)
            let kept = tab.asItIs
            tab.updatePreferences {
                $0.tabViews = []
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.own(kept), .plain])]
            }
            tab.go(to: DiskPath(harness.folder.path))
            #expect(await waitUntil { tab.activePane.folderPath == DiskPath(real(harness)) && !tab.isNavigating })
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            let front = try #require(opened.selected)
            #expect(await waitUntil { front.activePane.folderPath == DiskPath(real(harness, "Alpha")) })
            #expect(front.activePane.viewMode == .details && front.activePane.sortBy == .size)
            #expect(front.asItIs == kept)
            #expect(opened.tabs[1].panes[0].folderPath == tab.activePane.folderPath)
        }

        // A window view's tab not shown yet is saved, and edited, as it will be once shown, with what it waits to take:
        // not as the new tab it is until then.
        @Test func aTabNotShownYetIsSavedAsItWillBe() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let beta = TabViewKeeps(
                panes: 2, divider: .leftWidth(300), left: PaneKeeps(folder: DiskPath(real(harness, "Beta"))),
                right: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
            tab.updatePreferences {
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .own(beta)])]
            }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            let front = try #require(opened.selected)
            #expect(await waitUntil { front.loaded && !front.isNavigating })
            // Saved once the window is laid out and shown, as it is before anyone can save it.
            #expect(opened.tabs[1].keepsWaiting == beta)
            #expect(await waitUntil { front.workspace.paneColumnWidth > 0 })
            #expect(opened.tabs[1].panes[0].folderPath != DiskPath(real(harness, "Beta")))
            front.perform(.saveWindowView)
            let sheet = try #require(front.dialogs.lazy.compactMap { $0.panel as? WindowViewOptionsSheet }.first)
            #expect(sheet.draft.tabsNow[1].left?.folder == DiskPath(real(harness, "Beta")))
            #expect(sheet.draft.tabsNow[1].right?.folder == DiskPath(real(harness, "Alpha")))
            // Its divider kept as a width is measured in the window's panes, as the tab shown has them.
            let width = front.workspace.paneColumnWidth
            #expect(width > 0)
            #expect(
                sheet.draft.tabsNow[1].divider == .share(PaneSplit.share(leftWidth: 300, columnWidth: width)))
            #expect(sheet.draft.tabsNow[0].pane?.folder == front.activePane.folderPath)
            sheet.onCancel()
        }

        /// The window's tabs written as the state file has them at quit and read back as the next launch reads them.
        private func quitAndLaunch(_ tabs: [OpenTabPreference]) throws -> [OpenTabPreference] {
            var preferences = AppPreferences.defaults()
            preferences.openTabs = tabs
            let file = try AppState(preferences: preferences).fileNode()
            return try #require(AppStateReader.read(file, defaults: .defaults()).preferences).openTabs
        }

        /// The harness's folder watches, which watch nothing on disk: which pane watches which folder.
        private func fakeWatches(_ harness: ExplorerHarness) -> FolderWatches {
            let watches = FolderWatches(
                FolderWatches.Dependencies(
                    watchFolder: { _, _, _, _ in {} }, readModifiedTime: { _ in nil }, onFolderChanged: { _, _ in },
                    forgetCachedListings: { _, _ in }))
            harness.windows.folderWatches = watches
            return watches
        }

        /// What each of `tab`'s panes watches.
        private func watched(_ tab: MainWindowController, _ watches: FolderWatches) -> [String?] {
            tab.panes.map { watches.watchedPaths[$0.watchID].map { resolved($0.string) } }
        }

        /// `path` with its links resolved, as `real` gives a folder of the harness.
        private func resolved(_ path: String) -> String {
            guard let real = Darwin.realpath(path, nil) else { return path }
            defer { free(real) }
            return String(cString: real)
        }

        // A window view's tab not shown yet keeps what it waits to take through every quit and launch while it isn't
        // clicked, restored unread each time, whether it keeps settings of its own or a tab view's. Clicked at last,
        // after the fourth launch, it opens as kept and is the tab on screen as any tab is: its panes watch their
        // folders, and the tab it came in front of watches nothing, keeping what it shows for when it is back; each
        // the other way round when that one is clicked again. From then on it is saved as it is.
        @Test(arguments: [false, true])
        func aTabNotShownKeepsWhatItWaitsForThroughQuitsUntilItIsClicked(byTabView: Bool) async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(
                panes: 2, divider: .share(0.3),
                left: PaneKeeps(
                    folder: DiskPath(real(harness, "Beta")),
                    view: FolderViewKeeps(view: .details, sort: FolderViewSort(by: .size, direction: .desc))),
                right: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
            tab.updatePreferences {
                $0.tabViews = [TabView(id: "t", name: "Compare", keeps: kept)]
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, byTabView ? "t" : .own(kept)])]
            }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            #expect(opened.tabs[1].keepsWaiting == kept)
            var saved = opened.tabs.map(\.openTab)
            #expect(saved.map(\.keepsWaiting) == [nil, kept])
            // A new window started from the tab doesn't wait for it; Merge All Windows hands it over waiting.
            #expect(opened.tabs[1].activePaneTab.keepsWaiting == nil)
            #expect(opened.mergeAnswer.tabs.map(\.keepsWaiting) == [nil, kept])

            // Four quits and launches with the tab never clicked.
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            for _ in 1...4 {
                saved = try quitAndLaunch(saved)
                // Unread, as a launch brings back the tabs at the back.
                let restored = saved.map {
                    MainWindowController(
                        tab: StartupTabs.startupTab($0, homePath: DiskPath(home)), frame: nil, loadNow: false)
                }
                #expect(restored[1].keepsWaiting == kept && !restored[1].panes[0].loaded)
                #expect(restored[0].keepsWaiting == nil)
                saved = restored.map(\.openTab)
            }

            // The window brought back as a launch brings it back, its front tab shown and watching its folder, the
            // other unread and watching nothing.
            let watches = fakeWatches(harness)
            #expect(harness.windows.controller.openWindowFrom(nil, tabs: saved, activeTabIndex: 0))
            try #require(await waitUntil { harness.windows.count == 3 })
            let back = try #require(harness.windows.newestGroup)
            let first = back.tabs[0]
            let waiting = back.tabs[1]
            #expect(await waitUntil { first.loaded && !first.isNavigating })
            let firstFolder = resolved(first.activePane.folderPath.string)
            #expect(await waitUntil { self.watched(first, watches) == [firstFolder] })
            #expect(waiting.keepsWaiting == kept && !waiting.panes[0].loaded)
            #expect(watched(waiting, watches).allSatisfy { $0 == nil })

            // The first click: it reads its folder, takes what it waited for, and is the tab on screen.
            back.select(waiting)
            #expect(back.selected === waiting)
            #expect(
                await waitUntil {
                    waiting.panes.count == 2 && waiting.panes[0].folderPath == DiskPath(real(harness, "Beta"))
                        && waiting.panes[1].folderPath == DiskPath(real(harness, "Alpha"))
                        && waiting.panes.allSatisfy { !$0.isNavigating } && waiting.keepsWaiting == nil
                })
            #expect(waiting.panes[0].viewMode == .details && waiting.panes[0].sortBy == .size)
            #expect(waiting.panes[0].content.sortBy == .size && waiting.panes[0].sortDirection == .desc)
            #expect(abs(waiting.workspace.paneSplit - 0.3) < 0.01)
            #expect(waiting.panes.allSatisfy { $0.loaded })
            #expect(
                await waitUntil {
                    self.watched(waiting, watches) == [self.real(harness, "Beta"), self.real(harness, "Alpha")]
                })
            // The tab it came in front of watches nothing, and keeps what it shows.
            #expect(watched(first, watches) == [nil])
            #expect(first.loaded && resolved(first.activePane.folderPath.string) == firstFolder)
            // Clicked, it waits for nothing: the next quit saves it as it is, and so does the window's session.
            #expect(waiting.keepsWaiting == nil && waiting.openTab.keepsWaiting == nil)
            #expect(try quitAndLaunch(back.tabs.map(\.openTab)).map(\.keepsWaiting) == [nil, nil])
            #expect(
                await waitUntil {
                    harness.store.windowPreferences(back.recordID).openTabs.map(\.keepsWaiting) == [nil, nil]
                })

            // The first tab clicked again: it watches its folder, and the other watches nothing, still as kept.
            back.select(first)
            #expect(await waitUntil { self.watched(first, watches) == [firstFolder] })
            #expect(watched(waiting, watches) == [nil, nil])
            #expect(
                waiting.panes[0].folderPath == DiskPath(real(harness, "Beta")) && waiting.panes[0].viewMode == .details)
        }

        // A tab not shown yet, closed and reopened with Reopen Closed Tab, still waits, and takes what it waited for as
        // it is shown; a new tab started from it doesn't.
        @Test func aTabNotShownClosedAndReopenedStillWaits() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            tab.updatePreferences {
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .own(kept), .plain])]
            }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            let front = try #require(opened.selected)
            #expect(await waitUntil { front.loaded && !front.isNavigating })
            #expect(ExplorerTabs.newTab(from: opened.tabs[1].snapshot).keepsWaiting == nil)
            opened.closeTab(opened.tabs[1])
            #expect(await waitUntil { opened.tabs.count == 2 })
            opened.reopenClosedTab(from: front)
            #expect(await waitUntil { opened.tabs.count == 3 })
            let reopened = try #require(opened.selected)
            #expect(reopened !== front)
            #expect(reopened.keepsWaiting == kept)
            #expect(
                await waitUntil {
                    reopened.activePane.folderPath == DiskPath(real(harness, "Beta")) && !reopened.isNavigating
                })
            #expect(reopened.keepsWaiting == nil)
        }

        // A folder a tab not shown yet waits for, gone by the next launch, opens the nearest folder above it when the
        // tab is first clicked.
        @Test func aFolderATabWaitsForGoneByTheNextLaunchOpensTheNearestAbove() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let gone = real(harness, "Beta") + "/Gone since"
            var front = tab.openTab
            front.keepsWaiting = nil
            var waiting = front
            waiting.keepsWaiting = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(gone)))
            #expect(harness.windows.controller.openWindowFrom(nil, tabs: [front, waiting], activeTabIndex: 0))
            try #require(await waitUntil { harness.windows.count == 2 })
            let back = try #require(harness.windows.newestGroup)
            let restored = back.tabs[1]
            #expect(restored.keepsWaiting != nil && !restored.panes[0].loaded)
            back.select(restored)
            #expect(
                await waitUntil {
                    restored.activePane.folderPath == DiskPath(real(harness, "Beta")) && !restored.isNavigating
                })
            #expect(restored.keepsWaiting == nil)
        }

        // A window view opened from a window whose folder is gone opens all its tabs, at Home, each taking its own:
        // none is let go for the folder they would have started on.
        @Test func aWindowViewOpenedFromAGoneFolderOpensEveryTab() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            _ = fakeWatches(harness)
            let doomed = harness.folder.appending("Doomed")
            try FileManager.default.createDirectory(at: doomed, withIntermediateDirectories: false)
            tab.go(to: DiskPath(doomed.path))
            #expect(
                await waitUntil {
                    tab.activePane.folderPath == DiskPath(self.real(harness, "Doomed")) && !tab.isNavigating
                })
            try FileManager.default.removeItem(at: doomed)
            let alpha = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
            let beta = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            tab.updatePreferences {
                $0.windowViews = [
                    WindowView(id: "w1", name: "Work", tabs: [.own(alpha), .own(beta), .plain], frontTab: 1)
                ]
            }
            harness.windows.openWindowView(id: "w1", inPlaceOf: nil)
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            try #require(opened.tabs.count == 3)
            // The tab in front takes its own once its first folder is read; the others wait for theirs.
            #expect(opened.tabs[0].keepsWaiting == alpha && opened.tabs[2].keepsWaiting == nil)
            let front = try #require(opened.selected)
            #expect(front === opened.tabs[1])
            #expect(
                await waitUntil {
                    front.activePane.folderPath == DiskPath(self.real(harness, "Beta")) && !front.isNavigating
                })
            #expect(opened.tabs[2].panes[0].folderPath == harness.windows.home)
        }

        // A window view's tabs not shown yet are titled with the folders they open, not the one they start on: in the
        // window view's window and in the window brought back after a quit; each the same once clicked.
        @Test func aTabNotShownYetIsTitledWithTheFoldersItOpens() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let two = TabViewKeeps(
                panes: 2, left: PaneKeeps(folder: DiskPath(real(harness, "Beta"))),
                right: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
            let one = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Gamma"))))
            tab.updatePreferences {
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .own(two), .own(one)])]
            }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            let start = NodePath.basename(tab.activePane.folderPath.string)
            let titles = [start, "Beta | Alpha", "Gamma"]
            func shown(_ group: ExplorerTabGroup) -> [String] { group.tabs.map { $0.window?.tab.title ?? "" } }
            try #require(await waitUntil { shown(opened) == titles }, "\(shown(opened))")
            #expect(opened.tabs[2].tabDescription.label == "Gamma")

            #expect(harness.windows.controller.openWindowFrom(nil, tabs: opened.tabs.map(\.openTab), activeTabIndex: 0))
            try #require(await waitUntil { harness.windows.count == 3 })
            let back = try #require(harness.windows.newestGroup)
            try #require(await waitUntil { shown(back) == titles }, "\(shown(back))")
            back.select(back.tabs[1])
            #expect(await waitUntil { back.tabs[1].panes.count == 2 && !back.tabs[1].isNavigating })
            #expect(await waitUntil { shown(back) == titles }, "\(shown(back))")
        }

        // Clicked for the first time, a tab not shown yet keeps the title of the folders it opens while it reads the one
        // it started on and goes on to them: it never says the folder it started on, with one pane or two.
        @Test(arguments: [false, true])
        func aTabClickedTheFirstTimeKeepsItsTitleOnTheWayToItsFolders(twoPanes: Bool) async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept =
                twoPanes
                ? TabViewKeeps(
                    panes: 2, left: PaneKeeps(folder: DiskPath(real(harness, "Beta"))),
                    right: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
                : TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            let title = twoPanes ? "Beta | Alpha" : "Beta"
            var front = tab.openTab
            front.keepsWaiting = nil
            var waiting = front
            waiting.keepsWaiting = kept
            #expect(harness.windows.controller.openWindowFrom(nil, tabs: [front, waiting], activeTabIndex: 0))
            try #require(await waitUntil { harness.windows.count == 2 })
            let back = try #require(harness.windows.newestGroup)
            let restored = back.tabs[1]
            func titleNow() -> String {
                back.refreshTitles()
                return restored.window?.tab.title ?? ""
            }
            #expect(titleNow() == title)
            // Right after the tab has taken what it waited for, its panes on their way.
            var onTheWay: String?
            restored.panes[0].whenFirstReadFinished { _ in onTheWay = titleNow() }
            back.select(restored)
            #expect(await waitUntil { onTheWay != nil })
            #expect(onTheWay == title)
            #expect(
                await waitUntil {
                    restored.panes[0].folderPath == DiskPath(self.real(harness, "Beta")) && !restored.isNavigating
                        && restored.keepsWaiting == nil
                })
            #expect(titleNow() == title)
            #expect(
                harness.store.windowPreferences(back.recordID).openTabs.map { $0.keepsWaiting == nil } == [true, true])
        }

        /// A window brought back with a tab in front and one not shown yet waiting for `kept`: the window and that tab.
        private func restoredWaiting(
            _ harness: ExplorerHarness, _ tab: MainWindowController, _ kept: TabViewKeeps
        ) async throws -> (group: ExplorerTabGroup, tab: MainWindowController) {
            var front = tab.openTab
            front.keepsWaiting = nil
            var waiting = front
            waiting.keepsWaiting = kept
            let before = harness.windows.count
            #expect(harness.windows.controller.openWindowFrom(nil, tabs: [front, waiting], activeTabIndex: 0))
            try #require(await waitUntil { harness.windows.count == before + 1 })
            let group = try #require(harness.windows.newestGroup)
            return (group, group.tabs[1])
        }

        /// `restored`'s title as the tab bar shows it now, as the app left it.
        private func title(of restored: MainWindowController, in group: ExplorerTabGroup) -> String {
            restored.window?.tab.title ?? ""
        }

        /// `tab` reads its folders through `files`.
        private func reading(_ files: HeldListing, _ tab: MainWindowController, _ harness: ExplorerHarness) {
            tab.servicesOverride = ExplorerServices(
                directoryService: DirectoryService(fileSystem: files), iconStore: TestServices.icons,
                clipboard: harness.windows.clipboard, preferences: harness.channel)
        }

        // Clicked the first time, a tab of two panes is titled with both folders it opens while the second is still on
        // its way, as the second pane its first read and the one it goes to begin together.
        @Test func aTabOfTwoPanesIsTitledWithBothFoldersWhileTheSecondIsOnItsWay() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(
                panes: 2, left: PaneKeeps(folder: DiskPath(real(harness, "Beta"))),
                right: PaneKeeps(folder: DiskPath(real(harness, "Alpha"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            let files = HeldListing(real(harness, "Alpha"))
            defer { files.letGo() }
            reading(files, restored, harness)
            #expect(await waitUntil { self.title(of: restored, in: group) == "Beta | Alpha" })
            group.select(restored)
            try #require(
                await waitUntil {
                    restored.panes.count == 2 && restored.panes[0].folderPath == DiskPath(self.real(harness, "Beta"))
                        && !restored.panes[0].isNavigating && files.readsOfHeld > 0
                })
            await settle()
            #expect(title(of: restored, in: group) == "Beta | Alpha")
            #expect((restored.panes[1].arrivingFolder?.string ?? "") == real(harness, "Alpha"))
            files.letGo()
            #expect(await waitUntil { restored.panes[1].folderPath == DiskPath(self.real(harness, "Alpha")) })
            #expect(await waitUntil { self.title(of: restored, in: group) == "Beta | Alpha" })
            #expect(restored.panes.allSatisfy { $0.arrivingFolder == nil })
        }

        // A tab whose Hidden Files the window view's tab sets otherwise is titled with the folder it opens while it is
        // on its way, though setting Hidden Files reads the folder it started on again first.
        @Test func aTabThatSetsHiddenFilesIsTitledWithItsFolderOnTheWay() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(
                panes: 1, includeHidden: !tab.includeHidden, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            let files = HeldListing(real(harness, "Beta"))
            defer { files.letGo() }
            reading(files, restored, harness)
            group.select(restored)
            #expect(await waitUntil { files.readsOfHeld > 0 && restored.includeHidden != tab.includeHidden })
            await settle()
            #expect(title(of: restored, in: group) == "Beta")
            // What the title is made of, not only what it shows now: any refresh while it is on its way reads it.
            #expect((restored.panes[0].arrivingFolder?.string ?? "") == real(harness, "Beta"))
            restored.group?.refreshTitles()
            #expect(title(of: restored, in: group) == "Beta")
            files.letGo()
            #expect(await waitUntil { restored.panes[0].folderPath == DiskPath(self.real(harness, "Beta")) })
            #expect(await waitUntil { self.title(of: restored, in: group) == "Beta" })
            #expect(restored.panes[0].arrivingFolder == nil)
        }

        // A click on a folder that can't be read, while the tab first shown is on its way to its own: the title leaves
        // the folder it was going to at once, though that read is still held.
        @Test func aClickOnAFolderThatCantBeReadOnTheWayLeavesTheTitleOfTheFolderLeft() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let locked = harness.folder.appending("Locked")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            let files = HeldListing(real(harness, "Beta"))
            defer { files.letGo() }
            reading(files, restored, harness)
            group.select(restored)
            #expect(await waitUntil { files.readsOfHeld > 0 })
            await settle()
            #expect(title(of: restored, in: group) == "Beta")
            let start = restored.panes[0].folderPath
            restored.go(to: DiskPath(real(harness, "Locked")))
            #expect(await waitUntil { restored.panes[0].arrivingFolder == nil })
            #expect(await waitUntil { self.title(of: restored, in: group) != "Beta" })
            #expect(
                restored.panes[0].folderPath == start
                    || restored.panes[0].folderPath == DiskPath(real(harness, "Locked")))
            // The read of Beta, let go now, comes back superseded: the pane and its title stay.
            let shown = title(of: restored, in: group)
            let folder = restored.panes[0].folderPath
            files.letGo()
            #expect(await waitUntil { restored.panes.allSatisfy { !$0.isNavigating } })
            await settle()
            #expect(restored.panes[0].folderPath == folder && title(of: restored, in: group) == shown)
        }

        // Save Tab View… opened while the tab first shown is on its way is named for the folder it shows, as the tab
        // view it saves is of that folder: not for the one it is going to.
        @Test func saveTabViewOnTheWayIsNamedForTheFolderShown() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            let files = HeldListing(real(harness, "Beta"))
            defer { files.letGo() }
            reading(files, restored, harness)
            group.select(restored)
            #expect(await waitUntil { files.readsOfHeld > 0 })
            await settle()
            #expect(title(of: restored, in: group) == "Beta")
            restored.perform(.saveTabView)
            let sheet = try #require(restored.dialogs.lazy.compactMap { $0.panel as? TabViewOptionsSheet }.first)
            let shown = NodePath.basename(restored.panes[0].folderPath.string)
            #expect(sheet.draft.name == shown && shown != "Beta")
            sheet.onCancel()
        }

        // A folder a tab not shown yet waits for, gone: on its way, the tab is titled with the folder above it, which it
        // opens, not the gone one or the one it started on.
        @Test func aTabOnItsWayToAGoneFolderIsTitledWithTheOneAboveIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta") + "/Gone since")))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            #expect(title(of: restored, in: group) == "Gone since")
            var onTheWay: String?
            restored.panes[0].whenFirstReadFinished { _ in onTheWay = self.title(of: restored, in: group) }
            group.select(restored)
            #expect(await waitUntil { onTheWay != nil })
            #expect(onTheWay == "Beta")
            #expect(
                await waitUntil {
                    restored.panes[0].folderPath == DiskPath(self.real(harness, "Beta")) && !restored.isNavigating
                }
            )
            #expect(title(of: restored, in: group) == "Beta")
        }

        // A folder a tab not shown yet waits for that can't be read: its title isn't left naming it once the read has
        // failed.
        @Test func aTabWhoseFolderCantBeReadIsntLeftTitledWithIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let locked = harness.folder.appending("Locked")
            try FileManager.default.createDirectory(at: locked, withIntermediateDirectories: false)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Locked"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            group.select(restored)
            #expect(await waitUntil { restored.panes[0].navigationCount > 1 && !restored.panes[0].isNavigating })
            #expect(await waitUntil { restored.panes[0].arrivingFolder == nil })
            #expect(
                title(of: restored, in: group) != "Locked"
                    || restored.panes[0].folderPath == DiskPath(real(harness, "Locked")))
        }

        // A click elsewhere while a tab first shown is on its way to its folder ends its title for that folder at once,
        // whichever way the pane is sent: the tab is titled, kept and saved as where it went.
        @Test func aClickElsewhereOnTheWayEndsTheTitleOfTheFolderLeft() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            let (group, restored) = try await restoredWaiting(harness, tab, kept)
            // Right after it has taken what it waited for, on its way to Beta: sent to Gamma instead.
            restored.panes[0].whenFirstReadFinished { _ in restored.go(to: DiskPath(self.real(harness, "Gamma"))) }
            group.select(restored)
            #expect(
                await waitUntil {
                    restored.panes[0].folderPath == DiskPath(self.real(harness, "Gamma"))
                        && !restored.panes[0].isNavigating
                })
            #expect(restored.panes[0].arrivingFolder == nil && restored.keepsWaiting == nil)
            #expect(title(of: restored, in: group) == "Gamma")
            #expect(
                await waitUntil {
                    let saved = harness.store.windowPreferences(group.recordID).openTabs
                    return saved.count == 2 && saved[1].keepsWaiting == nil
                        && saved[1].path.map { self.resolved($0.string) } == self.real(harness, "Gamma")
                })
        }

        // A tab not shown yet moved to a window of its own takes what it waited for there, shown at once.
        @Test func aTabNotShownMovedToANewWindowTakesWhatItWaitedFor() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            tab.updatePreferences { $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .own(kept)])] }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            #expect(await waitUntil { opened.tabs[1].keepsWaiting == kept })
            opened.moveTabToNewWindow(opened.tabs[1])
            #expect(await waitUntil { harness.windows.count == 3 })
            let moved = try #require(harness.windows.newestGroup?.selected)
            #expect(
                await waitUntil {
                    moved.activePane.folderPath == DiskPath(real(harness, "Beta")) && !moved.isNavigating
                })
            #expect(moved.keepsWaiting == nil)
        }

        // What a window view's tabs wait to take is in the window's saved session from the moment the window view
        // opens, whatever its front tab is, so a quit then keeps it; once a tab takes it, the session holds it no more.
        @Test func theSavedSessionHoldsWhatTheTabsWaitForUntilTheyTakeIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(real(harness, "Beta"))))
            tab.updatePreferences { $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .own(kept)])] }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            func saved() -> [TabViewKeeps?] {
                harness.store.windowPreferences(opened.recordID).openTabs.map(\.keepsWaiting)
            }
            #expect(await waitUntil { saved() == [nil, kept] })
            let front = try #require(opened.selected)
            #expect(await waitUntil { front.loaded && !front.isNavigating })
            #expect(saved() == [nil, kept])
            opened.select(opened.tabs[1])
            opened.tabs[1].ensureLoaded()
            #expect(await waitUntil { opened.tabs[1].activePane.folderPath == DiskPath(real(harness, "Beta")) })
            #expect(await waitUntil { saved() == [nil, nil] })
        }

        @Test func theFrontTabThePanelsAndTheSizeAreTheWindowViewsWhereKept() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            #expect(tab.preferences.folderTreeOpen)
            tab.updatePreferences {
                $0.windowViews = [
                    WindowView(
                        id: "w1", name: "Work", tabs: [.plain, .plain], frontTab: 1,
                        size: .init(width: 900, height: 620),
                        folderTreeOpen: false)
                ]
            }
            harness.windows.openWindowView(id: "w1")
            try #require(await waitUntil { harness.windows.count == 2 })
            let opened = try #require(harness.windows.newestGroup)
            #expect(opened.selected === opened.tabs[1])
            let front = try #require(opened.selected)
            #expect(!opened.session.panels.folderTreeOpen)
            // Not kept: as in the window it was opened from.
            #expect(opened.session.panels.propertiesOpen == tab.preferences.propertiesOpen)
            let frame = try #require(front.window?.frame)
            #expect(abs(frame.width - 900) < 2 && abs(frame.height - 620) < 2)
        }

        @Test func inThisWindowTakesTheWindowsPlace() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let first = try #require(tab.group)
            tab.updatePreferences {
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: [.plain, .plain, .plain])]
            }
            harness.windows.openWindowView(id: "w1", inPlaceOf: tab)
            #expect(await waitUntil { harness.windows.newestGroup !== first && harness.windows.count == 1 })
            #expect(harness.windows.newestGroup?.tabs.count == 3)
        }

        @Test func aTabViewRemovedSinceOpensItsTabAsANewTab() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences { $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: ["gone"])] }
            harness.windows.openWindowView(id: "w1")
            #expect(await waitUntil { harness.windows.count == 2 })
            let front = try #require(harness.windows.newestGroup?.selected)
            #expect(await waitUntil { front.loaded && !front.isNavigating })
            #expect(front.activePane.folderPath == tab.activePane.folderPath)
        }

        // MARK: Saving a tab view

        private func tabSheet(_ tab: MainWindowController) throws -> TabViewOptionsSheet {
            try #require(tab.dialogs.lazy.compactMap { $0.panel as? TabViewOptionsSheet }.first)
        }

        @Test func saveTabViewKeepsWhatTheSheetKeepsAndATakenNameIsSavedOver() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let other = TabView(id: "other", name: "Compare", keeps: TabViewKeeps(panes: 2))
            tab.updatePreferences {
                $0.tabViews = [other]
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: ["other"])]
                $0.newTabViewID = "other"
            }
            tab.perform(.saveTabView)
            var draft = try tabSheet(tab).draft
            // It starts from the tab: one pane kept, with its view.
            #expect(draft.keeps.panes == 1)
            #expect(draft.keeps.pane?.view.view == tab.activePane.viewMode)
            draft.name = "  compare "
            try tabSheet(tab).onSave(draft)
            #expect(await waitUntil { tab.dialogs.isEmpty })
            let kept = tab.preferences.tabViews
            // Saved over the one with its name, which keeps its id: what uses it uses what was saved now.
            #expect(kept.count == 1 && kept[0].name == "compare" && kept[0].id == "other")
            #expect(kept[0].keeps == draft.keeps)
            #expect(tab.preferences.windowViews[0].tabs == ["other"])
            #expect(tab.preferences.newTabViewID == "other")
        }

        @Test func editingATabViewKeepsItsPlaceAndItsId() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let views = [
                TabView(id: "a", name: "A", keeps: TabViewKeeps(panes: 1)),
                TabView(id: "b", name: "B", keeps: TabViewKeeps(panes: 2)),
            ]
            tab.updatePreferences { $0.tabViews = views }
            tab.presentTabViewOptions(editing: views[0])
            var draft = try tabSheet(tab).draft
            #expect(draft.editingID == "a" && draft.name == "A")
            draft.name = "A2"
            draft.keepsHidden = true
            try tabSheet(tab).onSave(draft)
            #expect(await waitUntil { tab.dialogs.isEmpty })
            #expect(tab.preferences.tabViews.map(\.id) == ["a", "b"])
            #expect(tab.preferences.tabViews[0].name == "A2")
            #expect(tab.preferences.tabViews[0].keeps.includeHidden == tab.includeHidden)
        }

        @Test func noTabViewIsSavedPastTheLimitAndANoticeSaysSo() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let full = (0..<SavedViewNames.limit).map {
                TabView(id: "t\($0)", name: "Kept \($0)", keeps: TabViewKeeps(panes: 1))
            }
            tab.updatePreferences { $0.tabViews = full }
            tab.perform(.saveTabView)
            var draft = try tabSheet(tab).draft
            draft.name = "One More"
            try tabSheet(tab).onSave(draft)
            #expect(await waitUntil { tab.frontAlert != nil })
            let alert = try #require(tab.frontAlert)
            #expect(alert.titleLabel.stringValue == "Too Many Tab Views")
            #expect(
                alert.messageLabel?.stringValue
                    == "Browsey keeps up to 20 tab views, and you have 20. To save \u{201C}One More\u{201D}, remove "
                    + "one you no longer use, or save over one by choosing its name from the list.")
            #expect(alert.buttons.map(\.title) == ["Manage Tab Views\u{2026}", "OK"])
            #expect(tab.preferences.tabViews == full)
            // OK goes back to the sheet, still up, where a name kept can be chosen to save over.
            alert.buttons[1].performClick(nil)
            #expect(await waitUntil { tab.frontAlert == nil })
            draft = try tabSheet(tab).draft
            draft.name = "kept 3"
            try tabSheet(tab).onSave(draft)
            #expect(await waitUntil { tab.dialogs.isEmpty })
            try #require(tab.preferences.tabViews.count == SavedViewNames.limit)
            #expect(tab.preferences.tabViews[3].id == "t3" && tab.preferences.tabViews[3].name == "kept 3")
        }

        // More tab views than the list shows, with each of the system's scroll bars, changed while the window is open:
        // AppKit fits the table and its last column to what the list shows, less a legacy scroller beside it.
        @Test func theTabViewsFitBesideEitherScroller() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.tabViews = (0..<SavedViewNames.limit).map {
                    TabView(id: "t\($0)", name: "Tab view \($0)", keeps: TabViewKeeps(panes: 1))
                }
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.window?.setContentSize(NSSize(width: 600, height: 320))
            views.listForTesting(.tabViews, explorer: tab)
            let content = try #require(views.window?.contentView)
            content.layoutSubtreeIfNeeded()
            let table = views.tabViewsPane.tableView
            #expect(table.numberOfRows == SavedViewNames.limit)
            let scroll = try #require(table.enclosingScrollView)
            ScrollerStyles.check(content) { _ in
                let shown = scroll.contentView.bounds.width
                #expect(table.rect(ofColumn: table.numberOfColumns - 1).maxX <= shown)
            }
        }

        // Several rows are selected at once: Duplicate copies each after its own, a drag moves them together in their
        // order, and Remove takes them all; Apply and Edit… act on one alone, and are dimmed for several.
        @Test func severalTabViewsAreDuplicatedMovedAndRemovedAtOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.tabViews = ["A", "B", "C", "D"].map {
                    TabView(id: $0.lowercased(), name: $0, keeps: TabViewKeeps(panes: 1))
                }
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.tabViews, explorer: tab)
            let pane: SavedViewsPane = views.tabViewsPane
            pane.reload()
            let table = pane.tableView
            #expect(table.allowsMultipleSelection)
            func button(_ name: String) throws -> NSButton {
                try #require(SheetInput.control("tabViews.\(name)", in: pane, as: NSButton.self))
            }
            table.selectRowIndexes([0, 2], byExtendingSelection: false)
            #expect(try !button("apply").isEnabled && !button("edit").isEnabled)
            #expect(try button("duplicate").isEnabled && button("remove").isEnabled)

            try SheetInput.click("tabViews.duplicate", in: pane)
            #expect(tab.preferences.tabViews.map(\.name) == ["A", "A copy", "B", "C", "C copy", "D"])
            // The copies are left selected.
            #expect(table.selectedRowIndexes == [1, 4])

            pane.move(rows: [1, 4], to: 6)
            #expect(tab.preferences.tabViews.map(\.name) == ["A", "B", "C", "D", "A copy", "C copy"])
            #expect(table.selectedRowIndexes == [4, 5])
            pane.move(rows: [0, 3], to: 2)
            #expect(tab.preferences.tabViews.map(\.name) == ["B", "A", "D", "C", "A copy", "C copy"])
            #expect(table.selectedRowIndexes == [1, 2])

            table.selectRowIndexes([0, 4, 5], byExtendingSelection: false)
            try SheetInput.click("tabViews.remove", in: pane)
            #expect(tab.preferences.tabViews.map(\.name) == ["A", "D", "C"])
        }

        // Duplicate past the limit adds nothing.
        @Test func severalCopiesPastTheLimitAddNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let kept = (0..<(SavedViewNames.limit - 2)).map {
                WindowView(id: "w\($0)", name: "Kept \($0)", tabs: [.plain])
            }
            tab.updatePreferences { $0.windowViews = kept }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.windowViews, explorer: tab)
            let pane: SavedViewsPane = views.windowViewsPane
            pane.reload()
            pane.tableView.selectRowIndexes([0, 1, 2], byExtendingSelection: false)
            pane.duplicateSelected()
            #expect(tab.preferences.windowViews == kept)
            pane.tableView.selectRowIndexes([0, 1], byExtendingSelection: false)
            pane.duplicateSelected()
            #expect(tab.preferences.windowViews.count == SavedViewNames.limit)
        }

        // MARK: Saving a window view

        @Test func saveWindowViewStartsWithEachOfTheWindowsTabsAsItIsNow() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let alpha = opens(harness, "Alpha")
            tab.updatePreferences { $0.tabViews = [alpha] }
            tab.applyTabView(id: alpha.id)
            #expect(await waitUntil { tab.activePane.folderPath == DiskPath(real(harness, "Alpha")) })
            // Changed by hand after the tab view: saved as it is now, not as the tab view.
            tab.activePane.sort(by: .size)
            tab.perform(.saveWindowView)
            let sheet = try #require(tab.dialogs.lazy.compactMap { $0.panel as? WindowViewOptionsSheet }.first)
            var draft = sheet.draft
            let now = tab.asItIs
            #expect(draft.tabs == [.own(now)])
            #expect(draft.choice(at: 0) == .asItIsNow)
            #expect(now.pane?.folder == DiskPath(real(harness, "Alpha")))
            #expect(now.pane?.view.sort?.by == .size)
            #expect(draft.front == 0)
            #expect(!draft.keepsSize && !draft.keepsFolderTree && !draft.keepsInfoPanel)
            draft.name = "Research"
            draft.setTabCount(3)
            draft.keepsFolderTree = true
            sheet.onSave(draft)
            #expect(await waitUntil { !tab.preferences.windowViews.isEmpty })
            let saved = try #require(tab.preferences.windowViews.first)
            #expect(saved.name == "Research")
            #expect(saved.tabs == [.own(now), .plain, .plain])
            #expect(saved.folderTreeOpen == tab.preferences.folderTreeOpen)
            #expect(saved.size == nil)
            // Nothing is added to the tab views.
            #expect(tab.preferences.tabViews == [alpha])
        }

        // MARK: The Views window

        @Test func theViewsWindowOpensOnEachPaneWithItsTitle() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            for pane in ViewsWindowPane.allCases {
                views.present(pane, explorer: tab)
                #expect(views.pane == pane)
                #expect(views.window?.title == pane.title)
                #expect(views.tabViewsPane.isHidden == (pane != .tabViews))
                #expect(views.windowViewsPane.isHidden == (pane != .windowViews))
            }
        }

        @Test func tabViewsAreReorderedRenamedDuplicatedAndRemovedThere() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let saved = ["A", "B", "C"].map { TabView(id: $0.lowercased(), name: $0, keeps: TabViewKeeps(panes: 1)) }
            tab.updatePreferences {
                $0.tabViews = saved
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: ["b", "c"])]
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.tabViews, explorer: tab)
            let pane: SavedViewsPane = views.tabViewsPane
            pane.reload()
            #expect(pane.rows.map(\.name) == ["A", "B", "C"])
            // The keys go by the order: the first five can be given them, ⌥⌘1 to ⌥⌘5 to begin with.
            #expect(pane.rows.map(\.key) == ["⌥⌘1", "⌥⌘2", "⌥⌘3"])

            pane.move(from: 2, to: 0)
            #expect(tab.preferences.tabViews.map(\.id) == ["c", "a", "b"])
            #expect(pane.rows.map(\.name) == ["C", "A", "B"])

            // A name another has is refused; a new one is kept.
            pane.rename("a", to: "c")
            #expect(tab.preferences.tabViews.map(\.name) == ["C", "A", "B"])
            pane.rename("a", to: "  Alpha ")
            #expect(tab.preferences.tabViews.map(\.name) == ["C", "Alpha", "B"])

            pane.tableView.selectRowIndexes([1], byExtendingSelection: false)
            pane.duplicateSelected()
            #expect(tab.preferences.tabViews.map(\.name) == ["C", "Alpha", "Alpha copy", "B"])

            // A tab view a window view uses leaves it a plain tab, and the new-tab view as none.
            tab.updatePreferences { $0.newTabViewID = "c" }
            pane.forget(["c"])
            #expect(tab.preferences.tabViews.map(\.name) == ["Alpha", "Alpha copy", "B"])
            #expect(tab.preferences.windowViews[0].tabs == ["b", .plain])
            #expect(tab.preferences.newTabViewID == nil)
        }

        @Test func theNewTabViewIsChosenInTheTabViewsPane() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.tabViews = [
                    TabView(id: "a", name: "A", keeps: TabViewKeeps(panes: 1)),
                    TabView(id: "b", name: "B", keeps: TabViewKeeps(panes: 2)),
                ]
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.tabViews, explorer: tab)
            let pane: SavedViewsPane = views.tabViewsPane
            pane.reload()
            #expect(pane.newTabsPopUp.itemTitles == ["None", "A", "B"])
            pane.chooseNewTabView(at: 2)
            #expect(tab.preferences.newTabViewID == "b")
            #expect(pane.rows[1].keeps.hasPrefix("New tabs"))
            pane.chooseNewTabView(at: 0)
            #expect(tab.preferences.newTabViewID == nil)
        }

        @Test func windowViewsListTheirTabsTabViewsByName() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.tabViews = [TabView(id: "a", name: "Compare", keeps: TabViewKeeps(panes: 2))]
                $0.windowViews = [WindowView(id: "w1", name: "Work", tabs: ["a", .plain], frontTab: 1)]
                // Window views have no keys to begin with; the list shows the one given.
                $0.shortcutOverrides = ["openWindowView1": ["Ctrl+Cmd+1"]]
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.windowViews, explorer: tab)
            let pane: SavedViewsPane = views.windowViewsPane
            pane.reload()
            #expect(pane.rows.map(\.key) == ["⌃⌘1"])
            #expect(pane.rows[0].keeps == "2 tabs \u{00B7} 1: Compare \u{00B7} 2: New tab \u{00B7} Tab 2 in front")
        }

        // A click on a tab view's name selects its row, so Edit… and Apply can act on it; its name is edited only
        // once double-clicked, and Edit… opens the sheet over the window.
        @Test func aNameInTheListIsEditedOnlyOnceDoubleClicked() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences { $0.tabViews = [TabView(id: "a", name: "A", keeps: TabViewKeeps(panes: 1))] }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.tabViews, explorer: tab)
            let pane: SavedViewsPane = views.tabViewsPane
            pane.reload()
            let table = pane.tableView
            let column = table.column(withIdentifier: NSUserInterfaceItemIdentifier("name"))
            let name = try #require(table.view(atColumn: column, row: 0, makeIfNecessary: true) as? NSTextField)
            #expect(!name.isEditable)
            pane.startRenaming(row: 0)
            #expect(name.isEditable && table.selectedRow == 0)
            views.window?.makeFirstResponder(table)
            #expect(!name.isEditable)
            let edit = try #require(SheetInput.control("tabViews.edit", in: pane, as: NSButton.self))
            #expect(edit.isEnabled)
            edit.performClick(nil)
            #expect(try SheetInput.tabSheet(tab).draft.editingID == "a")
        }

        // Window views are reordered, renamed, duplicated and removed in their pane as tab views are, and Edit…
        // opens Window View Options on the one selected.
        @Test func windowViewsAreReorderedRenamedDuplicatedRemovedAndEditedThere() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.windowViews = ["Work", "Home", "Play"].map {
                    WindowView(id: $0.lowercased(), name: $0, tabs: [.plain])
                }
            }
            let views = ViewsWindowController(views: SharedFolderViews(), open: { _ in })
            defer { views.close() }
            views.present(.windowViews, explorer: tab)
            let pane: SavedViewsPane = views.windowViewsPane
            pane.reload()
            // No keys to begin with.
            #expect(pane.rows.map(\.key) == ["", "", ""])
            pane.move(from: 2, to: 0)
            #expect(tab.preferences.windowViews.map(\.id) == ["play", "work", "home"])
            pane.rename("work", to: "home")
            #expect(tab.preferences.windowViews.map(\.name) == ["Play", "Work", "Home"])
            pane.rename("work", to: " Office ")
            #expect(tab.preferences.windowViews.map(\.name) == ["Play", "Office", "Home"])
            pane.tableView.selectRowIndexes([1], byExtendingSelection: false)
            try SheetInput.click("windowViews.duplicate", in: pane)
            #expect(tab.preferences.windowViews.map(\.name) == ["Play", "Office", "Office copy", "Home"])
            pane.tableView.selectRowIndexes([0], byExtendingSelection: false)
            try SheetInput.click("windowViews.edit", in: pane)
            #expect(try SheetInput.windowSheet(tab).draft.editingID == "play")
            try SheetInput.windowSheet(tab).onCancel()
            pane.tableView.selectRowIndexes([3], byExtendingSelection: false)
            try SheetInput.click("windowViews.remove", in: pane)
            #expect(tab.preferences.windowViews.map(\.name) == ["Play", "Office", "Office copy"])
        }

        // Maximized holds in place of a window too; a window view with a size of its own opened in place of a zoomed
        // window isn't zoomed; a size kept on a larger screen is held to the room this one gives.
        @Test func maximizedInPlaceAndASizeHeldToTheScreen() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            tab.updatePreferences {
                $0.windowViews = [
                    WindowView(id: "m", name: "Max", tabs: [.plain], sizing: .maximized),
                    WindowView(id: "big", name: "Big", tabs: [.plain], size: .init(width: 9000, height: 9000)),
                ]
            }
            harness.windows.openWindowView(id: "m", inPlaceOf: tab)
            #expect(await waitUntil { harness.windows.count == 1 && harness.windows.newestGroup?.tabs.first !== tab })
            let maximized = try #require(harness.windows.newestGroup)
            #expect(maximized.isMaximized)
            let front = try #require(maximized.selected)
            harness.windows.openWindowView(id: "big", inPlaceOf: front)
            #expect(await waitUntil { harness.windows.count == 1 && harness.windows.newestGroup !== maximized })
            let sized = try #require(harness.windows.newestGroup)
            #expect(!sized.isMaximized)
            let room = try #require(WindowView.room(on: sized.selected?.window))
            let frame = try #require(sized.selected?.window?.frame)
            #expect(Int(frame.width) <= room.width && Int(frame.height) <= room.height)
        }
    }
}
