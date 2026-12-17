// The entries and their details, the order, the folder sizes and size bars, and the selection
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// The part of the window's services the pane reads from.
struct ContentLoaders {
    /// Until the window wires its own.
    static let placeholder = ContentLoaders(
        metadata: { _, _, _, _ in [] }, hiddenCount: { _ in 0 }, iconStore: { nil },
        homePath: DiskPath.home.string, openPrivacySettings: {})

    /// The details of items in the folder. `listedAdded` has the Date Added the folder read gave each of them that came
    /// from a listing; the others are asked for theirs. `listedKinds` has what the folder read made of each.
    var metadata:
        @MainActor (
            _ folder: String, _ paths: [String], _ listedAdded: [DiskPath: Int64?],
            _ listedKinds: [DiskPath: BrowseyFileSystem.EntryKind]
        ) async -> [EntryMetadata]
    /// How many items a folder has with hidden files shown.
    var hiddenCount: @MainActor (_ folder: String) async -> Int
    var iconStore: @MainActor () -> FileIconStore?
    var homePath: String
    var openPrivacySettings: @MainActor () -> Void
    /// The value of a field for each of the paths, in their order: what search results ordered or grouped by a date,
    /// the size or the tags read for every result.
    var values: @MainActor (_ paths: [String], _ field: ItemValueField) async -> [ItemValue] = { paths, _ in
        paths.map { _ in .number(nil) }
    }
    /// Forgets what the response cache keeps of `paths`' details, so a read of them reads the disk: a read of their
    /// folder found they changed though no change named them, or the same search ran again.
    var forgetCachedDetails: @MainActor (_ paths: [String]) -> Void = { _ in }
    /// Reads the filter bar's dates the listing didn't give (Date Taken, Date Last Opened, a link's dates) off the
    /// main thread with cooperative cancel.
    var filterDates:
        @MainActor (_ paths: [String], _ field: DateFilterField, _ timeZone: TimeZone, _ cancel: ReadCancel)
            async -> [Int64?]? = { paths, _, _, _ in paths.map { _ in nil } }
    /// Items' Finder tags, names and colors.
    var tags: @MainActor (_ paths: [String]) async -> [DiskPath: [FinderTag]] = { paths in
        await BlockingWork.runUnlessCancelled(qos: .utility) {
            Dictionary(paths.map { (DiskPath($0), FinderTags.shown($0)) }, uniquingKeysWith: { first, _ in first })
        } ?? [:]
    }
}

/// Holds the view of the folder, the states over it, and the background's menu and drops.
final class ContentContainerView: NSView {
    var paneView: NSView? {
        didSet {
            oldValue?.removeFromSuperview()
            if let paneView { addSubview(paneView, positioned: .below, relativeTo: stateView) }
            needsLayout = true
        }
    }
    let stateView = ContentStateView()
    /// The ring of a pane that takes a drop into the folder on screen.
    let dropRing = PaneDropRingView()
    /// The pane's filter bar, across the top of the list.
    let filterBar = ListFilterBarView()
    var topInset = 0.0 {
        didSet { needsLayout = true }
    }
    var backgroundMenu: () -> NSMenu? = { nil }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(stateView)
        addSubview(filterBar)
        addSubview(dropRing)
        setAccessibilityIdentifier("content")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        layoutFilterBar()
        (paneView as? RowsBelowCard)?.roomAboveRows = stateView.roomAboveRows(width: bounds.width)
        dropRing.frame = bounds
    }

    /// The view and the states start under the filter bar while it shows, so nothing in the list is under it. Done at
    /// once when the bar comes or goes, so the selection is brought into view in the list's new height.
    func layoutFilterBar() {
        let bar = filterBar.isShowingFilter ? min(bounds.height, CGFloat(ListFilterBarView.height)) : 0
        let barFrame = NSRect(x: 0, y: 0, width: bounds.width, height: bar)
        if filterBar.frame != barFrame { filterBar.frame = barFrame }
        let paneFrame = NSRect(x: 0, y: bar, width: bounds.width, height: max(0, bounds.height - bar))
        if let paneView, paneView.frame != paneFrame { paneView.frame = paneFrame }
        let stateFrame = NSRect(
            x: 0, y: bar + topInset, width: bounds.width, height: max(0, bounds.height - bar - topInset))
        if stateView.frame != stateFrame { stateView.frame = stateFrame }
    }

    override func menu(for event: NSEvent) -> NSMenu? { backgroundMenu() }
}

/// The content side of the window: the current view of the folder, the states, and the status line.
final class ContentPaneController: NSViewController, ContentPaneHost {
    // MARK: What the window wires

    var loaders: ContentLoaders
    /// Open the entries; `true` for a folder to open in a new tab.
    var onActivate: (([DirectoryEntry], Bool) -> Void)?
    /// A double-click: the items it acts on (the selection it was made in), the one double-clicked, and whether ⌘
    /// (a new tab) and ⌥ (the other choice of Settings) were held.
    var onDoubleClick:
        ((_ entries: [DirectoryEntry], _ clicked: DirectoryEntry, _ newTab: Bool, _ option: Bool) -> Void)?
    /// The selection a click narrowed to one item, kept until the next click begins: a double-click on that item acts
    /// on them all.
    private var narrowedFrom: (path: DiskPath, selection: ContentSelection)?
    /// The last press on the pane's items or empty space, and how it was counted (`pressCount`).
    private var lastPress: (key: DiskPath?, time: TimeInterval, count: Int)?
    var onSortRequested: ((SortByPreference) -> Void)?
    var onSortSetFromOutside: ((SortByPreference, Bool) -> Void)?
    var onSelectionChanged: ((ContentSelection) -> Void)?
    var onColumnWidthsChanged: (([DetailColumn: Double]) -> Void)?
    /// The List header's right-click menu, for the column clicked (nil: between columns).
    var onHeaderMenu: ((DetailColumn?) -> NSMenu?)?
    var onColumnMoved: ((DetailColumn, DetailColumn?) -> Void)?
    var onCompactListWidthChanged: ((Int) -> Void)?
    var onIconSizeChanged: ((Int) -> Void)?
    /// The Previews view's size was set, for the layout it shows.
    var onPreviewSizeChanged: ((PreviewsLayout, Int) -> Void)?
    var onPreviewLookChanged: ((PreviewsLayout, PreviewLook) -> Void)?
    /// How sidecars show was chosen in the pane (View ▸ Sidecar Files, the status bar): the pane keeps it.
    var onSidecarModeChanged: ((PreviewsLayout, SidecarMode) -> Void)?
    /// The Viewer view's sidecars were chosen: the pane keeps the choice, and the app's from then on.
    var onViewerSidecarsChanged: ((SidecarMode) -> Void)?
    /// The keys the size slider's tooltip names, as chosen in Settings.
    var sizeShortcuts = ShortcutDisplay.defaults {
        didSet { if sizeShortcuts != oldValue { syncSizeSlider() } }
    }
    /// The menu for a right-click on items or on the background.
    var contextMenuProvider: (([DirectoryEntry]?) -> NSMenu?)?
    var dragHooks = ContentDragHooks()
    /// The items on the clipboard the rows mark, and the drop target a drag is over.
    var clipboardMarks: ClipboardMarks?
    var dropTarget: (path: String, state: DropTargetState)?
    var onSearchSubfolders: (() -> Void)?
    /// The filter bar's other mode was chosen: that way of matching is wanted in this view.
    var onToggleFilterMode: (() -> Void)?
    /// The keys of the commands, as Settings has them (the window wires its own).
    var shortcutsProvider: () -> ResolvedShortcuts = { ShortcutCommands.defaultResolved }
    /// The tag keys' keys by tag, for the filter bar's Tags (the window wires its own).
    var tagKeyLabels: () -> [String: String] = { [:] }
    /// Return with an item selected (Open or Rename, as the Return key setting says), Tab, and a command the window runs
    /// for a key the menu does not listen for.
    var onReturn: (() -> Void)?
    var onSwitchPane: (() -> Void)?
    var onCommand: ((ShortcutCommandID) -> Bool)?
    /// A name was typed into the rename field: the window carries the rename out (and answers with `endRename` or
    /// `refuseRename`).
    var onRenameSubmit: ((_ path: String, _ name: String) -> Void)?
    /// A rename began or ended (the folder watch holds outside changes while one is under way).
    var onRenameStateChanged: (() -> Void)?
    /// The rename's item left the list while a refusal was showing: the refusal is said some other way.
    var onRenameLost: ((_ path: String, _ refusal: String?) -> Void)?
    /// The selection, its details or a folder size changed: the Info views describe it again.
    var onDetailsChanged: (() -> Void)?
    /// This window changed the tags of some items (`tagsChanged`).
    var onTagsChanged: (() -> Void)?
    /// Tags were read for some items: what `tagsNow` says may have changed.
    var onTagsRead: (() -> Void)?
    /// The active folder view stopped scrolling and flushed any deferred refreshes.
    var onScrollIdle: (() -> Void)?
    /// A List header asked for the search results to be ordered by a column.
    var onSearchSort: ((SearchResultsSortByPreference) -> Void)?
    var onSearchSortSet: ((SearchResultsSortByPreference, SortDirectionPreference) -> Void)?
    /// The text narrowing the list changed (typed into the results, or cleared): the results bar's field mirrors it.
    var onFilterChanged: ((String) -> Void)?
    /// The typed name or the bar's filters changed: the View menu's filter items follow.
    var onFilterStateChanged: (() -> Void)?

    // MARK: State

    let folderSizes: WindowFolderSizes
    private(set) var mode: ExplorerViewMode
    private(set) var folderPath = ""
    private(set) var listedVersion: UInt64 = 0
    private(set) var selectionItemsVersion: UInt64 = 0
    private var detailsVersion: UInt64 = 0
    private var folderSizesVersion: UInt64 = 0
    private var cachedSelectedEntries: (itemsVersion: UInt64, listedVersion: UInt64, entries: [DirectoryEntry])?
    private var cachedSelectionStatus:
        (
            itemsVersion: UInt64, listedVersion: UInt64, detailsVersion: UInt64, folderSizesVersion: UInt64,
            items: Set<DiskPath>, size: SelectionSize
        )?
    private var skipNextListedObserver = false
    private(set) var listed: [DirectoryEntry] = [] {
        didSet {
            listedVersion &+= 1
            guard !skipNextListedObserver else { return }
            sourceVersion &+= 1
            listedHasPictures = nil
            listedTagColors.removeAll(keepingCapacity: true)
            if searchDisplay == nil {
                for entry in listed {
                    if let colors = entry.tagColors {
                        listedTagColors[DiskPath(entry.path)] = colors
                    }
                }
            }
            // Names and, over search results, the folders they are in: no more than the list holds.
            foldedNames.limit = max(Self.foldedNamesFloor, listed.count * 2)
        }
    }
    /// Listed tag colors for the sparse subset of items whose listing carried a Finder label, so tag completion can
    /// diff visible tag colors without constructing the full listed path index for an entire large folder.
    private var listedTagColors: [DiskPath: [FinderTagColor]] = [:]
    /// Called when a tag read discovers changed tags or colors and asks the pane to refresh those paths.
    var onTagRefresh: ((Set<DiskPath>) -> Void)?
    private struct ViewportFlight {
        var id: Int
        var task: Task<Void, Never>
        var paths: [String]
        var pathSet: Set<DiskPath>
        var generation: Int
    }

    private(set) var isActivelyScrolling = false
    private var pendingStatusUpdate = false
    private var durableMetadataPaths = Set<DiskPath>()
    private var durableTagPaths = Set<DiskPath>()
    private var viewportMetadataID = 0
    private var viewportMetadataFlights: [ViewportFlight] = []
    private var viewportTagID = 0
    private var viewportTagFlights: [ViewportFlight] = []
    /// Whether any background metadata, tag, filter-date, or search-value read is currently in flight.
    var hasPendingBackgroundReads: Bool {
        !viewportMetadataFlights.isEmpty || !viewportTagFlights.isEmpty || filterDateReadTask != nil
            || searchValues.isReading || isReadingDetails || metadataFlushQueued
    }
    private(set) var entries: [DirectoryEntry] = []
    /// Whether the listing holds a picture, which offers the bar's Rating menu: worked out once a listing, when the bar
    /// asks.
    private var listedHasPictures: Bool?
    private var offersRating: Bool {
        if let known = listedHasPictures { return known }
        let found = listed.contains {
            !$0.isDirectoryLike && PreviewFacts.kind(ofExtension: $0.fileExtension) == .picture
        }
        listedHasPictures = found
        return found
    }
    /// The folder's listing whole, its sidecars among it, and which of its items are sidecars of which pictures: what
    /// `listed` is made of, the sidecars left out while the pane folds them (View ▸ Sidecar Files). Kept while search
    /// results show, which have no sidecars folded.
    private(set) var listedWhole: [DirectoryEntry] = []
    private(set) var sidecars = ListingSidecars.none
    /// Sidecars selected alone as the pane came into a view that folds them, shown as items there until the pane
    /// leaves the view, goes to another folder or search results, or the sidecar choice changes: through refreshes, and
    /// with the selection moved off them, so nothing shifts under the person.
    private(set) var sidecarsKeptShown: Set<DiskPath> = []
    /// The pictures of a folder read again whose sidecars changed: those of each sidecar among `changedPaths` (nil:
    /// every sidecar's) before and now, and those whose sidecars came or went, of `among` alone where it is given (the
    /// only pictures whose pairing may have changed).
    ///
    /// With `stayed`, the items listed both before and now, a folder's listing read again: only pictures among them
    /// count, as one that left or came (moved to the Trash with its sidecars, brought back by Undo) has nothing on
    /// screen to draw again, and what was made of it is of the same sidecars. Each picture's sidecars by name
    /// (`ListingSidecars.byName`, those hidden by their flag among them) count where their date or size changed, named
    /// by the change or not: a read may find a sidecar written after the change it answers, whose own change then
    /// finds it as it was read; and one with neither (a link) where the change may be it, as a change on disk may
    /// merely name a sidecar (another app's tags, a write of Browsey's own heard again).
    static func picturesTouched(
        by changedPaths: [String]?, before: ListingSidecars, now: ListingSidecars, among: Set<DiskPath>? = nil,
        stayed: Set<DiskPath>? = nil
    ) -> Set<DiskPath> {
        var touched = Set<DiskPath>()
        let changed = changedPaths.map { Set($0.lazy.map(DiskPath.init)) }
        if let stayed {
            struct Stamp: Equatable {
                let modifiedMs: Int64?
                let sizeBytes: Int64?
            }
            var was: [DiskPath: Stamp] = [:]
            for entries in before.byName.values {
                for entry in entries {
                    was[DiskPath(entry.path)] = Stamp(modifiedMs: entry.modifiedMs, sizeBytes: entry.sizeBytes)
                }
            }
            for (picture, entries) in now.byName where stayed.contains(picture) {
                for entry in entries {
                    let sidecar = DiskPath(entry.path)
                    // One that came or went is a pairing that changed, below.
                    guard let stampBefore = was[sidecar] else { continue }
                    let stamp = Stamp(modifiedMs: entry.modifiedMs, sizeBytes: entry.sizeBytes)
                    // One with no time and size to tell by (a link) is taken as changed when a change may be it: named,
                    // or a read that names everything; not when the read named nothing and only compares.
                    let unstamped = stamp.modifiedMs == nil && stamp.sizeBytes == nil
                    let named = changed.map { $0.isEmpty ? false : $0.contains(sidecar) } ?? true
                    guard stamp != stampBefore || (unstamped && named) else { continue }
                    touched.insert(picture)
                    break
                }
            }
        } else {
            for sidecars in [before, now] where changed?.isEmpty != true {
                for (sidecar, pictures) in sidecars.picturesOf where changed?.contains(sidecar) != false {
                    touched.formUnion(pictures)
                }
            }
        }
        // A pairing that changed: in what is folded (`byPicture`), or in what is read (`byName`, the hidden ones too).
        let candidates =
            among
            ?? Set(before.byPicture.keys).union(now.byPicture.keys).union(before.byName.keys).union(now.byName.keys)
        for picture in candidates where stayed?.contains(picture) != false && !touched.contains(picture) {
            for (was, isNow) in [(before.byPicture, now.byPicture), (before.byName, now.byName)] {
                if Set((was[picture] ?? []).map(\.path)) != Set((isNow[picture] ?? []).map(\.path)) {
                    touched.insert(picture)
                    break
                }
            }
        }
        return touched
    }

    /// Whether two entries of a path are of the item as it was: its kind, its times (Date Added among them) and size,
    /// its permissions, its tags (their colors, and their names where both listings read them) and its custom icon,
    /// each where both listings gave it; with `sameGroups` (both listings grouped alike, `groupedAlike`), its group's
    /// date (Date Last Opened among them) and first tag too. What a listing reads only for an order or other groups
    /// (Date Taken, a group's date, the first tag, a kind's name, a size asked for) is no change of the item, so a new
    /// order or groups leave its details be.
    static func sameItem(_ left: DirectoryEntry, _ right: DirectoryEntry, sameGroups: Bool = false) -> Bool {
        func same<V: Equatable>(_ one: V?, _ other: V?) -> Bool { one == nil || other == nil || one == other }
        if sameGroups, left.groupTimeMs != right.groupTimeMs || left.firstTag != right.firstTag { return false }
        return left.kind == right.kind && left.isSymlink == right.isSymlink
            && same(left.modifiedMs, right.modifiedMs) && same(left.sizeBytes, right.sizeBytes)
            && same(left.createdMs, right.createdMs) && same(left.addedMs, right.addedMs)
            && same(left.permissionMode, right.permissionMode) && same(left.tagNames, right.tagNames)
            && left.tagColors == right.tagColors && left.tagColor == right.tagColor
            && left.hasCustomIcon == right.hasCustomIcon
    }

    /// Whether two listings read their groups alike, so a group's date or first tag that differs is the item's own
    /// change: the same groups, and for Date Taken the same time zone, in which a camera's clock is another instant.
    static func groupedAlike(_ before: ListingReads, _ after: ListingReads) -> Bool {
        before.groupRead == after.groupRead
            && (before.groupRead != .dateTaken || before.dateTakenTimeZoneID == after.dateTakenTimeZoneID)
    }

    /// The items a read of their folder found changed on disk, though no change named them: those listed before that
    /// changed themselves, and those listed again with details still `known` from when they were listed before (a hidden
    /// file hidden and shown again, an item gone and back). One listed for the first time has nothing read to be out of
    /// date.
    static func foundChanged(
        _ diff: DirectoryListingDiff.Kept<DirectoryEntry>, known: PathReadCache<EntryMetadata>
    ) -> [String] {
        diff.itemsChanged + diff.came.filter { known.knows(DiskPath($0)) }
    }

    /// The pictures whose sidecars changed on disk (`picturesTouched`): a viewer showing one reads it again.
    var onSidecarsChanged: (([String]) -> Void)?
    /// The results' pairing by folder, kept from one poll to the next of the same results (`ListingSidecars.ofResults`).
    private var resultsPairing = ResultsPairing()
    /// The results with no time of their own the search's walk under way has brought so far (`showSearch`).
    private var unstampedThisWalk = Set<DiskPath>()
    /// The shared sidecars being read now (`narrowSharedSidecars`), not asked for again until they are read.
    private var sidecarsReading = Set<DiskPath>()
    /// Awaited before the shared sidecars are read: lets a test hold a read while the folder is read again.
    var sidecarsReadWaits: (@MainActor () async -> Void)?
    /// What each shared sidecar read said it is for (`photoshop:SidecarForExtension`, nil for none), by its path, with
    /// the time and size its entry had then: the pairings, made again by a folder read, a search's results or their
    /// end, are narrowed by it at once, and only a sidecar not read yet, or changed since, is read again.
    private var sidecarsNamed: [DiskPath: (modified: Int64?, size: Int64?, ext: String?)] = [:]
    private(set) var selection = ContentSelection.empty {
        didSet {
            if !ContentSelection.samePaths(oldValue.paths, selection.paths) {
                selectionItemsVersion &+= 1
            }
        }
    }
    /// What the pane shows in place of items: `loading` while a read is under way, otherwise what the last one
    /// settled on.
    var loadState: ContentLoadState { loading == nil ? settled : .loading }
    /// What the last read settled on, kept while the next one is under way: a read that opens nothing goes back to it.
    private var settled = ContentLoadState.idle
    /// A read under way that isn't quiet. With nothing on screen the loading card shows after a moment.
    private var loading: Loading?

    private struct Loading {
        var cardShown = false
        var timer: TimerToken?
    }
    /// What waits out the Loading… delay; tests move it by hand.
    var timers: any TimerScheduling = TaskTimerScheduler()
    /// A Go To that couldn't read its folder (`directoryError` over the folder still shown): the error card shows over
    /// the items until the next folder is read.
    private(set) var readError: FolderReadError?
    private(set) var hiddenItemCount = 0
    private(set) var sortBy = SortByPreference.name
    private(set) var sortDirection = SortDirectionPreference.asc
    private(set) var foldersFirst = true
    /// What the folder's items are grouped by, and search results by (View ▸ Group By).
    private(set) var groupBy = GroupByPreference.none
    private(set) var searchGroupBy = GroupByPreference.none
    /// The groups in the reverse of their order (View ▸ Group By ▸ Reverse Group Order), the folder's and the results'.
    private(set) var groupReversed = false
    private(set) var searchGroupReversed = false
    /// Whether the groups on screen are reversed: search results' own while they show.
    var activeGroupReversed: Bool { searchDisplay != nil ? searchGroupReversed : groupReversed }
    /// What the list on screen is grouped by: search results' own while they show.
    var activeGroupBy: GroupByPreference { searchDisplay != nil ? searchGroupBy : groupBy }
    /// The groups shown, in order, each with where its items are in `entries`; none while nothing is grouped.
    private(set) var groups: [ShownGroup] = []
    private var dayObserver: (any NSObjectProtocol)?
    private var timeZoneObserver: (any NSObjectProtocol)?
    /// The day the date groups count from; tests move it.
    var now: () -> Date = { AppClock.now }
    /// The time zone the Date filter resolves civil periods in; tests move it.
    var currentTimeZone: () -> TimeZone = { .current }
    /// What search results are ordered or grouped by and don't carry, read for every result while it is needed.
    private(set) var searchValues = SearchValues(read: { paths, _ in paths.map { _ in .number(nil) } })
    private(set) var includeHidden = false
    private(set) var columnState = ListColumnState.standard
    private(set) var listFilter = ListFilterTyping()
    /// The view's own mode, which its next filter starts in, and the mode of the filter typed now. A view takes the
    /// mode new views start with when it opens (a pane, a tab, a window, the results of a new search); after that only
    /// its own Fuzzy and Contains change it, never the setting or another view.
    private(set) var viewFilterMode = NameMatchMode.fuzzy
    private var typedFilterMode = NameMatchMode.fuzzy
    /// The typed filter's mode, or with none typed the view's.
    var filterMode: NameMatchMode { filter.isEmpty ? viewFilterMode : typedFilterMode }
    /// The filter as it finds names, and the marks it gave names, kept until the text or the mode changes.
    private var filterMatcher: NameMatcher?
    private var filterMarks: [StoredName: [HighlightRange]] = [:]
    /// The filter typed matches nothing: the state says so in place of the view.
    private var nothingMatches = false
    /// Whether the pane says something in place of the items (`refreshState`).
    private var stateShown = false
    var filter: String { listFilter.query }
    private(set) var inlineRename: InlineRenameState?
    /// Counted for the whole app, not per tab: the drafts of renames are kept by this number, and a rename left open in
    /// one tab must not lend what was typed to another tab's.
    private static var renameSessions = 0
    private(set) var entryPaths: [String] = []
    /// Each shown entry's path as the disk spells it, in order: what a row and the selection are found by, byte for
    /// byte. Made once with the order, so no row is given one again as it is drawn.
    private(set) var entryKeys: [DiskPath] = []
    private var positionsCache: [DiskPath: Int]?
    /// Monotonic token incremented whenever `entryKeys` or `groups` changes so panes can preserve their path-to-row
    /// indices and listing tokens across in-place refreshes.
    private(set) var keysVersion = 1
    /// The details of the rows asked for. They start over with another folder or other search results.
    private var details = PathReadCache<EntryMetadata>() {
        didSet { detailsVersion &+= 1 }
    }
    /// Items that changed on disk: they keep what is shown until their details are read again.
    var staleMetadata: Set<String> { Set(details.stale.map(\.string)) }
    /// Items whose details are being read, and those a read found nothing for.
    var readingMetadata: Set<String> { Set(details.reading.map(\.string)) }
    var unansweredMetadata: Set<String> { Set(details.unanswered.map(\.string)) }
    /// Details asked for and not sent yet: they go together, a batch per folder, once the rows have all asked.
    private var metadataQueue: [String] = []
    /// The Date Added and the kind of the folder's rows asked for by their entries, as their listing gave them, until
    /// they are read: so the rows on screen are not looked up among all of the folder's.
    private var queuedAdded: [DiskPath: (addedMs: Int64?, kind: BrowseyFileSystem.EntryKind)] = [:]
    private var metadataFlushQueued = false
    /// The Finder tags of the rows on screen. They start over with another folder.
    private var tags = PathReadCache<[FinderTag]>()
    private var windowActive = true
    /// Indices into `listed` by path, each path byte for byte: two names that differ only in how an accent is encoded
    /// are two rows. Made lazily when repeated lookups need it (not for every folder opened).
    private var listedIndexCache: [DiskPath: Int]?
    var hasListedIndexCacheForTests: Bool { listedIndexCache != nil }
    var hasPositionsCacheForTests: Bool { positionsCache != nil }
    private var linearListedLookupCount = 0
    /// Whether `entries` shares the exact same backing buffer as `listed`, proving `positionsCache` and
    /// `listedIndexCache` index the same sequence and may share one dictionary.
    private var entriesMatchListed = false

    private static func sameBuffer(_ left: [DirectoryEntry], _ right: [DirectoryEntry]) -> Bool {
        left.count == right.count
            && left.withUnsafeBufferPointer { kept in
                right.withUnsafeBufferPointer { kept.baseAddress == $0.baseAddress }
            }
    }

    private func invalidateListedIndex() {
        listedIndexCache = nil
        linearListedLookupCount = 0
        entriesMatchListed = false
    }

    private func bumpKeysVersion() {
        keysVersion &+= 1
        if keysVersion == 0 { keysVersion = 1 }
    }

    private var listedIndexByPath: [DiskPath: Int] {
        if let listedIndexCache { return listedIndexCache }
        if entriesMatchListed, let positionsCache {
            listedIndexCache = positionsCache
            return positionsCache
        }
        var made: [DiskPath: Int] = [:]
        made.reserveCapacity(listed.count)
        for (index, entry) in listed.enumerated() {
            let key = DiskPath(entry.path)
            if made[key] == nil { made[key] = index }
        }
        listedIndexCache = made
        return made
    }

    /// Finds one listed item's index without building a full dictionary on the first couple of lookups for a listing,
    /// promoting to `listedIndexByPath` once repeated lookups occur on the same stable listing.
    private func listedIndex(of key: DiskPath) -> Int? {
        if let listedIndexCache { return listedIndexCache[key] }
        if entriesMatchListed, let positionsCache {
            listedIndexCache = positionsCache
            return positionsCache[key]
        }
        linearListedLookupCount += 1
        if linearListedLookupCount > 2 { return listedIndexByPath[key] }
        return listed.firstIndex { DiskPath($0.path) == key }
    }

