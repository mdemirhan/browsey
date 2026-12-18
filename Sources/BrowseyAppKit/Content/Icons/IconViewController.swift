// The Icon view, an NSCollectionView whose items are placed from the icon grid's tokens, with the Info panel's glide of
// the items
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import os

/// The Icon view: large icons that read left to right and scroll down, in columns that share the pane's width. Files show
/// the Quick Look preview of their content where there is one.
class IconViewController: ItemGridPane {
    private(set) var layout = DesignTokens.iconGrid
    let style = IconItemStyle.standard
    /// Where the items on screen were, while the Info panel opens or closes the pane's width changes in one step.
    private var placesBefore: [DiskPath: NSPoint]?

    override var navigationViewMode: ExplorerViewMode { .icons }
    override var itemIdentifier: NSUserInterfaceItemIdentifier { IconItem.identifier }

    /// The grid's name for automation.
    var gridIdentifier: String { "icons.grid" }

    /// Where the previews of the files' content come from, and the pixels they are asked for at.
    var thumbnailStore: ThumbnailStore { storeForTests ?? IconThumbnails.store }
    /// The store a test gives the pane in place of the app's, to see what it asks for.
    var storeForTests: ThumbnailStore?
    var thumbnailPixelSize: Int { ThumbnailStore.pixelSize(forIconSize: layout.iconSize) }
    /// A screen's colour space, in place of the window's own: a test's.
    static var iconScreenSpaceForTests: ScreenColorSpace?
    /// The colour space of the window's screen, so Quick Look thumbnails are normalized off the main thread before Core
    /// Animation commits them.
    var thumbnailScreenSpace: ScreenColorSpace { Self.iconScreenSpaceForTests ?? ScreenColorSpace.of(view.window) }
    /// The screen colour space last used for this pane's thumbnails, so moving between displays refreshes them.
    private var lastThumbnailScreenSpace: ScreenColorSpace?
    private var screenObservers: [any NSObjectProtocol] = []

    /// Refreshes visible thumbnails and prefetches when the window moves to a screen with a different color space,
    /// keeping existing pictures visible while replacements arrive.
    func screenChanged() {
        let current = thumbnailScreenSpace
        guard lastThumbnailScreenSpace != current else { return }
        lastThumbnailScreenSpace = current
        for handle in aheadOfScreen.values { handle.cancel() }
        aheadOfScreen = [:]
        forEachVisibleIndex { item, index in
            (item as? ThumbnailItem)?.loadThumbnail(entries[index], key: keys[index], index: index, pane: self)
        }
        if asksForThePageAhead { askForThePageAhead() }
    }

    /// Whether the item shows a preview of its file, or its icon: a file's, of a kind whose previews are shown.
    func showsPreview(of entry: DirectoryEntry) -> Bool {
        guard thumbnailStore.mayHaveThumbnail(entry.iconEntry.kind) else { return false }
        guard let off = host?.previewKindsOff, !off.isEmpty else { return true }
        return !off.contains(previewKind(of: entry.fileExtension))
    }

    /// Each extension's kind, found once: it is asked of every item as it comes on screen.
    private var previewKinds: [String: PreviewKind] = [:]

    private func previewKind(of fileExtension: String) -> PreviewKind {
        if let known = previewKinds[fileExtension] { return known }
        let kind = PreviewKind.of(fileExtension: fileExtension)
        previewKinds[fileExtension] = kind
        return kind
    }

    /// The items on screen show their previews or their icons as the kinds now say, and the page ahead is asked for
    /// again: a kind turned on is asked of Quick Look, a kind turned off shows its icon at once.
    override func previewKindsChanged() {
        for handle in aheadOfScreen.values { handle.cancel() }
        aheadOfScreen = [:]
        forEachVisibleIndex { item, index in
            (item as? ThumbnailItem)?.loadThumbnail(entries[index], key: keys[index], index: index, pane: self)
        }
        askForThePageAhead()
    }

    /// How long an item whose preview isn't known yet draws nothing before it shows the icon: none, as an icon's
    /// small preview is no larger than the icon it replaces.
    var iconWait: TimeInterval { 0 }

    /// What shows when the pointer rests on an item: its whole name, for one shortened in the middle.
    func toolTip(for entry: DirectoryEntry) -> String { entry.name }

