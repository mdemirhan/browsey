// A pane and the folder's view it shows (View ▸ Folder View)
import AppKit
import BrowseyFoundation

/// What a pane carried as it came into a folder: its view, order, Folders First and sizes; and what it has changed
/// since, in that folder, of the columns and sizes every folder without its own shares.
struct PaneSettingsOnArrival {
    var viewMode: ExplorerViewMode
    /// The view the pane's Viewer view went back to, where it came in with the Viewer as its view.
    var viewBeforeViewer: ExplorerViewMode?
    var sortBy: SortByPreference
    var sortDirection: SortDirectionPreference
    var foldersFirst: Bool
    var groupBy: GroupByPreference
    var groupReversed: Bool
    var viewSizes: PaneViewSizes?
    var shared = SharedSettingChanges()
    /// The pane is changing the app's columns or sizes itself, now: the change it hears of meanwhile is its own.
    var isChangingShared = false

    @MainActor
    init(_ pane: BrowserPane) {
        viewMode = pane.viewMode
        viewBeforeViewer = pane.viewBeforeViewer
        sortBy = pane.sortBy
        sortDirection = pane.sortDirection
        foldersFirst = pane.foldersFirst
        groupBy = pane.groupBy
        groupReversed = pane.groupReversed
        viewSizes = pane.viewSizes
    }
}

/// Type-erased `Equatable` value for `SharedSettingChanges`'s descriptor table.
private struct EquatableValue: Equatable, Sendable {
    let raw: any Equatable & Sendable
    private let isEqual: @Sendable (any Equatable & Sendable) -> Bool

    init<T: Equatable & Sendable>(_ value: T) {
        raw = value
        isEqual = { ($0 as? T) == value }
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.isEqual(rhs.raw)
    }
}

/// The columns and sizes every folder without its own shares (the app's), as one pane changed them in the folder it
/// shows: each as it was before the pane's first change of it there, and as the pane last left it. Only these go back
/// once the folder keeps the setting, and only where they are still as the pane left them, so a column shown or a size
/// set from another tab or window meanwhile stays. One changed elsewhere is forgotten as the pane hears of it
/// (`forgetWhatChangedElsewhere`), so it stays as well when it was set back to what the pane had left.
struct SharedSettingChanges: Equatable {
    private enum SlotID: Hashable, Sendable {
        case setting(FolderViewSetting)
        case column(OptionalDetailColumnKey)
        case columnOrder
        case columnWidth(DetailColumnKey)
    }

    private struct Slot: Sendable {
        let id: SlotID
        let readApp: @Sendable (AppPreferences) -> EquatableValue
        let writeApp: @Sendable (inout AppPreferences, EquatableValue) -> Void
        let restorePane: @Sendable (inout PaneViewSizes, PaneViewSizes) -> Void

        static func make<Value: Equatable & Sendable>(
            _ id: SlotID, readApp: @escaping @Sendable (AppPreferences) -> Value,
            writeApp: @escaping @Sendable (inout AppPreferences, Value) -> Void,
            restorePane: @escaping @Sendable (inout PaneViewSizes, PaneViewSizes) -> Void
        ) -> Slot {
            Slot(
                id: id, readApp: { EquatableValue(readApp($0)) },
                writeApp: { prefs, boxed in if let value = boxed.raw as? Value { writeApp(&prefs, value) } },
                restorePane: restorePane)
        }
    }

    private struct Change: Equatable {
        var before: EquatableValue
        var after: EquatableValue
    }

