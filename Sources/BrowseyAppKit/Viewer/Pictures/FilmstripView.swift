// The folder's files in a strip under the picture
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import UniformTypeIdentifiers

/// How a file of the filmstrip was clicked, as a list takes its clicks: a plain click selects it alone, a ⌘-click adds
/// it to the selection or takes it out, a ⇧-click extends the selection to it.
enum FilmstripClick: Equatable {
    case plain
    case toggle
    case extend

    /// The click `flags` make: ⌘ before ⇧, as a list's ⌘⇧-click is a ⌘-click.
    init(_ flags: NSEvent.ModifierFlags) {
        if flags.contains(.command) {
            self = .toggle
        } else if flags.contains(.shift) {
            self = .extend
        } else {
            self = .plain
        }
    }
}

/// A file in the filmstrip.
struct FilmstripItem: Equatable {
    var path: DiskPath
    /// What its icon is drawn from, as the Icons view draws it: an app, an alias or a file with an icon of its own
    /// shows that icon rather than its kind's.
    var icon: IconEntry
    var tagColors: [FinderTagColor]

    var kind: IconEntryKind { icon.kind }
}

/// The folder's files after the filter bar's choices, in a strip under the picture or down its right side, as the list
/// orders them: each a small preview with its tags, the file shown ringed in the accent, and the rest of the selection
/// ringed more lightly. A click selects that file (with ⌘ or ⇧, as a list's), and a right-click opens the list's menu
/// for it. It never takes the keyboard, which stays the viewer's. Only the places on screen and a screen's length
/// either side are drawn and asked for their previews, which come from the Icons view's cache of Quick Look's
/// previews, so a folder of thousands costs what a screen of it does.
/// Its places are the size its look says, which dragging its inner edge changes (its top at the bottom, its left on the
/// right), with each item's name below its place where the look has captions.
/// Its places run along the strip and its depth is across it: across the pane at the bottom, down it on the right.
final class FilmstripView: NSView {
    /// A place's side as the strip first is (`FilmstripLook.first`).
    static let place = CGFloat(AppPreferenceLimits.filmstripSizeDefault)
    static let gap: CGFloat = 6
    /// The room before the first place and after the last, along the strip.
    static let inset: CGFloat = 10
    /// The room either side of a place, across the strip.
    static let padding: CGFloat = 5
    /// The line along its inner edge, between it and the file shown.
    static let border: CGFloat = 1
    /// The strip's depth as it first is.
    static let thickness = thickness(for: .first)
    /// The band along its inner edge by which the edge is dragged, over the line and the room before the places.
    static let edgeGrip: CGFloat = 5

    /// The strip's depth for `look`: its places, and at the bottom the captions' lines below them. On the right the names
    /// make each place's step down the strip longer instead, and the strip keeps its width.
    static func thickness(for look: FilmstripLook) -> CGFloat {
        border + padding + CGFloat(look.size) + (look.side.isVertical ? 0 : captionRoom(look.caption)) + padding
    }

    /// From one place to the next along the strip for `look`: a place and the gap, and on the right its name below it.
    static func step(for look: FilmstripLook) -> CGFloat {
        CGFloat(look.size) + gap + (look.side.isVertical ? captionRoom(look.caption) : 0)
    }

    /// The room `caption`'s names take under the places.
    static func captionRoom(_ caption: FilmstripCaption) -> CGFloat { FilmstripStrip.captionRoom(caption) }
    /// The height of a line of the names.
    static var captionLineHeight: CGFloat { FilmstripStrip.textLine }

    /// The strip's depth as it shows now: its height at the bottom, its width on the right, with the room a scroller of
    /// the legacy style takes across it while the strip has more places than show (`scrollerRoom`).
    var stripThickness: CGFloat { Self.thickness(for: look) + scrollerRoom }

    /// The room across the strip for a scroller of the legacy style while one shows, beside the places rather than over
    /// their captions, or on the right their tags and badge; an overlay one floats over them and takes none. Its length
    /// is the pane's, whatever its depth, so the room it takes can't make it come or go.
    private var scrollerRoom: CGFloat {
        guard scroll.scrollerStyle == .legacy, !strip.items.isEmpty else { return 0 }
        // Not laid out yet, its length is not known: none, as the depth told at first has none.
        let length = isVertical ? scroll.bounds.height : scroll.bounds.width
        guard length > 0, placesLength > length else { return 0 }
        return NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
    }

    /// The places' length along the strip.
    private var placesLength: CGFloat {
        Self.inset * 2 + CGFloat(strip.items.count) * Self.step(for: look) - Self.gap
    }

    /// The depth its container was last told of, so a scroller that comes or goes tells it once: at first the depth it
    /// has with no places, which is what the container lays it out at before anything is told.
    private var toldThickness = FilmstripView.thickness
    /// Tells the strip's container to lay it out again when its depth changed: a scroller of the legacy style came or
    /// went, with more or fewer places, or the system's setting changed while it shows.
    private var visibleArea: VisibleAreaWatch?

    /// The container told once the depth changed since it was last told.
    /// On the next turn, as it is found in the middle of a layout: the container lays the strip out again then, not
    /// in the middle of this one.
    private func tellThicknessIfChanged() {
        guard stripThickness != toldThickness, !thicknessToTell else { return }
        thicknessToTell = true
        RunLoop.main.perform(inModes: [.common]) { [weak self] in
            MainActor.assumeIsolated { self?.tellPendingThickness() }
        }
    }

    /// A change of depth found and not told yet.
    private var thicknessToTell = false

    private func tellPendingThickness() {
        guard thicknessToTell else { return }
        thicknessToTell = false
        let thickness = stripThickness
        guard thickness != toldThickness else { return }
        toldThickness = thickness
        onThicknessChanged()
    }

    #if DEBUG
        /// Tells now what the next turn would, for a test that can't let other work run between: in a full run, the
        /// style a test gave its scroll views has been found changed after such a turn.
        func tellPendingThicknessForTesting() { tellPendingThickness() }
    #endif

    /// Its places run down the pane, on its right.
    var isVertical: Bool { look.side.isVertical }

    /// Its places' size, captions and side: the Viewer's own, as the pane or the folder's view keeps them.
    var look = FilmstripLook.first {
        didSet {
            guard look != oldValue else { return }
            strip.look = look
            if look.side != oldValue.side {
                // Another side: its scroller goes the other way, and the file shown comes to its middle once the strip
                // has its new frame.
                setUpScroll()
                centersOnLayout = true
                needsLayout = true
                needsDisplay = true
                window?.invalidateCursorRects(for: self)
            }
            // Told once below, not again by the strip laid out for the look.
            let tells = look.side != oldValue.side || Self.thickness(for: look) != Self.thickness(for: oldValue)
            if tells { toldThickness = stripThickness }
            layoutStrip()
            // Another side: its places are asked for once it has its new frame (`layout`), not from the old one.
            if !centersOnLayout {
                followCurrent()
                strip.askForShown()
            }
            if tells { onThicknessChanged() }
        }
    }
    /// The strip's depth or side changed with its look: its container lays it out again.
    var onThicknessChanged: () -> Void = {}
    /// Its inner edge dragged to another size, as it goes (`done` false) and once let go: the pane keeps the last.
    var onResize: (_ size: Int, _ done: Bool) -> Void = { _, _ in }

