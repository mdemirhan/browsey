import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// A name in the Compact List: shortened in the middle like Finder when the column is too narrow. Holds the whole name.
final class CompactNameLabel: PictureLabel {
    /// What a search matched, in the whole name.
    var marks: [HighlightRange] = [] {
        didSet {
            guard marks != oldValue else { return }
            invalidateTextWidth()
            needsDisplay = true
        }
    }
    var marksUnderlined = false {
        didSet { if marksUnderlined != oldValue { needsDisplay = true } }
    }

    override func measureTextWidth() -> CGFloat {
        MarkedName.nameWidth(stringValue, marks: marks, font: font)
    }

    override func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        guard marks.isEmpty, let font else { return nil }
        return LabelPictureKey(
            kind: .compactName, width: width, height: height, scaleBits: Double(scale).bitPattern,
            appearance: appearance, spaceHash: spaceHash, font: font,
            textColor: LabelColorStamp(textColor ?? .labelColor), pillColor: nil,
            alignment: NSTextAlignment.left.rawValue, firstLineIndentBits: 0, lines: [StoredName(stringValue)])
    }

    override func drawDirectly(in context: CGContext) -> Bool {
        guard marks.isEmpty else { return false }
        let font = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color = textColor ?? .labelColor
        let single = ShortenedName.singleLine(stringValue)
        let shown = TextShortening.shorten(single, maxWidth: Double(bounds.width), font: font)
        let y = (bounds.height - lineHeight) / 2
        LabelPictures.drawCoreTextLine(
            shown, in: context, x: 0, baselineY: y + font.ascender, maxWidth: bounds.width,
            font: font, color: color)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color = textColor ?? .labelColor
        MarkedName.drawName(
            stringValue, ranges: marks, in: bounds, of: self,
            lineHeight: lineHeight, font: font, color: color, underlined: marksUnderlined)
    }
}

/// The root of a Compact List item: as wide as its icon and name, with the selection behind them in the layer's color
/// and corners, as `IconTileView` says. The pointer goes through to the collection.
final class CompactItemRootView: PassThroughView, NSCollectionViewElement {
    var highlight: NSColor? {
        didSet { if highlight != oldValue { needsDisplay = true } }
    }
    var radius: CGFloat = 0 {
        didSet {
            if radius != oldValue { needsDisplay = true }
            dropView?.radius = radius
        }
    }
    /// What a drop on the item would do, while a drag is over it: drawn over the selection by a view that is there only
    /// as long as the drag is.
    var drop: (state: DropTargetState, theme: Theme)? {
        didSet {
            guard let drop else {
                dropView?.removeFromSuperview()
                dropView = nil
                return
            }
            let view = dropView ?? DropHighlightView(frame: bounds)
            if dropView == nil {
                view.autoresizingMask = [.width, .height]
                addSubview(view, positioned: .below, relativeTo: nil)
                dropView = view
            }
            view.radius = radius
            view.drop = drop
        }
    }
    private var dropView: DropHighlightView?

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.backgroundColor = highlight?.cgColor
        layer?.cornerRadius = radius
    }

    /// On a screen of another scale the text is placed again, on that screen's whole pixels.
    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        needsLayout = true
    }

    /// The scale the text was last placed for; a view put in a window of another scale places it again.
    var placedScale: CGFloat = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window != nil, PictureLabel.scale(of: self) != placedScale { needsLayout = true }
    }

    /// How many times `NSCollectionView` queried preferred attributes and received `layoutAttributes` unchanged, for
    /// tests verifying AppKit dispatches the bypass directly.
    private(set) var preferredAttributesBypassCount = 0

    /// The collection's layout computes every item's frame from its metrics alone; skip AppKit's default Auto Layout
    /// self-sizing pass on every newly visible cell and layout invalidation.
    func preferredLayoutAttributesFitting(
        _ layoutAttributes: NSCollectionViewLayoutAttributes
    ) -> NSCollectionViewLayoutAttributes {
        preferredAttributesBypassCount += 1
        return layoutAttributes
    }
}

/// The drop highlight of a Compact List item or a List row, under its icon and name, there only while a drag is over
/// it: the item's own background is its layer's color.
final class DropHighlightView: PassThroughView {
    var drop: (state: DropTargetState, theme: Theme)? {
        didSet { needsDisplay = true }
    }
    var radius: CGFloat = 0 {
        didSet { if radius != oldValue { needsDisplay = true } }
    }

