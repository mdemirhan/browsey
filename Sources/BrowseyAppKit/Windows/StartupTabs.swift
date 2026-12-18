import BrowseyFoundation
import Foundation

/// A tab as the window opens it: where it starts and how it shows its folder (`StartupTab`).
public struct StartupTab: Equatable, Sendable {
    public var path: String
    public var rootPath: String
    public var favoritePath: String?
    public var viewMode: ExplorerViewMode
    public var searchViewMode: ExplorerViewMode
    public var sortBy: SortByPreference
    public var sortDirection: SortDirectionPreference
    public var includeHidden: Bool
    public var foldersFirst: Bool
    public var favoritesExpanded: Bool
    public var locationsExpanded: Bool
    /// The tab's second pane, its active pane and where the divider sits, while it shows two.
    public var secondPane: OpenPanePreference? = nil
    public var activePane: Int? = nil
    public var paneSplit: Double? = nil
    /// The sizes its pane shows its views at; nil to start from the app's.
    public var viewSizes: PaneViewSizes? = nil
    /// How typing filters its pane's folders, for a pane that comes back; nil for a new one, which starts with the
    /// mode chosen last.
    public var filterMode: NameMatchMode? = nil
    /// What its pane groups folders by, and search results by.
    public var groupBy: GroupByPreference = .none
    public var searchGroupBy: GroupByPreference = .none
    public var groupReversed = false
    public var searchGroupReversed = false
    /// Its first pane's Viewer view.
    public var viewer: ViewerPreference? = nil
    /// Its first pane's filter bar and what is chosen in it.
    public var filters: PaneFilters? = nil
    /// How typing filters its folder tree; nil for a new tab, which starts with the mode chosen last in any tree.
    public var treeFilterMode: NameMatchMode? = nil
    /// What a window view's tab not shown yet takes once it is first shown, brought back from the last launch.
    public var keepsWaiting: TabViewKeeps? = nil

    /// The tab as it is saved between launches.
    public var openTab: OpenTabPreference {
        OpenTabPreference(
            // path-border
            path: path.isEmpty ? nil : DiskPath(path), treeRootPath: rootPath.isEmpty ? nil : DiskPath(rootPath),
            favoritePath: favoritePath.map(DiskPath.init), viewMode: viewMode, searchViewMode: searchViewMode,
            sortBy: sortBy,  // path-border
            sortDirection: sortDirection, includeHidden: includeHidden, foldersFirst: foldersFirst,
            favoritesExpanded: favoritesExpanded, locationsExpanded: locationsExpanded, secondPane: secondPane,
            activePane: activePane, paneSplit: paneSplit, viewSizes: viewSizes, filterMode: filterMode,
            groupBy: groupBy, searchGroupBy: searchGroupBy, groupReversed: groupReversed,
            searchGroupReversed: searchGroupReversed, viewer: viewer, filters: filters,
            treeFilterMode: treeFilterMode, keepsWaiting: keepsWaiting)
    }
}

public enum StartupTabs {
    /// Whether `path` is `rootPath` or inside it, compared byte for byte; everything is inside `/`.
    static func isPathWithinRoot(_ path: String, _ rootPath: String) -> Bool {
        if rootPath == "/" { return true }
        return path.utf16.elementsEqual(rootPath.utf16) || path.utf16.starts(with: (rootPath + "/").utf16)
    }

    static func persistedRoot(_ persistedRootPath: String?, homePath: String, startupPath: String) -> String {
        let volumeRoot = ExplorerTabs.volumeRootPath(startupPath)
        // The startup disk's tree holds its own folders only: a folder on another disk is shown from that disk's top.
        if let persistedRootPath, persistedRootPath == homePath || (persistedRootPath == "/" && volumeRoot == "/") {
            return persistedRootPath
        }
        // A folder the tree was rooted at by hand is kept while the startup folder is inside it.
        if let persistedRootPath, !persistedRootPath.isEmpty, persistedRootPath != "/",
            isPathWithinRoot(startupPath, persistedRootPath)
        {
            return persistedRootPath
        }
        return isPathWithinRoot(startupPath, homePath) ? homePath : volumeRoot
    }