    /// Every shared preference slot owned by `setting`, switched exhaustively on `FolderViewSetting` so a new setting
    /// cannot be added without wiring its shared-change tracking and arrival rollback here.
    private static func slots(for setting: FolderViewSetting) -> [Slot] {
        switch setting {
        case .view, .groupBy, .sort, .foldersFirst:
            return []
        case .columns:
            var list = OptionalDetailColumnKey.allCases.map { key in
                Slot.make(
                    .column(key), readApp: { $0.detailColumns[key] }, writeApp: { $0.detailColumns[key] = $1 },
                    restorePane: { $0.detailColumns[key] = $1.detailColumns[key] })
            }
            list.append(
                Slot.make(
                    .columnOrder, readApp: { $0.detailColumnOrder }, writeApp: { $0.detailColumnOrder = $1 },
                    restorePane: { $0.detailColumnOrder = $1.detailColumnOrder }))
            list += DetailColumnKey.allCases.map { key in
                Slot.make(
                    .columnWidth(key), readApp: { $0.detailColumnWidths[key] },
                    writeApp: { $0.detailColumnWidths[key] = $1 },
                    restorePane: { $0.detailColumnWidths[key] = $1.detailColumnWidths[key] })
            }
            return list
        case .icons:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.iconSize }, writeApp: { $0.iconSize = $1 },
                    restorePane: { $0.iconSize = $1.iconSize })
            ]
        case .compactList:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.compactListWidth }, writeApp: { $0.compactListWidth = $1 },
                    restorePane: { $0.compactListWidth = $1.compactListWidth })
            ]
        case .previewGridSize, .previewRowsSize:
            let layout: PreviewsLayout = setting == .previewGridSize ? .grid : .rows
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.previewPointSizes[layout] },
                    writeApp: { $0.previewPointSizes[layout] = $1 },
                    restorePane: { $0.previewSizes[layout] = $1.previewSizes[layout] })
            ]
        case .previewGridCaptions, .previewRowsCaptions:
            let layout: PreviewsLayout = setting == .previewGridCaptions ? .grid : .rows
            return [
                Slot.make(
                    .setting(setting), readApp: { PreviewCaptions($0.previewLooks[layout]) },
                    writeApp: {
                        $0.previewLooks[layout].caption = $1.caption
                        $0.previewLooks[layout].captionPlace = $1.place
                    },
                    restorePane: {
                        $0.previewLooks[layout].caption = $1.previewLooks[layout].caption
                        $0.previewLooks[layout].captionPlace = $1.previewLooks[layout].captionPlace
                    })
            ]
        case .previewGridBackground, .previewRowsBackground:
            let layout: PreviewsLayout = setting == .previewGridBackground ? .grid : .rows
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.previewLooks[layout].background },
                    writeApp: { $0.previewLooks[layout].background = $1 },
                    restorePane: { $0.previewLooks[layout].background = $1.previewLooks[layout].background })
            ]
        case .previewGridSidecars, .previewRowsSidecars:
            let layout: PreviewsLayout = setting == .previewGridSidecars ? .grid : .rows
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.previewSidecars[layout] },
                    writeApp: { $0.previewSidecars[layout] = $1 },
                    restorePane: { $0.previewSidecars[layout] = $1.previewSidecars[layout] })
            ]
        case .viewerCaptions:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.viewerCaptions }, writeApp: { $0.viewerCaptions = $1 },
                    restorePane: { $0.viewerCaptions = $1.viewerCaptions })
            ]
        case .viewerFilmstrip:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.viewerFilmstrip }, writeApp: { $0.viewerFilmstrip = $1 },
                    restorePane: { $0.viewerFilmstrip = $1.viewerFilmstrip })
            ]
        case .viewerBackground:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.viewerBackground }, writeApp: { $0.viewerBackground = $1 },
                    restorePane: { $0.viewerBackground = $1.viewerBackground })
            ]
        case .viewerSidecars:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.viewerSidecars }, writeApp: { $0.viewerSidecars = $1 },
                    restorePane: { $0.viewerSidecars = $1.viewerSidecars })
            ]
        case .viewerEditing:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.textViewerSettings.opensForEditing },
                    writeApp: { $0.textViewerSettings.opensForEditing = $1 },
                    restorePane: { $0.viewerEditing = $1.viewerEditing })
            ]
        case .pictureTools:
            // The tools apart from the pointer tool, each with a line of its own.
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.textViewerSettings.pictureTools.with(pointer: .none) },
                    writeApp: {
                        $0.textViewerSettings.pictureTools = $1.with(
                            pointer: $0.textViewerSettings.pictureTools.pointer)
                    },
                    restorePane: { $0.pictureTools = $1.pictureTools.with(pointer: $0.pictureTools.pointer) })
            ]
        case .pointerTool:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.textViewerSettings.pictureTools.pointer },
                    writeApp: { $0.textViewerSettings.pictureTools.pointer = $1 },
                    restorePane: { $0.pictureTools.pointer = $1.pictureTools.pointer })
            ]
        case .rawFiles:
            return [
                Slot.make(
                    .setting(setting), readApp: { $0.textViewerSettings.rawFiles },
                    writeApp: { $0.textViewerSettings.rawFiles = $1 },
                    restorePane: { $0.rawFiles = $1.rawFiles })
            ]
        }
    }

    private static let slotsBySetting: [FolderViewSetting: [Slot]] = Dictionary(
        uniqueKeysWithValues: FolderViewSetting.allCases.map { ($0, slots(for: $0)) })
    private static let allSlots: [Slot] = FolderViewSetting.allCases.flatMap { slotsBySetting[$0] ?? [] }
    private static let slotByID: [SlotID: Slot] = Dictionary(uniqueKeysWithValues: allSlots.map { ($0.id, $0) })

    private var tracked: [SlotID: Change] = [:]

    var isEmpty: Bool { tracked.isEmpty }

    /// The pane changed the app's settings from `before` to `after`.
    mutating func note(from before: AppPreferences, to after: AppPreferences) {
        for slot in Self.allSlots {
            let old = slot.readApp(before)
            let new = slot.readApp(after)
            guard old != new else { continue }
            let first = tracked[slot.id]?.before ?? old
            tracked[slot.id] = first == new ? nil : Change(before: first, after: new)
        }
    }

    /// `now` with `setting`'s shared preferences as they were before the pane changed them, where they are still as it
    /// left them.
    func putBack(_ setting: FolderViewSetting, in now: AppPreferences) -> AppPreferences {
        var next = now
        for slot in Self.slotsBySetting[setting] ?? [] {
            guard let change = tracked[slot.id], slot.readApp(now) == change.after else { continue }
            slot.writeApp(&next, change.before)
        }
        return next
    }

    /// Copies `setting`'s own values from `arrival` into `own`.
    static func restorePane(_ setting: FolderViewSetting, from arrival: PaneViewSizes, into own: inout PaneViewSizes) {
        for slot in slotsBySetting[setting] ?? [] {
            slot.restorePane(&own, arrival)
        }
    }

    /// `now` with the columns the pane changed as they were before, where they are still as it left them.
    func columnsPutBack(in now: AppPreferences) -> AppPreferences { putBack(.columns, in: now) }

    /// `now` with the Icons view's or the Compact List's size as it was before the pane changed it, where it is still
    /// as the pane left it.
    func sizePutBack(_ size: ViewSizeKind, in now: AppPreferences) -> AppPreferences {
        switch size {
        case .icons: putBack(.icons, in: now)
        case .compactList: putBack(.compactList, in: now)
        case .previewGrid: putBack(.previewGridSize, in: now)
        case .previewRows: putBack(.previewRowsSize, in: now)
        }
    }

    /// What isn't as the pane left it any more was changed elsewhere since, and is no longer the pane's to put back:
    /// not even once it is set as the pane had left it again (a column hidden in another tab, then shown there).
    mutating func forgetWhatChangedElsewhere(now: AppPreferences) {
        tracked = tracked.filter { id, change in
            guard let slot = Self.slotByID[id] else { return false }
            return slot.readApp(now) == change.after
        }
    }

    /// `setting` is no longer the pane's to put back.
    mutating func forget(_ setting: FolderViewSetting) {
        for slot in Self.slotsBySetting[setting] ?? [] {
            tracked[slot.id] = nil
        }
    }
}