    /// Where `count` tags go in `place`: its top right corner, on a dark backdrop, whatever the place draws, so the
    /// tags along the strip line up, as a file's icon fills its place and a picture may not.
    static func tagBackdrop(in place: NSRect, count: Int) -> NSRect {
        let width = TagDotsView.width(count: count) + tagPadding * 2
        let height = TagDotsView.diameter + tagPadding * 2
        return NSRect(x: place.maxX - tagInset - width, y: place.minY + tagInset, width: width, height: height)
    }

    /// Between the tags' backdrop and the place's corner.
    static let tagInset: CGFloat = 6
    /// Between the tags and the edge of their backdrop.
    static let tagPadding: CGFloat = 3

    /// A file was clicked: its place in `items`, and how.
    var onChoose: (Int, FilmstripClick) -> Void = { _, _ in }
    /// A file was right-clicked, by its place in `items`: its menu.
    var onMenu: (Int) -> NSMenu? = { _ in nil }
    /// The strip's empty part was right-clicked, past its files, above or below them: the list's background menu.
    var onBackgroundMenu: () -> NSMenu? = { nil }
    /// An item was double-clicked, by its place in `items`, after its first click chose it; whether ⌥ was held.
    var onOpen: (_ index: Int, _ option: Bool) -> Void = { _, _ in }
    /// An item was pressed and the pointer moved away with the button down: a drag of it, or of the selection it was
    /// in before the press (`selected`), begins from the event; whether a drag session began.
    var onBeginDrag: (_ index: Int, _ event: NSEvent, _ selected: Bool) -> Bool = { _, _, _ in false }
    /// The places on screen, and a screen's width either side, as they come into view: their tags are asked for.
    var onShown: (Range<Int>) -> Void = { _ in }
    /// The item at a path cut or copied to Browsey's clipboard, which its place shows as a list's item does.
    var clipboardMark: (DiskPath) -> ContentClipboardMark? {
        get { strip.clipboardMark }
        set { strip.clipboardMark = newValue }
    }
    private let scroll = NSScrollView()
    private let strip = FilmstripStrip()

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityIdentifier("textViewer.filmstrip")
        scroll.documentView = strip
        scroll.autohidesScrollers = true
        setUpScroll()
        scroll.drawsBackground = false
        scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentView.postsBoundsChangedNotifications = true
        addSubview(scroll)
        visibleArea = VisibleAreaWatch(scroll) { [weak self] in self?.layoutStrip() }
        strip.look = look
        strip.onChoose = { [weak self] index, click in self?.onChoose(index, click) }
        strip.onMenu = { [weak self] index in self?.onMenu(index) }
        strip.onBackgroundMenu = { [weak self] in self?.onBackgroundMenu() }
        strip.onOpen = { [weak self] index, option in self?.onOpen(index, option) }
        strip.onBeginDrag = { [weak self] index, event, selected in self?.onBeginDrag(index, event, selected) ?? false }
        // Only while the strip shows: hidden (F off), its places' tags aren't asked for.
        strip.onShown = { [weak self] range in
            guard let self, !self.isHidden else { return }
            self.onShown(range)
        }
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scroll.contentView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The scroll view scrolls along the strip only: sideways at the bottom, as Finder's Gallery strip does, up and down
    /// on the right.
    private func setUpScroll() {
        scroll.hasHorizontalScroller = !isVertical
        scroll.hasVerticalScroller = isVertical
        scroll.horizontalScrollElasticity = isVertical ? .none : .allowed
        scroll.verticalScrollElasticity = isVertical ? .allowed : .none
    }

    override var isFlipped: Bool { true }

    // MARK: Along and across

    /// Where `rect` starts along the strip, and how long it is; where an item ends is `itemEnd`.
    private func start(_ rect: NSRect) -> CGFloat { isVertical ? rect.minY : rect.minX }
    private func length(_ rect: NSRect) -> CGFloat { isVertical ? rect.height : rect.width }

    var items: [FilmstripItem] { strip.items }
    var current: Int? { strip.current }

    /// The picture of the item at `path` as its place draws it, and where, in the window's coordinates: what Quick
    /// Look zooms out of and a popover for the item hangs from. Nil where the strip doesn't show it on screen (hidden,
    /// another folder's item, scrolled out of view).
    func windowPicture(of path: DiskPath) -> (rect: NSRect, image: NSImage)? {
        guard !isHidden, window != nil else { return nil }
        let shown = path
        guard let index = strip.items.firstIndex(where: { $0.path == shown }) else { return nil }
        let place = strip.rect(of: index)
        guard strip.visibleRect.intersects(place) else { return nil }
        let item = strip.items[index]
        let image = strip.picture(of: item)
        return (strip.convert(strip.pictureRect(image, of: item, in: place), to: nil), image)
    }

    /// What is cut or copied changed: the places on screen are drawn again with their marks.
    func clipboardMarksChanged() { strip.needsDisplay = true }

    /// The app's theme or accent changed: the names and the selection's pills, drawn in their colors, are drawn again.
    func themeChanged() { strip.needsDisplay = true }

    /// Where an item cut or copied shows its badge in `place`: its bottom right corner, the tags having the top right.
    static func clipboardBadge(in place: NSRect) -> NSRect {
        let side = clipboardBadgeSide
        return NSRect(x: place.maxX - tagInset - side, y: place.maxY - tagInset - side, width: side, height: side)
    }

    static let clipboardBadgeSide: CGFloat = 16

    /// The middle of the place of the item at `index`, in the window's coordinates, where a press on it goes.
    func windowPoint(of index: Int) -> NSPoint {
        let place = strip.rect(of: index)
        return strip.convert(NSPoint(x: place.midX, y: place.midY), to: nil)
    }

    /// The strip's own view, which takes the presses on its items.
    var pressTarget: NSView { strip }

    /// The place of the item under `point`, in the window's coordinates, the near half of the gap on either side with
    /// it; nil off the strip or past the items.
    func index(atWindowPoint point: NSPoint) -> Int? {
        guard !isHidden, bounds.contains(convert(point, from: nil)) else { return nil }
        return strip.index(at: strip.convert(point, from: nil))
    }
    /// The places of the rest of the selection, ringed more lightly than the current one.
    var members: IndexSet { strip.members }

    /// The tags of the items at these places are now these: their dots are drawn again, nothing else changing (the
    /// previews, the scroll).
    func retag(_ changes: [(index: Int, colors: [FinderTagColor])]) { strip.retag(changes) }

    /// The place a drag of files is over, a folder taking them, and what a drop would do: drawn as a list draws its
    /// drop target; nil for none.
    var dropMark: (index: Int, state: DropTargetState)? {
        get { strip.dropMark }
        set { strip.dropMark = newValue }
    }
    /// The place of Compare's select, marked with a small "S"; nil outside Compare.
    var selectMark: Int? { strip.selectMark }

    /// What the strip is drawn on, for its names' color: nil for the window's own.
    var pictureBackground: PictureBackground? {
        get { strip.pictureBackground }
        set { strip.pictureBackground = newValue }
    }

    /// What is drawn behind the strip; nil for the viewer's own background.
    var background: NSColor? {
        didSet {
            wantsLayer = true
            layer?.backgroundColor = background?.cgColor
        }
    }

    /// The places kept on screen beyond the file shown on either side, as a step nears an edge.
    static let margin = 2

    /// The list of files shown anew is to have the file shown in its middle once the strip has its width.
    private var centersOnLayout = false

    /// The reading of the folder the list shown is of (`ContentPaneHost.readingGeneration`).
    private var shownReading: Int?