    override func draw(_ dirtyRect: NSRect) {
        if let drop { DropHighlight.drawRow(drop.state, in: bounds, radius: radius, theme: drop.theme) }
    }
}

/// An item of the Compact List: the file's icon and its name.
final class CompactListItem: NSCollectionViewItem, GridItemView, GridItemDragging, QuickLookPictureItem {
    static let identifier = NSUserInterfaceItemIdentifier("compactList.item")

    let root = CompactItemRootView()
    let iconView = IconPictureView()
    let label = CompactNameLabel()
    let selectedMarker = GridMarkerView(id: "compactList.item.selected")
    /// The copy or cut glyph after the name of an item on the clipboard.
    let markGlyph = ClipboardMarkGlyph(identifier: "compactList.item.clipboardMark")
    let tagDots = TagDotsView()
    /// Marks the item a drag would drop into, for automation.
    let dropMarker = GridMarkerView(id: "compactList.item.dropTarget")

    /// The entry it shows, by its path as its row spells it.
    private(set) var key: DiskPath?
    var path: String? { key?.string }
    private var layout = DesignTokens.flowList
    private var iconRequest: LoadHandle?
    private(set) var stoppedAsking = false

    isolated deinit { iconRequest?.cancel() }
    private var isConfiguring = false

    override func loadView() {
        root.setAccessibilityIdentifier("compactList.item")
        root.setAccessibilityRole(.cell)
        iconView.setAccessibilityIdentifier("compactList.item.icon")
        iconView.drawsOffMainThread = true
        label.setAccessibilityIdentifier("compactList.item.name")
        selectedMarker.source = label
        dropMarker.source = label
        // The clipboard mark and the markers are in the item only while they show (`keep(in:)`). The tag dots are in
        // every item, hidden while it has no tags: they come as the folder scrolls (`IconItem`).
        root.addSubview(iconView)
        root.addSubview(label)
        root.addSubview(tagDots)
        view = root
    }

    override func prepareForReuse() {
        super.prepareForReuse()
        iconRequest?.cancel()
        iconRequest = nil
        key = nil
    }

    func configure(entry: DirectoryEntry, key: DiskPath, pane: CompactListViewController) {
        guard let host = pane.host else { return }
        isConfiguring = true
        defer { isConfiguring = false }
        stoppedAsking = false
        let changed = self.key != key
        self.key = key
        layout = pane.layout
        root.setAccessibilityLabel(entry.name)
        // `title={entry.name}`: the whole name, for one shortened in the middle.
        root.toolTip = entry.name
        root.radius = CGFloat(pane.style.radius)
        label.font = pane.nameFont
        label.stringValue = entry.name
        label.marks = host.nameMarks(entry.name)
        if changed || iconView.image == nil {
            iconRequest?.cancel()
            iconRequest = GridIcons.show(entry, in: iconView, host: host) { [weak self] in
                self?.key == key
            }
        }
        applyLook(pane: pane, entry: entry, key: key)
        layoutParts()
    }

    func applyLook(pane: CompactListViewController, entry: DirectoryEntry, key: DiskPath) {
        guard let host = pane.host else { return }
        let renaming = pane.renamingPath == key
        let selected = pane.isSelected(key) || renaming
        // A name being edited is drawn as selected in a pane without the keyboard (`active inactive renaming`).
        let colors = GridSelectionColors.make(
            theme: host.theme, selected: selected, paneFocused: pane.paneFocused && !renaming,
            windowActive: pane.windowActive)
        root.highlight = colors.background.map { NSColor($0) }
        label.textColor = NSColor(colors.text)
        label.marksUnderlined = selected && pane.paneFocused && pane.windowActive
        label.isHidden = renaming
        selectedMarker.isHidden = !selected
        selectedMarker.keep(in: root)
        // An item on the clipboard: its glyph after the name, and a cut one dimmed.
        let mark = host.clipboardMarks?.mark(for: entry.path)
        let wasMarked = !markGlyph.isHidden
        markGlyph.mark = mark
        markGlyph.color = ClipboardMarkGlyph.color(theme: host.theme, onSelection: marksOnSelection(pane, selected))
        markGlyph.keep(in: root)
        label.alphaValue = mark == .cut ? CGFloat(ClipboardLayout.Mark.cutLabelAlpha) : 1
        iconView.alphaValue = entry.isHidden ? CGFloat(HiddenItemLook.iconAlpha) : 1
        let dropState = host.dropState(for: entry.path)
        root.drop = dropState.map { ($0, host.theme) }
        dropMarker.isHidden = dropState == nil || dropState == .invalid
        dropMarker.keep(in: root)
        DropHighlight.setWiggle(iconView, on: dropState == .springing)
        let tagColors = host.tagColors(for: entry)
        let tagsChanged = tagDots.colors != tagColors
        tagDots.colors = tagColors
        tagDots.toolTip = ListCellText.tags(host.tags(for: entry)).tooltip
        if !isConfiguring, wasMarked != (mark != nil) || tagsChanged { layoutParts() }
    }