extension BrowserPane {
    var folderViews: SharedFolderViews { tab.services.folderViews }

    /// The folder's view as the status bar and the menus show it; nil with no view, or while search results show.
    var shownFolderView: FolderViewOnScreen? {
        guard searchStore?.showsResults != true, !folderLetGo else { return nil }
        return folderView
    }

    /// The view the folder at `path` uses, found by the path as it is: a look in memory, with no call to the disk.
    func folderViewUse(for path: String) -> FolderViewUse? {
        tab?.services.folderViews.use(for: path)
    }

    // MARK: Showing it

    /// The content shows the folder's view over what the pane carries: the view, the order, the columns and sizes.
    func showFolderView() {
        content.setView(
            sortBy: shownSortBy, direction: shownSortDirection, foldersFirst: shownFoldersFirst,
            includeHidden: includeHidden, groupBy: shownGroupBy, groupReversed: shownGroupReversed)
        refreshColumns()
        if searchStore?.showsResults != true { showShownMode() }
        folderViewChanged()
    }

    /// The content shows the pane's view. One taking away a Viewer view whose file has edits not saved asks about
    /// them first, the Viewer view staying meanwhile; Cancel keeps it as the pane's view, as if chosen again.
    private func showShownMode() {
        guard content.mode == .viewer, shownMode != .viewer, let tab else { return content.setMode(shownMode) }
        let now = tab.viewerViewMayGo(
            in: self,
            leave: { [weak self] in
                guard let self, self.searchStore?.showsResults != true, self.content.mode == .viewer else { return }
                self.content.setMode(self.shownMode)
                self.folderViewChanged()
            },
            stay: { [weak self] in
                // Cancel keeps the Viewer view on screen: the pane's view, as if chosen again.
                guard let self, self.searchStore?.showsResults != true, self.shownMode != .viewer else { return }
                self.keepViewerAsPanesView()
                self.folderViewChanged()
            })
        if now { content.setMode(shownMode) }
    }

