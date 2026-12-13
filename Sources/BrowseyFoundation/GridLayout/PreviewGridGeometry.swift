// Where the Previews view puts its pictures and their captions, in Grid and in Rows, with the groups' headers
import Foundation

/// The places of the Previews view's items, worked out for the whole list at once from numbers alone: what a scroll,
/// the arrow keys, a drag-to-select and the items themselves all go by.
///
/// - Grid: square places of the chosen size, the columns sharing the pane's width; each picture whole inside its
///   square, in the middle of it, its caption right under it.
/// - Rows: every picture at the row's height, its width by its own shape; each row is filled to the pane's width by
///   growing its height a little (or, where that would grow it more than taking the next picture in would shrink it,
///   by shrinking it), and the last row of each group keeps the height chosen. A file whose shape isn't known yet is
///   a square, a movie 16:9 (`wide`).
/// - Either way a picture whose size in pixels is known is drawn at most `enlargesAtMost` times it, or at an icon's
///   size where that is larger (`drawing(aspect:pixels:in:iconSide:mayFill:)`).
///
/// A caption under the picture takes room below it in both layouts; one over its foot takes none. Each group starts
/// on a row of its own after its header. Positions are in the scrolling content, from its top left corner.
public struct PreviewPlaces: Equatable, Sendable {
    /// What the places are made from, besides the pictures' shapes.
    public struct Metrics: Equatable, Sendable {
        /// The height of a row in Rows, the side of a place in Grid.
        public var size: Double
        public var layout: PreviewsLayout
        public var caption: PreviewCaption
        public var captionPlace: PreviewCaptionPlace
        /// The room a group's header takes above its rows.
        public var headerExtent: Double

        public init(
            size: Double, layout: PreviewsLayout, caption: PreviewCaption, captionPlace: PreviewCaptionPlace,
            headerExtent: Double = 0
        ) {
            self.size = size
            self.layout = layout
            self.caption = caption
            self.captionPlace = captionPlace
            self.headerExtent = headerExtent
        }

        public init(size: Int, layout: PreviewsLayout, look: PreviewLook, headerExtent: Double = 0) {
            self.init(
                size: Double(size), layout: layout, caption: look.caption, captionPlace: look.captionPlace,
                headerExtent: headerExtent)
        }

        /// The room a caption under the picture takes below it: none over it, or with none.
        public var captionExtent: Double {
            guard captionPlace == .under, caption != .none else { return 0 }
            return PreviewPlaces.captionGap + PreviewPlaces.captionHeight(caption)
        }
    }

    /// The space between two places, across and down, and at the pane's sides, top and bottom.
    public static let gap = 6.0
    public static let paddingInline = 12.0
    public static let paddingTop = 6.0
    public static let paddingBottom = 12.0
    /// Between the picture and the caption under it.
    public static let captionGap = 4.0
    /// A caption's lines: the name, and the details under it.
    public static let nameLineHeight = 16.0
    public static let detailLineHeight = 14.0
    /// Where a caption over the picture sits in its fade: the fade's room above the text, and the text's from the
    /// picture's sides and foot.
    public static let overFadeRise = 14.0
    public static let overInset = 6.0
    /// The fewest points a side of a picture has to carry its ring, tags and badges on it, and to be taken as drawn
    /// thick enough: thinner, it is drawn as one smaller than its room (`ItemDrawing.limited`).
    public static let leastMarkedSide = 24.0
    /// The shapes a picture is laid out at in Rows, widest and tallest: one beyond fills a place of this shape, its
    /// middle shown, so a panorama or a strip doesn't make a row a few points tall.
    public static let aspectRange = (1.0 / 3)...8.0
    /// How thick at least, across its thin side, what takes a click on a picture is: a third of the row's height or of
    /// the square's side, never under `leastReach` points (the owner, 2026-12-13).
    public static let reachShare = 1.0 / 3
    public static let leastReach = 32.0
    /// How much larger than its pixels, a point a pixel, a picture is drawn at most, unless an icon's size is larger.
    public static let enlargesAtMost = 2.0
    /// The least a row of pictures all drawn smaller than their places comes down to, of the size chosen (`shortened`).
    public static let leastRowShare = 0.5

    /// The height of a caption's text.
    public static func captionHeight(_ caption: PreviewCaption) -> Double {
        switch caption {
        case .none: 0
        case .name: nameLineHeight
        case .details: nameLineHeight + detailLineHeight
        }
    }

    /// A row of places.
    public struct Row: Equatable, Sendable {
        public var top: Double
        /// The pictures' height in it.
        public var pictureHeight: Double
        public var items: Range<Int>
        /// The group it is in; 0 when nothing is grouped.
        public var group: Int
        /// It came down to its small pictures' height (`shortened`): they are drawn whole in it, never cropped to the
        /// shape their shorter places happen to have.
        public var shortened = false
        /// Its pictures' height as laid out, before it came down (`shortened`): where it fills the pane's width.
        public var laidHeight: Double?
    }

    /// A group: where its header is, and its rows.
    public struct Group: Equatable, Sendable {
        public var headerTop: Double
        public var rows: Range<Int>
        public var items: Range<Int>
    }

    public let metrics: Metrics
    /// The width the places fill, the pane's.
    public let width: Double
    public private(set) var rows: [Row] = []
    public private(set) var groups: [Group] = []
    /// Each item's place across: its left edge and width, and its row.
    private var lefts: [Double] = []
    private var widths: [Double] = []
    private var rowOf: [Int32] = []
    /// Each item's shape (width over height) where known, held to `aspectRange` for Rows.
    private var aspects: [Double?]
    /// Each picture's own size in pixels where known (a bitmap's, read from its header); empty for none.
    private var pixels: [PixelSize?]
    /// The items Rows lays out at `wideAspect` while their shape isn't known, rather than as squares: movies, most of
    /// which are that shape, so most never move as their shape comes.
    private let wide: IndexSet
    /// The shapes of pictures that came after their row was shown, and which their place, laid out by another shape,
    /// doesn't have (`settleLate`): each is drawn whole inside its place, with its size in pixels where known.
    private var lateShapes: [Int: LateDrawn] = [:]