    private var barScaleCache: (listedCount: Int, version: Int, scale: Int64?)?
    /// The order on screen just before a write or a drag took items away. Their sizes are forgotten first, and a size
    /// order puts a folder without one at the end, so where a selected one stood is counted in this order instead.
    /// Used once, by the selection letting go of what left, and dropped when the selection changes.
    private var orderBeforeRemoval: [String]?
    private var updatingSearchStatus = false
    /// While search results show: what is shown in place of the folder, and the folder as it was, which comes
    /// back when the results are put away.
    private(set) var searchDisplay: ContentSearchDisplay? {
        didSet {
            if !updatingSearchStatus { sourceVersion &+= 1 }
        }
    }
    /// Counts the changes to what the filter looks through (the folder's items, the search's results), so a narrowing
    /// filter knows whether what it kept still stands.
    private var sourceVersion = 0
    /// What the filter kept last: for the text, mode and source it was made from. Text that only grows narrows these.
    private var lastFiltered: (text: String, mode: NameMatchMode, version: Int, results: [SearchResultItem]?)?
    /// The names beyond ASCII the filter folded, for the folder or search results on screen: let go of with them.
    let foldedNames = FoldedNameCache(limit: ContentPaneController.foldedNamesFloor)
    private static let foldedNamesFloor = 1_000
    private(set) var search: ContentSearchContext?
    private var keptFolder: KeptFolder?
    /// The folder's listing kept under search results, for when they close.
    var keptFolderListing: [DirectoryEntry]? { keptFolder?.listedWhole }

    private struct KeptFolder {
        var filterMode: NameMatchMode
        /// The folder's listing whole and its sidecars, while the results have their own.
        var listedWhole: [DirectoryEntry]
        var sidecars: ListingSidecars
        var reads: ListingReads
        var loadState: ContentLoadState
        var hiddenItemCount: Int
        var details: PathReadCache<EntryMetadata>
        var scroll: (top: Double, left: Double)
    }
    private var observation: AppearanceModel.Observation?
    private var windowObservers: [any NSObjectProtocol] = []

    private(set) var pane: (any FolderPane)?

    /// Installs a custom pane for unit tests that observe repaint vs refresh calls directly.
    func setPaneForTests(_ pane: any FolderPane) {
        self.pane = pane
    }
    let container = ContentContainerView()
    private let shell = ContentPaneView()

    var theme: Theme { AppearanceModel.shared.theme }
    var iconStore: FileIconStore? { loaders.iconStore() }

    init(mode: ExplorerViewMode = .details, folderSizes: WindowFolderSizes, loaders: ContentLoaders) {
        self.mode = mode
        self.folderSizes = folderSizes
        self.loaders = loaders
        super.init(nibName: nil, bundle: nil)
        folderSizes.observe(self) { [weak self] in self?.folderSizesChanged() }
        searchValues = SearchValues(read: { [weak self] paths, field in
            await self?.loaders.values(paths, field) ?? []
        })
        searchValues.changed = { [weak self] in self?.searchValuesArrived() }
        // The date groups and Date filter change at midnight and on system time zone changes.
        dayObserver = NotificationCenter.default.addObserver(forName: .NSCalendarDayChanged, object: nil, queue: .main)
        {
            [weak self] _ in
            MainActor.assumeIsolated { self?.dayChanged() }
        }
        timeZoneObserver = NotificationCenter.default.addObserver(
            forName: .NSSystemTimeZoneDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.timeZoneChanged() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        if let dayObserver { NotificationCenter.default.removeObserver(dayObserver) }
        if let timeZoneObserver { NotificationCenter.default.removeObserver(timeZoneObserver) }
        filterDateReadCancel?.cancel()
        filterDateReadTask?.cancel()
        movieDatesRead?.cancel.cancel()
        loading?.timer?.cancel()
        availableSpace.unwatch(self)
    }

    // MARK: View

    /// The rows of the content pane: the search header, the list and the path bar row.
    var contentShell: ContentPaneView { shell }

    override func loadView() {
        shell.list = container
        container.backgroundMenu = { [weak self] in self?.contextMenu(for: nil) }
        container.stateView.onOpenPrivacySettings = { [weak self] in self?.loaders.openPrivacySettings() }
        // The bar's controls leave the keyboard with the list.
        let bar = container.filterBar
        bar.onFocusList = { [weak self] in self?.focusList() }
        bar.onClear = { [weak self] in self?.clearFilters() }
        bar.onAddName = { [weak self] in self?.togglePin() }
        bar.onClearName = { [weak self] in self?.clearFilter() }
        // Of two ways of matching, choosing the other is switching.
        bar.onChooseMode = { [weak self] _ in self?.onToggleFilterMode?() }
        bar.onToggleValue = { [weak self] group, id in self?.toggleFilterValue(id, in: group) ?? false }
        bar.onClearGroup = { [weak self] group in self?.clearFilterGroup(group) }
        bar.onChooseDateField = { [weak self] field in self?.setFilterDateField(field) }
        bar.onHide = { [weak self] in self?.setFilterBarShown(false) }
        bar.onSetName = { [weak self] index, name in self?.setNameFilter(at: index, to: name) }
        bar.onRemoveAllNames = { [weak self] in self?.removeAllNameFilters() }
        bar.menuRows = { [weak self] group in self?.filterMenuRows(group) ?? [] }
        bar.isGroupLoading = { [weak self] group in
            guard let self else { return false }
            switch group {
            case .tags: return self.tagsUnread
            case .date: return self.datesUnread
            default: return false
            }
        }
        bar.onOpenGroup = { [weak self] group in
            switch group {
            case .tags: self?.tagsMenuOpening()
            case .date: self?.dateMenuOpening()
            default: break
            }
        }
        bar.onCloseGroup = { [weak self] group in
            switch group {
            case .tags: self?.tagsMenuClosed()
            case .date: self?.dateMenuClosed()
            default: break
            }
        }
        bar.tagKeyLabels = { [weak self] in self?.tagKeyLabels() ?? [:] }
        container.stateView.onSearchSubfolders = onSearchSubfolders
        shell.onMovedToWindow = { [weak self] window in self?.observeWindow(window) }
        shell.pathBarRow.onSizeSlide = { [weak self] value, done in self?.sizeSlid(to: value, save: done) }
        // In the Viewer view the options' look is its own captions and background.
        shell.pathBarRow.onPreviewLook = { [weak self] look in
            guard let self else { return }
            if mode == .viewer { viewerLookChanged(look) } else { previewLookChanged(look) }
        }
        shell.pathBarRow.onSidecarMode = { [weak self] mode in self?.sidecarModeChanged(mode) }
        shell.pathBarRow.onFilmstrip = { [weak self] look in self?.viewerFilmstripChanged(look) }
        shell.pathBarRow.onCalculateSize = { [weak self] in self?.askStatusSize(.calculate) }
        shell.pathBarRow.onRecalculateSize = { [weak self] in self?.askStatusSize(.recalculate) }
        shell.pathBarRow.onStopSize = { [weak self] in self?.askStatusSize(.stop) }
        // The date formatters take a few milliseconds to make: they are made off the main thread, before a row needs them.
        Task.detached(priority: .utility) {
            _ = DateText.shared
        }
        view = shell
        installPane()
        observation = AppearanceModel.shared.observe { [weak self] _ in self?.lookChanged() }
        NotificationCenter.default.addObserver(
            self, selector: #selector(accentDrawnIconsDropped(_:)), name: FileIconStore.accentDrawnIconsDropped,
            object: nil)
    }

    /// The folders' icons were dropped as System Settings' colors changed: the rows ask for them again.
    @objc private func accentDrawnIconsDropped(_ notification: Notification) {
        guard let store = iconStore, notification.object as AnyObject? === store else { return }
        reloadPane(scrollToTop: false)
    }

    private func observeWindow(_ window: NSWindow?) {
        for observer in windowObservers { NotificationCenter.default.removeObserver(observer) }
        windowObservers = []
        guard let window else { return }
        windowActive = window.isKeyWindow
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification] {
            windowObservers.append(
                // The window weakly: the center holds this block until the pane goes, and the pane may outlive it.
                NotificationCenter.default.addObserver(forName: name, object: window, queue: .main) {
                    [weak self, weak window] _ in
                    MainActor.assumeIsolated {
                        guard let self, let window else { return }
                        self.windowActive = window.isKeyWindow
                        self.pane?.refreshLook()
                        // Only coming back: the dates of a window just left are as current as they were.
                        if window.isKeyWindow { RelativeClock.shared.windowStateDidChange() }
                    }
                })
        }
    }

    private func lookChanged() {
        pane?.refreshLook()
        updateFilterBar()
        refreshState()
    }

    // MARK: Views by mode

    func setMode(_ newMode: ExplorerViewMode) {
        guard newMode != mode || pane == nil else { return }
        setActivelyScrolling(false)
        let foldedBefore = foldsSidecars
        let captionsBefore = viewerCaptions
        let filmstripBefore = viewerFilmstrip
        let backgroundBefore = pictureBackground
        // The other view may have another background (the Viewer its own): it is drawn again whichever way the pane
        // goes. The bar shows a name typed as the view
        // has it (read only in the Viewer view).
        defer {
            lookMayHaveChanged(viewerCaptions: captionsBefore, filmstrip: filmstripBefore, background: backgroundBefore)
            updateFilterBar()
        }
        // Preview Grid and Preview Rows are one pane laid out two ways: the other lays it out again with its own size
        // and captions, keeping its place and its selection, as a size changed does.
        let staysPreviews = mode.isPreviews && newMode.isPreviews && pane is PreviewsViewController
        // Into the Viewer: where the view left was scrolled, for it to come back there. Out of it: that place, taken.
        if newMode == .viewer, pane != nil, !(pane is ViewerFolderPane) {
            placeBeforeViewer = PlaceBeforeViewer(
                view: mode, folder: DiskPath(folderPath), search: searchDisplay?.viewKey,
                scroll: pane?.scrollPosition ?? (0, 0))
        }
        let placeLeft = mode == .viewer ? placeBeforeViewer : nil
        if mode == .viewer { placeBeforeViewer = nil }
        mode = newMode
        // Only the preview views and the Viewer view fold sidecars: the folder's items are taken again from the listing
        // as it was read, with or without them, before the new view draws them.
        let refolds = keepSidecarsShown(foldedBefore: foldedBefore, viewChanged: true)
        let previousPaths = entryPaths
        if refolds {
            invalidateListedIndex()
            listed = foldedListing
            // Other items now, the sidecars come or gone: the Date filter's dates are worked out for them anew.
            filterListingGeneration &+= 1
            cachedDateTree = nil
            filterDatesCompletedKey = nil
            reorder()
            reconcileFilterDateDemand()
        }
        // Into a preview view or the Viewer view: the shared sidecars not read yet are read now, which the stars, the
        // marks and the writes that carry them need.
        if newMode.isPreviews || newMode == .viewer, !staysPreviews { narrowSharedSidecars() }
        if staysPreviews {
            if refolds {
                // Other items now: as in a view of another kind, the view starts at the top and then brings the
                // selection's lead into view, rather than keeping an offset that no longer shows the same items.
                reloadPane(scrollToTop: true)
                resanitizeSelection(previousPaths: previousPaths)
                closeRenameIfItemLeft()
                refreshState()
                updateStatus()
            } else {
                pane?.columnsChanged()
            }
            syncSizeSlider()
            pane?.syncSelection()
            return
        }
        installPane()
        // The new view starts at the top and then brings the selection's lead into view. The view the Viewer was
        // opened from, coming back on the same items, starts where it was scrolled instead, and moves from there only
        // as far as the lead needs, where the Viewer went to a file out of that view.
        reloadPane(scrollToTop: true)
        if let placeLeft, placeLeft.view == newMode, placeLeft.folder == DiskPath(folderPath),
            placeLeft.search == searchDisplay?.viewKey
        {
            view.layoutSubtreeIfNeeded()
            pane?.scrollPosition = placeLeft.scroll
            revealCount += 1
        }
        if refolds {
            // A sidecar selected in another view with its picture leaves the selection as the view folds it away.
            resanitizeSelection(previousPaths: previousPaths)
            closeRenameIfItemLeft()
            refreshState()
            updateStatus()
        }
        // The Viewer view shows the selection as it reloads: told of it again, it would make its strip and the files
        // around the one shown ready a second time. Told again where the selection changed as sidecars folded.
        if !(pane is ViewerFolderPane) || refolds { pane?.syncSelection() }
        // Nothing had the keyboard, or the window itself, which takes it when the view holding it goes: the new view
        // takes it, so it isn't left with no view.
        if let focus = pane?.focusView,
            hadKeyboard || view.window?.firstResponder == nil || view.window?.firstResponder === view.window
        {
            view.window?.makeFirstResponder(focus)
        }
    }

    private var hadKeyboard = false

    /// Where the view the Viewer was opened from was scrolled, over which folder or results.
    private struct PlaceBeforeViewer {
        var view: ExplorerViewMode
        var folder: DiskPath
        var search: String?
        var scroll: (top: Double, left: Double)
    }

    private var placeBeforeViewer: PlaceBeforeViewer?

    /// Makes the Viewer view's pane, its viewer wired by the window; nil where no window shows the pane (a test's
    /// content alone), which shows the List in its place, as a view with none registered does. Given once the pane is
    /// in the Viewer view already (a pane brought back in it, its view made before the window wired it), the Viewer
    /// takes the List's place.
    var makeViewerPane: (() -> ViewerFolderPane?)? {
        didSet {
            guard makeViewerPane != nil, mode == .viewer, pane != nil, !(pane is ViewerFolderPane) else { return }
            installPane()
            reloadPane(scrollToTop: true)
            pane?.syncSelection()
        }
    }
    /// The Viewer view's pane went, with its viewer: another view took its place.
    var onViewerPaneGone: ((ViewerFolderPane) -> Void)?

    /// The Viewer view's pane while it shows.
    var viewerPane: ViewerFolderPane? { pane as? ViewerFolderPane }

    private func installPane() {
        hadKeyboard = pane?.hasKeyboard ?? false
        if let old = pane {
            old.host = nil
            old.removeFromParent()
            if let viewer = old as? ViewerFolderPane { onViewerPaneGone?(viewer) }
        }
        let next: any FolderPane = (mode == .viewer ? makeViewerPane?() ?? nil : nil) ?? ContentViewRegistry.make(mode)
        next.host = self
        addChild(next)
        pane = next
        container.paneView = next.view
        next.showNothingMatches(nothingMatches)
        next.showPaneState(stateShown)
        container.topInset = nothingMatches ? 0 : next.contentTopInset
        next.view.frame = container.bounds
        // The Viewer view has its size, under the filter bar, and is laid out before it shows the selection, so its
        // picture fits the room it has from the first frame rather than none.
        if next is ViewerFolderPane {
            container.layoutFilterBar()
            next.view.layoutSubtreeIfNeeded()
        }
        syncSizeSlider()
    }

    // MARK: A folder

    /// A folder is being read. Its predecessor stays on screen until it arrives; with nothing on screen the loading
    /// card shows after 400 ms.
    func beginLoading(quiet: Bool) {
        // The message goes as the read starts, not when it ends.
        let messageWent = !quiet && readError != nil
        defer { if messageWent { refreshState() } }
        if !quiet { readError = nil }
        guard !quiet, searchDisplay == nil else { return }
        loading?.timer?.cancel()
        loading = Loading()
        guard listed.isEmpty else { return }
        loading?.timer = timers.schedule(after: ContentStateText.loadingDelayMilliseconds / 1000) { [weak self] in
            guard let self, self.loading != nil else { return }
            self.loading?.cardShown = true
            self.refreshState()
        }
    }

    /// A navigation that opens nothing (the folder is gone): the listing in front stays as it was.
    func cancelLoading() {
        endLoading()
        refreshState()
    }

    private func endLoading() {
        loading?.timer?.cancel()
        loading = nil
    }

    /// The read ended with `state`.
    private func settle(_ state: ContentLoadState) {
        endLoading()
        settled = state
    }

    /// A Go To that couldn't be read: the folder on screen stays, with "Couldn’t open this folder" and the error's
    /// message over it, whether or not a read was begun for it.
    func showReadError(_ error: FolderReadError) {
        endLoading()
        readError = error
        refreshState()
    }

    /// Clears a recoverable read error left over the folder on screen (for example when a failed Go To is corrected to
    /// an item in the same folder).
    func clearReadError() {
        guard readError != nil else { return }
        readError = nil
        refreshState()
    }

    /// The folder on screen as it looks now: what is selected and where the list is scrolled, for Back and Forward to
    /// show it that way again (`captureFolderView`).
    func captureFolderView() -> FolderViewMemory? {
        guard !folderPath.isEmpty, loadState != .idle else { return nil }
        let position = pane?.scrollPosition ?? (top: 0.0, left: 0.0)
        return FolderViewMemory(selection: selection, scrollTop: position.top, scrollLeft: position.left)
    }

    /// Shows a folder that was read. `selecting` is what to select (those that exist); `keepingScroll` for the same
    /// folder read again; `reordered`: read again in another order (`newOrderShown`); `restoring` is how the folder
    /// looked when it was left (Back, Forward): its selection, trimmed to what is still there, and its scroll position.
    func show(
        folder path: String, entries whole: [DirectoryEntry], sidecars found: ListingSidecars = .none,
        selecting paths: [String]?, keepingScroll: Bool, reordered: Bool = false, changedPaths: [String]? = nil,
        restoring memory: FolderViewMemory? = nil, reads: ListingReads = ListingReads()
    ) {
        // A list left undrawn for a filter's keys is drawn whole, whatever changed.
        let redrawWaited = pendingFilterRedraw != nil
        readError = nil
        let sameFolder = DiskPath(path) == DiskPath(folderPath)
        // The listing has the items' tags as they are now.
        tagNamesChangedHere = [:]
        if !sameFolder {
            setActivelyScrolling(false)
            sidecarsKeptShown = []
            tagNamesAwaited = []
            cancelAllViewportTags()
            durableTagPaths.removeAll()
            tags.startOver()
        } else {
            tags.markChanged(changedPaths)
            // What the folder holds changed, and with it maybe the room on its disk.
            availableSpace.folderReadAgain(path)
        }
        // The folder read again under search results (hidden files, a change on disk) waits for them to close; the
        // results keep their own listing and sidecars meanwhile.
        if searchDisplay != nil, var kept = keptFolder, sameFolder {
            // What changed meanwhile is read again once the results close (nil: everything), with what this read found
            // changed though nothing named it, as for the folder on screen.
            let onDisk =
                changedPaths == nil
                ? []
                : Self.foundChanged(
                    DirectoryListingDiff.keepUnchanged(
                        shown: kept.listedWhole, next: whole, path: \.path,
                        sameItem: { [sameGroups = Self.groupedAlike(kept.reads, reads)] in
                            Self.sameItem($0, $1, sameGroups: sameGroups)
                        }),
                    known: kept.details)
            kept.listedWhole = whole
            kept.sidecars = found
            kept.reads = reads
            kept.loadState = .loaded
            kept.details.markChanged(changedPaths.map { $0 + onDisk })
            keptFolder = kept
            if !onDisk.isEmpty {
                tags.markChanged(onDisk)
                loaders.forgetCachedDetails(onDisk)
            }
            readAgainIfReadInAnotherZone(path, reads)
            // The folder's movies' dates are kept by path: those that changed go, as for the folder on screen.
            if let changedPaths {
                doubtMovieDates(Set((changedPaths + onDisk).lazy.map(DiskPath.init)), andUnstamped: true)
            } else {
                forgetMovieDates()
            }
            return
        }
        let sidecarsBefore = sidecars
        let wholeBefore = listedWhole
        listedWhole = whole
        sidecars = found
        // A listing is read again as it is now: what was read of a sidecar with no time and size (a link) holds no
        // longer.
        forgetUnstampedNames()
        narrowSharedSidecars()
        // The pictures whose sidecars changed on disk, came or went: their stars, turn and mark are of their sidecars,
        // so they are drawn again too, though the pictures themselves didn't change. Of pictures listed before and now
        // only: one moved to the Trash with its sidecars, or brought back with them by Undo, keeps what was made of it.
        let picturesTouched: Set<DiskPath>
        if sameFolder, !sidecarsBefore.byName.isEmpty || !sidecars.byName.isEmpty {
            let listedNow = Set(whole.lazy.map { DiskPath($0.path) })
            let stayed = Set(wholeBefore.lazy.map { DiskPath($0.path) }.filter { listedNow.contains($0) })
            picturesTouched = Self.picturesTouched(
                by: changedPaths, before: sidecarsBefore, now: sidecars, stayed: stayed)
        } else {
            picturesTouched = []
        }
        // The items shown: without the sidecars while the pane folds them into their pictures.
        let newEntries = foldedListing
        endLoading()
        // The same listing read again as it was keeps what is on screen as it is. Adding or dropping `tagNames` alone
        // (when the Tags menu opens or closes) leaves every row visually identical, so `changedPaths` excludes those.
        let kept =
            sameFolder
            ? DirectoryListingDiff.keepUnchanged(
                shown: listed, next: newEntries, path: \.path, visuallyEqual: Self.visuallyEqual,
                sameItem: { [sameGroups = Self.groupedAlike(listingReads, reads)] in
                    Self.sameItem($0, $1, sameGroups: sameGroups)
                }) : nil
        let unchanged = kept?.isUnchanged == true
        let touchedListed: Bool
        if let changedPaths {
            if changedPaths.isEmpty {
                touchedListed = false
            } else {
                let listedPaths = Set(newEntries.lazy.map { DiskPath($0.path) })
                touchedListed = changedPaths.contains { listedPaths.contains(DiskPath($0)) }
            }
        } else {
            touchedListed = true
        }
        let preserveFilterDates =
            sameFolder && unchanged && !touchedListed && listingReads == reads
        // What the read found changed though no change named it (a tab or window coming back, which no watch kept
        // current: `foundChanged`), counted as named from here on.
        let found = sameFolder && changedPaths != nil ? kept.map { Self.foundChanged($0, known: details) } ?? [] : []
        let changedOrFound = changedPaths.map { $0 + found }
        if !sameFolder {
            listFilter.clear()
            typedNameEnded()
            tagsMenuOpenedFolder = nil
            dateMenuOpenedFolder = nil
            container.filterBar.closePopover()
            forgetFilterDates()
            startDetailsOver()
            forgetDatesTakenWanted()
            if !ratingsWaiting.isEmpty || !ratingsKept.isEmpty { forgetRatingsWaiting() }
            hiddenItemCount = 0
        } else {
            // The items that changed have their details read again, and those being read are read once more after; so
            // are those the read found changed.
            details.markChanged(changedOrFound)
            if changedPaths != nil, !found.isEmpty {
                tags.markChanged(found)
                loaders.forgetCachedDetails(found)
            }
            // A picture or a sidecar in iCloud only may have come down since: its date taken and its rating are asked
            // for again, once.
            datesTakenAskedThisListing.removeAll()
            // A movie's date kept stays while its time and size do and nothing says it changed; one without, maybe in
            // iCloud then, is asked again, and so is a link's, which has no time or size of its own.
            if let changedPaths {
                doubtMovieDates(Set((changedPaths + found).lazy.map(DiskPath.init)), andUnstamped: true)
            } else {
                forgetMovieDates()
            }
            ratingsAskedThisListing.removeAll()
            if !preserveFilterDates {
                invalidateFilterDatesOnRefresh(changedPaths: changedPaths, nextEntries: newEntries)
            }
        }
        if !preserveFilterDates {
            filterListingGeneration &+= 1
            listingReads = reads
            cachedDateTree = nil
            filterDatesCompletedKey = nil
        }
        readAgainIfReadInAnotherZone(path, reads)
        folderPath = path
        settle(.loaded)
        let touched =
            viewerPane != nil
            ? kept.map { Self.filesTouched($0.changedPaths, before: listed, now: newEntries) } ?? []
            : []
        // A folder's own icon can change with nothing else about it: it is drawn again, as the others' can't. So can a
        // symbolic link's, drawn from its original, whose tag or contents may have changed elsewhere: a Refresh draws
        // it again too.
        let changedSet = changedPaths.map { Set($0.lazy.map(DiskPath.init)) }
        let customIconsChanged =
            sameFolder
            ? newEntries.filter {
                ($0.hasCustomIcon == true || $0.isSymlink) && changedSet?.contains(DiskPath($0.path)) != false
            } : []
        for entry in customIconsChanged { iconStore?.forget(IconRequest(entry: entry.iconEntry)) }
        // The folder tree keeps icons of its own: those of the links go as well.
        SidebarFolderIcons.shared.forgetLinks(customIconsChanged.lazy.filter(\.isSymlink).map(\.path))
        let customIconPaths = Set(customIconsChanged.lazy.map { DiskPath($0.path) })
        let previousPaths = entryPaths
        let previousKeys = entryKeys
        let groupsBefore = groups
        let versionBefore = keysVersion
        let entriesMatchListedBefore = entriesMatchListed
        let orderBefore = takeOrderBeforeRemoval()
        let canReuseUnchangedOrder =
            sameFolder && unchanged && !redrawWaited && keepingScroll && memory == nil && paths == nil
            && entriesMatchListedBefore && groupsBefore.isEmpty
            && filter.isEmpty && !paneFilters.isFiltering && sortBy != .size && activeGroupBy == .none
        if canReuseUnchangedOrder {
            // Adopt the fresh buffer across the unchanged identity projection so the old snapshot is not pinned while
            // preserving keys, indices, tag summaries and filter-bar state.
            skipNextListedObserver = true
            listed = newEntries
            skipNextListedObserver = false
            entries = newEntries
            beforeBarFilters = newEntries
            entriesMatchListed = true
            pane?.adoptEntries()
            tagNamesAsked = false
            queuedAdded = [:]
            askForTagNames()
            reconcileFilterDateDemand()
            if dateMenuOpenedFolder != nil { updateFilterBar() }
        } else {
            let previousListedIndex = sameFolder ? listedIndexCache : nil
            let previousLinearCount = sameFolder ? linearListedLookupCount : 0
            invalidateListedIndex()
            listed = newEntries
            tagNamesAsked = false
            queuedAdded = [:]
            reorder(
                keepingKeysIfSameAs: sameFolder ? previousKeys : nil,
                groupsBefore: sameFolder ? groupsBefore : nil)
            if sameFolder, keysVersion == versionBefore, entriesMatchListedBefore, entriesMatchListed {
                listedIndexCache = previousListedIndex
                linearListedLookupCount = previousLinearCount
            }
            askForTagNames()
        }
        // Nil keeps the selection that still exists (a quiet read); a list of paths is the new selection.
        if let memory {
            // Back and Forward restore the exact selection, checked against the listing read now: what is gone drops,
            // and no gap is kept.
            var restored = memory.selection.sanitized(
                entryCount: entryKeys.count, contains: { position(of: $0) != nil })
            restored.gapIndex = nil
            setSelection(restored, notify: true)
        } else if let paths {
            let existing: [String]
            if paths.count <= 2 {
                existing = paths.filter { listedIndex(of: DiskPath($0)) != nil }
            } else {
                let lookup = listedIndexByPath
                existing = paths.filter { lookup[DiskPath($0)] != nil }
            }
            setSelection(ContentSelection.of(existing), notify: true)
        } else {
            // A selected item the bar's filters now hide leaves the selection, per path, when it changed on disk
            // (another app's tags), or when the bar showed it before this read: what the read brought hid it (a date
            // or a tag no watch told of), whatever the read named. One selected outside the filter on purpose
            // (renamed, pasted) and unchanged stays.
            if sameFolder, paneFilters.isFiltering, !selection.isEmpty {
                // Made only when a selected item isn't shown now, as most reads leave every one shown.
                var previouslyShown: Set<DiskPath>?
                let changedSetForSelection = changedOrFound.map { Set($0.lazy.map(DiskPath.init)) }
                let next = selection.sanitized(
                    entryCount: entryKeys.count,
                    contains: { key in
                        if position(of: key) != nil { return true }
                        guard listedIndex(of: key) != nil else { return false }
                        let shown = previouslyShown ?? Set(previousKeys)
                        previouslyShown = shown
                        if shown.contains(key) { return false }
                        if let changedSetForSelection { return !changedSetForSelection.contains(key) }
                        return false
                    },
                    previousPaths: orderBefore ?? previousPaths)
                setSelection(next, notify: true)
            } else {
                resanitizeSelection(previousPaths: sameFolder ? orderBefore ?? previousPaths : previousPaths)
            }
        }
        let reordered = reordered && sameFolder && memory == nil
        let atTopForNewOrder = newOrderShown(reordered)
        let startsAtTop = !keepingScroll || atTopForNewOrder
        closeRenameIfItemLeft()
        // Other groups are another order, whose rows are all drawn again.
        let sameOrderAndGroups = sameFolder && keysVersion == versionBefore
        let regrouped = groups != groupsBefore
        if let kept, !unchanged, !startsAtTop, inlineRename == nil, sameOrderAndGroups, !redrawWaited {
            // The same rows in the same order: only the rows of the items that changed visually are drawn again.
            // Adding or dropping `tagNames` alone leaves every row visually unchanged, so adopting the fresh buffer
            // avoids a full-folder reload and thumbnail invalidation when opening or closing the Tags menu.
            let reloaded = Set(kept.changedPaths.lazy.map(DiskPath.init)).union(customIconPaths)
            if reloaded.isEmpty {
                pane?.adoptEntries()
                if changedSet == nil || changedSet?.isEmpty == false {
                    pane?.refresh(paths: changedSet)
                }
            } else {
                pane?.reloadRows(paths: reloaded)
            }
            filesChanged(changedPaths, besides: reloaded)
        } else if let kept, !unchanged, !startsAtTop, !reordered, inlineRename == nil, !regrouped, groups.isEmpty,
            !redrawWaited,
            let change = ListChange.between(previousKeys, entryKeys), pane?.apply(change) == true
        {
            // Items came or went, the others in the order they were: only they are put in and taken out, and the rows
            // of the items that changed besides are drawn again.
            let inserted = Set(change.inserted.map { entryKeys[$0] })
            let reloaded = Set(kept.changedPaths.lazy.map(DiskPath.init)).union(customIconPaths).subtracting(inserted)
            if !reloaded.isEmpty { pane?.reloadRows(paths: reloaded) }
            filesChanged(changedPaths, besides: reloaded.union(inserted))
        } else if !unchanged || startsAtTop || regrouped || !sameOrderAndGroups || redrawWaited {
            // Every row drawn again, as a new listing: each preview is checked against its file again.
            // The same folder starting at its top (another order with nothing selected) stays where it was scrolled
            // sideways in the List: the column whose header was clicked stays in view.
            let keptLeft = sameFolder && startsAtTop && pane is ListViewController ? pane?.scrollPosition.left : nil
            // The files that changed, as the read was told or found them: what was kept of them is let go of before they
            // are drawn again (an edit that moved a file in the order comes this way, on Refresh or a tab come back too).
            if sameFolder {
                let found = Set((kept?.changedPaths ?? []).lazy.map(DiskPath.init))
                let drawnChanged = changedSet.map { found.union($0) } ?? found
                if !drawnChanged.isEmpty { pane?.filesWillBeDrawnChanged(paths: drawnChanged) }
            }
            reloadPane(scrollToTop: startsAtTop)
            // The Viewer's strip keeps the previews of the same folder's items as it is drawn again (a list drawn whole
            // asks for each anew): with nothing said of what changed, they are checked against their files.
            if sameFolder, changedPaths == nil { viewerPane?.filesChanged(paths: nil) }
            if let keptLeft, let top = pane?.scrollPosition.top { pane?.scrollPosition = (top, keptLeft) }
        } else {
            pane?.adoptEntries()
            pane?.refresh(paths: changedSet)
            if !customIconPaths.isEmpty { pane?.reloadRows(paths: customIconPaths) }
            filesChanged(changedPaths, besides: customIconPaths)
        }
        if !picturesTouched.isEmpty {
            pane?.reloadRows(paths: picturesTouched)
            onSidecarsChanged?(picturesTouched.map(\.string))
        }
        // The Viewer view draws again the pictures whose files another app changed (saved, turned), not those whose
        // tags or details alone did, nor those a change on disk merely named (`filesChanged` above), which a re-read of
        // a picture would cost for nothing.
        if let viewerPane, !touched.subtracting(picturesTouched).isEmpty {
            viewerPane.picturesChanged(paths: touched.subtracting(picturesTouched))
        }
        pane?.syncSelection()
        if let memory { pane?.scrollPosition = (memory.scrollTop, memory.scrollLeft) }
        refreshState()
        updateStatus()
        if listed.isEmpty, !includeHidden, !folderPath.isEmpty { loadHiddenCount() }
    }