    /// What the status bar's symbol and the menus show of the folder's view changed.
    func folderViewChanged() {
        syncViewerSettings()
        let bar = content.contentShell.pathBarRow
        if searchStore?.showsResults == true || folderLetGo {
            bar.folderViewMark = nil
            // No folder is on screen to customize: Folder View Options, open on this pane, closes with its symbol,
            // as its Keep boxes would go on changing a view that isn't shown.
            if let tab, tab.folderViewPopover?.pane === self { tab.closeFolderViewPopover() }
        } else if let view = folderView {
            bar.folderViewMark = PathBarRowView.FolderViewMark(
                whose: view.isDraft ? .noView : view.use.own ? .own : .above, changed: view.hasUnsavedChanges,
                tooltip: FolderViewText.tooltip(view))
        } else {
            // Always there, so Folder View Options opens from it, and anything opened from the menu comes from it.
            bar.folderViewMark = PathBarRowView.FolderViewMark(
                whose: .noView, changed: false, tooltip: "No view of its own \u{00B7} Folder View Options")
        }
        // Folder View Options, open on this pane, shows the change: most aren't saved, so nothing else tells it.
        if let popover = tab?.folderViewPopover, popover.pane === self { popover.refresh() }
        tab?.paneChanged(.view, in: self)
    }

    /// The folders' views changed (saved here or in another window, or a folder moved): the folder on screen shows the
    /// view it now uses, keeping what is changed of it and not saved yet.
    func refreshFolderView() {
        guard loaded, !folderLetGo else { return }
        let use = folderViewUse(for: folderPath)
        // A folder with no view, given one on screen that waits for Save: while it still has none to use, the change
        // was some other folder's, and what waits here stays.
        if use == nil, let draft = folderView, draft.isDraft, draft.hasUnsavedChanges { return }
        let next = use.map { folderView?.taking($0) ?? FolderViewOnScreen($0) }
        guard next != folderView else { return }
        let before = shownOrder
        folderView = next
        showFolderView()
        // Another order is a new read of the folder.
        if before != shownOrder { viewChanged() }
    }

    // MARK: What is on screen

    /// The folder's view as on screen where it decides `setting` (`PaneViewResolution`): it keeps the setting. Nil
    /// where the pane's own setting shows.
    func folderViewShown(_ setting: FolderViewSetting) -> FolderViewKeeps? {
        PaneViewResolution.folderViewDecides(setting, onScreen: folderView) ? folderView?.shown : nil
    }

    /// The preferences with the pane's sizes and the folder's view laid over them: what the List and the sizes show.
    func shownPreferences(_ preferences: AppPreferences) -> AppPreferences {
        var shown = viewSizes?.applied(to: preferences) ?? preferences
        if let columns = folderViewShown(.columns)?.columns {
            shown.detailColumns = columns.visibility
            shown.detailColumnOrder = columns.order
            shown.detailColumnWidths = columns.widths
        }
        // Each view's size and options the folder's view decides, each part of a preview view's on its own: what it
        // keeps (`PaneViewResolution.folderViewDecides`).
        if let view = folderView { shown = view.shown.sizes.applied(to: shown) }
        // The Viewer's own look over the folder, each part it keeps; search results have the pane's.
        if let look = folderViewer {
            if let captions = look.captions { shown.viewerCaptions = captions }
            if let filmstrip = look.filmstrip { shown.viewerFilmstrip = filmstrip }
            if let background = look.background { shown.viewerBackground = background }
            if let sidecars = look.sidecars { shown.viewerSidecars = sidecars }
        }
        return shown
    }

    /// What the folder's view keeps of the Viewer, as on screen, each part only where kept; nil where it keeps none,
    /// or while search results show, which have the pane's.
    var folderViewer: ViewerKeeps? {
        searchStore?.showsResults == true ? nil : folderView?.shown.viewer
    }

    /// Every setting as on screen now, each view's size among them.
    var shownKeeps: FolderViewKeeps {
        let preferences = shownPreferences(tab.preferences)
        // The view on screen, the Viewer whichever way it came, closing to the view it goes
        // back to here.
        return FolderViewKeeps(
            view: viewToKeep, viewerClosesTo: viewAfterViewer, groupBy: shownGroupBy,
            groupReversed: shownGroupReversed, sort: FolderViewSort(by: shownSortBy, direction: shownSortDirection),
            foldersFirst: shownFoldersFirst,
            columns: FolderViewColumns(
                visibility: preferences.detailColumns, order: preferences.detailColumnOrder,
                widths: preferences.detailColumnWidths),
            sizes: ViewSizesKeeps(
                FolderViewSizes(
                    iconSize: preferences.iconSize, compactListWidth: preferences.compactListWidth,
                    previewSizes: preferences.previewPointSizes, previewLooks: preferences.previewLooks,
                    previewSidecars: preferences.previewSidecars)),
            viewer: ViewerKeeps(
                captions: preferences.viewerCaptions, filmstrip: preferences.viewerFilmstrip,
                background: preferences.viewerBackground, sidecars: preferences.viewerSidecars,
                editing: viewerDefaults.editing, pictureTools: viewerSettings(tab.preferences).pictureTools,
                pointerTool: viewerSettings(tab.preferences).pictureTools.pointer,
                rawFiles: viewerSettings(tab.preferences).rawFiles))
    }