    private struct LateDrawn: Equatable, Sendable {
        var aspect: Double
        var pixels: PixelSize?
    }
    /// Whether the items are in groups, each with its header.
    private let isGrouped: Bool
    public private(set) var contentHeight = 0.0

    /// `aspects`: each item's picture's shape, width over height, nil where it isn't known. `pixels`: each picture's own
    /// size, where it has one known, in the same order; empty for none. `groupCounts`: how many items each group holds,
    /// in order; nil when nothing is grouped. `wide`: the items Rows lays out at `wideAspect` while their shape isn't
    /// known.
    public init(
        metrics: Metrics, width: Double, aspects: [Double?], pixels: [PixelSize?] = [], groupCounts: [Int]? = nil,
        wide: IndexSet = []
    ) {
        self.metrics = metrics
        self.width = max(1, width)
        self.aspects = aspects
        self.pixels = pixels.count == aspects.count ? pixels : []
        self.wide = wide
        let count = aspects.count
        lefts = Array(repeating: 0, count: count)
        widths = Array(repeating: 0, count: count)
        rowOf = Array(repeating: 0, count: count)
        let counts = groupCounts ?? [count]
        let grouped = groupCounts != nil
        isGrouped = grouped
        var top = Self.paddingTop
        var first = 0
        for (number, groupCount) in counts.enumerated() {
            let items = first..<min(count, first + max(0, groupCount))
            first = items.upperBound
            let headerTop = top
            if grouped { top += metrics.headerExtent }
            let firstRow = rows.count
            switch metrics.layout {
            case .grid: top = placeGrid(items, group: number, top: top)
            case .rows: top = placeRows(items, group: number, top: top).top
            }
            groups.append(Group(headerTop: headerTop, rows: firstRow..<rows.count, items: items))
        }
        contentHeight = top - (rows.isEmpty ? 0 : Self.gap) + Self.paddingBottom
    }

    /// The room inside the pane's padding.
    private var room: Double { max(1, width - Self.paddingInline * 2) }

    /// The row's height with its caption under it.
    private func extent(_ pictureHeight: Double) -> Double { pictureHeight + metrics.captionExtent }

    // MARK: Grid

    /// How many places a row of the grid holds.
    public var gridColumns: Int { max(1, Int(((room + Self.gap) / (metrics.size + Self.gap)).rounded(.down))) }

    private mutating func placeGrid(_ items: Range<Int>, group: Int, top start: Double) -> Double {
        let columns = gridColumns
        // The columns share the pane's width, each place in the middle of its column.
        let pitch = (room + Self.gap) / Double(columns)
        let side = min(metrics.size, room)
        var top = start
        var index = items.lowerBound
        while index < items.upperBound {
            let end = min(items.upperBound, index + columns)
            for item in index..<end {
                let column = Double(item - index)
                lefts[item] = (Self.paddingInline + column * pitch + (pitch - Self.gap - side) / 2).rounded()
                widths[item] = side
                rowOf[item] = Int32(rows.count)
            }
            rows.append(Row(top: top, pictureHeight: side, items: index..<end, group: group))
            top += extent(side) + Self.gap
            index = end
        }
        return top
    }

    // MARK: Rows

    /// The shape Rows lays a movie out at while its own isn't known: 16:9, most movies'.
    public static let wideAspect = 16.0 / 9.0

    /// An item's shape as Rows lays it out (`layoutAspect`).
    private func rowAspect(_ index: Int) -> Double {
        let aspect = aspects[index]
        return Self.layoutAspect(
            aspect: aspect, pixels: pixels.isEmpty ? nil : pixels[index], wide: aspect == nil && wide.contains(index),
            size: metrics.size)
    }

    /// A picture's shape as Rows lays it out at the row height `size`: its own, held to `aspectRange`; a square where
    /// it isn't known, `wideAspect` for a movie (`wide`). A picture that would be drawn smaller than such a place (its
    /// pixels too few to fill it, `drawing`) is laid out as wide as it would be drawn, or as an icon, whichever is
    /// wider, so its place is about as wide as what it shows.
    static func layoutAspect(aspect: Double?, pixels: PixelSize?, wide: Bool, size: Double) -> Double {
        let own = aspect ?? (wide ? wideAspect : 1)
        guard own.isFinite, own > 0 else { return 1 }
        let shape = held(own)
        guard let pixels, size > 0 else { return shape }
        // Nearly every photo has the pixels to fill its place: it is laid out by its shape, worked out no further.
        let width = Double(pixels.width)
        let height = Double(pixels.height)
        if width > 0, height > 0, max(shape * size / width, size / height) <= enlargesAtMost { return shape }
        let room = GridRect(x: 0, y: 0, width: shape * size, height: size)
        let drawn = drawing(aspect: own, pixels: pixels, in: room, iconSide: size * 2 / 3, mayFill: true)
        guard drawn.limited else { return shape }
        return held(max(drawn.picture.width, size * 2 / 3) / size)
    }

    /// `aspect` held to `aspectRange`.
    static func held(_ aspect: Double) -> Double {
        min(aspectRange.upperBound, max(aspectRange.lowerBound, aspect))
    }

    /// Lays out the rows of `items` from the first of them, at `start`. `meets`, asked of each row's first item past
    /// the first row, ends the laying out there (`reshape`): where the row it starts is one laid out before, all of it
    /// after is as it was. Gives where the next row goes, and the item it stopped at (the end of `items` unless `meets`
    /// stopped it).
    private mutating func placeRows(
        _ items: Range<Int>, group: Int, top start: Double, meets: ((Int) -> Bool)? = nil
    ) -> (top: Double, end: Int) {
        let target = metrics.size
        let room = self.room
        var top = start
        var rowStart = items.lowerBound
        var shapes = 0.0
        var index = items.lowerBound
        while index < items.upperBound {
            if index == rowStart, index > items.lowerBound, let meets, meets(index) { return (top, index) }
            let aspect = rowAspect(index)
            let count = index - rowStart + 1
            let natural = (shapes + aspect) * target + Self.gap * Double(count - 1)
            guard natural >= room else {
                shapes += aspect
                index += 1
                continue
            }
            // The row is full with this picture in it: it shrinks to take it, or grows to fill without it, whichever
            // is the nearer to the height chosen.
            let shrunk = (room - Self.gap * Double(count - 1)) / (shapes + aspect)
            let grown = count > 1 ? (room - Self.gap * Double(count - 2)) / shapes : .infinity
            if grown / target < target / shrunk {
                top = closeRow(rowStart..<index, height: grown, fills: true, group: group, top: top)
                rowStart = index
                shapes = 0
            } else {
                top = closeRow(rowStart..<(index + 1), height: shrunk, fills: true, group: group, top: top)
                rowStart = index + 1
                shapes = 0
                index += 1
            }
        }
        if rowStart < items.upperBound {
            top = closeRow(rowStart..<items.upperBound, height: target, fills: false, group: group, top: top)
        }
        return (top, items.upperBound)
    }