    /// Whether two entries for the same path draw identically in list, icon and preview rows, ignoring availability
    /// transitions of `tagNames` (`nil <-> non-nil`, used only by the filter bar) when every other field matches.
    private static func visuallyEqual(_ left: DirectoryEntry, _ right: DirectoryEntry) -> Bool {
        if left == right { return true }
        if (left.tagNames == nil) != (right.tagNames == nil) {
            var normalized = left
            normalized.tagNames = right.tagNames
            return normalized == right
        }
        return false
    }

    /// The items a change on disk named (nil: any) may have new content though their entries are as they were: their
    /// previews are checked again, but for the rows of `reloaded`, drawn again already.
    /// Of `changed`, the items whose files changed, by their date or size: not those whose tags alone did.
    static func filesTouched(
        _ changed: [String], before: [DirectoryEntry], now: [DirectoryEntry]
    ) -> Set<DiskPath> {
        guard !changed.isEmpty else { return [] }
        let asked = Set(changed.lazy.map(DiskPath.init))
        var stamps: [DiskPath: (Int64?, Int64?)] = [:]
        for entry in before where asked.contains(DiskPath(entry.path)) {
            stamps[DiskPath(entry.path)] = (entry.modifiedMs, entry.sizeBytes)
        }
        var touched = Set<DiskPath>()
        for entry in now {
            let key = DiskPath(entry.path)
            guard let stamp = stamps[key], stamp.0 != entry.modifiedMs || stamp.1 != entry.sizeBytes else { continue }
            touched.insert(key)
        }
        return touched
    }

    private func filesChanged(_ changedPaths: [String]?, besides reloaded: Set<DiskPath>) {
        guard let changedPaths else {
            pane?.filesChanged(paths: nil)
            return
        }
        let files = Set(changedPaths.lazy.map(DiskPath.init)).subtracting(reloaded)
        if !files.isEmpty { pane?.filesChanged(paths: files) }
    }

    /// A folder that could not be read: its error shows, and nothing is selected.
    func showError(folder path: String, error: FolderReadError) {
        let sameFolder = DiskPath(path) == DiskPath(folderPath)
        if !ratingsWaiting.isEmpty || !ratingsKept.isEmpty { forgetRatingsWaiting() }
        dateMenuOpenedFolder = nil
        forgetFilterDates()
        if searchDisplay != nil, var kept = keptFolder, sameFolder {
            kept.listedWhole = []
            kept.sidecars = .none
            kept.reads = ListingReads()
            kept.loadState = .failed(error)
            keptFolder = kept
            return
        }
        container.filterBar.closePopover()
        // Nothing is listed: the dates taken asked for of what was are no longer wanted.
        forgetDatesTakenWanted()
        filterListingGeneration &+= 1
        listingReads = ListingReads()
        endLoading()
        readError = nil
        if !sameFolder {
            listFilter.clear()
            typedNameEnded()
        }
        folderPath = path
        listNothing()
        startDetailsOver()
        settle(.failed(error))
        setSelection(.empty, notify: true)
        closeRenameIfItemLeft()
        reloadPane(scrollToTop: true)
        refreshState()
        updateStatus()
    }

    /// Nothing listed, and nothing made of what was: the rows, their order and keys, and the groups, which are made
    /// only as the items are ordered and so would otherwise stay over an empty list (the last folder's Today and
    /// September over a Trash that couldn't be read).
    private func listNothing() {
        invalidateListedIndex()
        listed = []
        listedWhole = []
        beforeBarFilters = []
        lastFiltered = nil
        sidecars = .none
        sidecarsKeptShown = []
        entries = []
        entryPaths = []
        entryKeys = []
        positionsCache = nil
        groups = []
        bumpKeysVersion()
    }

    /// With no folder at all.
    func showNoFolder() {
        setActivelyScrolling(false)
        folderPath = ""
        readError = nil
        // Nothing of the folder stays, as for another folder: its tags, filter and hidden count, and its rows.
        cancelAllViewportTags()
        durableTagPaths.removeAll()
        tags.startOver()
        tagsMenuOpenedFolder = nil
        dateMenuOpenedFolder = nil
        container.filterBar.closePopover()
        forgetFilterDates()
        forgetDatesTakenWanted()
        filterListingGeneration &+= 1
        listingReads = ListingReads()
        listFilter.clear()
        typedNameEnded()
        hiddenItemCount = 0
        startDetailsOver()
        listNothing()
        settle(.idle)
        setSelection(.empty, notify: true)
        closeRenameIfItemLeft()
        reloadPane(scrollToTop: true)
        refreshState()
        updateStatus()
    }

    private func loadHiddenCount() {
        let path = folderPath
        Task { @MainActor [weak self] in
            guard let self, let count = Optional(await self.loaders.hiddenCount(path)),
                DiskPath(path) == DiskPath(self.folderPath), self.listed.isEmpty
            else { return }
            self.hiddenItemCount = count
            self.refreshState()
        }
    }

    // MARK: Order, filter and the states

    /// How the folder is ordered and shown. The window re-reads the folder for a new order; a size order is finished
    /// here, as folder sizes arrive.
    func setView(
        sortBy: SortByPreference, direction: SortDirectionPreference, foldersFirst: Bool, includeHidden: Bool,
        groupBy: GroupByPreference = .none, groupReversed: Bool = false
    ) {
        self.sortBy = sortBy
        sortDirection = direction
        self.foldersFirst = foldersFirst
        self.includeHidden = includeHidden
        // The folder is read again for other groups, with the values they need.
        if groupBy != self.groupBy { filterDatesCompletedKey = nil }
        self.groupBy = groupBy
        // The same groups the other way round need no read: they are put in order again at once.
        if groupReversed != self.groupReversed {
            self.groupReversed = groupReversed
            if searchDisplay == nil, !listed.isEmpty { regroup(reordered: groupBy != .none) }
        }
        barScaleCache = nil
        pane?.refreshLook()
    }

    /// Sets the whole filter text at once, with its mode (a tab started from this one); the selection stays unless
    /// `reopenBarByTyping` restores a temporarily opened filter bar over hidden choices, in which case items hidden
    /// by the reopened filters leave the selection just as showing the bar does elsewhere.
    func setFilter(_ text: String, mode: NameMatchMode? = nil, reopenBarByTyping: Bool = false) {
        let shouldReopenBar = reopenBarByTyping && !text.isEmpty && !paneFilters.isShown && searchDisplay == nil
        guard text != filter || (mode != nil && mode != filterMode) || shouldReopenBar else { return }
        startFilter(mode, ifEmpty: false)
        if shouldReopenBar {
            updatePaneFilters {
                paneFilters.isShown = true
                barOpenedByTyping = true
            }
        }
        listFilter.set(text)
        if text.isEmpty { typedNameEnded() }
        filterChanged(shouldReopenBar ? .keptWhereShown(previousPaths: entryPaths) : .kept(previousPaths: entryPaths))
    }

    /// A filter starting from nothing takes the default mode, or the one it is given.
    private func startFilter(_ mode: NameMatchMode? = nil, ifEmpty: Bool = true) {
        if !ifEmpty || filter.isEmpty { typedFilterMode = mode ?? viewFilterMode }
    }

    /// Esc, the ✕, or leaving the folder: the whole list returns and the selection is kept, so something found by
    /// filtering can then be seen among its neighbours.
    func clearFilter() {
        guard !filter.isEmpty else { return }
        let previous = entryPaths
        listFilter.clear()
        typedNameEnded()
        filterChanged(.kept(previousPaths: previous))
    }

    /// The typed name ended (Esc, Backspace to nothing, another folder): a bar that typing alone opened goes with it,
    /// unless something is chosen in it.
    private func typedNameEnded() {
        guard barOpenedByTyping else { return }
        updatePaneFilters {
            barOpenedByTyping = false
            guard !paneFilters.hasChoices else { return }
            paneFilters.isShown = false
        }
    }

    // MARK: The filter bar's filters

    /// Suppresses intermediate `onFiltersChanged` notifications while `paneFilters` and `barOpenedByTyping` are updated
    /// together, notifying once only when the persisted `keptFilters` actually changed.
    private var suppressingFilterNotification = false

    private func updatePaneFilters(_ change: () -> Void) {
        let before = keptFilters
        let wasSuppressing = suppressingFilterNotification
        suppressingFilterNotification = true
        change()
        suppressingFilterNotification = wasSuppressing
        if !wasSuppressing, keptFilters != before { onFiltersChanged?() }
    }

    /// The pane's filter bar: whether it shows, the names added to it and the values chosen in its menus. Shown, they
    /// narrow every folder the pane goes to; hidden, they are kept and nothing filters.
    private(set) var paneFilters = PaneFilters() {
        didSet { if !suppressingFilterNotification, paneFilters != oldValue { onFiltersChanged?() } }
    }
    /// The bar shows only because a name was typed while it was hidden: it goes again when the name ends, unless
    /// something was chosen in it meanwhile.
    private var barOpenedByTyping = false {
        didSet { if !suppressingFilterNotification, barOpenedByTyping != oldValue { onFiltersChanged?() } }
    }
    /// The bar was shown or hidden, or a filter in it changed: the tab keeps it (`keptFilters`), at once, as quit
    /// writes only what the tab last kept.
    var onFiltersChanged: (() -> Void)?

    /// Whether the filter bar is currently open only because a name was typed while filters were hidden.
    var isFilterBarOpenedByTyping: Bool { barOpenedByTyping }

    /// The bar as the pane keeps it, at quit, in a tab view and in a copy of the tab: as it shows, but for a bar that
    /// only a typed name opened, which goes with the name.
    var keptFilters: PaneFilters {
        var kept = paneFilters
        if barOpenedByTyping { kept.isShown = false }
        return kept
    }
    /// The bar is on screen and the folder was read without its items' tags, which only the bar needs: it is to be
    /// read again with them.
    var onNeedsTagNames: (() -> Void)?
    /// The folder is to be read again as it is: its listing's Date Taken was read in another time zone.
    var onNeedsReadingAgain: (() -> Void)?
    /// The listing of the folder given was read for Date Taken in another time zone than this Mac's: it is to be read
    /// again, once the pane has opened what it was sent to, if it still shows that listing (`listingReadInAnotherZone`).
    var onListingReadInAnotherZone: ((String) -> Void)?
    /// Whether the folder's listing on screen, or the one kept under search results, read Date Taken in another time
    /// zone than this Mac's.
    var listingReadInAnotherZone: Bool {
        let reads = searchDisplay == nil ? listingReads : keptFolder?.reads
        return reads?.dateTakenTimeZoneID.map { $0 != currentTimeZone().identifier } ?? false
    }
    /// A read for the tags was asked for this listing: asked once, until the next listing comes.
    private var tagNamesAsked = false
    /// The folder whose Tags menu popover is open now; nil when closed, so navigating or refreshing another folder
    /// without an active tag filter does not read xattrs for every item.
    private var tagsMenuOpenedFolder: DiskPath?

    /// Whether the folder at `path` needs its items' tag names read: whenever the bar is visible on screen with its
    /// Tags menu open for that folder, or while a tag filter is active and shown.
    func wantsTagNames(forFolder path: String) -> Bool {
        guard searchDisplay == nil else { return false }
        if tagsMenuOpenedFolder == DiskPath(path) && filterBarShows { return true }
        return paneFilters.isShown && !paneFilters.chosenIDs(.tags).isEmpty
    }

    /// Whether the current folder's items' tags are needed.
    var wantsTagNames: Bool { wantsTagNames(forFolder: folderPath) }

    /// Whether the current folder has items whose tag names have not yet been read.
    var tagsUnread: Bool {
        searchDisplay == nil && listed.contains(where: { $0.tagNames == nil })
    }

    /// The bar's Tags menu opens: the folder is read with its items' tags if it wasn't.
    func tagsMenuOpening() {
        tagsMenuOpenedFolder = folderPath.isEmpty ? nil : DiskPath(folderPath)
        askForTagNames()
    }

    /// The bar's Tags menu closed: transient demand ends (already-loaded tag names stay on `listed` until the folder
    /// changes, while active tag filters keep `wantsTagNames` true on their own).
    func tagsMenuClosed() {
        tagsMenuOpenedFolder = nil
        tagNamesAsked = false
    }

    // MARK: Slow and symlink Date filter fields

    private struct FilterDateResolutionKey: Equatable {
        var listingGeneration: Int
        var field: DateFilterField
        var folder: DiskPath
        /// Only `.dateTaken` depends on the local timezone; other fields leave this `nil`.
        var timeZoneID: String?
    }

    /// Monotonic counter bumped on every listing/search/refold transition so stale slow-date completions are dropped.
    private var filterListingGeneration = 0
    /// What the current listing read for its entries beyond the folder read: Date Taken and its time zone, and the
    /// date its groups are of, so a date is taken from an entry only when the listing was read for it.
    private(set) var listingReads = ListingReads()
    /// Folder whose Date popover is open now; nil when closed, so merely having Date Taken selected costs zero I/O.
    private var dateMenuOpenedFolder: DiskPath?
    /// Whether an active Date filter is waiting for unread slow or symlink dates.
    private(set) var readingDates = false
    private var filterDateReadCancel: ReadCancel?
    private var filterDateReadTask: Task<Void, Never>?
    private var filterDateReadGeneration = 0
    private var filterDateReadInFlight: FilterDateResolutionKey?
    /// Set once every item in `listed` has a known timestamp for this key, avoiding full-folder scans on keystrokes.
    private var filterDatesCompletedKey: FilterDateResolutionKey?

    private struct KeptFilterDate {
        var modifiedMs: Int64?
        var sizeBytes: Int64?
        var ms: Int64?
    }

    private var filterDatesKeptField: DateFilterField?
    private var filterDatesKeptFolder: DiskPath?
    private var filterDatesKeptTimeZone: TimeZone?
    private var filterDatesKept: [DiskPath: KeptFilterDate] = [:]

    /// The Date menu's tree for the folder's items, worked out once for a listing, a field, a day and a zone, so
    /// typing and counting never work out the items' days again.
    private struct CachedDateTree {
        var listingGeneration: Int
        var field: DateFilterField
        var today: CivilDay
        var timeZoneID: String
        var localeID: String
        var tree: DateFilterTree
    }

    private var cachedDateTree: CachedDateTree?

    private func filterDateResolutionKey(
        field: DateFilterField, timeZone: TimeZone
    ) -> FilterDateResolutionKey {
        FilterDateResolutionKey(
            listingGeneration: filterListingGeneration, field: field, folder: DiskPath(folderPath),
            timeZoneID: field == .dateTaken ? timeZone.identifier : nil)
    }

    /// Explicit manual Refresh drops cached slow-date and symlink-date reads so fresh disk/xattr values are read again.
    func invalidateSlowFilterDatesForRefresh() {
        forgetFilterDates()
        filterListingGeneration &+= 1
    }

    /// Whether the current folder has active demand for resolving slow or symlink date timestamps off the main thread.
    var wantsFilterDateDemand: Bool {
        guard searchDisplay == nil, paneFilters.unknownDateField == nil, paneFilters.dateField != .added else {
            return false
        }
        let openHere = !folderPath.isEmpty && dateMenuOpenedFolder == DiskPath(folderPath)
        let activeFilter = paneFilters.isFiltering && paneFilters.choosesDates
        return openHere || activeFilter
    }

    /// Whether the current folder still has items whose effective date for `paneFilters.dateField` is unread.
    var datesUnread: Bool {
        guard searchDisplay == nil, paneFilters.unknownDateField == nil, paneFilters.dateField != .added else {
            return false
        }
        let field = paneFilters.dateField
        let tz = currentTimeZone()
        let key = filterDateResolutionKey(field: field, timeZone: tz)
        if filterDatesCompletedKey == key { return false }
        if filterDateReadInFlight == key { return true }
        return listed.contains { !resolvedDateMs(of: $0, field: field, timeZone: tz).known }
    }

    /// The bar's Date menu opened: start slow-field or symlink-date demand if needed.
    func dateMenuOpening() {
        dateMenuOpenedFolder = folderPath.isEmpty ? nil : DiskPath(folderPath)
        reconcileFilterDateDemand()
    }

    /// The bar's Date menu closed: end transient demand immediately (cancelling in-flight reads if no date is chosen).
    func dateMenuClosed() {
        dateMenuOpenedFolder = nil
        reconcileFilterDateDemand()
    }

    /// Switches which date field the Date menu reads, keeping checked date periods and re-evaluating against the new
    /// field in one update.
    func setFilterDateField(_ field: DateFilterField) {
        guard paneFilters.dateField != field || paneFilters.unknownDateField != nil else { return }
        let previous = entryPaths
        updatePaneFilters {
            paneFilters.setDateField(field)
        }
        cachedDateTree = nil
        filterDatesCompletedKey = nil
        reconcileFilterDateDemand()
        filterChanged(.keptWhereShown(previousPaths: previous))
    }

    /// Resolves the effective timestamp of `entry` for `field` without starting synchronous disk I/O.
    private func resolvedDateMs(
        of entry: DirectoryEntry, field: DateFilterField, timeZone: TimeZone
    ) -> (known: Bool, ms: Int64?) {
        switch field {
        case .modified:
            if let modifiedMs = entry.modifiedMs { return (true, modifiedMs) }
            if !entry.isSymlink { return (true, nil) }
            let key = DiskPath(entry.path)
            if filterDatesKeptField == .modified, filterDatesKeptFolder == DiskPath(folderPath),
                let kept = filterDatesKept[key]
            {
                return (true, kept.ms)
            }
            return (false, nil)
        case .created:
            if let createdMs = entry.createdMs { return (true, createdMs) }
            if !entry.isSymlink { return (true, nil) }
            let key = DiskPath(entry.path)
            if filterDatesKeptField == .created, filterDatesKeptFolder == DiskPath(folderPath),
                let kept = filterDatesKept[key]
            {
                return (true, kept.ms)
            }
            return (false, nil)
        case .added:
            return (true, entry.addedMs)
        case .dateTaken:
            // The listing's, when it was read for Date Taken in this time zone: a picture's or a movie's, and none for
            // anything else or a file without the date.
            if listingReads.dateTakenTimeZoneID == timeZone.identifier {
                return (true, entry.dateTakenMs)
            }
            let key = DiskPath(entry.path)
            if filterDatesKeptField == .dateTaken, filterDatesKeptFolder == DiskPath(folderPath),
                filterDatesKeptTimeZone == timeZone, let kept = filterDatesKept[key],
                kept.modifiedMs == entry.modifiedMs, kept.sizeBytes == entry.sizeBytes
            {
                return (true, kept.ms)
            }
            // Only a picture or a movie has a date taken, told by its name as the listing tells it, a link's too (whose
            // date is what it leads to's): anything else has none, with nothing to read.
            if entry.isDirectoryLike || !DatesTaken.hasDateTaken(fileExtension: entry.fileExtension) {
                return (true, nil)
            }
            return (false, nil)
        case .lastOpened:
            // The listing's, when it was read grouped by Date Last Opened.
            if listingReads.groupRead == .lastOpened {
                return (true, entry.groupTimeMs)
            }
            let key = DiskPath(entry.path)
            if filterDatesKeptField == .lastOpened, filterDatesKeptFolder == DiskPath(folderPath),
                let kept = filterDatesKept[key]
            {
                return (true, kept.ms)
            }
            return (false, nil)
        }
    }

    /// Cancels any in-flight filter-date read and clears per-folder cached dates.
    private func forgetFilterDates() {
        cancelFilterDateRead()
        filterDatesKeptField = nil
        filterDatesKeptFolder = nil
        filterDatesKeptTimeZone = nil
        filterDatesKept.removeAll()
        filterDatesCompletedKey = nil
        cachedDateTree = nil
        readingDates = false
    }

    private func cancelFilterDateRead() {
        filterDateReadGeneration &+= 1
        filterDateReadCancel?.cancel()
        filterDateReadCancel = nil
        filterDateReadTask?.cancel()
        filterDateReadTask = nil
        filterDateReadInFlight = nil
    }

    /// Prunes or invalidates cached filter dates on a same-folder refresh.
    private func invalidateFilterDatesOnRefresh(changedPaths: [String]?, nextEntries: [DirectoryEntry]) {
        cancelFilterDateRead()
        guard let keptField = filterDatesKeptField else { return }
        // Anything may have changed: nothing kept holds. A Date Taken is read again cheaply, the picture's own
        // version deciding whether its header is read again (`DatesTaken`); a link's stamps are its own, and can't.
        guard let changedPaths else {
            filterDatesKept.removeAll()
            return
        }
        // The items named changed: Last Opened and a link's target change no field of the listing, so theirs go.
        let touched = Set(changedPaths.map(DiskPath.init))
        let nextByPath = Dictionary(
            nextEntries.map { (DiskPath($0.path), $0) }, uniquingKeysWith: { first, _ in first })
        filterDatesKept = filterDatesKept.filter { key, kept in
            guard let entry = nextByPath[key], !touched.contains(key) else { return false }
            if keptField == .dateTaken {
                return kept.modifiedMs == entry.modifiedMs && kept.sizeBytes == entry.sizeBytes
            }
            return true
        }
    }

    /// The folder went unwatched (its tab in the background) and is shown again: what only a watch keeps current is
    /// read again when wanted. Date Last Opened and a link's dates change no field of the listing, so a read of it
    /// can't tell; a Date Taken stays where the picture's own time and size still say it is the one read.
    func folderWasUnwatched() {
        // The files may have changed with nothing their listing shows (one come down from iCloud, a link's original):
        // the previews kept are checked against them again as they are next drawn, as for a folder read anew.
        readingCount &+= 1
        // A read under way began before the folder went unwatched: its answers may be from before.
        cancelFilterDateRead()
        // The listing may not have the sidecars written meanwhile: a picture's are looked for beside it until the
        // folder is read again (`listedSidecars`).
        sidecars.answersLookups = false
        filterDatesCompletedKey = nil
        cachedDateTree = nil
        // Tags read of the rows may have changed with nothing the listing can tell (a tag renamed in another app keeps
        // its color): they are read again as the rows on screen ask.
        tags.markChanged(nil)
        // A link's details and a movie's date through one are what it leads to's, which its listing can't say
        // changed: they are read again.
        let links = listed.lazy.filter(\.isSymlink).map(\.path)
        if !links.isEmpty {
            details.markChanged(Array(links))
            loaders.forgetCachedDetails(Array(links))
        }
        // Under search results, the folder's own, kept for when they close.
        if searchDisplay != nil, var kept = keptFolder {
            kept.sidecars.answersLookups = false
            let keptLinks = Array(kept.listedWhole.lazy.filter(\.isSymlink).map(\.path))
            if !keptLinks.isEmpty {
                kept.details.markChanged(keptLinks)
                loaders.forgetCachedDetails(keptLinks)
            }
            keptFolder = kept
        }
        doubtMovieDates([], andUnstamped: true)
        guard let keptField = filterDatesKeptField else { return }
        if keptField == .dateTaken {
            // A link has no time of its own in the listing: what it leads to may be another picture now.
            filterDatesKept = filterDatesKept.filter { $0.value.modifiedMs != nil }
        } else {
            filterDatesKept.removeAll()
        }
    }