    /// Whether the folder's view keeps `setting`, so a change of it is a change of the view, unsaved until Update.
    func folderViewKeeps(_ setting: FolderViewSetting) -> Bool {
        searchStore?.showsResults != true && folderView?.shown.keeps(setting) == true
    }

    /// A change of a kept setting, on screen only.
    func changeShownFolderView(_ change: (inout FolderViewKeeps) -> Void) {
        guard var view = folderView else { return }
        change(&view.shown)
        folderView = view
        refreshColumns()
        folderViewChanged()
    }

    /// A change in Folder View Options, on screen until Save, as any change is: in a folder with no view, a view
    /// not saved yet, let go of again once nothing is changed.
    private func changeOnScreen(_ change: (inout FolderViewOnScreen) -> Void) {
        let path = folderPath
        var view = folderView ?? .draft(FolderView(path: DiskPath(path), keeps: FolderViewKeeps()))  // path-border
        let before = shownOrder
        change(&view)
        // Covering the folders inside with nothing kept, where they would look no different, is no change: it goes
        // off with the last setting unchecked.
        if view.shown.isEmpty, viewStoppedForSubfolders == nil { view.shownSubfolders = false }
        folderView = view.isDraft && !view.hasUnsavedChanges ? nil : view
        showFolderView()
        if before != shownOrder { viewChanged() }
    }

    /// The view from a folder above that the folders inside this one would stop using if this folder covered them
    /// while keeping nothing: the nearest covering view above, when it keeps something. Nil where covering them with
    /// nothing kept would change nothing, as they show the pane's settings already.
    var viewStoppedForSubfolders: FolderView? {
        // path-border
        guard let above = folderViews.views.covering(DiskPath(folderPath)), !above.keeps.isEmpty else { return nil }
        return above
    }

    /// Whether Apply to Subfolders can be turned on: there is something to apply, or a view from above to stop.
    var canApplyToSubfolders: Bool {
        folderView?.shown.isEmpty == false || viewStoppedForSubfolders != nil
    }

    // MARK: Saving it

    /// A new view for this folder, as `change` makes it from the one it has (or an empty one), saved at once.
    private func saveOwnView(refresh: Bool = true, _ change: (inout FolderView) -> Void) {
        let path = folderPath
        let before = folderViews.views.own(DiskPath(path))?.keeps ?? FolderViewKeeps()  // path-border
        var view =
            folderViews.views.own(DiskPath(path))  // path-border
            ?? FolderView(
                path: DiskPath(path),  // path-border
                // A folder using a view from above starts from a copy of it, as on screen.
                keeps: folderView?.shown ?? FolderViewKeeps())
        change(&view)
        folderViews.update(from: tab.windowID) { views in
            if view.isEmpty { views.remove(DiskPath(path)) } else { views.set(view) }  // path-border
        }
        // A setting the pane carried until now, and the folder keeps from now: what was changed of it here belongs
        // to the folder, and the pane goes back to what it had as it came in.
        restoreArrivalSettings(view.keeps.kept.filter { !before.keeps($0) })
        if refresh { refreshFolderView() }
    }

    /// A change the pane makes to the columns or sizes every folder without its own shares (the app's): noted, so
    /// it can go back if the folder on screen comes to keep that setting.
    func changeSharedSettings(_ change: (inout EditedPreferences) -> Void) {
        guard let tab else { return }
        guard settingsOnArrival != nil else {
            tab.updatePreferences(change)
            return
        }
        let before = tab.preferences
        settingsOnArrival?.isChangingShared = true
        tab.updatePreferences(change)
        settingsOnArrival?.isChangingShared = false
        settingsOnArrival?.shared.note(from: before, to: tab.preferences)
    }