    /// Shows `items`, `current` ringed and brought on screen: a new list with the file shown in its middle. `members`:
    /// the places of the rest of the selection. `reading`: the reading of the folder they are of, the same for the
    /// same files filtered another way, nil where none is known.
    func show(
        _ items: [FilmstripItem], current: Int?, members: IndexSet = [], selectMark: Int? = nil, reading: Int? = nil
    ) {
        // Other items: a new list. Of the same folder (items came or went, another order, a filter), the previews of
        // the items still listed stay, and the file that was shown stays where it was on screen; of another, its
        // previews are asked for anew and the file shown is in its middle. The same items with other tags: their dots
        // drawn again, the previews and the scroll kept.
        let changed = !items.elementsEqual(strip.items) { $0.path == $1.path && $0.icon == $1.icon }
        var anchor: (path: DiskPath, offset: CGFloat)?
        var sameFolder = false
        if changed {
            let before = strip.items
            if let shown = strip.current, before.indices.contains(shown) {
                anchor = (before[shown].path, start(strip.rect(of: shown)) - start(scroll.contentView.bounds))
            }
            let listedBefore = Set(before.lazy.map(\.path))
            sameFolder = items.contains { listedBefore.contains($0.path) }
            // The same reading filtered another way, even to files none of which were listed (another tag, nothing
            // at all): the previews kept are of the files as they are.
            let filteredOnly = reading != nil && reading == shownReading
            strip.show(items, sameFolder: sameFolder || filteredOnly, filteredOnly: filteredOnly)
            // The same folder read again, or of no reading known: what it kept is checked against the files anew.
            if sameFolder, !filteredOnly { strip.readingChanged() }
            listsShown += 1
        } else {
            if items != strip.items { strip.retag(all: items) }
            // The same items of another reading of the folder, or of none known: they may have changed since, unseen.
            if reading != shownReading { strip.readingChanged() }
        }
        let moved = current != strip.current
        strip.current = current
        strip.members = members
        strip.selectMark = selectMark
        if changed {
            layoutStrip()
            if sameFolder, length(scroll.contentView.bounds) > 0, !centersOnLayout {
                if let anchor, let place = items.firstIndex(where: { $0.path == anchor.path }) {
                    move(to: start(strip.rect(of: place)) - anchor.offset, animated: false)
                }
                followCurrent()
            } else if !centersOnLayout {
                // Waiting for a new frame (another side): `layout` puts the file shown in its middle once it has it.
                centerCurrent()
            }
        } else if moved {
            followCurrent()
        }
        shownReading = reading
        // Before the strip has its width, the places it would ask for are the first ones, not those around the file
        // shown: it asks once laid out (`layout`).
        if !centersOnLayout { strip.askForShown() }
    }

    /// The files at `paths` (nil: any) may have changed on disk though nothing listed of them did: their previews are
    /// checked against them again, the ones kept shown until then.
    func filesChanged(_ paths: Set<DiskPath>?) { strip.picturesChanged(paths) }

    /// Rings `current` among the files shown already, and the rest of the selection at `members`, the strip moving only as
    /// the current one nears an edge: a step costs the same in a folder of thousands.
    func ring(_ current: Int?, members: IndexSet = [], selectMark: Int? = nil) {
        strip.members = members
        strip.selectMark = selectMark
        guard current != strip.current else { return }
        strip.current = current
        followCurrent()
        strip.askForShown()
    }

    private func layoutStrip() {
        let along = placesLength
        // The places' depth, without the room a legacy scroller takes beside them.
        let across = Self.thickness(for: look) - Self.border
        strip.frame =
            isVertical
            ? NSRect(x: 0, y: 0, width: across, height: max(along, scroll.bounds.height))
            : NSRect(x: 0, y: 0, width: max(along, scroll.bounds.width), height: across)
        strip.needsDisplay = true
        tellThicknessIfChanged()
    }

    /// The file shown in the middle, as far as the strip goes, at once; once the strip has a length, if it has none yet.
    private func centerCurrent() {
        guard let current = strip.current else {
            // Nothing to put in the middle: nothing waits for the strip's length either.
            centersOnLayout = false
            return
        }
        let visible = scroll.contentView.bounds
        guard length(visible) > 0 else {
            centersOnLayout = true
            return
        }
        centersOnLayout = false
        let place = strip.rect(of: current)
        move(to: (start(place) + itemEnd(place)) / 2 - length(visible) / 2, animated: false)
    }

    /// Where a place's item ends along the strip: on the right, its name below it is part of it.
    private func itemEnd(_ place: NSRect) -> CGFloat {
        isVertical ? place.maxY + Self.captionRoom(look.caption) : place.maxX
    }

    /// After a step, the strip moves only when the file shown comes within `margin` places of an edge, as far as
    /// keeps that many beside it, gliding there unless Reduce Motion is on.
    private func followCurrent() {
        guard let current = strip.current else { return }
        let visible = scroll.contentView.bounds
        guard length(visible) > 0 else { return centerCurrent() }
        let place = strip.rect(of: current)
        let itemLength = itemEnd(place) - start(place)
        let room = min(CGFloat(Self.margin) * Self.step(for: look), max(0, (length(visible) - itemLength) / 2))
        let (first, last) = (start(place) - room, itemEnd(place) + room)
        if first < start(visible) {
            move(to: first, animated: true)
        } else if last > start(visible) + length(visible) {
            move(to: last - length(visible), animated: true)
        }
    }