    /// Single source of truth for starting or cancelling slow-date and symlink-date background reads.
    private func reconcileFilterDateDemand() {
        guard wantsFilterDateDemand else {
            if filterDateReadInFlight != nil || filterDateReadCancel != nil { cancelFilterDateRead() }
            readingDates = false
            return
        }
        let field = paneFilters.dateField
        let folder = DiskPath(folderPath)
        let tz = currentTimeZone()
        let listingGen = filterListingGeneration
        let resolutionKey = filterDateResolutionKey(field: field, timeZone: tz)
        // O(1) fast paths on keystrokes: never rescan `listed` once resolved or while an identical read is in flight.
        if filterDatesCompletedKey == resolutionKey {
            if filterDateReadInFlight != nil { cancelFilterDateRead() }
            readingDates = false
            return
        }
        if filterDateReadInFlight == resolutionKey {
            return
        }
        let wantedEntries = listed.filter { !resolvedDateMs(of: $0, field: field, timeZone: tz).known }
        guard !wantedEntries.isEmpty else {
            if filterDateReadInFlight != nil { cancelFilterDateRead() }
            filterDatesCompletedKey = resolutionKey
            readingDates = false
            return
        }
        cancelFilterDateRead()
        let generation = filterDateReadGeneration
        let cancel = ReadCancel()
        filterDateReadCancel = cancel
        filterDateReadInFlight = resolutionKey
        let requestPaths = wantedEntries.map(\.path)
        let stamps = wantedEntries.map { (key: DiskPath($0.path), modifiedMs: $0.modifiedMs, sizeBytes: $0.sizeBytes) }
        // Capture `loader` before creating the task so the controller is not retained across the `await`.
        let loader = loaders.filterDates
        filterDateReadTask = Task { @MainActor [weak self] in
            let values = await loader(requestPaths, field, tz, cancel)
            guard let self, self.filterDateReadGeneration == generation else { return }
            // The read now current has answered: it is no longer in flight, whatever its answer.
            self.filterDateReadCancel = nil
            self.filterDateReadTask = nil
            self.filterDateReadInFlight = nil
            // The time zone counts for Date Taken only, which is read on the camera's clock in it.
            let stillWanted =
                !cancel.isCancelled && self.filterListingGeneration == listingGen
                && DiskPath(self.folderPath) == folder && self.paneFilters.dateField == field
                && (field != .dateTaken || self.currentTimeZone() == tz) && self.searchDisplay == nil
            guard stillWanted else {
                // What it was read for changed meanwhile: what is wanted now is asked for.
                self.reconcileFilterDateDemand()
                return
            }
            guard let values, values.count == stamps.count else {
                // No answer: the dates stay unread, and the next demand asks again.
                self.readingDates = false
                self.updateFilterBar()
                self.updateStatus()
                return
            }
            if self.filterDatesKeptField != field || self.filterDatesKeptFolder != folder
                || (field == .dateTaken && self.filterDatesKeptTimeZone != tz)
            {
                self.filterDatesKept.removeAll()
                self.filterDatesKeptField = field
                self.filterDatesKeptFolder = folder
                self.filterDatesKeptTimeZone = tz
            }
            for (stamp, ms) in zip(stamps, values) {
                self.filterDatesKept[stamp.key] = KeptFilterDate(
                    modifiedMs: stamp.modifiedMs, sizeBytes: stamp.sizeBytes, ms: ms)
            }
            self.filterDatesKeptTimeZone = tz
            self.filterDatesCompletedKey = resolutionKey
            self.cachedDateTree = nil
            if self.paneFilters.isFiltering && self.paneFilters.choosesDates {
                self.filterChanged(.keptWhereShown(previousPaths: self.entryPaths))
            } else {
                self.readingDates = false
                self.updateFilterBar()
                self.updateStatus()
            }
        }
    }

    /// Whether View ▸ Add Name to Filters can act: a name is typed in a folder.
    var canTogglePin: Bool { !filter.isEmpty && searchDisplay == nil }
    /// Whether View ▸ Clear Filters can act: something is chosen or added in the bar, or a name is typed.
    /// Over search results the bar is hidden, so Clear Filters clears only the results' typed name: the folder's bar
    /// keeps its choices for when its folder shows again.
    var canClearFilters: Bool { !filter.isEmpty || (searchDisplay == nil && paneFilters.hasChoices) }
    /// The bar is on screen: shown, or opened by typing.
    var filterBarShows: Bool { searchDisplay == nil && (paneFilters.isShown || !filter.isEmpty) }

    /// View ▸ Add Name to Filters and the bar's button: the name typed joins the bar's filters, matching as it did, so
    /// nothing on screen changes; the bar stays from then on.
    func togglePin() {
        guard canTogglePin else { return }
        let previous = entryPaths
        paneFilters.names.append(NameFilter(text: filter, mode: filterMode))
        barOpenedByTyping = false
        paneFilters.isShown = true
        listFilter.clear()
        filterChanged(.kept(previousPaths: previous))
    }

    /// View ▸ Show Filters (⇧⌘F) and the toolbar's funnel: the bar shows with the choices it had, or hides, which turns
    /// them off and keeps them. A name typed ends with it.
    /// Show or Hide Filters: the folder's bar. Over search results it isn't shown, and its key there (the item is
    /// dimmed, and a dimmed item's key still runs the command) does nothing but beep, so it never flips the folder's
    /// bar unseen nor clears the results' typed name.
    func toggleFilterBar() {
        guard searchDisplay == nil else {
            NSSound.beep()
            return
        }
        setFilterBarShown(!paneFilters.isShown || barOpenedByTyping)
    }

    func setFilterBarShown(_ shown: Bool) {
        let wasOnScreen = filterBarShows
        barOpenedByTyping = false
        guard shown != paneFilters.isShown || (!shown && wasOnScreen) else { return }
        let previous = entryPaths
        paneFilters.isShown = shown
        if !shown {
            listFilter.clear()
            tagsMenuOpenedFolder = nil
            dateMenuOpenedFolder = nil
            reconcileFilterDateDemand()
        }
        // Shown again, what its filters hide leaves the selection, so nothing out of sight is acted on.
        filterChanged(shown ? .keptWhereShown(previousPaths: previous) : .kept(previousPaths: previous))
    }

    /// Clear and View ▸ Clear Filters: every name and value goes, and the name typed; the bar stays as it is.
    func clearFilters() {
        guard canClearFilters else { return }
        let previous = entryPaths
        if searchDisplay == nil { paneFilters.clear() }
        listFilter.clear()
        reconcileFilterDateDemand()
        filterChanged(.kept(previousPaths: previous))
    }

    /// A value of one of the bar's menus chosen, or taken off; a Date period checked or unchecked as its row shows it
    /// (`PaneFilters.toggleDate`). False when it can't be chosen, the menu holding as many as are kept.
    @discardableResult
    func toggleFilterValue(_ id: String, in group: FilterGroup) -> Bool {
        let previous = entryPaths
        if group == .date {
            let nowDate = now()
            let finder = filterDayFinder(nowDate: nowDate)
            let all = searchDisplay == nil ? listed : beforeBarFilters
            let tree = datesUnread ? nil : filterDateTree(for: all, nowDate: nowDate, finder: finder)
            let dates = paneFilters.dateSelection(now: nowDate, finder: finder)
            guard paneFilters.toggleDate(id, tree: tree, selection: dates) else { return false }
        } else {
            guard paneFilters.toggle(id, in: group) else { return false }
            if paneFilters.isChosen(id, in: group) { chosenTitles[id] = filterValueTitle(id, in: group) }
        }
        barOpenedByTyping = false
        if group == .date { reconcileFilterDateDemand() }
        filterChanged(.keptWhereShown(previousPaths: previous))
        return true
    }

    /// A menu's Clear: its values all come off.
    func clearFilterGroup(_ group: FilterGroup) {
        guard !paneFilters.chosenIDs(group).isEmpty else { return }
        let previous = entryPaths
        paneFilters.chosen[group] = nil
        if group == .date { reconcileFilterDateDemand() }
        filterChanged(.kept(previousPaths: previous))
    }

    /// A name filter of the bar changed (its way of matching, Matches or Doesn't match) or was removed (nil).
    func setNameFilter(at index: Int, to name: NameFilter?) {
        guard paneFilters.names.indices.contains(index) else { return }
        let previous = entryPaths
        if let name { paneFilters.names[index] = name } else { paneFilters.names.remove(at: index) }
        filterChanged(.keptWhereShown(previousPaths: previous))
    }

    /// Remove All Names: every name filter of the bar goes; the name typed and the menus' values stay.
    func removeAllNameFilters() {
        guard !paneFilters.names.isEmpty else { return }
        let previous = entryPaths
        paneFilters.names = []
        filterChanged(.keptWhereShown(previousPaths: previous))
    }

    /// Replaces the pane's filter bar state (Tab Views, Duplicate Tab, a tab moved to another window). On an already
    /// populated pane, newly hidden selections are dropped unless `keepingHiddenSelection` is true (carried-tab
    /// restore).
    func setPaneFilters(_ filters: PaneFilters, keepingHiddenSelection: Bool = false) {
        guard filters != paneFilters else { return }
        let previous = entryPaths
        barOpenedByTyping = false
        paneFilters = filters
        cachedDateTree = nil
        filterDatesCompletedKey = nil
        reconcileFilterDateDemand()
        let keepHidden = keepingHiddenSelection || listed.isEmpty
        filterChanged(keepHidden ? .kept(previousPaths: previous) : .keptWhereShown(previousPaths: previous))
    }

    /// An item a filter hides is to be shown (Reveal, Go To a file, a paste, a rename): what hides it goes, and only
    /// that. When the bar's filters hide it they are hidden, kept for when the bar is shown again, and a toast says
    /// so; the typed name (the results' own, over search results) is cleared when it hides the item.
    private func showHidden(_ path: String) {
        guard position(of: path) == nil, let entry = listedEntry(at: path),
            !filter.isEmpty || paneFilters.isFiltering
        else { return }
        var barHidden = false
        let filters = effectiveBarFilters()
        let groups = Set(filters.chosen.keys)
        let dates = filterDateSelection(for: groups, filters: filters)
        if searchDisplay == nil, filters.isFiltering,
            !filters.keeps(
                filterFacts(entry, groups: groups), matchers: filters.nameMatchers(), dates: dates, cache: foldedNames)
        {
            barHidden = true
            paneFilters.isShown = false
            barOpenedByTyping = false
            // Whether the typed name hides it too shows once the bar's filters are off.
            if !filter.isEmpty { reorder() }
        }
        if !filter.isEmpty, !barHidden || position(of: path) == nil { listFilter.clear() }
        filterChanged(.untouched)
        if barHidden {
            _ = NotificationOverlay.push(
                .info, title: "Filters hidden to show “\(entry.name)”",
                message: filterBarKey.map { "\($0) shows them" } ?? "View ▸ Show Filters shows them",
                in: view.window)
        }
    }

    // MARK: What the bar's filters read of each item

    /// The titles of the values chosen, kept so a value chosen in another folder is still named in its menu.
    private var chosenTitles: [String: String] = [:]
    /// The list as the typed name left it, before the bar's filters: what the next letter typed narrows.
    private var beforeBarFilters: [DirectoryEntry] = []

    private func filterCalendar(timeZone: TimeZone? = nil) -> Calendar {
        DateFilter.calendar(timeZone: timeZone ?? currentTimeZone())
    }

    /// The finder of the items' days in the pane's time zone, kept while the zone stays, so the day starts of each
    /// month it worked out serve every pass after: a key typed with a date chosen asks the calendar nothing again.
    private func filterDayFinder(timeZone: TimeZone? = nil, nowDate: Date? = nil) -> CivilDayFinder {
        let zone = timeZone ?? currentTimeZone()
        if let kept = keptDayFinder, kept.calendar.timeZone == zone { return kept }
        let finder = CivilDayFinder(calendar: filterCalendar(timeZone: zone), now: nowDate ?? now())
        keptDayFinder = finder
        return finder
    }

    private var keptDayFinder: CivilDayFinder?

    /// The chosen dates made ready for a pass, once, when `.date` is read.
    private func filterDateSelection(
        for groups: Set<FilterGroup>, filters: PaneFilters? = nil, nowDate: Date? = nil, finder: CivilDayFinder? = nil
    ) -> DateSelection? {
        let active = filters ?? paneFilters
        // Made whenever a date is chosen, understood or not: without it each item would make its own.
        guard groups.contains(.date), !active.chosenIDs(.date).isEmpty else { return nil }
        let nowDate = nowDate ?? now()
        return active.dateSelection(now: nowDate, finder: finder ?? filterDayFinder(nowDate: nowDate))
    }

    /// The Date menu's tree for `all`, the folder's items: kept for the listing while the field, the day, the zone and
    /// the region stay, so typing and counting never work it out again.
    private func filterDateTree(for all: [DirectoryEntry], nowDate: Date, finder: CivilDayFinder) -> DateFilterTree {
        let today = finder.day(of: nowDate)
        let zoneID = finder.calendar.timeZone.identifier
        let localeID = FormatLocale.current.identifier
        let field = paneFilters.dateField
        if searchDisplay == nil, let cached = cachedDateTree, cached.listingGeneration == filterListingGeneration,
            cached.field == field, cached.today == today, cached.timeZoneID == zoneID, cached.localeID == localeID,
            cached.tree.itemDays.count == all.count
        {
            return cached.tree
        }
        let zone = finder.calendar.timeZone
        let tree = DateFilterTree(
            timestamps: all.map { resolvedDateMs(of: $0, field: field, timeZone: zone).ms }, now: nowDate,
            finder: finder, locale: FormatLocale.current)
        if searchDisplay == nil {
            cachedDateTree = CachedDateTree(
                listingGeneration: filterListingGeneration, field: field, today: today, timeZoneID: zoneID,
                localeID: localeID, tree: tree)
        }
        return tree
    }

    /// What the bar's filters ask of an entry, from what the folder read gave: its tags (read while the bar shows),
    /// its category, its date for the pane's chosen date field, its extension, and its exact rating. Only the groups
    /// in `groups` are worked out, a pass over thousands of items asking only those it reads; the others are left as
    /// `FilterValue.unread`.
    func filterFacts(
        _ entry: DirectoryEntry, groups: Set<FilterGroup> = Set(FilterGroup.allCases), timeZone: TimeZone? = nil
    ) -> FilterFacts {
        let isFolder = entry.isDirectoryLike
        let changed = tagNamesChangedHere.isEmpty ? nil : tagNamesChangedHere[DiskPath(entry.path)]
        let tags = groups.contains(.tags) ? changed ?? entry.tagNames ?? (entry.firstTag.map { [$0] } ?? []) : []
        let category: FilterValue =
            groups.contains(.category)
            ? .category(FileCategory.of(kind: entry.kind, fileExtension: entry.fileExtension)) : .unread
        let dateInfo: (known: Bool, ms: Int64?) =
            groups.contains(.date)
            ? resolvedDateMs(of: entry, field: paneFilters.dateField, timeZone: timeZone ?? currentTimeZone())
            : (false, nil)
        let fileExtension: FilterValue? =
            isFolder ? nil : groups.contains(.fileExtension) ? .fileExtension(entry.fileExtension) : .unread
        let rating = groups.contains(.rating) ? ratingValues(of: entry) : []
        return FilterFacts(
            name: entry.name, isFolder: isFolder, tags: tags.map(FilterValue.tag), category: category,
            date: .unread, dateMs: dateInfo.ms, usesDateMs: dateInfo.known,
            fileExtension: fileExtension, rating: rating)
    }

    /// The groups the bar's filters read of each item: those with something chosen, and `menu`'s own for its values.
    private func groupsRead(adding menu: FilterGroup? = nil) -> Set<FilterGroup> {
        var groups = Set(paneFilters.chosen.keys)
        if let menu { groups.insert(menu) }
        return groups
    }

    /// Whether the bar's filters hide the item at `path` once it has the tags `names`, as a tag key just left it. Search
    /// results aren't filtered by them.
    func filtersHide(_ path: String, withTags names: [String]) -> Bool {
        guard searchDisplay == nil, paneFilters.isFiltering, let entry = listedEntry(at: path) else {
            return false
        }
        let filters = effectiveBarFilters()
        var groups = Set(filters.chosen.keys)
        groups.insert(.tags)
        var facts = filterFacts(entry, groups: groups)
        facts.tags = names.isEmpty ? [.noTags] : names.map(FilterValue.tag)
        let dates = filterDateSelection(for: groups, filters: filters)
        return !filters.keeps(facts, matchers: filters.nameMatchers(), dates: dates, cache: foldedNames)
    }

    /// The rows of one of the bar's menus, counted over the folder as the typed name leaves it.
    func filterMenuRows(_ group: FilterGroup) -> [FilterMenuRow] {
        let nowDate = now()
        let tz = currentTimeZone()
        let calendar = filterCalendar(timeZone: tz)
        // While the folder's tag names are still unread, do not fabricate "No Tags" counts from unread entries:
        // show only already-chosen tags (with unknown counts) or empty while the popover reads "Reading tags…".
        if group == .tags, tagsUnread {
            var chosen = paneFilters.menu(
                .tags, items: [], counted: nil, titles: chosenTitles, cache: foldedNames, listing: [],
                now: nowDate, calendar: calendar, locale: FormatLocale.current)
            for index in chosen.indices {
                chosen[index].countKnown = false
                chosen[index].section = .offered
            }
            return chosen
        }
        // While a Date field is unreadable (either reading slow/symlink timestamps or an unfamiliar saved field whose
        // matching is suspended), show only already-chosen date choices with unknown counts.
        if group == .date, datesUnread || paneFilters.unknownDateField != nil {
            var chosen = paneFilters.menu(
                .date, items: [], counted: nil, titles: chosenTitles, cache: foldedNames, listing: [],
                now: nowDate, calendar: calendar, locale: FormatLocale.current)
            for index in chosen.indices {
                chosen[index].countKnown = false
                chosen[index].section = .offered
            }
            return chosen
        }
        let groups = groupsRead(adding: group)
        let finder = filterDayFinder(timeZone: tz, nowDate: nowDate)
        let dates = filterDateSelection(for: groups, nowDate: nowDate, finder: finder)
        // Every item of the folder gives its values, so a name typed changes the counts and not the menu.
        let typed = searchDisplay == nil && !filter.isEmpty ? NameMatcher(filter, mode: filterMode) : nil
        let all = searchDisplay == nil ? listed : beforeBarFilters
        let dateTree = group == .date ? filterDateTree(for: all, nowDate: nowDate, finder: finder) : nil
        var rows = paneFilters.menu(
            group, items: all.map { filterFacts($0, groups: groups, timeZone: tz) },
            counted: typed.map { matcher in all.map { matcher.matches($0.name, cache: foldedNames) } },
            titles: chosenTitles, cache: foldedNames, listing: group == .rating ? FilterValue.ratingChoices : [],
            dateTree: dateTree, dates: dates, now: nowDate, calendar: calendar,
            locale: FormatLocale.current)
        // Counts that depend on an unread group (Rating, Tags, or a slow Date field) are shown as unknown until ready.
        let counted = typed.map { matcher in all.filter { matcher.matches($0.name, cache: foldedNames) } } ?? all
        let ratingCountsUnknown =
            (group == .rating || paneFilters.choosesRatings) && counted.contains(where: ratingUnknown)
        let tagsCountsUnknown = group != .tags && !paneFilters.chosenIDs(.tags).isEmpty && tagsUnread
        let dateCountsUnknown = group != .date && paneFilters.choosesDates && datesUnread
        if ratingCountsUnknown || tagsCountsUnknown || dateCountsUnknown {
            rows = rows.map { row in
                var row = row
                row.countKnown = false
                return row
            }
        }
        // The titles of what is chosen, for when it is shown elsewhere; a date choice says its own.
        for row in rows where row.isChosen && !row.isMissing && group != .date {
            chosenTitles[row.value.id] = row.value.title
        }
        return rows
    }

    private func filterValueTitle(_ id: String, in group: FilterGroup) -> String? {
        if group == .date {
            return PaneFilters.fallbackTitle(
                id, dateField: paneFilters.dateField, now: now(), calendar: filterCalendar(),
                locale: FormatLocale.current)
        }
        return filterMenuRows(group).first { $0.value.id == id }?.value.title
    }

    /// What becomes of the selection when the filter changes.
    private enum SelectionAfterFilter {
        /// Kept, without what is no longer listed; `previousPaths` is the order the items that left stood in.
        case kept(previousPaths: [String])
        /// Kept as far as it still shows: the chip switched the mode, or the bar was shown, which can hide an
        /// item selected by hand.
        case keptWhereShown(previousPaths: [String])
        /// The name the text fits best, as typing selects; kept when the text is empty.
        case bestMatch
        /// Left as it is: whoever changed the filter sets it next.
        case untouched
    }

    /// The typed name, its mode or the bar's filters changed, whatever changed them: the list is narrowed again and
    /// drawn, and the results bar's field and the View menu's filter items are told, so neither is left showing what
    /// was.
    private func filterChanged(_ after: SelectionAfterFilter, coalescing: Bool = false) {
        let deferred = coalescing && listed.count >= Self.coalescedFilterMinimum && keyIsWaiting()
        if deferred { redrawFilteredSoon() }
        onFilterChanged?(filter)
        reorder()
        var selectionChanged = false
        switch after {
        case .kept(let previousPaths):
            if let next = sanitizedSelection(previousPaths: previousPaths, keepingHidden: true) {
                selectionChanged = updateSelectionModel(next)
            }
        case .keptWhereShown(let previousPaths):
            // What the filter comes to hide leaves the selection: nothing unseen is left for Return, ⌘⌫ or a drag to
            // act on.
            if let next = sanitizedSelection(previousPaths: previousPaths, keepingHidden: false) {
                selectionChanged = updateSelectionModel(next)
            }
        case .bestMatch:
            if !filter.isEmpty {
                let match = ListFilter.selection(in: entries, query: filter, mode: filterMode, cache: foldedNames)
                selectionChanged = updateSelectionModel(match.map { ContentSelection.single($0.path) } ?? .empty)
            }
        case .untouched:
            break
        }
        if deferred {
            if selectionChanged { selectionAnnouncementOwed = true }
        } else {
            pendingFilterRedraw = nil
            pane?.reload(scrollToTop: false)
            if selectionChanged {
                selectionAnnouncementOwed = false
                // The selection as it is now: the Viewer view may have changed it again as it took this one.
                onSelectionChanged?(selection)
            } else {
                // A list left undrawn for keys that were waiting owes its selection's news to whoever follows it.
                announceOwedSelection()
            }
        }
        refreshState()
        updateStatus()
        onFilterStateChanged?()
        askForTagNames()
    }

    /// While the bar is on screen, the folder's items need their tags for its Tags menu and filter: a listing read
    /// without them is read again, once.
    private func askForTagNames() {
        guard wantsTagNames, !tagNamesAsked, tagsUnread else { return }
        tagNamesAsked = true
        onNeedsTagNames?()
    }

    // MARK: Typing a filter in a large folder

    /// From this many items, a typed key's list isn't drawn while more keys are already waiting: drawing every item on
    /// screen again took 70 to 220 ms a key in a folder of thousands at the smallest sizes, and keys typed meanwhile
    /// waited behind it, each to draw a list the next one replaced. The list itself, its order and its selection
    /// follow each key at once; the last key waiting draws it.
    static let coalescedFilterMinimum = 500
    /// A list left undrawn for a key that then went elsewhere is drawn this long after, at most.
    static let filterRedrawLongest: TimeInterval = 0.15

    /// The redraw left for the keys waiting, and the timer that draws it if none of them does.
    private var pendingFilterRedraw: TimerToken? {
        didSet { if pendingFilterRedraw !== oldValue { oldValue?.cancel() } }
    }

    private func redrawFilteredSoon() {
        guard pendingFilterRedraw == nil else { return }
        pendingFilterRedraw = timers.schedule(after: Self.filterRedrawLongest) { [weak self] in
            self?.applyPendingFilter()
        }
    }

    /// Whether another key is already waiting to be handled: the app is behind the typing. The queue is looked at in a
    /// run-loop mode of its own, which nothing else is scheduled in: looked at in the default mode, the run loop ran the
    /// work waiting there (a block, a timer) in the middle of a key, before the list was ordered again.
    var keyIsWaiting: () -> Bool = {
        NSApp.nextEvent(matching: .keyDown, until: .distantPast, inMode: ContentPaneController.peekMode, dequeue: false)
            != nil
    }

    /// The run-loop mode the event queue is looked at in.
    static let peekMode = RunLoop.Mode("app.browsey.mac.filterKeyPeek")

    /// The list drawn for the filter typed, if it waits: before a key, a click, a context menu or a selection made
    /// from outside acts on what the list shows.
    func applyPendingFilter() {
        guard pendingFilterRedraw != nil else { return }
        pendingFilterRedraw = nil
        pane?.reload(scrollToTop: false)
        pane?.syncSelection()
        announceOwedSelection()
    }

    /// How many times every row was drawn again, for a test.
    private(set) var wholeRedraws = 0

    /// The reading of the folder the rows show (`ContentPaneHost.readingGeneration`): every row drawn again for anything
    /// but a filter is a new one, and so is a folder that may have changed unseen. A filter's keys, its mode and the
    /// bar's filters narrow the same reading.
    private var readingCount = 0
    var readingGeneration: Int? { readingCount }

    /// Every item drawn again, by anything but a filter's key: it takes the place of a redraw waiting for the typing.
    private func reloadPane(scrollToTop: Bool) {
        wholeRedraws += 1
        readingCount &+= 1
        pendingFilterRedraw = nil
        pane?.reload(scrollToTop: scrollToTop)
        announceOwedSelection()
        // A measured run (scripts/stalls.sh) looks for when the list is drawn whole: by the next turn of the run loop.
        if StallLog.isOn {
            let fields: [String: any Sendable] = ["items": entries.count, "folder": DiskPath(folderPath).name]
            RunLoop.main.perform(inModes: [.common]) { StallLog.mark("drawn", fields) }
        }
    }

    /// Every row drawn again, at the top when `atTop`, the List staying where it was scrolled sideways.
    private func reloadPane(atTopKeepingLeft atTop: Bool) {
        let keptLeft = atTop && pane is ListViewController ? pane?.scrollPosition.left : nil
        reloadPane(scrollToTop: atTop)
        if let keptLeft, let top = pane?.scrollPosition.top { pane?.scrollPosition = (top, keptLeft) }
    }

    /// Another order (a sort, Folders First, other groups or the groups reversed) keeps the selection, as Finder does:
    /// its lead is brought into view in its new place, asked before the rows are drawn so they are laid out once.
    /// Whether the list starts at its top instead, with nothing selected.
    private func newOrderShown(_ reordered: Bool) -> Bool {
        guard reordered else { return false }
        if selection.isEmpty {
            // Where the items that left stood means nothing in another order: the arrow keys start from the top.
            selection.gapIndex = nil
            return true
        }
        revealCount += 1
        return false
    }

    /// A selection made while the list waited to be drawn, not told yet.
    private var selectionAnnouncementOwed = false

    private func announceOwedSelection() {
        guard selectionAnnouncementOwed else { return }
        selectionAnnouncementOwed = false
        onSelectionChanged?(selection)
    }

    /// A key typed into the list: the text narrows it and selects the first name that starts with it, otherwise the
    /// first match; Backspace takes a character back; Esc brings the list back.
    func applyFilterKey(_ key: ListFilterKey) {
        switch key {
        case .clear:
            clearFilter()
            return
        case .type(let text):
            startFilter()
            // A name typed with the bar hidden opens it, the choices it kept back on and in sight.
            if filter.isEmpty, !paneFilters.isShown, searchDisplay == nil {
                updatePaneFilters {
                    paneFilters.isShown = true
                    barOpenedByTyping = true
                }
            }
            listFilter.type(text)
        case .erase:
            listFilter.eraseCharacter()
            if filter.isEmpty { typedNameEnded() }
        case .eraseWord:
            listFilter.eraseWord()
            if filter.isEmpty { typedNameEnded() }
        }
        filterChanged(.bestMatch, coalescing: true)
    }

    /// The mode the view starts in, as it opens: a filter already typed keeps its own.
    /// The mode of the folder's own view, which the pane is saved with: while search results show, the one the folder
    /// comes back in.
    var folderFilterMode: NameMatchMode { keptFolder?.filterMode ?? viewFilterMode }

    func setViewFilterMode(_ mode: NameMatchMode) {
        viewFilterMode = mode
    }

    /// The other mode, from the filter bar or a chip: the view takes it, and the typed filter switches to it and
    /// narrows the list again, the selection kept. Returns the mode, which the caller makes the one new views start
    /// with; other views keep theirs.
    func toggleFilterMode() -> NameMatchMode {
        let next = filterMode.toggled
        viewFilterMode = next
        guard !filter.isEmpty else { return next }
        typedFilterMode = next
        filterChanged(.keptWhereShown(previousPaths: entryPaths))
        return next
    }