    /// A saved tab in its folder, with the tree rooted where it was when the folder is still inside it.
    public static func startupTab(_ tab: OpenTabPreference, homePath: String) -> StartupTab {
        var start = firstPane(tab, homePath: homePath)
        start.secondPane = tab.secondPane
        start.activePane = tab.activePane
        start.paneSplit = tab.paneSplit
        start.viewSizes = tab.viewSizes
        start.filterMode = tab.filterMode
        start.groupBy = tab.groupBy ?? .none
        start.searchGroupBy = tab.searchGroupBy ?? .none
        start.groupReversed = tab.groupReversed == true
        start.searchGroupReversed = tab.searchGroupReversed == true
        start.viewer = tab.viewer
        start.filters = tab.filters
        start.treeFilterMode = tab.treeFilterMode
        start.keepsWaiting = tab.keepsWaiting
        return start
    }

    private static func firstPane(_ tab: OpenTabPreference, homePath: String) -> StartupTab {
        guard let path = tab.path, !path.string.isEmpty else {
            return StartupTab(
                path: homePath, rootPath: homePath, favoritePath: nil, viewMode: tab.viewMode,
                searchViewMode: tab.searchViewMode, sortBy: tab.sortBy, sortDirection: tab.sortDirection,
                includeHidden: tab.includeHidden, foldersFirst: tab.foldersFirst,
                favoritesExpanded: tab.favoritesExpanded, locationsExpanded: tab.locationsExpanded)
        }
        return StartupTab(
            path: path.string,
            // path-border
            rootPath: persistedRoot(tab.treeRootPath?.string, homePath: homePath, startupPath: path.string),
            favoritePath: tab.favoritePath == path ? path.string : nil, viewMode: tab.viewMode,  // path-border
            searchViewMode: tab.searchViewMode, sortBy: tab.sortBy, sortDirection: tab.sortDirection,
            includeHidden: tab.includeHidden, foldersFirst: tab.foldersFirst,
            favoritesExpanded: tab.favoritesExpanded, locationsExpanded: tab.locationsExpanded)
    }

    /// The folders `waitingTabs` looks at for `tabs`, in the order it asks for them: each tab's, and its second pane's.
    static func askedPaths(_ tabs: [StartupTab]) -> [String] {
        tabs.flatMap { tab in [tab.path] + (secondPanePath(of: tab).map { [$0] } ?? []) }
    }

    private static func secondPanePath(of tab: StartupTab) -> String? {
        guard let path = tab.secondPane?.path, !path.string.isEmpty else { return nil }
        return path.string  // path-border
    }

    /// The tabs that wait unread behind the one in front, as they open: one whose folder is gone is left out (nil).
    /// One with two panes whose first pane's folder is gone, and whose second pane's is there, stays, with that pane
    /// alone. `keeps` says of each folder whether a tab may wait on it, all of them asked at once (`askedPaths`).
    public static func waitingTabs(_ tabs: [StartupTab], homePath: String, keeps: ([String]) -> [Bool]) -> [StartupTab?]
    {
        let kept = keeps(askedPaths(tabs))
        var next = 0
        return tabs.map { tab in
            let first = kept[next]
            next += 1
            var second = false
            if secondPanePath(of: tab) != nil {
                second = kept[next]
                next += 1
            }
            if first { return tab }
            if second { return onSecondPane(tab, homePath: homePath) }
            return waitingAtHome(tab, homePath: homePath)
        }
    }

    /// A window view's tab not shown yet, its folder gone, waits at Home for the folders it takes once shown, which
    /// aren't that one; one that takes no folders of its own is let go, as any tab whose folder is gone.
    static func waitingAtHome(_ tab: StartupTab, homePath: String) -> StartupTab? {
        guard let keeps = tab.keepsWaiting, !keeps.folders.isEmpty else { return nil }
        var home = tab
        home.path = homePath
        home.rootPath = homePath
        home.favoritePath = nil
        home.secondPane = nil
        home.activePane = nil
        home.paneSplit = nil
        // Its Viewer view shows no file at Home, and goes back to the view it went back to.
        home.viewer = tab.viewer.map { ViewerPreference(path: nil, before: $0.before) }
        return home
    }