    /// Places a row's pictures at `height`, on whole points, each as wide as its shape says; a row that `fills` ends
    /// exactly at the pane's right padding, the points lost to rounding shared out along it.
    private mutating func closeRow(_ items: Range<Int>, height: Double, fills: Bool, group: Int, top: Double)
        -> Double
    {
        var pictureHeight = max(1, height.rounded(.down))
        let gaps = Self.gap * Double(items.count - 1)
        let natural = items.reduce(0.0) { $0 + rowAspect($1) * pictureHeight }
        // Rounding the height down left the row a little short of the pane's width: the widths make it up.
        let scale = fills && natural > 0 ? (room - gaps) / natural : 1
        var along = 0.0
        var left = Self.paddingInline
        for item in items {
            along += rowAspect(item) * pictureHeight * scale
            let right = (Self.paddingInline + along + Self.gap * Double(item - items.lowerBound)).rounded()
            lefts[item] = left
            widths[item] = max(1, right - left)
            rowOf[item] = Int32(rows.count)
            left = right + Self.gap
        }
        let laid = pictureHeight
        let shorter = shortened(items, height: pictureHeight)
        if let shorter { pictureHeight = shorter }
        rows.append(
            Row(
                top: top, pictureHeight: pictureHeight, items: items, group: group, shortened: shorter != nil,
                laidHeight: shorter == nil ? nil : laid))
        return top + extent(pictureHeight) + Self.gap
    }

    /// The height of a row in Rows whose every picture is drawn smaller than its place (`drawing`, its pixels too few):
    /// its tallest picture's, with room for a caption below it where captions are over the pictures, and never under
    /// `leastRowShare` of the size chosen (the owner, 2026-12-13), so a row of small pictures has no empty band over
    /// them. Its places keep their widths. Nil for a row with any other picture, or with nothing to take off.
    private func shortened(_ items: Range<Int>, height: Double) -> Double? {
        guard metrics.layout == .rows, !pixels.isEmpty, !items.isEmpty else { return nil }
        var tallest = 0.0
        for item in items {
            guard let size = pixels[item] else { return nil }
            let room = GridRect(x: 0, y: 0, width: widths[item], height: height)
            let drawn = Self.drawing(
                aspect: aspects[item], pixels: size, in: room,
                iconSide: Self.enlargingSide(of: room, full: metrics.size),
                mayFill: true)
            guard drawn.limited else { return nil }
            tallest = max(tallest, drawn.picture.height)
        }
        let onTop = metrics.captionPlace == .over && metrics.caption != .none
        let caption = onTop ? Self.captionGap + Self.captionHeight(metrics.caption) : 0
        // Never so low that a caption below its pictures would leave them under half the row (`drawing(ofItem:)`).
        let shorter = max((metrics.size * Self.leastRowShare).rounded(), tallest + caption, caption * 2)
        return shorter < height ? shorter : nil
    }

    // MARK: New shapes

    /// Takes in the shapes of some items, `changes` giving each item's new shape (nil where it isn't known), and lays
    /// out again only what they move, as a new `PreviewPlaces` would lay it out. In Grid nothing moves: a picture
    /// sits whole in its square whatever its shape. In Rows each group with a change is laid out again from the row
    /// of its first change until a row starts at an item where one started before, past its last change: from there
    /// on its rows are as they were, and they and the groups after only move up or down. So shapes read a screen at a
    /// time cost what they move, not what the folder holds. Gives the items whose places or pictures may have
    /// changed besides moving: those to draw again.
    @discardableResult
    public mutating func reshape(_ changes: [(index: Int, aspect: Double?)]) -> Range<Int> {
        reshape(changes.map { (index: $0.index, aspect: $0.aspect, pixels: nil) })
    }