    // MARK: Previews on screen first

    /// The items on screen, whose previews are wanted now: those made off screen (AppKit makes a page or so either
    /// side as it scrolls) are wanted only ahead of need, behind them, so a page landed on after a few Page Downs isn't
    /// held up by the one above it. Nil while the pane has no size yet: every item's is wanted now.
    private var itemsOnScreen: Range<Int>? {
        let clip = scroll.contentView.bounds
        guard view.window != nil, clip.width > 0, clip.height > 0 else { return nil }
        return items(in: clip, viewport: clip.size)
    }
    /// The items on screen when their requests were last placed in line, and whether that still holds: items put in or
    /// taken out move the others across the screen's edge while the range stays the same.
    private var lastItemsOnScreen: Range<Int>?
    private var previewsInLine = false

    /// Whether the item's preview is wanted now, as it is made: on screen. `index` is its place in the list, which the
    /// item is made with; looked up by its path otherwise.
    func wantsPreviewNow(of key: DiskPath, at index: Int?) -> Bool {
        guard let onScreen = itemsOnScreen, let index = index ?? self.index(of: key) else { return true }
        return onScreen.contains(index)
    }

    /// The items made move their previews in line as they come on screen or leave it, top to bottom, so those coming on
    /// screen together come in reading order.
    private func placePreviewsInLine() {
        let onScreen = itemsOnScreen
        guard !previewsInLine || onScreen != lastItemsOnScreen else { return }
        lastItemsOnScreen = onScreen
        previewsInLine = true
        for indexPath in collection.indexPathsForVisibleItems().sorted() {
            let index = indexPath.item
            guard entries.indices.contains(index), let item = collection.item(at: indexPath) else { continue }
            // One that took its requests back and is shown all the same asks again.
            if (item as? GridItemView)?.stoppedAsking == true { remake(item, at: index) }
            (item as? ThumbnailItem)?.previewWanted(now: onScreen?.contains(index) ?? true)
        }
    }

    // MARK: Previews ahead

    /// Whether the pane asks for the previews of the page past the items made: the Previews view asks for its own
    /// pages (`PreviewsViewController.prefetchNextPages`).
    var asksForThePageAhead: Bool { true }
    /// The previews asked for ahead of need, by path.
    private var aheadOfScreen: [DiskPath: LoadHandle] = [:]
    private var aheadWait: DispatchWorkItem?
    private var lastTopAhead = 0.0
    private var aheadGoesUp = false