    /// Scrolls the strip to `offset` along it, held to how far it goes.
    private func move(to offset: CGFloat, animated: Bool) {
        let clip = scroll.contentView
        let along = max(0, min(offset, length(strip.frame) - length(clip.bounds)))
        let origin = isVertical ? NSPoint(x: 0, y: along) : NSPoint(x: along, y: 0)
        guard origin != clip.bounds.origin else { return }
        guard animated, !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion, window != nil else {
            clip.scroll(to: origin)
            scroll.reflectScrolledClipView(clip)
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.2
            context.allowsImplicitAnimation = true
            clip.animator().setBoundsOrigin(origin)
        } completionHandler: { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                self.scroll.reflectScrolledClipView(self.scroll.contentView)
            }
        }
    }

    /// Scrolled: the places now shown are asked for, unless the strip waits for its frame to put the file shown in its
    /// middle (a new side), when the old frame's would be the wrong ones.
    @objc private func scrolled() { if !centersOnLayout { strip.askForShown() } }

    override func layout() {
        super.layout()
        // Inside the line along its inner edge: its top at the bottom, its left on the right.
        scroll.frame =
            isVertical
            ? NSRect(x: Self.border, y: 0, width: max(0, bounds.width - Self.border), height: bounds.height)
            : NSRect(x: 0, y: Self.border, width: bounds.width, height: max(0, bounds.height - Self.border))
        layoutStrip()
        if centersOnLayout { centerCurrent() }
        // The previews of the places on screen are asked for once the strip has its size: shown first before it had
        // one, it would wait for a step to ask. Still without one, it asks for none.
        if !centersOnLayout { strip.askForShown() }
    }

    /// Shown again, it asks for the previews of its places once laid out at the size it has now (`layout`): hidden,
    /// it asked for none, and its places may have moved meanwhile (steps taken while it was off).
    override func viewDidUnhide() {
        super.viewDidUnhide()
        needsLayout = true
        if !centersOnLayout { strip.askForShown() }
    }

    /// Hidden (turned off, the bars hidden in full screen), it asks for nothing: what it asked for is taken back, and
    /// asked again as it shows.
    override func viewDidHide() {
        super.viewDidHide()
        strip.stopAsking()
    }

    override func draw(_ dirtyRect: NSRect) {
        ChromeColors.color(infoTheme.palette.borderLight).setFill()
        (isVertical
            ? NSRect(x: 0, y: 0, width: Self.border, height: bounds.height)
            : NSRect(x: 0, y: 0, width: bounds.width, height: Self.border)).fill()
    }

    // MARK: Its size, by its inner edge

    /// The band along the inner edge that drags it, in its own coordinates: the top at the bottom, the left on the right.
    private var edgeRect: NSRect {
        isVertical
            ? NSRect(x: 0, y: 0, width: Self.edgeGrip, height: bounds.height)
            : NSRect(x: 0, y: 0, width: bounds.width, height: Self.edgeGrip)
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // The edge is the strip's own, over the scroll view under its line.
        if !isHidden, let superview, edgeRect.contains(convert(point, from: superview)) { return self }
        return super.hitTest(point)
    }

    override func resetCursorRects() {
        addCursorRect(edgeRect, cursor: .frameResize(position: isVertical ? .left : .top, directions: .all))
    }

    /// Dragged toward the file shown the strip grows (up at the bottom, left on the right), away it shrinks, a point of
    /// size for a point dragged, within its sizes; it is drawn at each size as it goes, and the pane keeps the one let
    /// go at.
    override func mouseDown(with event: NSEvent) {
        guard edgeRect.contains(convert(event.locationInWindow, from: nil)) else { return super.mouseDown(with: event) }
        let vertical = isVertical
        // The window's own coordinates, unflipped: up is more, and so is right.
        func grown(_ point: NSPoint) -> CGFloat { vertical ? -point.x : point.y }
        let start = grown(event.locationInWindow)
        let startSize = look.size
        while let window, let next = PointerTracker.next(in: window, matching: [.leftMouseUp, .leftMouseDragged]) {
            let size = AppPreferenceLimits.clampFilmstripSize(Double(startSize) + grown(next.locationInWindow) - start)
            if size != look.size {
                look.size = size
                onResize(size, false)
            }
            if next.type == .leftMouseUp { break }
        }
        if look.size != startSize { onResize(look.size, true) }
    }

    /// The places of `count` that `shown`, a part of the strip, shows, and a screen's length either side, for places
    /// `step` points apart along it (down it where `vertical`): none past the last, where the strip is scrolled further
    /// than its places go (a list grown shorter, before the strip is laid out again).
    static func range(shown: NSRect, count: Int, step: CGFloat = place + gap, vertical: Bool = false) -> Range<Int> {
        guard count > 0 else { return 0..<0 }
        let (start, length) = vertical ? (shown.minY, shown.height) : (shown.minX, shown.width)
        let margin = max(length, 1)
        let first = min(count, max(0, Int(((start - margin - inset) / step).rounded(.down))))
        let last = min(count, Int(((start + length + margin - inset) / step).rounded(.up)) + 1)
        return first..<max(first, last)
    }

    /// The window's icons, which a file without a preview shows until one comes, or for good.
    var iconStore: FileIconStore? {
        get { strip.iconStore }
        set { strip.iconStore = newValue }
    }

    /// The place at `index`, in this view's coordinates, for a test.
    func placeRect(of index: Int) -> NSRect { strip.convert(strip.rect(of: index), to: self) }

    /// The part of this view its strip shows, under the line along its top, for a test.
    var shownRect: NSRect { scroll.convert(scroll.contentView.frame, to: self) }

    /// What the place at `index` draws now, for a test.
    func drawnPicture(at index: Int) -> NSImage { strip.picture(of: strip.items[index]) }

    /// The pictures of `changed` are made again: their sidecars changed (a RAW's turn).
    func picturesChanged(_ changed: Set<DiskPath>) { strip.picturesChanged(changed) }

    /// The previews drawn, for a test.
    var previewCount: Int { strip.previews.count }
    /// The files whose previews are kept, for a test.
    var previewPaths: Set<DiskPath> { Set(strip.previews.keys) }
    /// The places whose preview drawn is their store's last answer, not one shown meanwhile, for a test.
    var finalPreviewPaths: Set<DiskPath> { strip.finalPreviewPaths }
    /// What the strip's previews are checked against their files for, for a test.
    var listingForTests: NSObject { strip.listing }
    /// The places a ring's change drew again, in order, for a test, since `forgetRedrawn`, which starts the count: in
    /// the app nothing is kept of them.
    var placesRedrawn: [Int] { strip.redrawn ?? [] }
    func forgetRedrawn() { strip.redrawn = [] }
    /// How many lists of files it was given, for a test: a step among the same files gives none.
    private(set) var listsShown = 0
}

/// The strip itself: the places it shows, drawn in one pass, with their previews and their names as they come.
private final class FilmstripStrip: NSView, NSViewToolTipOwner {
    var clipboardMark: (DiskPath) -> ContentClipboardMark? = { _ in nil }
    /// The size of its places and its captions.
    var look = FilmstripLook.first {
        didSet {
            guard look != oldValue else { return }
            // Previews made for another size are drawn until those of this one come, asked for as their places show.
            if pixelSize(of: look) != pixelSize(of: oldValue) {
                for handle in loads.values { handle.cancel() }
                loads = [:]
                outdated = Set(previews.keys)
            }
            tipsShown = nil
            needsDisplay = true
        }
    }
    /// A place's side.
    private var place: CGFloat { CGFloat(look.size) }
    /// Its places run down it, on the Viewer's right.
    private var vertical: Bool { look.side.isVertical }
    /// From one place to the next along it.
    private var step: CGFloat { FilmstripView.step(for: look) }
    /// Where `point` is along the strip.
    private func along(_ point: NSPoint) -> CGFloat { vertical ? point.y : point.x }
    /// The previews kept that were made for another size of place, drawn until their own size's come.
    private var outdated: Set<DiskPath> = []

    private func pixelSize(of look: FilmstripLook) -> Int { ThumbnailStore.pixelSize(forIconSize: Double(look.size)) }
    var items: [FilmstripItem] = [] {
        didSet {
            guard !retagging else { return }
            tags = [:]
            tipsShown = nil
            dropMark = nil
            for handle in loads.values { handle.cancel() }
            loads = [:]
            for handle in iconLoads.values { handle.cancel() }
            iconLoads = [:]
            guard keepsListing else {
                previews = [:]
                standIns = []
                outdated = []
                listing = NSObject()
                return
            }
            // The same folder: the previews of the items still listed stay, checked against their files as the
            // folder's changes say (`picturesChanged`), not each again as for a folder read anew.
            // One of another kind at the same path (a file replaced by a folder) has none of the old one's.
            let before = Dictionary(oldValue.lazy.map { ($0.path, $0.icon) }) { first, _ in first }
            let listed = Set(items.lazy.filter { before[$0.path] == $0.icon }.map(\.path))
            previews = previews.filter { listed.contains($0.key) }
            standIns = standIns.filter { listed.contains($0) }
            outdated = outdated.filter { listed.contains($0) }
        }
    }