    /// The app's settings changed, here or in another pane, tab or window. What this pane noted of a column or a size
    /// that was changed elsewhere since is forgotten, so a later Remember or Save here leaves it as it was set there.
    func sharedSettingsChanged() {
        guard let arrival = settingsOnArrival, !arrival.isChangingShared, !arrival.shared.isEmpty,
            let tab
        else { return }
        settingsOnArrival?.shared.forgetWhatChangedElsewhere(now: tab.preferences)
    }

    /// The pane's own `settings` as they were when it came into the folder on screen; for the columns and sizes,
    /// what the pane changed here of every folder's (the app's) too, as a change here went to them. What was changed
    /// of them elsewhere meanwhile, in another tab or window, is not the pane's to put back.
    func restoreArrivalSettings(_ settings: [FolderViewSetting]) {
        guard let arrival = settingsOnArrival, let tab, !settings.isEmpty else { return }
        for setting in settings {
            switch setting {
            case .view:
                // The Viewer the pane came in with, and has left since, stays left: putting it back would bring the
                // Viewer back over the view just saved. The pane goes back to the view its Viewer went back to, as it
                // would have, had it left the Viewer anywhere else.
                if arrival.viewMode == .viewer, viewMode != .viewer {
                    viewMode = PaneViewResolution.paneViewAfterViewer(arrival.viewBeforeViewer)
                    // path-border
                } else if viewMode == .viewer, folderViews.views.own(DiskPath(folderPath))?.keeps.view != .viewer {
                    // The Viewer chosen here (⌘6, Space) is the pane's, never a change of the folder's view: a view
                    // saved here that keeps another leaves it on screen.
                    continue
                } else {
                    viewMode = arrival.viewMode
                }
            case .sort:
                sortBy = arrival.sortBy
                sortDirection = arrival.sortDirection
            case .foldersFirst:
                foldersFirst = arrival.foldersFirst
            case .groupBy:
                groupBy = arrival.groupBy
                groupReversed = arrival.groupReversed
            case .columns, .icons, .compactList,
                .previewGridSize, .previewGridCaptions, .previewGridBackground, .previewGridSidecars,
                .previewRowsSize, .previewRowsCaptions, .previewRowsBackground, .previewRowsSidecars,
                .viewerCaptions, .viewerFilmstrip, .viewerBackground, .viewerSidecars, .viewerEditing, .pictureTools,
                .pointerTool, .rawFiles:
                if let sizes = arrival.viewSizes {
                    setViewSize { own in
                        SharedSettingChanges.restorePane(setting, from: sizes, into: &own)
                    }
                }
                let now = tab.preferences
                let back = arrival.shared.putBack(setting, in: now)
                if back != now {
                    tab.updatePreferences { $0.apply { $0 = back } }
                }
                settingsOnArrival?.shared.forget(setting)
            }
        }
        tab.group?.tabChanged(tab)
    }

    /// View ▸ Folder View ▸ Remember View for This Folder: the folder keeps every setting as it is on screen, each
    /// view's size among them, saved at once.
    func rememberFolderView() {
        let keeps = shownKeeps
        let subfolders = folderView?.shownSubfolders
        saveOwnView {
            $0.keeps = keeps
            if let subfolders { $0.subfolders = subfolders }
        }
        // What is on screen is what is saved now.
        if let use = folderViewUse(for: folderPath) { folderView = FolderViewOnScreen(use) }
        showFolderView()
    }

    /// Save (Update Folder View): what is changed on screen is saved as this folder's view. In a folder using a view
    /// from above, that gives it one of its own: the one it used, with the changes. A folder's own view left keeping
    /// nothing, and covering nothing, is removed.
    func updateFolderView() {
        // With no folder on screen there is none to save a view for: the one let go of keeps what it has saved.
        guard !folderLetGo, let view = folderView, view.hasUnsavedChanges else { return }
        let keeps = view.shown
        let subfolders = view.shownSubfolders
        saveOwnView(refresh: false) {
            $0.keeps = keeps
            $0.subfolders = subfolders
        }
        folderView = folderViewUse(for: folderPath).map(FolderViewOnScreen.init)
        showFolderView()
    }

    /// Revert: what is changed on screen goes back to what is saved; a view not saved yet goes.
    func revertFolderView() {
        guard !folderLetGo, folderView?.hasUnsavedChanges == true else { return }
        changeOnScreen { view in
            view.shown = view.saved
            view.shownSubfolders = view.savedSubfolders
        }
    }

    /// Reset Folder View: the folder's own view is removed; it uses the one above it, if one covers it, or the pane's.
    func resetFolderView() {
        guard !folderLetGo, folderViews.views.own(DiskPath(folderPath)) != nil else { return }  // path-border
        let before = shownOrder
        folderViews.update(from: tab.windowID) { $0.remove(DiskPath(folderPath)) }  // path-border
        folderView = folderViewUse(for: folderPath).map(FolderViewOnScreen.init)
        showFolderView()
        if before != shownOrder { viewChanged() }
    }

