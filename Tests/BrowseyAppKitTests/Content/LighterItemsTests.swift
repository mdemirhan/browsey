// The items of the folder's views: icons and names drawn once into pictures, parts there only while they show, and
// items that come and go put in and taken out in place
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing
import os

@testable import BrowseyAppKit

// One at a time: each draws through the main thread's graphics context, which another test would share.
@MainActor
@Suite(.serialized)
struct LighterItemsTests {
    private static let icon: NSImage = {
        let image = NSImage(size: NSSize(width: 64, height: 64))
        image.lockFocus()
        NSColor.systemBlue.setFill()
        NSBezierPath(ovalIn: NSRect(x: 0, y: 0, width: 64, height: 64)).fill()
        image.unlockFocus()
        return image
    }()

    // An icon is drawn once at its size: two views of it at that size show the same picture, another size another.
    @Test func anIconIsDrawnOnceForEachSize() throws {
        IconPictures.forget()
        let one = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        let two = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        let large = IconPictureView(frame: NSRect(x: 0, y: 0, width: 64, height: 64))
        for view in [one, two, large] { view.image = Self.icon }
        let picture = try #require(one.picture)
        #expect(two.picture === picture)
        #expect(IconPictures.count == 2)
        #expect(one.layer?.contents as AnyObject? === picture)
        let scale = Int(one.layer?.contentsScale ?? 0)
        #expect(picture.width == 32 * scale && picture.height == 32 * scale)
        #expect(try #require(large.picture).width == 64 * scale)
        // Taken away, the layer shows nothing.
        one.image = nil
        #expect(one.picture == nil && one.layer?.contents == nil)
        IconPictures.forget()
    }