    /// The letters to mark in a name: what the filter matched while one is typed, otherwise what the search matched.
    /// Over search results a name the filter didn't match (its folder did) keeps the search's marks.
    func nameMarks(_ name: String) -> [HighlightRange] {
        if let filterMatcher {
            let key = StoredName(name)
            let found = filterMarks[key] ?? filterMatcher.marks(in: name, cache: foldedNames)
            if filterMarks.count >= 10_000 { filterMarks.removeAll(keepingCapacity: true) }
            filterMarks[key] = found
            if !found.isEmpty { return found }
        }
        return search?.marks(in: name) ?? []
    }

    /// The filter's matcher for the text and mode now (the first name kept in the bar's filters while none is typed),
    /// its marks forgotten when either changed.
    private func refreshFilterMatcher() {
        let kept = paneFilters.isFiltering && searchDisplay == nil ? paneFilters.names.first { !$0.excludes } : nil
        let matcher =
            filter.isEmpty
            ? kept.flatMap { NameMatcher($0.text, mode: $0.mode) } : NameMatcher(filter, mode: filterMode)
        if matcher?.text != filterMatcher?.text || matcher?.mode != filterMatcher?.mode { filterMarks.removeAll() }
        filterMatcher = matcher
    }

    private func reorder(
        keepingKeysIfSameAs previousKeys: [DiskPath]? = nil, groupsBefore: [ShownGroup]? = nil
    ) {
        refreshFilterMatcher()
        // Text that only grew, in the same mode over the same items, finds among what it kept before.
        let narrowing =
            lastFiltered.map {
                $0.mode == filterMode && $0.version == sourceVersion && ListFilter.narrows($0.text, to: filter)
            } ?? false
        if let searchDisplay {
            // Results narrow by name or by the folder they are in; their order is the search's own. Those shown, without
            // the sidecars folded into their pictures.
            let shown =
                foldsInView && !sidecars.isEmpty
                ? searchDisplay.results.filter { !foldedAway($0.path, fileExtension: $0.fileExtension) }
                : searchDisplay.results
            let pool = narrowing ? lastFiltered?.results ?? shown : shown
            let filtered = ListFilter.filterSearchResults(pool, query: filter, mode: filterMode, cache: foldedNames)
            lastFiltered = filter.isEmpty ? nil : (filter, filterMode, sourceVersion, filtered)
            entries = filter.isEmpty ? listed : filtered.map(SearchResults.entry)
            beforeBarFilters = []
            orderByValues(searchDisplay)
            applyGroups()
            entriesMatchListed = Self.sameBuffer(entries, listed)
            keyEntries(keepingIfSameAs: previousKeys, groupsBefore: groupsBefore)
            barScaleCache = nil
            updateFilterBar()
            return
        }
        var contents = FolderContents(path: folderPath, listed: listed, filter: filter, filterMode: filterMode)
        contents.candidates = narrowing ? beforeBarFilters : nil
        contents.foldedNames = foldedNames
        lastFiltered = filter.isEmpty ? nil : (filter, filterMode, sourceVersion, nil)
        let sizes = folderSizes
        entries = contents.shown(
            sortBy: sortBy, direction: sortDirection, foldersFirst: foldersFirst
        ) { sizes.readySize($0) }
        applyBarFilters()
        applyGroups()
        entriesMatchListed = Self.sameBuffer(entries, listed)
        keyEntries(keepingIfSameAs: previousKeys, groupsBefore: groupsBefore)
        barScaleCache = nil
        updateFilterBar()
    }

    /// The entries were put in order: each one's path is kept as its bytes, once, for the rows and the selection to
    /// be found by. When membership, order and groups are identical to the previous layout, the existing keys, index
    /// cache and version token stay valid.
    private func keyEntries(keepingIfSameAs previousKeys: [DiskPath]? = nil, groupsBefore: [ShownGroup]? = nil) {
        let nextKeys = entries.map { DiskPath($0.path) }
        if let previousKeys, let groupsBefore, nextKeys == previousKeys, groups == groupsBefore {
            return
        }
        entryKeys = nextKeys
        entryPaths = nextKeys.map(\.string)
        positionsCache = nil
        bumpKeysVersion()
    }

    /// Search results ordered by a date, the size, the kind or the tags: by the values read for them, in the order's direction,
    /// those not read yet or without one last either way; among the same value, as the search ordered them (by name).
    private func orderByValues(_ display: ContentSearchDisplay) {
        guard let field = display.sortBy.valueField else { return }
        let ascending = display.sortDirection == .asc
        let values = entries.map { searchValues.value(field, of: $0.path) }
        let order = NameOrder.current
        // Negative, zero or positive; nil when only one has a value, which then comes first.
        func compare(_ left: ItemValue?, _ right: ItemValue?) -> Int? {
            switch (left, right) {
            case (.number(let l?)?, .number(let r?)?): return l == r ? 0 : (l < r ? -1 : 1)
            case (.text(let l?)?, .text(let r?)?): return TagNameList.compare(l, r, order: order)
            default: return 0
            }
        }
        func has(_ value: ItemValue?) -> Bool { value?.number != nil || value?.text != nil }
        let positions = entries.indices.sorted { left, right in
            switch (has(values[left]), has(values[right])) {
            case (true, false): return true
            case (false, true): return false
            case (false, false): return left < right
            case (true, true):
                let compared = compare(values[left], values[right]) ?? 0
                if compared == 0 { return left < right }
                return ascending ? compared < 0 : compared > 0
            }
        }
        entries = positions.map { entries[$0] }
    }

    /// What search results' order and groups need read for every result: the field of an order or of groups by a
    /// date, the size, the kind or the tags. Nothing for a folder, or for search results ordered and
    /// grouped by what they carry.
    var searchFieldsNeeded: Set<ItemValueField> {
        guard let searchDisplay else { return [] }
        return Set([searchDisplay.sortBy.valueField, searchGroupBy.valueField].compactMap { $0 })
    }

    /// The results' order or groups need values not read yet: they are read, and those no longer needed go.
    private func readSearchValues() {
        let needed = searchFieldsNeeded
        searchValues.need(needed, paths: needed.isEmpty ? [] : listed.map(\.path))
    }

    /// Values came in (their read ended, or has gone on a while): the results are ordered and grouped again with
    /// them, where the list is scrolled.
    private func searchValuesArrived() {
        guard searchDisplay != nil else { return }
        let before = entryPaths
        let keysBefore = entryKeys
        let groupsBefore = groups
        let versionBefore = keysVersion
        reorder(keepingKeysIfSameAs: keysBefore, groupsBefore: groupsBefore)
        guard keysVersion != versionBefore else {
            pane?.adoptEntries()
            return
        }
        resanitizeSelection(previousPaths: before)
        reloadPane(scrollToTop: false)
        pane?.syncSelection()
        updateStatus()
    }

    /// The entries in their groups: each group's items together, in the order shown, the groups in their order.
    private func applyGroups() {
        let by = activeGroupBy
        guard by != .none, !entries.isEmpty else {
            groups = []
            return
        }
        let spans = EntryGroups.make(
            keys: groupKeys(entries, by: by), groupBy: by, foldersFirst: searchDisplay == nil && foldersFirst,
            reversed: activeGroupReversed)
        var ordered: [DirectoryEntry] = []
        ordered.reserveCapacity(entries.count)
        var shown: [ShownGroup] = []
        for span in spans {
            let start = ordered.count
            for position in span.positions { ordered.append(entries[position]) }
            shown.append(ShownGroup(group: span.group, range: start..<ordered.count))
        }
        entries = ordered
        groups = shown
    }

    /// The group of each entry: by its name, its category, the kind or the date or the size or the tag its listing
    /// read, or the folder a search result is in.
    private func groupKeys(_ shown: [DirectoryEntry], by: GroupByPreference) -> [EntryGroupKey] {
        switch by {
        case .none:
            return []
        case .name:
            var names = NameGroupCache()
            return shown.map { names.key(name: $0.name) }
        case .kind:
            // The kind the system calls each item: a search result's is the one read for it, a folder's item's its
            // listing's.
            if searchDisplay != nil {
                return shown.map {
                    KindGroups.key(label: searchValues.value(.kind, of: $0.path)?.text, isFolder: $0.kind == .directory)
                }
            }
            return shown.map { KindGroups.key(label: $0.kindLabel, isFolder: $0.kind == .directory) }
        case .category:
            return shown.map { FileCategory.of(kind: $0.kind, fileExtension: $0.fileExtension).groupKey }
        case .dateTaken:
            // Each day by its own date: a search result's is the one read for it, a folder's item's its listing's.
            let days = DayGroups(now: now())
            if searchDisplay != nil {
                return shown.map { days.key(milliseconds: searchValues.value(.dateTaken, of: $0.path)?.number) }
            }
            return shown.map { days.key(milliseconds: $0.dateTakenMs) }
        case .modified, .created, .added, .lastOpened:
            let dates = DateGroups(now: now())
            let missing =
                by == .lastOpened ? "Never Opened" : by == .added ? "No Date Added" : "No Date"
            // A search result's date is the one read for it; a folder's item's, its listing's.
            if searchDisplay != nil, let field = by.valueField {
                return shown.map {
                    dates.key(milliseconds: searchValues.value(field, of: $0.path)?.number, missing: missing)
                }
            }
            return shown.map { dates.key(milliseconds: $0.groupTimeMs, missing: missing) }
        case .size:
            if searchDisplay != nil {
                return shown.map { SizeGroups.key(bytes: searchValues.value(.size, of: $0.path)?.number) }
            }
            let sizes = folderSizes
            return shown.map {
                SizeGroups.key(bytes: FolderContents.sizeBytes(of: $0) { sizes.readySize($0) })
            }
        case .tags:
            if searchDisplay != nil {
                return shown.map {
                    TagGroups.key(firstTag: TagNameList.first(of: searchValues.value(.tags, of: $0.path)?.text))
                }
            }
            return shown.map { TagGroups.key(firstTag: $0.firstTag) }
        case .folder:
            guard let search, let root = searchDisplay?.rootPath else {
                return shown.map { _ in FolderGroups.key(label: "", parent: "", isSearchedFolder: true) }
            }
            let rootKey = DiskPath(root)
            return shown.map {
                let key = DiskPath($0.path)
                return FolderGroups.key(
                    label: search.folderLabel(key), parent: key.parent.string, isSearchedFolder: key.parent == rootKey)
            }
        }
    }

    // MARK: Groups

    /// The groups made again over the same items: every row is drawn again. `reordered`: the groups reversed or search
    /// results grouped otherwise (`newOrderShown`); not the day or the time zone changing, which keep the order and
    /// leave the list where it is scrolled.
    private func regroup(reordered: Bool = false) {
        let previousPaths = entryPaths
        reorder()
        resanitizeSelection(previousPaths: previousPaths)
        reloadPane(atTopKeepingLeft: newOrderShown(reordered))
        pane?.syncSelection()
        refreshState()
        updateStatus()
    }

    /// Midnight: the date groups move on a day, and Date filter labels/predicates follow even when Group By is off.
    func dayChanged() {
        cachedDateTree = nil
        if activeGroupBy.isDate, !groups.isEmpty {
            regroup()
        }
        if searchDisplay == nil,
            dateMenuOpenedFolder != nil || (paneFilters.isFiltering && paneFilters.choosesDates)
        {
            filterChanged(.keptWhereShown(previousPaths: entryPaths))
        }
    }

    /// System time zone changed: re-resolve civil date periods and Date Taken timestamps in the new zone.
    func timeZoneChanged() {
        cachedDateTree = nil
        filterDatesCompletedKey = nil
        // Dates taken are the camera's clock read in this zone: the movies' column dates are read again, a listing
        // read for Date Taken (its order, its groups) is read again in the new zone, the folder's under search results
        // too, and so are the results' own.
        forgetMovieDates()
        // The folder ordered or grouped by Date Taken is read again whatever its listing says: one read under way
        // began in the old zone, and the listing it brings doesn't say it read Date Taken until it comes.
        let zoneID = currentTimeZone().identifier
        let folderReads = searchDisplay == nil ? listingReads : keptFolder?.reads
        let readsTaken = sortBy == .dateTaken || groupBy == .dateTaken
        // Not under a message saying a folder couldn't be opened, which the read would take away: the folder behind it
        // is read in this zone at its next read.
        if readError == nil, readsTaken || folderReads?.dateTakenTimeZoneID.map({ $0 != zoneID }) == true {
            onNeedsReadingAgain?()
        }
        if searchDisplay != nil, searchValues.fields.contains(.dateTaken) {
            searchValues.forget(.dateTaken)
            readSearchValues()
        }
        pane?.refresh(paths: nil)
        if filterDatesKeptField == .dateTaken {
            filterDatesKept.removeAll()
            filterDatesKeptTimeZone = nil
            cancelFilterDateRead()
        }
        reconcileFilterDateDemand()
        if activeGroupBy.isDate, !groups.isEmpty {
            regroup()
        }
        if searchDisplay == nil,
            dateMenuOpenedFolder != nil || (paneFilters.isFiltering && paneFilters.choosesDates)
        {
            filterChanged(.keptWhereShown(previousPaths: entryPaths))
        }
    }

    /// Search results' groups the other way round, or back.
    func setSearchGroupReversed(_ reversed: Bool) {
        guard reversed != searchGroupReversed else { return }
        searchGroupReversed = reversed
        if searchDisplay != nil { regroup(reordered: searchGroupBy != .none) }
    }

    /// Search results' Group By: they are grouped again at once, as they carry what their groups need.
    func setSearchGroupBy(_ by: GroupByPreference) {
        guard by != searchGroupBy else { return }
        searchGroupBy = by
        guard searchDisplay != nil else { return }
        readSearchValues()
        regroup(reordered: true)
    }

    /// The bar's filters with any unread/deferred groups temporarily suspended, shared by listing, tag-key
    /// advancement, and Reveal so all three agree on which items the bar currently hides.
    private func effectiveBarFilters(
        deferringTags: Bool? = nil, deferringRating: Bool? = nil, deferringDate: Bool? = nil
    ) -> PaneFilters {
        var filters = paneFilters
        guard searchDisplay == nil, filters.isFiltering else { return filters }
        if !filters.chosenIDs(.tags).isEmpty, deferringTags ?? tagsUnread {
            filters.chosen[.tags] = nil
        }
        if filters.choosesRatings, deferringRating ?? readingRatings {
            filters.chosen[.rating] = nil
        }
        if filters.choosesDates, deferringDate ?? datesUnread {
            filters.chosen[.date] = nil
        }
        return filters
    }

    /// The bar's filters narrow what the typed name left, while the bar shows; what they narrowed is kept for their
    /// menus' counts and for the next typed letter to narrow.
    private func applyBarFilters() {
        beforeBarFilters = entries
        readingRatings = false
        readingDates = false
        // The ratings are read only while a rating is chosen, of a folder: taken off, hidden, or search results shown,
        // what is left to read stops.
        let ratingChosen = paneFilters.isFiltering && paneFilters.choosesRatings && searchDisplay == nil
        if !ratingChosen, !ratingsWaiting.isEmpty || !ratingsKept.isEmpty { forgetRatingsWaiting() }
        reconcileFilterDateDemand()
        guard paneFilters.isFiltering else { return }
        // A picture whose rating was never read holds the Rating filter off: the list stays as it was until every
        // one is read, then changes once (`ratingsRead`).
        let ratingDeferred = ratingChosen && readRatings(of: entries)
        readingRatings = ratingDeferred
        // Hold ONLY the Date filter off while a slow or symlink date field is still reading, then apply on completion.
        let dateDeferred = paneFilters.choosesDates && searchDisplay == nil && datesUnread
        readingDates = dateDeferred
        let filters = effectiveBarFilters(deferringRating: ratingDeferred, deferringDate: dateDeferred)
        let groups = Set(filters.chosen.keys)
        let nowDate = now()
        let tz = currentTimeZone()
        let dates = filterDateSelection(
            for: groups, filters: filters, nowDate: nowDate, finder: filterDayFinder(timeZone: tz, nowDate: nowDate))
        entries = filters.filter(
            entries, facts: { filterFacts($0, groups: groups, timeZone: tz) }, dates: dates, cache: foldedNames)
    }

    // MARK: Ratings

    /// Whether the Rating filter waits for pictures whose ratings were never read.
    private(set) var readingRatings = false
    /// The pictures whose ratings are being read for the Rating filter, by the stamp they are read for.
    private var ratingsWaiting: [DiskPath: PreviewFactsCache.Stamp] = [:]
    /// The ratings the Rating filter read of the folder's pictures, by the stamp they were read for, kept while a
    /// rating is chosen: a folder of more pictures than the facts kept for the app hold (`PreviewFactsCache`), or those
    /// facts halved as macOS is short of memory, is filtered by what was read, and a picture is read again only once it
    /// changed, never over and over. A rating for now (a sidecar in iCloud only, not read) is asked for again once a
    /// listing, as the stamp stays when the sidecar comes down (`ratingsAskedThisListing`).
    private var ratingsKept: [DiskPath: KeptRating] = [:]
    private struct KeptRating {
        var stamp: PreviewFactsCache.Stamp
        var rating: XMPRating?
        var forNow: Bool
    }
    /// The pictures whose ratings for now were asked for again since the folder was last listed.
    private var ratingsAskedThisListing = Set<DiskPath>()
    /// How many pictures' ratings were asked for, for a test: each once, unless it changed or its rating is for now.
    private(set) var ratingsAskedCount = 0
    /// How many pictures' ratings asked for are still being read, for a test.
    var ratingsLeftToRead: Int { ratingsWaiting.count }
    private lazy var ratingsReading: PreviewFactsReading = {
        let reading = PreviewFactsReading(read: PreviewsViewController.factsReader(), disk: PreviewThumbnails.factsDisk)
        reading.onRead = { [weak self] read in self?.ratingsRead(read) }
        return reading
    }()

    /// A picture's values in the Rating menu, as its facts say: the facts of the picture as it is now, or as it was
    /// while it is read again (a sidecar Lightroom rewrote); none for a folder, any other file, or a picture never
    /// read.
    /// A picture whose rating isn't read as it is now, nor before.
    private func ratingUnknown(_ entry: DirectoryEntry) -> Bool {
        guard !entry.isDirectoryLike, PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else {
            return false
        }
        let key = DiskPath(entry.path)
        let cache = PreviewFactsCache.shared
        return cache.facts(of: key, factsStamp(of: entry, key: key)) == nil && cache.lastFacts(of: key) == nil
            && ratingsKept[key] == nil
    }

    private func ratingValues(of entry: DirectoryEntry) -> [FilterValue] {
        guard !entry.isDirectoryLike, PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else {
            return []
        }
        let key = DiskPath(entry.path)
        let cache = PreviewFactsCache.shared
        let stamp = factsStamp(of: entry, key: key)
        let kept = ratingsKept[key].flatMap { $0.stamp == stamp ? $0 : nil }
        // What was read whole comes before a rating for now: the filter's, then the app's.
        if let kept, !kept.forNow { return FilterValue.ratings(kept.rating) }
        let known = cache.known(key, stamp)
        if case .read(let facts) = known { return FilterValue.ratings(facts?.rating) }
        if let kept { return FilterValue.ratings(kept.rating) }
        if case .forNow(let facts) = known { return FilterValue.ratings(facts?.rating) }
        if let last = cache.lastFacts(of: key) { return FilterValue.ratings(last?.rating) }
        guard let kept = ratingsKept[key] else { return [] }
        return FilterValue.ratings(kept.rating)
    }

    /// Reads the ratings of the pictures among `items` not known as they are now, at the facts' priority; says whether
    /// any was never read, which holds the Rating filter off until it is.
    private func readRatings(of items: [DirectoryEntry]) -> Bool {
        let cache = PreviewFactsCache.shared
        // Room for the facts of every picture of the folder, as Previews makes it.
        cache.makeRoom(for: items.count)
        var wanted: [PreviewFactsReading.Wanted] = []
        var neverRead = false
        for entry in items where !entry.isDirectoryLike {
            guard PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else { continue }
            let key = DiskPath(entry.path)
            let sidecars = sidecarFiles(for: key)
            let stamp = PreviewFactsCache.Stamp(entry, sidecars: sidecars)
            let kept = ratingsKept[key].flatMap { $0.stamp == stamp ? $0 : nil }
            if let kept, !kept.forNow { continue }
            // A rating for now (a sidecar in iCloud only) is asked for again once a listing, which may have brought
            // the sidecar down: its stamp is the same either way.
            switch cache.known(key, stamp) {
            case .read: continue
            case .forNow: guard ratingsAskedThisListing.insert(key).inserted else { continue }
            case .unknown:
                guard ratingsAskedThisListing.insert(key).inserted || kept == nil else { continue }
                if cache.lastFacts(of: key) == nil, ratingsKept[key] == nil { neverRead = true }
            }
            guard ratingsWaiting[key] != stamp else { continue }
            ratingsWaiting[key] = stamp
            ratingsAskedCount += 1
            wanted.append(.init(entry, key: key, sidecars: sidecars))
        }
        // Those kept on disk from a read before come from there at once, the rest are read.
        if !wanted.isEmpty { ratingsReading.add(wanted, lookingUp: true) }
        return neverRead
    }

    /// Ratings came: once none is left to read the list is filtered again, in one change; a rating that changed shows
    /// or hides its picture alone.
    private func ratingsRead(_ read: [PreviewFactsReading.Read]) {
        for item in read {
            // Read for the version waited for; one read for an earlier one is passed over.
            guard let stamp = ratingsWaiting[item.key], stamp == item.stamp else { continue }
            ratingsWaiting[item.key] = nil
            // Kept here as found, whatever the facts kept for the app let go of since; one for now as such.
            let forNow: Bool
            switch item.found {
            case .facts, .none: forNow = false
            case .forNow, .inCloudOnly, .unanswered: forNow = true
            }
            ratingsKept[item.key] = KeptRating(stamp: stamp, rating: item.found.facts?.rating, forNow: forNow)
        }
        guard ratingsWaiting.isEmpty, searchDisplay == nil, paneFilters.choosesRatings else { return }
        filterChanged(.keptWhereShown(previousPaths: entryPaths))
    }

    /// The pictures' ratings left to read go with the folder.
    private func forgetRatingsWaiting() {
        ratingsWaiting.removeAll()
        ratingsKept.removeAll()
        ratingsAskedThisListing.removeAll()
        ratingsReading.stop()
    }

    /// Show and Hide Filters' key as Settings → Shortcuts has it; nil with none.
    private var filterBarKey: String? { ShortcutDisplay(shortcuts: shortcuts).label(.toggleFilterBar) }

    private func updateFilterBar() {
        container.filterBar.hideKey = filterBarKey
        var state = FilterBarState()
        state.query = searchDisplay == nil ? filter : ""
        state.mode = filterMode
        state.shown = entries.count
        state.total = listed.count
        state.filters = paneFilters
        // Rating where there are pictures, in a folder: the bar's menus never apply to search results.
        if !(searchDisplay == nil && offersRating) { state.offered.remove(.rating) }
        state.typedIsReadOnly = mode == .viewer
        let titles = chosenTitles
        state.title = { titles[$0] }
        state.dateTitles = paneFilters.dateTitles(
            now: now(), calendar: filterCalendar(), locale: FormatLocale.current, titles: titles)
        container.filterBar.show(filterBarShows, state: state, theme: theme)
        container.layoutFilterBar()
    }

    private func refreshState() {
        var kind: ContentStateKind
        switch loadState {
        case .idle:
            kind = .empty(text: ContentStateText.noFolder)
        case .loading:
            kind = entries.isEmpty && loading?.cardShown == true ? .loading : .none
        case .failed(let error):
            kind =
                FolderReadFailure.isTrashRefused(path: folderPath, error: error, homePath: loaders.homePath)
                ? .fullDiskAccess : .error(message: error.message)
        case .loaded:
            if listed.isEmpty {
                kind = .empty(text: ContentStateText.empty(path: folderPath, hiddenItemCount: hiddenItemCount))
            } else if entries.isEmpty, !filter.isEmpty {
                kind = .noMatches(query: filter)
            } else if entries.isEmpty, paneFilters.isFiltering {
                kind = .filtersMatchNothing(
                    folder: DiskPath(folderPath).name, hidden: listed.count, hideKey: filterBarKey)
            } else {
                kind = .none
            }
        }
        if let readError {
            kind =
                FolderReadFailure.isTrashRefused(path: folderPath, error: readError, homePath: loaders.homePath)
                ? .fullDiskAccess : .error(message: readError.message)
        }
        if let searchDisplay {
            kind =
                SearchResultsState.make(
                    isRunning: searchDisplay.isRunning, shownCount: entries.count, totalCount: listed.count,
                    error: searchDisplay.error, errorIsQuiet: searchDisplay.errorIsQuiet, filterQuery: filter
                ).map { .search($0) } ?? .none
        }
        // The Viewer view keeps a file with edits not saved on screen, so they can be saved, whatever the list holds
        // meanwhile (the file gone from an empty folder, a filter or a search that matches nothing).
        if let viewer = viewerPane?.viewer, viewer.isDirty, viewer.path != nil { kind = .none }
        container.stateView.onSearchSubfolders = onSearchSubfolders
        // A filter nothing matches is said in place of the whole view, the List's column header too.
        if case .noMatches = kind { nothingMatches = true } else { nothingMatches = false }
        pane?.showNothingMatches(nothingMatches)
        stateShown = kind != .none
        pane?.showPaneState(stateShown)
        container.topInset = nothingMatches ? 0 : pane?.contentTopInset ?? 0
        let background = pane?.itemsBackground ?? .window
        if container.stateView.kind != kind {
            container.stateView.show(kind, theme: theme, over: background)
            container.needsLayout = true
        } else {
            container.stateView.setBackground(background)
        }
    }

    // MARK: Selection

    /// The selected items' own entries: each found by its path's bytes, so of two names that differ only in how an
    /// accent is encoded, the one selected is the one a command acts on.
    var selectedEntries: [DirectoryEntry] {
        if let cached = cachedSelectedEntries,
            cached.itemsVersion == selectionItemsVersion, cached.listedVersion == listedVersion
        {
            return cached.entries
        }
        let entries: [DirectoryEntry]
        if selection.paths.count <= 2 {
            entries = selection.paths.compactMap { listedIndex(of: DiskPath($0)).map { listed[$0] } }
        } else {
            let index = listedIndexByPath
            entries = selection.paths.compactMap { index[DiskPath($0)].map { listed[$0] } }
        }
        cachedSelectedEntries = (selectionItemsVersion, listedVersion, entries)
        return entries
    }

    /// The listed entry at `path`, shown or left out by the filter.
    func listedEntry(at path: String) -> DirectoryEntry? {
        listedIndex(of: DiskPath(path)).map { listed[$0] }
    }

    func position(of path: String?) -> Int? {
        guard let path else { return nil }
        return position(of: DiskPath(path))
    }

    private func position(of asked: DiskPath) -> Int? {
        if let positionsCache { return positionsCache[asked] }
        if entriesMatchListed, let listedIndexCache {
            positionsCache = listedIndexCache
            return listedIndexCache[asked]
        }
        var made: [DiskPath: Int] = [:]
        made.reserveCapacity(entryKeys.count)
        for (index, key) in entryKeys.enumerated() where made[key] == nil { made[key] = index }
        positionsCache = made
        return made[asked]
    }

    private func updateSelectionModel(_ next: ContentSelection) -> Bool {
        guard next != selection else { return false }
        orderBeforeRemoval = nil
        selection = next
        return true
    }

    private func sanitizedSelection(previousPaths: [String], keepingHidden: Bool) -> ContentSelection? {
        guard !selection.isEmpty || selection.gapIndex != nil else { return nil }
        if keepingHidden, let lead = selection.leadPath, position(of: lead) == nil,
            listedIndex(of: DiskPath(lead)) != nil
        {
            return nil
        }
        return selection.sanitized(
            entryCount: entryKeys.count, contains: { position(of: $0) != nil }, previousPaths: previousPaths)
    }