    /// `reshape`, each change with the picture's size in pixels too, which is a change of its own at the same shape.
    @discardableResult
    public mutating func reshape(_ changes: [(index: Int, aspect: Double?, pixels: PixelSize?)]) -> Range<Int> {
        let count = aspects.count
        var changed: [Int] = []
        changed.reserveCapacity(changes.count)
        if pixels.isEmpty, changes.contains(where: { $0.pixels != nil }) {
            pixels = Array(repeating: nil, count: count)
        }
        // A late shape drawn inside its place goes too: the place is laid out by the shape given, whatever it was.
        for (index, aspect, size) in changes where index >= 0 && index < count {
            let had = pixels.isEmpty ? nil : pixels[index]
            guard aspects[index] != aspect || had != size || lateShapes[index] != nil else { continue }
            aspects[index] = aspect
            if !pixels.isEmpty { pixels[index] = size }
            lateShapes[index] = nil
            changed.append(index)
        }
        guard let lowest = changed.min(), let highest = changed.max() else { return 0..<0 }
        guard metrics.layout == .rows, var firstRow = row(ofItem: lowest) else { return lowest..<(highest + 1) }
        changed.sort()
        var laidOut = lowest..<(highest + 1)
        let old = rows
        // A row looked at the picture after it, to choose between growing without it and shrinking to take it in:
        // the row before a change's own may change too.
        if firstRow > 0, old[firstRow - 1].group == old[firstRow].group { firstRow -= 1 }
        let oldGroups = groups
        rows.removeSubrange(firstRow...)
        groups.removeSubrange(old[firstRow].group...)
        var top = old[firstRow].top
        // The next change not yet laid out, and the next old row not yet placed again.
        var nextChange = changed.startIndex
        var nextOld = firstRow
        let firstGroup = old[firstRow].group
        for number in firstGroup..<oldGroups.count {
            let group = oldGroups[number]
            // The group where the changes begin keeps its header and its rows before them.
            let headerTop = number == firstGroup ? group.headerTop : top
            if number != firstGroup, isGrouped { top += metrics.headerExtent }
            let firstOfGroup = number == firstGroup ? group.rows.lowerBound : rows.count
            while nextOld < old.count, old[nextOld].group == number {
                let row = old[nextOld]
                // A change in the row, or in the picture after it in the group, which the row looked at.
                let hasChange =
                    nextChange < changed.endIndex
                    && (changed[nextChange] < row.items.upperBound
                        || changed[nextChange] == row.items.upperBound && row.items.upperBound < group.items.upperBound)
                guard hasChange else {
                    // As it was, moved.
                    let moved = Row(
                        top: top, pictureHeight: row.pictureHeight, items: row.items, group: number,
                        shortened: row.shortened, laidHeight: row.laidHeight)
                    if rows.count != nextOld { for item in row.items { rowOf[item] = Int32(rows.count) } }
                    rows.append(moved)
                    // Summed as a new layout sums it, so the two come out the same to the last bit.
                    top = top + extent(row.pictureHeight) + Self.gap
                    nextOld += 1
                    continue
                }
                // The group's last change: past it, a row that starts where an old one did is as it was.
                var last = nextChange
                while last + 1 < changed.endIndex, changed[last + 1] < group.items.upperBound { last += 1 }
                let lastChange = changed[last]
                nextChange = last + 1
                var pointer = nextOld + 1
                let start = row.items.lowerBound
                let placed = placeRows(start..<group.items.upperBound, group: number, top: top) { item in
                    guard item > lastChange else { return false }
                    while pointer < old.count, old[pointer].group == number, old[pointer].items.lowerBound < item {
                        pointer += 1
                    }
                    return pointer < old.count && old[pointer].group == number
                        && old[pointer].items.lowerBound == item
                }
                top = placed.top
                laidOut = min(laidOut.lowerBound, start)..<max(laidOut.upperBound, placed.end)
                // The old rows from where it stopped go on as they were.
                nextOld = pointer
                while nextOld < old.count, old[nextOld].group == number, old[nextOld].items.lowerBound < placed.end {
                    nextOld += 1
                }
            }
            groups.append(Group(headerTop: headerTop, rows: firstOfGroup..<rows.count, items: group.items))
        }
        contentHeight = top - (rows.isEmpty ? 0 : Self.gap) + Self.paddingBottom
        return laidOut
    }

    // MARK: Places

    public var itemCount: Int { lefts.count }

    /// The row an item is on.
    public func row(ofItem index: Int) -> Int? {
        guard lefts.indices.contains(index) else { return nil }
        return Int(rowOf[index])
    }

    /// The shape an item's picture is drawn by, width over height; nil where it isn't known.
    public func aspect(ofItem index: Int) -> Double? {
        if let late = lateShapes[index] { return late.aspect }
        return aspects.indices.contains(index) ? aspects[index] : nil
    }

    /// The whole of an item's place: its picture's room and the caption under it.
    public func place(ofItem index: Int) -> GridRect? {
        guard let number = row(ofItem: index) else { return nil }
        let row = rows[number]
        return GridRect(x: lefts[index], y: row.top, width: widths[index], height: extent(row.pictureHeight))
    }

    /// The room an item's picture is drawn in: the place but for the caption under it.
    public func pictureRoom(ofItem index: Int) -> GridRect? {
        guard let number = row(ofItem: index) else { return nil }
        let row = rows[number]
        return GridRect(x: lefts[index], y: row.top, width: widths[index], height: row.pictureHeight)
    }

    /// What an item draws where (`ItemDrawing`), worked out once for the item itself, a click, a drag's box and the
    /// rename field alike: its picture in its room by `drawing(aspect:pixels:in:iconSide:mayFill:)`, filling it in Rows
    /// where it can (one that came late is drawn whole inside it); for a picture drawn smaller than it (`limited`), the
    /// icon's square and the caption below it inside the place, with captions over the picture too.
    public func drawing(ofItem index: Int) -> ItemDrawing? {
        guard let room = pictureRoom(ofItem: index), let place = place(ofItem: index) else { return nil }
        let late = lateShapes[index]
        let aspect = late?.aspect ?? aspects[index]
        let size = late.map(\.pixels) ?? (pixels.isEmpty ? nil : pixels[index])
        let row = rowOf.indices.contains(index) ? rows[Int(rowOf[index])] : nil
        let mayFill = metrics.layout == .rows && late == nil && row?.shortened != true
        // The icon's size goes by the size chosen (a row's height in Rows, a square's side in Grid), so a row made
        // shorter for its small pictures (`shortened`) draws them as the row of the size chosen would.
        let full = metrics.layout == .rows ? metrics.size : room.height
        var drawn = Self.drawing(
            aspect: aspect, pixels: size, in: room, iconSide: Self.enlargingSide(of: room, full: full), mayFill: mayFill
        )
        var pictureRoom = room
        let inside = Self.captionGap + Self.captionHeight(metrics.caption)
        // One drawn whole and thin (a panorama in Grid, a strip, one that came late) is taken as one drawn smaller
        // than its room: too thin to carry its ring, its marks or a caption on top, it has them around it, on the
        // icon's square and below it.
        let onTop = metrics.captionPlace == .over && metrics.caption != .none
        // A caption below the picture, inside its place, leaves the picture half of the room at least.
        let roomBelow = room.height - inside >= room.height / 2
        // Too low for a caption over its foot (the caption and the inset under it), it goes below, where it fits.
        let thin =
            min(drawn.picture.width, drawn.picture.height) < Self.leastMarkedSide
            || (onTop && roomBelow && drawn.picture.height < Self.captionHeight(metrics.caption) + Self.overInset)
        // A row shortened for its pictures holds only pictures drawn smaller than the row of the size chosen: each is
        // still one, though its shorter place may fit it exactly.
        if !drawn.fills, thin || row?.shortened == true { drawn.limited = true }
        // Its caption below it inside its place, as an icon's or a document's page's, the picture above it, drawn
        // whole; in a row too low to leave the picture half of it, none (a narrow pane at the smallest size, details).
        let below = drawn.limited && onTop
        let captioned = !below || roomBelow
        if below, captioned {
            pictureRoom.height = room.height - inside
            drawn = Self.drawing(
                aspect: aspect, pixels: size, in: pictureRoom,
                iconSide: Self.enlargingSide(of: pictureRoom, full: full), mayFill: false)
            drawn.limited = true
        }
        let square = drawn.limited ? Self.iconSquare(in: pictureRoom, full: full) : nil
        let reach = Self.thickened(drawn.picture, least: Self.reach(full: full), in: pictureRoom)
        var caption: GridRect?
        if metrics.caption != .none, captioned {
            let height = Self.captionHeight(metrics.caption)
            if metrics.captionPlace == .under || below {
                caption = GridRect(
                    x: place.x, y: pictureRoom.maxY + Self.captionGap, width: place.width, height: height)
            } else {
                let inset = Self.overInset
                let picture = drawn.picture
                caption = GridRect(
                    x: picture.x + inset, y: picture.maxY - inset - height, width: max(0, picture.width - inset * 2),
                    height: height)
            }
        }
        return ItemDrawing(
            picture: drawn.picture, fills: drawn.fills, limited: drawn.limited, square: square, reach: reach,
            caption: caption, captionBelow: metrics.captionPlace == .under || below)
    }