    // A hidden icon view skips rasterizing until it becomes visible, and clears stale content if its image went away
    // while hidden.
    @Test func hiddenIconViewSkipsRenderingUntilShown() throws {
        IconPictures.forget()
        let view = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        view.isHidden = true
        view.image = Self.icon
        #expect(view.picture == nil)
        #expect(IconPictures.count == 0)

        view.isHidden = false
        let shown = try #require(view.picture)
        #expect(IconPictures.count == 1)
        #expect(view.layer?.contents as AnyObject? === shown)

        // Clearing the image while hidden immediately drops the stale drawing and stays cleared on unhide.
        view.isHidden = true
        view.image = nil
        #expect(view.picture == nil && view.layer?.contents == nil)
        view.isHidden = false
        #expect(view.picture == nil && view.layer?.contents == nil)

        // Replacing the image while hidden drops the previous drawing immediately and draws the new one on unhide.
        view.image = Self.icon
        let first = try #require(view.picture)
        let other = NSImage(size: NSSize(width: 64, height: 64))
        other.lockFocus()
        NSColor.systemRed.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 64).fill()
        other.unlockFocus()
        view.isHidden = true
        view.image = other
        #expect(view.picture == nil && view.layer?.contents == nil)
        view.isHidden = false
        let replaced = try #require(view.picture)
        #expect(replaced !== first)
        IconPictures.forget()
    }

    // Changing tag dots on an icon label redraws its text layer when the first-line indent changes, even if the
    // wrapped lines and frame stay identical, and skips redrawing when the indent stays the same.
    @Test func iconLabelInvalidatesWhenTagDotIndentChanges() throws {
        let label = IconNameLabel()
        label.frame = NSRect(x: 0, y: 0, width: 92, height: 36)
        label.font = NSFont.systemFont(ofSize: 12)
        label.lines = ["Short", "second_line.txt"]
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 60), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView?.wantsLayer = true
        window.contentView?.addSubview(label)
        label.displayIfNeeded()
        let initial = try #require(label.layer?.contents) as AnyObject

        label.setTagDots(colors: [.red], tooltip: "Red")
        label.displayIfNeeded()
        let oneDot = try #require(label.layer?.contents) as AnyObject
        #expect(oneDot !== initial)

        // Setting the exact same dot count keeps the same indent and does not trigger a redundant text redraw.
        label.setTagDots(colors: [.blue], tooltip: "Blue")
        label.displayIfNeeded()
        let sameIndent = try #require(label.layer?.contents) as AnyObject
        #expect(sameIndent === oneDot)

        // Adding a second dot grows the indent and redraws the text layer again.
        label.setTagDots(colors: [.blue, .green], tooltip: "Blue, Green")
        label.displayIfNeeded()
        let twoDots = try #require(label.layer?.contents) as AnyObject
        #expect(twoDots !== oneDot)
    }

    // Rebinding a same-size label to a canonically equal filename with different bytes (e.g. U+F904 vs U+6ED1, which
    // draw distinct glyphs at the same advance) redraws the layer rather than keeping the previous spelling.
    @Test func reusedLabelsRedrawForCanonicallyEqualDistinctSpellings() throws {
        let first = "\u{F904}.txt"
        let second = "\u{6ED1}.txt"
        #expect(first == second)
        #expect(!first.utf8.elementsEqual(second.utf8))

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 160, height: 80), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView?.wantsLayer = true

        let compact = CompactNameLabel()
        compact.frame = NSRect(x: 0, y: 0, width: 120, height: 18)
        compact.font = NSFont.systemFont(ofSize: 13)
        compact.stringValue = first
        window.contentView?.addSubview(compact)
        compact.displayIfNeeded()
        let compactFirst = try #require(compact.layer?.contents) as AnyObject
        compact.stringValue = second
        compact.displayIfNeeded()
        let compactSecond = try #require(compact.layer?.contents) as AnyObject
        #expect(compactSecond !== compactFirst)
        // Reassigning the identical bytes still skips redrawing.
        compact.stringValue = second
        compact.displayIfNeeded()
        let compactSame = try #require(compact.layer?.contents) as AnyObject
        #expect(compactSame === compactSecond)

        let icon = IconNameLabel()
        icon.frame = NSRect(x: 0, y: 24, width: 92, height: 36)
        icon.font = NSFont.systemFont(ofSize: 12)
        icon.lines = [first]
        window.contentView?.addSubview(icon)
        icon.displayIfNeeded()
        let iconFirst = try #require(icon.layer?.contents) as AnyObject
        icon.lines = [second]
        icon.displayIfNeeded()
        let iconSecond = try #require(icon.layer?.contents) as AnyObject
        #expect(iconSecond !== iconFirst)
        icon.lines = [second]
        icon.displayIfNeeded()
        let iconSame = try #require(icon.layer?.contents) as AnyObject
        #expect(iconSame === iconSecond)
    }

    // Quantized icon rendering shares one cached drawing across slightly different row heights in the same pixel bucket
    // and steps cleanly to the next bucket when larger.
    @Test func quantizedIconViewSharesCachedDrawingAcrossRowHeights() throws {
        IconPictures.forget()
        let first = IconPictureView(frame: NSRect(x: 0, y: 0, width: 95, height: 95))
        let second = IconPictureView(frame: NSRect(x: 0, y: 0, width: 112, height: 112))
        let larger = IconPictureView(frame: NSRect(x: 0, y: 0, width: 160, height: 160))
        for view in [first, second, larger] {
            view.quantizeRenderSize = true
            view.image = Self.icon
        }
        let p1 = try #require(first.picture)
        let p2 = try #require(second.picture)
        let p3 = try #require(larger.picture)
        #expect(p1 === p2)
        #expect(p1 !== p3)
        #expect(p3.width > p1.width)
        #expect(IconPictures.count == 2)
        IconPictures.forget()
    }

    // Off-thread icon rasterization coalesces concurrent views requesting the same icon, shows a cached placeholder
    // immediately while rasterizing, and reuses another cached size as a stand-in when resized.
    @Test func offThreadIconRasterizationCoalescesAndReusesStandIn() async throws {
        IconPictures.forget()
        let placeholder = NSImage(size: NSSize(width: 32, height: 32))
        placeholder.lockFocus()
        NSColor.systemGray.setFill()
        NSRect(x: 0, y: 0, width: 32, height: 32).fill()
        placeholder.unlockFocus()

        // Prime the placeholder in the cache at 32pt so the async view can display it immediately.
        let primer = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        primer.image = placeholder
        let placeholderPicture = try #require(primer.picture)

        let one = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        let two = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        one.drawsOffMainThread = true
        two.drawsOffMainThread = true
        one.setImage(Self.icon, placeholder: placeholder)
        two.setImage(Self.icon, placeholder: placeholder)
        // Before the background lane delivers, both views show the cached placeholder immediately.
        #expect(one.picture === placeholderPicture)
        #expect(two.picture === placeholderPicture)

        #expect(
            await waitUntil { one.picture != nil && one.picture !== placeholderPicture && two.picture === one.picture })
        let smallPicture = try #require(one.picture)

        // Resizing to a larger size keeps the smaller cached drawing visible as a scaled stand-in until the larger
        // rasterization completes.
        one.setFrameSize(NSSize(width: 64, height: 64))
        #expect(one.picture === smallPicture)
        #expect(await waitUntil { one.picture != nil && one.picture !== smallPicture })
        #expect(try #require(one.picture).width > smallPicture.width)

        // Real IconServices type icon rasterizes cleanly off the main thread as well, and NativeIconPixels shares the
        // same rasterization owner without racing.
        let pdfIcon = try #require(WorkspaceIconSource().typeIcon(forExtension: "pdf"))
        let systemView = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        systemView.drawsOffMainThread = true
        systemView.setImage(pdfIcon, placeholder: placeholder)
        let nativeBitmap = NativeIconPixels.image(pdfIcon, side: 64)
        #expect(nativeBitmap.representations.first is NSBitmapImageRep)
        #expect(await waitUntil { systemView.picture != nil && systemView.picture !== placeholderPicture })
        #expect(try #require(systemView.picture).width > 0)
        // Snapshot drawing via draw(_:) renders using the immutable raster without touching the shared source NSImage.
        let snapshot = systemView.bitmapImageRepForCachingDisplay(in: systemView.bounds)
        #expect(snapshot != nil)
        if let snapshot { systemView.cacheDisplay(in: systemView.bounds, to: snapshot) }
        IconPictures.forget()
    }

    // Synchronous and off-thread icon rasterization carry the exact NSAppearance object rather than reducing it to
    // ordinary Aqua or Dark Aqua or reconstructing from its name.
    @Test func rasterizeSyncPreservesExactAppearance() throws {
        IconPictures.forget()
        defer { IconPictures.forget() }
        let appearanceSensitive = NSImage(size: NSSize(width: 32, height: 32), flipped: false) { rect in
            let name = NSAppearance.currentDrawing().name
            let color: NSColor = name == .vibrantDark ? .systemRed : .systemBlue
            color.setFill()
            rect.fill()
            return true
        }
        appearanceSensitive.cacheMode = .never
        let dark = try #require(NSAppearance(named: .darkAqua))
        let vibrantDark = try #require(NSAppearance(named: .vibrantDark))
        let darkCG = try #require(IconPictures.rasterizeSync(appearanceSensitive, side: 32, appearance: dark))
        let vibrantCG = try #require(IconPictures.rasterizeSync(appearanceSensitive, side: 32, appearance: vibrantDark))
        let darkPixel = try #require(NSBitmapImageRep(cgImage: darkCG).colorAt(x: 16, y: 16))
        let vibrantPixel = try #require(NSBitmapImageRep(cgImage: vibrantCG).colorAt(x: 16, y: 16))
        #expect(darkPixel.blueComponent > darkPixel.redComponent)
        #expect(vibrantPixel.redComponent > vibrantPixel.blueComponent)
    }

    // Told macOS is short of memory, the drawings let go of their oldest half of bytes, or of every one when very short.
    @Test func memoryPressureLetsGoOfTheOldestHalfOrEveryDrawing() throws {
        let pressure = MemoryPressure()
        let drawings = IconPictures.Drawings(pressure: pressure)
        let image = NSImage()
        for side in [64, 48, 32, 16] {
            let key = IconPictures.Key(image: ObjectIdentifier(image), width: side, height: side, appearance: "aqua")
            let context = try #require(
                CGContext(
                    data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                    space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue))
            let picture = try #require(context.makeImage())
            drawings.cache.write(IconPictures.Drawn(key: key, picture: picture, image: image), for: key)
        }
        #expect(drawings.cache.count == 4)
        // 64², 48², 32² and 16² are 16, 9, 4 and 1 parts of 30: the largest, drawn first, goes to leave half or less.
        pressure.tell(.warning)
        #expect(drawings.cache.count == 3)
        pressure.tell(.critical)
        #expect(drawings.cache.count == 0 && drawings.cache.totalCost == 0)
    }

    // A picture in another's proportions is fitted into the view and centred, as an image view scales it.
    @Test func anIconOfAnotherShapeIsFittedInTheMiddle() throws {
        let wide = NSImage(size: NSSize(width: 64, height: 32))
        wide.lockFocus()
        NSColor.black.setFill()
        NSRect(x: 0, y: 0, width: 64, height: 32).fill()
        wide.unlockFocus()
        let view = IconPictureView(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        view.image = wide
        let picture = try #require(view.picture)
        let bitmap = NSBitmapImageRep(cgImage: picture)
        let middle = bitmap.colorAt(x: picture.width / 2, y: picture.height / 2)
        let top = bitmap.colorAt(x: picture.width / 2, y: 1)
        #expect((middle?.alphaComponent ?? 0) > 0.9)
        #expect((top?.alphaComponent ?? 1) < 0.1)
    }

    // A name is drawn whole, once, into the picture its layer shows, at the window's scale, and again only when what it
    // shows changes. It is a view of its own, not a text field, which AppKit would give a label of its own on screen.
    @Test func aNameIsDrawnWholeOnceIntoItsLayersPicture() throws {
        let label = CountingLabel()
        label.font = NSFont.systemFont(ofSize: 13)
        label.textColor = .labelColor
        label.stringValue = "Quarterly Report.pdf"
        label.frame = NSRect(x: 0, y: 0, width: 160, height: 18)
        #expect(label.wantsUpdateLayer)
        #expect(!(label as NSView is NSTextField))
        let layer = try #require(label.layer)
        // In a window (never shown), the whole name is drawn once.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 40), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView?.wantsLayer = true
        window.contentView?.addSubview(label)
        label.displayIfNeeded()
        #expect(label.draws == [label.bounds])
        let picture = try #require(layer.contents) as! CGImage
        let scale = window.backingScaleFactor
        #expect(layer.contentsScale == scale)
        #expect(picture.width == Int(160 * scale) && picture.height == Int(18 * scale))
        // Something is drawn: the text.
        let bitmap = NSBitmapImageRep(cgImage: picture)
        var inked = 0
        for x in stride(from: 0, to: picture.width, by: 2) {
            for y in stride(from: 0, to: picture.height, by: 2) {
                if (bitmap.colorAt(x: x, y: y)?.alphaComponent ?? 0) > 0.5 { inked += 1 }
            }
        }
        #expect(inked > 20)
        // Drawn again only when what it shows changes.
        label.displayIfNeeded()
        #expect(label.draws.count == 1)
        label.stringValue = "Quarterly Report.pdf"
        label.displayIfNeeded()
        #expect(label.draws.count == 1)
        label.stringValue = "Quarterly Report (2).pdf"
        label.displayIfNeeded()
        #expect(label.draws.count == 2)
        label.removeFromSuperview()
        // With no size, nothing.
        label.frame = .zero
        label.updateLayer()
        #expect(layer.contents == nil)
    }

    // VoiceOver reads a name as static text, and automation reads it, and the markers over its item, as it reads a text
    // field.
    @Test func aNameIsReadAsText() {
        let label = CompactNameLabel()
        label.stringValue = "Quarterly Report.pdf"
        #expect(label.isAccessibilityElement())
        #expect(label.accessibilityRole() == .staticText)
        #expect(label.accessibilityValue() as? String == "Quarterly Report.pdf")
        #expect(ElementFinder.ownText(of: label) == "Quarterly Report.pdf")
        let marker = GridMarkerView(id: "compactList.item.selected")
        marker.source = label
        #expect(ElementFinder.ownText(of: marker) == "Quarterly Report.pdf")
        // A marker over a text field still reads the field.
        let field = NSTextField(labelWithString: "Notes.txt")
        marker.source = field
        #expect(ElementFinder.ownText(of: marker) == "Notes.txt")
    }

    // A line of text in a row is placed on whole pixels, at 1x and 2x, with the rows and fonts the List and the Compact
    // List have: whole pixels high and wide, the line centred in it as in the row, so its picture is its size exactly.
    @Test func aLineIsPlacedOnWholePixels() {
        for scale in [1.0, 2.0] {
            for (row, size) in [(28.0, 14.0), (24.0, 13.0), (18.0, 12.0)] {
                let font = NSFont.monospacedDigitSystemFont(ofSize: size, weight: .regular)
                let lineHeight = font.ascender - font.descender + font.leading
                let frame = RowTextLabel.lineFrame(
                    x: 10.3, width: 71.6, height: row, lineHeight: lineHeight, scale: scale)
                for edge in [frame.minX, frame.minY, frame.width, frame.height] {
                    #expect((edge * scale).rounded() == edge * scale, "\(scale)x, \(row)/\(size): \(frame)")
                }
                #expect(frame.height >= lineHeight)
                // Centred as in the row: the same room above the line as below it, to within a pixel.
                let centredTop = (row - lineHeight) / 2
                #expect(frame.minY <= centredTop && centredTop - frame.minY < 1 / scale)
                #expect(abs(frame.minY - (row - frame.maxY)) < 0.001)
                // Never narrower than given, and moved by under a pixel.
                #expect(frame.width >= 71.6 && frame.width - 71.6 < 1 / scale + 0.001)
                #expect(abs(frame.minX - 10.3) <= 0.5 / scale + 0.001)
            }
        }
    }

    // A part that shows now and then is in its item only while it shows.
    @Test func aPartIsInItsItemOnlyWhileItShows() {
        let parent = NSView()
        let part = NSView()
        part.isHidden = true
        part.keep(in: parent)
        #expect(part.superview == nil)
        part.isHidden = false
        part.keep(in: parent)
        #expect(part.superview === parent)
        part.keep(in: parent)
        #expect(parent.subviews.count == 1)
        part.isHidden = true
        part.keep(in: parent)
        #expect(part.superview == nil)
    }

    private func pane(_ mode: ExplorerViewMode, _ names: [String]) -> ContentPaneController {
        _ = NSApplication.shared
        let content = ContentPaneController(
            mode: mode, folderSizes: FolderSizeService.shared.sizes(for: 9_010), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        content.show(
            folder: "/f", entries: names.map { ContentModelTests.entry($0) }, selecting: nil, keepingScroll: false)
        return content
    }

    /// How many of the items and rows made show the entry now at their place (the List's striped by it), and how many
    /// were looked at.
    private func madeRight(_ content: ContentPaneController) -> (right: Int, made: Int) {
        var right = 0
        var made = 0
        if let list = content.pane as? ListViewController {
            for row in 0..<list.table.numberOfRows {
                guard let bar = list.bar(atRow: row) else { continue }
                made += 1
                if bar.entry?.path == content.entries[row].path, bar.row == row { right += 1 }
            }
        } else if let grid = content.pane as? ItemGridPane {
            for index in grid.collection.indexPathsForVisibleItems().map(\.item) {
                made += 1
                let item = grid.collection.item(at: IndexPath(item: index, section: 0))
                let path = (item as? IconItem)?.path ?? (item as? CompactListItem)?.path
                let frame = grid.collection.layoutAttributesForItem(at: IndexPath(item: index, section: 0))?.frame
                // AppKit puts an item on whole points.
                let placed = zip([item?.view.frame.minX, item?.view.frame.minY], [frame?.minX, frame?.minY])
                    .allSatisfy { abs(($0 ?? -9) - ($1 ?? 9)) <= 0.5 }
                if path == content.entries[index].path.string, placed { right += 1 }
            }
        }
        return (right, made)
    }

    private func shown(_ content: ContentPaneController) -> Int {
        if let list = content.pane as? ListViewController { return list.table.numberOfRows }
        if let grid = content.pane as? ItemGridPane { return grid.collection.numberOfItems(inSection: 0) }
        return -1
    }

    // Items added and removed on disk are put in and taken out in place in every view but Previews; the selection
    // stays, and a new order is drawn again whole.
    @Test func itemsThatComeAndGoArePutInAndTakenOutInPlace() {
        let names = (0..<300).map { String(format: "item-%03d.txt", $0) }
        for mode in [ExplorerViewMode.details, .icons, .list] {
            let content = pane(mode, names)
            content.select(paths: ["/f/item-010.txt"])
            let before = content.wholeRedraws
            var next = names.filter { $0 != "item-005.txt" } + ["item-150b.txt"]
            next.sort()
            content.show(
                folder: "/f", entries: next.map { ContentModelTests.entry($0) }, selecting: nil, keepingScroll: true,
                changedPaths: ["/f/item-005.txt", "/f/item-150b.txt"])
            #expect(content.wholeRedraws == before, "\(mode)")
            #expect(shown(content) == next.count, "\(mode)")
            #expect(content.entries.map(\.name) == next, "\(mode)")
            #expect(content.selection.paths == ["/f/item-010.txt"], "\(mode)")
            content.view.layoutSubtreeIfNeeded()
            let made = madeRight(content)
            #expect(made.made > 0 && made.right == made.made, "\(mode): \(made)")
            // Another order: every row again.
            content.show(
                folder: "/f", entries: next.reversed().map { ContentModelTests.entry($0) }, selecting: nil,
                keepingScroll: true, changedPaths: nil)
            #expect(content.wholeRedraws == before + 1, "\(mode)")
            #expect(shown(content) == next.count, "\(mode)")
        }
    }

    // A folder emptied, and an empty one given its first items, are changed in place too.
    @Test func aListEmptiedAndFilledAgainIsChangedInPlace() {
        let names = (0..<5).map { "item-\($0).txt" }
        for mode in [ExplorerViewMode.details, .icons, .list] {
            let content = pane(mode, names)
            let before = content.wholeRedraws
            content.show(folder: "/f", entries: [], selecting: nil, keepingScroll: true, changedPaths: nil)
            #expect(shown(content) == 0, "\(mode)")
            content.show(
                folder: "/f", entries: names.map { ContentModelTests.entry($0) }, selecting: nil, keepingScroll: true,
                changedPaths: nil)
            #expect(shown(content) == names.count, "\(mode)")
            #expect(content.wholeRedraws == before, "\(mode)")
        }
    }

    // A tag read that returns empty for untagged items triggers zero pane refreshes, while a cleared listed tag or a
    // newly added tag refreshes only the changed path.
    @Test func tagReadRefreshesClearedListedTagsAndSkipsUnchangedItems() async throws {
        _ = NSApplication.shared
        let answer = OSAllocatedUnfairLock(initialState: [DiskPath: [FinderTag]]())
        let reads = OSAllocatedUnfairLock(initialState: 0)
        var loaders = ContentLoaders.placeholder
        loaders.tags = { paths in
            reads.withLock { $0 += 1 }
            let current = answer.withLock { $0 }
            var result: [DiskPath: [FinderTag]] = [:]
            for path in paths {
                let key = path
                result[key] = current[key] ?? []
            }
            return result
        }
        let content = ContentPaneController(
            mode: .list, folderSizes: FolderSizeService.shared.sizes(for: 9_011), loaders: loaders)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        var completedReads = 0
        var refreshedBatches: [Set<DiskPath>] = []
        content.onTagsRead = { completedReads += 1 }
        content.onTagRefresh = { refreshedBatches.append($0) }

        // 1. All-untagged folder: tag read runs to completion, finds nothing changed, and triggers zero pane refreshes.
        let untaggedA = ContentModelTests.entry("a.txt")
        let untaggedB = ContentModelTests.entry("b.txt")
        content.show(folder: "/empty-tags", entries: [untaggedA, untaggedB], selecting: nil, keepingScroll: false)
        content.view.layoutSubtreeIfNeeded()
        #expect(await waitUntil { completedReads >= 1 })
        #expect(reads.withLock { $0 } >= 1)
        #expect(refreshedBatches.isEmpty)

        // 2. Folder with one listed red tag (now cleared on disk) and one plain file: only the cleared item refreshes.
        var tagged = ContentModelTests.entry("tagged.txt")
        tagged.tagColors = [.red]
        let plain = ContentModelTests.entry("plain.txt")
        content.show(folder: "/f", entries: [tagged, plain], selecting: nil, keepingScroll: false)
        let compact = try #require(content.pane as? CompactListViewController)
        content.view.layoutSubtreeIfNeeded()
        #expect(
            await waitUntil {
                guard let item = compact.visibleItem(at: 0) as? CompactListItem else { return false }
                return item.tagDots.isHidden && item.tagDots.colors.isEmpty
            })
        #expect(refreshedBatches == [[DiskPath(tagged.path.string)]])

        // 3. Now a tag appears on `plain.txt` and `tagsChanged` re-reads it: only `plain.txt` refreshes.
        answer.withLock { $0[DiskPath(plain.path.string)] = [FinderTag(name: "Blue", color: .blue)] }
        content.tagsChanged([plain.path])
        #expect(
            await waitUntil {
                guard let item = compact.visibleItem(at: 1) as? CompactListItem else { return false }
                return !item.tagDots.isHidden && item.tagDots.colors == [.blue]
            })
        #expect(refreshedBatches == [[DiskPath(tagged.path.string)], [DiskPath(plain.path.string)]])
    }
}

/// A name drawn as a picture, which counts what it draws.
private final class CountingLabel: PictureLabel {
    var draws: [NSRect] = []

    override func draw(_ dirtyRect: NSRect) {
        draws.append(dirtyRect)
        (stringValue as NSString).draw(at: .zero, withAttributes: [.font: font as Any])
    }
}
