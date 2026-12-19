// What an earlier launch saved under another spelling of a folder's path, against the folder as its listing spells it
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// A launch that knew its folders by a `URL`'s spelling saved "café" with the accent apart, where the disk has it
    /// as one scalar: what it saved is the folder's again once the folder's listing has said how it is spelled.
    @MainActor
    @Suite struct SavedSpellingsInWindowTests: SidebarTesting {
        private struct Made {
            let harness: ExplorerHarness
            let parent: String
            /// "café" as the disk keeps it, and as an earlier launch saved it.
            let composed: String
            let decomposed: String
        }

        private static let previews = FolderViewKeeps(
            view: .previewGrid, sort: FolderViewSort(by: .modified, direction: .desc))

        /// A harness with "café" in its folder, kept with its "é" as one scalar.
        private func made() throws -> Made {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            // mkdir(2) keeps the name as given; Foundation would decompose it.
            let composed = parent + "/caf\u{E9}"
            #expect(mkdir(composed, 0o755) == 0)
            #expect(mkdir(composed + "/2019", 0o755) == 0)
            let decomposed = try #require(DiskPath(composed).asAURLSpells()).string
            #expect(!samePath(composed, decomposed))
            return Made(harness: harness, parent: parent, composed: composed, decomposed: decomposed)
        }

        private func bytes(_ paths: [String?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.utf8) } } }
        private func bytes(_ paths: [DiskPath?]) -> [[UInt8]?] { paths.map { $0.map { Array($0.string.utf8) } } }

        /// The paths among `paths` that are "café" by either spelling, each as it is spelled.
        private func spellings(_ paths: [DiskPath], of made: Made) -> [String] {
            spellings(paths.map(\.string), of: made)
        }

        private func spellings(_ paths: [String], of made: Made) -> [String] {
            paths.filter { samePath($0, made.composed) || samePath($0, made.decomposed) }
        }

        private func shows(_ pane: BrowserPane, _ path: String) -> Bool {
            samePath(pane.shownFolderPath, path) && !pane.isNavigating
        }

        private func go(_ tab: MainWindowController, to path: String, shown: String? = nil) async {
            tab.go(to: DiskPath(path))
            #expect(await waitUntil { shows(tab.activePane, shown ?? path) })
        }

        /// A tab view whose two panes open the two folders.
        private func tabView(_ left: String, _ right: String) -> TabView {
            TabView(
                id: "tab-view-1", name: "Work",
                keeps: TabViewKeeps(
                    panes: 2, left: PaneKeeps(folder: DiskPath(left)), right: PaneKeeps(folder: DiskPath(right))))
        }

        /// The harness's window, with the folders' views kept in its store and its visits recorded there, as the
        /// app's are. `disk` stands in for the disk its folders are read from.
        private func open(_ harness: ExplorerHarness, disk: (any ExplorerFileSystem)? = nil) async throws
            -> (tab: MainWindowController, views: SharedFolderViews)
        {
            let store = harness.store
            MainWindowController.visitStore = { store }
            let tab = try await harness.open()
            var services = harness.services
            let views = SharedFolderViews(store: store)
            services.folderViews = views
            if let disk { services.directoryService = DirectoryService(fileSystem: disk) }
            tab.servicesOverride = services
            tab.setMode(.list)
            return (tab, views)
        }

        private func close(_ harness: ExplorerHarness) async {
            await harness.close()
            MainWindowController.visitStore = { (NSApp.delegate as? AppDelegate)?.store }
        }

        private func text(_ harness: ExplorerHarness, _ name: String) throws -> String {
            try String(contentsOfFile: harness.folder.path + "/" + name, encoding: .utf8)
        }

        private func holds(_ text: String, _ path: String) -> Bool {
            text.utf8.split(separator: UInt8(ascii: "\"")).contains { $0.elementsEqual(path.utf8) }
        }

        /// The file's number on its disk: another once the file has been written again.
        private func fileNumber(_ harness: ExplorerHarness, _ name: String) -> UInt64 {
            var info = stat()
            return stat(harness.folder.path + "/" + name, &info) == 0 ? UInt64(info.st_ino) : 0
        }

        // Opened by the path its row has, the folder finds the view, the favorite, the workspace's tab, the visits and
        // the folder chosen in Move To that were saved under the other spelling, and they are saved under its own.
        @Test func whatWasSavedUnderTheOtherSpellingIsTheFoldersOnceItIsListed() async throws {
            let made = try made()
            let store = made.harness.store
            let alpha = made.parent + "/Alpha"
            store.update {
                $0.favorites = [
                    FavoritePreference(path: DiskPath(alpha), icon: .folder),
                    FavoritePreference(path: DiskPath(made.decomposed), icon: .star),
                ]
                $0.favoritesInitialized = true
                $0.tabViews = [tabView(made.decomposed, alpha)]
                $0.windowViews = [
                    WindowView(
                        id: "window-view-1", name: "Desk",
                        tabs: [
                            .plain, .own(TabViewKeeps(panes: 1, pane: PaneKeeps(folder: DiskPath(made.decomposed)))),
                        ])
                ]
                $0.newWindowsFolder = DiskPath(made.decomposed)
            }
            store.updateFolderViews { $0.set(FolderView(path: DiskPath(made.decomposed), keeps: Self.previews)) }
            store.recordFolderVisit(DiskPath(made.decomposed), kind: .goTo, now: 1_000)
            store.recordDestination(DiskPath(made.decomposed), now: 2_000)
            let (tab, views) = try await open(made.harness)
            let pane = tab.activePane
            #expect(pane.shownMode == .list)

            await go(tab, to: made.composed)

            // Its view is found, and is the one shown.
            #expect(pane.folderView?.use.own == true)
            #expect(bytes([pane.folderView?.use.view.path]) == bytes([made.composed]))
            #expect(pane.shownMode == .previewGrid)
            #expect(pane.shownSortBy == .modified && pane.shownSortDirection == .desc)
            #expect(views.views.own(DiskPath(made.decomposed)) == nil)
            #expect(views.views.own(DiskPath(made.composed))?.keeps == Self.previews)
            // It is the favorite: once in the list, in its place, and offered to be taken out, not added again.
            #expect(bytes(tab.preferences.favorites.map(\.path)) == bytes([alpha, made.composed]))
            #expect(tab.preferences.favorites.map(\.icon) == [.folder, .star])
            #expect(tab.sidebarController.isFavorite(DiskPath(made.composed)))
            #expect(bytes(tab.sidebarController.model.favorites.map(\.path)) == bytes([alpha, made.composed]))
            // The tab view's pane opens it.
            #expect(bytes(store.preferences().tabViews[0].keeps.folders) == bytes([made.composed, alpha]))
            // So does the window view's tab, and new windows open in it.
            let windowTabs = store.preferences().windowViews.first?.tabs ?? []
            #expect(bytes(windowTabs.flatMap { $0.ownKeeps?.folders ?? [] }) == bytes([made.composed]))
            #expect(bytes([store.preferences().newWindowsFolder]) == bytes([made.composed]))
            // Go To and Move To list it once.
            #expect(bytes(store.destinations().map(\.path)) == bytes([made.composed]))
            #expect(bytes(spellings(store.folders().map(\.path), of: made)) == bytes([made.composed]))
            let places = Places.build(
                visitedFolders: store.folders(), favoritePaths: tab.preferences.favorites.map(\.path),
                currentPath: DiskPath(made.parent), homePath: DiskPath(made.parent), now: 3_000,
                destinationFolders: store.destinations())
            #expect(bytes(spellings(places.map(\.path), of: made)) == bytes([made.composed]))
            #expect(places.first { samePath($0.path, made.composed) }?.isDestination == true)

            // Each file is written with the listing's spelling, and holds the other no more.
            store.flush()
            let names = ["folder-views.json", "destination-folders.json", "visited-folders.json"]
            for name in names {
                let text = try text(made.harness, name)
                #expect(holds(text, made.composed) && !holds(text, made.decomposed), "\(name)")
            }
            let state = try JSONNode.parse(Data(try text(made.harness, "app-state.json").utf8))["preferences"]
            #expect(bytes([state?["favorites"]?.array?.last?["path"]?.string]) == bytes([made.composed]))
            let numbers = names.map { fileNumber(made.harness, $0) }
            let favorites = store.preferences().favorites
            let tabViews = store.preferences().tabViews
            let kept = views.views

            // Opened again, nothing is left to take over: nothing changes, and no file of a folder's view or of the
            // folders chosen is written again.
            await go(tab, to: made.parent)
            await go(tab, to: made.composed)
            store.flush()
            #expect(pane.shownMode == .previewGrid)
            #expect(store.preferences().favorites == favorites)
            #expect(store.preferences().tabViews == tabViews)
            #expect(views.views == kept)
            #expect(names.prefix(2).map { fileNumber(made.harness, $0) } == Array(numbers.prefix(2)))
            #expect(bytes(spellings(store.folders().map(\.path), of: made)) == bytes([made.composed]))
            await close(made.harness)
        }

        // A view kept for the folder above, which covers the folders inside, is found from a folder inside it.
        @Test func aViewOfAFolderAboveSavedUnderTheOtherSpellingCoversTheFolderOpened() async throws {
            let made = try made()
            let store = made.harness.store
            store.updateFolderViews {
                $0.set(FolderView(path: DiskPath(made.decomposed), subfolders: true, keeps: Self.previews))
            }
            let (tab, views) = try await open(made.harness)

            await go(tab, to: made.composed + "/2019")

            let pane = tab.activePane
            #expect(pane.folderView?.use.own == false)
            #expect(bytes([pane.folderView?.use.view.path]) == bytes([made.composed]))
            #expect(pane.shownMode == .previewGrid)
            #expect(views.views.own(DiskPath(made.decomposed)) == nil)
            await close(made.harness)
        }

        // Opened by its favorite's row, which asks for the spelling saved: the favorite goes to the listing's, its
        // row stays the one selected, the tab is saved on it, and Remove from Favorites takes it out.
        @Test func aFavoriteOpenedByItsRowIsRespelledAndItsRowStaysSelected() async throws {
            let made = try made()
            let store = made.harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(made.decomposed), icon: .star)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(made.harness)
            let sidebar = tab.sidebarController
            #expect(!sidebar.isFavorite(DiskPath(made.composed)))

            sidebar.model.selectItem(.favorite(DiskPath(made.decomposed)))
            #expect(await waitUntil { shows(tab.activePane, made.composed) })

            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([made.composed]))
            #expect(await waitUntil { bytes([sidebar.model.selected?.favoritePath]) == bytes([made.composed]) })
            #expect(bytes([tab.favoritePath]) == bytes([made.composed]))
            #expect(
                bytes([tab.activePaneTab.favoritePath, tab.activePaneTab.path])
                    == bytes([made.composed, made.composed]))
            #expect(sidebar.isFavorite(DiskPath(made.composed)))
            sidebar.toggleFavorite(DiskPath(made.composed))
            #expect(store.preferences().favorites.isEmpty)
            await close(made.harness)
        }

        /// A harness with "café" in its folder kept with its accent apart (as HFS+ keeps a name, or a FAT disk holding
        /// it so this mount), and that name with its accent as one scalar, as an earlier launch saved it.
        private func madeDecomposed() throws -> Made {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let decomposed = parent + "/cafe\u{301}"
            // mkdir(2) keeps the name as given.
            #expect(mkdir(decomposed, 0o755) == 0)
            let composed = parent + "/caf\u{E9}"
            #expect(!samePath(composed, decomposed))
            // `composed` and `decomposed` keep their meaning: here the disk holds the second.
            return Made(harness: harness, parent: parent, composed: decomposed, decomposed: composed)
        }

        // A favorite saved with the accent composed, of a folder the disk holds decomposed: its row opens the folder,
        // the favorite and its row take the listing's spelling, and the row stays selected when the folder is read
        // again (⌘R), by its bytes.
        @Test func aFavoriteSavedComposedIsTheFoldersOnceItIsListedDecomposed() async throws {
            let made = try madeDecomposed()
            let (held, saved) = (made.composed, made.decomposed)
            let store = made.harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(saved), icon: .star)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(made.harness)
            let sidebar = tab.sidebarController
            sidebar.model.selectItem(.favorite(DiskPath(saved)))
            #expect(await waitUntil { shows(tab.activePane, held) })
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([held]))
            #expect(await waitUntil { bytes([sidebar.model.selected?.favoritePath]) == bytes([held]) })
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { shows(tab.activePane, held) })
            #expect(bytes([sidebar.model.selected?.favoritePath]) == bytes([held]))
            await close(made.harness)
        }

        // The tab opened by a favorite saved composed, of a folder the disk holds decomposed, keeps the favorite and
        // its folder as the listing spells them, which is what it saves for the next launch.
        @Test func aTabOpenedByAFavoriteSavedComposedKeepsTheListingsSpelling() async throws {
            let made = try madeDecomposed()
            let (held, saved) = (made.composed, made.decomposed)
            let store = made.harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(saved), icon: .star)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(made.harness)
            let sidebar = tab.sidebarController
            sidebar.model.selectItem(.favorite(DiskPath(saved)))
            #expect(await waitUntil { shows(tab.activePane, held) })
            #expect(bytes([tab.activePaneTab.favoritePath, tab.activePaneTab.path]) == bytes([held, held]))
            await close(made.harness)
        }

        // "Café" held composed with "Été" inside it held decomposed, a favorite and a view saved the other way round
        // part by part, which no guess of the whole path names: opened by the favorite's row, both go to the
        // listing's spelling, and the row stays selected, by its bytes.
        @Test func aFavoriteAndAViewSavedOtherwisePartByPartAreTheFolders() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let held = parent + "/Caf\u{E9}/E\u{301}te\u{301}"
            let saved = parent + "/Cafe\u{301}/\u{C9}t\u{E9}"
            // mkdir(2) keeps the names as given.
            #expect(mkdir(parent + "/Caf\u{E9}", 0o755) == 0)
            #expect(mkdir(held, 0o755) == 0)
            #expect(!samePath(held, saved))
            let store = harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(saved), icon: .star)]
                $0.favoritesInitialized = true
            }
            store.updateFolderViews { $0.set(FolderView(path: DiskPath(saved), keeps: Self.previews)) }
            let (tab, views) = try await open(harness)
            let sidebar = tab.sidebarController

            sidebar.model.selectItem(.favorite(DiskPath(saved)))
            #expect(await waitUntil { shows(tab.activePane, held) })

            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([held]))
            #expect(views.views.own(DiskPath(saved)) == nil)
            #expect(views.views.own(DiskPath(held))?.keeps == Self.previews)
            #expect(tab.activePane.shownMode == .previewGrid)
            #expect(await waitUntil { bytes([sidebar.model.selected?.favoritePath]) == bytes([held]) })
            await close(harness)
        }

        // On a disk that keeps both names, the two are two folders: each has its view, its favorite and its tab of a
        // workspace, opening one takes nothing of the other's, and taking one out leaves the other.
        @Test func twoFoldersADiskKeepsApartStayTwo() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            for name in ["behind-composed", "behind-decomposed"] {
                #expect(mkdir(parent + "/" + name, 0o755) == 0)
            }
            let composed = parent + "/caf\u{E9}"
            let decomposed = parent + "/cafe\u{301}"
            let disk = TwoSpellingsDisk(
                parent: parent,
                folders: [("caf\u{E9}", "behind-composed"), ("cafe\u{301}", "behind-decomposed")])
            let store = harness.store
            let icons = FolderViewKeeps(view: .icons)
            store.update {
                $0.favorites = [
                    FavoritePreference(path: DiskPath(decomposed), icon: .star),
                    FavoritePreference(path: DiskPath(composed), icon: .folder),
                ]
                $0.favoritesInitialized = true
                $0.tabViews = [tabView(decomposed, composed)]
            }
            store.updateFolderViews {
                $0.set(FolderView(path: DiskPath(decomposed), keeps: Self.previews))
                $0.set(FolderView(path: DiskPath(composed), keeps: icons))
            }
            let (tab, views) = try await open(harness, disk: disk)
            let pane = tab.activePane

            await go(tab, to: composed)

            #expect(bytes([pane.folderView?.use.view.path]) == bytes([composed]))
            #expect(pane.shownMode == .icons)
            #expect(views.views.all.count == 2)
            // Manage Folder Views lists both, in one order.
            #expect(
                bytes(FolderViewNode.tree(views.views.all).map(\.view.path)) == bytes([decomposed, composed]))
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([decomposed, composed]))
            #expect(bytes(store.preferences().tabViews[0].keeps.folders) == bytes([decomposed, composed]))

            await go(tab, to: decomposed)
            #expect(bytes([pane.folderView?.use.view.path]) == bytes([decomposed]))
            #expect(pane.shownMode == .previewGrid)

            // One taken out leaves the other: the favorite, and the view.
            tab.sidebarController.toggleFavorite(DiskPath(composed))
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([decomposed]))
            #expect(tab.sidebarController.isFavorite(DiskPath(decomposed)))
            views.update(from: nil) { $0.remove(DiskPath(composed)) }
            #expect(views.views.own(DiskPath(decomposed))?.keeps == Self.previews)
            // The folder left with no view of its own doesn't take the other folder's: the disk says they are two.
            await go(tab, to: composed)
            #expect(pane.folderView == nil)
            #expect(pane.shownMode == .list)
            #expect(views.views.own(DiskPath(decomposed))?.keeps == Self.previews)
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([decomposed]))
            await close(harness)
        }

        /// A window on a disk that keeps "café" twice, its accent composed and apart: two folders, each with "two.txt"
        /// and "a.jpg", the composed one on screen.
        private func twins() async throws -> (
            harness: ExplorerHarness, tab: MainWindowController, composed: String, decomposed: String
        ) {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            for name in ["behind-composed", "behind-decomposed"] {
                #expect(mkdir(parent + "/" + name, 0o755) == 0)
                for file in ["two.txt", "a.jpg"] {
                    #expect(FileManager.default.createFile(atPath: parent + "/" + name + "/" + file, contents: Data()))
                }
            }
            let composed = parent + "/caf\u{E9}"
            let decomposed = parent + "/cafe\u{301}"
            let disk = TwoSpellingsDisk(
                parent: parent,
                folders: [("caf\u{E9}", "behind-composed"), ("cafe\u{301}", "behind-decomposed")])
            let (tab, _) = try await open(harness, disk: disk)
            await go(tab, to: composed)
            return (harness, tab, composed, decomposed)
        }

        // A clipboard item of the twin folder is revealed in the twin: the pane goes there and selects it (the
        // clipboard's reveal compares the item's folder with the one on screen by its bytes). One of the folder on
        // screen is selected where it is, at once, with no folder read.
        @Test func revealingAnItemOfTheTwinFolderGoesToTheTwin() async throws {
            let twins = try await twins()
            let own = DiskPath(twins.composed + "/two.txt")
            let history = twins.tab.historyPaths
            twins.tab.clipboardUI.revealClipboardItem(own)
            #expect(!twins.tab.isNavigating && twins.tab.content.selection.paths == [own])
            #expect(twins.tab.historyPaths == history)
            let item = DiskPath(twins.decomposed + "/two.txt")
            twins.tab.services.clipboard.set(ClipboardRules.set(.copy, [item], capturedAt: "t"), from: nil)
            twins.tab.clipboardUI.revealClipboardItem(item)
            #expect(await waitUntil { shows(twins.tab.activePane, twins.decomposed) })
            #expect(await waitUntil { twins.tab.content.selection.paths == [item] })
            twins.tab.services.clipboard.set(.empty, from: nil)
            await close(twins.harness)
        }

        // A tab made from a snapshot (Duplicate Tab, Reopen Closed Tab) starts on its favorite's row where the row is
        // its folder's by its bytes; the row of the twin's favorite is another folder's, and the copy's tree selects
        // its own folder.
        @Test func aTabMadeFromASnapshotKeepsOnlyItsOwnFoldersFavoriteRow() async throws {
            let twins = try await twins()
            let (composed, decomposed) = (DiskPath(twins.composed), DiskPath(twins.decomposed))
            var snapshot = twins.tab.snapshot
            // No view carried: the row is the one the snapshot's favorite gives.
            snapshot.view = nil
            #expect(bytes([snapshot.currentPath]) == bytes([composed]))
            snapshot.selectedTreeItemID = .favorite(composed)
            let own = MainWindowController(snapshot: snapshot, frame: nil)
            snapshot.selectedTreeItemID = .favorite(decomposed)
            let other = MainWindowController(snapshot: snapshot, frame: nil)
            #expect(own.sidebarController.model.selected == .favorite(composed))
            #expect(bytes([own.favoritePath]) == bytes([composed]))
            #expect(other.sidebarController.model.selected == .filesystem(composed))
            #expect(other.favoritePath == nil)
            for copy in [own, other] { copy.window?.close() }
            await close(twins.harness)
        }

        // A window that comes back on a saved tab on its favorite starts on the favorite's row, its tree not followed;
        // a tab saved on the twin of its favorite's folder is no favorite's, and its tree selects the folder.
        @Test func aSavedTabStartsOnItsFavoritesRowOnlyWhereTheRowIsItsFolders() async throws {
            for onItsFavorite in [true, false] {
                let harness = try ExplorerHarness.windowless()
                let parent = listed(harness, "")
                for name in ["behind-composed", "behind-decomposed"] {
                    #expect(mkdir(parent + "/" + name, 0o755) == 0)
                }
                let composed = DiskPath(parent + "/caf\u{E9}")
                let decomposed = DiskPath(parent + "/cafe\u{301}")
                let disk = TwoSpellingsDisk(
                    parent: parent,
                    folders: [("caf\u{E9}", "behind-composed"), ("cafe\u{301}", "behind-decomposed")])
                harness.services.directoryService = DirectoryService(fileSystem: disk)
                let store = harness.store
                store.update {
                    $0.favorites = [FavoritePreference(path: decomposed, icon: .star)]
                    $0.favoritesInitialized = true
                }
                let path = onItsFavorite ? decomposed : composed
                let session = store.createWindowSession {
                    $0.openTabs = [
                        OpenTabPreference(
                            path: path, treeRootPath: DiskPath(parent), favoritePath: decomposed, viewMode: .list,
                            searchViewMode: .details, sortBy: .name, sortDirection: .asc, includeHidden: false,
                            foldersFirst: true, favoritesExpanded: true, locationsExpanded: true)
                    ]
                    $0.activeTabIndex = 0
                }
                store.addExplorerWindow(
                    id: "window-kept", bounds: StoredWindowState(width: 900, height: 600, maximized: false),
                    session: session)
                let tab = try await harness.openWhatWasKept()
                #expect(await waitUntil { shows(tab.activePane, path.string) })
                let model = tab.sidebarController.model
                let row: TreeItemID = onItsFavorite ? .favorite(decomposed) : .filesystem(composed)
                #expect(await waitUntil { model.selected == row }, "\(onItsFavorite)")
                #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([decomposed]))
                await harness.close()
            }
        }

        // Open in Other Pane on the twin of the folder on screen opens a pane on the twin, not a copy of this pane.
        @Test func openInOtherPaneOnTheTwinOpensTheTwin() async throws {
            let twins = try await twins()
            twins.tab.content.select(paths: [DiskPath(twins.composed + "/two.txt")])
            _ = twins.tab.openSecondPane(at: DiskPath(twins.decomposed))
            try #require(await waitUntil { twins.tab.panes.count == 2 && shows(twins.tab.panes[1], twins.decomposed) })
            #expect(twins.tab.panes[1].content.selection.paths.isEmpty)
            await close(twins.harness)
        }

        // Copy and Move to the other pane go between the twins, which are two folders; with one folder in both panes
        // there is nowhere to send to.
        @Test func copyAndMoveToTheOtherPaneGoBetweenTwinFolders() async throws {
            let twins = try await twins()
            let tab = twins.tab
            let left = tab.activePane
            _ = tab.openSecondPane(at: DiskPath(twins.decomposed))
            #expect(await waitUntil { tab.panes.count == 2 && shows(tab.panes[1], twins.decomposed) })
            tab.activate(left)
            tab.content.select(paths: [DiskPath(twins.composed + "/two.txt")])
            #expect(await waitUntil { tab.commandAvailability()(.copyToOtherPane) })
            #expect(tab.commandAvailability()(.moveToOtherPane))
            await go(tab, to: twins.decomposed)
            tab.content.select(paths: [DiskPath(twins.decomposed + "/two.txt")])
            #expect(await waitUntil { !tab.commandAvailability()(.copyToOtherPane) })
            await close(twins.harness)
        }

        // A Viewer view's file saved under another spelling than the folder holds it (a launch that spelled paths as a
        // `URL` does, or a FAT disk holding it the other way now) is the row the disk says it is, either way round.
        @Test func aSavedViewerFileSpelledOtherwiseIsTheRowTheDiskSaysItIs() async throws {
            for decomposedOnDisk in [false, true] {
                let made = decomposedOnDisk ? try madeDecomposed() : try made()
                let (tab, _) = try await open(made.harness)
                let service = tab.services.directoryService
                await go(tab, to: made.parent)
                let row = await MainWindowController.restoredFile(
                    saved: DiskPath(made.decomposed), in: tab.content, itemPath: { await service.itemPath($0) })
                #expect(bytes([row]) == bytes([DiskPath(made.composed)]))
                await close(made.harness)
            }
        }

        // On a disk that keeps both names, a saved file of one twin that went isn't taken for the other twin's.
        @Test func aSavedViewerFileOfATwinThatWentIsNotTheOtherTwins() async throws {
            let twins = try await twins()
            let parent = DiskPath(twins.composed).parent
            #expect(unlink(parent.string + "/behind-decomposed/two.txt") == 0)
            let service = twins.tab.services.directoryService
            let found = await MainWindowController.restoredFile(
                saved: DiskPath(twins.decomposed + "/two.txt"), in: twins.tab.content,
                itemPath: { await service.itemPath($0) })
            #expect(found == nil)
            let own = await MainWindowController.restoredFile(
                saved: DiskPath(twins.composed + "/two.txt"), in: twins.tab.content,
                itemPath: { await service.itemPath($0) })
            #expect(own == DiskPath(twins.composed + "/two.txt"))
            await close(twins.harness)
        }

        // A folder that can't be read, opened by a favorite saved under the other spelling, is known by the disk's
        // spelling, as a listing would have named it: its path bar's folder menu ticks it.
        @Test func aFolderThatCantBeReadOpenedByTheOtherSpellingIsKnownByItsOwn() async throws {
            let made = try made()
            // Its items can't be listed; its name can still be looked up.
            #expect(chmod(made.composed, 0o311) == 0)
            let store = made.harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(made.decomposed), icon: .star)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(made.harness)
            tab.sidebarController.model.selectItem(.favorite(DiskPath(made.decomposed)))
            #expect(
                await waitUntil { shows(tab.activePane, made.composed) },
                "\(tab.activePane.shownFolderPath.debugDescription)")
            #expect(chmod(made.composed, 0o755) == 0)
            await close(made.harness)
        }

        // On a disk that keeps both names, a link named as a folder's other spelling leads to the folder, but a
        // favorite saved on it is the link's: opening the folder leaves it where it is.
        @Test func aFavoriteOnALinkNamedAsTheFoldersTwinStaysTheLinks() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            #expect(mkdir(parent + "/behind-folder", 0o755) == 0)
            #expect(symlink("behind-folder", parent + "/behind-link") == 0)
            let composed = parent + "/caf\u{E9}"
            let decomposed = parent + "/cafe\u{301}"
            let disk = TwinLinkDisk(
                parent: DiskPath(parent), folder: ("caf\u{E9}", "behind-folder"), link: ("cafe\u{301}", "behind-link"))
            let store = harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(decomposed), icon: .star)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(harness, disk: disk)

            await go(tab, to: composed)
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([decomposed]))
            #expect(tab.sidebarController.isFavorite(DiskPath(decomposed)))
            await close(harness)
        }

        // A home folder the system names by a link is taken over through that link: a favorite of home saved under
        // that name is the folder's once it is listed.
        @Test func aFavoriteOfHomeSavedUnderTheSystemsNameIsTheFoldersOnceItIsListed() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let home = parent + "/home"
            let named = parent + "/named"
            #expect(mkdir(home, 0o755) == 0)
            #expect(symlink(home, named) == 0)
            BrowserPane.savedHome = SavedSpellings.Home(system: DiskPath(named), real: DiskPath(home))
            let store = harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: DiskPath(named), icon: .home)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(harness)

            await go(tab, to: home)
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([home]))
            await close(harness)
        }

        // The same for the system's name for home with an accent, saved as a `URL` spells it: the link, by that
        // spelling too, is home's.
        @Test func aFavoriteOfHomeSavedUnderTheSystemsAccentedNameAsAURLSpellsItIsTheFolders() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let home = parent + "/home"
            // symlink(2) keeps the name as given.
            let named = parent + "/n\u{E9}"
            #expect(mkdir(home, 0o755) == 0)
            #expect(symlink(home, named) == 0)
            let saved = try #require(DiskPath(named).asAURLSpells())
            #expect(!samePath(saved.string, named))
            BrowserPane.savedHome = SavedSpellings.Home(system: DiskPath(named), real: DiskPath(home))
            let store = harness.store
            store.update {
                $0.favorites = [FavoritePreference(path: saved, icon: .home)]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(harness)

            await go(tab, to: home)
            #expect(bytes(store.preferences().favorites.map(\.path)) == bytes([home]))
            await close(harness)
        }

        // A home folder the system names by a link: a favorite saved under that name is the folder's once it is
        // listed, by either path. A favorite that is itself a link to a folder stays the link it is.
        @Test func aFavoriteSavedUnderTheSystemsNameForHomeIsTheFoldersOnceItIsListed() async throws {
            let harness = try ExplorerHarness.windowless()
            let parent = listed(harness, "")
            let home = parent + "/home"
            let named = parent + "/named"
            for folder in [home, home + "/Desktop", home + "/Documents"] { #expect(mkdir(folder, 0o755) == 0) }
            #expect(symlink(home, named) == 0)
            let link = parent + "/shortcut"
            #expect(symlink(parent + "/Alpha", link) == 0)
            BrowserPane.savedHome = SavedSpellings.Home(system: DiskPath(named), real: DiskPath(home))
            let store = harness.store
            store.update {
                $0.favorites = [
                    FavoritePreference(path: DiskPath(named + "/Desktop"), icon: .desktop),
                    FavoritePreference(path: DiskPath(named + "/Documents"), icon: .documents),
                    FavoritePreference(path: DiskPath(link), icon: .folder),
                ]
                $0.favoritesInitialized = true
            }
            let (tab, _) = try await open(harness)
            let sidebar = tab.sidebarController

            // By its row, which asks for the path saved.
            sidebar.model.selectItem(.favorite(DiskPath(named + "/Desktop")))
            #expect(await waitUntil { shows(tab.activePane, home + "/Desktop") })
            #expect(
                bytes(store.preferences().favorites.map(\.path))
                    == bytes([home + "/Desktop", named + "/Documents", link]))
            #expect(await waitUntil { bytes([sidebar.model.selected?.favoritePath]) == bytes([home + "/Desktop"]) })
            #expect(sidebar.isFavorite(DiskPath(home + "/Desktop")))

            // By the folder's own path.
            await go(tab, to: home + "/Documents")
            #expect(
                bytes(store.preferences().favorites.map(\.path))
                    == bytes([home + "/Desktop", home + "/Documents", link]))

            // A link opens the folder it leads to, and the favorite is still the link.
            sidebar.model.selectItem(.favorite(DiskPath(link)))
            #expect(await waitUntil { shows(tab.activePane, parent + "/Alpha") })
            #expect(bytes([store.preferences().favorites.last?.path]) == bytes([link]))
            await close(harness)
        }
    }
}