    /// How thick at least what takes a click on a picture is, in a row or square `full` high (`reachShare`,
    /// `leastReach`).
    public static func reach(full: Double) -> Double { max(full * reachShare, leastReach) }

    /// What takes a click on a picture drawn at `drawn` in `room`: the picture, thickened across a side thinner than
    /// `least` to `least` (no more than the room has), a wide one upward from its foot, a tall one to each side of its
    /// middle, so a panorama or a strip drawn a few points thin isn't taken only on its name. One drawn thick enough
    /// takes it on itself alone.
    public static func thickened(_ drawn: GridRect, least: Double, in room: GridRect) -> GridRect {
        var rect = drawn
        let tall = min(least, room.height)
        if rect.height < tall {
            rect.y = max(room.y, drawn.maxY - tall)
            rect.height = drawn.maxY - rect.y
        }
        let wide = min(least, room.width)
        if rect.width < wide {
            let middle = drawn.x + drawn.width / 2
            rect.x = min(max(room.x, middle - wide / 2), room.x + room.width - wide)
            rect.width = wide
        }
        return rect
    }

    /// What an item draws where, in the scrolling content.
    public struct ItemDrawing: Equatable, Sendable {
        /// The picture as drawn.
        public var picture: GridRect
        /// It fills its room, cropped where its shape is another (Rows).
        public var fills: Bool
        /// It is drawn smaller than its room would draw it, its pixels too few (`drawing`): it keeps its caption below
        /// it.
        public var limited: Bool
        /// The icon's square of a limited picture: where its icon goes while it has no picture, and its marks where it
        /// is too small to carry them.
        public var square: GridRect?
        /// What takes a click on it, its caption below aside (`thickened`).
        public var reach: GridRect
        /// Its caption: under the room, below inside the place, or over the picture's foot; nil with no captions.
        public var caption: GridRect?
        /// Whether the caption is below the picture (under its room, or inside its place), not over it.
        public var captionBelow: Bool
    }

    /// Where an item's picture is drawn (`drawing(ofItem:)`).
    public func picture(ofItem index: Int) -> GridRect? { drawing(ofItem: index)?.picture }

    /// Where an item's caption is (`drawing(ofItem:)`). Nil with no captions.
    public func caption(ofItem index: Int) -> GridRect? { drawing(ofItem: index)?.caption }

    /// Where an item takes a click or a drag's box, besides its caption below (`ItemDrawing.reach`).
    public func reach(ofItem index: Int) -> GridRect? { drawing(ofItem: index)?.reach }

    /// A picture's own size in pixels, a point a pixel, as its header says: what it is drawn no larger than
    /// `enlargesAtMost` times, unless an icon's size is larger.
    public struct PixelSize: Equatable, Sendable {
        public var width: Float
        public var height: Float

        public init(width: Double, height: Double) {
            self.width = Float(width)
            self.height = Float(height)
        }
    }

    /// How a picture is drawn in its room.
    public struct Drawn: Equatable, Sendable {
        public var picture: GridRect
        public var fills: Bool
        public var limited: Bool
    }

    /// How a picture of `aspect`, `pixels` in size where known, is drawn in `room`:
    /// - **filling it** (`mayFill`, Rows), cropped to its middle where its shape is another, where that enlarges it no
    ///   more than the most it may be (`enlargesAtMost` times its pixels, or as large as an icon's square of
    ///   `iconSide`, whichever is larger), and where its pixels aren't known;
    /// - **otherwise whole inside it**, as large as it fits and that most allow, standing on its foot in the middle
    ///   across. One drawn smaller than it would fill (Rows) or fit (Grid) is `limited`.
    /// One whose shape isn't known takes the room.
    public static func drawing(
        aspect: Double?, pixels: PixelSize?, in room: GridRect, iconSide: Double, mayFill: Bool
    ) -> Drawn {
        guard let pixels, pixels.width > 0, pixels.height > 0 else {
            guard !mayFill, let aspect, aspect.isFinite, aspect > 0 else {
                return Drawn(picture: room, fills: mayFill, limited: false)
            }
            return Drawn(picture: fitted(aspect: aspect, in: room, onFoot: true), fills: false, limited: false)
        }
        let width = Double(pixels.width)
        let height = Double(pixels.height)
        let most = max(enlargesAtMost, iconSide / max(width, height))
        // It fills a place of its own shape (held to `aspectRange`, within the points the rows' rounding moves it), not
        // one laid out about as wide as it is drawn whole, which cropping would cut into.
        let shape = held(aspect ?? width / height)
        let ownShape = abs(room.width - shape * room.height) <= shape + 3
        if mayFill, ownShape, max(room.width / width, room.height / height) <= most {
            return Drawn(picture: room, fills: true, limited: false)
        }
        let fit = min(room.width / width, room.height / height)
        let scale = min(fit, most)
        let limited = mayFill || scale < fit * 0.999
        let drawnWidth = min(room.width, max(min(thinnest, room.width), (width * scale).rounded()))
        let drawnHeight = min(room.height, max(min(thinnest, room.height), (height * scale).rounded()))
        let picture = GridRect(
            x: (room.x + (room.width - drawnWidth) / 2).rounded(), y: room.y + room.height - drawnHeight,
            width: drawnWidth, height: drawnHeight)
        return Drawn(picture: picture, fills: false, limited: limited)
    }

