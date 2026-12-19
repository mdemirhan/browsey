import Foundation

/// Checks everything a saved state holds: a value that is missing or invalid takes its default.
public enum PreferencesSanitizer {
    // MARK: Small checks

    private static func bool(_ record: [String: JSONNode], _ key: String, _ fallback: Bool) -> Bool {
        record[key]?.bool ?? fallback
    }

    /// The values of a list of choices that are known, each once, in the order saved; `fallback` when it isn't a list.
    private static func choices<Choice: RawRepresentable & Hashable>(
        _ node: JSONNode?, _ fallback: [Choice]
    ) -> [Choice] where Choice.RawValue == String {
        guard let items = node?.array else { return fallback }
        var seen = Set<Choice>()
        return items.compactMap { $0.string.flatMap(Choice.init(rawValue:)) }.filter { seen.insert($0).inserted }
    }

    private static func choice<Choice: RawRepresentable>(
        _ record: [String: JSONNode], _ key: String, _ fallback: Choice
    ) -> Choice where Choice.RawValue == String {
        record[key]?.string.flatMap { Choice(rawValue: $0) } ?? fallback
    }

    /// A view as saved; one this build doesn't know is `fallback`.
    private static func viewMode(_ value: JSONNode?, _ fallback: ExplorerViewMode = .icons) -> ExplorerViewMode {
        value?.string.flatMap(ExplorerViewMode.init(rawValue:)) ?? fallback
    }

    private static func nonEmptyString(_ value: JSONNode?) -> String? {
        guard let text = value?.string, !text.isEmpty else { return nil }
        return text
    }

    /// A saved path, where a path read back from the file is born; nil for none.
    private static func nonEmptyPath(_ value: JSONNode?) -> DiskPath? {
        nonEmptyString(value).map(DiskPath.init)
    }

    // MARK: Open tabs