    /// Items given anew of the folder shown already, whose previews stay (`show(_:sameFolder:)`).
    private var keepsListing = false
    /// The folder was read again: the strip checks its previews against the files for the new reading, as the list's
    /// views do (`ContentPaneHost.readingGeneration`), keeping each on screen until its check answers. Its places ask
    /// as it shows them, once placed (`FilmstripView.show`, `layout`). A filter changed afterwards keeps that reading's
    /// checks.
    func readingChanged() {
        for handle in loads.values { handle.cancel() }
        loads = [:]
        listing = NSObject()
        outdated.formUnion(previews.keys)
    }

    /// Shows `next`: of the folder shown already (`sameFolder`), keeping the previews of the items still listed;
    /// otherwise as a new list, each preview asked for anew and checked against its file. `filteredOnly`: the same
    /// reading of the folder filtered another way, whose items are the files they were.
    func show(_ next: [FilmstripItem], sameFolder: Bool, filteredOnly: Bool = false) {
        // An item that came, of a name not listed before or listed as another kind, may be another file than one
        // that had that name (one moved to the Trash and another put in its place): its preview kept is checked
        // against it, as for a folder read anew. A filter changed alone brings back the files it hid as they were,
        // but for those not shown since the folder was last read, which may have changed before that, unseen.
        if sameFolder, !filteredOnly {
            let before = Dictionary(items.lazy.map { ($0.path, $0.icon) }) { first, _ in first }
            let came = Set(next.lazy.filter { before[$0.path] != $0.icon }.map { $0.path })
            if !came.isEmpty { store.markChanged(came) }
        }
        keepsListing = sameFolder
        items = next
        keepsListing = false
    }
    var iconStore: FileIconStore?
    // A step redraws the two places whose ring changed, not every place on screen.
    var current: Int? {
        didSet { if current != oldValue { redraw([oldValue, current]) } }
    }
    var members: IndexSet = [] {
        didSet { if members != oldValue { redraw(members.symmetricDifference(oldValue).map { $0 }) } }
    }
    var selectMark: Int? {
        didSet { if selectMark != oldValue { redraw([oldValue, selectMark]) } }
    }

    /// Draws again the places at `indices`, with their names and pills.
    private func redraw(_ indices: [Int?]) {
        for index in indices.compactMap({ $0 }) where items.indices.contains(index) {
            setNeedsDisplay(takesPresses(index).insetBy(dx: -2, dy: -2))
            redrawn?.append(index)
        }
    }

    /// The places a ring's change drew again, for a test that asked for them; nil, and nothing kept, otherwise.
    var redrawn: [Int]?
    /// The tags of places read after the items were given, by place: drawn in place of the items' own.
    private var tags: [Int: [FinderTagColor]] = [:]
    /// The items given anew with only their tags changed: nothing they had (previews, loads) is let go.
    private var retagging = false
    var dropMark: (index: Int, state: DropTargetState)? {
        didSet {
            guard dropMark?.index != oldValue?.index || dropMark?.state != oldValue?.state else { return }
            for index in [oldValue?.index, dropMark?.index].compactMap({ $0 }) where items.indices.contains(index) {
                setNeedsDisplay(rect(of: index).insetBy(dx: -2, dy: -2))
            }
        }
    }

    func retag(_ changes: [(index: Int, colors: [FinderTagColor])]) {
        for change in changes where items.indices.contains(change.index) {
            tags[change.index] = change.colors
            setNeedsDisplay(rect(of: change.index).insetBy(dx: -2, dy: -2))
        }
    }

    func retag(all next: [FilmstripItem]) {
        retagging = true
        items = next
        retagging = false
        tags = [:]
        needsDisplay = true
    }
    var onChoose: (Int, FilmstripClick) -> Void = { _, _ in }
    var onMenu: (Int) -> NSMenu? = { _ in nil }
    var onBackgroundMenu: () -> NSMenu? = { nil }
    var onOpen: (Int, Bool) -> Void = { _, _ in }
    var onBeginDrag: (Int, NSEvent, Bool) -> Bool = { _, _, _ in false }
    var onShown: (Range<Int>) -> Void = { _ in }
    private(set) var previews: [DiskPath: NSImage] = [:]
    /// The places whose preview drawn is the Preview views', until the strip's own comes.
    private var standIns: Set<DiskPath> = []
    /// The places whose preview drawn is their store's last answer.
    var finalPreviewPaths: Set<DiskPath> { Set(previews.keys).subtracting(standIns).subtracting(outdated) }
    /// The icons of the kinds of file in the strip, by extension.
    private var icons: [String: NSImage] = [:]
    private var loads: [DiskPath: LoadHandle] = [:]
    /// The icons asked of the window's store, by their key in it.
    /// By the icon's cache key, byte for byte (as `FileIconStore` keys it): an item's own icon holds its path.
    private var iconLoads: [NameKeys.Exact: LoadHandle] = [:]
    /// Stands for this list of files in the previews' cache, which checks a preview against its file once for it.
    private(set) var listing = NSObject()
    private var store: ThumbnailStore { IconThumbnails.store }

    isolated deinit {
        for handle in loads.values { handle.cancel() }
        for handle in iconLoads.values { handle.cancel() }
    }

    /// Whether it may ask for previews now: not while it, or the Viewer around it, is hidden.
    private var asks: Bool { !isHiddenOrHasHiddenAncestor }

    /// Hidden: what it asked for is taken back, the previews it has kept. The places shown ask again as it shows
    /// (`askForShown`), for those it has none of or has only a stand-in or another size's of.
    func stopAsking() {
        for handle in loads.values { handle.cancel() }
        loads = [:]
        for handle in iconLoads.values { handle.cancel() }
        iconLoads = [:]
    }

    override var isFlipped: Bool { true }

    func rect(of index: Int) -> NSRect {
        let along = FilmstripView.inset + CGFloat(index) * step
        return vertical
            ? NSRect(x: FilmstripView.padding, y: along, width: place, height: place)
            : NSRect(x: along, y: FilmstripView.padding, width: place, height: place)
    }

    /// The places on screen, and a screen's width either side: what the strip's scroll view shows of it, which is
    /// known before the strip is in a window or shown.
    private var shownRange: Range<Int> {
        FilmstripView.range(
            shown: (superview as? NSClipView)?.bounds ?? visibleRect, count: items.count, step: step, vertical: vertical
        )
    }