    /// The side a picture too small for its place may be enlarged to, in `room` of a row or square `full` high: two
    /// thirds of `full`, no wider than the room. Not bounded by the room's height, as the picture's fitting in the room
    /// bounds it there already, so a row made shorter doesn't shrink a picture it has room for.
    static func enlargingSide(of room: GridRect, full: Double) -> Double {
        max(0, min(room.width, full * 2 / 3).rounded(.down))
    }

    /// The side of the icon's square in `room`, in a row or square `full` high: two thirds of `full`, no wider or
    /// higher than the room.
    static func iconSide(of room: GridRect, full: Double) -> Double {
        max(0, min(room.width, room.height, full * 2 / 3).rounded(.down))
    }

    /// The icon's square in `room`: what a file with no picture would show its icon in, standing on the room's foot in
    /// its middle across.
    static func iconSquare(in room: GridRect, full: Double) -> GridRect {
        let side = iconSide(of: room, full: full)
        return GridRect(
            x: (room.x + (room.width - side) / 2).rounded(), y: (room.y + room.height - side).rounded(), width: side,
            height: side)
    }

    /// `room` with a picture of `aspect` whole inside it, in its middle, or standing on its foot (`onFoot`). A picture
    /// thinner than the room can show (a strip 1 by 500) is still `thinnest` points across, where the room has them,
    /// rather than none.
    public static func fitted(aspect: Double, in room: GridRect, onFoot: Bool = false) -> GridRect {
        let width = max(min(thinnest, room.width), min(room.width, room.height * aspect).rounded())
        let height = max(min(thinnest, room.height), min(room.height, room.width / aspect).rounded())
        let y = onFoot ? room.y + room.height - height : (room.y + (room.height - height) / 2).rounded()
        return GridRect(x: (room.x + (room.width - width) / 2).rounded(), y: y, width: width, height: height)
    }

    /// The fewest points across a picture is drawn.
    public static let thinnest = 2.0

    // MARK: Rows settled

    /// Where the rows shown end while the shapes of some pictures are still to come, the first of them `waiting`: the
    /// first item of the first row not settled. A row in Rows is settled once the shapes of its pictures are known,
    /// and that of the picture after it in its group, which it looked at to choose between growing without it and
    /// shrinking to take it in; every row after one that isn't may move with it, so none is. `itemCount` where nothing
    /// waits, and in Grid, where no shape moves a place.
    public func settledEnd(firstWaiting waiting: Int?) -> Int {
        guard metrics.layout == .rows, let waiting, let number = row(ofItem: waiting) else { return itemCount }
        let row = rows[number]
        // The row before looked at this picture, the first of its row.
        if waiting == row.items.lowerBound, number > 0, rows[number - 1].group == row.group {
            return rows[number - 1].items.lowerBound
        }
        return row.items.lowerBound
    }

    /// What a shape that came late changed (`settleLate`).
    public enum LateShape: Equatable, Sendable {
        /// Nothing: the picture is drawn as it was, in the place it had.
        case none
        /// The item's picture is drawn otherwise, in the place it had: nothing moves.
        case drawn(Int)
    }

    /// The shape of a picture that came after its row was shown, `aspect`, with its size in pixels where known: its
    /// place stays as it is, and so does every other, so nothing shown moves. In Rows a picture of another shape than
    /// its place's, narrower or wider, is drawn whole inside it, standing on its foot, until the next layout gives it a
    /// place of its own shape; the rows and groups after it don't move. The shape its place was laid out by is kept
    /// apart from the one drawn inside it, which a later shape is measured against.
    @discardableResult
    public mutating func settleLate(_ index: Int, aspect: Double, pixels size: PixelSize? = nil) -> LateShape {
        guard aspect.isFinite, aspect > 0, row(ofItem: index) != nil else { return .none }
        let drawnBefore = drawing(ofItem: index)
        /// Nothing moved: the picture is drawn otherwise, or as it was.
        func drawn() -> LateShape { drawing(ofItem: index) == drawnBefore ? .none : .drawn(index) }
        guard metrics.layout == .rows else {
            if aspects[index].map({ abs($0 - aspect) >= 0.01 }) ?? true { aspects[index] = aspect }
            if size != nil, pixels.isEmpty { pixels = Array(repeating: nil, count: aspects.count) }
            if !pixels.isEmpty { pixels[index] = size }
            return drawn()
        }
        let had = pixels.isEmpty ? nil : pixels[index]
        // Laid out by its shape already, within a rounding: known now, as a layout would take it.
        let laid = rowAspect(index)
        if abs(Self.layoutAspect(aspect: aspect, pixels: size, wide: false, size: metrics.size) - laid) < 0.01,
            had == size
        {
            if aspects[index].map({ abs($0 - aspect) >= 0.01 }) ?? true { aspects[index] = aspect }
            if lateShapes[index] != nil { lateShapes[index] = nil }
            return drawn()
        }
        let late = LateDrawn(aspect: aspect, pixels: size)
        if lateShapes[index] != late { lateShapes[index] = late }
        return drawn()
    }

    // MARK: Finding

    /// The rows that meet the stretch from `top` to `bottom`.
    public func rows(from top: Double, to bottom: Double) -> Range<Int> {
        guard !rows.isEmpty, bottom > top else { return 0..<0 }
        var low = 0
        var high = rows.count
        // The first row that ends below `top`.
        while low < high {
            let middle = (low + high) / 2
            if rows[middle].top + extent(rows[middle].pictureHeight) <= top { low = middle + 1 } else { high = middle }
        }
        var end = low
        while end < rows.count, rows[end].top < bottom { end += 1 }
        return low..<end
    }

