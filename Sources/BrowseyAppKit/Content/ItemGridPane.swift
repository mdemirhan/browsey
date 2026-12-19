// The items on screen, the selection drawn from the shared model, the keys, the presses, drag-to-select, the rename
// field and the items brought into view
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// A group's header in a grid's scrolling content: which group, where, and whether it goes on with the group from the
/// column before (the Compact List's).
struct GroupHeaderPlace: Equatable {
    var group: Int
    var frame: NSRect
    var continued: Bool
}

/// An item view of the Icons or Compact List view.
@MainActor
protocol GridItemView: AnyObject {
    var path: DiskPath? { get }
    /// Whether a point (in the item's view) is on a part that takes clicks: the tile or the name of an icon, a list item.
    func takesClick(at point: NSPoint) -> Bool
    /// The size of the part that depends on the name, as drag-to-select measures it.
    var measuredSize: DragSelectionSize? { get }
    /// Takes back what the item asked for (its icon, its preview, the wait for one), keeping what it shows: the grid no
    /// longer shows it, and a request it left would be made all the same, ahead of those of the items on screen.
    func stopAsking()
    /// Whether it took its requests back and hasn't been shown since, to ask again as it shows.
    var stoppedAsking: Bool { get }
}

/// A view of the folder that lays its items out in a grid: Icons and Compact List. Subclasses place the items and draw
/// them; this keeps the rest.
class ItemGridPane: NSViewController, FolderPane, NSCollectionViewDataSource, NSCollectionViewDelegate, GridPlacement,
    LayoutNavigation, RevealScroller
{
    /// Weakly: the host (the content pane) holds this pane as its child.
    weak var host: (any ContentPaneHost)? {
        didSet {
            loadedKeysVersion = 0
            keyboard = host.map { ContentKeyboard(host: $0, navigation: self) }
            refreshLook()
        }
    }
    private(set) var keyboard: ContentKeyboard?

    let root = ItemGridRootView()
    private(set) lazy var scroll = makeScrollView()
    let collection = ItemGridView()
    let gridLayout = ItemGridLayout()
    /// The marquee box, in the collection's content so it scrolls with the items.
    let marquee = MarqueeBoxView()
    var renameField: InlineRenameField?
    /// The item being renamed, by its path as its row spells it.
    var renamingPath: DiskPath?
    var lastRefusalCount = 0

    var entries: [DirectoryEntry] = []
    /// Each entry's path as the disk spells it, as the host made them with the order: an item is found by its own,
    /// and told from another byte for byte, so two names that differ only in how an accent is encoded are two items.
    private(set) var keys: [DiskPath] = []
    /// The groups shown, while the items are grouped (View ▸ Group By).
    private(set) var groups: [ShownGroup] = []
    /// The headers on screen, one for each group whose header shows, made again as the view scrolls.
    private var headerViews: [GroupHeaderView] = []
    private var indexCache: [DiskPath: Int]?
    private var linearLookupCount = 0
    /// `host.keysVersion` as last loaded by `readEntries()`; 0 when unversioned or synthesized.
    private var loadedKeysVersion = 0
    var hasIndexCache: Bool { indexCache != nil }
    var indexByPath: [DiskPath: Int] {
        if let indexCache { return indexCache }
        var made: [DiskPath: Int] = [:]
        made.reserveCapacity(keys.count)
        for (index, key) in keys.enumerated() where made[key] == nil {
            made[key] = index
        }
        indexCache = made
        return made
    }

    /// Finds one item's index without building a full dictionary on the first couple of lookups for a listing,
    /// promoting to `indexByPath` once repeated lookups occur on the same stable listing.
    func index(of path: DiskPath) -> Int? {
        if let indexCache { return indexCache[path] }
        linearLookupCount += 1
        if linearLookupCount > 2 { return indexByPath[path] }
        return keys.firstIndex(of: path)
    }
    private var pathsCache: [DiskPath]?
    /// The entries' paths, in order, kept until the entries change: a drag-to-select reads them per mouse move.
    var entryPaths: [DiskPath] {
        if let pathsCache { return pathsCache }
        let made = entries.map(\.path)
        pathsCache = made
        return made
    }
    /// The paths selected, for drawing.
    private(set) var selectedPaths = Set<DiskPath>()
    /// Stands for this reading of the folder: previews are checked against their files once for each
    /// (`ThumbnailStore.load`). Follows the host's reading (`ContentPaneHost.readingGeneration`) wherever it is asked
    /// for, so a filter typed, changed or cleared checks no preview again, and an item made after the folder may have
    /// changed unseen (a tab come back) checks its own, however the list was drawn since. A host with no reading of
    /// its own makes one at every list drawn whole (`readEntries`).
    var listing: NSObject {
        if let reading = host?.readingGeneration, reading != listingReading {
            listingObject = NSObject()
            listingReading = reading
        }
        return listingObject
    }
    private var listingObject = NSObject()
    /// The host's reading `listingObject` stands for.
    private var listingReading: Int?
    /// The round of making the items: bumped as every item is made again (`collection.reloadData()`), so that those
    /// not made again in the round are the ones the collection no longer shows (`takeBackDroppedRequests`).
    private var itemRound = 0
    /// The round each item was last made in, weakly: an item the collection lets go of goes with it. Each item is its
    /// own key, by identity: the collection's items are all equal to one another (`isEqual`).
    private let itemRounds = NSMapTable<NSCollectionViewItem, NSNumber>(
        keyOptions: [.weakMemory, .objectPointerPersonality], valueOptions: .strongMemory)
    /// The items made and still kept, shown or not, for a test.
    var madeItems: [NSCollectionViewItem] { itemRounds.keyEnumerator().compactMap { $0 as? NSCollectionViewItem } }
    private var scrollObserver: (any NSObjectProtocol)?
    /// Lays the items out again when a scroller of the legacy style comes or goes, as the folder grows past the pane or
    /// the system's setting changes: the room it leaves decides how many a row holds, and the headers' width.
    private var visibleArea: VisibleAreaWatch?
    private var liveScrollObservers: [any NSObjectProtocol] = []
    private var inLiveScroll = false
    private var scrollIdleWork: DispatchWorkItem?
    private var visiblePathsWork: DispatchWorkItem?
    private var lastVisiblePathsRequestTime: TimeInterval = -.greatestFiniteMagnitude
    /// Leading-edge + periodic throttle interval for scroll-driven tag/metadata requests so tags stream continuously
    /// during trackpad momentum glides instead of waiting until scrolling stops completely.
    private static let scrollRequestThrottle: TimeInterval = 0.035

    var focusView: NSView { collection }
    private(set) var hasKeyboard = false

    // MARK: What a subclass says

    /// The view mode, for the keys.
    var navigationViewMode: ExplorerViewMode { .icons }
    var itemIdentifier: NSUserInterfaceItemIdentifier { NSUserInterfaceItemIdentifier("grid.item") }
    func makeItem() -> NSCollectionViewItem { NSCollectionViewItem() }
    func makeScrollView() -> ItemGridScrollView { ItemGridScrollView() }
    func configure(_ item: NSCollectionViewItem, entry: DirectoryEntry, index: Int) {}
    /// Draws the selection and focus of the item at a place in `entries` again.
    func refreshLook(of item: NSCollectionViewItem, at index: Int) {}
    /// A size or another metric changed: the items are placed again.
    func metricsChanged() -> Bool { false }
    var placedCount: Int { entries.count }
    func contentSize(viewport: NSSize) -> NSSize { .zero }
    func itemFrame(at index: Int, viewport: NSSize) -> NSRect { .zero }
    func items(in rect: NSRect, viewport: NSSize) -> Range<Int> { 0..<0 }
    func placesChange(from old: NSSize, to new: NSSize) -> Bool { old != new }
    /// Before the items are placed in a pane of this size: a grid that follows the pane's size (the Previews view's)
    /// is fitted to it.
    func fitGrid(to size: NSSize) {}
    /// The items the box touches; the box is in the collection's coordinates.
    func marqueeHits(box: DragSelectionBox, sizes: [DiskPath: DragSelectionSize]) -> [DragSelectionHit] { [] }
    /// The scroll offset that brings the item into view, or nil to leave it.
    func revealOffset(for index: Int) -> NSPoint? { nil }
    /// The rename field over an item, in the collection's coordinates, and its font and alignment.
    func renameFrame(at index: Int) -> NSRect { .zero }
    func renameFont() -> NSFont { NSFont.systemFont(ofSize: NSFont.systemFontSize) }
    var renameAlignment: NSTextAlignment { .left }
    /// Where the rename field goes and how it grows: it wraps a long name onto lines over the items under it, at most
    /// `renameMaxWidth` wide and inside what is in view, moved up over the item where it would go below it.
    func renamePlacement(at index: Int) -> RenamePlacement {
        let base = renameFrame(at: index)
        return RenamePlacement(
            base: base, growth: .wrap(maxWidth: renameMaxWidth(base: base), maxLines: SelectionLayout.Rename.maxLines),
            room: collection.visibleRect.insetBy(
                dx: CGFloat(SelectionLayout.Rename.roomMargin), dy: CGFloat(SelectionLayout.Rename.roomMargin)))
    }

    /// How wide the field may grow: the name's own place (the Compact List's column), unless a view gives it more.
    func renameMaxWidth(base: NSRect) -> CGFloat { base.width }
    /// The pane's width is about to change (the Icons view moves its items when the Info panel slides).
    func paneWidthWillChange() {}
    /// The items were placed again after a change of the pane's size.
    func didPlaceItems() {}
    /// Where each group's header goes in the scrolling content, before it stays at the edge as its group scrolls;
    /// none for a view that draws no headers (Previews).
    func headerFrames(viewport: NSSize) -> [NSRect] { [] }
    /// The headers in the scrolling content, in order: by default one for each group, at `headerFrames`. The Compact
    /// List has one for each column a group is in.
    func headerPlaces(viewport: NSSize) -> [GroupHeaderPlace] {
        headerFrames(viewport: viewport).enumerated().map { GroupHeaderPlace(group: $0, frame: $1, continued: false) }
    }
    /// Whether a header placed at `frame`, its group's items going on until `end`, shows in the view scrolled to
    /// `clip`: it meets the view, or is held at its top.
    func headerShows(_ frame: NSRect, until end: Double, in clip: NSRect) -> Bool {
        frame.minY < clip.maxY && CGFloat(end) > clip.minY
    }
    /// A header's place as the view is scrolled: at its own place, or held at the top while its group scrolls under it,
    /// until the next group's header pushes it away.
    func pinned(_ frame: NSRect, until end: Double, in clip: NSRect, header: GroupHeaderView) -> NSRect {
        header.leadingInset = 16
        var pinned = frame
        if frame.minY < clip.minY { pinned.origin.y = min(clip.minY, CGFloat(end) - frame.height) }
        return pinned
    }
    /// Where the scrolling content ends along its axis: what the last group's header is held until.
    var groupsEnd: Double { Double(collection.frame.height) }
    /// The lines of the groups, while the items are grouped (the Icons view's rows).
    var groupedLines: GroupedLines? { nil }
    /// The layout of the groups, while the items are grouped, for the arrow keys.
    var groupNavigation: (any GroupNavigation)? { groupedLines }
    var itemsPerLine: Int { 1 }
    var pageGeometry: (viewportSize: Double, lineExtent: Double) { (0, 1) }
    /// Where a page key goes in a view whose lines don't all hold as many items (Previews' rows); nil to go by
    /// `itemsPerLine`.
    func item(page size: SelectionNavigation.PageSize, from index: Int, forward: Bool) -> (
        index: Int, distance: Double
    )? { nil }
    /// What the items, their group headers and the pane's messages are drawn over: the pane's own background unless a
    /// view has another (the Previews view's grey or black).
    var itemsBackground: PictureBackground { .window }
    /// A pinch on the trackpad: whether the view took it (the Previews view's size follows it).
    func magnify(_ event: NSEvent) -> Bool { false }
    func isWhollyInView(index: Int) -> Bool { true }
    @discardableResult
    func scroll(by delta: Double) -> Bool { false }

    // MARK: View

    override func loadView() {
        root.pane = self
        collection.pane = self
        gridLayout.placement = self
        collection.collectionViewLayout = gridLayout
        collection.isSelectable = false
        collection.allowsMultipleSelection = false
        collection.backgroundColors = [.clear]
        collection.dataSource = self
        collection.delegate = self
        collection.focusRingType = .none
        registerForFileDrops()
        scroll.documentView = collection
        scroll.drawsBackground = false
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.contentView.postsBoundsChangedNotifications = true
        visibleArea = VisibleAreaWatch(scroll) { [weak self] in self?.root.needsLayout = true }
        let center = NotificationCenter.default
        scrollObserver = center.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scroll.contentView, queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                // The scrollers show while a pane scrolls, by the keyboard too.
                self?.scroll.flashScrollers()
                self?.scrolled()
            }
        }
        liveScrollObservers = [
            center.addObserver(forName: NSScrollView.willStartLiveScrollNotification, object: scroll, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.inLiveScroll = true
                    self.scrollIdleWork?.cancel()
                    self.scrollIdleWork = nil
                    self.host?.setActivelyScrolling(true)
                }
            },
            center.addObserver(forName: NSScrollView.didEndLiveScrollNotification, object: scroll, queue: .main) {
                [weak self] _ in
                MainActor.assumeIsolated {
                    guard let self else { return }
                    self.inLiveScroll = false
                    self.scheduleScrollIdle()
                }
            },
        ]
        root.addSubview(scroll)
        view = root
    }

    isolated deinit {
        scrollIdleWork?.cancel()
        visiblePathsWork?.cancel()
        if let scrollObserver { NotificationCenter.default.removeObserver(scrollObserver) }
        for observer in liveScrollObservers { NotificationCenter.default.removeObserver(observer) }
    }

    private var lastViewport = NSSize.zero
    private var itemsPlaced = false
    private var deferPlaceItemsInReveal = false
    private var suppressScrollNotifications = false

    /// The scroll view's frame: the pane under the room kept above the rows.
    private var scrollFrame: NSRect {
        let room = root.roomAboveRows
        return NSRect(x: 0, y: room, width: root.bounds.width, height: max(0, root.bounds.height - room))
    }

    @discardableResult
    private func syncScrollFrame() -> Bool {
        let frame = scrollFrame
        if scroll.frame != frame { scroll.frame = frame }
        let resized = lastViewport != viewport
        fitGrid(to: viewport)
        if placesChange(from: lastViewport, to: viewport) { gridLayout.invalidateLayout() }
        lastViewport = viewport
        return resized
    }

    func layoutPane() {
        // Taken before the pane's new size pushes the view back, as a wider pane holds more a row.
        let before = scroll.frame != scrollFrame ? revealBefore() : nil
        let resized = syncScrollFrame()
        if resized || !itemsPlaced {
            placeItems()
            if resized { keepInView(.layout, before: before) }
        }
        didPlaceItems()
        positionRenameField()
    }

    var viewport: NSSize { scroll.contentView.bounds.size }

    /// Sizes the collection to its content (every item's place, as the layout reckons it) and places the items on
    /// screen.
    func placeItems() {
        let size = gridLayout.collectionViewContentSize
        if collection.frame.size != size { collection.setFrameSize(size) }
        collection.layoutSubtreeIfNeeded()
        placeGroupHeaders()
        reportVisiblePaths()
        itemsPlaced = true
    }

    /// The headers that show, each at its place or held at the edge.
    func placeGroupHeaders() {
        let places = groups.isEmpty ? [] : headerPlaces(viewport: viewport)
        let clip = scroll.contentView.bounds
        guard let host, !places.isEmpty else {
            for header in headerViews { header.removeFromSuperview() }
            headerViews = []
            return
        }
        // Those that meet the view, and the one held at its edge.
        var shown: [(place: GroupHeaderPlace, end: Double)] = []
        for (number, place) in places.enumerated() {
            let end = number + 1 < places.count ? Double(places[number + 1].frame.minY) : groupsEnd
            if headerShows(place.frame, until: end, in: clip) { shown.append((place, end)) }
        }
        while headerViews.count < shown.count {
            let header = GroupHeaderView()
            collection.addSubview(header)
            headerViews.append(header)
        }
        while headerViews.count > shown.count { headerViews.removeLast().removeFromSuperview() }
        for (header, (place, end)) in zip(headerViews, shown) where groups.indices.contains(place.group) {
            header.configure(
                groups[place.group], style: .grid, theme: host.theme, over: itemsBackground,
                continued: place.continued)
            // Set only when it moved: setting a view's frame marks it to be drawn again.
            let frame = pinned(place.frame, until: end, in: clip, header: header)
            if header.frame != frame { header.frame = frame }
        }
        // Over the items that scroll under them: put back on top only when an item came above one (the view adds the
        // items it makes as it scrolls on top), not at every step of a scroll.
        if !headersAreOnTop {
            for header in headerViews { collection.addSubview(header, positioned: .above, relativeTo: nil) }
        }
    }

    /// Whether nothing but the headers, and the drag-to-select box, is above any header.
    private var headersAreOnTop: Bool {
        let subviews = collection.subviews
        guard let lowest = subviews.firstIndex(where: { $0 is GroupHeaderView }) else { return headerViews.isEmpty }
        return subviews[lowest...].allSatisfy { $0 is GroupHeaderView || $0 is MarqueeBoxView }
    }

    // MARK: Pane

    /// Takes the host's entries, and the keys it made for them.
    private func readEntries() {
        entries = host?.entries ?? []
        keys = host?.entryKeys ?? []
        // One for each entry, whatever the host is.
        let synthesized = keys.count != entries.count
        if synthesized { keys = entries.map { $0.path } }
        loadedKeysVersion = synthesized ? 0 : (host?.keysVersion ?? 0)
        groups = host?.groups ?? []
        indexCache = nil
        linearLookupCount = 0
        pathsCache = nil
        if host?.readingGeneration == nil { listingObject = NSObject() }
    }

    func adoptEntries() {
        guard let host, host.keysVersion != 0, host.keysVersion == loadedKeysVersion,
            host.entries.count == keys.count
        else { return }
        entries = host.entries
    }

    func reload(scrollToTop: Bool) {
        reload(scrollToTop: scrollToTop, before: scrollToTop ? nil : revealBefore())
    }

    /// `reload`, with the view as it was before the change (`revealBefore`), taken by a view that changes state of its
    /// own for the new entries before this (the Previews view) ahead of that.
    func reload(scrollToTop: Bool, before: RevealKeeper.Before?) {
        let originBefore = scroll.contentView.bounds.origin
        suppressScrollNotifications = true
        readEntries()
        _ = metricsChanged()
        // A view not laid out yet (its scroll view has no size) is given its frame by the layout pass: given it here,
        // before that pass, the Compact List's items were placed a fraction of a point off their places, between
        // pixels, their names blurred.
        let resized = scroll.frame.isEmpty ? false : syncScrollFrame()
        readSelection()
        itemRound &+= 1
        collection.reloadData()
        let size = gridLayout.collectionViewContentSize
        if collection.frame.size != size { collection.setFrameSize(size) }
        if scrollToTop {
            scroll.contentView.scroll(to: .zero)
            scroll.reflectScrolledClipView(scroll.contentView)
            revealKeeper.forget()
        } else {
            let clip = scroll.contentView.bounds
            let maxX = max(0, size.width - clip.width)
            let maxY = max(0, size.height - clip.height)
            if clip.origin.x > maxX || clip.origin.y > maxY {
                scroll.contentView.scroll(
                    to: NSPoint(x: min(maxX, max(0, clip.origin.x)), y: min(maxY, max(0, clip.origin.y))))
                scroll.reflectScrolledClipView(scroll.contentView)
            }
            deferPlaceItemsInReveal = true
            keepInView(resized ? .listAndLayout : .list, before: before)
            deferPlaceItemsInReveal = false
        }
        suppressScrollNotifications = false
        if scroll.contentView.bounds.origin != originBefore { renameField?.hideError() }
        lastVisiblePathsRequestTime = -.greatestFiniteMagnitude
        // Only what is on screen is made now: AppKit kept the larger area a scroll had prepared, and going back into a
        // folder after scrolling made 600 items where the screen showed 230. The clip view is already at its final
        // scroll offset so only one viewport of items is created.
        collection.prepareContent(in: scroll.contentView.bounds)
        placeItems()
        syncRename()
        takeBackDroppedRequests()
    }

    /// The items the last round of making didn't make again are no longer shown: what they asked for is taken back.
    /// AppKit keeps them, ready to show other items, still asking for what they showed: a filter narrowing the list a
    /// key at a time had the previews of every list typed through made, ahead of those of the list shown. An item kept
    /// ready off screen was made in this round, and keeps asking, ahead of need.
    private func takeBackDroppedRequests() {
        let round = itemRound
        for case let item as NSCollectionViewItem in itemRounds.keyEnumerator()
        where itemRounds.object(forKey: item)?.intValue != round {
            guard let item = item as? GridItemView, !item.stoppedAsking else { continue }
            item.stopAsking()
        }
    }

    /// Items put in and taken out of the one section there is while nothing is grouped.
    func apply(_ change: ListChange) -> Bool {
        apply(change, before: revealBefore())
    }

    /// `apply`, with the view as it was before the change, as `reload(scrollToTop:before:)` takes it.
    func apply(_ change: ListChange, before: RevealKeeper.Before) -> Bool {
        guard groups.isEmpty, host?.groups.isEmpty != false, let host,
            collection.numberOfItems(inSection: 0) == keys.count, host.entries.count == host.entryKeys.count,
            change.takes(keys, to: host.entryKeys)
        else { return false }
        // The same listing: the previews of the items that stay aren't checked against their files again; those of the
        // files that changed are (`filesChanged`). A host with a reading of its own says when it changed (`listing`).
        let sameListing = listingObject
        readEntries()
        listingObject = sameListing
        collection.performBatchUpdates {
            collection.deleteItems(at: Set(change.removed.map { IndexPath(item: $0, section: 0) }))
            collection.insertItems(at: Set(change.inserted.map { IndexPath(item: $0, section: 0) }))
        }
        placeItems()
        syncSelection()
        keepInView(.list, before: before)
        syncRename()
        return true
    }

    func reloadRows(paths: Set<DiskPath>) {
        _ = reloadSameOrderRows(paths: paths)
    }

    /// Reloads `paths`, returning resolved indices on the cold same-layout fast path so subclasses do not repeat
    /// linear lookups or allocate a second dictionary when `indexByPath` is already built.
    func reloadSameOrderRows(paths: Set<DiskPath>) -> [DiskPath: Int]? {
        if let host, host.keysVersion != 0 {
            if host.keysVersion == loadedKeysVersion, host.entries.count == keys.count {
                entries = host.entries
                let resolvedCold: [DiskPath: Int]?
                let indexPaths: Set<IndexPath>
                if indexCache == nil, paths.count <= 2 {
                    var found: [DiskPath: Int] = [:]
                    found.reserveCapacity(paths.count)
                    var targets = Set<IndexPath>()
                    for path in paths {
                        if let index = index(of: path) {
                            found[path] = index
                            targets.insert(IndexPath(item: index, section: 0))
                        }
                    }
                    resolvedCold = found
                    indexPaths = targets
                } else {
                    resolvedCold = nil
                    let lookup = indexByPath
                    indexPaths = Set(paths.compactMap { lookup[$0] }.map { IndexPath(item: $0, section: 0) })
                }
                collection.reloadItems(at: indexPaths)
                syncSelection()
                keepInView(.list)
                return resolvedCold
            }
            // Known version mismatch: membership, order or groups changed, so reconcile the full grid.
            reload(scrollToTop: false)
            return nil
        }
        readEntries()
        let lookup = indexByPath
        let indexPaths = Set(paths.compactMap { lookup[$0] }.map { IndexPath(item: $0, section: 0) })
        collection.reloadItems(at: indexPaths)
        syncSelection()
        keepInView(.list)
        return nil
    }

    /// Only the Icons and the Previews views draw previews.
    func filesChanged(paths: Set<DiskPath>?) {}

    func filesWillBeDrawnChanged(paths: Set<DiskPath>) {}

    /// Only the Icons view leaves kinds of file without previews.
    func previewKindsChanged() {}

    /// Only the Previews view draws a background behind its pictures.
    func pictureBackgroundChanged() {}

    /// Only the Previews view reads its previews further ahead as Settings → General says.
    func memoryForSpeedChanged() {}

    func refresh(paths: Set<DiskPath>?) {
        repaintVisible(paths: paths)
        reportVisiblePaths()
    }

    func repaint(paths: Set<DiskPath>) {
        repaintVisible(paths: paths)
    }

    func repaintVisible(paths: Set<DiskPath>?) {
        forEachVisibleIndex { item, index in
            if paths == nil || paths?.contains(self.keys[index]) == true { self.refreshLook(of: item, at: index) }
        }
    }

    func syncSelection() {
        keepInView(.ask)
        let before = selectedPaths
        readSelection()
        guard before != selectedPaths else { return }
        let changed = before.symmetricDifference(selectedPaths)
        forEachVisibleIndex { item, index in
            if changed.contains(self.keys[index]) { self.refreshLook(of: item, at: index) }
        }
    }

    private func readSelection() {
        selectedPaths = Set(host?.selection.paths ?? [])
    }

    func refreshLook() {
        marquee.apply(theme: host?.theme ?? AppearanceModel.shared.theme)
        renameField?.applyTheme(host?.theme ?? AppearanceModel.shared.theme)
        forEachVisibleIndex { item, index in self.refreshLook(of: item, at: index) }
    }

    /// The clipboard's marks changed: the items are drawn again.
    func clipboardMarksChanged() {
        refresh(paths: nil)
    }

    /// The icon size or the column width changed: the items are placed again, the view keeps its place
    /// (`scrollAnchor`), and the lead is kept in view if it was.
    func columnsChanged() {
        let leadWasInView = leadIsInView
        let restoreScroll = scrollAnchor()
        guard metricsChanged() else { return }
        itemRound &+= 1
        collection.reloadData()
        placeItems()
        restoreScroll?()
        keepInViewAfterStep(leadWasInView)
        syncRename()
        // Items the view scrolls away from as it goes back where it was take theirs back as they leave
        // (`didEndDisplaying`).
        takeBackDroppedRequests()
    }

    /// Before the items are placed again for another size: what puts the view back where it was on screen once they
    /// are, or nil to leave it.
    func scrollAnchor() -> (() -> Void)? { nil }

    /// Scrolls to `origin`, kept inside the content.
    func scrollClamped(to origin: NSPoint) {
        let clip = scroll.contentView
        let document = collection.frame.size
        let maxX = max(0, document.width - clip.bounds.width)
        let maxY = max(0, document.height - clip.bounds.height)
        clip.scroll(to: NSPoint(x: min(maxX, max(0, origin.x)), y: min(maxY, max(0, origin.y))))
        scroll.reflectScrolledClipView(clip)
    }

    func reveal(index: Int) {
        if !deferPlaceItemsInReveal { placeItems() }
        guard let offset = revealOffset(for: index) else { return }
        let clip = scroll.contentView
        guard abs(offset.x - clip.bounds.origin.x) > 1 || abs(offset.y - clip.bounds.origin.y) > 1 else { return }
        clip.scroll(to: offset)
        scroll.reflectScrolledClipView(clip)
    }

    /// Whether the view keeps the item being renamed in view, and brings back a refused name.
    var keepsRenameInView: Bool { true }

    private let revealKeeper = RevealKeeper()

    /// The item being renamed, or else the selection's lead, is kept in view as `RevealKeeper` says; `before`, the view
    /// as it was before a change that moves its places (`revealBefore`).
    func keepInView(_ change: RevealKeeper.Change, before: RevealKeeper.Before? = nil) {
        guard let host else { return }
        let ask = host.revealAsk(followingRename: keepsRenameInView)
        revealKeeper.keepInView(
            change, ask: ask, index: ask.path.flatMap { index(of: $0) }, before: before, scroller: self)
    }

    /// The view as it is now, taken before a change that moves its places: an item's place in Rows depends on the
    /// shapes before it, and a wider pane holding more a row pushes the view back.
    func revealBefore() -> RevealKeeper.Before {
        RevealKeeper.Before(scroll: scroll.contentView.bounds.origin, itemInView: leadIsInView)
    }

    /// Whether the item `keepInView` follows is in view now.
    var leadIsInView: Bool {
        guard let host, let path = host.revealAsk(followingRename: keepsRenameInView).path,
            let index = index(of: path)
        else { return false }
        return isInView(index: index)
    }

    /// `keepInView` after a size step, as `RevealKeeper.keepInViewAfterStep` says.
    func keepInViewAfterStep(_ wasInView: Bool) {
        guard let host else { return }
        let ask = host.revealAsk(followingRename: keepsRenameInView)
        revealKeeper.keepInViewAfterStep(
            wasInView: wasInView, ask: ask, index: ask.path.flatMap { index(of: $0) }, scroller: self)
    }

    /// Brings the item `keepInView` follows on screen, wherever the pane is scrolled to.
    func revealLead() {
        keepInViewAfterStep(true)
    }

    var scrollOrigin: NSPoint { scroll.contentView.bounds.origin }

    func isInView(index: Int) -> Bool { isWhollyInView(index: index) }

    func bringIntoView(index: Int) {
        guard viewport.width > 0, viewport.height > 0 else { return }
        reveal(index: index)
    }

    var scrollPosition: (top: Double, left: Double) {
        get {
            let origin = scroll.contentView.bounds.origin
            return (Double(origin.y), Double(origin.x))
        }
        set {
            placeItems()
            let clip = scroll.contentView
            let document = collection.frame.size
            let maxX = max(0, document.width - clip.bounds.width)
            let maxY = max(0, document.height - clip.bounds.height)
            clip.scroll(to: NSPoint(x: min(maxX, max(0, newValue.left)), y: min(maxY, max(0, newValue.top))))
            scroll.reflectScrolledClipView(clip)
        }
    }

    func keyboardChanged(_ has: Bool) {
        hasKeyboard = has
        forEachVisibleIndex { item, index in self.refreshLook(of: item, at: index) }
    }

    // MARK: Items

    var paneFocused: Bool { hasKeyboard }
    var windowActive: Bool { host?.windowIsActive ?? true }

    /// Whether the item with this key (one of `keys`) is selected.
    func isSelected(_ path: DiskPath) -> Bool { selectedPaths.contains(path) }

    func forEachVisibleItem(_ body: (NSCollectionViewItem, DirectoryEntry) -> Void) {
        forEachVisibleIndex { item, index in body(item, entries[index]) }
    }

    /// The items on screen, each with its place in `entries` and `keys`.
    func forEachVisibleIndex(_ body: (NSCollectionViewItem, Int) -> Void) {
        for indexPath in collection.indexPathsForVisibleItems() {
            guard entries.indices.contains(indexPath.item), let item = collection.item(at: indexPath) else { continue }
            body(item, indexPath.item)
        }
    }

    func visibleItem(at index: Int) -> NSCollectionViewItem? {
        collection.item(at: IndexPath(item: index, section: 0))
    }

    func collectionView(_ collectionView: NSCollectionView, numberOfItemsInSection section: Int) -> Int {
        entries.count
    }

    func collectionView(_ collectionView: NSCollectionView, itemForRepresentedObjectAt indexPath: IndexPath)
        -> NSCollectionViewItem
    {
        let item = collectionView.makeItem(withIdentifier: itemIdentifier, for: indexPath)
        if entries.indices.contains(indexPath.item) {
            configure(item, entry: entries[indexPath.item], index: indexPath.item)
        }
        itemRounds.setObject(NSNumber(value: itemRound), forKey: item)
        return item
    }

    /// An item scrolled away or taken out takes back what it asked for. The collection may give an item another place
    /// in the same pass: one it still shows keeps asking.
    func collectionView(
        _ collectionView: NSCollectionView, didEndDisplaying item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        guard collectionView.indexPath(for: item) == nil else {
            // Told while it still has a place, as AppKit may tell it before or after giving it one: looked at again once
            // the main loop turns, when it has its place or none, with the others told so in the same turn.
            leftWithAPlace.add(item)
            guard !leftCheckWaits else { return }
            leftCheckWaits = true
            DispatchQueue.main.async { [weak self] in
                MainActor.assumeIsolated { self?.checkThoseLeftWithAPlace() }
            }
            return
        }
        (item as? GridItemView)?.stopAsking()
    }

    /// The items told to have left while they still had a place, weakly, to look at once the main loop turns.
    private let leftWithAPlace = NSHashTable<NSCollectionViewItem>(options: [.weakMemory, .objectPointerPersonality])
    private var leftCheckWaits = false

    private func checkThoseLeftWithAPlace() {
        leftCheckWaits = false
        let items = leftWithAPlace.allObjects
        leftWithAPlace.removeAllObjects()
        for item in items where collection.indexPath(for: item) == nil { (item as? GridItemView)?.stopAsking() }
    }

    /// Makes `item` again for the entry at `index`: one that took its requests back and is shown all the same asks
    /// again, made in this round.
    func remake(_ item: NSCollectionViewItem, at index: Int) {
        guard entries.indices.contains(index) else { return }
        configure(item, entry: entries[index], index: index)
        itemRounds.setObject(NSNumber(value: itemRound), forKey: item)
    }

    /// An item shown again without being made again asks again for what it took back.
    func collectionView(
        _ collectionView: NSCollectionView, willDisplay item: NSCollectionViewItem,
        forRepresentedObjectAt indexPath: IndexPath
    ) {
        guard (item as? GridItemView)?.stoppedAsking == true else { return }
        remake(item, at: indexPath.item)
    }

    /// The item under a point of the collection, on a part of it that takes clicks.
    func itemIndex(at point: NSPoint) -> Int? {
        // A group's title held at the edge covers the items scrolled under it: a press on it is on no item.
        if headerViews.contains(where: { $0.frame.contains(point) }) { return nil }
        for indexPath in collection.indexPathsForVisibleItems() {
            guard let item = collection.item(at: indexPath), item.view.frame.contains(point),
                let gridItem = item as? GridItemView
            else { continue }
            if gridItem.takesClick(at: item.view.convert(point, from: collection)) { return indexPath.item }
        }
        return nil
    }

    /// The entry under a point of the collection, for drops.
    func entry(at point: NSPoint) -> DirectoryEntry? {
        itemIndex(at: point).map { entries[$0] }
    }

    var selectedEntries: [DirectoryEntry] {
        let paths = host?.selection.paths ?? []
        if indexCache == nil, paths.count <= 2 {
            return paths.compactMap { index(of: $0).map { entries[$0] } }
        }
        let lookup = indexByPath
        return paths.compactMap { lookup[$0].map { entries[$0] } }
    }

    /// A scenario's `select` step: these items, in the list's order.
    func selectFromOutside(_ indices: [Int]) {
        let paths = indices.filter { entries.indices.contains($0) }.map { entries[$0].path }
        host?.selectionChanged(ContentSelection.of(paths))
    }

    // MARK: Scrolling

    // The details of a folder's items on screen are read only in the List, which shows them; search results' are read
    // in every view, so sizes
    // reach the status line and the Info panel. Finder tags
    // are read in every view, which all draw them.
    private func scrolled() {
        guard !suppressScrollNotifications else { return }
        // Scrolling moves the item away from the reason a name was refused, so it is dropped until the next try.
        renameField?.hideError()
        placeGroupHeaders()
        itemsOnScreenChanged()
        host?.setActivelyScrolling(true)
        if !inLiveScroll { scheduleScrollIdle() }
        scheduleVisiblePaths()
    }

    private func scheduleScrollIdle() {
        scrollIdleWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self, !self.inLiveScroll else { return }
                self.scrollIdleWork = nil
                self.host?.setActivelyScrolling(false)
            }
        }
        scrollIdleWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.065, execute: work)
    }

    private func scheduleVisiblePaths() {
        let now = CACurrentMediaTime()
        let elapsed = now - lastVisiblePathsRequestTime
        if elapsed >= Self.scrollRequestThrottle {
            visiblePathsWork?.cancel()
            visiblePathsWork = nil
            reportVisiblePaths(notifyItemsChanged: false)
            return
        }
        guard visiblePathsWork == nil else { return }
        let remaining = max(0.005, Self.scrollRequestThrottle - elapsed)
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.visiblePathsWork = nil
                self.reportVisiblePaths(notifyItemsChanged: false)
            }
        }
        visiblePathsWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + remaining, execute: work)
    }

    /// The tags (and a search's details) of the items made, and as many again either side of them: read ahead of the
    /// scroll ("What the folder on screen needs is read for it, ahead of the scroll").
    private func reportVisiblePaths(notifyItemsChanged: Bool = true) {
        visiblePathsWork?.cancel()
        visiblePathsWork = nil
        lastVisiblePathsRequestTime = CACurrentMediaTime()
        guard let host, !entries.isEmpty else { return }
        let visible = collection.indexPathsForVisibleItems().map(\.item).filter { entries.indices.contains($0) }
        guard let lower = visible.min(), let upper = visible.max() else { return }
        let ahead = upper - lower + 1
        let range = max(0, lower - ahead)...min(entries.count - 1, upper + ahead)
        let paths = entries[range].map(\.path)
        host.requestViewportTags(for: paths)
        if host.search != nil { host.requestViewportMetadata(for: Array(entries[range])) }
        if notifyItemsChanged { itemsOnScreenChanged() }
    }

    /// The items made changed: scrolled, or the folder shown again.
    func itemsOnScreenChanged() {}
}