    /// Asks for the previews of the places shown, and takes back those asked for places scrolled away from. The
    /// previews of places scrolled away from are let go: the previews' cache keeps them under its budget, and gives
    /// one back at once when its place comes on screen again.
    func askForShown() {
        guard asks else { return }
        let range = shownRange
        if !range.isEmpty { onShown(range) }
        let wanted = Set(items[range].map(\.path))
        for (path, handle) in loads where !wanted.contains(path) {
            handle.cancel()
            loads[path] = nil
        }
        if previews.keys.contains(where: { !wanted.contains($0) }) {
            previews = previews.filter { wanted.contains($0.key) }
            outdated = outdated.filter { wanted.contains($0) }
            standIns = standIns.filter { wanted.contains($0) }
        }
        let size = pixelSize(of: look)
        // The places on screen first, outward from the file shown (or from the nearest place on screen to it), then
        // those either side of the screen: the store makes them in the order asked.
        let clip = (superview as? NSClipView)?.bounds ?? visibleRect
        let (clipStart, clipEnd) = vertical ? (clip.minY, clip.maxY) : (clip.minX, clip.maxX)
        let first = max(range.lowerBound, Int(((clipStart - FilmstripView.inset) / step).rounded(.down)))
        let last = min(range.upperBound - 1, Int(((clipEnd - FilmstripView.inset) / step).rounded(.down)))
        let onScreen = first <= last ? first...last : nil
        let middle =
            onScreen.map { screen in
                current.map { min(max($0, screen.lowerBound), screen.upperBound) } ?? screen.lowerBound
            } ?? range.lowerBound
        let order = range.sorted {
            let (a, b) = (onScreen?.contains($0) == true, onScreen?.contains($1) == true)
            return a != b ? a : abs($0 - middle) < abs($1 - middle)
        }
        let space = ScreenColorSpace.of(window)
        let listing = self.listing
        for index in order
        where
            (previews[items[index].path] == nil || outdated.contains(items[index].path)
            || standIns.contains(items[index].path)) && loads[items[index].path] == nil
        {
            let item = items[index]
            let answered = AnsweredAtOnce()
            loads[item.path] = store.load(
                path: item.path, kind: item.kind, size: size, shownIn: space, listing: listing
            ) {
                [weak self] picture, final in
                if final { answered.value = true }
                guard let self, self.items.indices.contains(index), self.items[index].path == item.path else { return }
                self.take(picture, final: final, for: item.path, at: index)
            }
            // The Preview views' own preview of it, kept already, is drawn until the strip's comes, rather than its
            // kind's icon: coming from Preview Grid or Rows, the strip's first frame has the pictures. Only while the
            // strip's own is being made: a file the store makes none of keeps its icon, and so does one it said at
            // once it has none of.
            if previews[item.path] == nil, !answered.value, store.wasAsked(path: item.path),
                let kept = PreviewThumbnails.store.loadedPicture(forPath: item.path)
            {
                previews[item.path] = kept.image
                standIns.insert(item.path)
            }
        }
        if range != drawnRange {
            drawnRange = range
            needsDisplay = true
        }
        showTips(range)
    }

    // MARK: Names on hover

    /// The places whose names show on hover, and at what size: given again only when either changes.
    private var tipsShown: (range: Range<Int>, size: Int)?

    /// Each place of `range` shows its item's name on hover, whatever the captions show: a strip's places are small,
    /// and a name below or on top is cut short in the middle.
    private func showTips(_ range: Range<Int>) {
        if let tipsShown, tipsShown.range == range, tipsShown.size == look.size { return }
        tipsShown = (range, look.size)
        removeAllToolTips()
        for index in range { addToolTip(takesPresses(index), owner: self, userData: nil) }
    }

    /// The name of the item at `index`, as its caption and its tip show it.
    func name(at index: Int) -> String { items[index].path.name }

    func view(
        _ view: NSView, stringForToolTip tag: NSView.ToolTipTag, point: NSPoint, userData data: UnsafeMutableRawPointer?
    ) -> String {
        index(at: point).map(name(at:)) ?? ""
    }

    /// The previews of `changed` are asked for again: those on screen now, the old ones shown until the new come, and
    /// the others once they come on screen.
    func picturesChanged(_ changed: Set<DiskPath>?) {
        // Their files didn't change, only what is beside them: the previews kept are checked again all the same. Nil:
        // any file may have, and the strip keeps previews only of the places shown, which are asked for again.
        store.markChanged(changed)
        func isChanged(_ path: DiskPath) -> Bool { changed?.contains(path) ?? true }
        for (path, handle) in loads where isChanged(path) {
            handle.cancel()
            loads[path] = nil
        }
        let range = shownRange
        if let changed {
            for (index, item) in items.enumerated()
            where !range.contains(index) && changed.contains(item.path) {
                previews[item.path] = nil
                outdated.remove(item.path)
            }
        } else {
            let shown = Set(items[range].lazy.map(\.path))
            previews = previews.filter { shown.contains($0.key) }
            outdated = outdated.filter { shown.contains($0) }
        }
        let size = pixelSize(of: look)
        let space = ScreenColorSpace.of(window)
        let listing = self.listing
        for index in range where isChanged(items[index].path) {
            let item = items[index]
            // The old one is kept and marked until the new one comes: hidden, it is asked for again as the strip
            // shows, as it is if the strip is hidden before the answer.
            if previews[item.path] != nil { outdated.insert(item.path) }
            guard asks else { continue }
            loads[item.path] = store.load(
                path: item.path, kind: item.kind, size: size, shownIn: space, listing: listing
            ) {
                [weak self] picture, final in
                guard let self, self.items.indices.contains(index), self.items[index].path == item.path else { return }
                self.take(picture, final: final, for: item.path, at: index)
            }
        }
    }

    /// Takes an answer of the store for the place at `index`. The last answer (`final`) lets the place's marks go: its
    /// own preview, or none, for which the kind's icon is drawn. One before it (the picture kept from before, a smaller
    /// one, another reading's) is drawn meanwhile, the place still marked, so a strip hidden before the end asks again
    /// as it shows.
    private func take(_ picture: ThumbnailPicture?, final: Bool, for path: DiskPath, at index: Int) {
        if final {
            standIns.remove(path)
            outdated.remove(path)
        } else if picture != nil {
            outdated.insert(path)
        }
        if let picture {
            previews[path] = picture.image
        } else if final, previews[path] != nil {
            previews[path] = nil
        } else {
            return
        }
        setNeedsDisplay(rect(of: index).insetBy(dx: -4, dy: -4))
    }

    /// The places drawn last, to draw again only once others come on screen.
    private var drawnRange = 0..<0

    override func draw(_ dirtyRect: NSRect) {
        // The accent Settings chose, as the selection's pill and the badges are drawn in: the system's unless one is.
        let accent = NSColor(AppearanceModel.shared.theme.accent.solidButton)
        for index in shownRange {
            let place = rect(of: index)
            // With its name below and its pill, which reach past the place.
            guard takesPresses(index).intersects(dirtyRect) else { continue }
            let item = items[index]
            let drop = dropMark.flatMap { $0.index == index ? $0.state : nil }
            if let drop {
                let look = DropHighlight.iconLook(drop, theme: AppearanceModel.shared.theme)
                NSColor(look.fill).setFill()
                NSBezierPath(roundedRect: place, xRadius: 6, yRadius: 6).fill()
            }
            let picture = picture(of: item)
            let drawn = pictureRect(picture, of: item, in: place)
            // Cut looks taken out already, as in the other views.
            let mark = clipboardMark(item.path)
            let fraction = mark == .cut ? CGFloat(ClipboardLayout.Mark.cutIconAlpha) : 1
            var drawable = picture
            if previews[item.path] == nil {
                let scale = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
                let side = IconPictureView.quantizedPixelSide(
                    Int(ceil(max(drawn.width, drawn.height) * scale)))
                if let cg = IconPictures.rasterizeSync(picture, side: side, appearance: effectiveAppearance) {
                    drawable = NSImage(cgImage: cg, size: drawn.size)
                }
            }
            drawable.draw(
                in: drawn, from: .zero, operation: .sourceOver, fraction: fraction, respectFlipped: true, hints: nil)
            if index == current {
                let ring = NSBezierPath(roundedRect: place.insetBy(dx: 1, dy: 1), xRadius: 5, yRadius: 5)
                ring.lineWidth = 2.5
                accent.setStroke()
                ring.stroke()
            } else if members.contains(index) {
                // Another of the selection, not the lead: the accent's ring, thinner and lighter.
                let ring = NSBezierPath(roundedRect: place.insetBy(dx: 1.5, dy: 1.5), xRadius: 5, yRadius: 5)
                ring.lineWidth = 1.5
                accent.withAlphaComponent(0.55).setStroke()
                ring.stroke()
            }
            drawCaption(at: index, place: place)
            if index == selectMark { drawSelectMark(in: place, accent: accent) }
            if let drop {
                let look = DropHighlight.iconLook(drop, theme: AppearanceModel.shared.theme)
                let edge = NSBezierPath(
                    roundedRect: place.insetBy(dx: look.edgeWidth / 2, dy: look.edgeWidth / 2), xRadius: 6, yRadius: 6)
                edge.lineWidth = look.edgeWidth
                NSColor(look.edge).setStroke()
                edge.stroke()
            }
            let tagColors = tags[index] ?? item.tagColors
            // On the place's corner, whatever it draws. The dots are round, so drawn in the flipped strip they look as
            // they would upright.
            if !tagColors.isEmpty,
                let dots = TagDotsView.picture(
                    tagColors, scale: window?.backingScaleFactor ?? 2, appearance: effectiveAppearance)
            {
                let backdrop = FilmstripView.tagBackdrop(in: place, count: tagColors.count)
                NSColor.black.withAlphaComponent(0.35).setFill()
                NSBezierPath(roundedRect: backdrop, xRadius: backdrop.height / 2, yRadius: backdrop.height / 2).fill()
                let padding = FilmstripView.tagPadding
                NSGraphicsContext.current?.cgContext.draw(
                    dots, in: backdrop.insetBy(dx: padding, dy: padding))
            }
            if let mark { drawClipboardBadge(mark, in: place) }
        }
    }