    /// A selected item in the focused list of the window in front: its glyph and flash take the text's color.
    private func marksOnSelection(_ pane: ItemGridPane, _ selected: Bool) -> Bool {
        selected && pane.paneFocused && pane.windowActive
    }

    /// The item was just copied or cut: its mark flashes.
    func flashClipboardMark(in pane: ItemGridPane) {
        guard let key, let host = pane.host, host.clipboardMarks?.flashes(key.string) == true else { return }
        let selected = pane.isSelected(key)
        ClipboardFlash.flash(
            root, color: ClipboardMarkGlyph.color(theme: host.theme, onSelection: marksOnSelection(pane, selected)),
            radius: root.radius)
    }

    /// Where the icon and the name are drawn, in `view`'s coordinates, for the drag's images.
    func dragPlacement(in view: NSView, visible: NSRect) -> FileDragPlacement {
        let icon = iconView.convert(iconView.bounds, to: view)
        var nameRect = label.convert(label.bounds, to: view)
        nameRect.size.width = min(nameRect.width, ceil(label.textWidth))
        return FileDragPlacement(
            iconRect: icon, nameRect: nameRect, nameFontSize: Double(label.font?.pointSize ?? 13), nameCentered: false,
            thumbnail: false, inSight: FileDragImages.isInSight(icon, within: [visible]))
    }

    /// The icon, not the whole item: Quick Look zooms into it.
    var quickLookPicture: (view: NSView, image: NSImage?) { (iconView, iconView.image) }

    private func layoutParts() {
        let style = FlowItemStyle.make()
        let left = style.borderWidth + style.paddingInline
        let icon = layout.iconSize
        iconView.frame = NSRect(x: left, y: (view.bounds.height - icon) / 2, width: icon, height: icon)
        let x = left + icon + layout.iconGap
        let height = label.lineHeight
        var width = max(0, view.bounds.width - x - left)
        let dots = tagDots.isHidden ? 0 : tagDots.dotsWidth + TagDotsView.gap
        let glyph = markGlyph.isHidden ? 0 : ClipboardMarkGlyph.size + CGFloat(ClipboardLayout.Mark.gap)
        if dots + glyph > 0 {
            // The tags and the glyph follow the name (the item's 8 pt gap); a name that does not fit is shortened, and
            // they keep their size.
            width = max(0, min(ceil(label.textWidth), width - dots - glyph))
            if dots > 0 {
                tagDots.frame = NSRect(
                    x: x + width + TagDotsView.gap, y: 0, width: tagDots.dotsWidth, height: view.bounds.height)
            }
            if glyph > 0 {
                let size = ClipboardMarkGlyph.size
                markGlyph.frame = NSRect(
                    x: x + width + dots + CGFloat(ClipboardLayout.Mark.gap), y: (view.bounds.height - size) / 2,
                    width: size, height: size)
            }
        }
        // Whole pixels high, so the name's picture is its size exactly (`PictureLabel`): from the pixel above the centred
        // line to as far from the bottom, so the line is centred in it as in the item (`RowTextLabel.lineFrame`).
        let scale = PictureLabel.scale(of: view)
        root.placedScale = scale
        let top = ((view.bounds.height - height) / 2 * scale).rounded(.down) / scale
        label.frame = NSRect(x: x, y: top, width: width, height: view.bounds.height - 2 * top)
        selectedMarker.frame = view.bounds
        dropMarker.frame = view.bounds
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        layoutParts()
    }

    // MARK: GridItemView

    func takesClick(at point: NSPoint) -> Bool { view.bounds.contains(point) }

    func stopAsking() {
        iconRequest?.cancel()
        iconRequest = nil
        stoppedAsking = true
    }

    var measuredSize: DragSelectionSize? {
        DragSelectionSize(width: Double(view.bounds.width), height: Double(view.bounds.height))
    }
}