/// A disk that keeps "café" twice: one spelling a folder, the other a link to it. Each stands on an item of the real
/// disk named otherwise, as a Mac's own disk can't keep both names.
private final class TwinLinkDisk: ExplorerFileSystem, @unchecked Sendable {
    private let real = NativeFileSystem()
    private let parent: DiskPath
    private let folder: (name: String, behind: String)
    private let link: (name: String, behind: String)

    init(parent: DiskPath, folder: (name: String, behind: String), link: (name: String, behind: String)) {
        self.parent = parent
        self.folder = folder
        self.link = link
    }

    /// `path` with the part named `name` in place of `from`'s, when it is at or inside it.
    private func swapped(_ path: DiskPath, from: String, to: String) -> DiskPath? {
        let own = parent.appending(from)
        guard path.isAtOrInside(own) else { return nil }
        let rest = path.string.utf8.index(path.string.utf8.startIndex, offsetBy: own.string.utf8.count)
        return DiskPath(parent.appending(to).string + path.string[rest...])
    }

    /// The item of the real disk that stands behind `path`.
    private func behind(_ path: DiskPath) -> DiskPath {
        swapped(path, from: folder.name, to: folder.behind) ?? swapped(path, from: link.name, to: link.behind) ?? path
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        var records = try real.readDirectory(behind(path))
        guard path == parent else { return records }
        for index in records.indices {
            if DiskPath(records[index].name) == DiskPath(folder.behind) { records[index].name = folder.name }
            if DiskPath(records[index].name) == DiskPath(link.behind) { records[index].name = link.name }
        }
        return records
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(behind(path)) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(behind(path)) }

    /// The link leads to the folder; the folder is where it is.
    func realpath(_ path: DiskPath) throws -> DiskPath {
        _ = try real.stat(behind(path))
        if let through = swapped(path, from: link.name, to: folder.name) { return through }
        if swapped(path, from: folder.name, to: folder.name) != nil { return path }
        return try real.realpath(path)
    }
}