    /// A tab of two panes with its second pane alone: that pane's folder, shown as the pane showed it, its Viewer view
    /// on its own selection (a pane alone has no other pane to follow); the tab's tree as it was.
    static func onSecondPane(_ tab: StartupTab, homePath: String) -> StartupTab? {
        guard let second = tab.secondPane, let path = second.path, !path.string.isEmpty else { return nil }
        return StartupTab(
            // path-border
            path: path.string, rootPath: persistedRoot(tab.rootPath, homePath: homePath, startupPath: path.string),
            favoritePath: nil, viewMode: second.viewMode, searchViewMode: second.searchViewMode,
            sortBy: second.sortBy, sortDirection: second.sortDirection, includeHidden: second.includeHidden,
            foldersFirst: second.foldersFirst, favoritesExpanded: tab.favoritesExpanded,
            locationsExpanded: tab.locationsExpanded, viewSizes: second.viewSizes, filterMode: second.filterMode,
            groupBy: second.groupBy ?? .none, searchGroupBy: second.searchGroupBy ?? .none,
            groupReversed: second.groupReversed == true, searchGroupReversed: second.searchGroupReversed == true,
            viewer: second.viewer?.unlinked, filters: second.filters, treeFilterMode: tab.treeFilterMode,
            keepsWaiting: tab.keepsWaiting)
    }

    /// A tab saved on a favorite removed since opens as the folder it is, so a row is selected and the tree follows it.
    /// A favorite is the tab's by its path's bytes.
    public static func withoutRemovedFavorite(_ tab: StartupTab, _ preferences: AppPreferences) -> StartupTab {
        guard preferences.favoritesInitialized, let favorite = tab.favoritePath,
            !Favorites.contains(preferences.favorites, path: DiskPath(favorite))  // path-border
        else { return tab }
        var plain = tab
        plain.favoritePath = nil
        return plain
    }

    /// "Reopen windows and tabs when Browsey starts" brings back the tabs that were open; without it the
    /// window opens one tab at home. A window opened while the app runs (`restoreTabs`) always opens the tabs it was
    /// given. A folder the app was launched with is shown in a tab of its own, unless a restored tab already has it.
    public static func resolve(
        _ preferences: AppPreferences, homePath: String, startupFolderPath: String?, restoreTabs: Bool
    ) -> (tabs: [StartupTab], activeIndex: Int) {
        // A tab with none to copy: the app's, search results' view and groups as set last in any pane.
        func tab(_ path: String, root: String, favorite: String?) -> StartupTab {
            var start = StartupTab(
                path: path, rootPath: root, favoritePath: favorite, viewMode: preferences.viewMode,
                searchViewMode: preferences.searchViewMode, sortBy: preferences.sortBy,
                sortDirection: preferences.sortDirection, includeHidden: preferences.includeHidden,
                foldersFirst: preferences.foldersFirst, favoritesExpanded: preferences.favoritesExpanded,
                locationsExpanded: preferences.locationsExpanded)
            start.searchGroupBy = preferences.searchGroupBy
            start.searchGroupReversed = preferences.searchGroupReversed
            return start
        }
        if !(preferences.restoreSessionOnStartup || restoreTabs) || preferences.openTabs.isEmpty {
            if let startupFolderPath, !startupFolderPath.isEmpty {
                // Launch targets from the system always win.
                return (
                    [
                        tab(
                            startupFolderPath,
                            root: persistedRoot(nil, homePath: homePath, startupPath: startupFolderPath), favorite: nil)
                    ],
                    0
                )
            }
            guard preferences.restoreSessionOnStartup, let last = preferences.lastVisitedPath, !last.string.isEmpty
            else {
                return ([tab(homePath, root: homePath, favorite: nil)], 0)
            }
            // path-border
            let root = persistedRoot(preferences.treeRootPath?.string, homePath: homePath, startupPath: last.string)
            let onFavorite = preferences.lastVisitedFavoritePath == last
            return ([tab(last.string, root: root, favorite: onFavorite ? last.string : nil)], 0)  // path-border
        }
        var tabs = preferences.openTabs.map { startupTab($0, homePath: homePath) }
        var activeIndex = min(preferences.activeTabIndex, tabs.count - 1)
        if let startupFolderPath, !startupFolderPath.isEmpty {
            // A window view's tab not shown yet isn't on its folder: it goes elsewhere once shown.
            if let existing = tabs.firstIndex(where: {
                $0.keepsWaiting == nil && DiskPath($0.path) == DiskPath(startupFolderPath)
            }) {
                activeIndex = existing
            } else {
                tabs.append(
                    tab(
                        startupFolderPath, root: persistedRoot(nil, homePath: homePath, startupPath: startupFolderPath),
                        favorite: nil))
                activeIndex = tabs.count - 1
            }
        }
        return (tabs, max(0, activeIndex))
    }
}