    /// Tabs from a damaged file are kept as far as they make sense; a tab that does not is dropped rather than failing
    /// the whole list. A tab saved before it kept Favorites and Locations open or closed takes the window's setting,
    /// and a pane saved with settings of its own but not all of them takes the rest from `own`: its window's, as it
    /// showed them before each pane had its own.
    static func openTabs(
        _ value: JSONNode?, includeHidden: Bool, foldersFirst: Bool, favoritesExpanded: Bool, locationsExpanded: Bool,
        own: PaneViewSizes = PaneViewSizes(AppPreferences.defaults())
    ) -> [OpenTabPreference] {
        func viewSizes(_ value: JSONNode?) -> PaneViewSizes? {
            Self.viewSizes(value, own: own)
        }
        guard let candidates = value?.array else { return [] }
        var tabs: [OpenTabPreference] = []
        for candidate in candidates {
            guard let record = candidate.object else { continue }
            let sortBy = Self.sortBy(record)
            let firstHidden = bool(record, "includeHidden", includeHidden)
            let showsFoldersFirst = bool(record, "foldersFirst", foldersFirst)
            // A second pane takes what it doesn't say from the tab's first.
            var secondPane = record["secondPane"]?.object.map { pane in
                OpenPanePreference(
                    path: nonEmptyPath(pane["path"]),
                    viewMode: viewMode(pane["viewMode"]), searchViewMode: viewMode(pane["searchViewMode"], .details),
                    sortBy: Self.sortBy(pane),
                    sortDirection: pane["sortDirection"]?.string == "desc" ? .desc : .asc,
                    includeHidden: bool(pane, "includeHidden", firstHidden),
                    foldersFirst: bool(pane, "foldersFirst", showsFoldersFirst),
                    viewSizes: viewSizes(pane["viewSizes"]), filterMode: filterMode(pane["filterMode"]),
                    groupBy: groupBy(pane["groupBy"]), searchGroupBy: groupBy(pane["searchGroupBy"]),
                    groupReversed: bool(pane, "groupReversed", false),
                    searchGroupReversed: bool(pane, "searchGroupReversed", false),
                    viewer: ViewerPreference.sanitize(pane["viewer"]), filters: PaneFilters.sanitize(pane["filters"]))
            }
            let activePane = record["activePane"]?.number == 1 ? 1 : nil
            // Hidden Files is the tab's: a tab saved while each pane had its own takes its active pane's.
            let includesHidden = activePane == 1 ? secondPane?.includeHidden ?? firstHidden : firstHidden
            secondPane?.includeHidden = includesHidden
            let split = record["paneSplit"]?.number.flatMap { $0.isFinite ? min(0.8, max(0.2, $0)) : nil }
            tabs.append(
                OpenTabPreference(
                    path: nonEmptyPath(record["path"]), treeRootPath: nonEmptyPath(record["treeRootPath"]),
                    favoritePath: nonEmptyPath(record["favoritePath"]), viewMode: viewMode(record["viewMode"]),
                    searchViewMode: viewMode(record["searchViewMode"], .details),
                    sortBy: sortBy,
                    sortDirection: record["sortDirection"]?.string == "desc" ? .desc : .asc,
                    includeHidden: includesHidden, foldersFirst: showsFoldersFirst,
                    favoritesExpanded: bool(record, "favoritesExpanded", favoritesExpanded),
                    locationsExpanded: bool(record, "locationsExpanded", locationsExpanded), secondPane: secondPane,
                    activePane: activePane, paneSplit: split,
                    viewSizes: viewSizes(record["viewSizes"]), filterMode: filterMode(record["filterMode"]),
                    groupBy: groupBy(record["groupBy"]), searchGroupBy: groupBy(record["searchGroupBy"]),
                    groupReversed: bool(record, "groupReversed", false),
                    searchGroupReversed: bool(record, "searchGroupReversed", false),
                    // A pane follows the other at most, and only beside one: the first pane's link is dropped when
                    // there is no second pane, or when the second follows it.
                    viewer: ViewerPreference.sanitize(record["viewer"]).map {
                        secondPane == nil || secondPane?.viewer?.follows == true ? $0.unlinked : $0
                    },
                    filters: PaneFilters.sanitize(record["filters"]),
                    treeFilterMode: filterMode(record["treeFilterMode"]),
                    keepsWaiting: try? record["keepsWaiting"]?.decode(TabViewKeeps.self)))
            if tabs.count == AppPreferenceLimits.openTabsLimit {
                break
            }
        }
        return tabs
    }

    /// A pane's own filter mode; nil when the file has none for it, or one this build doesn't know.
    private static func filterMode(_ value: JSONNode?) -> NameMatchMode? {
        value?.string.flatMap(NameMatchMode.init(rawValue:))
    }

    /// What a pane groups by; nil when the file has none, or one this build doesn't know.
    private static func groupBy(_ value: JSONNode?) -> GroupByPreference? {
        value?.string.flatMap(GroupByPreference.init(rawValue:))
    }