    /// The items whose places may meet the stretch from `top` to `bottom`.
    public func items(from top: Double, to bottom: Double) -> Range<Int> {
        let found = rows(from: top, to: bottom)
        guard let first = found.first, let last = found.last else { return 0..<0 }
        return rows[first].items.lowerBound..<rows[last].items.upperBound
    }

    /// The group whose header or rows meet `top` first: the one whose title is held at the top of the pane.
    public func group(at top: Double) -> Int? {
        guard !groups.isEmpty else { return nil }
        return groups.lastIndex { $0.headerTop <= top } ?? 0
    }

    /// Where a group's rows end, its last caption included.
    public func groupEnd(_ number: Int) -> Double {
        guard groups.indices.contains(number) else { return contentHeight }
        let group = groups[number]
        guard let last = group.rows.last else { return group.headerTop + metrics.headerExtent }
        return rows[last].top + extent(rows[last].pictureHeight)
    }

    /// What a drag-to-select's box touches: an item is touched where it takes a click (`reach(ofItem:)`) or on its
    /// caption below its picture, each apart. `box` is in the scrolling content.
    public func hits(box: DragSelectionBox, entryPaths: [String]) -> [DragSelectionHit] {
        var hits: [DragSelectionHit] = []
        for index in items(from: box.top, to: box.bottom) where entryPaths.indices.contains(index) {
            guard let drawn = drawing(ofItem: index) else { continue }
            var areas = [drawn.reach]
            if drawn.captionBelow, let caption = drawn.caption { areas.append(caption) }
            let touched = areas.map { DragSelectionBox(left: $0.x, top: $0.y, right: $0.maxX, bottom: $0.maxY) }
            guard let first = touched.first(where: box.intersects) else { continue }
            hits.append(DragSelectionHit(path: entryPaths[index], rect: first))
        }
        return hits
    }
}

extension PreviewPlaces: GroupNavigation {
    /// The item an arrow key moves to: across, the next or the previous item; by a row (↑ ↓), the item of the next or
    /// the previous row, which may be another group's, whose middle is nearest across to this one's. Nil where there
    /// is none, so the key does nothing.
    public func neighbor(of index: Int, byLine: Bool, forward: Bool) -> Int? {
        guard let number = row(ofItem: index) else { return nil }
        if !byLine {
            let next = index + (forward ? 1 : -1)
            return next >= 0 && next < itemCount ? next : nil
        }
        return item(rows: 1, from: index, forward: forward, row: number)
    }

    /// The item `count` rows on from `index`, the way `forward` says, nearest across to it: where a page key goes.
    /// The first or the last row when there are fewer rows that way; nil from the first row up or the last down.
    public func item(rows count: Int, from index: Int, forward: Bool) -> Int? {
        guard let number = row(ofItem: index) else { return nil }
        return item(rows: count, from: index, forward: forward, row: number)
    }

    private func item(rows count: Int, from index: Int, forward: Bool, row number: Int) -> Int? {
        let target = forward ? min(rows.count - 1, number + count) : max(0, number - count)
        guard target != number else { return nil }
        let middle = lefts[index] + widths[index] / 2
        let candidates = rows[target].items
        return candidates.min { abs(lefts[$0] + widths[$0] / 2 - middle) < abs(lefts[$1] + widths[$1] / 2 - middle) }
    }
}

// MARK: Rows' steps

extension PreviewPlaces {
    /// The shape of the pictures `aspects` on average, width over height, as Rows lays them out: each held to
    /// `aspectRange`, a square where it isn't known yet, 16:9 for one of `wide`.
    public static func meanRowsAspect(_ aspects: [Double?], wide: IndexSet = []) -> Double {
        guard !aspects.isEmpty else { return 1 }
        var sum = 0.0
        for (index, aspect) in aspects.enumerated() {
            sum += layoutAspect(aspect: aspect, pixels: nil, wide: aspect == nil && wide.contains(index), size: 0)
        }
        return sum / Double(aspects.count)
    }

    /// How many pictures of the shape `aspect` a full row holds at a row height of `size` in a pane `width` wide.
    static func picturesPerRow(size: Double, aspect: Double, width: Double) -> Double {
        let room = max(0, width - 2 * paddingInline)
        return (room + gap) / (size * aspect + gap)
    }

    /// Rows' sizes, from the smallest up, as Photos steps its grid: for each number of pictures a full row holds, from
    /// the most at the smallest size down to one, the row height at which pictures of the folder's shape on average
    /// (`aspect`) fill the pane's width, on whole steps of `step`, from the smallest size. A count that would need more
    /// than the largest size isn't a step: a row at the largest would still hold one picture more, filled to the width
    /// at the height of the step before, so the steps end where the pictures a row holds stop changing.
    /// Worked out from the whole folder's shapes and the pane's width, so the steps don't change as the pane scrolls,
    /// and every step takes about one picture out of each full row, or puts one back.
    public static func rowsSizes(aspect: Double, width: Double, sizes: ClosedRange<Int>, step: Int) -> [Int] {
        let room = max(0, width - 2 * paddingInline)
        let smallest = Double(sizes.lowerBound)
        let most = max(1, Int(picturesPerRow(size: smallest, aspect: aspect, width: width)))
        var found: Set<Int> = [sizes.lowerBound]
        for count in 1...most {
            let height = (room - Double(count - 1) * gap) / (Double(count) * aspect)
            let stepped = Int((height / Double(step)).rounded()) * step
            if sizes.contains(stepped) { found.insert(stepped) }
        }
        return found.sorted()
    }