    private func setSelection(_ next: ContentSelection, notify: Bool) {
        guard updateSelectionModel(next) else {
            // The same selection, but one let go of without a word since (search results put away) is told now.
            if notify { announceOwedSelection() }
            return
        }
        // A list left undrawn for the keys waiting takes the selection as it's drawn, and tells it then.
        if pendingFilterRedraw == nil { pane?.syncSelection() }
        updateStatus()
        if notify {
            selectionAnnouncementOwed = false
            // The selection as it is now: the Viewer view may have changed it again as it took this one.
            onSelectionChanged?(selection)
        } else if pendingFilterRedraw != nil {
            selectionAnnouncementOwed = true
        }
    }

    /// Whenever the visible entries change (a folder, a sort, a filter), every selected path that is no longer in the
    /// list is dropped, and a selection whose items all left keeps their place for the arrow keys. A renamed, pasted or
    /// new item outside the filter is selected on purpose, and is kept (`keepingHidden`); one the filter itself came
    /// to hide, by another mode or by the bar's filters shown, is not.
    private func resanitizeSelection(previousPaths: [String], keepingHidden: Bool = true) {
        guard let next = sanitizedSelection(previousPaths: previousPaths, keepingHidden: keepingHidden) else { return }
        setSelection(next, notify: true)
    }

    /// Items a write took away leave the selection before the read that follows it comes in, keeping their place for the
    /// arrow keys. Selected items the filter hides stay.
    func dropFromSelection(_ paths: [String]) {
        let left = Set(paths.lazy.map(DiskPath.init))
        guard selection.paths.contains(where: { left.contains(DiskPath($0)) }) else { return }
        let order = takeOrderBeforeRemoval() ?? entryPaths
        let listed = order + selection.paths.filter { position(of: $0) == nil }
        let staying = listed.filter { !left.contains(DiskPath($0)) }
        droppedByWrite = left
        defer { droppedByWrite = [] }
        setSelection(selection.sanitized(entryPaths: staying, previousPaths: order), notify: true)
    }

    /// The items a write is taking away, while the selection lets go of them (`dropFromSelection`): a view that shows
    /// the selection tells their going from an item merely deselected.
    private(set) var droppedByWrite: Set<DiskPath> = []

    /// Called just before the sizes of what a write or a drag took away are forgotten: the order on screen is kept for
    /// where the selected items that left stood.
    func keepOrderBeforeRemoval() {
        orderBeforeRemoval = selection.isEmpty ? nil : entryPaths
    }

    /// The order kept before a removal, when the list still holds the same items and was only sorted again since.
    private func takeOrderBeforeRemoval() -> [String]? {
        guard let order = orderBeforeRemoval else { return nil }
        orderBeforeRemoval = nil
        guard order.count == entryKeys.count, Set(order.lazy.map(DiskPath.init)) == Set(entryKeys) else { return nil }
        return order
    }

    /// Bumped by `select(paths:revealing: true)` so `RevealKeeper` scrolls to the lead even when it was selected
    /// already and scrolled out of sight.
    private(set) var revealCount = 0

    /// Selects the paths that are listed; the view keeps their lead in view (`RevealKeeper`). A lead a filter hides is
    /// shown: the filter that hides it goes (`showHidden`). With `revealing`, the view scrolls to the lead even when
    /// it was selected already.
    func select(paths: [String], leadingWithFirstListed: Bool = false, revealing: Bool = false) {
        applyPendingFilter()
        let existing: [String]
        if paths.count <= 2 {
            existing = paths.filter { listedIndex(of: DiskPath($0)) != nil }
        } else {
            let lookup = listedIndexByPath
            existing = paths.filter { lookup[DiskPath($0)] != nil }
        }
        var selecting = ContentSelection.of(existing)
        // Every one a filter hides is shown, not only the lead: one left hidden would stay selected unseen, and be
        // deleted or moved with the others.
        for path in existing where position(of: path) == nil { showHidden(path) }
        // Led by the first in the list's order, once every one shows: the Viewer view opens on its first page.
        if leadingWithFirstListed,
            let first = existing.compactMap({ path in position(of: path).map { (path, $0) } }).min(by: { $0.1 < $1.1 })
        {
            selecting.leadPath = first.0
        }
        if revealing, !existing.isEmpty { revealCount += 1 }
        setSelection(selecting, notify: true)
        pane?.syncSelection()
    }

    /// `selection` back as it was, what has left the list since left out, `lead` leading when it is still selected:
    /// the items a viewer stepped through, its last file leading, or those a double-click's first click narrowed.
    func restoreSelection(_ selection: ContentSelection, lead: String?) {
        applyPendingFilter()
        var next = selection.sanitized(entryCount: entryKeys.count, contains: { position(of: $0) != nil })
        if let lead, next.paths.contains(where: { DiskPath($0) == DiskPath(lead) }) { next.leadPath = lead }
        for path in next.paths where position(of: path) == nil { showHidden(path) }
        setSelection(next, notify: true)
        pane?.syncSelection()
    }

    /// The pane reports a selection from a click, a key or the marquee: the lead is brought into view when it changes.
    func selectionChanged(_ selection: ContentSelection) {
        restoredScroll = nil
        setSelection(selection, notify: true)
    }

    /// ⌘A with the list focused: every entry on screen (only the matching ones while a filter is typed).
    func selectAllEntries() {
        applyPendingFilter()
        selectionChanged(.all(entryPaths: entryPaths))
    }

    /// Edit ▸ Deselect All.
    func deselectAllEntries() {
        applyPendingFilter()
        selectionChanged(.empty)
    }

    /// Edit ▸ Invert Selection: every entry on screen that isn't selected, and none of those that are, nor any a
    /// filter hides.
    func invertSelection() {
        applyPendingFilter()
        selectionChanged(selection.inverted(entryPaths: entryPaths))
    }

    /// Focuses the view of the folder.
    func focusList() {
        if let focus = pane?.focusView { view.window?.makeFirstResponder(focus) }
    }

    /// The status bar under a viewer whose bars take the dark look (a picture over Neutral Gray or Black) takes it too,
    /// so the picture isn't framed by a light bar; the theme's again otherwise.
    func viewerChromeIsDark(_ dark: Bool) {
        let look = dark ? NSAppearance(named: .darkAqua) : nil
        guard shell.pathBarRow.appearance?.name != look?.name else { return }
        shell.pathBarRow.appearance = look
    }

    var focusView: NSView? { pane?.focusView }

    // MARK: Keys

    var shortcuts: ResolvedShortcuts { shortcutsProvider() }

    func pressedReturn() { onReturn?() }

    func switchPane() { onSwitchPane?() }

    func runCommand(_ command: ShortcutCommandID) -> Bool { onCommand?(command) ?? false }

    // MARK: Rename

    /// Starts renaming the item in its row. The item is shown first: the filter that hides it goes (`showHidden`).
    /// Whether the item is listed.
    @discardableResult
    func beginRename(path: String) -> Bool {
        applyPendingFilter()
        let key = DiskPath(path)
        guard listedIndex(of: key) != nil else { return false }
        showHidden(path)
        Self.renameSessions += 1
        inlineRename = InlineRenameState(key: key, error: nil, refusalCount: 0, sessionID: Self.renameSessions)
        pane?.syncRename()
        onRenameStateChanged?()
        return true
    }

    func renameSubmitted(_ name: String) {
        guard let rename = inlineRename else { return }
        onRenameSubmit?(rename.path, name)
    }

    func renameCancelled() { endRename() }

    /// The name was refused: the field stays open with the reason under it.
    func refuseRename(_ message: String) {
        guard var rename = inlineRename else { return }
        rename.error = message
        rename.refusalCount += 1
        inlineRename = rename
        pane?.syncRename()
    }

    /// The rename is over (done, cancelled, or its item left).
    func endRename() {
        guard inlineRename != nil else { return }
        inlineRename = nil
        pane?.syncRename()
        refreshRows()
        onRenameStateChanged?()
    }

    private func refreshRows() {
        pane?.refresh(paths: nil)
    }

    /// A rename field whose item has left the list (another folder opened, the item removed) closes; a refusal it was
    /// showing is said in a dialog so it is not lost.
    private func closeRenameIfItemLeft() {
        guard let rename = inlineRename, listedIndex(of: rename.key) == nil else { return }
        let refusal = rename.error
        endRename()
        onRenameLost?(rename.path, refusal)
    }

    // MARK: Search results

    /// Updates only the search status fields when the displayed list and run have not changed, avoiding a full
    /// remap, reorder and context rebuild on status-only notifications such as search completion or stop.
    func updateSearchStatus(
        viewKey: String, run: Int, isRunning: Bool, error: String?, errorIsQuiet: Bool, itemsRead: Int
    ) -> Bool {
        guard var current = searchDisplay, NameKeys.Exact(current.viewKey) == NameKeys.Exact(viewKey),
            current.run == run
        else { return false }
        current.isRunning = isRunning
        current.error = error
        current.errorIsQuiet = errorIsQuiet
        current.itemsRead = itemsRead
        updatingSearchStatus = true
        searchDisplay = current
        updatingSearchStatus = false
        refreshState()
        updateStatus()
        return true
    }

    /// Shows search results in place of the folder, or shows them again as they changed. The folder is kept
    /// as it was, to come back when they are put away. A new query or root starts the list at the top and drops the
    /// filter and the details read so far; the selection is the search session's to apply.
    func showSearch(_ display: ContentSearchDisplay) {
        let entering = searchDisplay == nil
        // The Rating and slow Date filters narrow folders alone: what they were reading stops.
        if !ratingsWaiting.isEmpty || !ratingsKept.isEmpty { forgetRatingsWaiting() }
        dateMenuOpenedFolder = nil
        forgetFilterDates()
        let newList = entering || searchDisplay.map { NameKeys.Exact($0.viewKey) } != NameKeys.Exact(display.viewKey)
        if newList {
            restoredScroll = nil
            sidecarsKeptShown = []
        }
        if entering {
            endLoading()
            keptFolder = KeptFolder(
                filterMode: viewFilterMode, listedWhole: listedWhole, sidecars: sidecars,
                reads: listingReads,
                loadState: settled, hiddenItemCount: hiddenItemCount, details: details,
                scroll: pane?.scrollPosition ?? (0, 0))
        }
        // What was read for the results' order and groups stays while the same folder is searched: another query,
        // narrowed or changed, reads only the results that have no value yet. The same search run again finds the
        // files as they are now: the dates, sizes and tags read for the last run go.
        let runAgain = !newList && searchDisplay?.run != display.run
        // The results sorted otherwise (their header, Sort By): another order (`newOrderShown`).
        let resorted =
            !newList
            && searchDisplay.map { $0.sortBy != display.sortBy || $0.sortDirection != display.sortDirection } == true
        // The same search run again finds the files as they are now: what was read of the results' details is read
        // again, the short-lived cache of them let go of first so the read finds them as they are, and so are those
        // being read, so an answer from before keeps nothing; the reads for the rows on screen then stop, as the rows
        // come again with the new run's results and ask anew.
        if runAgain {
            loaders.forgetCachedDetails((details.values.keys.map(\.string)) + details.reading.map(\.string))
            cancelAllViewportMetadata()
            details.markChanged(nil)
        }
        if searchDisplay.map({ DiskPath($0.rootPath) }) != DiskPath(display.rootPath) || runAgain {
            searchValues.reset()
        }
        // Each walk finds the files as they are now, another query's as much as the same search run again: a movie
        // through a link, which a walk gives no time of its own, is read again. The same walk's results, as more come,
        // keep what was read.
        let newWalk = searchDisplay?.run != display.run
        if newWalk { doubtMovieDates([], andUnstamped: true) }
        if newList {
            if !filter.isEmpty {
                listFilter.clear()
                onFilterChanged?(filter)
            }
            startDetailsOver()
        }
        searchDisplay = display
        if newList || runAgain || search?.matches(display) != true {
            search = ContentSearchContext(
                display: display, requestSort: { [weak self] key in self?.onSearchSort?(key) },
                setSort: { [weak self] key, direction in self?.onSearchSortSet?(key, direction) })
        }
        settle(.loaded)
        let previousKeys = entryKeys
        let groupsBefore = groups
        let versionBefore = keysVersion
        // The results whole and their sidecars, paired by folder as a folder's listing is, with those of their
        // pictures the walk found; without the sidecars while the results' own choice folds them.
        // A result with no time of its own (a link) may lead elsewhere since another walk read it: its Date Taken, read
        // for the order and groups, is read again as it first comes in each walk, whichever of the walk's updates brings
        // it, as the column's is; the walk's later updates keep what was read. They are noted as the results are taken
        // in, in the same pass, whether or not Date Taken is read yet, so a value read later in the walk stays.
        if newWalk { unstampedThisWalk.removeAll() }
        var whole: [DirectoryEntry] = []
        whole.reserveCapacity(display.results.count)
        var unstampedNew = Set<DiskPath>()
        for item in display.results {
            whole.append(SearchResults.entry(item))
            if item.modifiedMs == nil {
                let key = DiskPath(item.path)
                if unstampedThisWalk.insert(key).inserted { unstampedNew.insert(key) }
            }
        }
        listedWhole = whole
        searchValues.forget(.dateTaken, paths: unstampedNew)
        if newList || runAgain { resultsPairing = ResultsPairing() }
        // Run again, the results are found as they are now: what was read of a sidecar with no time and size holds no
        // longer.
        if runAgain { forgetUnstampedNames() }
        let sidecarsBefore = sidecars
        sidecars = ListingSidecars.ofResults(
            listedWhole, found: display.found, companions: display.companions, folders: display.sidecarFolders,
            caseSensitive: display.caseSensitive, cache: &resultsPairing)
        narrowSharedSidecars()
        // The pictures shown whose sidecars came or went since (a folder listed whole on a later poll, a write), or,
        // run again, any picture with sidecars, which may have changed: their rows are drawn again and their facts
        // read with their sidecars, as a folder read again does. A poll compares only the pictures of the folders it
        // paired anew.
        let picturesTouched =
            newList
            ? []
            : Self.picturesTouched(
                by: runAgain ? nil : [], before: sidecarsBefore, now: sidecars,
                among: runAgain ? nil : resultsPairing.repaired)
        invalidateListedIndex()
        listed = foldedListing
        reorder(
            keepingKeysIfSameAs: newList ? nil : previousKeys,
            groupsBefore: newList ? nil : groupsBefore)
        readSearchValues()
        // Run again, the results with no time and size (links) are read again too: nothing would tell they changed.
        var readAgain = picturesTouched
        if runAgain {
            for entry in listed where entry.modifiedMs == nil && entry.sizeBytes == nil && !entry.isDirectoryLike {
                readAgain.insert(DiskPath(entry.path))
            }
        }
        // The views see the results' columns and order.
        if newList || keysVersion != versionBefore || resorted {
            selection = selection.sanitized(entryCount: entryKeys.count, contains: { position(of: $0) != nil })
            if newList { reloadPane(scrollToTop: true) } else { reloadPane(atTopKeepingLeft: newOrderShown(resorted)) }
        } else {
            pane?.adoptEntries()
            pane?.refreshLook()
            if !readAgain.isEmpty { pane?.reloadRows(paths: readAgain) }
        }
        if !picturesTouched.isEmpty { onSidecarsChanged?(picturesTouched.map(\.string)) }
        pane?.syncSelection()
        refreshState()
        updateStatus()
    }

    /// The results are put away: the folder comes back as it was, scrolled where it was.
    func endSearch() {
        guard searchDisplay != nil else { return }
        let kept = keptFolder
        restoredScroll = nil
        searchValues.reset()
        unstampedThisWalk.removeAll()
        searchDisplay = nil
        search = nil
        keptFolder = nil
        sidecarsKeptShown = []
        if !filter.isEmpty {
            listFilter.clear()
            onFilterChanged?(filter)
        }
        // The folder's view comes back in its own mode, whatever the results' was.
        if let kept { viewFilterMode = kept.filterMode }
        listedWhole = kept?.listedWhole ?? []
        sidecars = kept?.sidecars ?? .none
        listingReads = kept?.reads ?? ListingReads()
        // Narrowed again by what was read of them, the folder's own read under the results having made them anew.
        narrowSharedSidecars()
        // As the pane shows sidecars now, which may have been chosen while the results showed.
        invalidateListedIndex()
        listed = kept == nil ? [] : foldedListing
        filterListingGeneration &+= 1
        cachedDateTree = nil
        filterDatesCompletedKey = nil
        tagNamesAsked = false
        settle(kept?.loadState ?? .idle)
        hiddenItemCount = kept?.hiddenItemCount ?? 0
        startDetailsOver(keeping: kept?.details)
        reorder()
        // The folder's own selection comes back once the results are put away (`SearchSession`): the results' is let
        // go of first, so the folder's view, set up before it comes, keeps no sidecar the results had selected. Its
        // news is owed until then, told even where the folder's own is empty too.
        if !selection.isEmpty { selectionAnnouncementOwed = true }
        selection = .empty
        reloadPane(scrollToTop: false)
        if let scroll = kept?.scroll { pane?.scrollPosition = scroll }
        pane?.syncSelection()
        refreshState()
        updateStatus()
        askForTagNames()
    }

    /// The results bar's filter field: every change selects one result, the first whose name starts with the text,
    /// else the first match. Emptied, it brings every result back and keeps the selection, as Esc does in a folder, so a
    /// result the filter hid comes back selected.
    func setSearchFilter(_ text: String) {
        guard text != filter else { return }
        startFilter()
        listFilter.set(text)
        filterChanged(.bestMatch)
    }

    /// The results come back as they were left: narrowed by the filter's text in its own mode and scrolled where they
    /// were. The selection is left to whoever brings them back, and the list stays scrolled where it was when that
    /// selection is applied, also when its lead was out of view.
    func restoreSearchView(filter text: String, mode: NameMatchMode, scroll: (top: Double, left: Double)?) {
        guard searchDisplay != nil else { return }
        viewFilterMode = mode
        if text != filter || (!text.isEmpty && mode != filterMode) {
            startFilter(mode, ifEmpty: false)
            listFilter.set(text)
            filterChanged(.untouched)
        }
        guard let scroll else { return }
        view.layoutSubtreeIfNeeded()
        pane?.scrollPosition = scroll
        restoredScroll = scroll
    }

    /// Where results that came back were scrolled, until their selection is applied: selecting brings the lead into
    /// view, and the list is then put back where it was.
    private var restoredScroll: (top: Double, left: Double)?

    /// Applies a selection to the list on screen, bringing its lead into view; results just brought back stay
    /// scrolled where they were left.
    func applySelection(_ next: ContentSelection) {
        applyPendingFilter()
        setSelection(next, notify: true)
        pane?.syncSelection()
        if let scroll = restoredScroll {
            restoredScroll = nil
            pane?.scrollPosition = scroll
        }
    }

    // MARK: Host

    var paneHasKeyboard: Bool { pane?.hasKeyboard ?? false }
    /// The keyboard is in this pane: its list has it (or a dialog keeps the list's focused look), or a field in the pane
    /// does, as a name being renamed.
    var keyboardIsInPane: Bool {
        if paneHasKeyboard { return true }
        let responder = view.window?.firstResponder
        // A field's keyboard is its editor's.
        let field = (responder as? NSTextView)?.delegate as? NSView ?? responder as? NSView
        return field?.isDescendant(of: view) ?? false
    }
    var windowIsActive: Bool {
        guard let window = view.window else { return windowActive }
        #if DEBUG
            // A capture run may not be the app in front, so no window is key: the window then counts as in front,
            // and another window being key still makes this one inactive.
            if Self.isAutomated, NSApp.keyWindow == nil { return true }
        #endif
        return window.isKeyWindow
    }

    private static let isAutomated = CommandLine.arguments.contains("--automation")

    func metadata(for path: String) -> EntryMetadata? { details[path] }

    /// What is known of an item's details, to take each as it is now (`DetailsNow.value`), in one lookup.
    func detailsNow(at key: DiskPath) -> DetailsNow {
        guard let read = details.values[key] else { return DetailsNow(read: nil, changed: false) }
        return DetailsNow(read: read, changed: details.stale.contains(key))
    }

    func folderSizeEntry(_ path: String) -> FolderSizeEntry { folderSizes.entry(path) }

    /// Bars show only while the folder is sorted by size; the largest size among all of its entries, not
    /// only those on screen.
    var sizeBarScale: Int64? {
        guard sortBy == .size, searchDisplay == nil else { return nil }
        if let cache = barScaleCache, cache.listedCount == listed.count, cache.version == folderSizes.version {
            return cache.scale
        }
        let contents = FolderContents(path: folderPath, listed: listed)
        let sizes = folderSizes
        let scale = contents.largestSize { sizes.readySize($0) }
        barScaleCache = (listed.count, folderSizes.version, scale)
        return scale
    }

    func sizeBytes(of entry: DirectoryEntry) -> Int64? {
        FolderContents.sizeBytes(of: entry) { folderSizes.readySize($0) }
    }

    func activate(_ entries: [DirectoryEntry], newTab: Bool) {
        onActivate?(entries, newTab)
    }

    func doubleClicked(_ entry: DirectoryEntry, newTab: Bool, option: Bool) {
        var entries = [entry]
        // The first click narrowed a selection of several to this item: they come back, the item leading, and the
        // double-click acts on them all.
        if let narrowed = narrowedFrom, narrowed.path == DiskPath(entry.path), !newTab {
            narrowedFrom = nil
            let kept: [DirectoryEntry]
            if narrowed.selection.paths.count <= 2 {
                kept = narrowed.selection.paths.compactMap { listedIndex(of: DiskPath($0)).map { listed[$0] } }
            } else {
                let lookup = listedIndexByPath
                kept = narrowed.selection.paths.compactMap { lookup[DiskPath($0)].map { listed[$0] } }
            }
            if kept.count > 1 {
                entries = kept
                restoreSelection(narrowed.selection, lead: entry.path)
            }
        }
        guard let onDoubleClick else { return activate([entry], newTab: newTab) }
        onDoubleClick(entries, entry, newTab, option)
    }

    func narrowSelection(to entry: DirectoryEntry) {
        narrowedFrom = (DiskPath(entry.path), selection)
        selectionChanged(.single(entry.path))
    }

    func pressCount(on path: String?, systemCount: Int, at time: TimeInterval) -> Int {
        let key = path.map(DiskPath.init)
        var count = 1
        if systemCount >= 2 {
            if let last = lastPress, time - last.time <= NSEvent.doubleClickInterval {
                if let key, last.key == key { count = last.count + 1 }
            } else {
                // No press of its own begins the run: a selection a click of its own narrowed before is no part of it.
                count = systemCount
                narrowedFrom = nil
            }
        }
        lastPress = (key, time, count)
        if count == 1 { narrowedFrom = nil }
        return count
    }

    func requestSort(_ sortBy: SortByPreference) {
        onSortRequested?(sortBy)
    }

    func sortSetFromOutside(_ sortBy: SortByPreference, ascending: Bool) {
        onSortSetFromOutside?(sortBy, ascending)
    }

    func columnWidthsChanged(_ widths: [DetailColumn: Double]) {
        columnState.widths = widths
        pane?.columnsChanged()
        onColumnWidthsChanged?(widths)
    }

    func headerMenu(for column: DetailColumn?) -> NSMenu? { onHeaderMenu?(column) }

    /// Size All Columns to Fit, from the header's menu.
    func fitAllColumns() { (pane as? ListViewController)?.fitAllColumns() }

    func columnMoved(_ column: DetailColumn, before: DetailColumn?) { onColumnMoved?(column, before) }

    /// The status bar's slider set the Compact List's column width: the columns follow it while it moves, and the
    /// width is saved once it is let go (or set by a click or a key).
    func compactListWidthChanged(_ width: Double, save: Bool) {
        let clamped = AppPreferenceLimits.clampPaneWidth(width, AppPreferenceLimits.compactListWidthRange)
        shell.pathBarRow.sizeValue = clamped
        if clamped != columnState.compactListWidth {
            columnState.compactListWidth = clamped
            pane?.columnsChanged()
        }
        if save { onCompactListWidthChanged?(clamped) }
    }

    /// The status bar's slider set the Icons view's icon size, in steps of 8 points: the icons follow it while it
    /// moves, and the size is saved once it is let go (or set by a click or a key).
    func iconSizeChanged(_ size: Double, save: Bool) {
        let stepped = AppPreferenceLimits.clampIconSize(size)
        shell.pathBarRow.sizeValue = stepped
        if stepped != columnState.iconSize {
            columnState.iconSize = stepped
            pane?.columnsChanged()
        }
        if save {
            syncSizeSlider()
            onIconSizeChanged?(stepped)
        }
    }

    /// The status bar's slider, or a pinch, set the Previews view's size, in steps of 8 points: the size of the layout
    /// it shows, as each layout has its own. The previews follow it while it moves, and the size is saved once it is
    /// let go (or set by a click or a key).
    func previewSizeChanged(_ size: Double, save: Bool) {
        let layout = shownLayout
        let stepped = AppPreferenceLimits.clampPreviewSize(size)
        shell.pathBarRow.sizeValue = stepped
        if stepped != columnState.previewSizes[layout] {
            columnState.previewSizes[layout] = stepped
            pane?.columnsChanged()
        }
        if save {
            syncSizeSlider()
            onPreviewSizeChanged?(layout, stepped)
        }
    }

    /// The Previews view's size in the layout it shows.
    var previewSize: Int { columnState.previewSizes[shownLayout] }

    func previewSizePinched(to size: Double, done: Bool) {
        guard mode.isPreviews else { return }
        previewSizeChanged(size, save: done)
        shell.pathBarRow.flashSizeValue()
    }

    /// The preview view on screen, or the one the pane would show: its options are the ones the size, the captions
    /// and the sidecars act on. Preview Grid's in the other views, the Viewer's included, though its own options are
    /// its own (`viewerLook`).
    var shownLayout: PreviewsLayout { mode.previewsLayout ?? .grid }

    /// The captions of the preview view on screen, as the pane keeps them.
    var previewLook: PreviewLook { columnState.previewLooks[shownLayout] }

    /// View ▸ Captions, or the status bar's options, gave the preview view on screen other captions: it lays its items
    /// out again, keeping its place, and the pane keeps them as it keeps its size, for that view alone.
    func previewLookChanged(_ look: PreviewLook) {
        let layout = shownLayout
        guard look != columnState.previewLooks[layout] else { return }
        let captionsBefore = viewerCaptions
        let filmstripBefore = viewerFilmstrip
        let backgroundBefore = pictureBackground
        columnState.previewLooks[layout] = look
        lookMayHaveChanged(viewerCaptions: captionsBefore, filmstrip: filmstripBefore, background: backgroundBefore)
        pane?.columnsChanged()
        syncSizeSlider()
        onPreviewLookChanged?(layout, look)
    }

    /// The size shows over the status text for a moment, as it does after Make Bigger.
    func flashViewSize() {
        guard viewSize != nil else { return }
        shell.pathBarRow.flashSizeValue()
    }

    /// The size of the view on screen, which View ▸ Make Bigger, Make Smaller and Default Size change; nil in the List.
    var viewSize: ViewSize? {
        ViewSize.of(
            mode, iconSize: columnState.iconSize, compactListWidth: columnState.compactListWidth,
            previewSize: columnState.previewSizes[shownLayout])
    }

    /// View ▸ Make Bigger, Make Smaller or Default Size: the icons or the columns go a step bigger or smaller, or back
    /// to their default, and are saved. The slider follows, and the size shows over the status text as it does while
    /// the slider moves, even when it is already at its end.
    func stepViewSize(_ change: ViewSize.Change) {
        guard let size = viewSize else { return }
        // Rows go by one picture more or fewer a row.
        let rows = change == .reset ? nil : previews?.previewSize(after: size.value, bigger: change == .bigger)
        let next = Double(rows ?? size.stepped(change))
        switch mode {
        case .icons: iconSizeChanged(next, save: true)
        case .list: compactListWidthChanged(next, save: true)
        case .previewGrid, .previewRows: previewSizeChanged(next, save: true)
        case .details, .viewer: return
        }
        syncSizeSlider()
        shell.pathBarRow.flashSizeValue()
    }