    /// A pane's own sizes, columns and search settings, each checked; nil when the file has none for it. A folder's
    /// size it doesn't say is the size before any is set. Its columns, their order and widths, its results' order and
    /// its search options, where it doesn't say them, are `own`: its window's, which showed them in every pane before
    /// each pane had its own, so a pane saved then comes back as it was. Its results' sizes, where it has none, are
    /// its folders', as results showed at those.
    private static func viewSizes(_ value: JSONNode?, own: PaneViewSizes) -> PaneViewSizes? {
        guard let record = value?.object else { return nil }
        var sizes = own
        sizes.iconSize = iconSize(record, "iconSize", AppPreferenceLimits.iconSizeDefault)
        sizes.compactListWidth = compactListWidth(
            record, "compactListWidth", AppPreferenceLimits.compactListWidthDefault)
        sizes.previewSizes = PreviewSizes.sanitize(record["previewSizes"], .defaults)
        sizes.previewLooks = previewLooks(record["previewLooks"], .defaults)
        sizes.detailColumns = detailColumns(record["detailColumns"], sizes.detailColumns)
        if record["detailColumnOrder"] != nil {
            sizes.detailColumnOrder = AppPreferenceLimits.normalizeDetailColumnOrder(record["detailColumnOrder"])
        }
        sizes.detailColumnWidths = detailColumnWidths(record["detailColumnWidths"], own.detailColumnWidths)
        sizes.searchIconSize = iconSize(record, "searchIconSize", sizes.iconSize)
        sizes.searchCompactListWidth = compactListWidth(record, "searchCompactListWidth", sizes.compactListWidth)
        sizes.searchPreviewSizes = PreviewSizes.sanitize(record["searchPreviewSizes"], sizes.previewSizes)
        sizes.searchPreviewLooks = previewLooks(record["searchPreviewLooks"], sizes.previewLooks)
        sizes.searchColumns = searchColumns(record["searchColumns"], sizes.searchColumns)
        if record["searchColumnOrder"] != nil {
            sizes.searchColumnOrder = AppPreferenceLimits.normalizeSearchColumnOrder(record["searchColumnOrder"])
        }
        sizes.searchColumnWidths = searchColumnWidths(record["searchColumnWidths"], own.searchColumnWidths)
        sizes.searchResultsSortBy = choice(record, "searchResultsSortBy", sizes.searchResultsSortBy)
        sizes.searchResultsSortDirection = choice(
            record, "searchResultsSortDirection", sizes.searchResultsSortDirection)
        sizes.searchPatternMode = choice(record, "searchPatternMode", sizes.searchPatternMode)
        sizes.searchMatchScope = choice(record, "searchMatchScope", sizes.searchMatchScope)
        sizes.searchRecursive = bool(record, "searchRecursive", sizes.searchRecursive)
        sizes.searchSkipGitFolders = bool(record, "searchSkipGitFolders", sizes.searchSkipGitFolders)
        sizes.viewerEditing = bool(record, "viewerEditing", sizes.viewerEditing)
        sizes.viewerPreview = bool(record, "viewerPreview", sizes.viewerPreview)
        sizes.viewerFollows = bool(record, "viewerFollows", sizes.viewerFollows)
        if let tools = record["pictureTools"] {
            sizes.pictureTools = PictureToolsShown.sanitize(tools, defaults: sizes.pictureTools)
        }
        if let raw = record["rawFiles"] { sizes.rawFiles = RawFilesOptions.sanitize(raw, defaults: sizes.rawFiles) }
        if let text = ViewerTextLook.sanitize(record["viewerText"], defaults: sizes.viewerText) {
            sizes.viewerText = text
        }
        sizes.previewSidecars = previewSidecars(record, sizes.previewSidecars)
        sizes.searchPreviewSidecars = previewSidecars(record, sizes.searchPreviewSidecars, key: "searchPreviewSidecars")
        sizes.viewerCaptions = viewerCaptions(record, sizes.viewerCaptions)
        sizes.viewerBackground = choice(record, "viewerBackground", sizes.viewerBackground)
        sizes.viewerSidecars = choice(record, "viewerSidecars", sizes.viewerSidecars)
        sizes.viewerFilmstrip = FilmstripLook.sanitize(record["viewerFilmstrip"], sizes.viewerFilmstrip)
        return sizes
    }