    /// The size Make Bigger or Make Smaller goes to in Rows from `size`: the next of `rowsSizes` either way, for the
    /// folder's pictures `aspects`; `size` itself when there is none. Pictures that all fit in one row, which keeps the
    /// size chosen, go a step of points at a time.
    public static func rowsSize(
        after size: Int, bigger: Bool, aspects: [Double?], pixels: [PixelSize?] = [], wide: IndexSet = [],
        width: Double, sizes: ClosedRange<Int>, step: Int
    ) -> Int {
        if pixels.count == aspects.count, pixels.contains(where: { $0 != nil }) {
            return sizedRowsSize(
                after: size, bigger: bigger, aspects: aspects, pixels: pixels, wide: wide, width: width, sizes: sizes,
                step: step)
        }
        let aspect = meanRowsAspect(aspects, wide: wide)
        if Double(aspects.count) <= picturesPerRow(size: Double(size), aspect: aspect, width: width) {
            return min(max(size + (bigger ? step : -step), sizes.lowerBound), sizes.upperBound)
        }
        var ladder = rowsSizes(aspect: aspect, width: width, sizes: sizes, step: step)
        // Mixed shapes may still hold fewer a row at the largest size than at the last step: then it is one too.
        if let last = ladder.last, last < sizes.upperBound,
            laidOutPerRow(aspects, wide: wide, size: sizes.upperBound, width: width)
                < laidOutPerRow(aspects, wide: wide, size: last, width: width) - 0.25
        {
            ladder.append(sizes.upperBound)
        }
        let next = bigger ? ladder.first { $0 > size } : ladder.last { $0 < size }
        return next ?? size
    }

    /// `rowsSize` for a folder with pictures whose places depend on the row height (`layoutAspect`), a small
    /// picture's being as wide as it is drawn: the pictures a full row holds are counted at every size of `step`, laid
    /// out, and each count's step is the size at which its full rows come out nearest the size itself (where the
    /// pictures fill the pane's width at about that height, as `rowsSizes` puts its steps, so a last row, which keeps
    /// the size, is about as high as the rows above it); the smallest size is the first. A step goes to another count,
    /// never to a size that holds the same pictures a row; Make Smaller ends at the smallest size, as the slider does.
    /// Pictures that all fit in one row go a step of points at a time.
    static func sizedRowsSize(
        after size: Int, bigger: Bool, aspects: [Double?], pixels: [PixelSize?], wide: IndexSet, width: Double,
        sizes: ClosedRange<Int>, step: Int
    ) -> Int {
        let sample = sampled(aspects, pixels: pixels, wide: wide)
        func rows(_ height: Int) -> (count: Int, height: Double) {
            let laid = laidOutRows(
                sample.aspects, pixels: sample.pixels, wide: sample.wide, size: height, width: width, all: true)
            return (Int(laid.perRow.rounded()), laid.height)
        }
        if rows(size).count >= aspects.count {
            return min(max(size + (bigger ? step : -step), sizes.lowerBound), sizes.upperBound)
        }
        // Each count's size: the smallest size for the first, then the one whose rows come out nearest it.
        var ladder: [(size: Int, count: Int, off: Double)] = []
        var height = sizes.lowerBound
        while height <= sizes.upperBound {
            let laid = rows(height)
            let off = abs(laid.height - Double(height))
            if let last = ladder.last, last.count == laid.count {
                if ladder.count > 1, off < last.off { ladder[ladder.count - 1] = (height, laid.count, off) }
            } else {
                ladder.append((height, laid.count, off))
            }
            height += max(1, step)
        }
        let now = rows(size).count
        if bigger { return ladder.first { $0.size > size && $0.count < now }?.size ?? size }
        return ladder.last { $0.size < size && $0.count > now }?.size ?? sizes.lowerBound
    }

    /// A few hundred of the pictures, in runs of neighbours taken evenly across the folder, so the layout of a sample
    /// holds the shapes that sit together in it, as an ordered folder has them, and doesn't change as the pane scrolls.
    static func sampled(_ aspects: [Double?], pixels: [PixelSize?] = [], wide: IndexSet = [])
        -> (aspects: [Double?], pixels: [PixelSize?], wide: IndexSet)
    {
        let runs = 10
        let run = 30
        var taken: [Int] = []
        if aspects.count <= runs * run {
            taken = Array(aspects.indices)
        } else {
            for number in 0..<runs {
                let start = number * aspects.count / runs
                taken.append(contentsOf: start..<min(aspects.count, start + run))
            }
        }
        var sampleWide = IndexSet()
        if !wide.isEmpty {
            for (place, index) in taken.enumerated() where wide.contains(index) { sampleWide.insert(place) }
        }
        let samplePixels = pixels.count == aspects.count ? taken.map { pixels[$0] } : []
        return (taken.map { aspects[$0] }, samplePixels, sampleWide)
    }

    /// How many pictures a full row holds on average at `size`, laid out, for a few hundred of `aspects` taken evenly
    /// across the folder, so the answer doesn't change as the pane scrolls.
    static func laidOutPerRow(
        _ aspects: [Double?], pixels: [PixelSize?] = [], wide: IndexSet = [], size: Int, width: Double,
        all: Bool = false
    ) -> Double {
        laidOutRows(aspects, pixels: pixels, wide: wide, size: size, width: width, all: all).perRow
    }

    /// How many pictures a full row holds on average at `size`, laid out, and how high those rows come out; of a
    /// sample of `aspects` (`sampled`), or all of them.
    static func laidOutRows(
        _ aspects: [Double?], pixels: [PixelSize?] = [], wide: IndexSet = [], size: Int, width: Double,
        all: Bool = false
    ) -> (perRow: Double, height: Double) {
        let (sample, samplePixels, sampleWide) =
            all ? (aspects, pixels, wide) : sampled(aspects, pixels: pixels, wide: wide)
        let metrics = Metrics(size: Double(size), layout: .rows, caption: .none, captionPlace: .under)
        let full = PreviewPlaces(
            metrics: metrics, width: width, aspects: sample, pixels: samplePixels, wide: sampleWide
        ).rows.dropLast()
        guard !full.isEmpty else { return (Double(sample.count), Double(size)) }
        let count = Double(full.count)
        return (
            // A row of small pictures measured at the height it was laid out at, where it fills the pane.
            Double(full.reduce(0) { $0 + $1.items.count }) / count,
            full.reduce(0) { $0 + ($1.laidHeight ?? $1.pictureHeight) } / count
        )
    }
}