    /// The slider moved: the icon size goes in steps of 8 points, the column width in steps of 40, as Make Bigger and
    /// Make Smaller step them.
    private func sizeSlid(to value: Double, save: Bool) {
        switch mode {
        case .icons: iconSizeChanged(value, save: save)
        case .list:
            compactListWidthChanged(Double(AppPreferenceLimits.stepCompactListWidth(value)), save: save)
            if save { syncSizeSlider() }
        case .previewGrid, .previewRows:
            // Any size, in Rows as in Grid: Make Bigger and Make Smaller step by the pictures a row holds.
            previewSizeChanged(value, save: save)
        case .details, .viewer: break
        }
    }

    /// The pane, while it shows the Previews view.
    private var previews: PreviewsViewController? { pane as? PreviewsViewController }

    /// The slider shows the icon size in the Icons view and the column width in the Compact List; the List has none.
    private func syncSizeSlider() {
        let bar = shell.pathBarRow
        let slider = bar.sizeSlider
        // The Viewer view's options are its own captions, background and sidecars.
        bar.previewLook = mode.isPreviews ? previewLook : mode == .viewer ? viewerLook : nil
        bar.filmstrip = mode == .viewer ? viewerFilmstrip : nil
        bar.sidecarMode = sidecarModeShown
        switch mode {
        case .icons:
            let range = AppPreferenceLimits.iconSizeRange
            slider.minValue = Double(range.lowerBound)
            slider.maxValue = Double(range.upperBound)
            slider.doubleValue = Double(columnState.iconSize)
            bar.sizeValue = columnState.iconSize
            slider.toolTip = Tooltips.sizeSliderTooltip(.icons, shortcuts: sizeShortcuts)
            bar.showsSizeSlider = true
        case .list:
            let range = AppPreferenceLimits.compactListWidthRange
            slider.minValue = Double(range.lowerBound)
            slider.maxValue = Double(range.upperBound)
            slider.doubleValue = Double(columnState.compactListWidth)
            bar.sizeValue = columnState.compactListWidth
            slider.toolTip = Tooltips.sizeSliderTooltip(.list, shortcuts: sizeShortcuts)
            bar.showsSizeSlider = true
        case .previewGrid, .previewRows:
            let range = AppPreferenceLimits.previewSizeRange
            slider.minValue = Double(range.lowerBound)
            slider.maxValue = Double(range.upperBound)
            slider.doubleValue = Double(previewSize)
            bar.sizeValue = previewSize
            slider.toolTip = Tooltips.sizeSliderTooltip(mode, shortcuts: sizeShortcuts)
            bar.showsSizeSlider = true
        // The List has no size, and the Viewer's file has its own zoom, in its bar.
        case .details, .viewer:
            bar.showsSizeSlider = false
        }
    }

    func contextMenu(for entries: [DirectoryEntry]?) -> NSMenu? {
        contextMenuProvider?(entries)
    }

    func clipboardMark(for path: String) -> ContentClipboardMark? {
        clipboardMarks?.mark(for: path).map { $0.isCut ? .cut : .copy }
    }

    /// The kinds of file whose previews the Icons view doesn't show, from the preferences.
    var previewKindsOff: Set<PreviewKind> = [] {
        didSet { if previewKindsOff != oldValue { pane?.previewKindsChanged() } }
    }

    /// Whether the Previews view's pictures show their format where the folder has more than one (Settings →
    /// Previews): the items on screen are drawn again with or without it.
    var showsFormatBadges = false {
        didSet { if showsFormatBadges != oldValue { pane?.refreshLook() } }
    }

    /// What is behind the pictures of the preview view on screen, or Preview Grid's in the other views: the pane keeps
    /// it with the view's captions. The Viewer view has its own, however it came (the owner, 2026-12-04 and
    /// 2026-12-05).
    var pictureBackground: PictureBackground { mode == .viewer ? columnState.viewerBackground : previewLook.background }

    /// View ▸ Background Behind Pictures in the Viewer view: its own, which the pane keeps, as it keeps a preview
    /// view's with its captions.
    func viewerBackgroundChanged(_ background: PictureBackground) {
        guard background != columnState.viewerBackground else { return }
        let captionsBefore = viewerCaptions
        let filmstripBefore = viewerFilmstrip
        let backgroundBefore = pictureBackground
        columnState.viewerBackground = background
        lookMayHaveChanged(viewerCaptions: captionsBefore, filmstrip: filmstripBefore, background: backgroundBefore)
        syncSizeSlider()
        onViewerBackgroundChanged?(background)
    }

    /// The Viewer view's background was chosen: the pane keeps it, and the app's from then on.
    var onViewerBackgroundChanged: ((PictureBackground) -> Void)?

    /// The Viewer view's own look, as its options show it: the captions of several items shown together, and the
    /// background behind its pictures.
    var viewerLook: PreviewLook {
        PreviewLook(
            caption: columnState.viewerCaptions.caption, captionPlace: columnState.viewerCaptions.place,
            background: columnState.viewerBackground)
    }

    /// The Viewer view's captions, under several items shown together (the owner, 2026-12-06: its own, where they were
    /// Preview Grid's).
    var viewerCaptions: PreviewCaptions { columnState.viewerCaptions }

    /// View ▸ Captions and Background Behind Pictures in the Viewer view, and its status bar's options: its own, which
    /// the pane keeps, each part on its own.
    func viewerLookChanged(_ look: PreviewLook) {
        viewerCaptionsChanged(PreviewCaptions(look))
        viewerBackgroundChanged(look.background)
    }

    /// The Viewer view's captions chosen: its own, which the pane keeps, as it keeps a preview view's.
    func viewerCaptionsChanged(_ captions: PreviewCaptions) {
        guard captions != columnState.viewerCaptions else { return }
        columnState.viewerCaptions = captions
        syncSizeSlider()
        onViewerCaptionsChanged?(captions)
        onViewerLookChanged?()
    }

    /// The Viewer view's captions were chosen: the pane keeps them, and the app's from then on.
    var onViewerCaptionsChanged: ((PreviewCaptions) -> Void)?

    /// The Viewer view's filmstrip: its places' size and its captions (the owner, 2026-12-07), and its side (2026-12-08).
    var viewerFilmstrip: FilmstripLook { columnState.viewerFilmstrip }

    /// The filmstrip's captions or side chosen (View ▸ Captions ▸ Filmstrip, the status bar's options, the Viewer's ⋯
    /// menu), or its size dragged: the pane keeps them, as it keeps the Viewer's captions.
    func viewerFilmstripChanged(_ look: FilmstripLook) {
        guard look != columnState.viewerFilmstrip else { return }
        columnState.viewerFilmstrip = look
        syncSizeSlider()
        onViewerFilmstripChanged?(look)
        onViewerLookChanged?()
    }

    /// The filmstrip's size, captions or side were chosen: the pane keeps them, and the app's from then on.
    var onViewerFilmstripChanged: ((FilmstripLook) -> Void)?

    /// What the viewer draws with changed: the background behind its pictures, or the captions of several shown, the
    /// Viewer's own.
    var onViewerLookChanged: (() -> Void)?

    private func lookMayHaveChanged(
        viewerCaptions captionsBefore: PreviewCaptions, filmstrip filmstripBefore: FilmstripLook,
        background backgroundBefore: PictureBackground
    ) {
        // Another view may draw over another background, the same as before or not: the messages are written on it.
        container.stateView.setBackground(pane?.itemsBackground ?? .window)
        let background = pictureBackground
        if background != backgroundBefore { pane?.pictureBackgroundChanged() }
        guard background != backgroundBefore || viewerCaptions != captionsBefore || viewerFilmstrip != filmstripBefore
        else { return }
        onViewerLookChanged?()
    }

    /// Settings → General ▸ Show available space in every folder, from the preferences: off, the status bar says the
    /// room left on the disk only at a disk's top folder and for a disk selected.
    var showsAvailableSpace = false {
        didSet { if showsAvailableSpace != oldValue { updateStatus() } }
    }

    /// Where the status bar's room left on the disk is read: the app's, shared by every window; tests give their own.
    var availableSpace = AvailableSpace.shared {
        didSet {
            oldValue.unwatch(self)
            updateStatus()
        }
    }

    /// Settings → General ▸ Use more memory, disk and processor for speed, from the preferences: how far ahead the
    /// Previews view reads (`PreviewThumbnails.memory` is the app's, which the budgets follow).
    var memoryForSpeed = MemoryForSpeed.standard {
        didSet { if memoryForSpeed != oldValue { pane?.memoryForSpeedChanged() } }
    }

    /// The columns and the views' sizes, from the preferences.
    func setColumns(_ state: ListColumnState) {
        guard state != columnState else { return }
        let foldedBefore = foldsSidecars
        let captionsBefore = viewerCaptions
        let filmstripBefore = viewerFilmstrip
        let backgroundBefore = pictureBackground
        columnState = state
        lookMayHaveChanged(viewerCaptions: captionsBefore, filmstrip: filmstripBefore, background: backgroundBefore)
        pane?.columnsChanged()
        syncSizeSlider()
        if keepSidecarsShown(foldedBefore: foldedBefore, viewChanged: false) { refold() }
    }

    // MARK: Details of the rows on screen

    /// Whether the details of rows asked for are still being read.
    var isReadingDetails: Bool { details.isReading }

    /// Another folder or other search results: nothing is known of the new rows, or what `kept` knew.
    /// Another folder or other search results: what was read of the items before goes, and the names the filter
    /// folded with it.
    private func startDetailsOver(keeping kept: PathReadCache<EntryMetadata>? = nil) {
        cancelAllViewportMetadata()
        durableMetadataPaths.removeAll()
        pendingStatusUpdate = false
        details.startOver(keeping: kept)
        metadataQueue = []
        queuedAdded = [:]
        foldedNames.removeAll()
    }

    func setActivelyScrolling(_ scrolling: Bool) {
        guard isActivelyScrolling != scrolling else { return }
        isActivelyScrolling = scrolling
        if !scrolling {
            if pendingStatusUpdate {
                pendingStatusUpdate = false
                updateStatus()
            }
            onScrollIdle?()
        }
    }

    private func cancelAllViewportMetadata() {
        let flights = viewportMetadataFlights
        viewportMetadataFlights = []
        for flight in flights {
            flight.task.cancel()
            details.cancel(flight.paths, from: flight.generation)
            // A read asked for to stay (`durableMetadataPaths`) that waited on this one is asked for anew, not kept.
            durableMetadataPaths.subtract(flight.pathSet)
        }
    }

    private func cancelAllViewportTags() {
        let flights = viewportTagFlights
        viewportTagFlights = []
        for flight in flights {
            flight.task.cancel()
            tags.cancel(flight.paths, from: flight.generation)
        }
    }

    /// Cancels only viewport metadata flights that no longer overlap `wantedViewport` and carry no durable or
    /// changed-during-read demand, keeping useful overlapping reads alive without duplicating I/O.
    private func cancelDisjointViewportMetadata(keeping wantedViewport: Set<DiskPath>) {
        var kept: [ViewportFlight] = []
        for flight in viewportMetadataFlights {
            let stillNeeded =
                !flight.pathSet.isDisjoint(with: wantedViewport)
                || !flight.pathSet.isDisjoint(with: durableMetadataPaths)
                || flight.pathSet.contains { details.hasChangedDuringRead($0) }
            if stillNeeded {
                kept.append(flight)
            } else {
                flight.task.cancel()
                details.cancel(flight.paths, from: flight.generation)
            }
        }
        viewportMetadataFlights = kept
    }

    /// Cancels only viewport tag flights that no longer overlap `wantedViewport` and carry no durable, awaited, or
    /// changed-during-read demand.
    private func cancelDisjointViewportTags(keeping wantedViewport: Set<DiskPath>) {
        var kept: [ViewportFlight] = []
        for flight in viewportTagFlights {
            let stillNeeded =
                !flight.pathSet.isDisjoint(with: wantedViewport)
                || !flight.pathSet.isDisjoint(with: durableTagPaths)
                || !flight.pathSet.isDisjoint(with: tagNamesAwaited)
                || flight.pathSet.contains { tags.hasChangedDuringRead($0) }
            if stillNeeded {
                kept.append(flight)
            } else {
                flight.task.cancel()
                tags.cancel(flight.paths, from: flight.generation)
            }
        }
        viewportTagFlights = kept
    }

    func requestViewportMetadata(for entries: [DirectoryEntry]) {
        let viewportKeys = Set(entries.map { DiskPath($0.path) })
        cancelDisjointViewportMetadata(keeping: viewportKeys)
        let paths = entries.map(\.path)
        let wanted = details.begin(paths)
        guard !wanted.isEmpty else { return }
        let listKey = listKey
        let generation = details.generation
        var listedAdded: [DiskPath: Int64?] = [:]
        var listedKinds: [DiskPath: BrowseyFileSystem.EntryKind] = [:]
        if searchDisplay == nil {
            let wantedSet = Set(wanted.map(DiskPath.init))
            for entry in entries {
                let key = DiskPath(entry.path)
                guard wantedSet.contains(key) else { continue }
                listedAdded.updateValue(entry.addedMs, forKey: key)
                listedKinds[key] = entry.kind
            }
        }
        // Search results and Trash span multiple folders: launch one independent task per folder so each folder
        // publishes as soon as it finishes without waiting on a slow sibling folder.
        var byFolder: [DiskPath: [String]] = [:]
        var order: [DiskPath] = []
        for path in wanted {
            let parent = DiskPath(path).parent
            if byFolder[parent] == nil { order.append(parent) }
            byFolder[parent, default: []].append(path)
        }
        for parent in order {
            let folderPaths = byFolder[parent] ?? []
            guard !folderPaths.isEmpty else { continue }
            let folderKeys = Set(folderPaths.map(DiskPath.init))
            var folderAdded: [DiskPath: Int64?] = [:]
            var folderKinds: [DiskPath: BrowseyFileSystem.EntryKind] = [:]
            if searchDisplay == nil {
                for key in folderKeys {
                    if let added = listedAdded[key] { folderAdded.updateValue(added, forKey: key) }
                    if let kind = listedKinds[key] { folderKinds[key] = kind }
                }
            }
            let capturedAdded = folderAdded
            let capturedKinds = folderKinds
            viewportMetadataID += 1
            let id = viewportMetadataID
            let task = Task { @MainActor [weak self] in
                guard let self, !Task.isCancelled else { return }
                let items = await self.loaders.metadata(parent.string, folderPaths, capturedAdded, capturedKinds)
                guard !Task.isCancelled, let index = self.viewportMetadataFlights.firstIndex(where: { $0.id == id })
                else { return }
                self.viewportMetadataFlights.remove(at: index)
                self.applyMetadataResults(items, for: folderPaths, listKey: listKey, generation: generation)
            }
            viewportMetadataFlights.append(
                ViewportFlight(
                    id: id, task: task, paths: folderPaths, pathSet: folderKeys, generation: generation))
        }
    }

    private func applyMetadataResults(
        _ items: [EntryMetadata], for paths: [String], listKey: String, generation: Int
    ) {
        let belongs = NameKeys.Exact(listKey) == NameKeys.Exact(self.listKey)
        let answers = Dictionary(items.map { (DiskPath($0.path), $0) }) { $1 }
        let known = paths.filter { self.details[$0] != nil }
        guard let readAgain = self.details.finish(paths, from: generation, answers: belongs ? answers : nil) else {
            return
        }
        let readAgainKeys = Set(readAgain.map(DiskPath.init))
        for path in paths {
            let key = DiskPath(path)
            if !readAgainKeys.contains(key) { durableMetadataPaths.remove(key) }
        }
        guard belongs else { return }
        var changed = Set(answers.keys)
        for path in known where self.details[path] == nil { changed.insert(DiskPath(path)) }
        if !changed.isEmpty { self.pane?.repaint(paths: changed) }
        // Metadata completions only affect the status bar when items are selected (selection size totals); coalesce
        // status recomputation while scrolling so large selections do not scan on every arriving viewport batch.
        if !selection.isEmpty {
            if isActivelyScrolling {
                pendingStatusUpdate = true
            } else {
                self.updateStatus()
            }
        }
        if !readAgain.isEmpty { self.requestMetadata(for: readAgain) }
    }

    func requestMetadata(for entries: [DirectoryEntry]) {
        // Search results came from no folder read, and are asked for their own date.
        if searchDisplay == nil {
            for entry in entries { queuedAdded[DiskPath(entry.path)] = (entry.addedMs, entry.kind) }
        }
        requestMetadata(for: entries.map(\.path))
    }

    func requestMetadata(for paths: [String]) {
        metadataQueue += details.begin(paths)
        // Protect only paths that are actually in flight (newly begun or joining an active viewport flight), so cache
        // hits and unanswered paths never retain stale durable flags.
        for path in paths {
            let key = DiskPath(path)
            if details.reading.contains(key) { durableMetadataPaths.insert(key) }
        }
        guard !metadataQueue.isEmpty, !metadataFlushQueued else { return }
        metadataFlushQueued = true
        Task { @MainActor [weak self] in self?.flushMetadata() }
    }

    private func flushMetadata() {
        metadataFlushQueued = false
        let batch = metadataQueue
        metadataQueue = []
        guard !batch.isEmpty else { return }
        // Search results are spread over many folders, and the Trash over the disks: one batch per folder, each shown
        // as it comes, so a slow folder keeps only its own rows waiting.
        var byFolder: [DiskPath: [String]] = [:]
        var order: [DiskPath] = []
        for path in batch {
            let parent = DiskPath(path).parent
            if byFolder[parent] == nil { order.append(parent) }
            byFolder[parent, default: []].append(path)
        }
        for parent in order { readMetadata(in: parent.string, byFolder[parent] ?? []) }
    }