    /// How a tab view shows search results, as the file has it, each part checked as a pane's own is: one the file
    /// doesn't say, or says wrongly, is as a new install has it, a column's order is made whole, and a width or a size
    /// is brought into its range. Nil for what is no record at all.
    static func searchResultsKeeps(_ value: JSONNode?) -> SearchResultsKeeps? {
        guard let record = value?.object else { return nil }
        var keeps = SearchResultsKeeps.defaults
        keeps.view = viewMode(record["view"], keeps.view)
        keeps.sortBy = choice(record, "sortBy", keeps.sortBy)
        keeps.sortDirection = choice(record, "sortDirection", keeps.sortDirection)
        keeps.groupBy = groupBy(record["groupBy"]).flatMap { $0.isForSearch ? $0 : nil } ?? .none
        keeps.groupReversed = keeps.groupBy != .none && bool(record, "groupReversed", false)
        keeps.columns = searchColumns(record["columns"], keeps.columns)
        if record["columnOrder"] != nil {
            keeps.columnOrder = AppPreferenceLimits.normalizeSearchColumnOrder(record["columnOrder"])
        }
        keeps.columnWidths = searchColumnWidths(record["columnWidths"], keeps.columnWidths)
        keeps.iconSize = iconSize(record, "iconSize", keeps.iconSize)
        keeps.compactListWidth = compactListWidth(record, "compactListWidth", keeps.compactListWidth)
        keeps.previewSizes = PreviewSizes.sanitize(record["previewSizes"], keeps.previewSizes)
        keeps.previewLooks = previewLooks(record["previewLooks"], keeps.previewLooks)
        keeps.previewSidecars = previewSidecars(record, keeps.previewSidecars)
        return keeps
    }

    private static func sortBy(_ record: [String: JSONNode]) -> SortByPreference {
        switch record["sortBy"]?.string {
        case "modified": .modified
        case "kind": .kind
        case "category": .category
        case "size": .size
        case "added": .added
        case "lastOpened": .lastOpened
        case "dateTaken": .dateTaken
        case "created": .created
        case "tags": .tags
        default: .name
        }
    }

    // MARK: Favorites and applications

    private static func favorites(_ value: JSONNode?, _ fallback: [FavoritePreference]) -> [FavoritePreference] {
        guard let entries = value?.array else { return fallback }
        var seen = Set<DiskPath>()
        var favorites: [FavoritePreference] = []
        for entry in entries {
            guard let record = entry.object else { continue }
            let path = JSString.trimmed(record["path"]?.string ?? "")
            guard !path.isEmpty else { continue }
            let icon = FavoritePreference.icon(symbol: record["symbol"]?.string, saved: record["icon"]?.string)
            // De-duplicated by path, byte for byte.
            if seen.insert(DiskPath(path)).inserted {
                favorites.append(FavoritePreference(path: DiskPath(path), icon: icon))
            }
        }
        return favorites
    }

    private static func application(_ value: JSONNode?) -> ApplicationSelection? {
        guard let record = value?.object else { return nil }
        let appPath = JSString.trimmed(record["appPath"]?.string ?? "")
        let appName = JSString.trimmed(record["appName"]?.string ?? "")
        if appPath.isEmpty || appName.isEmpty {
            return nil
        }
        return ApplicationSelection(appPath: DiskPath(appPath), appName: appName)
    }

    private static func openWithApplications(_ value: JSONNode?, _ defaults: [OpenWithApplication])
        -> [OpenWithApplication]
    {
        guard let entries = value?.array else { return defaults }
        // A pinned app that can't be read is dropped; the others are kept.
        return entries.compactMap { entry in
            guard let record = entry.object else { return nil }
            let id = JSString.trimmed(record["id"]?.string ?? "")
            let appPath = JSString.trimmed(record["appPath"]?.string ?? "")
            let appName = JSString.trimmed(record["appName"]?.string ?? "")
            if id.isEmpty || appPath.isEmpty || appName.isEmpty {
                return nil
            }
            return OpenWithApplication(id: id, appPath: DiskPath(appPath), appName: appName)
        }
    }

    // MARK: Columns

    private static func detailColumns(_ value: JSONNode?, _ defaults: DetailColumnVisibility) -> DetailColumnVisibility
    {
        // Optional detail columns are stored as booleans, but the runtime expects a full record.
        guard let record = value?.object else { return defaults }
        var result = defaults
        for key in OptionalDetailColumnKey.allCases {
            result[key] = record[key.rawValue]?.bool ?? defaults[key]
        }
        return result
    }

