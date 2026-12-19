import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// The viewer's pointer tools: zoom, move, Copy Selected Area, the loupe, and what each press and key does with them.
    @MainActor
    @Suite struct PictureToolsWindowTests: PictureViewerWindowKit {
        /// The titles of a bar's menu, without separators, a title with a key cut before the tab that holds it.
        private func menuTitles(_ id: String, in viewer: ViewerController) -> [String] {
            barMenu(id, in: viewer)?.items.filter { !$0.isSeparatorItem }.map { String($0.title.prefix { $0 != "\t" }) }
                ?? []
        }

        // MARK: The pointer tools

        /// A PNG `width` by `height` pixels, its left half red and its right half blue, kept without loss.
        private func writeHalves(width: Int, height: Int, to url: URL) throws {
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(
                CGContext(
                    data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
            context.setFillColor(CGColor(srgbRed: 0, green: 0, blue: 1, alpha: 1))
            context.fill(CGRect(x: width / 2, y: 0, width: width - width / 2, height: height))
            let image = try #require(context.makeImage())
            let destination = try #require(
                CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, nil)
            #expect(CGImageDestinationFinalize(destination))
        }

        /// `count` clicks in a row on `view` at `point`, in the window, the last with that count, `flags` held.
        private func click(
            _ view: NSView, at point: NSPoint, count: Int = 1, _ flags: NSEvent.ModifierFlags = [], in window: NSWindow
        ) throws {
            for number in 1...count {
                view.mouseDown(
                    with: try #require(
                        MouseEvents.event(.leftMouseDown, at: point, in: window, clickCount: number, modifiers: flags)))
                view.mouseUp(
                    with: try #require(
                        MouseEvents.event(.leftMouseUp, at: point, in: window, clickCount: number, modifiers: flags)))
            }
        }

        /// The color of the PNG `data` at pixel `x`, `y` from its top left, as its colour profile shows it in sRGB: red,
        /// blue or neither.
        private func color(of data: Data, x: Int, y: Int) throws -> String {
            let image = try #require(
                CGImageSourceCreateWithData(data as CFData, nil).flatMap { CGImageSourceCreateImageAtIndex($0, 0, nil) }
            )
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            var pixel = [UInt8](repeating: 0, count: 4)
            let drawn = try pixel.withUnsafeMutableBytes { bytes in
                let context = try #require(
                    CGContext(
                        data: bytes.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: space,
                        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
                context.interpolationQuality = .none
                // The pixel wanted at the context's one pixel: Core Graphics' y runs up from the foot.
                context.draw(
                    image,
                    in: CGRect(x: -x, y: y - image.height + 1, width: image.width, height: image.height))
                return true
            }
            #expect(drawn)
            if pixel[0] > 230 && pixel[2] < 25 { return "red" }
            if pixel[2] > 230 && pixel[0] < 25 { return "blue" }
            return "neither \(pixel)"
        }

        // A click on a picture zooms nothing; a double-click zooms to the zoom last chosen and back, ⇧ to 100% and
        // back. The Zoom tool zooms with a click, a double-click counting once, ⇧ to 100%;
        // off again, a click zooms nothing.
        @Test func aDoubleClickZoomsAndTheZoomToolZoomsWithAClick() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            let canvas = try #require(image.documentView)
            func middle() -> NSPoint { image.convert(NSPoint(x: image.bounds.midX, y: image.bounds.midY), to: nil) }
            try click(canvas, at: middle(), in: window)
            #expect(image.fit != .none)
            // A zoom chosen above the picture fitted, which a double-click zooms to; ⇧ goes to 100% instead.
            let chosen = (image.scale * 1.6 * 100).rounded() / 100
            #expect(chosen < 0.9)
            image.zoom(to: chosen)
            image.fitToPane()
            try click(canvas, at: middle(), count: 2, in: window)
            #expect(abs(image.scale - chosen) < 0.001 && image.fit == .none)
            try click(canvas, at: middle(), count: 2, in: window)
            #expect(image.fit != .none)
            try click(canvas, at: middle(), count: 2, .shift, in: window)
            #expect(image.isActualSize)
            try click(canvas, at: middle(), count: 2, .shift, in: window)
            #expect(image.fit != .none)
            // 100% by ⇧ is the zoom chosen now, as ⌃Z's is: a zoom by hand puts the one chosen before back.
            image.zoom(to: chosen)
            image.fitToPane()
            // The Zoom tool: a click zooms, a click fits, a double-click zooms once, ⇧ to 100% and back.
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(image.pointerTool == .zoom && viewer.settings.pictureTools.pointer == .zoom)
            try click(canvas, at: middle(), in: window)
            #expect(abs(image.scale - chosen) < 0.001)
            try click(canvas, at: middle(), in: window)
            #expect(image.fit != .none)
            try click(canvas, at: middle(), count: 2, in: window)
            #expect(abs(image.scale - chosen) < 0.001 && image.fit == .none)
            try click(canvas, at: middle(), .shift, in: window)
            #expect(image.isActualSize)
            try click(canvas, at: middle(), .shift, in: window)
            #expect(image.fit != .none)
            // Off: a click zooms nothing again, a double-click still does.
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(image.pointerTool == PointerTool.none && viewer.settings.pictureTools.pointer == PointerTool.none)
            try click(canvas, at: middle(), in: window)
            #expect(image.fit != .none)
            try click(canvas, at: middle(), count: 2, in: window)
            #expect(image.isActualSize)
        }

        // The Zoom tool's pointer says what a click does: on a picture smaller than the pane, shown as it opens, a click
        // enlarges it to fit, then shrinks it back; on a large one fitted, a click zooms in, then fits.
        @Test func theZoomToolsPointerSaysWhichWayAClickZooms() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "s.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("l.jpg"))
                try TestPictures.writeJPEG(width: 160, height: 100, color: .red, to: harness.folder.appending("s.jpg"))
            }
            let viewer = try open(real(harness, "s.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            // With no tool the pointer is the open hand, fitted or not, over the picture alone;
            // with Select Area it is the area's, and with Live Text none of the picture's, VisionKit's I-beam over its text
            // having no hand under it.
            #expect(image.cursor === NSCursor.openHand)
            #expect(viewer.runPictureCommand(.viewerSelectArea))
            #expect(image.cursor == nil)
            if PictureTextReader.isSupported {
                #expect(viewer.runPictureCommand(.viewerLiveText))
                #expect(image.cursor == nil && image.pointerPlaces.isEmpty)
            }
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(image.cursor === NSCursor.zoomIn)
            let canvas = try #require(image.documentView)
            func middle() -> NSPoint { image.convert(NSPoint(x: image.bounds.midX, y: image.bounds.midY), to: nil) }
            #expect(image.isActualSize && !image.clickZoomsOut)
            try click(canvas, at: middle(), in: window)
            #expect(image.scale > 1 && image.clickZoomsOut)
            try click(canvas, at: middle(), in: window)
            #expect(image.isActualSize && !image.clickZoomsOut)
            let large = try open(real(harness, "l.jpg"), in: tab)
            #expect(
                await waitUntil { large.path == DiskPath(real(harness, "l.jpg")) && large.pictures.main.drawn != nil })
            #expect(large.imageView === image && image.fit != .none && !image.clickZoomsOut)
            try click(canvas, at: middle(), in: window)
            #expect(image.isActualSize && image.clickZoomsOut)
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(image.cursor === NSCursor.openHand)
        }

        // The hand is over the picture alone, never the room around it: a portrait picture fitted leaves its sides to
        // the arrow, though AppKit gives the picture's view the whole room as its visible rect; zoomed past the pane it
        // covers the pane; fitted again, its sides are the arrow's again. This checks the place as AppKit would be given
        // it at each zoom, not that AppKit is told to set it again, which no check here shows.
        @Test func theHandIsOverThePictureAlone() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 1000, height: 2000, color: .blue, to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            func covers(_ places: [NSRect]) -> NSRect { places.reduce(NSRect.null) { $0.union($1) } }
            let fitted = image.pictureFrame
            #expect(fitted.width < image.bounds.width - 100)
            #expect(covers(image.pointerPlaces).insetBy(dx: 0.5, dy: 0.5).width <= fitted.width)
            #expect(fitted.insetBy(dx: -0.5, dy: -0.5).contains(covers(image.pointerPlaces)))
            image.zoom(to: 1)
            #expect(covers(image.pointerPlaces).width >= image.contentView.frame.width - 1)
            image.fitToPane()
            #expect(image.pictureFrame.insetBy(dx: -0.5, dy: -0.5).contains(covers(image.pointerPlaces)))
            #expect(abs(covers(image.pointerPlaces).width - image.pictureFrame.width) < 1)
        }

        // One pointer tool at a time: M, T and the Zoom tool each turn the one on before off, the same key again turns
        // its own off. The tool is the pane's and the app's, as the picture tools are.
        @Test func pointerToolsAreOneAtATimeAndThePanes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            #expect(viewer.settings.pictureTools.pointer == PointerTool.none && !slot.panel.area.isActive)
            try press("m", 46, in: tab)
            #expect(viewer.settings.pictureTools.pointer == .selectArea && slot.panel.area.isActive)
            #expect(slot.imageView.pointerTool == .selectArea)
            #expect(tab.activePane.viewerSettings(tab.preferences).pictureTools.pointer == .selectArea)
            #expect(tab.preferences.textViewerSettings.pictureTools.pointer == .selectArea)
            let selectArea = viewer.pictureBar.map { $0.on.contains(.selectArea) && $0.enabled.contains(.selectArea) }
            #expect(selectArea == true)
            if PictureTextReader.isSupported {
                try press("t", 17, in: tab)
                #expect(viewer.settings.pictureTools.pointer == .liveText && !slot.panel.area.isActive)
                #expect(viewer.pictureBar?.on.contains(.selectArea) == false)
            }
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(viewer.settings.pictureTools.pointer == .zoom && !slot.panel.area.isActive)
            #expect(slot.panel.text.isHidden)
            try press("m", 46, in: tab)
            #expect(viewer.settings.pictureTools.pointer == .selectArea)
            try press("m", 46, in: tab)
            #expect(viewer.settings.pictureTools.pointer == PointerTool.none && !slot.panel.area.isActive)
            #expect(tab.preferences.textViewerSettings.pictureTools.pointer == PointerTool.none)
        }

        // Select All over one picture is the whole picture as Select Area's area: from no
        // pointer tool or the Zoom tool Select Area is chosen first, as M would, the pane's and the app's; Copy then
        // copies the whole picture at its own pixels. The pane's selection doesn't change, nor the zoom. An area drawn
        // before becomes the whole picture; Esc clears it, the tool staying; turned, the area is the picture turned.
        // Over two pictures shown together it selects every item, the tool staying.
        @Test func selectAllOnOnePictureIsTheWholePictureAsAnArea() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "q.jpg") {
                try writeHalves(width: 2400, height: 1600, to: harness.folder.appending("p.png"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .green, to: harness.folder.appending("q.jpg"))
            }
            let viewer = try open(real(harness, "p.png"), in: tab)
            let slot = viewer.pictures.main
            let image = slot.imageView
            let area = slot.panel.area
            #expect(await waitUntil { slot.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            let pasteboard = NSPasteboard.withUniqueName()
            defer { pasteboard.releaseGlobally() }
            viewer.pictures.pasteboard = pasteboard
            let pane = tab.activePane
            let whole = CGRect(x: 0, y: 0, width: 2400, height: 1600)
            #expect(viewer.settings.pictureTools.pointer == PointerTool.none)
            #expect(tab.viewerSelectAll(in: pane) == .pictureArea(choosesTool: true))
            #expect(!tab.menuState.disabledCommands.contains(.editSelectAll))
            tab.perform(.editSelectAll)
            #expect(viewer.settings.pictureTools.pointer == .selectArea && area.isActive)
            #expect(pane.viewerSettings(tab.preferences).pictureTools.pointer == .selectArea)
            #expect(tab.preferences.textViewerSettings.pictureTools.pointer == .selectArea)
            #expect(viewer.pictureBar?.on.contains(.selectArea) == true)
            #expect(area.area == whole && viewer.pictures.hasAreaSelected)
            #expect(pane.content.selection.paths == [DiskPath(real(harness, "p.png"))])
            // Copy: the whole picture at its own pixels.
            #expect(viewer.copiesWhatIsSelected)
            tab.perform(.editCopy)
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && pasteboard.data(forType: .png) != nil })
            let copied = try #require(pasteboard.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) })
            #expect(copied.pixelsWide == 2400 && copied.pixelsHigh == 1600)
            // Esc clears it, the tool staying; ⌘A again draws it again.
            try press("\u{1b}", 53, in: tab)
            #expect(area.area == nil && viewer.settings.pictureTools.pointer == .selectArea)
            #expect(tab.viewerInView === viewer)
            #expect(tab.viewerSelectAll(in: pane) == .pictureArea(choosesTool: false))
            // An area drawn before becomes the whole picture.
            area.select(CGRect(x: 100, y: 100, width: 300, height: 200))
            tab.perform(.editSelectAll)
            #expect(area.area == whole)
            // From the Zoom tool, zoomed in: Select Area is chosen, the whole picture its area, the zoom kept.
            #expect(viewer.runPictureCommand(.viewerZoomTool))
            #expect(viewer.settings.pictureTools.pointer == .zoom && area.area == nil)
            image.zoomToggle()
            let scale = image.scale
            #expect(image.fit == .none)
            tab.perform(.editSelectAll)
            #expect(viewer.settings.pictureTools.pointer == .selectArea && area.area == whole)
            #expect(image.scale == scale)
            image.fitToPane()
            // Turned, the area goes, and Select All draws the picture as it shows, turned.
            try press("r", 15, in: tab)
            #expect(await waitUntil { image.rotation.quarters == 1 })
            #expect(area.area == nil)
            tab.perform(.editSelectAll)
            #expect(area.area == CGRect(x: 0, y: 0, width: 1600, height: 2400))
            try press("R", 15, .shift, in: tab)
            #expect(await waitUntil { image.rotation.quarters == 0 })
            // Compare's two: every item, the tool staying, no area.
            pane.content.select(paths: [real(harness, "p.png"), real(harness, "q.jpg")].map(DiskPath.init))
            #expect(await waitUntil { viewer.showsSeveral })
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing })
            #expect(tab.viewerSelectAll(in: pane) == .items)
            #expect(tab.selectAllInViewer(of: pane))
            #expect(pane.content.selection.paths.count == pane.content.entries.count)
            #expect(viewer.settings.pictureTools.pointer == .selectArea && !viewer.pictures.hasAreaSelected)
            // Two pictures shown together: every item too.
            pane.content.select(paths: [real(harness, "p.png"), real(harness, "q.jpg")].map(DiskPath.init))
            #expect(await waitUntil { viewer.showsSeveral && !viewer.isComparing })
            #expect(tab.viewerSelectAll(in: pane) == .items)
            tab.perform(.editSelectAll)
            #expect(pane.content.selection.paths.count == pane.content.entries.count)
            #expect(viewer.settings.pictureTools.pointer == .selectArea && !viewer.pictures.hasAreaSelected)
        }

        // An animation takes no area and finds no text: Select All has nothing to select there, the menu's item is
        // dimmed, and ⌘A changes neither the tool nor the selection.
        @Test func selectAllHasNothingToSelectOverAnAnimation() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a.gif") {
                try TestPictures.writeGIF(
                    width: 200, height: 150, colors: [.red, .blue], to: harness.folder.appending("a.gif"))
            }
            let viewer = try open(real(harness, "a.gif"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            #expect(slot.isAnimated)
            let pane = tab.activePane
            for pointer in [PointerTool.none, .zoom, .selectArea, .liveText] {
                viewer.choosePointerTool(pointer)
                #expect(tab.viewerSelectAll(in: pane) == ViewerSelectAll.nothing, "\(pointer)")
                #expect(tab.menuState.disabledCommands.contains(.editSelectAll), "\(pointer)")
                tab.perform(.editSelectAll)
                #expect(viewer.settings.pictureTools.pointer == pointer && !slot.panel.area.isActive)
                #expect(pane.content.selection.paths == [DiskPath(real(harness, "a.gif"))])
            }
        }

        // M turns Select Area on: a drag over the picture draws an area, in the picture's own pixels; Copy puts that
        // part of the file on the clipboard as a PNG at its own pixels, turned as it shows. A click outside the area
        // clears it, and a double-click zooms as on the picture; Esc clears it before leaving anything; a turn and
        // another file clear it too. Copy Selected Area leads the right-click menu inside the area only. Compare and several
        // shown have no Select Area, the picture shown alone again has it.
        @Test func selectAreaCopiesThePartAtThePicturesOwnPixels() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "q.jpg") {
                try writeHalves(width: 2400, height: 1600, to: harness.folder.appending("p.png"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .green, to: harness.folder.appending("q.jpg"))
            }
            let viewer = try open(real(harness, "p.png"), in: tab)
            let slot = viewer.pictures.main
            let image = slot.imageView
            #expect(await waitUntil { slot.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            let pasteboard = NSPasteboard(name: NSPasteboard.Name("pointer-tools-\(UUID().uuidString)"))
            defer { pasteboard.releaseGlobally() }
            viewer.pictures.pasteboard = pasteboard
            var copied: [ViewerPictures.AreaCopyEvent] = []
            viewer.pictures.onAreaCopy = { if $0 != .slow { copied.append($0) } }
            #expect(viewer.pictureCommandApplies(.viewerSelectArea))
            try press("m", 46, in: tab)
            let area = slot.panel.area
            #expect(area.isActive && area.area == nil && !viewer.pictures.hasAreaSelected)
            // From a quarter to three quarters of the picture each way: across its two halves.
            try drag(
                area, from: try onPicture(image, x: 0.25, down: 0.25), to: try onPicture(image, x: 0.75, down: 0.75),
                in: window)
            let drawn = try #require(area.area)
            #expect(abs(drawn.minX - 600) <= 2 && abs(drawn.minY - 400) <= 2, "\(drawn)")
            #expect(abs(drawn.width - 1200) <= 3 && abs(drawn.height - 800) <= 3, "\(drawn)")
            #expect(drawn == drawn.integral)
            #expect(viewer.pictures.hasAreaSelected)
            // The area follows the zoom: drawn where the picture shows it, zoomed or fitted, and kept.
            let frame = try #require(area.areaFrame)
            image.fitToPane()
            #expect(area.area == drawn && area.areaFrame == frame)
            // Copy: the part at the file's own pixels, red left of the picture's middle and blue right of it.
            window.makeFirstResponder(image.keyboardView)
            #expect(viewer.copiesWhatIsSelected)
            #expect(viewer.performEdit(.editCopy))
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && pasteboard.data(forType: .png) != nil })
            let firstData = try #require(pasteboard.data(forType: .png))
            let first = try #require(NSBitmapImageRep(data: firstData))
            #expect(first.pixelsWide == Int(drawn.width) && first.pixelsHigh == Int(drawn.height))
            let split = 1200 - Int(drawn.minX)
            #expect(try color(of: firstData, x: split - 1, y: first.pixelsHigh / 2) == "red")
            #expect(try color(of: firstData, x: split, y: first.pixelsHigh / 2) == "blue")
            #expect(try color(of: firstData, x: 0, y: 0) == "red")
            #expect(try color(of: firstData, x: first.pixelsWide - 1, y: first.pixelsHigh - 1) == "blue")
            #expect(copied == [.copied(drawn.size)])
            // Copy asked again, and again, while one is made: one copy, its picture made once.
            let made = viewer.pictures.areaCopiesMade
            #expect(viewer.performEdit(.editCopy) && viewer.performEdit(.editCopy) && viewer.performEdit(.editCopy))
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && copied.count == 2 })
            await drainMainQueue()
            #expect(viewer.pictures.areaCopiesMade == made + 1 && copied == [.copied(drawn.size), .copied(drawn.size)])
            // Something else copied while a copy is made: that copy doesn't take its place.
            #expect(viewer.performEdit(.editCopy))
            pasteboard.clearContents()
            pasteboard.setString("newer", forType: .string)
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && copied.count == 3 })
            #expect(copied.last == .dropped && pasteboard.string(forType: .string) == "newer")
            // Copy asked again for the same area once something else was copied: a copy of its own, which lands, the one
            // before it let go before it began, without a word.
            #expect(viewer.performEdit(.editCopy))
            pasteboard.clearContents()
            pasteboard.setString("newer still", forType: .string)
            #expect(viewer.performEdit(.editCopy))
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && copied.count == 4 })
            #expect(copied.last == .copied(drawn.size) && pasteboard.data(forType: .png) != nil, "\(copied)")
            // Two areas asked one after the other: the later one lands, the earlier one's let go; a copy that takes a
            // while says so first.
            var events: [ViewerPictures.AreaCopyEvent] = []
            viewer.pictures.onAreaCopy = { events.append($0) }
            viewer.pictures.areaCopySlowDelay = .zero
            area.select(CGRect(x: 0, y: 0, width: 800, height: 400))
            #expect(viewer.performEdit(.editCopy))
            area.select(CGRect(x: 1600, y: 0, width: 400, height: 300))
            #expect(viewer.performEdit(.editCopy))
            #expect(
                await waitUntil {
                    !viewer.pictures.isCopyingArea && events.contains(.copied(CGSize(width: 400, height: 300)))
                })
            #expect(!events.contains(.copied(CGSize(width: 800, height: 400))) && events.contains(.slow))
            let later = try #require(pasteboard.data(forType: .png).flatMap { NSBitmapImageRep(data: $0) })
            #expect(later.pixelsWide == 400 && later.pixelsHigh == 300)
            viewer.pictures.onAreaCopy = { if $0 != .slow { copied.append($0) } }
            viewer.pictures.areaCopySlowDelay = .milliseconds(500)
            area.select(drawn)
            // The right-click menu: Copy Selected Area first inside the area, not outside it.
            let inside = try onPicture(image, x: 0.5, down: 0.5)
            let outside = try onPicture(image, x: 0.1, down: 0.1)
            #expect(
                viewer.pictures.areaMenu(atWindowPoint: inside)?.items.map(\.title) == [
                    "Copy Selected Area", "Zoom to Area",
                ])
            #expect(viewer.pictures.areaMenu(atWindowPoint: outside) == nil)
            #expect(
                viewer.fileContextMenu(adding: viewer.pictures.areaMenu(atWindowPoint: inside))?.items.first?.title
                    == "Copy Selected Area")
            // A double-click inside the area zooms to it, the area filling the pane, kept; again, the picture fits. ⇧ goes to
            // 100% as anywhere. The menu's Zoom to Area does the same.
            try click(area, at: inside, count: 2, in: window)
            #expect(
                image.fit == .none && abs(image.scale - image.scale(fillingShown: drawn)) < 0.001 && area.area == drawn)
            let shown = try #require(area.areaFrame)
            let room = image.bounds.insetBy(dx: ViewerImageView.margin, dy: ViewerImageView.margin)
            #expect(abs(shown.width - room.width) <= 2 || abs(shown.height - room.height) <= 2, "\(shown) \(room)")
            try click(area, at: try onPicture(image, x: 0.5, down: 0.5), count: 2, in: window)
            #expect(image.fit != .none && area.area == drawn)
            // Zoom to Area is the zoom chosen, as ⌘+'s is; Z with an area drawn zooms to the
            // area, as a double-click in it does, and Z again fits. Drawing or moving an area chooses no zoom.
            let areaScale = image.scale(fillingShown: drawn)
            #expect(abs(areaScale - 1) > 0.01)
            #expect(abs((tab.activePane.viewerLastZoom ?? 0) - areaScale) < 0.001)
            image.zoom(to: 1)
            image.fitToPane()
            #expect(tab.activePane.viewerLastZoom == 1)
            area.select(CGRect(x: 0, y: 0, width: 600, height: 400))
            area.select(drawn)
            #expect(tab.activePane.viewerLastZoom == 1)
            try press("z", 6, in: tab)
            #expect(image.fit == .none && abs(image.scale - areaScale) < 0.001 && area.area == drawn)
            #expect(abs((tab.activePane.viewerLastZoom ?? 0) - areaScale) < 0.001)
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            // An area spanning the side that decides the fit fills the pane already: Z makes the ordinary zoom at its
            // middle, to the zoom chosen, rather than nothing.
            let wide = CGRect(x: 0, y: 600, width: 2400, height: 300)
            let tall = CGRect(x: 1100, y: 0, width: 200, height: 1600)
            let strip = abs(image.scale(fillingShown: wide) - image.scale) < 0.001 ? wide : tall
            #expect(abs(image.scale(fillingShown: strip) - image.scale) < 0.001)
            area.select(strip)
            try press("z", 6, in: tab)
            #expect(image.fit == .none && abs(image.scale - areaScale) < 0.001)
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            area.select(drawn)
            // ⌃Z stays 100% or fit, area or not.
            try press("z", 6, .control, in: tab)
            #expect(image.isActualSize)
            try press("z", 6, .control, in: tab)
            #expect(image.fit != .none)
            let zoom = try #require(viewer.pictures.areaMenu(atWindowPoint: inside)?.items.last)
            _ = zoom.target?.perform(zoom.action)
            #expect(image.fit == .none && abs(image.scale - image.scale(fillingShown: drawn)) < 0.001)
            try click(area, at: try onPicture(image, x: 0.5, down: 0.5), count: 2, .shift, in: window)
            #expect(image.isActualSize && area.area == drawn)
            image.fitToPane()
            // An area in a corner, and one much narrower than the pane: the place stops at the picture's edges short of
            // the area's middle, and a double-click again still fits.
            for corner in [
                CGRect(x: 0, y: 0, width: 1200, height: 800), CGRect(x: 2300, y: 0, width: 100, height: 900),
            ] {
                area.select(corner)
                let frame = try #require(area.areaFrame)
                let middle = area.convert(NSPoint(x: frame.midX, y: frame.midY), to: nil)
                try click(area, at: middle, count: 2, in: window)
                #expect(image.fit == .none && abs(image.scale - image.scale(fillingShown: corner)) < 0.001, "\(corner)")
                let again = try #require(area.areaFrame)
                try click(
                    area, at: area.convert(NSPoint(x: again.midX, y: again.midY), to: nil), count: 2,
                    in: window)
                #expect(image.fit != .none, "\(corner)")
            }
            // An area a few points wide is all handles: a double-click in it zooms to it still.
            let tiny = CGRect(x: 1190, y: 790, width: 20, height: 20)
            area.select(tiny)
            let tinyFrame = try #require(area.areaFrame)
            #expect(tinyFrame.width < 12)
            try click(
                area, at: area.convert(NSPoint(x: tinyFrame.midX, y: tinyFrame.midY), to: nil),
                count: 2, in: window)
            #expect(abs(image.scale - image.scale(fillingShown: tiny)) < 0.001)
            image.fitToPane()
            // The area gone, Z goes to the zoom its Zoom to Area chose, here the viewer's most.
            area.clear()
            try press("z", 6, in: tab)
            #expect(image.fit == .none && abs(image.scale - image.scale(fillingShown: tiny)) < 0.001)
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            area.select(drawn)
            // A drag inside moves it, held inside the picture; one on a corner resizes it.
            let chosenBefore = tab.activePane.viewerLastZoom
            try drag(area, from: inside, to: try onPicture(image, x: 0.95, down: 0.5), in: window)
            let moved = try #require(area.area)
            #expect(tab.activePane.viewerLastZoom == chosenBefore)
            #expect(moved.size == drawn.size && moved.maxX == 2400 && abs(moved.minY - drawn.minY) <= 2)
            // A click outside clears it; a double-click there zooms, the area gone.
            try click(area, at: outside, in: window)
            #expect(area.area == nil && !viewer.pictures.hasAreaSelected && image.fit != .none)
            try click(area, at: outside, count: 2, in: window)
            #expect(image.fit == .none && area.area == nil)
            image.fitToPane()
            // Esc clears an area before it leaves anything, and Copy copies the file again.
            area.select(CGRect(x: 100, y: 100, width: 300, height: 200))
            #expect(area.area == CGRect(x: 100, y: 100, width: 300, height: 200))
            try press("\u{1b}", 53, in: tab)
            #expect(area.area == nil && tab.activePane.viewer === viewer)
            #expect(!viewer.copiesWhatIsSelected)
            // Turned right, the area goes; one drawn on the picture turned copies the file's pixels turned: the top of
            // the picture turned right is its left, red.
            area.select(CGRect(x: 100, y: 100, width: 300, height: 200))
            try press("r", 15, in: tab)
            #expect(area.area == nil)
            #expect(image.shownSize == NSSize(width: 1600, height: 2400))
            area.select(CGRect(x: 200, y: 100, width: 1200, height: 900))
            #expect(viewer.performEdit(.editCopy))
            #expect(await waitUntil { !viewer.pictures.isCopyingArea && copied.count == 5 })
            let turnedData = try #require(pasteboard.data(forType: .png))
            let turned = try #require(NSBitmapImageRep(data: turnedData))
            #expect(turned.pixelsWide == 1200 && turned.pixelsHigh == 900)
            #expect(try color(of: turnedData, x: 600, y: 450) == "red")
            // The window losing the keyboard in the middle of a drag ends it: the rest of it moves nothing.
            area.select(CGRect(x: 100, y: 100, width: 300, height: 200))
            let before = try #require(area.area)
            let grab = try #require(area.areaFrame)
            let grabbed = area.convert(NSPoint(x: grab.midX, y: grab.midY), to: nil)
            area.mouseDown(with: try #require(MouseEvents.event(.leftMouseDown, at: grabbed, in: window)))
            area.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: inside, in: window)))
            #expect(area.area != before)
            let partway = try #require(area.area)
            viewer.letGoOfHolds()
            area.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: outside, in: window)))
            area.mouseUp(with: try #require(MouseEvents.event(.leftMouseUp, at: outside, in: window)))
            #expect(area.area == partway)
            // A click that only brings the window forward isn't the area's, nor is a press on a scroll bar kept beside
            // the picture.
            #expect(!area.acceptsFirstMouse(for: nil))
            image.scrollerStyle = .legacy
            image.zoom(to: 1)
            window.layoutIfNeeded()
            let scroller = try #require(image.verticalScroller)
            try #require(!scroller.isHidden)
            let onScroller = area.superview!.convert(
                NSPoint(x: scroller.bounds.midX, y: scroller.bounds.midY), from: scroller)
            #expect(area.hitTest(onScroller) == nil)
            let onPictureRoom = area.superview!.convert(
                NSPoint(x: image.contentView.bounds.midX, y: image.contentView.bounds.midY), from: image.contentView)
            #expect(area.hitTest(onPictureRoom) === area)
            image.scrollerStyle = NSScroller.preferredScrollerStyle
            image.fitToPane()
            area.clear()
            // Another file in the middle of a drag: no area, and the rest of that drag draws none on it; Select Area still
            // on.
            area.mouseDown(with: try #require(MouseEvents.event(.leftMouseDown, at: inside, in: window)))
            area.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: outside, in: window)))
            #expect(area.area != nil)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "q.jpg")) && slot.drawn != nil })
            area.mouseDragged(with: try #require(MouseEvents.event(.leftMouseDragged, at: inside, in: window)))
            area.mouseUp(with: try #require(MouseEvents.event(.leftMouseUp, at: inside, in: window)))
            #expect(area.area == nil && area.isActive)
            // Compare has none: M doesn't apply, the area is off, and on again once Compare ends.
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && viewer.pictures.candidate.drawn != nil })
            #expect(!viewer.pictureCommandApplies(.viewerSelectArea) && !area.isActive)
            #expect(viewer.pictureBar?.enabled.contains(.selectArea) == false)
            #expect(viewer.pictureCommandApplies(.viewerZoomTool))
            // Compare ended, the two shown together have none either; one shown alone has it on again.
            try press("c", 8, in: tab)
            #expect(await waitUntil { !viewer.isComparing && viewer.showsSeveral })
            #expect(!viewer.pictureCommandApplies(.viewerSelectArea) && !area.isActive)
            #expect(viewer.pictureCommandApplies(.viewerZoomTool))
            let alone = try open(real(harness, "q.jpg"), in: tab)
            #expect(await waitUntil { !alone.showsSeveral && alone.pictures.main.drawn != nil })
            #expect(await waitUntil { alone.pictures.main.panel.area.isActive })
            #expect(alone.pictureCommandApplies(.viewerSelectArea))
        }

        // Z zooms to the zoom last chosen in the pane, 100% at first: a zoom chosen by hand (200%, Zoom to 100%) is the
        // one Z then goes to and back to fit from, a zoom out to the picture fitted or under it isn't, and the pane keeps
        // it through the viewer closed and opened again; the mouse held zooms to it too.
        @Test func zZoomsToTheZoomLastChosenInThePane() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "q.jpg") {
                for name in ["p.jpg", "q.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 3000, height: 2000, color: .blue, to: harness.folder.appending(name))
                }
            }
            var viewer = try open(real(harness, "p.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            var image = viewer.imageView
            #expect(tab.activePane.viewerLastZoom == nil && image.zoomTarget == 1)
            // No place zoomed to yet, and no pointer over the picture: the middle.
            try press("z", 6, in: tab)
            #expect(image.isActualSize && abs(image.place.middle.x - 0.5) < 0.02)
            // Chosen by hand: 200%. Z fits, and Z again comes back to 200%.
            #expect(viewer.zoom(to: 2))
            #expect(tab.activePane.viewerLastZoom == 2)
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            try press("z", 6, in: tab)
            #expect(abs(image.scale - 2) < 0.001)
            // Zoom to 100% or to Fit, ⌃Z: 100%, chosen, then fit; Z then goes to 100%.
            try press("z", 6, .control, in: tab)
            #expect(image.isActualSize && tab.activePane.viewerLastZoom == 1)
            try press("z", 6, .control, in: tab)
            #expect(image.fit != .none)
            #expect(viewer.zoom(to: 2))
            // A zoom out to the picture fitted or under it isn't one to come back to.
            #expect(viewer.zoom(to: 0.05))
            #expect(tab.activePane.viewerLastZoom == 2)
            // The viewer closed and opened again: the pane kept it; the mouse held zooms to it.
            tab.activePane.viewer?.onClose()
            #expect(await waitUntil { tab.activePane.viewer == nil })
            viewer = try open(real(harness, "q.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            image = viewer.imageView
            #expect(image.zoomTarget == 2)
            let canvas = try #require(image.documentView)
            let point = canvas.convert(NSPoint(x: canvas.bounds.midX, y: canvas.bounds.midY), to: nil)
            let window = try #require(tab.window)
            let down = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDown, location: point, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            canvas.mouseDown(with: down)
            #expect(await waitUntil { image.isHeld })
            #expect(abs(image.scale - 2) < 0.001)
            image.letGoOfHold()
            #expect(image.fit != .none)
            // A last zoom under a picture fitted: Z zooms that picture to 100%, the pane keeping what was chosen.
            tab.activePane.viewerLastZoom = 0.01
            #expect(image.zoomTarget == 1)
        }

        // A zoom out below the picture fitted shows all of it, and chooses no place for Z to come back to; one that
        // rests zoomed in does.
        @Test func aZoomOutBelowTheFitChoosesNoPlace() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(viewer.zoom(.zoomOut) && image.fit == .none && !image.isLargerThanPane)
            await timers.advanceAndDrain(ViewerImageView.settleDelay * 3)
            #expect(tab.activePane.viewerLastPlace == nil, "\(String(describing: tab.activePane.viewerLastPlace))")
            #expect(viewer.zoom(to: 2))
            await timers.advanceAndDrain(ViewerImageView.settleDelay * 2)
            #expect(tab.activePane.viewerLastPlace != nil)
        }

        // The mouse held on a fitted picture shows 100% at the point pressed, following the pointer, and fits again
        // when let go; a click zooms and stays, as always.
        @Test func theMouseHeldOnAFittedPictureShowsItAtActualSizeWhileHeld() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            let canvas = try #require(image.documentView)
            let fitted = canvas.convert(canvas.bounds, to: nil)
            func mouse(_ type: NSEvent.EventType, _ point: NSPoint, count: Int = 1) throws -> NSEvent {
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: point, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
                )
            }
            let left = NSPoint(x: fitted.minX + fitted.width * 0.25, y: fitted.midY)
            canvas.mouseDown(with: try mouse(.leftMouseDown, left))
            await timers.advanceAndDrain(ViewerImageView.holdDelay + 0.05)
            #expect(image.isHeld)
            #expect(image.isActualSize)
            #expect(image.place.middle.x < 0.5)
            // The pointer moving to the right shows the right of the picture.
            let right = NSPoint(x: fitted.minX + fitted.width * 0.75, y: fitted.midY)
            canvas.mouseDragged(with: try mouse(.leftMouseDragged, right))
            #expect(image.place.middle.x > 0.5)
            canvas.mouseUp(with: try mouse(.leftMouseUp, right))
            #expect(!image.isHeld && !image.isActualSize && image.fit != .none)
            // A double-click: 100% at the point, and it stays.
            canvas.mouseDown(with: try mouse(.leftMouseDown, left))
            canvas.mouseUp(with: try mouse(.leftMouseUp, left))
            #expect(image.fit != .none)
            canvas.mouseDown(with: try mouse(.leftMouseDown, left, count: 2))
            canvas.mouseUp(with: try mouse(.leftMouseUp, left, count: 2))
            #expect(image.isActualSize && !image.isHeld)
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(image.isActualSize && !image.isHeld)
        }

        // In full screen the bar and the filmstrip hide over a picture, and come back once a step shows a file that
        // isn't one.
        @Test func inFullScreenTheBarsComeBackForAFileThatIsntAPicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "t.txt") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .red, to: harness.folder.appending("p.jpg"))
                try "notes\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let header = try #require(identified("textViewer.header", in: viewer.view).first)
            viewer.isInFullScreen = { _ in true }
            // The pointer away from the top and the foot.
            viewer.updateFullScreenBars(pointer: NSPoint(x: 100, y: viewer.view.bounds.midY))
            #expect(viewer.barsHidden && header.isHidden && viewer.filmstrip.isHidden)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.isText })
            #expect(!viewer.barsHidden && !header.isHidden && !viewer.filmstrip.isHidden)
        }

        // A picture changed on disk while another file was shown shows as it is now when stepped back to: the picture
        // begun at once from what was kept is checked against the file's date once the file is read.
        @Test func aPictureChangedWhileAnotherWasShownShowsAsItIsNow() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                try TestPictures.writeJPEG(width: 300, height: 200, color: .red, to: harness.folder.appending("a.jpg"))
                try TestPictures.writeJPEG(width: 300, height: 200, color: .blue, to: harness.folder.appending("b.jpg"))
            }
            let (a, b) = (real(harness, "a.jpg"), real(harness, "b.jpg"))
            let viewer = try open(a, in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && viewer.file != nil })
            #expect(isRed(shownColor(slot)))
            try arrow(right: true, in: tab)
            #expect(
                await waitUntil { viewer.path == DiskPath(b) && slot.drawn != nil && viewer.file?.path == DiskPath(b) })
            // A file as it was is not made again: the picture drawn stays.
            let drawn = slot.drawn?.image
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(await waitUntil { PictureLoader.shared.workCount == 0 })
            #expect(slot.drawn?.image === drawn)
            // Saved by another app meanwhile.
            try TestPictures.writeJPEG(width: 300, height: 200, color: .green, to: URL(fileURLWithPath: a))
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: a)
            #expect(PictureLoader.shared.versions(of: DiskPath(a)) != nil)
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(a) && viewer.file?.path == DiskPath(a) })
            #expect(
                await waitUntil { self.isGreen(self.shownColor(slot)) }, "\(String(describing: shownColor(slot)))")
        }

        // A sidecar changed on disk for a picture viewed before, kept in memory though no longer beside the one shown,
        // or for one made ready ahead: stepped to, each shows what its sidecar says now, its stars, not what was made
        // of it before.
        @Test func aSidecarChangedReachesAPictureViewedBeforeAndOneMadeAhead() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let names = ["a", "b", "c", "d", "e"]
            let tab = try await tab(harness, last: "e.jpg") {
                for name in names {
                    try TestPictures.writeJPEG(
                        width: 300, height: 200, color: .blue, to: harness.folder.appending("\(name).jpg"))
                }
            }
            let paths = names.map { DiskPath(real(harness, "\($0).jpg")) }
            let viewer = try open(paths[0].string, in: tab)
            let slot = viewer.pictures.main
            func shows(_ index: Int) async -> Bool {
                await waitUntil {
                    viewer.path == paths[index] && viewer.file?.path == paths[index] && slot.drawn != nil
                }
            }
            #expect(await shows(0))
            #expect(slot.header?.rating == nil)
            try arrow(right: true, in: tab)
            #expect(await shows(1))
            try arrow(right: true, in: tab)
            #expect(await shows(2))
            // The first is kept, two steps behind, and the last made ready ahead.
            #expect(await waitUntil { PictureLoader.shared.versions(of: paths[4])?.headerTried == true })
            #expect(PictureLoader.shared.versions(of: paths[0]) != nil)
            #expect(!viewer.pictures.ahead.contains(paths[0]) && viewer.pictures.ahead.contains(paths[4]))
            func sidecar(_ name: String, rating: Int) throws {
                try Data(
                    """
                    <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                    <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(rating)"/>
                    </rdf:RDF></x:xmpmeta>
                    """.utf8
                ).write(to: harness.folder.appending("\(name).xmp"))
            }
            try sidecar("a", rating: 4)
            try sidecar("e", rating: 2)
            // The folder read again, as its watch has it read: the pane's listing pairs the new sidecars, and the window's
            // viewers hear of the pictures they changed.
            tab.services.directoryService.cache.clear()
            harness.windows.folderChanged(
                windowID: tab.windowID,
                FolderChange(
                    path: tab.folderPath,
                    changedPaths: ["a", "e"].map { DiskPath(real(harness, "\($0).xmp")) }))
            #expect(await waitUntil { tab.content.listedSidecars(of: paths[4])?.count == 1 })

            for _ in 0..<2 { try arrow(right: false, in: tab) }
            #expect(await shows(0))
            #expect(
                await waitUntil { slot.header?.rating == .stars(4) }, "\(String(describing: slot.header?.rating))")
            for _ in 0..<4 { try arrow(right: true, in: tab) }
            #expect(await shows(4))
            #expect(
                await waitUntil { slot.header?.rating == .stars(2) }, "\(String(describing: slot.header?.rating))")
        }

        /// A sidecar giving `rating` stars to the picture `name` in the harness's folder, hidden by its flag if `hidden`.
        private func rate(_ harness: ExplorerHarness, _ name: String, _ rating: Int, hidden: Bool = false) throws {
            let url = harness.folder.appending(name)
            try Data(
                """
                <x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#">
                <rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="\(rating)"/>
                </rdf:RDF></x:xmpmeta>
                """.utf8
            ).write(to: url)
            if hidden { #expect(chflags(url.path, UInt32(UF_HIDDEN)) == 0) }
        }

        // A sidecar hidden by its flag, Hidden Files off, is read with its picture from the folder's listing (the
        // Previews views' facts and the Viewer alike), and written, changed or removed while its picture is shown, the
        // folder read again, the Viewer shows what it says now.
        @Test func aSidecarHiddenByItsFlagReachesTheViewerAsItChanges() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                for name in ["a", "b"] {
                    try TestPictures.writeJPEG(
                        width: 300, height: 200, color: .blue, to: harness.folder.appending("\(name).jpg"))
                }
                try rate(harness, "a.xmp", 3, hidden: true)
            }
            let a = real(harness, "a.jpg")
            let viewer = try open(a, in: tab)
            let slot = viewer.pictures.main
            #expect(
                await waitUntil { viewer.path == DiskPath(a) && slot.drawn != nil && slot.header?.rating == .stars(3) })
            #expect(tab.content.sidecarFiles(for: DiskPath(a)).map(\.name) == ["a.xmp"])
            #expect(tab.content.listedSidecars(of: DiskPath(a))?.map(\.name) == ["a.xmp"])
            #expect(!tab.content.entries.contains { $0.name == "a.xmp" })
            func folderReadAgain(naming name: String) {
                tab.services.directoryService.cache.clear()
                harness.windows.folderChanged(
                    windowID: tab.windowID,
                    FolderChange(path: tab.folderPath, changedPaths: [real(harness, name)].map(DiskPath.init))
                )
            }
            try rate(harness, "a.xmp", 5, hidden: true)
            folderReadAgain(naming: "a.xmp")
            #expect(
                await waitUntil { slot.header?.rating == .stars(5) }, "\(String(describing: slot.header?.rating))")
            try FileManager.default.removeItem(at: harness.folder.appending("a.xmp"))
            folderReadAgain(naming: "a.xmp")
            #expect(await waitUntil { slot.header?.rating == nil }, "\(String(describing: slot.header?.rating))")
            // One written for the other picture, made ready ahead.
            try rate(harness, "b.xmp", 2, hidden: true)
            folderReadAgain(naming: "b.xmp")
            #expect(await waitUntil { tab.content.sidecarFiles(for: DiskPath(real(harness, "b.jpg"))).count == 1 })
            try arrow(right: true, in: tab)
            #expect(
                await waitUntil { viewer.path == DiskPath(real(harness, "b.jpg")) && slot.header?.rating == .stars(2) },
                "\(String(describing: slot.header?.rating))")
        }

        // A sidecar changed where no listing says a picture's sidecars (a folder whose listing can't stand for the
        // looks: search results, a share, a tab come back unwatched), and nothing tells of it: the picture viewed
        // before, stepped back to, looks at its sidecars again and shows what they say now.
        @Test func aSidecarNoOneToldOfIsFoundAsItsPictureIsShownAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                for name in ["a", "b"] {
                    try TestPictures.writeJPEG(
                        width: 300, height: 200, color: .blue, to: harness.folder.appending("\(name).jpg"))
                }
            }
            let (a, b) = (real(harness, "a.jpg"), real(harness, "b.jpg"))
            let viewer = try open(a, in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { viewer.path == DiskPath(a) && slot.drawn != nil && slot.header != nil })
            #expect(slot.header?.rating == nil)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(b) && slot.drawn != nil })
            tab.content.folderWasUnwatched()
            #expect(tab.content.listedSidecars(of: DiskPath(a)) == nil)
            try rate(harness, "a.xmp", 4)
            try arrow(right: false, in: tab)
            #expect(
                await waitUntil { viewer.path == DiskPath(a) && slot.header?.rating == .stars(4) },
                "\(String(describing: slot.header?.rating))")
        }

        // A sidecar written beside the picture shown, where no listing tells of it (search results, whose folders
        // nothing else watches; here the pane's listing no longer stands for the looks), is heard by the viewer's own
        // watch of the picture's folder: the picture shows what it says, still shown.
        @Test func aSidecarWrittenBesideThePictureShownIsHeardByTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a.jpg") {
                try TestPictures.writeJPEG(width: 300, height: 200, color: .blue, to: harness.folder.appending("a.jpg"))
            }
            let a = real(harness, "a.jpg")
            let viewer = try open(a, in: tab)
            let slot = viewer.pictures.main
            #expect(
                await waitUntil { viewer.path == DiskPath(a) && slot.drawn != nil && viewer.watchBegun == DiskPath(a) })
            #expect(slot.header?.rating == nil)
            tab.content.folderWasUnwatched()
            try rate(harness, "a.jpg.xmp", 3)
            #expect(
                await waitUntil { slot.header?.rating == .stars(3) }, "\(String(describing: slot.header?.rating))")
            #expect(ViewerFileTracking.isSidecarName("A.JPG.XMP", of: "a.jpg"))
            #expect(ViewerFileTracking.isSidecarName("a.xmp", of: "A.JPG"))
            #expect(ViewerFileTracking.isSidecarName("a.pp3", of: "a.jpg"))
            #expect(!ViewerFileTracking.isSidecarName("a.txt", of: "a.jpg"))
            #expect(!ViewerFileTracking.isSidecarName("ab.xmp", of: "a.jpg"))
        }

        // A picture made at its own size has no part made at its own pixels, however far it is zoomed: it would be
        // decoded twice, and over an animation a still frame would stop it. A picture made smaller than its pixels
        // has its part made once zoomed past them.
        @Test func onlyAPictureMadeSmallerThanItsPixelsHasAPartMade() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "c.jpg") {
                try TestPictures.writeGIF(
                    width: 200, height: 150, colors: [.red, .blue], to: harness.folder.appending("a.gif"))
                try TestPictures.writeJPEG(width: 300, height: 200, color: .grey, to: harness.folder.appending("b.jpg"))
                try TestPictures.writeJPEG(
                    width: 12_000, height: 600, color: .green, to: harness.folder.appending("c.jpg"))
            }
            let viewer = try open(real(harness, "a.gif"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            try #require(tab.window).layoutIfNeeded()
            func zoomedAndRested(_ name: String) async throws {
                #expect(await waitUntil { viewer.path == DiskPath(real(harness, name)) && slot.drawn != nil })
                for _ in 0..<10 { slot.imageView.zoomInStep() }
                await timers.advanceAndDrain(ViewerImageView.settleDelay * 4)
            }
            try await zoomedAndRested("a.gif")
            #expect(slot.header?.frames == 2)
            // Live Text chosen over an animation, where it can't show: the picture's open hand, as with no tool.
            if PictureTextReader.isSupported {
                #expect(viewer.runPictureCommand(.viewerLiveText) == false)
                var tools = viewer.settings
                tools.pictureTools.pointer = .liveText
                viewer.settings = tools
                #expect(slot.imageView.pointerTool == PointerTool.none && slot.imageView.cursor === NSCursor.openHand)
                tools.pictureTools.pointer = .none
                viewer.settings = tools
            }
            #expect(slot.partsBegun == 0 && slot.imageView.detailRect == nil, "\(slot.partsBegun) parts")
            try arrow(right: true, in: tab)
            try await zoomedAndRested("b.jpg")
            #expect(slot.drawn?.image.width == 300)
            #expect(slot.partsBegun == 0 && slot.imageView.detailRect == nil, "\(slot.partsBegun) parts")
            try arrow(right: true, in: tab)
            try await zoomedAndRested("c.jpg")
            #expect(try #require(slot.drawn).image.width < 12_000)
            #expect(await waitUntil { slot.imageView.detailRect != nil }, "\(slot.partsBegun) parts")
        }

        // A picture too large to be made whole has the part shown made, a quarter more on each side, at the share of
        // its pixels the screen shows, outside the pictures' memory as everything on screen is.
        @Test func aLargePictureHasThePartShownMadeAtTheScreensShare() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "big.jpg") {
                try TestPictures.writeJPEG(
                    width: 10_000, height: 5_200, color: .green, exif: nil, to: harness.folder.appending("big.jpg"))
            }
            #expect(10_000 * 5_200 > PictureWholeRules().largePicturePixels)
            let viewer = try open(real(harness, "big.jpg"), in: tab)
            let slot = viewer.pictures.main
            let picture = slot.imageView
            #expect(await waitUntil(timeout: .seconds(60)) { slot.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            let backing = try #require(tab.window).backingScaleFactor
            try press("z", 6, in: tab)
            #expect(picture.isActualSize)
            #expect(await waitUntil(timeout: .seconds(60)) { slot.partDrawn != nil })
            let full = try #require(slot.partDrawn)
            let whole = CGRect(x: 0, y: 0, width: 10_000, height: 5_200)
            #expect(full.rect != whole && full.rect.contains(picture.visiblePixelRect))
            #expect(full.rect.width <= picture.visiblePixelRect.width * 1.5 + 2)
            #expect(full.resolution == 1 && full.size == full.rect.size)
            // On screen: outside the pictures' memory, which gives way to nothing for it.
            #expect(PictureLoader.shared.partsShown >= Int(full.size.width * full.size.height) * 4)
            #expect(isGreen(TestPictures.middleColor(of: try #require(slot.imageView.detailImage))))

            // Between the size drawn and 100%: the part at the share the screen shows, up to twice as many pixels. Away
            // from the part at 100%, which is kept wherever it covers what is shown, and at a share of 0.6 at most,
            // which a part is made at 0.71 of: a 5K screen draws the picture 5,120 wide, and 1.5 times that share
            // would round up to 100%.
            let drawn = CGFloat(try #require(slot.drawn).image.width)
            picture.show(place: (min(0.6, 1.5 * drawn / 10_000) / backing, CGPoint(x: 0.2, y: 0.5)))
            #expect(!full.rect.contains(picture.visiblePixelRect))
            #expect(
                await waitUntil(timeout: .seconds(60)) { (slot.partDrawn?.resolution ?? 1) < 1 },
                "\(String(describing: slot.partDrawn))")
            let smaller = try #require(slot.partDrawn)
            let shown = picture.scale * backing
            #expect(smaller.resolution >= shown && smaller.resolution <= shown * 1.42)
            #expect(abs(smaller.size.width - smaller.rect.width * smaller.resolution) <= 1)
            #expect(smaller.rect.contains(picture.visiblePixelRect))
        }

        // A picture renamed while it is shown: the picture follows it, so a part at its own pixels is read from where
        // the file is now.
        @Test func aPictureRenamedWhileShownIsReadWhereItIsNow() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a.jpg") {
                try TestPictures.writeJPEG(
                    width: 12_000, height: 600, color: .green, to: harness.folder.appending("a.jpg"))
            }
            let viewer = try open(real(harness, "a.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && viewer.file != nil })
            try #require(tab.window).layoutIfNeeded()
            let renamed = harness.folder.path + "/b.jpg"
            try FileManager.default.moveItem(atPath: real(harness, "a.jpg"), toPath: renamed)
            let b = real(harness, "b.jpg")
            #expect(await waitUntil { viewer.path == DiskPath(b) }, "\(viewer.path ?? "")")
            #expect(slot.path == DiskPath(b), "\(slot.path ?? "")")
            #expect(slot.drawn != nil)
            for _ in 0..<10 { slot.imageView.zoomInStep() }
            #expect(await waitUntil { slot.imageView.detailRect != nil }, "\(slot.partsBegun) parts")
        }

        // A file in the Trash, shown in place: Move to Trash doesn't apply to it, and ⌘⌫ neither steps on nor
        // trashes it.
        @Test func aFileShownInTheTrashIsntMovedToTheTrash() async throws {
            PreparingSheet.isEnabled = false
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let trash = harness.folder.appending(".Trash")
            try FileManager.default.createDirectory(at: trash, withIntermediateDirectories: true)
            for name in ["a", "b"] {
                try TestPictures.writeJPEG(
                    width: 200, height: 150, color: .blue, to: trash.appendingPathComponent("\(name).jpg"))
            }
            let tab = try await harness.open()
            tab.trashHomePath = DiskPath(real(harness, ""))
            tab.go(to: DiskPath(trash.path))
            let a = real(harness, ".Trash/a.jpg")
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(a)) != nil })
            let viewer = try open(a, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            #expect(!tab.canPerform(.trashSelection))
            tab.perform(.trashSelection)
            await drainMainQueue()
            #expect(!tab.isWriteLocked && viewer.path == DiskPath(a) && FileManager.default.fileExists(atPath: a))
        }

        // Compare's candidate changed on disk while another was shown shows as it is now when stepped back to.
        @Test func aCandidateChangedOnDiskShowsAsItIsNow() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "3.jpg") {
                for (index, color) in [TestPictures.Color.red, .blue, .grey].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 400, height: 300, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let candidate = viewer.pictures.candidate
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try press("c", 8, in: tab)
            let two = real(harness, "2.jpg")
            #expect(await waitUntil { candidate.path == DiskPath(two) && candidate.drawn != nil })
            try arrow(right: true, in: tab)
            #expect(await waitUntil { candidate.path == DiskPath(real(harness, "3.jpg")) && candidate.drawn != nil })
            try TestPictures.writeJPEG(width: 400, height: 300, color: .green, to: URL(fileURLWithPath: two))
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: two)
            #expect(PictureLoader.shared.versions(of: DiskPath(two)) != nil)
            try arrow(right: false, in: tab)
            #expect(await waitUntil { candidate.path == DiskPath(two) })
            #expect(
                await waitUntil { self.isGreen(candidate.drawn.flatMap { TestPictures.middleColor(of: $0.image) }) })
        }

        // The letters are the viewer's for every file, and beep where their tool doesn't apply; text being edited
        // keeps them, as it does ← and →.
        @Test func theLettersBeepWhereTheirToolDoesntApplyAndTextBeingEditedTypesThem() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "t.txt") {
                try "abc\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "t.txt"), in: tab)
            #expect(await waitUntil { viewer.isText })
            tab.focusPane(tab.activePane)
            // Text in Read: a picture's tools don't apply, the menu has none of them and the bar no buttons for them;
            // the filmstrip and Extend Selection are every file's.
            let everyFiles = ViewerController.extendSelectionCommands.union([.viewerFilmstrip])
            for command in ViewerController.pictureCommands where !everyFiles.contains(command) {
                #expect(!viewer.pictureCommandApplies(command), "\(command)")
            }
            #expect(viewer.pictureCommandApplies(.viewerFilmstrip))
            #expect(menuItem("Histogram", in: viewer) == nil)
            #expect(menuItem("Compare", in: viewer) == nil)
            let toolButtons = identified("textViewer.tool.histogram", in: viewer.view)
            #expect(toolButtons.allSatisfy { $0.isHidden }, "\(toolButtons.map { $0.isHidden })")
            try press("h", 4, in: tab)
            #expect(!tab.preferences.textViewerSettings.pictureTools.histogram)
            // In Edit the text types them.
            viewer.setEditing(true)
            viewer.textView.setSelectedRange(NSRange(location: 0, length: 0))
            try press("z", 6, in: tab)
            #expect(viewer.textView.string == "zabc\n")
        }

        // A function key Settings gave to a viewer command works while text is edited: it types nothing there, so
        // the text doesn't keep it. Next Item's F5 steps on from the file in Edit, Close Viewer's F6 closes it.
        @Test func aFunctionKeyGivenToAViewerCommandWorksWhileTextIsEdited() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "u.txt") {
                for name in ["t.txt", "u.txt"] {
                    try "abc\n".write(to: harness.folder.appending(name), atomically: true, encoding: .utf8)
                }
            }
            tab.updatePreferences { $0.shortcutOverrides = ["nextViewerFile": ["F5"], "closeViewer": ["F6"]] }
            #expect(tab.windowShortcuts.shortcuts.viewerCommand(pressed: "F5") == .nextViewerFile)
            let viewer = try open(real(harness, "t.txt"), in: tab)
            #expect(await waitUntil { viewer.isText })
            tab.focusPane(tab.activePane)
            viewer.setEditing(true)
            #expect(await waitUntil { tab.window?.firstResponder === viewer.textView })
            func functionKey(_ number: Int, _ keyCode: UInt16) throws {
                let key = String(try #require(UnicodeScalar(UInt16(NSF1FunctionKey + number - 1))))
                try press(key, keyCode, [.function], in: tab)
            }
            try functionKey(5, 96)
            #expect(
                await waitUntil { viewer.path == DiskPath(real(harness, "u.txt")) && viewer.isText },
                "\(viewer.path ?? "")")
            #expect(try String(contentsOfFile: real(harness, "t.txt"), encoding: .utf8) == "abc\n")
            viewer.setEditing(true)
            #expect(await waitUntil { tab.window?.firstResponder === viewer.textView })
            try functionKey(6, 97)
            #expect(await waitUntil { tab.activePane.viewer == nil })
        }

        // The bar's menus hold what applies to the file shown: under a picture the Picture menu has its tools, Compare's
        // moves, Sync Pictures and Extend Selection, the turn and what RAW files show, and ⋯ the zoom with the faces;
        // under text ⋯ has text's items and there is no Picture menu; for both ⋯ has the filmstrip, Show Next Item After
        // a Tag Key, which Settings keeps, and Show in Toolbar. The filmstrip is every file's: it shows under text as
        // under a picture, and F hides and shows it there too.
        @Test func theMenuHoldsWhatAppliesAndTheFilmstripIsEveryFiles() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "t.txt") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: harness.folder.appending("p.jpg"))
                try "abc\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            func titles() -> [String] { menuTitles("textViewer.menu", in: viewer) }
            let picture = menuTitles("textViewer.pictureMenu", in: viewer).filter {
                // Live Text is left out where this Mac reads no text in pictures.
                PictureTextReader.isSupported || $0 != "Live Text"
            }
            let liveText = PictureTextReader.isSupported ? ["Live Text"] : []
            #expect(
                picture == [
                    "", "Histogram", "Exposure Warnings", "Focus Peaking", "Info over Picture", "Navigator",
                    "Embedded JPEG", "Zoom Tool", "Select Area",
                ] + liveText + [
                    "Focus Point", "Scores", "Compare",
                    "Make Select", "Swap Select and Candidate",
                    "Sync Pictures", "Extend Selection Right", "Extend Selection Left", "Rotate Right",
                    "Rotate Left", "Auto-Adjust", "Auto-Adjust", "Meter Faces", "Meter Whole Frame",
                    "Don’t Adjust Exposure", "RAW Files", "Embedded JPEG, Then RAW", "Embedded JPEG Only", "RAW Only",
                    "Use Saved Edits",
                ])
            let pictureItems = titles()
            #expect(
                pictureItems == [
                    "", "Next Item", "Previous Item", "Zoom In", "Zoom Out", "Actual Size", "Zoom to Fit",
                    "Zoom to Fit or Last Zoom", "Zoom to 25% or to Fit", "Zoom to 50% or to Fit",
                    "Zoom to 100% or to Fit", "Zoom to 200% or to Fit",
                    "Zoom to Next Face or Subject", "Zoom to Previous Face or Subject", "Zoom to Focus Point",
                    "Filmstrip", "Filmstrip at Bottom", "Filmstrip on Right", "Show Next File After a Tag Key",
                    "Toolbar", "Close Viewer",
                ])
            // Three zoom groups split by separators: after Zoom to Fit and after Zoom to 200% or to Fit.
            let dotsMenu = try #require(
                (identified("textViewer.menu", in: viewer.view).first as? NSPopUpButton)?.menu)
            let fitIdx = try #require(dotsMenu.items.firstIndex { $0.title == "Zoom to Fit" })
            #expect(dotsMenu.items[fitIdx + 1].isSeparatorItem)
            let twoHundredIdx = try #require(dotsMenu.items.firstIndex { $0.title == "Zoom to 200% or to Fit" })
            #expect(dotsMenu.items[twoHundredIdx + 1].isSeparatorItem)
            #expect(!pictureItems.contains { $0.hasPrefix("Set Keys") })
            #expect(!viewer.filmstrip.isHidden)

            // Selected, as the Viewer view shows a file: shown behind the selection's back, the folder read again (the
            // files just written, heard of late) would show the selection again.
            tab.activePane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(await waitUntil { viewer.isText })
            tab.focusPane(tab.activePane)
            let textItems = titles()
            for title in ["Save", "Wrap Lines", "Line Numbers", "Bigger Text", "Edit in Text Editor", "Filmstrip"] {
                #expect(textItems.contains(title), "\(title) in \(textItems)")
            }
            for title in ["Histogram", "Compare", "Pictures", "Rotate Right"] {
                #expect(!textItems.contains(title), "\(title) in \(textItems)")
            }
            #expect(textItems.contains("Toolbar") && textItems.last == "Close Viewer")
            #expect(menuTitles("textViewer.pictureMenu", in: viewer).isEmpty)
            // The filmstrip under the text, its button in the bar; F turns it off and on.
            #expect(!viewer.filmstrip.isHidden)
            let button = try #require(identified("textViewer.tool.filmstrip", in: viewer.view).first as? NSButton)
            #expect(!button.isHidden && button.toolTip == "Filmstrip (F)")
            try press("f", 3, in: tab)
            #expect(viewer.filmstrip.isHidden && !tab.preferences.textViewerSettings.pictureTools.filmstrip)
            try press("f", 3, in: tab)
            #expect(!viewer.filmstrip.isHidden)

            // Show Next File After a Tag Key, checked as Settings keeps it.
            let menu = (identified("textViewer.menu", in: viewer.view).first as? NSPopUpButton)?.menu
            let next = try #require(menu?.items.first { $0.title == "Show Next File After a Tag Key" })
            #expect(next.state == .off && !tab.preferences.selectNextAfterTagKey)
            _ = (next.target as? NSObject)?.perform(next.action, with: next)
            #expect(tab.preferences.selectNextAfterTagKey)
            let checked = (identified("textViewer.menu", in: viewer.view).first as? NSPopUpButton)?.menu?.items
                .first { $0.title == "Show Next File After a Tag Key" }
            #expect(checked?.state == .on)
        }

        // The filmstrip shows the list under the picture, its folders too, the one shown ringed; a click selects it and
        // shows it. It is shown at first, and F hides it.
        @Test func theFilmstripShowsTheFolderAndAClickGoesThere() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "c.jpg") {
                for name in ["a", "b", "c"] {
                    try TestPictures.writeJPEG(
                        width: 200, height: 150, color: .blue, to: harness.folder.appending("\(name).jpg"))
                }
            }
            let viewer = try open(real(harness, "a.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let strip = viewer.filmstrip
            #expect(!strip.isHidden)
            #expect(
                strip.items.map(\.path)
                    == ["Alpha", "Beta", "Gamma", "a.jpg", "b.jpg", "c.jpg", "note.txt"].map {
                        DiskPath(real(harness, $0))
                    },
                "\(strip.items.map { NodePath.basename($0.path.string) })")
            #expect(strip.current == 3)
            // Their previews come the first time, without a step.
            #expect(await waitUntil { strip.previewCount >= 3 }, "\(strip.previewCount) previews")
            let lists = strip.listsShown
            strip.onChoose(5, .plain)
            #expect(
                await waitUntil {
                    viewer.path == DiskPath(real(harness, "c.jpg")) && strip.current == 5
                        && viewer.pictures.main.drawn != nil
                })
            #expect(tab.activePane.content.selection.paths == [DiskPath(real(harness, "c.jpg"))])
            // A step among the same files moves the ring alone; another list of files is shown anew.
            #expect(strip.listsShown == lists)
            try TestPictures.writeJPEG(width: 200, height: 150, color: .blue, to: harness.folder.appending("b2.jpg"))
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { strip.items.contains { $0.path == DiskPath(real(harness, "b2.jpg")) } })
            #expect(strip.listsShown > lists && strip.current == 6)
            try press("f", 3, in: tab)
            #expect(strip.isHidden && !tab.preferences.textViewerSettings.pictureTools.filmstrip)
            try press("f", 3, in: tab)
            #expect(!strip.isHidden)
        }

        // The viewer draws the background of the pane's preview view behind the picture: from the other views,
        // Preview Grid's, which View ▸ Background Behind Pictures sets while the file shows. The bar's menus have no
        // background, and the Picture menu lists what a RAW shows in the menu itself.
        @Test func theBackgroundBehindPicturesIsDrawnBehindThePicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a.jpg") {
                try TestPictures.writeJPEG(width: 200, height: 150, color: .blue, to: harness.folder.appending("a.jpg"))
            }
            let viewer = try open(real(harness, "a.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let stage = viewer.pictures.stage
            #expect(stage.layer?.backgroundColor == nil)
            #expect(tab.canPerform(.pictureBackgroundBlack))
            tab.perform(.pictureBackgroundBlack)
            #expect(await waitUntil { stage.layer?.backgroundColor == PictureBackground.black.color?.cgColor })
            // The Viewer view's own, Preview Grid's left as it was.
            #expect(tab.activePane.content.columnState.viewerBackground == .black)
            #expect(tab.activePane.content.columnState.previewLooks.grid.background == .window)
            tab.perform(.pictureBackgroundNeutralGrey)
            #expect(await waitUntil { (stage.layer?.backgroundColor?.components?.first ?? 0) > 0.45 })
            #expect(menuItem("Pictures", in: viewer) == nil && menuItem("Neutral Gray", in: viewer) == nil)
            for shown in RawFilesShow.allCases {
                #expect(menuItem(shown.label, in: viewer)?.state == (shown == .embeddedThenRaw ? .on : .off))
            }
        }

        // First Item and Last Item go to the ends of the folder, from a key given in Settings → Shortcuts (a letter on
        // its own is the viewer's) and from the palette, which dims the one that has nowhere to go; Zoom to 200%, 50%
        // and 25% show the picture at those scales, from a key, the palette or ⋯, and are dimmed at them.
        @Test func firstAndLastFileAndTheTwoZoomsRunFromTheirCommands() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "c.jpg") {
                for (name, color) in [("a.jpg", TestPictures.Color.blue), ("b.jpg", .green), ("c.jpg", .red)] {
                    try TestPictures.writeJPEG(
                        width: 1200, height: 800, color: color, to: harness.folder.appending(name))
                }
            }
            tab.updatePreferences { $0.shortcutOverrides = ["lastViewerFile": ["L"]] }
            let b = real(harness, "b.jpg")
            let viewer = try open(b, in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })

            #expect(viewer.runBarCommand(.viewerZoom200))
            #expect(abs(slot.imageView.scale - 2) < 0.001)
            // Already at 200%: stays enabled and toggles back to Fit.
            #expect(tab.paletteKeyCommandCanRun(.viewerZoom200) == true)
            #expect(viewer.runBarCommand(.viewerZoom200))
            #expect(slot.imageView.fits)

            #expect(tab.runPaletteKeyCommand(.viewerZoom50))
            #expect(abs(slot.imageView.scale - 0.5) < 0.001)
            #expect(viewer.runBarCommand(.viewerZoom50))
            #expect(slot.imageView.fits)

            // ⋯'s item toggles to 25% and back to Fit.
            let quarter = try #require(menuItem("Zoom to 25% or to Fit", in: viewer))
            #expect(quarter.isEnabled)
            let menu = try #require(quarter.menu)
            menu.performActionForItem(at: menu.index(of: quarter))
            #expect(abs(slot.imageView.scale - 0.25) < 0.001)
            #expect(tab.paletteKeyCommandCanRun(.viewerZoom25) == true)
            #expect(viewer.runBarCommand(.viewerZoom25))
            #expect(slot.imageView.fits)

            // The folder's items, the harness's own among them, folders too, as the viewer steps through them.
            let items = tab.viewerStrip(of: tab.activePane).items
            let (first, last) = (try #require(items.first), try #require(items.last))
            #expect(first.string != b && last.string != b)
            // L, given to Last Item, as the window hands a key to the viewer (`sendEvent`), never sent through it.
            let l = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "l",
                    charactersIgnoringModifiers: "l", isARepeat: false, keyCode: 37))
            #expect(tab.viewerPagesKey(l))
            #expect(await waitUntil { viewer.path == last })
            #expect(tab.paletteKeyCommandCanRun(.lastViewerFile) == false)
            #expect(tab.paletteKeyCommandCanRun(.firstViewerFile) == true)
            #expect(tab.runPaletteKeyCommand(.firstViewerFile))
            #expect(await waitUntil { viewer.path == first })
            #expect(tab.activePane.content.selection.paths == [first])
        }

        // The navigator shows while the picture is zoomed past the pane, from the picture drawn already, its mark
        // following the place and the turn; it goes when the picture fits again, and the Picture menu's Navigator, which
        // Settings keeps, turns it off. Stepping at 100% keeps it, with the next picture; in Compare each picture has
        // its own.
        @Test func theNavigatorShowsWhileZoomedFromThePictureDrawn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("a.jpg"))
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .green, to: harness.folder.appending("b.jpg"))
            }
            let (a, b) = (real(harness, "a.jpg"), real(harness, "b.jpg"))
            let viewer = try open(a, in: tab)
            let slot = viewer.pictures.main
            let navigator = slot.panel.navigator
            #expect(await waitUntil { slot.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(tab.preferences.textViewerSettings.pictureTools.navigator)
            // Fitted: none.
            #expect(navigator.isHidden && navigator.image == nil)
            #expect(viewer.runPictureCommand(.viewerZoom))
            #expect(slot.imageView.isActualSize && slot.imageView.isLargerThanPane)
            // Zoomed: the picture drawn, the same one, not one made for it.
            #expect(!navigator.isHidden)
            #expect(navigator.image === slot.drawn?.image)
            #expect(menuItem("Navigator", in: viewer)?.state == .on)
            // Moved, the mark follows.
            slot.imageView.show(place: (1, CGPoint(x: 0, y: 0)))
            try #require(tab.window).layoutIfNeeded()
            #expect(navigator.markRect.origin == .zero, "\(navigator.markRect)")
            // Turned, the overview stands on its end.
            let upright = navigator.frame.size
            #expect(viewer.runPictureCommand(.viewerRotateRight))
            try #require(tab.window).layoutIfNeeded()
            #expect(navigator.frame.size == NSSize(width: upright.height, height: upright.width))
            #expect(viewer.runPictureCommand(.viewerRotateLeft))

            // Turned off, kept by Settings, and on again.
            #expect(viewer.runPictureCommand(.viewerNavigator))
            #expect(navigator.isHidden && navigator.image == nil)
            #expect(!tab.preferences.textViewerSettings.pictureTools.navigator)
            #expect(menuItem("Navigator", in: viewer)?.state == .off)
            #expect(viewer.runPictureCommand(.viewerNavigator))
            #expect(!navigator.isHidden && tab.preferences.textViewerSettings.pictureTools.navigator)

            // The next file opens at 100%, its own picture in the navigator.
            #expect(tab.runPaletteKeyCommand(.nextViewerFile))
            #expect(await waitUntil { viewer.path == DiskPath(b) && slot.drawn != nil })
            #expect(slot.imageView.isActualSize)
            #expect(!navigator.isHidden && navigator.image === slot.drawn?.image)

            // In Compare, each picture has its own, the select's under its caption.
            #expect(viewer.runPictureCommand(.viewerCompare))
            let candidate = viewer.pictures.candidate
            #expect(await waitUntil { candidate.drawn != nil && candidate.imageView.isActualSize })
            try #require(tab.window).layoutIfNeeded()
            #expect(await waitUntil { !candidate.panel.navigator.isHidden })
            #expect(candidate.panel.navigator.image === candidate.drawn?.image)
            #expect(navigator.frame.minY > slot.panel.caption.frame.maxY)
            viewer.endCompare()

            // The select alone again, fitted: gone, holding no picture.
            tab.activePane.content.select(paths: [DiskPath(b)])
            #expect(await waitUntil { !viewer.showsSeveral && viewer.path == DiskPath(b) && slot.drawn != nil })
            // It opens at 100%, as the pane last zoomed; Z fits it.
            #expect(slot.imageView.isActualSize)
            #expect(viewer.runPictureCommand(.viewerZoom))
            #expect(slot.imageView.fits)
            #expect(navigator.isHidden && navigator.image == nil)
        }

        // A RAW zoomed while its embedded JPEG shows: the navigator shows that, then the RAW rendered once it is drawn
        // in its place, the picture drawn each time.
        @Test func theNavigatorOfARawFollowsTheVersionDrawn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "r.dng") {
                try TestPictures.writeDNG(
                    width: 3000, height: 2000, raw: .green, embedded: .red, embeddedWidth: 1500,
                    to: harness.folder.appending("r.dng"))
            }
            let viewer = try open(real(harness, "r.dng"), in: tab)
            let slot = viewer.pictures.main
            let navigator = slot.panel.navigator
            #expect(await waitUntil { slot.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(viewer.runPictureCommand(.viewerZoom))
            #expect(!navigator.isHidden && navigator.image === slot.drawn?.image)
            #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
            #expect(navigator.image === slot.drawn?.image)
            #expect(isGreen(navigator.image.flatMap { TestPictures.middleColor(of: $0) }))
        }

        // ⌘⌫ on a file in the Viewer view: the next file shows, and the file goes to the Trash.
        @Test func moveToTrashGoesOnToTheNextFile() async throws {
            PreparingSheet.isEnabled = false
            let harness = try ExplorerHarness.windowless()
            let writes = try harness.writeOperations()
            defer { withExtendedLifetime(writes) {} }
            let tab = try await tab(harness, last: "c.jpg") {
                for name in ["a", "b", "c"] {
                    try TestPictures.writeJPEG(
                        width: 200, height: 150, color: .blue, to: harness.folder.appending("\(name).jpg"))
                }
            }
            let (a, b) = (real(harness, "a.jpg"), real(harness, "b.jpg"))
            let viewer = try open(a, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            #expect(tab.canPerform(.trashSelection))
            tab.perform(.trashSelection)
            #expect(await waitUntil { viewer.path == DiskPath(b) })
            #expect(await waitUntil { !FileManager.default.fileExists(atPath: a) && !tab.isWriteLocked })
            #expect(tab.activePane.viewer === viewer && viewer.gone == nil)
            // From the last file, the one before it shows: the steps don't go round to the first.
            let files = tab.viewerStrip(of: tab.activePane).files
            let (last, beforeLast) = (try #require(files.last), files[files.count - 2])
            while tab.stepFile(by: 1) {}
            #expect(await waitUntil { viewer.path == last })
            tab.perform(.trashSelection)
            #expect(await waitUntil { viewer.path == beforeLast }, "\(viewer.path ?? "")")
            #expect(await waitUntil { !FileManager.default.fileExists(atPath: last.string) && !tab.isWriteLocked })
            await harness.close()
        }

        // Preset zoom toggles (25%, 50%, 100%, 200%): from fitted they zoom to the last inspected place; while already
        // zoomed in past fit (e.g., right after panning, before the 0.15 s settle delay), they zoom around the current
        // viewport center instead of snapping back to an older place. A preset equal to a large picture's opening fit
        // scale is disabled rather than being a no-op.
        @Test func presetZoomPlacementAndOpeningFitDimming() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "big.jpg") {
                try TestPictures.writeJPEG(
                    width: 4000, height: 3000, color: .blue, to: harness.folder.appending("big.jpg"))
            }
            let viewer = try open(real(harness, "big.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(image.fit == .opening && image.isAtFit)

            // Large picture opened at its fit scale: toggling to that exact scale would do nothing, so it is disabled.
            let openedScale = image.scale
            #expect(!image.canToggleZoom(to: openedScale))
            #expect(image.canToggleZoom(to: 2))

            // Establish a lastPlace in the upper-left corner and let it settle.
            #expect(viewer.runBarCommand(.viewerZoomActual))
            #expect(image.isActualSize)
            image.move(middle: CGPoint(x: 0.2, y: 0.2))
            #expect(
                await waitUntil {
                    guard let last = tab.activePane.viewerLastPlace else { return false }
                    return abs(last.x - 0.2) < 0.05 && abs(last.y - 0.2) < 0.05
                })

            // Back to Fit, then 200% from Fit: zooms to lastPlace (upper-left), not the middle.
            #expect(viewer.runBarCommand(.viewerZoomActual))
            #expect(image.fits)
            #expect(viewer.runBarCommand(.viewerZoom200))
            #expect(abs(image.scale - 2) < 0.001)
            #expect(image.place.middle.x < 0.35 && image.place.middle.y < 0.35, "\(image.place.middle)")

            // Pan to the lower-right and immediately switch to 100% before the 0.15 s settle delay expires: stays
            // centered on the lower-right instead of jumping back to the stale lastPlace.
            image.move(middle: CGPoint(x: 0.8, y: 0.8))
            #expect(viewer.runBarCommand(.viewerZoomActual))
            #expect(image.isActualSize)
            #expect(image.place.middle.x > 0.65 && image.place.middle.y > 0.65, "\(image.place.middle)")
        }

        // An Option + letter shortcut on a Viewer command (⌥Z for 50% zoom by default) runs via synthesized key events
        // in the Viewer, yields to Edit mode text input, and leaves File List typing unaffected.
        @Test func optionLetterShortcutWorksInViewerAndYieldsToTextEditing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "note.txt") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .green, to: harness.folder.appending("a.jpg"))
                try "hello".write(to: harness.folder.appending("note.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "a.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()

            // Synthesized ⌥Z toggles 50% and back to Fit on the picture, including on Dvorak where Z is keyCode 44.
            let optionZ = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "Ω",
                    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
            #expect(tab.viewerPagesKey(optionZ))
            #expect(abs(image.scale - 0.5) < 0.001)
            #expect(tab.viewerPagesKey(optionZ))
            #expect(image.fits)

            let dvorakOptionZ = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "Ω",
                    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 44))
            #expect(tab.viewerPagesKey(dvorakOptionZ))
            #expect(abs(image.scale - 0.5) < 0.001)
            #expect(tab.viewerPagesKey(dvorakOptionZ))
            #expect(image.fits)

            // Switch to a text file in Edit mode: ⌥Z (including a dead-key event) is yielded to the text view.
            tab.activePane.content.select(paths: [DiskPath(real(harness, "note.txt"))])
            #expect(await waitUntil { viewer.isText })
            #expect(viewer.runBarCommand(.viewerEditing))
            #expect(await waitUntil { viewer.isEditing })
            #expect(!tab.viewerPagesKey(optionZ))
            let deadOptionZ = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.option], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "",
                    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
            #expect(!tab.viewerPagesKey(deadOptionZ))

            // Close Viewer: plain D and ⇧D type into the file list's filter rather than triggering face zoom.
            #expect(viewer.runBarCommand(.closeViewer))
            #expect(await waitUntil { tab.activePane.viewer == nil })
            tab.focusPane(tab.activePane)
            let plainD = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "d",
                    charactersIgnoringModifiers: "d", isARepeat: false, keyCode: 2))
            let shiftD = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.shift], timestamp: 0,
                    windowNumber: tab.window?.windowNumber ?? 0, context: nil, characters: "D",
                    charactersIgnoringModifiers: "D", isARepeat: false, keyCode: 2))
            tab.window?.sendEvent(plainD)
            tab.window?.sendEvent(shiftD)
            #expect(tab.activePane.content.listFilter.isActive)
            #expect(tab.activePane.content.listFilter.query == "dD")
        }
    }
}