    private func readMetadata(in folder: String, _ paths: [String]) {
        let listKey = listKey
        let generation = details.generation
        // A folder's rows have their Date Added from the folder read, the one the folder is sorted by, and their kind,
        // so no folder is asked again whether it is a package; search results came from no folder read.
        var listedAdded: [DiskPath: Int64?] = [:]
        var listedKinds: [DiskPath: BrowseyFileSystem.EntryKind] = [:]
        if searchDisplay == nil {
            // A row asked for by its path alone (read again after it changed) is found among the folder's rows.
            for path in paths {
                let key = DiskPath(path)
                if let queued = queuedAdded.removeValue(forKey: key) {
                    listedAdded.updateValue(queued.addedMs, forKey: key)
                    listedKinds[key] = queued.kind
                } else if let row = listedIndex(of: key).map({ listed[$0] }) {
                    listedAdded.updateValue(row.addedMs, forKey: key)
                    listedKinds[key] = row.kind
                }
            }
        }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let items = await self.loaders.metadata(folder, paths, listedAdded, listedKinds)
            self.applyMetadataResults(items, for: paths, listKey: listKey, generation: generation)
        }
    }

    // MARK: Finder tags

    /// What is listed: the search results shown, or the folder. An answer read for another list doesn't count.
    private var listKey: String { searchDisplay?.viewKey ?? folderPath }

    /// What was read for the item on screen, unless it changed since and its listing read it again; then what the
    /// listing read, which an item with a colored tag has from its first frame.
    func tagColors(for entry: DirectoryEntry) -> [FinderTagColor] {
        if let read = tags.current(entry.path) { return FinderTags.colors(of: read) }
        return entry.tagColors ?? tags[entry.path].map(FinderTags.colors(of:)) ?? []
    }

    /// The tags of the item listed at `path` as the pane knows them now, colors and names, as `tagColors(for:)` says;
    /// nil for an item it doesn't list.
    func tagsNow(at path: String) -> (colors: [FinderTagColor], names: [String])? {
        guard let entry = listedEntry(at: path) else { return nil }
        if let read = tags.current(entry.path) { return (FinderTags.colors(of: read), read.map(\.name)) }
        let read = tags[entry.path]
        return (
            entry.tagColors ?? read.map(FinderTags.colors(of:)) ?? [], entry.tagNames ?? read?.map(\.name) ?? []
        )
    }

    /// When the item was taken, for the List's column: a picture's or a movie's own date, and none for anything else or
    /// a file without the date, never a date the file system keeps.
    func dateTaken(of entry: DirectoryEntry) -> Date? {
        // A listing read for Date Taken in this time zone has every item's, none included; search results are no
        // listing's, and have theirs read as the column asks.
        if searchDisplay == nil, listingReads.dateTakenTimeZoneID == currentTimeZone().identifier {
            return entry.listedDateTakenAt
        }
        guard !entry.isDirectoryLike, DatesTaken.hasDateTaken(fileExtension: entry.fileExtension) else { return nil }
        guard PreviewFacts.kind(ofExtension: entry.fileExtension) == .picture else { return movieDateTaken(of: entry) }
        let key = DiskPath(entry.path)
        switch PreviewFactsCache.shared.known(key, factsStamp(of: entry, key: key)) {
        case .read(let facts): return facts?.dateTaken(in: currentTimeZone())
        case .forNow(let facts):
            // Its own date, if any, for now; read again once a new listing may have brought it down, as Previews reads
            // it, but once a listing, so the rows drawn again as dates come don't ask for it over and over.
            if datesTakenAskedThisListing.insert(key).inserted { askDateTaken(key, entry) }
            return facts?.dateTaken(in: currentTimeZone())
        case .unknown:
            datesTakenAskedThisListing.insert(key)
            askDateTaken(key, entry)
            return nil
        }
    }

    /// The pictures whose dates taken were asked for since the folder was last listed: one in iCloud only is asked for
    /// again only after the next listing.
    private var datesTakenAskedThisListing = Set<DiskPath>()

    /// The photos whose dates taken were asked for and aren't read yet, in the order they were asked (the rows on
    /// screen first): read off the main thread as one list, once the main loop turns, and their rows drawn again as
    /// they come. Forgotten with the folder (`forgetDatesTakenWanted`).
    private var datesTakenWanted: [DiskPath: PreviewFactsReading.Wanted] = [:]
    private var datesTakenOrder: [DiskPath] = []
    private var datesTakenFlushQueued = false
    private lazy var datesTaken: PreviewFactsReading = {
        let reading = PreviewFactsReading()
        reading.onRead = { [weak self] read in
            guard let self else { return }
            for item in read { self.datesTakenWanted[item.key] = nil }
            self.datesTakenOrder.removeAll { self.datesTakenWanted[$0] == nil }
            self.pane?.refresh(paths: Set(read.map(\.key)))
        }
        return reading
    }()

    /// A picture's facts as they are now, its sidecars' stamp with its own, as the Previews view keeps them: the one
    /// cache serves both.
    private func factsStamp(of entry: DirectoryEntry, key: DiskPath) -> PreviewFactsCache.Stamp {
        PreviewFactsCache.Stamp(entry, sidecars: sidecarFiles(for: key))
    }

    private func askDateTaken(_ key: DiskPath, _ entry: DirectoryEntry) {
        guard datesTakenWanted[key] == nil else { return }
        datesTakenWanted[key] = .init(entry, key: key, sidecars: sidecarFiles(for: key))
        datesTakenOrder.append(key)
        guard !datesTakenFlushQueued else { return }
        datesTakenFlushQueued = true
        Task { @MainActor [weak self] in
            guard let self else { return }
            self.datesTakenFlushQueued = false
            self.datesTaken.read(self.datesTakenOrder.compactMap { self.datesTakenWanted[$0] })
        }
    }

    /// Another folder: the dates asked for in the last one are no longer wanted, and their read stops.
    /// A movie's date taken, for the List's column: read off the main thread with the others asked for, kept for the
    /// time and size the file had when asked, and asked again when they differ (the file replaced) or by the next
    /// listing when it had none (a file in iCloud only may have come down since).
    private func movieDateTaken(of entry: DirectoryEntry) -> Date? {
        let key = DiskPath(entry.path)
        let stamp = MovieStamp(modifiedMs: entry.modifiedMs, sizeBytes: entry.sizeBytes)
        if let known = movieDatesTaken[key], known.stamp == stamp { return known.date }
        if movieDatesWanted.updateValue(stamp, forKey: key) != stamp { readMovieDatesSoon() }
        return nil
    }

    private struct MovieStamp: Equatable, Sendable {
        var modifiedMs: Int64?
        var sizeBytes: Int64?
    }

    private var movieDatesTaken: [DiskPath: (stamp: MovieStamp, date: Date?)] = [:]
    /// The movies asked for and not read yet, each with the time and size it had when asked.
    private var movieDatesWanted: [DiskPath: MovieStamp] = [:]
    /// The read under way, by its generation; its cancel stops it as the folder is left.
    private var movieDatesRead: (generation: Int, cancel: ReadCancel)?
    private var movieDatesGeneration = 0
    /// Movies said to have changed while the read under way asked for them: its answers for them may be from before,
    /// so they are kept wanted and read once more.
    private var movieDatesDoubted = Set<DiskPath>()

    /// The movies of `keys` may have changed though their time and size didn't: what was read of them goes, and a read
    /// of them under way is let answer for them no longer. `andUnstamped`: so are those read with no time of their own
    /// (a link's, whose size, when an order by size gives one, is what it leads to's).
    private func doubtMovieDates(_ keys: Set<DiskPath>, andUnstamped: Bool = false) {
        movieDatesTaken = movieDatesTaken.filter { key, kept in
            kept.date != nil && !keys.contains(key) && !(andUnstamped && kept.stamp.modifiedMs == nil)
        }
        guard movieDatesRead != nil else { return }
        for (key, stamp) in movieDatesWanted where keys.contains(key) || (andUnstamped && stamp.modifiedMs == nil) {
            movieDatesDoubted.insert(key)
        }
    }

    /// The movies asked for are read as one list once the main loop turns, and their rows drawn again; an answer is
    /// kept only for the file as it was when asked, and nothing holds the pane while the read runs.
    private func readMovieDatesSoon() {
        guard movieDatesRead == nil else { return }
        movieDatesGeneration &+= 1
        let generation = movieDatesGeneration
        let cancel = ReadCancel()
        movieDatesRead = (generation, cancel)
        let zone = currentTimeZone()
        Task { @MainActor [weak self] in
            await Task.yield()
            guard let asked = self?.movieDatesAsked(generation: generation, cancel: cancel) else { return }
            let paths = asked.map(\.0.string)
            let read = await BlockingWork.runUnlessCancelled(qos: .utility) {
                DatesTaken.readMillisecondsIfNotCancelled(paths, timeZone: zone, qos: .utility, cancel: cancel)
            }
            guard let self, self.movieDatesRead?.generation == generation else { return }
            self.movieDatesRead = nil
            guard !cancel.isCancelled, let values = read ?? nil else { return }
            let doubted = self.movieDatesDoubted
            self.movieDatesDoubted.removeAll()
            for ((key, stamp), ms) in zip(asked, values) where self.movieDatesWanted[key] == stamp {
                guard !doubted.contains(key) else { continue }
                self.movieDatesWanted[key] = nil
                self.movieDatesTaken[key] = (
                    stamp, DateFilter.plausible(ms).map { Date(timeIntervalSince1970: Double($0) / 1000) }
                )
            }
            self.pane?.refresh(paths: Set(asked.map(\.0)))
            if !self.movieDatesWanted.isEmpty { self.readMovieDatesSoon() }
        }
    }

    /// A listing read for Date Taken in a zone no longer this Mac's (the zone changed while it was read, on the way to
    /// another folder too) is read again, once for the folder and zone, so it can't stand nor be asked for over and
    /// over when the read can't be in this zone. A listing read in this zone, or with no Date Taken, ends that once:
    /// the same folder and zone asked for again later, after another change of zone, is read again too.
    private func readAgainIfReadInAnotherZone(_ folder: String, _ reads: ListingReads) {
        let zoneID = currentTimeZone().identifier
        guard let readIn = reads.dateTakenTimeZoneID, readIn != zoneID else {
            readAgainInZone = nil
            return
        }
        let asked = (DiskPath(folder), zoneID)
        guard readAgainInZone.map({ $0 != asked }) ?? true else { return }
        readAgainInZone = asked
        onListingReadInAnotherZone?(folder)
    }

    /// The folder and zone last read again for (`readAgainIfReadInAnotherZone`), while its listings still came in
    /// another zone.
    private var readAgainInZone: (DiskPath, String)?

    /// What the read of `generation` asks for, as it begins: nil, touching nothing, when it was stopped or replaced
    /// meanwhile (the doubts are the read under way's), or when nothing is wanted any longer.
    private func movieDatesAsked(generation: Int, cancel: ReadCancel) -> [(DiskPath, MovieStamp)]? {
        guard movieDatesRead?.generation == generation, !cancel.isCancelled else { return nil }
        movieDatesDoubted.removeAll()
        let asked = movieDatesWanted.map { ($0.key, $0.value) }
        guard !asked.isEmpty else {
            movieDatesRead = nil
            return nil
        }
        return asked
    }

    /// The movies' dates go, and their read stops: the folder left, or the time zone changed.
    private func forgetMovieDates() {
        movieDatesRead?.cancel.cancel()
        movieDatesRead = nil
        movieDatesTaken.removeAll()
        movieDatesWanted.removeAll()
        movieDatesDoubted.removeAll()
    }

    private func forgetDatesTakenWanted() {
        datesTakenAskedThisListing.removeAll()
        forgetMovieDates()
        guard !datesTakenWanted.isEmpty else { return }
        datesTakenWanted = [:]
        datesTakenOrder = []
        datesTaken.stop()
    }

    /// The item's tags, names and all, as a read of the rows on screen found them; nil until one has.
    func tags(for entry: DirectoryEntry) -> [FinderTag]? {
        tags.current(entry.path) ?? tags[entry.path]
    }

    /// Tags are read for the items on screen in every view, which draw them: reading them for a whole folder would
    /// cost a call per item for what is rarely there.
    func requestTags(for paths: [String]) {
        let wanted = tags.begin(paths)
        // Protect only paths that are actually in flight (newly begun or joining an active viewport flight), so cache
        // hits and unanswered paths never retain stale durable flags.
        for path in paths {
            let key = DiskPath(path)
            if tags.reading.contains(key) { durableTagPaths.insert(key) }
        }
        guard !wanted.isEmpty else { return }
        let listKey = listKey
        let generation = tags.generation
        Task { @MainActor [weak self] in
            guard let self else { return }
            let colors = await self.loaders.tags(wanted)
            self.applyTagResults(colors, for: wanted, listKey: listKey, generation: generation)
        }
    }

    func requestViewportTags(for paths: [String]) {
        let viewportKeys = Set(paths.map(DiskPath.init))
        cancelDisjointViewportTags(keeping: viewportKeys)
        let wanted = tags.begin(paths)
        guard !wanted.isEmpty else { return }
        let wantedKeys = Set(wanted.map(DiskPath.init))
        let listKey = listKey
        let generation = tags.generation
        viewportTagID += 1
        let id = viewportTagID
        let task = Task { @MainActor [weak self] in
            guard let self, !Task.isCancelled else { return }
            let colors = await self.loaders.tags(wanted)
            guard !Task.isCancelled, let index = self.viewportTagFlights.firstIndex(where: { $0.id == id }) else {
                return
            }
            self.viewportTagFlights.remove(at: index)
            self.applyTagResults(colors, for: wanted, listKey: listKey, generation: generation)
        }
        viewportTagFlights.append(
            ViewportFlight(id: id, task: task, paths: wanted, pathSet: wantedKeys, generation: generation))
    }

    private func applyTagResults(
        _ colors: [DiskPath: [FinderTag]], for wanted: [String], listKey: String, generation: Int
    ) {
        let belongs = NameKeys.Exact(listKey) == NameKeys.Exact(self.listKey)
        var changed = Set<DiskPath>()
        if belongs {
            for path in wanted {
                let key = DiskPath(path)
                let current = self.tags.current(path)
                let beforeTags = current ?? self.tags[path] ?? []
                let beforeColors: [FinderTagColor]
                if let current {
                    beforeColors = FinderTags.colors(of: current)
                } else if let listed = self.listedTagColors[key] {
                    beforeColors = listed
                } else {
                    beforeColors = FinderTags.colors(of: beforeTags)
                }
                let afterTags = colors[key] ?? []
                let afterColors = FinderTags.colors(of: afterTags)
                if beforeTags != afterTags || beforeColors != afterColors {
                    changed.insert(key)
                }
            }
        }
        guard let readAgain = self.tags.finish(wanted, from: generation, answers: belongs ? colors : nil) else {
            return
        }
        let readAgainKeys = Set(readAgain.map(DiskPath.init))
        for path in wanted {
            let key = DiskPath(path)
            if !readAgainKeys.contains(key) { durableTagPaths.remove(key) }
        }
        guard belongs else { return }
        // Keep `tagNamesAwaited` armed for paths that changed mid-read until the corrective reread settles.
        if readAgainKeys.isEmpty {
            self.tagsRead(colors)
        } else {
            self.tagsRead(colors.filter { !readAgainKeys.contains($0.key) })
        }
        if !changed.isEmpty {
            self.onTagRefresh?(changed)
            self.pane?.repaint(paths: changed)
        }
        self.onTagsRead?()
        if !readAgain.isEmpty { self.requestTags(for: readAgain) }
    }

    /// An Undo or Redo changed items in place (their tags, their permissions), perhaps through a link to them or by
    /// another of their names: the tags of every item read so far, which are those near the rows on screen, are read
    /// again. Search results aren't watched, and a folder read again marks no tags as changed.
    func readTagsAgain() {
        let known = tags.values.keys.map(\.string)
        tags.markChanged(nil)
        if !known.isEmpty { requestTags(for: known) }
        // The Info panel reads the tags of what it shows itself, whatever the rows read.
        onTagsChanged?()
    }

    /// This window changed the items' tags: they are read again now, before the change on disk is heard of, and the
    /// bar's filters take them as they come, so a disk that sends no word of the change still filters the list again.
    func tagsChanged(_ paths: [String]) {
        tags.markChanged(paths)
        tagNamesAwaited.formUnion(paths.map(DiskPath.init))
        requestTags(for: paths)
        onTagsChanged?()
    }

    /// Items whose tags this window changed, awaited from their read.
    private var tagNamesAwaited = Set<DiskPath>()
    /// The tags read of items this window changed since the folder was last listed, which the bar's filters take
    /// over the listing's; the next listing has them, and this starts over.
    private var tagNamesChangedHere: [DiskPath: [String]] = [:]

    /// A read of tags came: those of items this window changed are the filters' now, and a list filtered by tags is
    /// filtered again.
    private func tagsRead(_ answers: [DiskPath: [FinderTag]]) {
        guard !tagNamesAwaited.isEmpty else { return }
        var any = false
        for (key, found) in answers where tagNamesAwaited.remove(key) != nil {
            tagNamesChangedHere[key] = found.map(\.name)
            any = true
        }
        guard any, searchDisplay == nil, !paneFilters.chosenIDs(.tags).isEmpty else { return }
        // What its new tags hide leaves the selection, so no key acts on an item out of sight (Tags…, the colors).
        filterChanged(.keptWhereShown(previousPaths: entryPaths))
    }

    // MARK: Folder sizes

    private func folderSizesChanged() {
        folderSizesVersion &+= 1
        barScaleCache = nil
        if sortBy == .size || (groupBy == .size && searchDisplay == nil), !listed.isEmpty {
            // The list is ordered, and grouped, again as each folder size arrives.
            let keysBefore = entryKeys
            let groupsBefore = groups
            let versionBefore = keysVersion
            reorder(keepingKeysIfSameAs: keysBefore, groupsBefore: groupsBefore)
            if keysVersion != versionBefore {
                reloadPane(scrollToTop: false)
                pane?.syncSelection()
                updateStatus()
                return
            }
            pane?.adoptEntries()
        }
        pane?.refresh(paths: nil)
        updateStatus()
    }

    // MARK: Status

    /// "240 items", "3 of 240 items" while the typed name or the bar's filters hide some, "2 of 240 selected", then
    /// what stands in the size's place: the size, Calculate size, or Stop while it is measured. Search results have
    /// the same place for their selection's size, with no Calculate size.
    func updateStatus() {
        pendingStatusUpdate = false
        var line: PathBarRowView.StatusLine
        let selectedStatus = selection.isEmpty ? nil : cachedOrComputeSelectionStatus()
        let selectedItems = PathBarRowView.StatusSizeOf.items(selectedStatus?.items ?? [])
        if let searchDisplay {
            line = .init(
                text: StatusSummary.search(
                    isSearching: searchDisplay.isRunning, shown: entries.count, totalCount: listed.count,
                    selectedCount: selection.paths.count, itemsRead: searchDisplay.itemsRead,
                    withSidecars: sidecarPicturesShown),
                size: selectedStatus.flatMap { StatusSummary.selectionSlot($0.size, offersCalculate: false) },
                sizeOf: selectedItems)
        } else {
            let text = StatusSummary.content(
                itemCount: listed.count,
                shownCount: filter.isEmpty && !paneFilters.isFiltering ? nil : entries.count,
                selectedCount: selection.paths.count, withSidecars: sidecarPicturesShown,
                readingRatings: readingRatings, readingDates: readingDates)
            if selection.isEmpty {
                let size = statusFolderPath.flatMap {
                    StatusSummary.folderSlot(
                        folderSizes.entryNow($0), offersCalculate: !VolumePaths.isVolumeRootPath($0))
                }
                line = .init(
                    text: text, size: size, calculateTooltip: "Calculate the Size of This Folder",
                    sizeOf: .folder(DiskPath(folderPath)))
            } else if let summary = selectedStatus?.size {
                var size = StatusSummary.selectionSlot(
                    summary, offersCalculate: !summary.folderPaths.contains(where: VolumePaths.isVolumeRootPath))
                // Why a selected folder couldn't be measured, which the selection's sum doesn't keep.
                if case .calculate? = size {
                    let failure = summary.folderPaths.lazy.compactMap { [folderSizes] path -> String? in
                        if case .error(let message) = folderSizes.entryNow(path) { return message }
                        return nil
                    }.first
                    size = .calculate(failure: failure)
                }
                line = .init(
                    text: text, size: size,
                    calculateTooltip: summary.folderPaths.count == 1
                        ? "Calculate the Size of the Selected Folder" : "Calculate the Size of the Selected Folders",
                    sizeOf: selectedItems)
            } else {
                line = .init(text: text, size: nil, sizeOf: selectedItems)
            }
        }
        if let space = availableSpacePath {
            availableSpace.watch(self, path: space) { [weak self] in self?.updateStatus() }
            line.available = availableSpace.bytes(for: space).map { "\(SizeText.size($0)) available" }
        } else {
            availableSpace.unwatch(self)
        }
        shell.pathBarRow.statusLine = line
        // The status bar's options offer the choice of how sidecars show, sidecars or not, for a folder and for search
        // results, each its own, as the toolbar's view menu does.
        shell.pathBarRow.sidecarMode = sidecarModeShown
        shell.pathBarRow.needsLayout = true
        onDetailsChanged?()
    }

    /// The folder on screen, when its size is the status bar's with nothing selected: not one that couldn't be read,
    /// of which nothing is known, and not a Trash that also lists what is on other disks, which a folder's size says
    /// nothing of.
    var statusFolderPath: String? {
        guard !folderPath.isEmpty else { return nil }
        if case .failed = settled { return nil }
        let folder = DiskPath(folderPath)
        let listsOtherFolders =
            Paths.isTrashFolder(folderPath, homePath: loaders.homePath)
            && listed.contains { DiskPath($0.path).parent != folder }
        return listsOtherFolders ? nil : folderPath
    }

    /// Whose room left on the disk the status bar says: a disk that is the one item selected; else, with Show available
    /// space in every folder, the folder on screen's, or without it only a disk's top folder with nothing selected.
    /// None over search results, or in a Trash that also lists what is on other disks.
    private var availableSpacePath: String? {
        guard searchDisplay == nil else { return nil }
        if selection.paths.count == 1, let one = selectedEntries.first, VolumePaths.isVolumeRootPath(one.path) {
            return one.path
        }
        guard let folder = statusFolderPath else { return nil }
        if showsAvailableSpace { return folder }
        return selection.isEmpty && VolumePaths.isVolumeRootPath(folder) ? folder : nil
    }

    /// The selected paths set and their summed size, reused while the selection's items, listing, metadata and
    /// folder sizes are unchanged (for example when only the lead moves in the Viewer view).
    private func cachedOrComputeSelectionStatus() -> (items: Set<DiskPath>, size: SelectionSize) {
        if let cached = cachedSelectionStatus,
            cached.itemsVersion == selectionItemsVersion, cached.listedVersion == listedVersion,
            cached.detailsVersion == detailsVersion, cached.folderSizesVersion == folderSizesVersion
        {
            return (cached.items, cached.size)
        }
        let items = Set(selection.paths.map(DiskPath.init))
        let size = selectionSize()
        // Record `detailsVersion` after `selectionSize()` because requesting unread metadata mutates `details`.
        cachedSelectionStatus = (selectionItemsVersion, listedVersion, detailsVersion, folderSizesVersion, items, size)
        return (items, size)
    }

    /// The selection's size: known once every item's is. Only the List reads the details of what is on screen: a
    /// selected file whose size no read gave yet, in another view or off screen, is read for the status text.
    private func selectionSize() -> SelectionSize {
        let selected = selectedEntries
        let items = selected.map { SelectionItem(path: $0.path, isFolderSizeEligible: $0.isFolderSizeEligible) }
        var unread: [String] = []
        let summary = SelectionSizing.summarize(
            items,
            fileSizeAt: { [weak self] index, item in
                guard let self else { return nil }
                // As it is now, so a view with no rows on screen to read it again (the Viewer view) says the size of a
                // file changed since it was read; read again where the listing has no size. One lookup an item: most
                // of a large selection was never read.
                let listed = selected[index].sizeBytes
                let now = self.detailsNow(at: DiskPath(item.path))
                let size = now.value(\.sizeBytes, listed: listed)
                if size == nil || (now.changed && listed == nil) { unread.append(item.path) }
                return size
            },
            folderSize: { [folderSizes] in folderSizes.entryNow($0) })
        if !unread.isEmpty { requestMetadata(for: unread) }
        return summary
    }

    /// What the status bar's size place asks of the folders it sums: the folder on screen with nothing selected, else
    /// the selected folders. Calculate size measures those not measured; the refresh button measures them all again.
    /// A disk's top folder, or a selection with a disk in it, is never measured from here (a walk of the whole disk),
    /// as the bar offers no Calculate size or refresh for it; a measurement of it under way can be stopped.
    func askStatusSize(_ ask: WindowFolderSizes.Ask) {
        let paths =
            selection.isEmpty
            ? statusFolderPath.map { [$0] } ?? [] : selectedEntries.filter(\.isFolderSizeEligible).map(\.path)
        if ask != .stop, paths.contains(where: VolumePaths.isVolumeRootPath) { return }
        folderSizes.ask(ask, of: paths)
    }
}

// MARK: Sidecars

extension ContentPaneController {
    /// Whether the pane folds sidecars into their pictures now: View ▸ Sidecar Files says so, for a folder or for search
    /// results, each with its own choice, and the pane shows the Previews view; or the Viewer view's own choice, while it
    /// shows. The other views are about files, and show every sidecar as one, whatever the pane's choice.
    var foldsSidecars: Bool { foldsInView }

    /// The view on screen is a preview view or the Viewer view, the only ones that fold, and its own choice is to fold.
    private var foldsInView: Bool {
        if mode == .viewer { return columnState.viewerSidecars == .fold }
        return mode.previewsLayout.map { columnState.previewSidecars[$0] == .fold } ?? false
    }

    /// How the view on screen shows sidecars: the preview view's own, or the Viewer view's.
    var sidecarModeShown: SidecarMode {
        mode == .viewer ? columnState.viewerSidecars : columnState.previewSidecars[shownLayout]
    }

    /// The folder's items as the pane shows them: without their sidecars while it folds them, but for those kept shown.
    fileprivate var foldedListing: [DirectoryEntry] {
        guard foldsInView, !sidecars.isEmpty else { return listedWhole }
        guard !sidecarsKeptShown.isEmpty else { return sidecars.folded }
        return listedWhole.filter { !foldedAway($0.path, fileExtension: $0.fileExtension) }
    }

    /// Whether the item at `path` is a sidecar folded into a picture shown, and not one kept shown.
    fileprivate func foldedAway(_ path: String, fileExtension: String) -> Bool {
        guard SidecarIndex.extensions.contains(fileExtension) else { return false }
        let key = DiskPath(path)
        return sidecars.foldsAway(key) && !sidecarsKeptShown.contains(key)
    }

    /// The sidecars kept shown, decided again where folding may have come or gone: one rule for every way it does, the
    /// view switched (`setMode`, `viewChanged`), View ▸ Sidecar Files and the status bar (`sidecarModeChanged`), and the
    /// options the window gives, a folder's view, a tab view, Folder View Options (`setColumns`). Where the view folds,
    /// the sidecars selected alone are kept, so folding never makes the selection give way to the item beside it;
    /// where it shows them as files, none is. A view switched also lets go of those no longer selected; other options
    /// changed keep them as they are. Returns whether the items shown are to be taken again.
    private func keepSidecarsShown(foldedBefore: Bool, viewChanged: Bool) -> Bool {
        let keptBefore = sidecarsKeptShown
        if viewChanged || foldsSidecars != foldedBefore {
            sidecarsKeptShown = foldsSidecars ? loneSidecarsSelected : []
        }
        return (foldsSidecars != foldedBefore || sidecarsKeptShown != keptBefore) && canRefold
    }

    /// The sidecars selected without any of their pictures: kept shown as the pane comes into a view that folds them,
    /// so what is selected stays selected rather than giving way to the item beside it.
    fileprivate var loneSidecarsSelected: Set<DiskPath> {
        guard !sidecars.isEmpty else { return [] }
        let selectedSidecars = selection.paths.compactMap { path -> DiskPath? in
            let key = DiskPath(path)
            return sidecars.foldsAway(key) ? key : nil
        }
        guard !selectedSidecars.isEmpty else { return [] }
        let selected = Set(selection.paths.lazy.map(DiskPath.init))
        return Set(selectedSidecars.filter { sidecars.picturesOf[$0]?.contains(where: selected.contains) == false })
    }

    /// A folder's listing, read, with sidecars in it: what shows can be taken again from it with or without them.
    private var canRefold: Bool {
        !sidecars.isEmpty && (searchDisplay != nil || (!folderPath.isEmpty && loadState == .loaded))
    }

    /// The mark on a picture whose sidecars are folded into it: the first one's extension in capitals ("XMP"); nil for
    /// any other item, and while sidecars show as files.
    /// How many of the pictures shown have sidecars, for the status bar: the whole folder's count unless a filter shows
    /// fewer than it lists, when those shown are counted.
    private var sidecarPicturesShown: Int {
        guard foldsSidecars, !sidecars.byPicture.isEmpty else { return 0 }
        guard entries.count != listed.count else { return sidecars.pictureCount }
        return entries.reduce(0) { $0 + (sidecars.byPicture[DiskPath($1.path)] == nil ? 0 : 1) }
    }

    func sidecarFiles(for key: DiskPath) -> [DirectoryEntry] {
        sidecars.byName[key] ?? []
    }

    /// The sidecars the folder's listing pairs with the picture at `key`, as they are kept (no copy is made), for a
    /// look for them that would otherwise look beside it on disk (`XMPLookup`); nil where the listing can't say: search
    /// results, a picture the folder shown doesn't list, or a pairing that can't stand for the looks
    /// (`ListingSidecars.answersLookups`).
    func listedSidecars(of key: DiskPath) -> [DirectoryEntry]? {
        guard searchDisplay == nil, sidecars.answersLookups, key.parent == DiskPath(folderPath),
            listedIndex(of: key) != nil
        else { return nil }
        return sidecars.byName[key] ?? []
    }

    func sidecarMark(for key: DiskPath) -> String? {
        guard foldsSidecars, let first = sidecars.byPicture[key]?.first else { return nil }
        return SidecarNames.mark(first.name)
    }

    /// The sidecars a write on `paths` carries with them while the pane folds them (`ListingSidecars.carried`), in a
    /// folder or search results; none while it shows them as files.
    func sidecarsCarried(with paths: [String], onlyWhenAllGo: Bool) -> [DirectoryEntry] {
        guard foldsSidecars else { return [] }
        return sidecars.carried(with: paths, onlyWhenAllGo: onlyWhenAllGo)
    }

    /// The sidecars folded into the pictures among `paths`, each with every picture it belongs to
    /// (`ListingSidecars.sidecarsWithPictures`); none while they show as files.
    func sidecarsWithPictures(of paths: [String]) -> [(sidecar: DirectoryEntry, pictures: [DiskPath])] {
        guard foldsSidecars else { return [] }
        return sidecars.sidecarsWithPictures(of: paths)
    }

    /// View ▸ Sidecar Files or the status bar's toggle chose how the pane shows sidecars: in the Previews view and the
    /// Viewer view the folder's items are shown again with or without them, the selection and the scroll kept, and the
    /// pane keeps the choice, each view's its own.
    func sidecarModeChanged(_ mode: SidecarMode) {
        // The Viewer view's own: its strip folds them, or shows them, as the list would.
        if self.mode == .viewer {
            guard mode != columnState.viewerSidecars else { return }
            let foldedBefore = foldsSidecars
            columnState.viewerSidecars = mode
            if keepSidecarsShown(foldedBefore: foldedBefore, viewChanged: false) { refold() }
            if foldsSidecars { narrowSharedSidecars() }
            syncSizeSlider()
            onViewerSidecarsChanged?(mode)
            return
        }
        let layout = shownLayout
        guard mode != columnState.previewSidecars[layout] else { return }
        let foldedBefore = foldsSidecars
        columnState.previewSidecars[layout] = mode
        if keepSidecarsShown(foldedBefore: foldedBefore, viewChanged: false) { refold() }
        syncSizeSlider()
        onSidecarModeChanged?(layout, mode)
    }

    /// The shared sidecars of the folder or the results shown: one that names one of its pictures' extensions becomes
    /// that picture's alone, for its stars, its mark and the writes that carry it. What was read of each before narrows
    /// them at once (`sidecarsNamed`); the rest are read after they show, away from the main thread, each once while it
    /// is unchanged and once at a time (a search's next poll, or the folder read again, doesn't read again those being
    /// read), in the preview views and the Viewer view only, where the narrowing shows or what is carried follows it;
    /// nothing waits for them.
    private func narrowSharedSidecars() {
        let (known, unread, entries) = namesKnown()
        applyNarrowing(known)
        guard mode.isPreviews || mode == .viewer else { return }
        let toRead = unread.filter { !sidecarsReading.contains($0) }
        guard !toRead.isEmpty else { return }
        sidecarsReading.formUnion(toRead)
        let stamps = toRead.map { (path: $0, modified: entries[$0]?.modifiedMs, size: entries[$0]?.sizeBytes) }
        Task { [weak self] in
            if let wait = self?.sidecarsReadWaits { await wait() }
            // A sidecar in iCloud only says nothing for now, which isn't kept: downloaded, it keeps its time and size.
            let read = await BlockingWork.run(qos: .utility) {
                stamps.map { stamp in
                    let path = stamp.path.string
                    return (
                        stamp, XMPLookup.cachedSidecar(path)?.sidecarForExtension,
                        !QuickLookThumbnailRenderer.isInCloudOnly(path)
                    )
                }
            }
            guard let self else { return }
            // What was read is kept though the pairing changed meanwhile (the next poll of a search, another folder):
            // it isn't read again, and the pairing shown now is narrowed by what is known of it.
            for (stamp, ext, local) in read {
                self.sidecarsReading.remove(stamp.path)
                if local { self.sidecarsNamed[stamp.path] = (stamp.modified, stamp.size, ext) }
            }
            // A sidecar whose entry changed while it was read (the folder read again with it rewritten) was passed
            // over by that read's narrowing, as it was being read: it is read again now, as it is.
            let entries = self.namesKnown().entries
            let changed = read.contains { stamp, _, _ in
                entries[stamp.path].map { $0.modifiedMs != stamp.modified || $0.sizeBytes != stamp.size } ?? false
            }
            if changed { self.narrowSharedSidecars() } else { self.narrowByWhatIsKnown() }
        }
    }

    /// What is known of the shared sidecars of the pairing shown: the picture's extension each names, where it was read
    /// and hasn't changed since; those not read, or changed; and their entries.
    private func namesKnown() -> (known: [DiskPath: String], unread: [DiskPath], entries: [DiskPath: DirectoryEntry]) {
        let shared = sidecars.shared
        guard !shared.isEmpty else { return ([:], [], [:]) }
        var entries: [DiskPath: DirectoryEntry] = [:]
        let wanted = Set(shared)
        for sidecar in sidecars.byPicture.values.joined() where wanted.contains(DiskPath(sidecar.path)) {
            entries[DiskPath(sidecar.path)] = sidecar
        }
        var known: [DiskPath: String] = [:]
        var unread: [DiskPath] = []
        for sidecar in shared {
            let entry = entries[sidecar]
            // Read under the time and size it has now. One with neither (a link) holds until the folder is listed, or
            // the search run, again (`forgetUnstampedNames`).
            if let read = sidecarsNamed[sidecar], read.modified == entry?.modifiedMs, read.size == entry?.sizeBytes {
                if let ext = read.ext { known[sidecar] = ext }
            } else {
                unread.append(sidecar)
            }
        }
        return (known, unread, entries)
    }

    /// What was read of the sidecars with no time and size goes: nothing would tell it changed.
    private func forgetUnstampedNames() {
        guard sidecarsNamed.values.contains(where: { $0.modified == nil && $0.size == nil }) else { return }
        sidecarsNamed = sidecarsNamed.filter { $0.value.modified != nil || $0.value.size != nil }
    }

    /// The pairing shown narrowed by what is known of its shared sidecars, reading none.
    private func narrowByWhatIsKnown() {
        applyNarrowing(namesKnown().known)
    }

    /// The pairings narrowed by what `named` says each shared sidecar is for, the pictures that lost a sidecar losing
    /// its mark, and the status bar counting them again.
    private func applyNarrowing(_ named: [DiskPath: String]) {
        guard !named.isEmpty else { return }
        let before = sidecars
        sidecars = before.narrowed(named)
        let changed = Set(
            before.byPicture.keys.filter { before.byPicture[$0]?.count != sidecars.byPicture[$0]?.count })
        // Search results: a shared sidecar given to a picture out of sight (a companion) is an item again.
        if searchDisplay != nil, !changed.isEmpty {
            let refolded = sidecars.refolded(listedWhole)
            if refolded.folded.count != sidecars.folded.count {
                sidecars = refolded
                if foldsInView {
                    lastFiltered = nil
                    invalidateListedIndex()
                    listed = foldedListing
                    reorder()
                    selection = selection.sanitized(
                        entryCount: entryKeys.count, contains: { position(of: $0) != nil })
                    reloadPane(scrollToTop: false)
                    pane?.syncSelection()
                }
            } else {
                sidecars = refolded
            }
        }
        // Their facts were read with the sidecars they had: those no longer known for the sidecars they have now are
        // read again, the stars and details kept on screen meanwhile.
        if !changed.isEmpty { pane?.reloadRows(paths: changed) }
        updateStatus()
    }

    private func refold() {
        guard canRefold else { return }
        if let display = searchDisplay {
            // The results shown again with or without their sidecars, the selection kept where it is still shown; a
            // filter typed over them finds among them anew.
            lastFiltered = nil
            showSearch(display)
        } else {
            show(
                folder: folderPath, entries: listedWhole, sidecars: sidecars, selecting: nil, keepingScroll: true,
                changedPaths: [], reads: listingReads)
        }
        // The pictures that stayed put gain or lose their mark.
        pane?.refresh(paths: Set(sidecars.byPicture.keys))
    }
}