    /// Reset in Folder View Options: nothing kept and Apply to Subfolders off, on screen until Save, which removes the
    /// folder's customization. (View ▸ Folder View ▸ Reset Folder View removes it at once.)
    func clearFolderViewOnScreen() {
        guard folderView?.isOwnSaved == true else { return }
        changeOnScreen { view in
            view.shown = FolderViewKeeps()
            view.shownSubfolders = false
        }
    }

    /// A Keep box in Folder View Options: the setting is kept, with its value on screen, or not kept any more; on
    /// screen until Save.
    func setFolderViewKeeps(_ setting: FolderViewSetting, _ keeps: Bool) {
        let current = shownKeeps
        changeOnScreen { view in
            if keeps {
                view.shown.take(setting, from: current)
            } else {
                view.shown.forget(setting)
            }
        }
    }

    /// "Each View's Options" in Folder View Options: every view's own options kept, with their values on screen, or
    /// none; on screen until Save.
    func setFolderViewKeeps(_ settings: [FolderViewSetting], _ keeps: Bool) {
        let current = shownKeeps
        changeOnScreen { view in
            for setting in settings {
                // One kept already keeps its value: checking the box over them keeps the others.
                if !keeps {
                    view.shown.forget(setting)
                } else if !view.shown.keeps(setting) {
                    view.shown.take(setting, from: current)
                }
            }
        }
    }

    /// A value changed in Folder View Options: kept, with that value, on screen until Save.
    /// The value already on screen, chosen again, is no change: it doesn't start keeping the setting, and Save stays
    /// dimmed, as a setting changed back by hand is no change (a Keep box checked does keep it).
    func setFolderViewValue(_ setting: FolderViewSetting, _ change: (inout FolderViewKeeps) -> Void) {
        var current = shownKeeps
        // The View there is the folder's own where it keeps one, under the pane's Viewer view too.
        if setting == .view, let kept = folderViewShown(.view) { current.take(.view, from: kept) }
        var keeps = current
        change(&keeps)
        // A view chosen there shows: the pane's Viewer view gives way to it, as to any view chosen, also where it is
        // the folder's view already (`showShownMode` asks about edits not saved).
        let leavesViewer =
            setting == .view && keeps.view != .viewer && viewMode == .viewer && searchStore?.showsResults != true
        if leavesViewer { viewMode = PaneViewResolution.paneViewAfterViewer(viewBeforeViewer) }
        guard keeps != current else {
            if leavesViewer { showFolderView() }
            return
        }
        changeOnScreen { $0.shown.take(setting, from: keeps) }
    }

    /// Apply to Subfolders, on screen until Save.
    func setFolderViewSubfolders(_ on: Bool) {
        changeOnScreen { $0.shownSubfolders = on }
    }
}

/// The words the folder view's symbol, popovers and menus use.
enum FolderViewText {
    /// The folder's last name, or the path for the disk.
    static func name(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        return name.isEmpty || name == "/" ? path : name
    }

    static func tooltip(_ view: FolderViewOnScreen) -> String {
        if view.isDraft { return "No view of its own \u{00B7} Unsaved changes" }
        let whose =
            view.use.own ? "This folder’s view" : "Folder view from “\(name(view.use.view.path.string))”"
        let keeps = view.saved.isEmpty ? " (keeps nothing)" : ""
        return whose + keeps + (view.hasUnsavedChanges ? " · Unsaved changes" : "")
    }

