// The viewer's filmstrip, never in a window: the places it asks previews for, and the previews it keeps
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct FilmstripViewTests {
    // The places shown are those on screen and a screen's width either side, never past the last: a strip scrolled
    // further than a list grown shorter goes has none.
    @Test func thePlacesShownNeverGoPastTheLast() {
        let step = FilmstripView.place + FilmstripView.gap
        let screen = NSRect(x: 0, y: 0, width: 10 * step, height: FilmstripView.thickness)
        #expect(FilmstripView.range(shown: screen, count: 100) == 0..<21)
        #expect(FilmstripView.range(shown: screen, count: 5) == 0..<5)
        #expect(FilmstripView.range(shown: screen, count: 0) == 0..<0)
        let far = screen.offsetBy(dx: 80 * step, dy: 0)
        #expect(FilmstripView.range(shown: far, count: 100) == 69..<100)
        // Scrolled past the end of a list of three: none, where the first was past the end.
        #expect(FilmstripView.range(shown: far, count: 3) == 3..<3)
    }

    // A place is drawn whole, inside what the strip shows and clear of the line along its top; its tags go on the
    // place's top right corner whatever it draws, inside it, so the tags along the strip line up.
    @Test func aPlaceAndItsTagsAreNeverCut() {
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 400, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        let shown = strip.shownRect
        #expect(shown.minY >= FilmstripView.border, "\(shown)")
        #expect(shown.maxY <= FilmstripView.thickness, "\(shown)")
        let place = strip.placeRect(of: 0)
        #expect(shown.contains(place), "\(place) in \(shown)")
        // No room kept under the places for anything: as much under them as above.
        #expect(shown.maxY - place.maxY == place.minY - shown.minY, "\(place) in \(shown)")
        for count in 1...3 {
            let backdrop = FilmstripView.tagBackdrop(in: place, count: count)
            #expect(place.contains(backdrop), "\(backdrop) in \(place)")
            #expect(backdrop.maxX == place.maxX - FilmstripView.tagInset)
            #expect(backdrop.minY == place.minY + FilmstripView.tagInset)
        }
    }

    // The strip's height follows its look: its places' size, and a line or two more for names below. Its places are drawn
    // at that size, and its top edge is its own, over the scroll view, to drag.
    @Test func theLookSetsThePlacesAndTheHeight() {
        #expect(FilmstripView.thickness(for: .first) == FilmstripView.thickness)
        #expect(FilmstripView.thickness(for: FilmstripLook(size: 96)) == FilmstripView.thickness + 32)
        #expect(
            FilmstripView.thickness(for: FilmstripLook(caption: .oneLine))
                == FilmstripView.thickness + FilmstripView.captionRoom(.oneLine))
        // Two lines take a line more than one.
        #expect(
            FilmstripView.captionRoom(.twoLines) - FilmstripView.captionRoom(.oneLine)
                == FilmstripView.captionLineHeight)
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 400, height: FilmstripView.thickness))
        var heights: [CGFloat] = []
        strip.onThicknessChanged = { heights.append(strip.stripThickness) }
        strip.look = FilmstripLook(size: 112, caption: .oneLine)
        #expect(heights == [FilmstripView.thickness + 48 + FilmstripView.captionRoom(.oneLine)])
        #expect(strip.placeRect(of: 1).minX == FilmstripView.inset + 112 + FilmstripView.gap)
        let container = NSView(frame: NSRect(x: 0, y: 0, width: 400, height: 300))
        container.addSubview(strip)
        strip.frame = NSRect(x: 0, y: 100, width: 400, height: strip.stripThickness)
        strip.layoutSubtreeIfNeeded()
        #expect(strip.hitTest(strip.convert(NSPoint(x: 200, y: 2), to: container)) === strip, "the edge")
        #expect(strip.hitTest(strip.convert(NSPoint(x: 200, y: 40), to: container)) !== strip, "the places")
    }

    /// A pane with a filmstrip at its bottom or on its right, laid out at the depth the strip asks for, as the Viewer
    /// lays it out.
    private final class StripPane: NSView {
        let strip = FilmstripView(frame: .zero)
        /// The depth each time the strip told of a change.
        var told: [CGFloat] = []

        init(look: FilmstripLook) {
            super.init(frame: NSRect(x: 0, y: 0, width: 400, height: 500))
            strip.look = look
            addSubview(strip)
            strip.onThicknessChanged = { [unowned self] in
                told.append(strip.stripThickness)
                needsLayout = true
            }
        }

        required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

        override func layout() {
            super.layout()
            let depth = strip.stripThickness
            strip.frame =
                strip.isVertical
                ? NSRect(x: bounds.width - depth, y: 0, width: depth, height: bounds.height)
                : NSRect(x: 0, y: 0, width: bounds.width, height: depth)
        }
    }

    private static func items(_ count: Int) -> [FilmstripItem] {
        (0..<count).map { FilmstripItem(path: "/f/\($0).jpg", icon: IconEntry(path: "/f/\($0).jpg"), tagColors: []) }
    }

    // The strip tells its pane of a change of depth on the run loop's next turn; these tests have it tell at once
    // (`tellPendingThicknessForTesting`): in a full run, the style these tests gave the strip's scroll view was found
    // changed after that turn, by what wasn't found (not a change of the app's look, nor the system's notice).

    // More places than show, with each of the system's scroll bars, changed while the strip shows, at the bottom and
    // on the right: a legacy scroller takes room of its own across the strip, which grows by it and tells its pane
    // once for each change, and the places keep their depth beside it; an overlay one floats over them and takes none.
    @Test(arguments: [FilmstripSide.bottom, .right])
    func aLegacyScrollerTakesRoomOfItsOwnBesideThePlaces(_ side: FilmstripSide) async throws {
        let look = FilmstripLook(caption: .oneLine, side: side)
        let pane = StripPane(look: look)
        let strip = pane.strip
        strip.show(Self.items(40), current: 0)
        ScrollerStyles.switchTo(.overlay, in: pane)
        pane.strip.tellPendingThicknessForTesting()
        ScrollerStyles.settle(pane)
        let scroll = try #require(ScrollerStyles.scrollViews(in: strip).first)
        let places = try #require(scroll.documentView)
        let depth = FilmstripView.thickness(for: look)
        let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
        pane.told = []
        for (number, style) in [NSScroller.Style.legacy, .overlay, .legacy].enumerated() {
            ScrollerStyles.switchTo(style, in: pane)
            // Told on the next turn, and laid out then by the pane: told at once here.
            pane.strip.tellPendingThicknessForTesting()
            ScrollerStyles.settle(pane)
            let room = style == .legacy ? scroller : 0
            #expect(
                ScrollerStyles.stillNeedingLayout(in: pane).isEmpty, "\(ScrollerStyles.stillNeedingLayout(in: pane))")
            #expect(ScrollerStyles.misfits(in: pane).isEmpty, "\(ScrollerStyles.misfits(in: pane))")
            #expect(strip.stripThickness == depth + room)
            // Once for each change: with the scroller, without, with.
            #expect(pane.told == (0...number).map { depth + ($0 % 2 == 0 ? scroller : 0) }, "\(pane.told)")
            let across = side == .right ? strip.frame.width : strip.frame.height
            #expect(across == depth + room)
            // The places as deep as with no scroller, and the scroller beside them.
            let placesDepth = side == .right ? places.frame.width : places.frame.height
            #expect(placesDepth == depth - FilmstripView.border)
            let shown = side == .right ? scroll.contentView.bounds.width : scroll.contentView.bounds.height
            #expect(shown == depth - FilmstripView.border)
            let bar = try #require(side == .right ? scroll.verticalScroller : scroll.horizontalScroller)
            if style == .legacy { #expect(!bar.isHidden) }
        }
    }

    // Places that all fit take no room for a scroller, legacy or overlay, and the pane is told of nothing.
    @Test(arguments: [FilmstripSide.bottom, .right])
    func placesThatFitTakeNoRoomForAScroller(_ side: FilmstripSide) async {
        let look = FilmstripLook(caption: .oneLine, side: side)
        let pane = StripPane(look: look)
        pane.strip.show(Self.items(2), current: 0)
        ScrollerStyles.switchTo(.overlay, in: pane)
        pane.strip.tellPendingThicknessForTesting()
        pane.told = []
        for style in [NSScroller.Style.legacy, .overlay, .legacy] {
            ScrollerStyles.switchTo(style, in: pane)
            pane.strip.tellPendingThicknessForTesting()
            ScrollerStyles.settle(pane)
            #expect(ScrollerStyles.misfits(in: pane).isEmpty, "\(ScrollerStyles.misfits(in: pane))")
            #expect(ScrollerStyles.stillNeedingLayout(in: pane).isEmpty)
            #expect(pane.strip.stripThickness == FilmstripView.thickness(for: look))
            #expect(pane.told.isEmpty)
        }
    }

    // Opened with legacy scroll bars, before anything is laid out, places that fit at the strip's first look take no
    // room for a scroller: the strip is as deep as its look, with nothing below it.
    @Test(arguments: [FilmstripSide.bottom, .right])
    func placesThatFitFromTheFirstLayoutWithLegacyScrollBarsTakeNoRoom(_ side: FilmstripSide) async {
        let look = FilmstripLook(side: side)
        let pane = StripPane(look: look)
        for scroll in ScrollerStyles.scrollViews(in: pane.strip) { scroll.scrollerStyle = .legacy }
        pane.strip.show(Self.items(2), current: 0)
        ScrollerStyles.settle(pane)
        pane.strip.tellPendingThicknessForTesting()
        ScrollerStyles.settle(pane)
        #expect(pane.strip.stripThickness == FilmstripView.thickness(for: look))
        let across = side == .right ? pane.strip.frame.width : pane.strip.frame.height
        #expect(across == FilmstripView.thickness(for: look))
        #expect(ScrollerStyles.misfits(in: pane).isEmpty, "\(ScrollerStyles.misfits(in: pane))")
        #expect(ScrollerStyles.stillNeedingLayout(in: pane).isEmpty)
    }

    // On the right its places run down it: the line along its left edge, its places inside it, a name below each
    // making each step longer while the strip keeps its width, its left edge its own to drag, a press on a place
    // finding that place, and a new list putting the file shown in its middle. Opened with each of the system's scroll
    // bars.
    @Test func onTheRightThePlacesRunDownIt() {
        ScrollerStyles.eachOpening { style in
            let step = FilmstripView.place + FilmstripView.gap
            let screen = NSRect(x: 0, y: 0, width: FilmstripView.thickness, height: 10 * step)
            #expect(FilmstripView.range(shown: screen, count: 100, vertical: true) == 0..<21)
            #expect(
                FilmstripView.range(shown: screen.offsetBy(dx: 0, dy: 80 * step), count: 100, vertical: true)
                    == 69..<100)
            let right = FilmstripLook(caption: .oneLine, side: .right)
            #expect(FilmstripView.thickness(for: right) == FilmstripView.thickness, "names make no strip wider")
            #expect(FilmstripView.step(for: right) == step + FilmstripView.captionRoom(.oneLine))
            let container = NSView(frame: NSRect(x: 0, y: 0, width: 600, height: 500))
            let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
            container.addSubview(strip)
            var changes = 0
            strip.onThicknessChanged = { changes += 1 }
            strip.look = right
            #expect(changes == 1 && strip.isVertical, "another side is laid out again")
            strip.frame = NSRect(x: 600 - strip.stripThickness, y: 0, width: strip.stripThickness, height: 500)
            strip.layoutSubtreeIfNeeded()
            let shown = strip.shownRect
            #expect(shown.minX >= FilmstripView.border && shown.maxX <= strip.bounds.width, "\(shown)")
            let first = strip.placeRect(of: 0)
            #expect(shown.contains(first), "\(first) in \(shown)")
            #expect(
                shown.maxX - first.maxX == first.minX - shown.minX, "as much room either side: \(first) in \(shown)")
            #expect(strip.placeRect(of: 1).minY - first.minY == FilmstripView.step(for: right))
            #expect(strip.placeRect(of: 1).minX == first.minX)
            #expect(strip.hitTest(strip.convert(NSPoint(x: 2, y: 200), to: container)) === strip, "the edge")
            #expect(strip.hitTest(strip.convert(NSPoint(x: 40, y: 200), to: container)) !== strip, "the places")
            let items = (0..<40).map { index in
                FilmstripItem(path: "/f/\(index).jpg", icon: IconEntry(path: "/f/\(index).jpg"), tagColors: [])
            }
            strip.show(items, current: 20)
            // Opened with legacy scroll bars, the places, more than show, bring a scroller across them: the strip is
            // told it is deeper by its width, and its container lays it out so.
            strip.tellPendingThicknessForTesting()
            strip.frame = NSRect(x: 600 - strip.stripThickness, y: 0, width: strip.stripThickness, height: 500)
            strip.layoutSubtreeIfNeeded()
            // The file shown in the middle with its name under it.
            let place = strip.placeRect(of: 20)
            let middle = place.minY + (place.height + FilmstripView.captionRoom(.oneLine)) / 2
            #expect(abs(middle - strip.shownRect.midY) <= 1, "\(middle) in \(strip.shownRect)")
            #expect(strip.index(atWindowPoint: strip.convert(NSPoint(x: place.midX, y: place.midY), to: nil)) == 20)
            // A step near the foot moves the strip down only as far as keeps two places under the file shown, names and
            // all.
            strip.ring(23)
            var ringed = strip.placeRect(of: 23)
            ringed.size.height += FilmstripView.captionRoom(.oneLine)
            #expect(strip.shownRect.contains(ringed), "\(ringed) in \(strip.shownRect)")
            // Back at the bottom: its places run across it again, as wide as the pane.
            strip.look = FilmstripLook(caption: .oneLine)
            #expect(changes == (style == .legacy ? 3 : 2) && !strip.isVertical)
        }
    }

    // Items came or went in the folder shown (Move to Trash, Undo, another app's file): the previews of those still
    // listed stay, not dropped to be asked for anew, and the file that was shown stays where it was on screen; the
    // strip of another folder starts over, the file shown in its middle.
    @Test func itemsComingAndGoingKeepThePreviewsOfTheOthersAndTheirPlace() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        func pictures(_ names: [String], in folder: URL) throws -> [FilmstripItem] {
            try names.map { name in
                let url = folder.appending(path: name)
                try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
                return FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: [])
            }
        }
        let items = try pictures((0..<40).map { String(format: "%02d.jpg", $0) }, in: folder.url)
        let step = FilmstripView.place + FilmstripView.gap
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 6 * step, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 20)
        let near = Set(items[17..<24].map(\.path))
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.isSuperset(of: near) })
        let place = strip.placeRect(of: 20).minX
        // One before the file shown goes: the others keep their previews, and the file shown its place on screen.
        var fewer = items
        fewer.remove(at: 18)
        strip.show(fewer, current: 19)
        #expect(strip.previewPaths.isSuperset(of: near.subtracting([items[18].path])))
        #expect(!strip.previewPaths.contains(items[18].path))
        #expect(strip.placeRect(of: 19).minX == place)
        // It comes back (Undo): the others still have theirs.
        strip.show(items, current: 20)
        #expect(strip.previewPaths.isSuperset(of: near.subtracting([items[18].path])))
        #expect(strip.placeRect(of: 20).minX == place)
        // Another folder: nothing of the first is kept, and its file shown is in the middle.
        let other = try TemporaryDirectory()
        defer { other.remove() }
        let others = try pictures((0..<40).map { String(format: "o%02d.jpg", $0) }, in: other.url)
        strip.show(others, current: 20)
        #expect(strip.previewPaths.isDisjoint(with: Set(items.map(\.path))))
        let middle = strip.placeRect(of: 20).midX
        #expect(abs(middle - strip.shownRect.midX) <= 1, "\(middle) in \(strip.shownRect)")
    }

    // A name that left the folder and came back as another file (one moved to the Trash, another put in its place):
    // its preview is checked against the file now there, not the one kept of the file that left.
    @Test func aNameThatComesBackAsAnotherFileHasItsOwnPreview() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<4 {
            let url = folder.url.appending(path: "\(index).jpg")
            try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0)
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.count == 4 })
        func isRed(_ index: Int) -> Bool {
            guard let image = strip.drawnPicture(at: index).cgImage(forProposedRect: nil, context: nil, hints: nil),
                let color = TestPictures.middleColor(of: image)
            else { return false }
            return color.red > color.blue && color.red > color.green
        }
        #expect(!isRed(2))
        strip.show(items.filter { $0.path != items[2].path }, current: 0)
        try await Task.sleep(for: .milliseconds(50))
        try TestPictures.writeJPEG(
            width: 128, height: 64, color: .red, exif: nil, to: URL(fileURLWithPath: items[2].path.string))
        strip.show(items, current: 0)
        #expect(await waitUntil(timeout: .seconds(60)) { isRed(2) })
    }

    // The same reading of the folder filtered another way brings back the files it hid as they were, with their
    // previews kept, not checked again, even through a filter that shared no file with the one before; a file changed
    // meanwhile is the next reading's to check.
    @Test func aFilterBringsTheFilesBackWithoutCheckingThemAgain() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<4 {
            let url = folder.url.appending(path: "\(index).jpg")
            try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0, reading: 1)
        // Every place's last answer, checked against its file for this reading.
        #expect(await waitUntil(timeout: .seconds(60)) { strip.finalPreviewPaths.count == 4 })
        let listing = strip.listingForTests
        // Down to one file, then to another (nothing in common), then back to all: the same reading throughout.
        strip.show([items[0]], current: 0, reading: 1)
        strip.show([items[1]], current: 0, reading: 1)
        #expect(strip.listingForTests === listing)
        try TestPictures.writeJPEG(
            width: 128, height: 64, color: .red, exif: nil, to: URL(fileURLWithPath: items[2].path.string))
        strip.show(items, current: 0, reading: 1)
        #expect(strip.listingForTests === listing)
        // Answered at once, finally, by the preview kept for this reading: nothing is read again.
        #expect(strip.finalPreviewPaths.contains(items[2].path))
        func isRed(_ index: Int) -> Bool {
            guard let image = strip.drawnPicture(at: index).cgImage(forProposedRect: nil, context: nil, hints: nil),
                let color = TestPictures.middleColor(of: image)
            else { return false }
            return color.red > color.blue && color.red > color.green
        }
        #expect(!isRed(2), "kept as it was read")
    }

    // The folder read again while a filter hides some of its files, the strip showing the same items: a file the
    // filter hid, brought back after, is checked against the file, which may have changed meanwhile.
    @Test func aFileHiddenWhileTheFolderWasReadAgainIsCheckedAsItComesBack() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<3 {
            let url = folder.url.appending(path: "r\(index).jpg")
            try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0, reading: 1)
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.count == 3 })
        let shown = [items[0], items[1]]
        strip.show(shown, current: 0, reading: 1)
        try await Task.sleep(for: .milliseconds(50))
        try TestPictures.writeJPEG(
            width: 128, height: 64, color: .red, exif: nil, to: URL(fileURLWithPath: items[2].path.string))
        // Read again, the same two shown; then the filter cleared.
        strip.show(shown, current: 0, reading: 2)
        strip.show(items, current: 0, reading: 2)
        func isRed(_ index: Int) -> Bool {
            guard let image = strip.drawnPicture(at: index).cgImage(forProposedRect: nil, context: nil, hints: nil),
                let color = TestPictures.middleColor(of: image)
            else { return false }
            return color.red > color.blue && color.red > color.green
        }
        #expect(await waitUntil(timeout: .seconds(60)) { isRed(2) })
    }

    // The folder read again, the strip showing the same items: its previews are checked against the files for the new
    // reading, the old ones shown until their checks answer; a file changed while its tab was away shows as it is.
    @Test func aNewReadingChecksTheStripsPreviewsAgain() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<3 {
            let url = folder.url.appending(path: "n\(index).jpg")
            try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0, reading: 1)
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.count == 3 })
        let listing = strip.listingForTests
        try await Task.sleep(for: .milliseconds(50))
        try TestPictures.writeJPEG(
            width: 128, height: 64, color: .red, exif: nil, to: URL(fileURLWithPath: items[1].path.string))
        strip.show(items, current: 0, reading: 2)
        #expect(strip.listingForTests !== listing)
        #expect(strip.previewPaths.count == 3, "the old ones shown meanwhile")
        func isRed(_ index: Int) -> Bool {
            guard let image = strip.drawnPicture(at: index).cgImage(forProposedRect: nil, context: nil, hints: nil),
                let color = TestPictures.middleColor(of: image)
            else { return false }
            return color.red > color.blue && color.red > color.green
        }
        #expect(await waitUntil(timeout: .seconds(60)) { isRed(1) })
    }

    // Hidden, the strip asks for no preview; shown again, it asks for those of its places.
    @Test func aHiddenStripAsksForNothing() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<4 {
            let url = folder.url.appending(path: "h\(index).jpg")
            try TestPictures.writeJPEG(width: 96, height: 64, color: .green, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 600, height: FilmstripView.thickness))
        strip.isHidden = true
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0)
        #expect(await waitUntil { !IconThumbnails.store.hasPendingLoads })
        await drainMainQueue()
        #expect(strip.previewPaths.isEmpty)
        #expect(items.allSatisfy { !IconThumbnails.store.wasAsked(path: $0.path) })
        // Shown again, as the Viewer shows it: it lays itself out anew, and asks.
        strip.isHidden = false
        #expect(strip.needsLayout)
        strip.layoutSubtreeIfNeeded()
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.count == 4 })
    }

    // The previews of places scrolled far away from are let go: the previews' cache keeps them under its budget, and
    // the strip keeps only those of the places it shows.
    @Test func thePreviewsOfPlacesScrolledAwayFromAreLetGo() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        var items: [FilmstripItem] = []
        for index in 0..<80 {
            let url = folder.url.appending(path: String(format: "%02d.jpg", index))
            try TestPictures.writeJPEG(width: 96, height: 64, color: .blue, exif: nil, to: url)
            items.append(
                FilmstripItem(path: DiskPath(url.path), icon: IconEntry(path: DiskPath(url.path)), tagColors: []))
        }
        let step = FilmstripView.place + FilmstripView.gap
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 6 * step, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 0)
        let first = Set(items[0..<5].map(\.path))
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.isSuperset(of: first) })
        strip.ring(79)
        let last = Set(items[75..<80].map(\.path))
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.isSuperset(of: last) })
        #expect(strip.previewPaths.isDisjoint(with: first), "\(strip.previewCount) previews kept")
        #expect(strip.previewCount <= 3 * 6 + 2, "\(strip.previewCount) previews kept")
        // Back at the start, they come again.
        strip.ring(0)
        #expect(await waitUntil(timeout: .seconds(60)) { strip.previewPaths.isSuperset(of: first) })
        #expect(strip.previewPaths.isDisjoint(with: last))
    }

    // A step draws again the two places whose ring changed, not every place on screen; so does the rest of the
    // selection and the mark of the picture compared.
    @Test func aStepDrawsOnlyThePlacesWhoseRingChanged() {
        let items = (0..<12).map { index in
            FilmstripItem(path: "/f/\(index).jpg", icon: IconEntry(path: "/f/\(index).jpg"), tagColors: [])
        }
        let step = FilmstripView.place + FilmstripView.gap
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 12 * step, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(items, current: 2)
        strip.forgetRedrawn()
        strip.ring(3)
        #expect(strip.placesRedrawn == [2, 3])
        strip.forgetRedrawn()
        strip.ring(3, members: [3, 8], selectMark: 5)
        #expect(Set(strip.placesRedrawn) == [3, 8, 5])
        strip.forgetRedrawn()
        strip.ring(4, members: [4, 8], selectMark: 5)
        #expect(Set(strip.placesRedrawn) == [3, 4], "the selection's ring moved, the others stayed")
    }

    // A RAW's sidecar turning it, changed on disk while the file itself didn't: told of it, the strip asks for its
    // preview again, drawn turned; until then the one it had stays, as the file's own date says nothing changed.
    @Test func aRawTurnedByItsSidecarIsDrawnAgainTurned() async throws {
        let folder = try TemporaryDirectory()
        defer { folder.remove() }
        let url = folder.url.appending(path: "turned.dng")
        try TestPictures.writeDNG(
            width: 900, height: 600, raw: .green, embedded: .green, embeddedWidth: 450, to: url)
        let path = url.path
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 400, height: FilmstripView.thickness))
        strip.layoutSubtreeIfNeeded()
        strip.show(
            [FilmstripItem(path: DiskPath(path), icon: IconEntry(path: DiskPath(path)), tagColors: [])], current: 0)
        // Its last answer: one shown meanwhile (another test marking the shared store's files changed as this one is
        // made) is checked again, and may come once the sidecar below is there.
        #expect(await waitUntil(timeout: .seconds(60)) { strip.finalPreviewPaths.contains(DiskPath(path)) })
        let upright = strip.drawnPicture(at: 0).size
        #expect(upright.width > upright.height, "\(upright)")
        try Data(
            """
            <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
            <rdf:Description rdf:about="" xmlns:tiff="http://ns.adobe.com/tiff/1.0/" tiff:Orientation="6"/>
            </rdf:RDF></x:xmpmeta>
            """.utf8
        ).write(to: folder.url.appending(path: "turned.xmp"))
        strip.ring(0)
        #expect(await waitUntil { !IconThumbnails.store.hasPendingLoads })
        await drainMainQueue()
        #expect(strip.drawnPicture(at: 0).size == upright, "\(strip.drawnPicture(at: 0).size) against \(upright)")
        strip.picturesChanged([DiskPath(path)])
        #expect(
            await waitUntil(timeout: .seconds(60)) {
                let size = strip.drawnPicture(at: 0).size
                return size.height > size.width
            }, "\(strip.drawnPicture(at: 0).size)")
    }

    // A file with no preview of its own, as an app is, shows the icon the Icons view draws for it, from the window's
    // store: the app's own, not the icon every app shares.
    @Test func anAppShowsItsOwnIcon() async throws {
        let path = "/System/Applications/Calculator.app"
        let entry = IconEntry(path: DiskPath(path), name: "Calculator.app", extension: "app", kind: .bundle)
        let store = FileIconStore()
        let strip = FilmstripView(frame: NSRect(x: 0, y: 0, width: 400, height: FilmstripView.thickness))
        strip.iconStore = store
        strip.show([FilmstripItem(path: DiskPath(path), icon: entry, tagColors: [])], current: 0)
        let request = IconRequest(entry: entry)
        func own() -> NSImage? {
            if case .image(let image) = store.lookup(request) { return image }
            return nil
        }
        let shared = strip.drawnPicture(at: 0)
        #expect(await waitUntil(timeout: .seconds(30)) { own() != nil })
        let drawn = strip.drawnPicture(at: 0)
        #expect(drawn === own())
        #expect(drawn !== shared)
    }
}
