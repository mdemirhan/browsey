// The Previews view's places: Grid's squares and Rows' rows filled to the pane's width, captions under and over,
// groups, the keys and drag-to-select
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct PreviewGridTests {
    private func metrics(
        _ layout: PreviewsLayout, size: Double = 160, caption: PreviewCaption = .name,
        place: PreviewCaptionPlace = .under, header: Double = 40
    ) -> PreviewPlaces.Metrics {
        PreviewPlaces.Metrics(size: size, layout: layout, caption: caption, captionPlace: place, headerExtent: header)
    }

    private let padding = PreviewPlaces.paddingInline
    private let gap = PreviewPlaces.gap

    // MARK: Grid

    // A pane 1000 wide holds five places of 160 a row; the columns share the width, each place in the middle of its
    // own, and a row is the place and the caption under it.
    @Test func gridPlacesAreSquaresOfTheSizeInColumnsThatShareThePanesWidth() throws {
        let places = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: Array(repeating: nil, count: 12))
        #expect(places.gridColumns == 5)
        #expect(places.rows.map(\.items) == [0..<5, 5..<10, 10..<12])
        let pitch = (1000 - padding * 2 + gap) / 5
        for index in 0..<12 {
            let place = try #require(places.place(ofItem: index))
            #expect(place.width == 160)
            let column = Double(index % 5)
            #expect(place.x == (padding + column * pitch + (pitch - gap - 160) / 2).rounded())
        }
        let extent = 160 + PreviewPlaces.captionGap + PreviewPlaces.nameLineHeight
        #expect(places.place(ofItem: 0)?.height == extent)
        #expect(places.rows[1].top == PreviewPlaces.paddingTop + extent + gap)
        #expect(places.contentHeight == PreviewPlaces.paddingTop + 3 * extent + 2 * gap + PreviewPlaces.paddingBottom)
    }

    // A picture sits whole inside its square, standing on its foot in the middle across, as Finder sets icons on a
    // line, and every caption of a row is on one line under the squares, whatever the pictures' shapes.
    @Test func gridPicturesStandOnTheirSquaresFootWithTheRowsCaptionsOnOneLine() throws {
        let places = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: [2, 0.5, nil])
        let place = try #require(places.place(ofItem: 0))
        let wide = try #require(places.picture(ofItem: 0))
        #expect(wide.width == 160 && wide.height == 80)
        #expect(wide.x == place.x && wide.maxY == place.y + 160)
        let tall = try #require(places.picture(ofItem: 1))
        #expect(tall.width == 80 && tall.height == 160 && tall.x == (places.place(ofItem: 1)?.x ?? 0) + 40)
        // A shape not known yet is the whole square.
        let unknown = try #require(places.picture(ofItem: 2))
        #expect(unknown.width == 160 && unknown.height == 160)
        let captions = try (0..<3).map { try #require(places.caption(ofItem: $0)) }
        #expect(Set(captions.map(\.y)).count == 1)
        #expect(captions[0].y == wide.maxY + PreviewPlaces.captionGap)
        #expect(captions[0].x == place.x && captions[0].width == place.width)
    }

    // In Rows a picture beyond the shapes laid out fills its place, its caption on the row's line.
    @Test func rowsPicturesBeyondTheShapesFillTheirPlace() throws {
        let places = PreviewPlaces(metrics: metrics(.rows), width: 2400, aspects: [1.5, 20, 1.5])
        let panorama = try #require(places.picture(ofItem: 1))
        let room = try #require(places.pictureRoom(ofItem: 1))
        #expect(panorama == room)
        #expect(places.rows.count == 1)
        let captions = try (0..<3).map { try #require(places.caption(ofItem: $0)) }
        #expect(Set(captions.map(\.y)).count == 1)
    }

    // A caption over the picture takes no room of its own: it is over the picture's foot, as wide as the picture.
    @Test func aCaptionOverThePictureTakesNoRoomAndSitsOnItsFoot() throws {
        let places = PreviewPlaces(
            metrics: metrics(.grid, caption: .details, place: .over), width: 1000, aspects: [1.5, 1.5])
        #expect(places.place(ofItem: 0)?.height == 160)
        let picture = try #require(places.picture(ofItem: 0))
        let caption = try #require(places.caption(ofItem: 0))
        #expect(caption.maxY == picture.maxY - PreviewPlaces.overInset)
        #expect(caption.x == picture.x + PreviewPlaces.overInset)
        #expect(caption.width == picture.width - 2 * PreviewPlaces.overInset)
        #expect(caption.height == PreviewPlaces.nameLineHeight + PreviewPlaces.detailLineHeight)
        // No captions at all: none, and the place is the square.
        let none = PreviewPlaces(metrics: metrics(.grid, caption: .none), width: 1000, aspects: [1.5])
        #expect(none.caption(ofItem: 0) == nil && none.place(ofItem: 0)?.height == 160)
    }

    // A pane narrower than the size has one column, its place as wide as there is room.
    @Test func aPaneNarrowerThanTheSizeHasOnePlaceAsWideAsItsRoom() {
        let places = PreviewPlaces(metrics: metrics(.grid, size: 512), width: 300, aspects: [1, 1])
        #expect(places.gridColumns == 1)
        #expect(places.place(ofItem: 0)?.width == 300 - padding * 2)
        #expect(places.rows.count == 2)
    }

    // MARK: Rows

    /// Every full row ends at the pane's right padding, its pictures one gap apart, in the list's order.
    private func checkFills(_ places: PreviewPlaces, full rows: Range<Int>) throws {
        for number in rows {
            let row = places.rows[number]
            var left = padding
            for index in row.items {
                let place = try #require(places.place(ofItem: index))
                #expect(place.x == left)
                left = place.maxX + gap
            }
            #expect(left - gap == places.width - padding)
        }
    }

    // Photos of three by two at 160 in a pane 1000 wide: four fit with a row a point lower, three would make it a
    // third higher. Each row is filled to the pane's width, and the last keeps the height chosen.
    @Test func rowsAreFilledToThePanesWidthAndTheLastKeepsTheSize() throws {
        let places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1.5, count: 10))
        #expect(places.rows.map(\.items) == [0..<4, 4..<8, 8..<10])
        #expect(places.rows[0].pictureHeight == 159)
        try checkFills(places, full: 0..<2)
        // The last row: 160 high, each picture its own width, from the left.
        #expect(places.rows[2].pictureHeight == 160)
        #expect(places.place(ofItem: 8)?.width == 240 && places.place(ofItem: 9)?.x == padding + 240 + gap)
        // In Rows a picture fills its place, as its place has its shape.
        #expect(
            places.picture(ofItem: 0)
                == GridRect(x: padding, y: places.rows[0].top, width: places.place(ofItem: 0)!.width, height: 159))
    }

    // Three pictures twice as wide as high nearly fill a pane 1000 wide at 160: the row grows a little to fill it,
    // where taking the fourth would shrink it by a quarter.
    @Test func aRowGrowsALittleWhereThatIsNearerThanShrinkingToTakeTheNextPicture() throws {
        let places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 2, count: 4))
        #expect(places.rows.map(\.items) == [0..<3, 3..<4])
        #expect(places.rows[0].pictureHeight == 160)
        try checkFills(places, full: 0..<1)
    }

    // Upright and wide pictures each take their own width in a row of one height.
    @Test func eachPictureInARowIsAsWideAsItsShapeSays() throws {
        let places = PreviewPlaces(
            metrics: metrics(.rows, caption: .none), width: 1000, aspects: [0.75, 1.5, 1, 0.5, 2])
        let row = places.rows[0]
        for index in row.items {
            let place = try #require(places.place(ofItem: index))
            let aspect = [0.75, 1.5, 1, 0.5, 2][index]
            // The widths make up what rounding the height to whole points left: within a point or two of the shape.
            #expect(abs(place.width - aspect * row.pictureHeight) <= 2 + aspect)
        }
    }

    // A file whose shape isn't known is a square; a panorama past the widest shape Rows lays out keeps a row of a
    // sensible height and fills its place, its middle shown; a strip past the tallest, a third as wide as high.
    @Test func anUnknownShapeIsASquareAndAnExtremeOneFillsItsPlace() throws {
        let square = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: [nil])
        #expect(square.place(ofItem: 0)?.width == 160)
        let panorama = PreviewPlaces(metrics: metrics(.rows), width: 1600, aspects: [20, 1])
        let room = try #require(panorama.pictureRoom(ofItem: 0))
        // Laid out as eight times as wide as high, and the picture filling that.
        #expect(abs(room.width / panorama.rows[0].pictureHeight - 8) < 0.1)
        #expect(panorama.drawing(ofItem: 0)?.picture == room && panorama.drawing(ofItem: 0)?.fills == true)
        #expect(panorama.reach(ofItem: 0) == room)
        let strip = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: [1.0 / 500])
        let tall = try #require(strip.pictureRoom(ofItem: 0))
        #expect(abs(tall.width - 160.0 / 3) <= 1 && strip.picture(ofItem: 0) == tall)
    }

    // A picture whose pixels are known is drawn at most twice them, or at an icon's size where that is larger: filling
    // its place where it can, otherwise whole on its place's foot, its place about as wide as it is drawn.
    @Test(arguments: [
        // width, height in pixels; the size; whether it fills; the picture drawn, width and height.
        (12000.0, 400.0, 192.0, true, 1536.0, 192.0),
        (12000, 400, 512, true, 4096, 512),
        (3700, 100, 192, true, 1536, 192),
        (3700, 100, 512, false, 4096, 111),
        (468, 60, 192, false, 936, 120),
        (88, 31, 192, false, 176, 62),
        (16, 16, 192, false, 128, 128),
        (1, 500, 192, false, 2, 192),
        (600, 400, 192, true, 288, 192),
    ])
    func aPictureIsDrawnAtMostTwiceItsPixelsOrAnIconsSize(
        width: Double, height: Double, size: Double, fills: Bool, drawnWidth: Double, drawnHeight: Double
    ) throws {
        let pixels = PreviewPlaces.PixelSize(width: width, height: height)
        let places = PreviewPlaces(
            metrics: metrics(.rows, size: size, caption: .none), width: 5000, aspects: [width / height],
            pixels: [pixels])
        let drawn = try #require(places.drawing(ofItem: 0))
        let room = try #require(places.pictureRoom(ofItem: 0))
        #expect(abs(drawn.picture.width - drawnWidth) <= 1 && abs(drawn.picture.height - drawnHeight) <= 1)
        // On its place's foot, in the middle across.
        #expect(
            drawn.picture.maxY == room.maxY
                && abs(drawn.picture.x + drawn.picture.width / 2 - room.x - room.width / 2) <= 1)
        if fills {
            #expect(drawn.fills && drawn.picture == room && drawn.square == nil)
        } else {
            // Its place as wide as it is drawn, or as an icon; its row, alone, as high as it is drawn, or half the size.
            #expect(abs(room.width - max(drawnWidth, (size * 2 / 3).rounded())) <= 2)
            #expect(room.height == max(drawnHeight, size / 2).rounded() || room.height == size)
            // Drawn smaller than its place, or filling a place made exactly its own by its row coming down.
            #expect(drawn.limited || drawn.picture == room)
            if drawn.limited {
                #expect(drawn.square?.maxY == room.maxY)
            }
        }
    }

    // A small picture with captions over the pictures keeps its caption below it inside its place, the picture and
    // its icon's square above it, so neither is hidden; a drag's box takes it on the picture (thickened where thin)
    // or the caption, each apart, never on the empty room beside them.
    @Test func aSmallPicturesCaptionIsBelowItWithCaptionsOnTop() throws {
        let favicon = PreviewPlaces.PixelSize(width: 16, height: 16)
        let banner = PreviewPlaces.PixelSize(width: 468, height: 60)
        let places = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .name, place: .over), width: 2000, aspects: [1, 7.8],
            pixels: [favicon, banner])
        let room = try #require(places.pictureRoom(ofItem: 0))
        let drawn = try #require(places.drawing(ofItem: 0))
        let caption = try #require(drawn.caption)
        #expect(drawn.captionBelow && drawn.limited)
        #expect(drawn.picture.width == 128 && drawn.picture.height == 128)
        #expect(drawn.picture.maxY == caption.y - PreviewPlaces.captionGap && caption.maxY == room.maxY)
        #expect(drawn.square == drawn.picture)
        #expect(caption.x == room.x && caption.width == room.width)
        let wide = try #require(places.drawing(ofItem: 1))
        let square = try #require(wide.square)
        #expect(wide.picture.width == 936 && square.width == 128 && square.maxY == wide.picture.maxY)
        // Drawn thicker than a third of the row, it takes clicks on itself.
        #expect(places.reach(ofItem: 1) == wide.picture)
        func hit(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> [String] {
            places.hits(
                box: DragSelectionBox(left: left, top: top, right: right, bottom: bottom), entryPaths: ["a", "b"]
            )
            .map(\.path.string)
        }
        #expect(hit(wide.picture.x + 2, wide.picture.y + 2, wide.picture.x + 4, wide.picture.y + 4) == ["b"])
        #expect(hit(caption.x + 2, caption.y + 2, caption.x + 4, caption.y + 4) == ["a"])
        // Above the banner: nothing drawn, nothing taken.
        let wing = wide.picture.x + 20
        #expect(hit(wing, square.y + 2, wing + 4, wide.picture.y - 6) == [])
    }

    // A picture drawn whole and too thin for its ring, marks and a caption over it (a panorama in Grid, a strip) is
    // taken as one drawn smaller than its place: its caption below it inside its square with captions On Top, and an
    // icon's square for its marks. A photo of a usual shape keeps its caption on top.
    @Test func aThinPictureKeepsItsCaptionBelowAndItsMarksOnTheSquare() throws {
        let places = PreviewPlaces(
            metrics: metrics(.grid, caption: .name, place: .over), width: 1000, aspects: [30, 1.0 / 80, 1.5])
        let square = try #require(places.pictureRoom(ofItem: 0))
        let panorama = try #require(places.drawing(ofItem: 0))
        let caption = try #require(panorama.caption)
        #expect(panorama.limited && panorama.captionBelow && panorama.square != nil)
        #expect(caption.maxY == square.maxY && panorama.picture.maxY <= caption.y)
        let strip = try #require(places.drawing(ofItem: 1))
        #expect(strip.limited && strip.captionBelow && strip.caption != nil)
        let photo = try #require(places.drawing(ofItem: 2))
        #expect(!photo.limited && !photo.captionBelow)
    }

    // A row whose pictures are all drawn smaller than their places is as high as its tallest, never under half the
    // size chosen, its places as wide as laid out; a row with a photo in it keeps the height it was laid out at.
    @Test func aRowOfSmallPicturesIsAsHighAsItsTallest() throws {
        let button = PreviewPlaces.PixelSize(width: 88, height: 31)
        let favicon = PreviewPlaces.PixelSize(width: 16, height: 16)
        let buttons = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .none), width: 600,
            aspects: Array(repeating: 88.0 / 31, count: 6),
            pixels: Array(repeating: button, count: 6))
        #expect(buttons.rows[0].pictureHeight == 96)
        let drawn = try #require(buttons.drawing(ofItem: 0))
        #expect(
            drawn.picture.width == 176 && drawn.picture.height == 62 && drawn.picture.maxY == buttons.rows[0].top + 96)
        let icons = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .none), width: 600, aspects: Array(repeating: 1, count: 6),
            pixels: Array(repeating: favicon, count: 6))
        #expect(icons.rows[0].pictureHeight == 128)
        #expect(icons.drawing(ofItem: 0)?.picture.height == 128)
        // With names over the pictures, room for the name below them too.
        let named = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .name, place: .over), width: 600,
            aspects: Array(repeating: 1, count: 6), pixels: Array(repeating: favicon, count: 6))
        #expect(named.rows[0].pictureHeight == 128 + PreviewPlaces.captionGap + PreviewPlaces.nameLineHeight)
        // A photo among them: the row as laid out.
        let mixed = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .none), width: 2000, aspects: [88.0 / 31, 1.5, 88.0 / 31],
            pixels: [button, PreviewPlaces.PixelSize(width: 3000, height: 2000), button])
        #expect(mixed.rows[0].pictureHeight >= 160)
    }

    // A shorter row keeps what the row of the size chosen showed: a caption that fitted still fits, a small picture
    // keeps the size the icon's allowance gives it, a banner stays whole when captions come on; and in Grid at the
    // smallest size an ordinary wide photo keeps its details over it, as there is no room below it.
    @Test func aShorterRowKeepsItsCaptionsAndItsPicturesSizes() throws {
        let wide = PreviewPlaces(
            metrics: metrics(.rows, size: 96, caption: .details, place: .over), width: 2000, aspects: [4],
            pixels: [PreviewPlaces.PixelSize(width: 64, height: 16)])
        #expect(wide.drawing(ofItem: 0)?.caption != nil)
        let small = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .name, place: .over), width: 2000, aspects: [4],
            pixels: [PreviewPlaces.PixelSize(width: 32, height: 8)])
        let drawn = try #require(small.drawing(ofItem: 0))
        #expect(drawn.picture.width == 128 && drawn.picture.height == 32)
        let banner = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .name, place: .over), width: 824, aspects: [10],
            pixels: [PreviewPlaces.PixelSize(width: 600, height: 60)])
        let whole = try #require(banner.drawing(ofItem: 0))
        #expect(!whole.fills && abs(whole.picture.width / whole.picture.height - 10) < 0.2)
        let grid = PreviewPlaces(
            metrics: metrics(.grid, size: 64, caption: .details, place: .over), width: 1000, aspects: [1.6],
            pixels: [PreviewPlaces.PixelSize(width: 1600, height: 1000)])
        let photo = try #require(grid.drawing(ofItem: 0))
        #expect(photo.caption != nil && !photo.captionBelow && !photo.limited)
    }

    // In Grid a small picture is drawn twice its pixels, or as an icon, on its square's foot; a large one as before.
    @Test func gridDrawsASmallPictureAtMostTwiceItsPixels() throws {
        let places = PreviewPlaces(
            metrics: metrics(.grid), width: 1000, aspects: [1, 4.0 / 3],
            pixels: [
                PreviewPlaces.PixelSize(width: 64, height: 64), PreviewPlaces.PixelSize(width: 2000, height: 1500),
            ])
        let small = try #require(places.drawing(ofItem: 0))
        let square = try #require(places.pictureRoom(ofItem: 0))
        #expect(small.picture.width == 128 && small.picture.maxY == square.maxY && small.limited)
        let large = try #require(places.drawing(ofItem: 1))
        #expect(large.picture.width == 160 && large.picture.height == 120 && !large.limited && large.square == nil)
    }

    // A caption under takes room below the picture in Rows too, as wide as the picture.
    @Test func aCaptionUnderIsBelowThePictureInRowsAsWideAsIt() throws {
        let places = PreviewPlaces(
            metrics: metrics(.rows, caption: .details), width: 1000, aspects: Array(repeating: 1.5, count: 5))
        let picture = try #require(places.picture(ofItem: 0))
        let caption = try #require(places.caption(ofItem: 0))
        #expect(caption.y == picture.maxY + PreviewPlaces.captionGap)
        #expect(caption.x == picture.x && caption.width == picture.width)
        #expect(places.rows[1].top == caption.maxY + gap)
    }

    // Any shapes, any width, any size: rows hold the items in order, each full row fills the pane, rows never meet,
    // and no picture goes past the pane's padding.
    @Test func randomShapesAlwaysFillTheirRowsInOrder() throws {
        var random = SeededGenerator(seed: 20_261_129)
        for _ in 0..<200 {
            let count = Int.random(in: 1...60, using: &random)
            let aspects: [Double?] = (0..<count).map { _ in
                Bool.random(using: &random) ? nil : Double.random(in: 0.1...12, using: &random)
            }
            let width = Double(Int.random(in: 200...2400, using: &random))
            let size = Double(Int.random(in: 8...64, using: &random) * 8)
            let places = PreviewPlaces(metrics: metrics(.rows, size: size), width: width, aspects: aspects)
            #expect(places.rows.flatMap { Array($0.items) } == Array(0..<count))
            try checkFills(places, full: 0..<(places.rows.count - 1))
            for (first, second) in zip(places.rows, places.rows.dropFirst()) {
                #expect(second.top >= first.top + first.pictureHeight + gap)
            }
            for index in 0..<count {
                let place = try #require(places.place(ofItem: index))
                #expect(place.x >= padding && place.maxX <= width - padding + 0.5)
            }
        }
    }

    // MARK: Rows settled

    // A row shows once its pictures' shapes are known and the next picture's, which it looked at: waiting at a row's
    // middle, it and every row after wait; at a row's first picture, the row before waits too, but not across a
    // group, whose last row looks at no picture after it. Nothing waits in Grid, or where no shape is to come.
    @Test func aRowIsSettledOnceItsShapesAndTheNextPicturesAreKnown() {
        let rows = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1.5, count: 10))
        #expect(rows.rows.map(\.items) == [0..<4, 4..<8, 8..<10])
        #expect(rows.settledEnd(firstWaiting: nil) == 10)
        #expect(rows.settledEnd(firstWaiting: 6) == 4)
        #expect(rows.settledEnd(firstWaiting: 9) == 8)
        #expect(rows.settledEnd(firstWaiting: 4) == 0)
        #expect(rows.settledEnd(firstWaiting: 8) == 4)
        #expect(rows.settledEnd(firstWaiting: 0) == 0)
        let grouped = PreviewPlaces(
            metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1.5, count: 10), groupCounts: [4, 6])
        #expect(grouped.rows.map(\.items) == [0..<4, 4..<8, 8..<10])
        #expect(grouped.settledEnd(firstWaiting: 4) == 4)
        let grid = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: Array(repeating: nil, count: 10))
        #expect(grid.settledEnd(firstWaiting: 3) == 10)
    }

    // What makes a row safe to show: the rows before the settled end come out the same, place for place, whatever
    // shapes the pictures still to come turn out to have, grouped or not.
    @Test func theRowsBeforeTheSettledEndNeverMoveWhateverShapesCome() throws {
        var random = SeededGenerator(seed: 20_261_130)
        for _ in 0..<300 {
            let count = Int.random(in: 1...80, using: &random)
            let real: [Double?] = (0..<count).map { _ in
                Int.random(in: 0..<8, using: &random) == 0 ? nil : Double.random(in: 0.3...4, using: &random)
            }
            let waiting = Int.random(in: 0..<count, using: &random)
            let width = Double(Int.random(in: 300...2400, using: &random))
            let size = Double(Int.random(in: 8...48, using: &random) * 8)
            let groups: [Int]? =
                Bool.random(using: &random)
                ? nil
                : {
                    var left = count
                    var counts: [Int] = []
                    while left > 0 {
                        let next = min(left, Int.random(in: 1...20, using: &random))
                        counts.append(next)
                        left -= next
                    }
                    return counts
                }()
            // Before: the waiting picture and some after it not known yet.
            let before = real.enumerated().map { index, aspect in
                index == waiting || (index > waiting && Bool.random(using: &random)) ? nil : aspect
            }
            let shown = PreviewPlaces(
                metrics: metrics(.rows, size: size), width: width, aspects: before, groupCounts: groups)
            let end = shown.settledEnd(firstWaiting: waiting)
            #expect(end <= waiting)
            let after = PreviewPlaces(
                metrics: metrics(.rows, size: size), width: width, aspects: real, groupCounts: groups)
            for index in 0..<end {
                #expect(shown.place(ofItem: index) == after.place(ofItem: index), "item \(index) of \(count)")
                #expect(shown.picture(ofItem: index) == after.picture(ofItem: index))
            }
        }
    }

    // A picture whose shape came after its row was shown, narrower than its place, is drawn whole inside it, standing
    // on its foot in the middle across: no place moves, so the row keeps its edge at the pane's right.
    @Test func aLateNarrowerPictureIsDrawnWholeInsideItsPlace() throws {
        var places = PreviewPlaces(
            metrics: metrics(.rows, caption: .none), width: 1000, aspects: [1, 1, 1, 1, 1, 1.5, 1.5, 1.5, 1.5])
        let before = places
        let room = try #require(places.pictureRoom(ofItem: 1))
        #expect(places.settleLate(1, aspect: 0.5) == .drawn(1))
        for item in 0..<9 { #expect(places.place(ofItem: item) == before.place(ofItem: item)) }
        #expect(places.contentHeight == before.contentHeight)
        let picture = try #require(places.picture(ofItem: 1))
        #expect(picture.height == room.height && picture.width == (room.height / 2).rounded())
        #expect(picture.maxY == room.maxY && abs(picture.x + picture.width / 2 - room.x - room.width / 2) <= 1)
        #expect(places.aspect(ofItem: 1) == 0.5)
        // A small picture that came late is drawn no larger than the rule allows inside its place.
        #expect(places.settleLate(3, aspect: 1, pixels: PreviewPlaces.PixelSize(width: 16, height: 16)) == .drawn(3))
        let small = try #require(places.drawing(ofItem: 3))
        #expect(small.picture.width < (places.pictureRoom(ofItem: 3)?.width ?? 0) && small.limited)
        #expect(places.place(ofItem: 3) == before.place(ofItem: 3))
    }

    // As wide or wider than its place, a late picture keeps its place and is drawn whole inside it, standing on its
    // foot in the middle across; nothing else changes. A shape taken in later as a new layout would take it is laid
    // out by it again. In Grid, whose squares no shape moves, a late shape is only drawn by.
    @Test func aLateWiderPictureIsDrawnWholeInsideItsPlace() throws {
        var places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1, count: 9))
        let before = places
        let room = try #require(places.pictureRoom(ofItem: 2))
        #expect(places.settleLate(2, aspect: 2) == .drawn(2))
        #expect(places.place(ofItem: 2) == before.place(ofItem: 2))
        let picture = try #require(places.picture(ofItem: 2))
        #expect(picture.width == room.width && picture.height == (room.width / 2).rounded())
        #expect(picture.maxY == room.maxY && picture.x == room.x)
        #expect(places.aspect(ofItem: 2) == 2)
        for item in 0..<9 where item != 2 { #expect(places.place(ofItem: item) == before.place(ofItem: item)) }
        // The same again changes nothing; a rounding's worth neither.
        #expect(places.settleLate(2, aspect: 2) == .none)
        #expect(places.settleLate(2, aspect: 2.005) == .none)
        // The shape it was laid out by after all: drawn as it was.
        #expect(places.settleLate(2, aspect: 1) == .drawn(2))
        #expect(places.picture(ofItem: 2) == room && places.aspect(ofItem: 2) == 1)
        #expect(places.settleLate(2, aspect: 1) == .none)
        places.settleLate(2, aspect: 2)
        places.reshape([(index: 2, aspect: 2)])
        #expect(places.picture(ofItem: 2) == places.pictureRoom(ofItem: 2))

        var grid = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: [nil, nil])
        let square = grid.place(ofItem: 0)
        #expect(grid.settleLate(0, aspect: 2) == .drawn(0))
        #expect(grid.place(ofItem: 0) == square && grid.picture(ofItem: 0)?.height == 80)
        #expect(grid.settleLate(0, aspect: 2) == .none)
    }

    // A wider picture drawn inside its place keeps the shape the place was laid out by apart: a less wide one after it
    // is measured against that place, and one of the place's own shape draws it as it was; a narrower one after it
    // takes its width from the place as laid out. Laid out again by the wide shape, the place takes it.
    @Test func aLateWiderShapeLeavesThePlacesOwnShapeAsItWas() throws {
        var places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1, count: 9))
        let before = places
        let width = try #require(places.place(ofItem: 2)?.width)
        #expect(places.settleLate(2, aspect: 2.4) == .drawn(2))
        #expect(places.settleLate(2, aspect: 1.5) == .drawn(2))
        #expect(places.place(ofItem: 2) == before.place(ofItem: 2))
        #expect(places.settleLate(2, aspect: 1) == .drawn(2))
        #expect(places.picture(ofItem: 2) == places.pictureRoom(ofItem: 2))
        #expect(places.settleLate(2, aspect: 2.4) == .drawn(2))
        #expect(places.settleLate(2, aspect: 0.5) == .drawn(2))
        #expect(places.place(ofItem: 2)?.width == width)

        var wide = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1, count: 9))
        wide.settleLate(4, aspect: 2)
        wide.reshape([(index: 4, aspect: 2)])
        let laidOut = PreviewPlaces(
            metrics: metrics(.rows), width: 1000, aspects: [1, 1, 1, 1, 2, 1, 1, 1, 1])
        #expect(wide.place(ofItem: 4) == laidOut.place(ofItem: 4))
        #expect(wide.picture(ofItem: 4) == wide.pictureRoom(ofItem: 4))
    }

    // A late wide shape drawn inside its place goes with the next layout of that place, whatever shape it is given,
    // the one it was laid out by included. A shape within a rounding of its place's moves nothing, narrower or wider.
    @Test func aLateShapeGoesWithItsPlacesNextLayoutAndARoundingMovesNothing() throws {
        var places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1, count: 9))
        let laidOut = places
        #expect(places.settleLate(2, aspect: 2) == .drawn(2))
        #expect(places.reshape([(index: 2, aspect: 1)]) != 0..<0)
        #expect(places.picture(ofItem: 2) == places.pictureRoom(ofItem: 2))
        #expect(places.place(ofItem: 2) == laidOut.place(ofItem: 2))
        // Within 0.01 of its place's shape: nothing, at a large row height too.
        var large = PreviewPlaces(
            metrics: metrics(.rows), width: 3000, aspects: [16.0 / 9, 1, 1, 1, 1, 1].map { Optional($0) })
        let before = large
        #expect(large.settleLate(0, aspect: 16.0 / 9 - 0.006) == .none)
        #expect(large.settleLate(0, aspect: 16.0 / 9 + 0.006) == .none)
        #expect(large.place(ofItem: 1) == before.place(ofItem: 1))
    }

    // Make Bigger and Make Smaller go by the shapes Rows lays out, a movie whose shape isn't known at 16:9.
    @Test func theSizeStepsTakeMoviesAsRowsLaysThemOut() {
        let unknown: [Double?] = Array(repeating: nil, count: 400)
        let wide = IndexSet(integersIn: 0..<400)
        /// Every size Make Bigger goes through from the smallest.
        func ladder(_ aspects: [Double?], wide: IndexSet = []) -> [Int] {
            var sizes = [64]
            while let last = sizes.last, last < 512 {
                let next = PreviewPlaces.rowsSize(
                    after: last, bigger: true, aspects: aspects, wide: wide, width: 1600, sizes: 64...512, step: 8)
                guard next > last else { break }
                sizes.append(next)
            }
            return sizes
        }
        let asMovies = ladder(unknown, wide: wide)
        #expect(asMovies == ladder(Array(repeating: 16.0 / 9, count: 400)))
        #expect(asMovies != ladder(unknown))
        #expect(abs(PreviewPlaces.meanRowsAspect(unknown, wide: wide) - 16.0 / 9) < 1e-9)
    }

    // MARK: Movies

    // Rows lays a movie whose shape isn't known out 16:9, as a movie of that shape: its place moves nothing once its
    // preview says 16:9. Known, its own shape is laid out; Grid's squares are as they are, and so is how the picture
    // is drawn while its shape isn't known (filling its place).
    @Test func aMovieWhoseShapeIsntKnownIsLaidOutWide() throws {
        let unknown: [Double?] = [1, nil, 1, nil, 0.75, 1.5]
        let wide = PreviewPlaces(metrics: metrics(.rows), width: 1200, aspects: unknown, wide: [1, 3])
        let asIf = PreviewPlaces(
            metrics: metrics(.rows), width: 1200, aspects: [1, 16.0 / 9, 1, 16.0 / 9, 0.75, 1.5])
        for index in 0..<6 { #expect(wide.place(ofItem: index) == asIf.place(ofItem: index)) }
        #expect(wide.picture(ofItem: 1) == wide.pictureRoom(ofItem: 1))
        #expect(wide.aspect(ofItem: 1) == nil)
        // An item not among them, shape unknown: a square, as before.
        let squares = PreviewPlaces(metrics: metrics(.rows), width: 1200, aspects: unknown)
        let asSquares = PreviewPlaces(metrics: metrics(.rows), width: 1200, aspects: [1, 1, 1, 1, 0.75, 1.5])
        for index in 0..<6 { #expect(squares.place(ofItem: index) == asSquares.place(ofItem: index)) }
        // Its preview at 16:9 changes nothing; its own shape known, it is laid out by it.
        var settled = wide
        #expect(settled.settleLate(1, aspect: 16.0 / 9) == .none)
        var known = wide
        known.reshape([(index: 3, aspect: 0.5625)])
        let asKnown = PreviewPlaces(
            metrics: metrics(.rows), width: 1200, aspects: [1, 16.0 / 9, 1, 0.5625, 0.75, 1.5])
        for index in 0..<6 { #expect(known.place(ofItem: index) == asKnown.place(ofItem: index)) }
        // Its shape known no longer (no preview after all): 16:9 again.
        known.reshape([(index: 3, aspect: nil)])
        for index in 0..<6 { #expect(known.place(ofItem: index) == wide.place(ofItem: index)) }
        // Grid: squares, whatever the movies.
        let grid = PreviewPlaces(metrics: metrics(.grid), width: 1200, aspects: unknown, wide: [1, 3])
        let gridAsIs = PreviewPlaces(metrics: metrics(.grid), width: 1200, aspects: unknown)
        for index in 0..<6 {
            #expect(grid.place(ofItem: index) == gridAsIs.place(ofItem: index))
            #expect(grid.picture(ofItem: index) == gridAsIs.picture(ofItem: index))
        }
    }

    // MARK: New shapes

    // Shapes taken in a few at a time lay the places out exactly as a new layout of all the shapes would, in both
    // layouts, grouped or not, whatever the changes.
    @Test func newShapesTakenInLayOutAsANewLayoutWould() {
        var random = SeededGenerator(seed: 20_261_130)
        func shape() -> Double? { Bool.random(using: &random) ? nil : Double.random(in: 0.1...12, using: &random) }
        for _ in 0..<400 {
            let count = Int.random(in: 1...120, using: &random)
            var aspects: [Double?] = (0..<count).map { _ in shape() }
            let width = Double(Int.random(in: 200...2400, using: &random))
            let layout: PreviewsLayout = Int.random(in: 0..<4, using: &random) == 0 ? .grid : .rows
            let look = metrics(layout, size: Double(Int.random(in: 8...40, using: &random) * 8))
            var groupCounts: [Int]?
            if Bool.random(using: &random) {
                var left = count
                var counts: [Int] = []
                while left > 0 {
                    let next = min(left, Int.random(in: 0...30, using: &random))
                    counts.append(next)
                    left -= next
                }
                groupCounts = counts
            }
            var places = PreviewPlaces(metrics: look, width: width, aspects: aspects, groupCounts: groupCounts)
            for _ in 0..<3 {
                // A run of files read together, or a few anywhere.
                let changes: [(index: Int, aspect: Double?)]
                if Bool.random(using: &random) {
                    let start = Int.random(in: 0..<count, using: &random)
                    let end = min(count, start + Int.random(in: 1...20, using: &random))
                    changes = (start..<end).map { ($0, shape()) }
                } else {
                    changes = (0..<Int.random(in: 1...4, using: &random)).map { _ in
                        (Int.random(in: 0..<count, using: &random), shape())
                    }
                }
                for (index, aspect) in changes { aspects[index] = aspect }
                let before = places
                let laidOut = places.reshape(changes)
                let whole = PreviewPlaces(metrics: look, width: width, aspects: aspects, groupCounts: groupCounts)
                #expect(places == whole)
                // What is to be drawn again holds every item whose place or picture changed besides moving.
                for index in 0..<count {
                    guard let was = before.place(ofItem: index), let now = whole.place(ofItem: index),
                        let wasPicture = before.picture(ofItem: index), let nowPicture = whole.picture(ofItem: index)
                    else { continue }
                    let moved = now.y - was.y
                    let same =
                        was.x == now.x && was.width == now.width && was.height == now.height
                        && wasPicture.x == nowPicture.x && wasPicture.y + moved == nowPicture.y
                        && wasPicture.width == nowPicture.width && wasPicture.height == nowPicture.height
                    if !same { #expect(laidOut.contains(index)) }
                }
            }
        }
    }

    // A change far down a long folder of mixed shapes lays out the rows from it until they fall in step with those
    // laid out before, not the folder.
    @Test func aChangeLaysOutOnlyTheRowsItMoves() {
        var random = SeededGenerator(seed: 20_261_131)
        let aspects: [Double?] = (0..<10_000).map { _ in [1.5, 0.67, 1, 1.78][Int.random(in: 0..<4, using: &random)] }
        var places = PreviewPlaces(metrics: metrics(.rows), width: 1200, aspects: aspects)
        let laidOut = places.reshape([(index: 5_000, aspect: 3)])
        #expect(laidOut.lowerBound >= 4_980 && laidOut.upperBound < 9_000)
        var changed = aspects
        changed[5_000] = 3
        #expect(places == PreviewPlaces(metrics: metrics(.rows), width: 1200, aspects: changed))
        // In Grid a shape moves nothing: only the item changed is drawn again.
        var grid = PreviewPlaces(metrics: metrics(.grid), width: 1200, aspects: aspects)
        #expect(grid.reshape([(index: 5_000, aspect: 3)]) == 5_000..<5_001)
        #expect(grid.aspect(ofItem: 5_000) == 3)
        // The same shape again changes nothing.
        #expect(grid.reshape([(index: 5_000, aspect: 3)]).isEmpty)
    }

    // MARK: Rows' steps

    // In Rows, Make Bigger and Make Smaller step as Photos does, by the pictures a full row holds: about one fewer or
    // more each step, from the most at the smallest size to one at the largest, worked out from the whole folder's
    // shapes, so the steps are the same wherever the pane is scrolled and every step reaches the ends.
    @Test func rowsStepByThePicturesARow() throws {
        var random = SeededGenerator(seed: 20_261_201)
        let mixed: [Double?] = (0..<200).map { _ in [1.5, 0.67, 1.33, nil][Int.random(in: 0..<4, using: &random)] }
        let uniform: [Double?] = Array(repeating: 1.5, count: 200)
        for aspects in [uniform, mixed] {
            for width in [700.0, 1200, 2000] {
                let look = metrics(.rows)
                func perRow(_ size: Int) -> Double {
                    var sized = look
                    sized.size = Double(size)
                    let full = PreviewPlaces(metrics: sized, width: width, aspects: aspects).rows.dropLast()
                    return Double(full.reduce(0) { $0 + $1.items.count }) / Double(max(1, full.count))
                }
                func step(_ size: Int, bigger: Bool) -> Int {
                    PreviewPlaces.rowsSize(
                        after: size, bigger: bigger, aspects: aspects, width: width, sizes: 64...512, step: 8)
                }
                // From the smallest to the largest and back, by the same steps, the largest where a row holds the
                // fewest pictures the sizes allow.
                var up = [64]
                while let last = up.last, step(last, bigger: true) != last, up.count < 80 {
                    up.append(step(last, bigger: true))
                }
                let largest = try #require(up.last)
                #expect(up == up.sorted() && Set(up).count == up.count && up.allSatisfy { $0 % 8 == 0 })
                #expect(largest <= 512 && perRow(largest) - perRow(512) < 0.5)
                var down = [largest]
                while let last = down.last, last > 64, down.count < 80 { down.append(step(last, bigger: false)) }
                #expect(down.reversed() == up)
                // Each step takes about a picture out of every full row, never several at once.
                for (smaller, bigger) in zip(up, up.dropFirst()) where perRow(bigger) > 1.5 {
                    let change = perRow(smaller) - perRow(bigger)
                    #expect(change > 0 && change < 2.6, "\(smaller) → \(bigger) at \(width): \(change)")
                }
                // The order of the pictures, and so the part of the folder on screen, changes nothing.
                #expect(
                    PreviewPlaces.rowsSize(
                        after: 160, bigger: true, aspects: aspects.reversed(), width: width, sizes: 64...512, step: 8)
                        == step(160, bigger: true))
            }
        }
        // Pictures that all fit in one row go by points.
        let few: [Double?] = [1.5, 1.5]
        let next = PreviewPlaces.rowsSize(after: 160, bigger: true, aspects: few, width: 2000, sizes: 64...512, step: 8)
        #expect(next == 168)
    }

    // MARK: Groups

    // Each group has its header above its rows and starts a row of its own; the last row of each keeps the size.
    @Test func eachGroupStartsOnARowOfItsOwnUnderItsHeader() throws {
        let places = PreviewPlaces(
            metrics: metrics(.rows), width: 1000, aspects: Array(repeating: 1.5, count: 7), groupCounts: [2, 5])
        #expect(places.groups.map(\.items) == [0..<2, 2..<7])
        #expect(places.rows.map(\.items) == [0..<2, 2..<6, 6..<7])
        #expect(places.rows.map(\.group) == [0, 1, 1])
        #expect(places.groups[0].headerTop == PreviewPlaces.paddingTop)
        #expect(places.rows[0].top == PreviewPlaces.paddingTop + 40)
        #expect(places.rows[0].pictureHeight == 160)
        let second = places.groups[1]
        #expect(second.headerTop == places.groupEnd(0) + gap)
        #expect(places.rows[1].top == second.headerTop + 40)
        #expect(places.group(at: second.headerTop + 1) == 1 && places.group(at: 0) == 0)
        // What a stretch of the content shows.
        #expect(places.items(from: places.rows[1].top + 1, to: places.rows[1].top + 2) == 2..<6)
        #expect(places.items(from: 0, to: 1) == 0..<0 || places.items(from: 0, to: 1) == 0..<2)
        #expect(places.items(from: places.contentHeight + 10, to: places.contentHeight + 20).isEmpty)
    }

    // MARK: Keys

    // ↑ and ↓ go to the item of the row above or below whose middle is nearest across; ← and → to the next item.
    @Test func theArrowKeysGoToTheNearestItemOfTheNextRow() {
        // Row 0: three wide pictures; row 1: four upright ones.
        let aspects: [Double?] = [2, 2, 2] + Array(repeating: 0.75, count: 6)
        let places = PreviewPlaces(metrics: metrics(.rows), width: 1000, aspects: aspects)
        #expect(places.rows[0].items == 0..<3)
        // The middle wide picture is over the middle of the row below.
        let below = places.neighbor(of: 1, byLine: true, forward: true)
        let middle = places.place(ofItem: 1).map { $0.x + $0.width / 2 } ?? 0
        let found = below.flatMap { places.place(ofItem: $0) }
        #expect(found.map { $0.x <= middle && $0.maxX + gap >= middle } == true)
        #expect(places.neighbor(of: 0, byLine: true, forward: false) == nil)
        #expect(places.neighbor(of: 0, byLine: false, forward: true) == 1)
        #expect(places.neighbor(of: 0, byLine: false, forward: false) == nil)
        // A page goes as many rows on, stopping at the last.
        #expect(places.item(rows: 10, from: 0, forward: true).map { places.row(ofItem: $0) } == places.rows.count - 1)
    }

    // MARK: Drag-to-select

    // A box touches an item on its picture or on its caption under it; the gaps between touch none.
    @Test func aDragTouchesAPictureOrItsCaptionNotTheGaps() throws {
        let places = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: [2, 2])
        let paths = ["a", "b"]
        let picture = try #require(places.picture(ofItem: 0))
        let caption = try #require(places.caption(ofItem: 0))
        func hit(_ left: Double, _ top: Double, _ right: Double, _ bottom: Double) -> [String] {
            places.hits(
                box: DragSelectionBox(left: left, top: top, right: right, bottom: bottom),
                entryPaths: paths.map(DiskPath.init)
            )
            .map(\.path.string)
        }
        #expect(hit(picture.x + 2, picture.y + 2, picture.x + 4, picture.y + 4) == ["a"])
        #expect(hit(caption.x + 2, caption.y + 2, caption.x + 4, caption.y + 4) == ["a"])
        // Above the wide picture, in its square but where nothing is drawn.
        #expect(hit(picture.x + 2, picture.y - 10, picture.x + 4, picture.y - 5) == [])
        #expect(hit(0, 0, 1000, 400) == ["a", "b"])
    }

    // A panorama past the widest shape laid out fills its place in Rows, which takes a click and a drag's box. In
    // Grid it is drawn whole and thin, and takes them on itself thickened upward from its foot to a third of its
    // square, never under 32 points; a strip, to each side of its middle. A picture drawn thick enough takes them on
    // what is drawn, the room above a wide photo staying empty space.
    @Test func aThinPictureTakesClicksOnItselfThickenedToAThirdOfItsRow() throws {
        let rows = PreviewPlaces(metrics: metrics(.rows), width: 1600, aspects: [40, 1])
        let room = try #require(rows.pictureRoom(ofItem: 0))
        #expect(rows.reach(ofItem: 0) == room)
        #expect(rows.reach(ofItem: 1) == rows.picture(ofItem: 1))
        func hit(_ places: PreviewPlaces, _ top: Double, _ bottom: Double, _ left: Double, _ right: Double) -> [String]
        {
            places.hits(
                box: DragSelectionBox(left: left, top: top, right: right, bottom: bottom), entryPaths: ["a", "b"]
            )
            .map(\.path.string)
        }
        #expect(hit(rows, room.y + 2, room.y + 4, room.x + 2, room.x + 4) == ["a"])

        let grid = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: [40, 2])
        let square = try #require(grid.pictureRoom(ofItem: 0))
        let drawn = try #require(grid.picture(ofItem: 0))
        let reach = try #require(grid.reach(ofItem: 0))
        #expect(drawn.height < 10)
        #expect(reach.width == square.width && abs(reach.height - square.height / 3) < 0.01)
        #expect(reach.maxY == square.maxY)
        // In the thickened area, above the drawn strip: taken; above it, in the square: empty space.
        #expect(hit(grid, square.maxY - 40, square.maxY - 38, square.x + 2, square.x + 4) == ["a"])
        #expect(hit(grid, square.y + 2, square.y + 4, square.x + 2, square.x + 4) == [])
        // A 2:1 photo, 80 points high in its 160 square, takes clicks on itself alone.
        #expect(grid.reach(ofItem: 1) == grid.picture(ofItem: 1))
        // A strip a fourth as wide as high, to each side of its middle.
        let tall = PreviewPlaces(metrics: metrics(.grid), width: 1000, aspects: [0.25])
        let strip = try #require(tall.picture(ofItem: 0))
        let wider = try #require(tall.reach(ofItem: 0))
        #expect(abs(wider.width - 160.0 / 3) < 0.01 && wider.height == strip.height)
        #expect(abs((wider.x + wider.width / 2) - (strip.x + strip.width / 2)) < 0.5)
        // At the smallest size, never thinner than 32 points.
        let small = PreviewPlaces(metrics: metrics(.rows, size: 64, caption: .none), width: 1000, aspects: [1.0 / 500])
        let place = try #require(small.pictureRoom(ofItem: 0))
        #expect(small.reach(ofItem: 0) == place)
        let thin = PreviewPlaces.thickened(
            GridRect(x: 10, y: 60, width: 64, height: 4), least: PreviewPlaces.reach(full: 64),
            in: GridRect(x: 10, y: 0, width: 64, height: 64))
        #expect(thin.height == 32 && thin.maxY == 64)
    }

    // A picture drawn whole in a place laid out about as wide as it is drawn, as a small one is, isn't cropped when the
    // row shrinks: a banner keeps its sides. With captions over the pictures, one whose half-height picture would fill
    // what is left above its caption is drawn whole there too.
    @Test func aLimitedPictureIsNeverCroppedByItsRow() throws {
        let banner = PreviewPlaces.PixelSize(width: 468, height: 60)
        let shrunk = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .none), width: 492, aspects: [7.8, 8], pixels: [banner, nil])
        let drawn = try #require(shrunk.drawing(ofItem: 0))
        #expect(!drawn.fills && abs(drawn.picture.width / drawn.picture.height - 7.8) < 0.1)
        let half = PreviewPlaces.PixelSize(width: 180, height: 90)
        let onTop = PreviewPlaces(
            metrics: metrics(.rows, size: 192, caption: .name, place: .over), width: 2000, aspects: [2], pixels: [half])
        let whole = try #require(onTop.drawing(ofItem: 0))
        #expect(!whole.fills && abs(whole.picture.width / whole.picture.height - 2) < 0.05)
        // In a row too low for its caption below and half of it for the picture, no caption, the picture whole.
        let low = PreviewPlaces(
            metrics: metrics(.rows, size: 64, caption: .details, place: .over), width: 280,
            aspects: [1.0 / 500, 8], pixels: [PreviewPlaces.PixelSize(width: 1, height: 500), nil])
        let crowded = try #require(low.drawing(ofItem: 0))
        #expect(crowded.caption == nil && crowded.picture.height > 0)
    }

    // Make Bigger and Make Smaller step through every number of pictures a full row holds, in a folder of small
    // buttons, whose places depend on the row's height, and in a folder that alternates panoramas and squares in order.
    @Test func theStepsGoByTheRowsOfSmallPicturesAndOrderedFolders() {
        let buttons = Array(repeating: Double?(88.0 / 31), count: 60)
        let pixels = Array(
            repeating: PreviewPlaces.PixelSize?(PreviewPlaces.PixelSize(width: 88, height: 31)), count: 60)
        func held(_ size: Int) -> Int {
            Int(PreviewPlaces.laidOutPerRow(buttons, pixels: pixels, size: size, width: 1000).rounded())
        }
        var size = 64
        var counts = [held(64)]
        while true {
            let next = PreviewPlaces.rowsSize(
                after: size, bigger: true, aspects: buttons, pixels: pixels, width: 1000, sizes: 64...512, step: 8)
            guard next > size else { break }
            size = next
            counts.append(held(size))
        }
        // Up to the fewest a row the sizes allow.
        #expect(counts.last == held(512))
        // Each step holds fewer a row than the one before, by one where the sizes allow.
        #expect(zip(counts, counts.dropFirst()).allSatisfy { $0 > $1 })
        #expect(zip(counts, counts.dropFirst()).filter { $0 - $1 > 1 }.isEmpty, "\(counts)")
        // Back down, the same steps.
        var down = 512
        var back: [Int] = []
        while true {
            let next = PreviewPlaces.rowsSize(
                after: down, bigger: false, aspects: buttons, pixels: pixels, width: 1000, sizes: 64...512, step: 8)
            guard next < down else { break }
            down = next
            back.append(down)
        }
        #expect(down == 64)

        var mixed: [Double?] = []
        var mixedPixels: [PreviewPlaces.PixelSize?] = []
        for index in 0..<1200 {
            mixed.append(index % 2 == 0 ? 8 : 1)
            mixedPixels.append(
                index % 2 == 0
                    ? PreviewPlaces.PixelSize(width: 16000, height: 2000)
                    : PreviewPlaces.PixelSize(width: 3000, height: 3000))
        }
        let bigger = PreviewPlaces.rowsSize(
            after: 192, bigger: true, aspects: mixed, pixels: mixedPixels, width: 1200, sizes: 64...512, step: 8)
        #expect(bigger > 192)

        // From the default size, a step holds another number a row, never the same pictures at another size.
        let squares = Array(repeating: Double?(1), count: 20)
        let large = Array(
            repeating: PreviewPlaces.PixelSize?(PreviewPlaces.PixelSize(width: 3000, height: 3000)), count: 20)
        let held = PreviewPlaces.laidOutPerRow(squares, pixels: large, size: 192, width: 1000, all: true)
        let up = PreviewPlaces.rowsSize(
            after: 192, bigger: true, aspects: squares, pixels: large, width: 1000, sizes: 64...512, step: 8)
        let smaller = PreviewPlaces.rowsSize(
            after: 192, bigger: false, aspects: squares, pixels: large, width: 1000, sizes: 64...512, step: 8)
        #expect(PreviewPlaces.laidOutPerRow(squares, pixels: large, size: up, width: 1000, all: true) < held)
        #expect(PreviewPlaces.laidOutPerRow(squares, pixels: large, size: smaller, width: 1000, all: true) > held)
    }

    // A picture thinner than its place can show, a strip a pixel across and hundreds long, is drawn two points across,
    // in the middle of its place, rather than none; one of a usual shape keeps its own.
    @Test func aPictureTooThinToShowIsTwoPointsAcross() {
        let room = GridRect(x: 10, y: 20, width: 160, height: 128)
        let tall = PreviewPlaces.fitted(aspect: 1.0 / 500, in: room)
        #expect(tall.width == 2 && tall.height == 128 && tall.x == 89 && tall.y == 20)
        let wide = PreviewPlaces.fitted(aspect: 500, in: room)
        #expect(wide.height == 2 && wide.width == 160 && wide.y == 83)
        let usual = PreviewPlaces.fitted(aspect: 1.5, in: room)
        #expect(usual.width == 160 && usual.height == 107)
    }
}