    /// A setting's value, as the tooltips of changed settings say what is saved: "Viewer, closes to Icons", "Date
    /// Modified, descending", "160 pt", "Name Below", "Neutral Gray". Empty where it isn't kept.
    static func value(_ setting: FolderViewSetting, of keeps: FolderViewKeeps) -> String {
        if let preview = setting.previewPart {
            guard let kept = keeps.sizes[preview.layout] else { return "" }
            switch preview.part {
            case .size: return kept.size.map { "\($0) pt" } ?? ""
            case .captions: return kept.captions.map(captions) ?? ""
            case .background: return kept.background?.title ?? ""
            case .sidecars: return kept.sidecars?.title ?? ""
            }
        }
        if let part = setting.viewerPart {
            guard let viewer = keeps.viewer else { return "" }
            switch part {
            case .captions: return viewer.captions.map(captions) ?? ""
            case .filmstrip: return viewer.filmstrip.map(filmstrip) ?? ""
            case .background: return viewer.background?.title ?? ""
            case .sidecars: return viewer.sidecars?.title ?? ""
            case .editing: return viewer.editing.map { $0 ? "Edit" : "Read" } ?? ""
            case .pictureTools: return viewer.pictureTools.map(tools) ?? ""
            case .pointerTool: return viewer.pointerTool?.label ?? ""
            case .rawFiles: return viewer.rawFiles?.title ?? ""
            }
        }
        switch setting {
        case .view:
            guard let view = keeps.view else { return "" }
            guard view == .viewer, let closesTo = keeps.viewerClosesTo else { return view.menuName }
            return "Viewer, closes to \(closesTo.menuName)"
        case .groupBy:
            guard let groupBy = keeps.groupBy else { return "" }
            return keeps.groupReversed == true ? "\(groupBy.title), reversed" : groupBy.title
        case .sort:
            guard let sort = keeps.sort else { return "" }
            return "\(sort.by.title), \(sort.direction == .asc ? "ascending" : "descending")"
        case .foldersFirst:
            guard let foldersFirst = keeps.foldersFirst else { return "" }
            return foldersFirst ? "Before Files" : "Mixed with Files"
        case .columns:
            guard let columns = keeps.columns else { return "" }
            return columnNames(columns)
        case .icons:
            return keeps.sizes.iconSize.map { "\($0) pt" } ?? ""
        case .compactList:
            return keeps.sizes.compactListWidth.map { "\($0) pt" } ?? ""
        default:
            return ""
        }
    }

    /// The List's columns shown, in their order, Name first: "Name, Date Modified, Size, Kind".
    static func columnNames(_ columns: FolderViewColumns) -> String {
        DetailsColumns.visible(visibility: columns.visibility, order: columns.order).map(DetailsColumns.title)
            .joined(separator: ", ")
    }

    /// A preview view's captions: "Name Below", "None".
    static func captions(_ captions: PreviewCaptions) -> String {
        captions.caption == .none ? captions.caption.title : "\(captions.caption.title) \(captions.place.title)"
    }

    /// The filmstrip's size, captions and side: "64 pt", "96 pt, Names on One Line", "96 pt, Names on Two Lines, On
    /// Right".
    static func filmstrip(_ look: FilmstripLook) -> String {
        let names = look.caption == .none ? "" : ", Names on \(look.caption.title)"
        return "\(look.size) pt\(names)\(look.side == .bottom ? "" : ", \(look.side.title)")"
    }

    /// The Viewer's parts kept: "Name Under · on Black · sidecars folded · Read · Filmstrip, Info · Zoom Tool · RAW Only
    /// · Edits",
    /// with Follow where a tab view keeps it (`follows`). Three picture tools or more are counted; the pointer tool is
    /// named where there is one.
    static func viewer(_ keeps: ViewerKeeps, follows: Bool? = nil) -> String {
        var parts: [String] = []
        if let captions = keeps.captions {
            parts.append(captions.caption == .none ? "no captions" : self.captions(captions))
        }
        if let filmstrip = keeps.filmstrip { parts.append("filmstrip \(self.filmstrip(filmstrip))") }
        if let background = keeps.background { parts.append("on \(background.title)") }
        if let sidecars = keeps.sidecars { parts.append(sidecars == .fold ? "sidecars folded" : "sidecars as files") }
        if let editing = keeps.editing { parts.append(editing ? "Edit" : "Read") }
        if let follows { parts.append(follows ? "follows" : "own selection") }
        if let shown = keeps.pictureTools { parts.append(tools(shown)) }
        if let pointer = keeps.pointerTool?.tool { parts.append(pointer.label) }
        if let raw = keeps.rawFiles { parts.append(raw.title) }
        return parts.joined(separator: " \u{00B7} ")
    }

    /// The picture tools shown: "Filmstrip, Info", "3 picture tools", "no picture tools".
    static func tools(_ shown: PictureToolsShown) -> String {
        let on = PictureToolsShown.rows.filter { shown[keyPath: $0.tool] }.map(\.title)
        return on.isEmpty ? "no picture tools" : on.count > 2 ? "\(on.count) picture tools" : on.joined(separator: ", ")
    }

    /// What is saved of a setting changed on screen, for the tooltip of its mark.
    static func saved(_ setting: FolderViewSetting, of view: FolderViewOnScreen) -> String {
        let saved = view.saved
        guard saved.keeps(setting) else { return "Saved: not kept" }
        let value = value(setting, of: saved)
        return view.shown.keeps(setting) ? "Saved: \(value)" : "Saved: kept, \(value)"
    }
}
