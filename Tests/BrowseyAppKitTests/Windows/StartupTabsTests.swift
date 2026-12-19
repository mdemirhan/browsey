import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@Suite struct StartupTabsTests {
    private static let home = "/Users/demo"

    // A tab saved on a favorite removed since opens as the folder it is.
    @Test func aRemovedFavoriteOpensAsItsFolder() throws {
        var preferences = AppPreferences.defaults()
        preferences.favoritesInitialized = true
        preferences.favorites = [FavoritePreference(path: "/kept", icon: .home)]
        func tab(_ favorite: String) -> StartupTab {
            StartupTab(
                path: DiskPath(favorite), rootPath: DiskPath(favorite), favoritePath: DiskPath(favorite),
                viewMode: preferences.viewMode,
                searchViewMode: preferences.searchViewMode, sortBy: preferences.sortBy,
                sortDirection: preferences.sortDirection, includeHidden: preferences.includeHidden,
                foldersFirst: preferences.foldersFirst, favoritesExpanded: preferences.favoritesExpanded,
                locationsExpanded: preferences.locationsExpanded)
        }
        #expect(StartupTabs.withoutRemovedFavorite(tab("/kept"), preferences).favoritePath == "/kept")
        #expect(StartupTabs.withoutRemovedFavorite(tab("/gone"), preferences).favoritePath == nil)
        // Before the favorites are first made, nothing can be said about them.
        preferences.favoritesInitialized = false
        #expect(StartupTabs.withoutRemovedFavorite(tab("/gone"), preferences).favoritePath == "/gone")
    }

    // A tab that waits behind the one in front is left out when its folder is gone. One with two panes stays while
    // either pane's folder is there: with the first one's gone, it opens with its second pane alone.
    @Test func aWaitingTabWhoseFirstPanesFolderIsGoneStaysOnItsSecondPane() throws {
        func tab(_ path: String, second: String? = nil) -> StartupTab {
            var tab = StartupTab(
                path: DiskPath(path), rootPath: DiskPath(Self.home), favoritePath: DiskPath(path), viewMode: .list,
                searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: false,
                locationsExpanded: true)
            if let second {
                // Its second pane in the Viewer view, following the first pane's selection; its tree filtering by
                // what names contain.
                tab.secondPane = OpenPanePreference(
                    path: DiskPath(second), viewMode: .icons, searchViewMode: .list, sortBy: .modified,
                    sortDirection: .desc,
                    includeHidden: true, foldersFirst: false,
                    viewer: ViewerPreference(
                        follows: true, path: DiskPath(second + "/notes.md"), preview: false, editing: true,
                        before: .list))
                tab.activePane = 1
                tab.paneSplit = 0.7
                tab.treeFilterMode = .contains
            }
            return tab
        }
        let waiting = [
            tab("/Users/demo/there"), tab("/Users/demo/gone"),
            tab("/Users/demo/gone", second: "/Users/demo/Projects/app"),
            tab("/Users/demo/there", second: "/Users/demo/gone"), tab("/Users/demo/gone", second: "/Users/demo/gone"),
        ]
        var asked: [[String]] = []

        let kept = StartupTabs.waitingTabs(waiting, homePath: DiskPath(Self.home)) { paths in
            asked.append(paths.map(\.string))
            return paths.map { $0 != "/Users/demo/gone" }
        }

        // Every folder is asked about in one go.
        #expect(asked.count == 1)
        #expect(
            kept.map { $0?.path } == ["/Users/demo/there", nil, "/Users/demo/Projects/app", "/Users/demo/there", nil])
        #expect(kept[0] == waiting[0])
        // A second pane whose folder is gone finds the folder above it when the tab is shown.
        #expect(kept[3] == waiting[3])
        let survivor = try #require(kept[2])
        #expect(survivor.secondPane == nil)
        #expect(survivor.activePane == nil)
        #expect(survivor.paneSplit == nil)
        #expect(survivor.favoritePath == nil)
        #expect(survivor.rootPath == DiskPath(Self.home))
        #expect(survivor.viewMode == .icons)
        #expect(survivor.searchViewMode == .list)
        #expect(survivor.sortBy == .modified)
        #expect(survivor.sortDirection == .desc)
        #expect(survivor.includeHidden)
        #expect(!survivor.foldersFirst)
        #expect(!survivor.favoritesExpanded)
        // Its Viewer view comes back on its own selection, as it was otherwise, and the tree filters as it did.
        #expect(
            survivor.viewer
                == ViewerPreference(
                    path: "/Users/demo/Projects/app/notes.md", preview: false, editing: true, before: .list))
        #expect(survivor.viewer?.follows == false)
        #expect(survivor.treeFilterMode == .contains)
    }

    /// The single view a window opens with when no tabs were saved.
    private func single(
        restore: Bool, last: String?, favorite: String?, root: String?, startupFolder: String? = nil
    ) -> StartupTab? {
        var preferences = AppPreferences.defaults()
        preferences.restoreSessionOnStartup = restore
        preferences.lastVisitedPath = last.map(DiskPath.init)
        preferences.lastVisitedFavoritePath = favorite.map(DiskPath.init)
        preferences.treeRootPath = root.map(DiskPath.init)
        preferences.openTabs = []
        let resolved = StartupTabs.resolve(
            preferences, homePath: DiskPath(Self.home), startupFolderPath: startupFolder.map(DiskPath.init),
            restoreTabs: false)
        #expect(resolved.tabs.count == 1)
        #expect(resolved.activeIndex == 0)
        return resolved.tabs.first
    }

    private func expect(
        _ tab: StartupTab?, path: String, root: String, favorite: String?,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        #expect(tab?.path == DiskPath(path), sourceLocation: sourceLocation)
        #expect(tab?.rootPath == DiskPath(root), sourceLocation: sourceLocation)
        #expect(tab?.favoritePath == favorite.map(DiskPath.init), sourceLocation: sourceLocation)
    }

    @Test func keepsAHandPickedTreeRootWhenTheLastVisitedFolderIsInsideIt() {
        let tab = single(
            restore: true, last: "/Users/demo/projects/browsey", favorite: nil, root: "/Users/demo/projects")
        expect(tab, path: "/Users/demo/projects/browsey", root: "/Users/demo/projects", favorite: nil)
    }

    @Test func keepsAHandPickedTreeRootThatIsTheLastVisitedFolderItself() {
        let tab = single(restore: true, last: "/Applications", favorite: nil, root: "/Applications")
        expect(tab, path: "/Applications", root: "/Applications", favorite: nil)
    }

    @Test func usesHomeAsTheTreeRootWhenTheLastVisitedFolderIsInsideHomeButOutsideTheSavedRoot() {
        let tab = single(restore: true, last: "/Users/demo/Documents", favorite: nil, root: "/Users/demo/projects")
        expect(tab, path: "/Users/demo/Documents", root: "/Users/demo", favorite: nil)
    }

    @Test func usesSlashAsTheTreeRootWhenTheLastVisitedFolderIsAboveHomeAndOutsideTheSavedRoot() {
        let tab = single(restore: true, last: "/Applications", favorite: nil, root: "/Users/demo/projects")
        expect(tab, path: "/Applications", root: "/", favorite: nil)
    }

    @Test func usesThePersistedSlashRootWhenRestoringAPathInsideHome() {
        let tab = single(
            restore: true, last: "/Users/demo/Documents", favorite: "/Users/demo/Documents", root: "/")
        expect(tab, path: "/Users/demo/Documents", root: "/", favorite: "/Users/demo/Documents")
    }

    @Test func usesTheExplicitStartupFolderInsteadOfTheLastVisitedFolder() {
        let tab = single(
            restore: true, last: "/Users/demo/projects/browsey", favorite: "/Users/demo/projects/browsey",
            root: "/Users/demo/projects", startupFolder: "/Applications")
        expect(tab, path: "/Applications", root: "/", favorite: nil)
    }

    @Test func usesHomeAsTheTreeRootWhenTheExplicitStartupFolderIsInsideHome() {
        let tab = single(
            restore: false, last: nil, favorite: nil, root: "/Users/demo/projects",
            startupFolder: "/Users/demo/src/browsey")
        expect(tab, path: "/Users/demo/src/browsey", root: "/Users/demo", favorite: nil)
    }

    @Test func startsAtHomeWhenTheLastSessionIsNotReopened() {
        let tab = single(
            restore: false, last: "/Users/demo/projects/browsey", favorite: "/Users/demo/projects/browsey",
            root: "/Users/demo/projects")
        expect(tab, path: "/Users/demo", root: "/Users/demo", favorite: nil)
    }

    // The favorite's row is kept for a tab on the favorite's own spelling only: the row a pane keeps as it opens is
    // the folder it opens on (`BrowserPane.openKeepingFavoriteRow`), byte for byte.
    @Test func aFavoriteSavedInTheOtherSpellingIsNotTheTabsRow() {
        let composed = "/Users/demo/Caf\u{E9}"
        let decomposed = "/Users/demo/Cafe\u{301}"
        expect(
            single(restore: true, last: composed, favorite: composed, root: "/Users/demo"), path: composed,
            root: "/Users/demo", favorite: composed)
        expect(
            single(restore: true, last: composed, favorite: decomposed, root: "/Users/demo"), path: composed,
            root: "/Users/demo", favorite: nil)
    }

    // A tab saved by a launch that spelled home otherwise (as a `URL` does, the accent apart) outside home, its tree at
    // home: the tree stays at home as the disk spells it, and so does a tab on the Trash, whose refusal is then known.
    @Test func aTreeRootSavedAsHomeInAnotherSpellingStaysHome() {
        let real = DiskPath("/Volumes/Donn\u{E9}es/demo")
        let saved = SavedSpellings.Home(system: "/Users/demo", real: real)
        func tab(_ path: DiskPath, root: DiskPath?) -> OpenTabPreference {
            OpenTabPreference(
                path: path, treeRootPath: root, favoritePath: nil, viewMode: .list, searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
                locationsExpanded: true)
        }
        let start = StartupTabs.startupTab(
            tab("/tmp/x", root: "/Volumes/Donne\u{301}es/demo"), homePath: real, savedHome: saved)
        #expect(start.rootPath == real)
        let trash = StartupTabs.startupTab(
            tab("/Volumes/Donne\u{301}es/demo/.Trash", root: nil), homePath: real, savedHome: saved)
        #expect(trash.path == real.appending(".Trash"))
        #expect(
            FolderReadFailure.isTrashRefused(
                path: trash.path,
                error: FolderReadFailure.readError(ExplorerError.system(code: EPERM, path: "/x/.Trash")), homePath: real
            ))
    }

    // A tab saved on a favorite under an earlier spelling of home keeps its favorite at launch: the favorite, still
    // saved so until its folder is listed, comes back under home as the tab does.
    @Test func aTabOnAFavoriteSavedUnderAnEarlierSpellingOfHomeKeepsIt() {
        let real = DiskPath("/Volumes/Data/demo")
        let saved = SavedSpellings.Home(system: "/Users/demo", real: real)
        var preferences = AppPreferences.defaults()
        preferences.favoritesInitialized = true
        preferences.favorites = [FavoritePreference(path: "/Users/demo/Work", icon: .folder)]
        let tab = OpenTabPreference(
            path: "/Users/demo/Work", treeRootPath: "/Users/demo", favoritePath: "/Users/demo/Work", viewMode: .list,
            searchViewMode: .details, sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true,
            favoritesExpanded: true, locationsExpanded: true)
        let start = StartupTabs.startupTab(tab, homePath: real, savedHome: saved)
        #expect(start.favoritePath == real.appending("Work"))
        #expect(
            StartupTabs.withoutRemovedFavorite(start, preferences, savedHome: saved).favoritePath == start.favoritePath)
        #expect(StartupTabs.withoutRemovedFavorite(start, preferences).favoritePath == nil)
        // A favorite taken out since is dropped, whichever spelling of home it was saved under.
        preferences.favorites = [FavoritePreference(path: "/Users/demo/Other", icon: .folder)]
        #expect(StartupTabs.withoutRemovedFavorite(start, preferences, savedHome: saved).favoritePath == nil)
        preferences.favorites = []
        #expect(StartupTabs.withoutRemovedFavorite(start, preferences, savedHome: saved).favoritePath == nil)
        // A folder of another user whose name starts as home's does isn't home's.
        preferences.favorites = [FavoritePreference(path: "/Users/demolition/Work", icon: .folder)]
        #expect(StartupTabs.withoutRemovedFavorite(start, preferences, savedHome: saved).favoritePath == nil)
    }

    @Test func restoresASelectedFavoritePathWhenTheRestoredFolderExactlyMatchesIt() {
        let tab = single(
            restore: true, last: "/Users/demo/Documents", favorite: "/Users/demo/Documents", root: "/Users/demo")
        expect(tab, path: "/Users/demo/Documents", root: "/Users/demo", favorite: "/Users/demo/Documents")
    }

    // The folders a launch looks at beforehand for its windows' waiting tabs are those the waiting tabs' rule asks
    // about, in its order: each tab's, and its second pane's where it has one.
    @Test func theFoldersAskedBeforehandAreThoseTheWaitingTabsAskFor() {
        let home = "/Users/demo"
        func tab(_ path: String) -> StartupTab {
            StartupTab(
                path: DiskPath(path), rootPath: DiskPath(home), favoritePath: nil, viewMode: .list,
                searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: false,
                locationsExpanded: true)
        }
        var twoPanes = tab("/Users/demo/one")
        twoPanes.secondPane = OpenPanePreference(
            path: "/Users/demo/two", viewMode: .icons, searchViewMode: .list, sortBy: .name, sortDirection: .asc,
            includeHidden: false, foldersFirst: true)
        var emptySecond = tab("/Users/demo/three")
        emptySecond.secondPane = OpenPanePreference(
            path: "", viewMode: .icons, searchViewMode: .list, sortBy: .name, sortDirection: .asc,
            includeHidden: false, foldersFirst: true)
        let tabs = [tab("/Users/demo/a"), twoPanes, emptySecond, tab("/Volumes/Backup/b")]
        var asked: [DiskPath] = []
        _ = StartupTabs.waitingTabs(tabs, homePath: DiskPath(home)) { paths in
            asked = paths
            return paths.map { _ in true }
        }
        #expect(
            asked == ["/Users/demo/a", "/Users/demo/one", "/Users/demo/two", "/Users/demo/three", "/Volumes/Backup/b"])
        #expect(StartupTabs.askedPaths(tabs) == asked)
    }

    // A tab on no folder has no folder asked about before the launch: it isn't kept on one, and the tabs after it are
    // asked about in their order. Saved, an empty path is no folder.
    @Test func aTabOnNoFolderIsNotAskedAboutAndIsSavedWithNone() {
        let home = "/Users/demo"
        func tab(_ path: DiskPath?) -> StartupTab {
            StartupTab(
                path: path, rootPath: DiskPath(home), favoritePath: nil, viewMode: .list, searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: false,
                locationsExpanded: true)
        }
        let tabs = [tab(nil), tab("/Users/demo/a")]
        #expect(StartupTabs.askedPaths(tabs) == ["/Users/demo/a"])
        let kept = StartupTabs.waitingTabs(tabs, homePath: DiskPath(home)) { paths in paths.map { _ in true } }
        #expect(kept[0] == nil)
        #expect(kept[1]?.path == "/Users/demo/a")
        #expect(tab(DiskPath("")).openTab.path == nil)
        #expect(tab(nil).openTab.path == nil)
        #expect(tab("/Users/demo/a").openTab.path == "/Users/demo/a")
    }

    // MARK: A window view's tab not shown yet

    private static let waitsFor = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: "/Users/demo/Pictures"))

    // What a tab not shown yet waits to take goes with it from its saved state to the tab the window starts with, and
    // back; with its second pane alone too.
    @Test func whatATabWaitsForGoesWithItBothWays() {
        let saved = Self.savedTab("/Users/demo/work") {
            $0.keepsWaiting = Self.waitsFor
            $0.secondPane = OpenPanePreference(
                path: "/Users/demo/Projects", viewMode: .icons, searchViewMode: .list, sortBy: .name,
                sortDirection: .asc, includeHidden: false, foldersFirst: true)
        }
        let start = StartupTabs.startupTab(saved, homePath: DiskPath(Self.home))
        #expect(start.keepsWaiting == Self.waitsFor)
        #expect(start.openTab.keepsWaiting == Self.waitsFor)
        #expect(StartupTabs.onSecondPane(start, homePath: DiskPath(Self.home))?.keepsWaiting == Self.waitsFor)
        #expect(
            StartupTabs.startupTab(Self.savedTab("/Users/demo/work"), homePath: DiskPath(Self.home)).keepsWaiting == nil
        )
    }

    // A tab not shown yet whose folder is gone by the next launch isn't on its folder: it waits at Home for the folders
    // it takes once shown. One that takes no folders of its own is let go, as any tab whose folder is gone.
    @Test func aTabNotShownYetWhoseFolderIsGoneWaitsAtHome() throws {
        func start(_ keeps: TabViewKeeps?, second: String? = nil) -> StartupTab {
            StartupTabs.startupTab(
                Self.savedTab("/Users/demo/gone") {
                    $0.keepsWaiting = keeps
                    $0.favoritePath = "/Users/demo/gone"
                    $0.viewMode = .viewer
                    $0.viewer = ViewerPreference(path: "/Users/demo/gone/a.jpg", before: .details)
                    if let second {
                        $0.secondPane = OpenPanePreference(
                            path: DiskPath(second), viewMode: .icons, searchViewMode: .list, sortBy: .name,
                            sortDirection: .asc,
                            includeHidden: false, foldersFirst: true)
                        $0.activePane = 1
                    }
                }, homePath: DiskPath(Self.home))
        }
        let tabs = [
            start(Self.waitsFor), start(TabViewKeeps(panes: 2)), start(nil),
            start(Self.waitsFor, second: "/Users/demo/gone"),
        ]
        let kept = StartupTabs.waitingTabs(tabs, homePath: DiskPath(Self.home)) { paths in
            paths.map { $0 != "/Users/demo/gone" }
        }
        let home = try #require(kept[0])
        #expect(home.path == DiskPath(Self.home) && home.rootPath == DiskPath(Self.home) && home.favoritePath == nil)
        #expect(home.keepsWaiting == Self.waitsFor)
        // In the Viewer view on no file, going back to the view it went back to.
        #expect(home.viewMode == .viewer && home.viewer?.path == nil && home.viewer?.before == .details)
        #expect(kept[1] == nil && kept[2] == nil)
        let both = try #require(kept[3])
        #expect(both.path == DiskPath(Self.home) && both.secondPane == nil && both.activePane == nil)
    }

    // A folder the app is launched with is shown in a tab of its own, not by a tab not shown yet that started there: it
    // goes elsewhere once shown.
    @Test func theLaunchFolderIsntATabNotShownYet() throws {
        var preferences = Self.preferences
        preferences.openTabs[0].keepsWaiting = Self.waitsFor
        let resolved = resolve(preferences, startupFolder: "/Users/demo/work")
        try #require(resolved.tabs.count == 4 && resolved.activeIndex == 3)
        #expect(resolved.tabs[3].path == "/Users/demo/work" && resolved.tabs[3].keepsWaiting == nil)
        #expect(resolved.tabs[0].keepsWaiting == Self.waitsFor)
    }

    // MARK: The tabs a window starts with

    private static func savedTab(_ path: String?, _ change: (inout OpenTabPreference) -> Void = { _ in })
        -> OpenTabPreference
    {
        var tab = OpenTabPreference(
            path: path.map(DiskPath.init), treeRootPath: "/Users/demo", favoritePath: nil, viewMode: .list,
            searchViewMode: .details,
            sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
            locationsExpanded: true)
        change(&tab)
        return tab
    }

    private static var preferences: AppPreferences {
        var preferences = AppPreferences.defaults()
        preferences.restoreSessionOnStartup = true
        preferences.openTabs = [
            savedTab("/Users/demo/work") {
                $0.viewMode = .details
                $0.sortBy = .size
                $0.sortDirection = .desc
                $0.includeHidden = true
                $0.foldersFirst = false
                $0.favoritesExpanded = false
                $0.locationsExpanded = false
            },
            savedTab("/Users/demo/Documents") { $0.favoritePath = "/Users/demo/Documents" },
            savedTab("/Volumes/Backup") { $0.treeRootPath = "/" },
        ]
        preferences.activeTabIndex = 1
        preferences.lastVisitedPath = "/Users/demo/Documents"
        preferences.lastVisitedFavoritePath = "/Users/demo/Documents"
        preferences.treeRootPath = "/Users/demo"
        preferences.viewMode = .list
        preferences.searchViewMode = .details
        preferences.sortBy = .name
        preferences.sortDirection = .asc
        preferences.includeHidden = false
        preferences.foldersFirst = true
        preferences.favoritesExpanded = true
        preferences.locationsExpanded = false
        return preferences
    }

    private static func startup(
        _ path: String, root: String, favorite: String? = nil, viewMode: ExplorerViewMode = .list,
        sortBy: SortByPreference = .name, sortDirection: SortDirectionPreference = .asc, includeHidden: Bool = false,
        foldersFirst: Bool = true, favoritesExpanded: Bool = true, locationsExpanded: Bool = true
    ) -> StartupTab {
        StartupTab(
            path: DiskPath(path), rootPath: DiskPath(root), favoritePath: favorite.map(DiskPath.init),
            viewMode: viewMode, searchViewMode: .details,
            sortBy: sortBy, sortDirection: sortDirection, includeHidden: includeHidden, foldersFirst: foldersFirst,
            favoritesExpanded: favoritesExpanded, locationsExpanded: locationsExpanded)
    }

    private func resolve(
        _ preferences: AppPreferences, startupFolder: String? = nil, restoreTabs: Bool = false
    ) -> (tabs: [StartupTab], activeIndex: Int) {
        StartupTabs.resolve(
            preferences, homePath: DiskPath(Self.home), startupFolderPath: startupFolder.map(DiskPath.init),
            restoreTabs: restoreTabs)
    }

    @Test func bringsEveryTabBackAtItsOwnFolderWithItsOwnView() {
        let resolved = resolve(Self.preferences)
        #expect(resolved.activeIndex == 1)
        #expect(
            resolved.tabs == [
                Self.startup(
                    "/Users/demo/work", root: "/Users/demo", viewMode: .details, sortBy: .size, sortDirection: .desc,
                    includeHidden: true, foldersFirst: false, favoritesExpanded: false, locationsExpanded: false),
                Self.startup("/Users/demo/Documents", root: "/Users/demo", favorite: "/Users/demo/Documents"),
                // Saved with the tree at Macintosh HD: another disk is shown from its own top.
                Self.startup("/Volumes/Backup", root: "/Volumes/Backup"),
            ])
    }

    @Test func opensASingleViewAtHomeWhenTheLastSessionIsNotReopened() {
        var off = Self.preferences
        off.restoreSessionOnStartup = false
        // Not reopening the session: the window's sidebar.
        #expect(resolve(off).tabs == [Self.startup("/Users/demo", root: "/Users/demo", locationsExpanded: false)])

        // No tabs were saved yet (the first launch with tabs): the last folder, in one view.
        var none = Self.preferences
        none.openTabs = []
        let resolved = resolve(none)
        #expect(resolved.activeIndex == 0)
        #expect(resolved.tabs.map(\.path) == ["/Users/demo/Documents"])
        #expect(resolved.tabs.first?.favoritePath == "/Users/demo/Documents")
    }

    @Test func showsAFolderTheAppWasLaunchedWithInARestoredTabOrInANewOne() {
        #expect(resolve(Self.preferences, startupFolder: "/Users/demo/work").activeIndex == 0)
        let launched = resolve(Self.preferences, startupFolder: "/Users/demo/Pictures")
        #expect(launched.activeIndex == 3)
        #expect(launched.tabs.count == 4)
        #expect(launched.tabs.last?.path == "/Users/demo/Pictures")
        #expect(launched.tabs.last?.rootPath == "/Users/demo")
    }

    @Test func opensTheTabsAWindowWasGivenWhateverTheSettingSays() {
        var off = Self.preferences
        off.restoreSessionOnStartup = false
        #expect(resolve(off).tabs.count == 1)
        let given = resolve(off, restoreTabs: true)
        #expect(given.activeIndex == 1)
        #expect(given.tabs.map(\.path) == ["/Users/demo/work", "/Users/demo/Documents", "/Volumes/Backup"])
    }

    @Test func fallsBackToTheLastTabWhenTheSavedActiveTabIsOutOfRange() {
        var outOfRange = Self.preferences
        outOfRange.activeTabIndex = 9
        #expect(resolve(outOfRange).activeIndex == 2)
        var pathless = Self.preferences
        pathless.openTabs = [Self.savedTab(nil)]
        #expect(resolve(pathless).tabs.first?.path == "/Users/demo")
        #expect(resolve(pathless).tabs.first?.rootPath == "/Users/demo")
    }

    // A tab keeps what its panes group folders and search results by: saved, read back, and on its second pane alone.
    @Test func aTabKeepsItsPanesGroupings() throws {
        var tab = StartupTab(
            path: "/a", rootPath: DiskPath(Self.home), favoritePath: nil, viewMode: .list, searchViewMode: .details,
            sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
            locationsExpanded: true, groupBy: .modified, searchGroupBy: .folder, groupReversed: true)
        tab.secondPane = OpenPanePreference(
            path: "/b", viewMode: .icons, searchViewMode: .list, sortBy: .size, sortDirection: .desc,
            includeHidden: false, foldersFirst: true, groupBy: .tags, searchGroupBy: .kind, searchGroupReversed: true)
        let saved = tab.openTab
        #expect(saved.groupBy == .modified && saved.searchGroupBy == .folder)
        let back = StartupTabs.startupTab(saved, homePath: DiskPath(Self.home))
        #expect(back.groupBy == .modified && back.searchGroupBy == .folder && back.groupReversed)
        let second = try #require(StartupTabs.onSecondPane(back, homePath: DiskPath(Self.home)))
        #expect(second.groupBy == .tags && second.searchGroupBy == .kind && second.searchGroupReversed)
        // A tab saved without groups starts without.
        var plain = saved
        plain.groupBy = nil
        plain.searchGroupBy = nil
        #expect(StartupTabs.startupTab(plain, homePath: DiskPath(Self.home)).groupBy == GroupByPreference.none)
    }
}