    private static func searchColumns(_ value: JSONNode?, _ defaults: SearchColumnVisibility) -> SearchColumnVisibility
    {
        guard let record = value?.object else { return defaults }
        var result = defaults
        for key in OptionalSearchColumnKey.allCases {
            result[key] = record[key.rawValue]?.bool ?? defaults[key]
        }
        return result
    }

    private static func detailColumnWidths(_ value: JSONNode?, _ defaults: DetailColumnWidths) -> DetailColumnWidths {
        // Widths are clamped per column so a bad saved value cannot collapse or explode the table.
        guard let record = value?.object else { return defaults }
        var result = defaults
        for key in DetailColumnKey.allCases {
            result[key] = AppPreferenceLimits.clampDetailColumnWidth(
                key, record[key.rawValue]?.number ?? Double(defaults[key]))
        }
        return result
    }

    private static func searchColumnWidths(_ value: JSONNode?, _ defaults: SearchColumnWidths) -> SearchColumnWidths {
        guard let record = value?.object else { return defaults }
        var result = defaults
        for key in SearchColumnKey.allCases {
            result[key] = AppPreferenceLimits.clampSearchColumnWidth(
                key, record[key.rawValue]?.number ?? Double(defaults[key]))
        }
        return result
    }

    /// The Icons view's icon size under `key`, held to its range and steps; `fallback` when the file has none.
    private static func iconSize(_ record: [String: JSONNode], _ key: String, _ fallback: Int) -> Int {
        record[key]?.number.map { AppPreferenceLimits.clampIconSize($0) } ?? fallback
    }

    /// The Compact List's column width under `key`, held to its range; `fallback` when the file has none.
    private static func compactListWidth(_ record: [String: JSONNode], _ key: String, _ fallback: Int) -> Int {
        record[key]?.number.map { AppPreferenceLimits.clampPaneWidth($0, AppPreferenceLimits.compactListWidthRange) }
            ?? fallback
    }

    /// A preview view's captions, part by part: one the file doesn't have or know is `fallback`'s.
    static func previewLook(_ value: JSONNode?, _ fallback: PreviewLook) -> PreviewLook {
        guard let record = value?.object else { return fallback }
        return PreviewLook(
            caption: choice(record, "caption", fallback.caption),
            captionPlace: choice(record, "captionPlace", fallback.captionPlace),
            background: choice(record, "background", fallback.background))
    }

    /// Each preview view's captions (`grid`, `rows`), each part checked on its own; `fallback`'s where the file doesn't
    /// say them.
    static func previewLooks(_ value: JSONNode?, _ fallback: PreviewLooks) -> PreviewLooks {
        guard let looks = value?.object else { return fallback }
        return PreviewLooks(
            grid: previewLook(looks["grid"], fallback.grid), rows: previewLook(looks["rows"], fallback.rows))
    }

    /// The Viewer's captions (`viewerCaptions`: `caption`, `place`), each part checked on its own: one the file doesn't
    /// say, or says wrongly, is `fallback`'s.
    static func viewerCaptions(_ record: [String: JSONNode], _ fallback: PreviewCaptions) -> PreviewCaptions {
        guard let saved = record["viewerCaptions"]?.object else { return fallback }
        return PreviewCaptions(
            caption: choice(saved, "caption", fallback.caption), place: choice(saved, "place", fallback.place))
    }

    /// How each preview view shows sidecars (`previewSidecars`, or search results' `searchPreviewSidecars`: `grid`,
    /// `rows`), each checked on its own; `fallback`'s where the file doesn't say them.
    static func previewSidecars(
        _ record: [String: JSONNode], _ fallback: PreviewSidecars, key: String = "previewSidecars"
    ) -> PreviewSidecars {
        guard let each = record[key]?.object else { return fallback }
        return PreviewSidecars(grid: choice(each, "grid", fallback.grid), rows: choice(each, "rows", fallback.rows))
    }