    /// The previews of a screen of items past those made, the way the pane last scrolled first and then the other way,
    /// asked for behind every preview on screen, so they never hold one up, a tenth of a second after the scroll last
    /// moved: the rows coming into view no longer wait for theirs ("What the folder on screen needs is read for it,
    /// ahead of the scroll"). Those no longer that near are taken back if they have not started.
    override func itemsOnScreenChanged() {
        lastMoved = ContinuousClock.now
        placePreviewsInLine()
        // Pre-warming that waited while the tab was out of sight starts once visible.
        if fitPending { startPrewarmIfVisible() }
        guard asksForThePageAhead else { return }
        let top = Double(scroll.contentView.bounds.origin.y)
        if top != lastTopAhead { aheadGoesUp = top < lastTopAhead }
        lastTopAhead = top
        aheadWait?.cancel()
        let work = DispatchWorkItem { [weak self] in
            MainActor.assumeIsolated { self?.askForThePageAhead() }
        }
        aheadWait = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1, execute: work)
    }

    private func askForThePageAhead() {
        aheadWait = nil
        let made = collection.indexPathsForVisibleItems().map(\.item).filter { entries.indices.contains($0) }
        var wanted: [Int] = []
        let clip = scroll.contentView.bounds
        if view.window != nil, let lower = made.min(), let upper = made.max() {
            let page = max(1, items(in: clip, viewport: clip.size).count)
            let below = Array((upper + 1)..<min(entries.count, upper + 1 + page))
            let above = Array((max(0, lower - page)..<lower).reversed())
            wanted = aheadGoesUp ? above + below : below + above
        }
        let paths = Set(wanted.lazy.map { self.keys[$0] })
        for (path, handle) in aheadOfScreen where !paths.contains(path) { handle.cancel() }
        aheadOfScreen = aheadOfScreen.filter { paths.contains($0.key) }
        let size = thumbnailPixelSize
        let space = thumbnailScreenSpace
        for index in wanted where aheadOfScreen[keys[index]] == nil {
            let entry = entries[index]
            guard showsPreview(of: entry) else { continue }
            aheadOfScreen[keys[index]] = thumbnailStore.prefetch(
                // path-border
                path: entry.path.string, kind: entry.iconEntry.kind, size: size, shownIn: space, listing: listing)
        }
    }

    /// The plain `reload` comes here too, by way of `ItemGridPane`, as the Previews view's does, which takes the view
    /// before the change itself.
    override func reload(scrollToTop: Bool, before: RevealKeeper.Before?) {
        previewsInLine = false
        // Another listing: what was asked for ahead is asked again for it.
        for handle in aheadOfScreen.values { handle.cancel() }
        aheadOfScreen = [:]
        super.reload(scrollToTop: scrollToTop, before: before)
        // Another folder, or the same from its top: the way the last one was scrolled says nothing of this one.
        lastTopAhead = Double(scroll.contentView.bounds.origin.y)
        aheadGoesUp = false
        fitNamesAhead()
    }

    // MARK: Names fitted ahead

    /// Off-thread Core Text pre-warming task, its cancellation flag (visible inside Dispatch workers), and whether
    /// pre-warming still has work to do when the tab is visible.
    private var fitTask: Task<Void, Never>?
    private var fitCancelled: OSAllocatedUnfairLock<Bool>?
    private var fitPending = false
    /// When the items on screen last changed: a scroll, a reload. Pre-warming waits for `fitQuiet` after it, so it
    /// takes no time from the items coming in and their previews while the folder scrolls.
    private var lastMoved = ContinuousClock.now
    private static let fitQuiet = Duration.milliseconds(250)

    /// How long pre-warming waits yet before its next batch: none once the folder has been still for `fitQuiet`.
    private var fitWait: Duration {
        let still = ContinuousClock.now - lastMoved
        return still < Self.fitQuiet ? Self.fitQuiet - still : .zero
    }

    private func cancelFitNamesAhead() {
        fitCancelled?.withLock { $0 = true }
        fitCancelled = nil
        fitTask?.cancel()
        fitTask = nil
    }

    /// Fits the names of the folder's items under their icons off the main thread using pure Core Text so that items a
    /// first scroll brings in find theirs ready (`IconLabelText` keeps them). Only runs while the tab is visible and
    /// the folder has been still for a quarter of a second, cancels immediately on folder change, zoom, or hide, and
    /// reads nothing from disk.
    private func fitNamesAhead() {
        cancelFitNamesAhead()
        // A zoom step starts it again: it waits as after a scroll, so steps in a row don't each fit a batch.
        lastMoved = ContinuousClock.now
        fitPending = namesToFitAhead > 0
        startPrewarmIfVisible()
    }

    /// Checks freshly resolved window screen properties on appearance in case the pane missed a screen notification
    /// while detached or hidden.
    func refreshScreenIfChanged() {
        guard view.window != nil else { return }
        let current = thumbnailScreenSpace
        if let last = lastThumbnailScreenSpace, last != current {
            screenChanged()
        } else {
            lastThumbnailScreenSpace = current
        }
    }

    override func viewDidAppear() {
        super.viewDidAppear()
        refreshScreenIfChanged()
        if fitPending { startPrewarmIfVisible() }
    }

    override func viewDidDisappear() {
        super.viewDidDisappear()
        if fitTask != nil { fitPending = true }
        cancelFitNamesAhead()
    }

    /// Whether the pane fits its names ahead: the Previews view shows a few items a screen, at a label width that
    /// follows the pane's, and fitting the rest would be work thrown away at each width.
    var fitsNamesAhead: Bool { true }

    /// How many names are fitted ahead: half of what `IconLabelText` keeps, so that fitting a large folder ahead never
    /// pushes out more than the oldest half of the names it keeps, those of other folders seen before.
    private var namesToFitAhead: Int { fitsNamesAhead ? min(entries.count, IconLabel.fittedLabelCacheMax / 2) : 0 }

    private func startPrewarmIfVisible() {
        let limit = namesToFitAhead
        guard limit > 0, view.window?.isVisible == true, !view.isHiddenOrHasHiddenAncestor else { return }
        fitPending = false
        cancelFitNamesAhead()
        let layout = self.layout
        let fontSize = layout.labelFontSize
        let textWidth = layout.labelTextWidth
        let total = entries.count
        let clip = scroll.contentView.bounds
        let visibleStart =
            clip.height > 0 ? items(in: clip, viewport: clip.size).lowerBound : 0
        let start = min(max(0, visibleStart), total)
        let cancelled = OSAllocatedUnfairLock(initialState: false)
        fitCancelled = cancelled
        let batchSize = 300
        let maxInspectPerTick = 1200
        fitTask = Task { [weak self] in
            var scanned = 0
            while scanned < limit, !Task.isCancelled, !cancelled.withLock({ $0 }) {
                // Waits while the folder scrolls, as Page Down after Page Down does.
                while !Task.isCancelled, let wait = self?.fitWait, wait > .zero {
                    try? await Task.sleep(for: wait)
                }
                guard let self, !Task.isCancelled, self.entries.count == total else { return }
                var slice: [String] = []
                slice.reserveCapacity(min(batchSize, limit - scanned))
                var inspected = 0
                while slice.count < batchSize, scanned < limit, inspected < maxInspectPerTick {
                    let index = (start + scanned) % total
                    scanned += 1
                    inspected += 1
                    let name = self.entries[index].name
                    if !IconLabelText.isFitted(name: name, layout: layout) {
                        slice.append(name)
                    }
                }
                if slice.isEmpty {
                    if scanned < limit { await Task.yield() }
                    continue
                }
                let toPrewarm = slice
                guard
                    let prewarmed = await BlockingWork.runUnlessCancelled(
                        qos: .utility,
                        {
                            IconLabelText.prewarmBatch(
                                names: toPrewarm, fontSize: fontSize, textWidth: textWidth,
                                isCancelled: { cancelled.withLock { $0 } })
                        })
                else { return }
                guard !Task.isCancelled, !cancelled.withLock({ $0 }), self.entries.count == total else { return }
                IconLabelText.storePrewarmed(prewarmed)
            }
            if let self, !Task.isCancelled, !cancelled.withLock({ $0 }) {
                self.fitTask = nil
                self.fitCancelled = nil
            }
        }
    }

    isolated deinit {
        for observer in screenObservers { NotificationCenter.default.removeObserver(observer) }
        fitCancelled?.withLock { $0 = true }
        fitTask?.cancel()
        aheadWait?.cancel()
        for handle in aheadOfScreen.values { handle.cancel() }
    }

    override func loadView() {
        super.loadView()
        collection.register(IconItem.self, forItemWithIdentifier: IconItem.identifier)
        collection.setAccessibilityIdentifier(gridIdentifier)
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        collection.wantsLayer = true
        let center = NotificationCenter.default
        let names: [Notification.Name] = [
            NSWindow.didChangeScreenNotification,
            NSWindow.didChangeScreenProfileNotification,
            NSWindow.didChangeBackingPropertiesNotification,
        ]
        screenObservers = names.map { name in
            center.addObserver(forName: name, object: nil, queue: .main) { [weak self] note in
                let changedWindow = note.object as? NSWindow
                MainActor.assumeIsolated {
                    guard let self, let window = self.view.window, changedWindow === window else { return }
                    self.screenChanged()
                }
            }
        }
    }

    override func metricsChanged() -> Bool {
        let size = Double(host?.columnState.iconSize ?? AppPreferenceLimits.iconSizeDefault)
        guard size != layout.iconSize else { return false }
        layout = DesignTokens.iconGrid.sized(iconSize: size)
        collection.collectionViewLayout?.invalidateLayout()
        fitNamesAhead()
        return true
    }

    /// A new icon size keeps the item at the top left of the view where it is on screen: the rows before
    /// it grow or shrink, and its own row may hold more or fewer items.
    override func scrollAnchor() -> (() -> Void)? {
        guard !entries.isEmpty else { return nil }
        let clip = scroll.contentView
        let top = Double(clip.bounds.origin.y)
        let row = layout.row(atScrollTop: top)
        let index = min(row * columns, entries.count - 1)
        let offset = layout.paddingTop + Double(row) * layout.rowHeight - top
        return { [self] in
            let next = layout.anchoredScrollTop(index: index, columns: columns, offset: offset)
            scrollClamped(to: NSPoint(x: clip.bounds.origin.x, y: next))
        }
    }

    override func configure(_ item: NSCollectionViewItem, entry: DirectoryEntry, index: Int) {
        (item as? IconItem)?.configure(entry: entry, key: keys[index], index: index, pane: self)
    }

    override func refreshLook(of item: NSCollectionViewItem, at index: Int) {
        (item as? IconItem)?.applyLook(pane: self, entry: entries[index], key: keys[index])
    }

    /// The items at `paths` changed in place while `listing` stayed the same: mark their thumbnails stale before
    /// reloading their cells so replaced files re-validate against disk without invalidating unrelated items.
    override func reloadSameOrderRows(paths: Set<DiskPath>) -> [DiskPath: Int]? {
        thumbnailStore.markChanged(paths)
        var staleAhead: [LoadHandle] = []
        for path in paths {
            if let handle = aheadOfScreen.removeValue(forKey: path) { staleAhead.append(handle) }
        }
        let resolvedCold = super.reloadSameOrderRows(paths: paths)
        if !staleAhead.isEmpty, asksForThePageAhead { askForThePageAhead() }
        for handle in staleAhead { handle.cancel() }
        return resolvedCold
    }

    /// Every item is drawn again next, those of the files that changed asking for their previews anew.
    override func filesWillBeDrawnChanged(paths: Set<DiskPath>) {
        thumbnailStore.markChanged(paths)
    }

    /// The previews of the files are checked again: at once for the items on screen, which keep their picture until a
    /// new one comes, and when the others come into view.
    override func filesChanged(paths: Set<DiskPath>?) {
        thumbnailStore.markChanged(paths)
        forEachVisibleIndex { item, index in
            if paths?.contains(keys[index]) != false {
                (item as? ThumbnailItem)?.loadThumbnail(entries[index], key: keys[index], index: index, pane: self)
            }
        }
    }

    /// The previews of the items taken out and put in are checked against their files again, as a new listing's are: a
    /// file put in where one was taken out, under its name, is another file.
    /// Marked before the items are put in, which ask for their previews as they are made; marking more than goes in,
    /// when the change is refused and every item drawn again, costs only a look at those files.
    override func apply(_ change: ListChange, before: RevealKeeper.Before) -> Bool {
        let after = host?.entryKeys ?? []
        let removed = change.removed.compactMap { keys.indices.contains($0) ? keys[$0] : nil }
        let inserted = change.inserted.compactMap { after.indices.contains($0) ? after[$0] : nil }
        thumbnailStore.markChanged(Set(removed + inserted))
        previewsInLine = false
        guard super.apply(change, before: before) else { return false }
        // The names put in are fitted with the rest; those fitted before are kept, and pass at once.
        fitNamesAhead()
        return true
    }

    // MARK: Placement

    /// How many columns the pane holds; the arrow keys and pages step by them.
    var columns: Int { layout.columns(containerWidth: Double(viewport.width)) }

    override func contentSize(viewport: NSSize) -> NSSize {
        if let lines = lines(width: viewport.width) {
            return NSSize(width: viewport.width, height: lines.end + layout.paddingBottom)
        }
        let columns = layout.columns(containerWidth: Double(viewport.width))
        return NSSize(width: viewport.width, height: layout.contentHeight(itemCount: entries.count, columns: columns))
    }

    override func itemFrame(at index: Int, viewport: NSSize) -> NSRect {
        let width = Double(viewport.width)
        // Grouped, an item is placed as the first line's item in its slot, on its own line.
        let place = lines(width: viewport.width)?.place(ofItem: index)
        let frame = layout.itemFrame(
            index: place?.slot ?? index, columns: layout.columns(containerWidth: width), containerWidth: width,
            style: style)
        return NSRect(x: frame.x, y: place?.lineStart ?? frame.y, width: frame.width, height: frame.height)
    }

    override func items(in rect: NSRect, viewport: NSSize) -> Range<Int> {
        if let lines = lines(width: viewport.width) {
            return lines.items(from: Double(rect.minY), to: Double(rect.maxY))
        }
        return layout.items(
            top: Double(rect.minY), bottom: Double(rect.maxY), itemCount: entries.count,
            columns: layout.columns(containerWidth: Double(viewport.width)))
    }

    /// Only the width moves items.
    override func placesChange(from old: NSSize, to new: NSSize) -> Bool { old.width != new.width }

    // MARK: Groups

    /// The room a group's header takes above its items.
    private var groupHeaderExtent: Double { Double(GroupHeaderView.gridHeight) }

    private struct LinesKey: Equatable {
        var listing: ObjectIdentifier
        var counts: [Int]
        var columns: Int
        var rowHeight: Double
        var headerExtent: Double
        var top: Double
    }
    private var linesCache: (key: LinesKey, lines: GroupedLines)?

    /// The groups' lines at a pane this wide, while the items are grouped: each group's header, then its rows.
    func lines(width: CGFloat) -> GroupedLines? {
        guard !groups.isEmpty else { return nil }
        let key = LinesKey(
            listing: ObjectIdentifier(listing), counts: groups.map(\.range.count),
            columns: layout.columns(containerWidth: Double(width)), rowHeight: layout.rowHeight,
            headerExtent: groupHeaderExtent, top: layout.paddingTop)
        if let cached = linesCache, cached.key == key { return cached.lines }
        let made = GroupedLines(
            counts: key.counts, perLine: key.columns, lineExtent: key.rowHeight, headerExtent: key.headerExtent,
            start: key.top)
        linesCache = (key, made)
        return made
    }

    override var groupedLines: GroupedLines? { lines(width: viewport.width) }

    override func headerFrames(viewport: NSSize) -> [NSRect] {
        guard groupHeaderExtent > 0, let lines = lines(width: viewport.width) else { return [] }
        return lines.groups.map {
            NSRect(x: 0, y: $0.headerStart, width: viewport.width, height: groupHeaderExtent)
        }
    }

    override var groupsEnd: Double { lines(width: viewport.width)?.end ?? super.groupsEnd }

    // MARK: Drag-to-select

    /// In the coordinates of the grid's items (inside the pane's padding).
    override func marqueeHits(box: DragSelectionBox, sizes: [DiskPath: DragSelectionSize]) -> [DragSelectionHit] {
        let left = layout.paddingInline
        let top = layout.paddingTop
        let inItems = DragSelectionBox(
            left: box.left - left, top: box.top - top, right: box.right - left, bottom: box.bottom - top)
        guard let lines = lines(width: viewport.width) else {
            return gridHits(box: inItems, paths: entryPaths, sizes: sizes).map { $0.moved(left: left, top: top) }
        }
        // Grouped, each group's items as a grid of their own, from its first line.
        var hits: [DragSelectionHit] = []
        let paths = entryPaths
        for number in lines.groups(from: box.top, to: box.bottom) {
            let group = lines.groups[number]
            guard group.count > 0 else { continue }
            let groupTop = group.linesStart
            let inGroup = DragSelectionBox(
                left: box.left - left, top: box.top - groupTop, right: box.right - left, bottom: box.bottom - groupTop)
            hits += gridHits(box: inGroup, paths: Array(paths[group.items]), sizes: sizes)
                .map { $0.moved(left: left, top: groupTop) }
        }
        return hits
    }

    /// The items of `paths`, laid out as a grid from the box's origin, that a box touches: all the pane's items, or
    /// one group's. Sizes are of the names; the hit test places them itself.
    func gridHits(box: DragSelectionBox, paths: [DiskPath], sizes: [DiskPath: DragSelectionSize]) -> [DragSelectionHit]
    {
        DragSelection.iconGridItems(
            box: box, entryPaths: paths, columns: columns,
            gridWidth: layout.gridWidth(containerWidth: Double(viewport.width)), layout: layout, sizes: sizes)
    }

    // MARK: Keeping the selection in view

    override func revealOffset(for index: Int) -> NSPoint? {
        let clip = scroll.contentView.bounds
        guard clip.height > 0 else { return nil }
        if let place = lines(width: viewport.width)?.place(ofItem: index) {
            // Grouped: the item's row whole below the header held at the top, moving as little as possible.
            let top = place.lineStart - groupHeaderExtent
            let bottom = place.lineStart + layout.rowHeight
            var y = Double(clip.origin.y)
            if top < y { y = top } else if bottom > y + Double(clip.height) { y = bottom - Double(clip.height) }
            return NSPoint(x: clip.origin.x, y: max(0, y))
        }
        let top = layout.revealScrollTop(
            currentScrollTop: Double(clip.origin.y), viewportHeight: Double(clip.height), itemIndex: index,
            itemCount: entries.count, columns: columns)
        return NSPoint(x: clip.origin.x, y: top)
    }

    // MARK: Keys

    override var itemsPerLine: Int { columns }

    override var pageGeometry: (viewportSize: Double, lineExtent: Double) {
        (Double(scroll.contentView.bounds.height), layout.lineExtent)
    }

    override func isWhollyInView(index: Int) -> Bool {
        guard let offset = revealOffset(for: index) else { return false }
        return abs(offset.y - scroll.contentView.bounds.origin.y) <= 1
    }

    @discardableResult
    override func scroll(by delta: Double) -> Bool {
        scrollAlong(vertical: true, by: delta)
    }

    // MARK: Rename

    /// The rename field over an icon: the label's width, 20 tall, under the tile.
    override func renameFrame(at index: Int) -> NSRect {
        let item = itemFrame(at: index, viewport: viewport)
        let label = layout.labelFrame(textWidth: layout.labelWidth, lines: 1)
        return NSRect(
            x: item.minX + label.x, y: item.minY + label.y, width: label.width, height: style.renameHeight)
    }

    override func renameFont() -> NSFont { ThemeFonts.sans(style.renameFontSize) }

    override var renameAlignment: NSTextAlignment { .center }

    /// The field is wider than the label, up to 1¾ times its width, over the items beside it.
    override func renameMaxWidth(base: NSRect) -> CGFloat {
        let rename = SelectionLayout.Rename.self
        return max(base.width, min(base.width * CGFloat(rename.wrapWidthFactor), CGFloat(rename.wrapMaxWidth)))
    }

    // MARK: The Info panel's glide

    /// The Info panel opening or closing changes the pane's width in one step: where the items were is kept, to move each
    /// from there to its new place. Items that move for another reason (a resize, new items) jump.
    override func paneWidthWillChange() {
        guard Self.infoPanelSliding(from: root) else {
            placesBefore = nil
            return
        }
        var places: [DiskPath: NSPoint] = [:]
        forEachVisibleIndex { item, index in places[keys[index]] = item.view.frame.origin }
        placesBefore = places
    }

    override func didPlaceItems() {
        guard let before = placesBefore else { return }
        placesBefore = nil
        let duration = WorkspaceView.slideDuration
        let easing = DesignTokens.motion.easing
        forEachVisibleIndex { item, index in
            guard let old = before[keys[index]], let layer = item.view.layer ?? Self.layer(of: item.view) else {
                return
            }
            let place = item.view.frame.origin
            let dx = old.x - place.x
            let dy = old.y - place.y
            guard dx != 0 || dy != 0 else { return }
            layer.removeAnimation(forKey: Self.glideKey)
            let flipped = layer.superlayer?.contentsAreFlipped() ?? true
            let animation = CABasicAnimation(keyPath: "transform")
            animation.fromValue = CATransform3DMakeTranslation(dx, flipped ? dy : -dy, 0)
            animation.toValue = CATransform3DIdentity
            animation.duration = duration
            animation.timingFunction = CAMediaTimingFunction(
                controlPoints: Float(easing.x1), Float(easing.y1), Float(easing.x2), Float(easing.y2))
            layer.add(animation, forKey: Self.glideKey)
        }
    }

    static let glideKey = "icons.glide"

    private static func layer(of view: NSView) -> CALayer? {
        view.wantsLayer = true
        return view.layer
    }

    /// Whether the workspace around the view is sliding the Info panel in or out.
    static func infoPanelSliding(from view: NSView) -> Bool {
        var current = view.superview
        while let candidate = current {
            if let workspace = candidate as? WorkspaceView { return workspace.slide != nil }
            current = candidate.superview
        }
        return false
    }
}