    // MARK: Captions

    /// The names' text, as the preview views write theirs a size smaller, a strip's places being small: on one line
    /// cut short in the middle as Finder cuts a name, or on up to two, line 1 wrapped and line 2 cut short in the
    /// middle as Finder does.
    private static let captionFont = ThemeFonts.sans(11)
    /// The height of a line of the names' text, as the text system lays a line out (its leading with it), so two
    /// lines fit two of them.
    static let textLine = ceil(NSLayoutManager().defaultLineHeight(for: captionFont))
    /// How far the pill reaches past the name on each side and above and below it, and its corners.
    private static let pillPadding = (x: CGFloat(3), y: CGFloat(1.5))
    private static let pillRadius: CGFloat = 4
    /// The room above a name, between it and its place.
    private static let captionGap: CGFloat = 3

    /// The room the names take under the places: their lines and the pill's padding, and the room above them; the
    /// strip's own padding below, so a name has as much room under it as above.
    static func captionRoom(_ caption: FilmstripCaption) -> CGFloat {
        guard caption != .none else { return 0 }
        return captionGap + CGFloat(caption.lineCount) * textLine + 2 * pillPadding.y
    }

    private static func captionParagraph(_ caption: FilmstripCaption) -> NSParagraphStyle {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = caption == .twoLines ? .byWordWrapping : .byTruncatingMiddle
        paragraph.alignment = .center
        return paragraph
    }
    private static let oneLineParagraph = captionParagraph(.oneLine)
    private static let twoLinesParagraph = captionParagraph(.twoLines)

    /// What the strip is drawn on, for the names' color: light over Neutral Gray and Black; nil for the window's own.
    var pictureBackground: PictureBackground? {
        didSet { if pictureBackground != oldValue, look.caption != .none { needsDisplay = true } }
    }

    /// Where a place draws `picture`: in its middle, a little inside it.
    func pictureRect(_ picture: NSImage, of item: FilmstripItem, in place: NSRect) -> NSRect {
        Self.fitted(picture.size, in: place.insetBy(dx: 3, dy: 3))
    }