    // MARK: Preferences

    /// Every saved value is checked; one that is missing or invalid takes its default from
    /// `defaults` (what a new install starts with, or the preferences a change is applied to). A damaged or
    /// hand-edited state file never keeps the app from starting: each bad value takes its default, and the rest is
    /// read as it is.
    public static func sanitize(_ value: JSONNode?, defaults: AppPreferences) -> AppPreferences {
        guard let record = value?.object else { return defaults }
        let global = AppPreferences.defaults()
        let detailWidths = detailColumnWidths(record["detailColumnWidths"], defaults.detailColumnWidths)
        let searchWidths = searchColumnWidths(record["searchColumnWidths"], defaults.searchColumnWidths)
        var checked = AppPreferences(
            theme: choice(record, "theme", defaults.theme),
            accent: record["accent"]?.string.map { AppPreferenceLimits.normalizeAccent($0) ?? defaults.accent }
                ?? defaults.accent,
            viewMode: viewMode(record["viewMode"]),
            searchViewMode: viewMode(record["searchViewMode"], global.searchViewMode),
            sortBy: choice(record, "sortBy", defaults.sortBy),
            sortDirection: choice(record, "sortDirection", defaults.sortDirection),
            foldersFirst: bool(record, "foldersFirst", defaults.foldersFirst),
            singleClickExpandTreeItems: bool(record, "singleClickExpandTreeItems", defaults.singleClickExpandTreeItems),
            folderTree: FolderTreeOptions.sanitize(record["folderTree"]),
            detailColumns: detailColumns(record["detailColumns"], defaults.detailColumns),
            detailColumnOrder: record["detailColumnOrder"] == nil
                ? defaults.detailColumnOrder
                : AppPreferenceLimits.normalizeDetailColumnOrder(record["detailColumnOrder"]),
            detailColumnWidths: detailWidths,
            searchColumns: searchColumns(record["searchColumns"], defaults.searchColumns),
            searchColumnOrder: record["searchColumnOrder"] == nil
                ? defaults.searchColumnOrder
                : AppPreferenceLimits.normalizeSearchColumnOrder(record["searchColumnOrder"]),
            searchColumnWidths: searchWidths,
            compactListWidth: compactListWidth(record, "compactListWidth", defaults.compactListWidth),
            iconSize: iconSize(record, "iconSize", defaults.iconSize),
            previewPointSizes: PreviewSizes.sanitize(record["previewPointSizes"], defaults.previewPointSizes),
            previewLooks: previewLooks(record["previewLooks"], defaults.previewLooks),
            searchCompactListWidth: compactListWidth(
                record, "searchCompactListWidth", defaults.searchCompactListWidth),
            searchIconSize: iconSize(record, "searchIconSize", defaults.searchIconSize),
            searchPreviewSizes: PreviewSizes.sanitize(record["searchPreviewSizes"], defaults.searchPreviewSizes),
            searchPreviewLooks: previewLooks(record["searchPreviewLooks"], defaults.searchPreviewLooks),
            previewSidecars: previewSidecars(record, defaults.previewSidecars),
            searchPreviewSidecars: previewSidecars(
                record, defaults.searchPreviewSidecars, key: "searchPreviewSidecars"),
            viewerCaptions: viewerCaptions(record, defaults.viewerCaptions),
            viewerBackground: choice(record, "viewerBackground", defaults.viewerBackground),
            viewerSidecars: choice(record, "viewerSidecars", defaults.viewerSidecars),
            viewerFilmstrip: FilmstripLook.sanitize(record["viewerFilmstrip"], defaults.viewerFilmstrip),
            leavesViewerInAnotherFolder: bool(
                record, "leavesViewerInAnotherFolder", defaults.leavesViewerInAnotherFolder),
            markClipboardItems: bool(record, "markClipboardItems", defaults.markClipboardItems),
            iconPreviewKindsOff: choices(record["iconPreviewKindsOff"], defaults.iconPreviewKindsOff),
            previewFormatBadges: bool(record, "previewFormatBadges", defaults.previewFormatBadges),
            viewerZoomPhysicalPixels: bool(record, "viewerZoomPhysicalPixels", defaults.viewerZoomPhysicalPixels),
            viewerShowsHDR: bool(record, "viewerShowsHDR", defaults.viewerShowsHDR),
            // A record that doesn't hold it (a window's session read over the app's) keeps the one it has.
            viewerAutoAdjust: record["viewerAutoAdjust"] == nil
                ? defaults.viewerAutoAdjust : AutoAdjustSettings.sanitize(record["viewerAutoAdjust"]),
            autoCalculateFolderSizes: bool(record, "autoCalculateFolderSizes", defaults.autoCalculateFolderSizes),
            autoCalculateFolderSizesAlways: bool(
                record, "autoCalculateFolderSizesAlways", defaults.autoCalculateFolderSizesAlways),
            showAvailableSpace: bool(record, "showAvailableSpace", defaults.showAvailableSpace),
            folderTreeOpen: bool(record, "folderTreeOpen", defaults.folderTreeOpen),
            propertiesOpen: bool(record, "propertiesOpen", defaults.propertiesOpen),
            infoPanelPoppedOut: bool(record, "infoPanelPoppedOut", defaults.infoPanelPoppedOut),
            infoPanelPopOutShown: bool(record, "infoPanelPopOutShown", defaults.infoPanelPopOutShown),
            infoFoldedSections: choices(record["infoFoldedSections"], defaults.infoFoldedSections),
            topToolbarItems: record["topToolbarItems"]?.array != nil
                ? ToolbarItems.sanitizeTopItems(record["topToolbarItems"]) : defaults.topToolbarItems,
            terminalApp: application(record["terminalApp"]),
            defaultTextEditor: application(record["defaultTextEditor"]) ?? defaults.defaultTextEditor,
            openWithApplications: openWithApplications(record["openWithApplications"], defaults.openWithApplications),
            diskImageOpensIn: choice(record, "diskImageOpensIn", defaults.diskImageOpensIn),
            returnKeyAction: choice(record, "returnKeyAction", defaults.returnKeyAction),
            previewsReturnKeyAction: choice(record, "previewsReturnKeyAction", defaults.previewsReturnKeyAction),
            doubleClickAction: choice(record, "doubleClickAction", defaults.doubleClickAction),
            previewsDoubleClickAction: choice(record, "previewsDoubleClickAction", defaults.previewsDoubleClickAction),
            shortcutOverrides: ShortcutCommands.sanitizeOverrides(record["shortcutOverrides"]),
            tagKeys: TagKeys.sanitize(record["tagKeys"]),
            tagKeysCleared: TagKeys.sanitizeCleared(record["tagKeysCleared"]),
            selectNextAfterTagKey: bool(record, "selectNextAfterTagKey", defaults.selectNextAfterTagKey),
            openItemLimit: AppPreferenceLimits.clampOpenItemLimit(
                record["openItemLimit"]?.number ?? Double(defaults.openItemLimit)),
            includeHidden: bool(record, "includeHidden", defaults.includeHidden),
            searchPatternMode: choice(record, "searchPatternMode", defaults.searchPatternMode),
            searchMatchScope: choice(record, "searchMatchScope", defaults.searchMatchScope),
            searchRecursive: bool(record, "searchRecursive", defaults.searchRecursive),
            searchSkipGitFolders: bool(record, "searchSkipGitFolders", defaults.searchSkipGitFolders),
            searchResultsSortBy: choice(record, "searchResultsSortBy", defaults.searchResultsSortBy),
            searchResultsSortDirection: choice(
                record, "searchResultsSortDirection", defaults.searchResultsSortDirection),
            searchGroupBy: groupBy(record["searchGroupBy"]).flatMap { $0.isForSearch ? $0 : nil }
                ?? defaults.searchGroupBy,
            searchGroupReversed: bool(record, "searchGroupReversed", defaults.searchGroupReversed),
            treeWidth: AppPreferenceLimits.clampPaneWidth(
                record["treeWidth"]?.number ?? Double(defaults.treeWidth), AppPreferenceLimits.treeWidthRange),
            inspectorWidth: AppPreferenceLimits.clampPaneWidth(
                record["inspectorWidth"]?.number ?? Double(defaults.inspectorWidth),
                AppPreferenceLimits.inspectorWidthRange),
            restoreSessionOnStartup: bool(record, "restoreSessionOnStartup", defaults.restoreSessionOnStartup),
            openTabs: [],
            activeTabIndex: activeTabIndex(record["activeTabIndex"]),
            treeRootPath: nonEmptyPath(record["treeRootPath"]),
            lastVisitedPath: nonEmptyPath(record["lastVisitedPath"]),
            lastVisitedFavoritePath: nonEmptyPath(record["lastVisitedFavoritePath"]),
            favorites: favorites(record["favorites"], defaults.favorites),
            favoritesPlacement: choice(record, "favoritesPlacement", defaults.favoritesPlacement),
            favoritesExpanded: bool(record, "favoritesExpanded", defaults.favoritesExpanded),
            locationsExpanded: bool(record, "locationsExpanded", defaults.locationsExpanded),
            favoritesInitialized: bool(record, "favoritesInitialized", defaults.favoritesInitialized),
            batchRenameSettings: BatchRename.sanitizeSettings(record["batchRenameSettings"]),
            batchRenamePresets: BatchRename.sanitizePresets(record["batchRenamePresets"]),
            listFilterMatch: choice(record, "listFilterMatch", defaults.listFilterMatch),
            treeFilterMatch: choice(record, "treeFilterMatch", defaults.treeFilterMatch),
            convertImagesSettings: ConvertImagesSettings.sanitize(record["convertImagesSettings"]),
            textViewerSettings: ViewerSettings.sanitize(record["textViewerSettings"]),
            // A record that doesn't hold them (a window's session read over the app's) keeps the ones it has.
            tabViews: record["tabViews"] == nil ? defaults.tabViews : TabViews.sanitize(record["tabViews"]),
            windowViews: record["windowViews"] == nil
                ? defaults.windowViews : WindowViews.sanitize(record["windowViews"]),
            // Read on its own, as every key is: one that names no tab view does nothing (`applyNewTabView`).
            newTabViewID: record["newTabViewID"] == nil
                ? defaults.newTabViewID : nonEmptyString(record["newTabViewID"]),
            newWindowsOpenIn: choice(record, "newWindowsOpenIn", defaults.newWindowsOpenIn),
            newWindowsFolder: record["newWindowsFolder"] == nil
                ? defaults.newWindowsFolder : nonEmptyPath(record["newWindowsFolder"]),
            memoryForSpeed: choice(record, "memoryForSpeed", defaults.memoryForSpeed),
            // A record that doesn't hold it (a window's session read over the app's) keeps the one it has.
            lastRunVersion: record["lastRunVersion"] == nil
                ? defaults.lastRunVersion : nonEmptyString(record["lastRunVersion"]))
        // The tabs last: a pane saved without some of its own settings takes those read here.
        checked.openTabs = openTabs(
            record["openTabs"], includeHidden: defaults.includeHidden, foldersFirst: defaults.foldersFirst,
            favoritesExpanded: checked.favoritesExpanded, locationsExpanded: checked.locationsExpanded,
            own: PaneViewSizes(checked))
        return checked
    }

    /// A whole number, zero or more; anything else is zero. A number past what a count can be stops at the largest.
    private static func activeTabIndex(_ value: JSONNode?) -> Int {
        guard let number = value?.integer, number >= 0 else { return 0 }
        return number >= 9_007_199_254_740_991 ? Int(9_007_199_254_740_991) : Int(number)
    }
}