    /// The name of the item at `index` below its place, in the colors a preview view's caption below has: the
    /// theme's text, light over grey or black, and a selected item's on the accent's pill, in its text color.
    private func drawCaption(at index: Int, place: NSRect) {
        let lines = look.caption.lineCount
        guard lines > 0 else { return }
        let theme = AppearanceModel.shared.theme
        let selected = index == current || members.contains(index)
        let pill =
            selected
            ? GridSelectionColors.make(theme: theme, selected: true, paneFocused: true, windowActive: true) : nil
        // Light where the strip is dark and the theme isn't: over grey or black, and a picture in full screen.
        let darkStrip = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let plain: NSColor =
            if let background = pictureBackground, background.wantsLightText {
                background.lightText(alpha: 0.96)
            } else if darkStrip, !theme.isDark {
                .white.withAlphaComponent(0.96)
            } else {
                NSColor(theme.palette.textPrimary)
            }
        let color = pill.map { NSColor($0.text) } ?? plain
        let paragraph = lines == 2 ? Self.twoLinesParagraph : Self.oneLineParagraph
        let attributes: [NSAttributedString.Key: Any] = [
            .font: Self.captionFont, .foregroundColor: color, .paragraphStyle: paragraph,
        ]
        // As wide as the name, at most the place and half the gap either side less a point, so two selected side by
        // side keep their pills apart, less the pill's padding; on the right, the place and the strip's room either
        // side of it less a point. As tall as its lines, one or two.
        let beside = vertical ? 2 * FilmstripView.padding : FilmstripView.gap
        let room = place.width + beside - 2 - 2 * Self.pillPadding.x
        let rawName = name(at: index)
        let shownName =
            lines == 2
            ? IconLabelText.fitLines(
                name: rawName, fontSize: Double(Self.captionFont.pointSize), textWidth: Double(room.rounded(.down))
            ).multilineText
            : ShortenedName.singleLine(rawName)
        let name = NSAttributedString(string: shownName, attributes: attributes)
        // Laid out whole at that width: the widest line, and how many lines a name takes, two at most shown.
        let measured =
            lines == 2
            ? name.boundingRect(
                with: NSSize(width: room, height: .greatestFiniteMagnitude), options: [.usesLineFragmentOrigin]
            ).size : name.size()
        let width = min(ceil(measured.width), room)
        let height = min(CGFloat(lines), max(1, (ceil(measured.height) / Self.textLine).rounded())) * Self.textLine
        let text = NSRect(
            x: place.midX - width / 2, y: place.maxY + Self.captionGap + Self.pillPadding.y, width: width,
            height: height)
        if let background = pill?.background {
            NSColor(background).setFill()
            // On whole pixels, so its edges are crisp at any scale: a centred name of odd width puts them on halves.
            let shape = backingAlignedRect(
                text.insetBy(dx: -Self.pillPadding.x, dy: -Self.pillPadding.y), options: .alignAllEdgesNearest)
            NSBezierPath(roundedRect: shape, xRadius: Self.pillRadius, yRadius: Self.pillRadius).fill()
        }
        // A little taller than its lines, as lines that fill a rect to the point aren't all laid out in it.
        var drawn = text
        drawn.size.height += 2
        name.draw(with: drawn, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// The badge of an item cut or copied, as the Icons view's (`ClipboardBadgeView`): the scissors or the copy glyph
    /// in the accent on a circle of the background, ringed in the accent.
    private func drawClipboardBadge(_ mark: ContentClipboardMark, in place: NSRect) {
        let theme = AppearanceModel.shared.theme
        let style = IconItemStyle.standard
        let badge = FilmstripView.clipboardBadge(in: place)
        let border = CGFloat(style.badgeBorderWidth)
        let circle = NSBezierPath(ovalIn: badge.insetBy(dx: border / 2, dy: border / 2))
        NSColor(theme.palette.bgBase).setFill()
        circle.fill()
        circle.lineWidth = border
        NSColor(theme.accent.solidButton.withAlpha(style.badgeBorderAlpha)).setStroke()
        circle.stroke()
        let glyph = min(CGFloat(style.badgeGlyphSize), badge.width - 6)
        let box = NSRect(x: badge.midX - glyph / 2, y: badge.midY - glyph / 2, width: glyph, height: glyph)
        let accent = NSColor(theme.accent.solidButton)
        guard let image = badgeGlyph(mark, side: glyph, accent: accent) else { return }
        SymbolGlyph.draw(image, in: box, color: accent)
    }

    /// The badges' glyphs, made once for an accent and a size: the strip draws every place on screen each frame it
    /// scrolls, and a symbol made for each would be made again and again.
    private var badgeGlyphs: [ContentClipboardMark: NSImage] = [:]
    private var badgeGlyphsAre: (accent: NSColor, side: CGFloat)?

    private func badgeGlyph(_ mark: ContentClipboardMark, side: CGFloat, accent: NSColor) -> NSImage? {
        if badgeGlyphsAre.map({ $0.accent != accent || $0.side != side }) ?? true {
            badgeGlyphs = [:]
            badgeGlyphsAre = (accent, side)
        }
        if let kept = badgeGlyphs[mark] { return kept }
        let made = SymbolGlyph.tinted(
            (mark == .cut ? CommandIcon.cut : .copy).symbolName, pointSize: side, color: accent)
        badgeGlyphs[mark] = made
        return made
    }

    /// Compare's select: a small "S" on the accent in the place's top left corner, as Lightroom marks its select, the
    /// candidate having the accent's ring.
    private func drawSelectMark(in place: NSRect, accent: NSColor) {
        let side: CGFloat = 16
        let badge = NSRect(x: place.minX + 2, y: place.minY + 2, width: side, height: side)
        accent.setFill()
        NSBezierPath(roundedRect: badge, xRadius: 4, yRadius: 4).fill()
        // White on the accent, black on a light one (Yellow), as the system writes on an accent.
        let rgb = accent.usingColorSpace(.sRGB)
        let light = rgb.map { 0.2126 * $0.redComponent + 0.7152 * $0.greenComponent + 0.0722 * $0.blueComponent > 0.6 }
        let letter = NSAttributedString(
            string: "S",
            attributes: [
                .font: NSFont.systemFont(ofSize: 11, weight: .bold),
                .foregroundColor: light == true ? NSColor.black : NSColor.white,
            ])
        let size = letter.size()
        letter.draw(at: NSPoint(x: badge.midX - size.width / 2, y: badge.midY - size.height / 2))
    }

    /// What a place draws: the file's preview, or its icon.
    func picture(of item: FilmstripItem) -> NSImage { previews[item.path] ?? icon(of: item) }

    /// The icon of a file, drawn until its preview comes or where it has none: the one the Icons view draws, from the
    /// window's store, whose kinds share an icon; the icon of its kind while that is read.
    private func icon(of item: FilmstripItem) -> NSImage {
        if let iconStore {
            let request = IconRequest(entry: item.icon)
            switch iconStore.lookup(request) {
            case .image(let image): return image
            case .missing where iconLoads[NameKeys.Exact(request.cacheKey)] == nil:
                let key = NameKeys.Exact(request.cacheKey)
                let handle = iconStore.load(request) { [weak self] _ in
                    guard let self else { return }
                    self.iconLoads[key] = nil
                    self.needsDisplay = true
                }
                // A load that finished at once has nothing left to take back.
                if case .missing = iconStore.lookup(request) { iconLoads[key] = handle }
            case .missing, .none: break
            }
        }
        return kindIcon(of: item.path)
    }

    /// The icon of a file's kind: looked up once for each extension, not for each place each time the strip is drawn.
    private func kindIcon(of path: DiskPath) -> NSImage {
        let fileExtension = String(path.ext.dropFirst()).lowercased()
        if let known = icons[fileExtension] { return known }
        let icon = NSWorkspace.shared.icon(for: UTType(filenameExtension: fileExtension) ?? .data)
        icons[fileExtension] = icon
        return icon
    }

    /// `size` shrunk or grown to fit `rect`, in its middle.
    fileprivate static func fitted(_ size: NSSize, in rect: NSRect) -> NSRect {
        guard size.width > 0, size.height > 0 else { return rect }
        let scale = min(rect.width / size.width, rect.height / size.height)
        let fitted = NSSize(width: size.width * scale, height: size.height * scale)
        return NSRect(
            x: rect.midX - fitted.width / 2, y: rect.midY - fitted.height / 2, width: fitted.width,
            height: fitted.height)
    }

    /// A press chooses at once, as a list's does, but a plain press on one of several selected waits for the button
    /// to go up, so the whole selection can be dragged; the pointer moved with the button down drags the selection, or
    /// the item pressed alone.
    override func mouseDown(with event: NSEvent) {
        // ⌃-click is a right-click, as in a list.
        if event.modifierFlags.contains(.control) {
            if let menu = menu(for: event) { NSMenu.popUpContextMenu(menu, with: event, for: self) }
            return
        }
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return }
        // The second click of a plain double-click opens what the first chose, as a list's does; ⌥ makes the other
        // choice of Opening Files once, as there.
        let click = FilmstripClick(event.modifierFlags)
        if event.clickCount == 2, click == .plain { return onOpen(index, event.modifierFlags.contains(.option)) }
        let selected = index == current || members.contains(index)
        let waits = click == .plain && selected && !members.isEmpty
        if !waits { onChoose(index, click) }
        let start = event.locationInWindow
        while let window, let next = PointerTracker.next(in: window, matching: [.leftMouseUp, .leftMouseDragged]) {
            guard next.type == .leftMouseDragged else {
                if waits { onChoose(index, click) }
                return
            }
            let here = next.locationInWindow
            if hypot(here.x - start.x, here.y - start.y) >= DragSelection.threshold {
                _ = onBeginDrag(index, next, selected)
                return
            }
        }
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        guard let index = index(at: convert(event.locationInWindow, from: nil)) else { return onBackgroundMenu() }
        return onMenu(index)
    }

    /// What takes presses for the item at `index`: its place, the near half of the gap on either side along the strip
    /// and the room either side across it, its name below with it.
    private func takesPresses(_ index: Int) -> NSRect {
        let half = FilmstripView.gap / 2
        var rect = rect(of: index).insetBy(dx: vertical ? -FilmstripView.padding : -half, dy: vertical ? -half : -8)
        rect.size.height += Self.captionRoom(look.caption)
        return rect
    }

    /// The place of the file at `point`, the near half of the gap on either side with it; nil past the files.
    func index(at point: NSPoint) -> Int? {
        let index = Int(((along(point) - FilmstripView.inset + FilmstripView.gap / 2) / step).rounded(.down))
        guard items.indices.contains(index), takesPresses(index).contains(point) else { return nil }
        return index
    }
}

#if DEBUG
    extension FilmstripView {
        /// The previews drawn of the items, and the strip's background, for `ViewerOpeningProbe`.
        var probeState: String {
            "\(isHidden ? "hidden" : "shown") previews \(strip.previews.count)/\(strip.items.count) bg \(ViewerOpeningProbe.hex(background))"
        }
    }
#endif

/// Whether the store gave its last answer while it was asked.
@MainActor
private final class AnsweredAtOnce {
    var value = false
}
