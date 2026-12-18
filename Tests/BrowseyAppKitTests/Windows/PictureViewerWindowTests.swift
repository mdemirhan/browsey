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
    /// Pictures in the viewer: a RAW's embedded JPEG then the RAW rendered, the files on either side made ahead, Compare,
    /// rotation for viewing, the filmstrip, the menus' dimming, Move to Trash going on to the next file, and the
    /// selection.
    @MainActor
    @Suite struct PictureViewerWindowTests: PictureViewerWindowKit {
        /// A key event for Z, down or up, at `time`.
        private func zKey(_ type: NSEvent.EventType, at time: TimeInterval, in window: NSWindow) throws -> NSEvent {
            try #require(
                NSEvent.keyEvent(
                    with: type, location: .zero, modifierFlags: [], timestamp: time,
                    windowNumber: window.windowNumber, context: nil, characters: "z",
                    charactersIgnoringModifiers: "z", isARepeat: false, keyCode: 6))
        }

        /// The pointer moved to `point` in the window, over the viewer, as its root view is told.
        private func movePointer(to point: NSPoint, over viewer: ViewerController, in window: NSWindow) throws {
            viewer.pictures.pointer = { point }
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .mouseMoved, location: point, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
            viewer.view.mouseMoved(with: event)
        }

        /// A folder of four pictures, the first three of them selected, the first leading.
        private func threeSelected(_ harness: ExplorerHarness) async throws -> (MainWindowController, [String]) {
            let tab = try await tab(harness, last: "4.jpg") {
                for (index, color) in [TestPictures.Color.red, .green, .blue, .grey].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 600, height: 400, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let chosen = ["1.jpg", "2.jpg", "3.jpg"].map { real(harness, $0) }
            tab.activePane.content.select(paths: chosen.map(DiskPath.init))
            tab.activePane.content.selectionChanged(
                ContentSelection(
                    paths: chosen.map(DiskPath.init), anchorPath: DiskPath(chosen[0]), leadPath: DiskPath(chosen[0])))
            return (tab, chosen)
        }

        // A RAW shows its embedded JPEG at once, the badge saying so, then the RAW rendered in its place; J switches
        // between them, and the next file's work is made ahead.
        @Test func aRawShowsItsEmbeddedJPEGThenTheRawRenderedAndJSwitches() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "c.jpg") {
                try TestPictures.writeJPEG(width: 300, height: 200, color: .blue, to: harness.folder.appending("a.jpg"))
                try TestPictures.writeDNG(
                    width: 900, height: 600, raw: .green, embedded: .red, embeddedWidth: 450,
                    to: harness.folder.appending("b.dng"))
                try TestPictures.writeJPEG(width: 300, height: 200, color: .grey, to: harness.folder.appending("c.jpg"))
            }
            let (a, b, c) = (real(harness, "a.jpg"), real(harness, "b.dng"), real(harness, "c.jpg"))
            let viewer = try open(b, in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            // The embedded JPEG first, unless the RAW was rendered already by then.
            let first = slot.badge
            #expect(first == .embedded || first == .raw(.nothing))
            #expect(viewer.imageView.pixelSize == NSSize(width: 900, height: 600))
            #expect(await waitUntil { slot.badge == .raw(.nothing) && !slot.isRendering })
            #expect(isGreen(shownColor(slot)), "\(String(describing: shownColor(slot)))")
            #expect(
                identified("textViewer.badge", in: viewer.view).first.map { ($0 as? NSTextField)?.stringValue }
                    == "RAW")
            // The files on either side are made ahead.
            #expect(await waitUntil { PictureLoader.shared.versions(of: DiskPath(c))?.renderTried == true })
            #expect(await waitUntil { PictureLoader.shared.versions(of: DiskPath(a))?.renderTried == true })

            try press("j", 38, in: tab)
            #expect(slot.badge == .embedded)
            #expect(isRed(shownColor(slot)), "\(String(describing: shownColor(slot)))")
            #expect(menuItem("Embedded JPEG", in: viewer)?.state == .on)
            try press("j", 38, in: tab)
            #expect(await waitUntil { slot.badge == .raw(.nothing) })

            // A picture that isn't a RAW: J doesn't apply, its item is dimmed and the key beeps.
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(c) && slot.drawn != nil })
            #expect(slot.badge == nil)
            #expect(menuItem("Embedded JPEG", in: viewer)?.isEnabled == false)
            #expect(!viewer.runPictureCommand(.viewerRawPreview))
        }

        // RAW Only shows nothing until the RAW is rendered; Embedded JPEG Only never renders it until J asks.
        @Test func theRawSettingSaysWhatARawShows() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "d.dng") {
                try TestPictures.writeDNG(
                    width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300,
                    to: harness.folder.appending("d.dng"))
            }
            let d = real(harness, "d.dng")
            tab.activePane.changeOwnSettings { $0.rawFiles.show = .embeddedOnly }
            let viewer = try open(d, in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && PictureLoader.shared.workCount == 0 })
            await drainMainQueue()
            #expect(slot.badge == .embedded && !slot.isRendering)
            #expect(PictureLoader.shared.versions(of: DiskPath(d))?.renderTried == false)
            #expect(isRed(shownColor(slot)))
            #expect(viewer.runPictureCommand(.viewerRawPreview))
            #expect(await waitUntil { slot.badge == .raw(.nothing) })
            #expect(isGreen(shownColor(slot)))

            PictureLoader.shared.forget(DiskPath(d))
            tab.activePane.changeOwnSettings { $0.rawFiles.show = .rawOnly }
            await tab.closeViewer(in: tab.activePane)
            let again = try open(d, in: tab)
            #expect(await waitUntil { again.pictures.main.drawn != nil })
            #expect(again.pictures.main.badge == .raw(.nothing))
            #expect(PictureLoader.shared.versions(of: DiskPath(d))?.embedded == nil)
        }

        // A RAW macOS can't render shows its embedded JPEG, the badge saying "Embedded JPEG · RAW unsupported"; J is
        // dimmed.
        @Test func aRawMacOSCantRenderShowsItsEmbeddedJPEG() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "e.arw") {
                try TestPictures.writeDNG(
                    width: 600, height: 400, raw: .green, embedded: .red, embeddedWidth: 300, make: "Unknown",
                    to: harness.folder.appending("e.arw"))
            }
            let viewer = try open(real(harness, "e.arw"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.badge == .unsupported }, "\(String(describing: slot.badge))")
            #expect(isRed(shownColor(slot)))
            #expect(
                identified("textViewer.badge", in: viewer.view).first.map { ($0 as? NSTextField)?.stringValue }
                    == "Embedded JPEG · RAW unsupported")
            #expect(!viewer.pictureCommandApplies(.viewerRawPreview))
        }

        // H, E and I turn the histogram, the warnings and the info on and off for the app; they show over a picture
        // and say what it holds.
        @Test func theToolsLettersShowTheHistogramWarningsAndInfo() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "p.jpg") {
                try TestPictures.writeJPEG(
                    width: 400, height: 200, color: .grey, blackColumns: 40, whiteColumns: 80,
                    to: harness.folder.appending("p.jpg"))
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let panel = slot.panel
            #expect(panel.histogram.isHidden && panel.info.isHidden && slot.imageView.marks == nil)
            // The bar shows the tools while a picture shows, each key in its tooltip.
            let histogramButton = try #require(
                identified("textViewer.tool.histogram", in: viewer.view).first as? NSButton)
            #expect(!histogramButton.isHidden && histogramButton.toolTip == "Histogram (H)")

            try press("h", 4, in: tab)
            #expect(tab.preferences.textViewerSettings.pictureTools.histogram)
            #expect(await waitUntil { !panel.histogram.isHidden && panel.histogram.histogram != nil })
            let histogram = try #require(panel.histogram.histogram)
            #expect(abs(histogram.blockedShare - 0.1) < 0.02 && abs(histogram.blownShare - 0.2) < 0.02)
            #expect(panel.histogram.captionText == histogram.clippedText)
            #expect(histogramButton.state == .on)

            try press("e", 14, in: tab)
            #expect(await waitUntil { slot.imageView.marks != nil })
            try press("e", 14, in: tab)
            #expect(await waitUntil { slot.imageView.marks == nil })

            try press("i", 34, in: tab)
            #expect(await waitUntil { !panel.info.isHidden })
            #expect(
                panel.info.shownLines == [
                    "p.jpg", "Canon EOS R5 · RF24-70mm F2.8 L IS USM", "1/250 s · f/8 · ISO 100 · 35 mm",
                    "May 1, 2026, 10:20 AM",
                ])
            try press("i", 34, in: tab)
            #expect(panel.info.isHidden)
            try press("h", 4, in: tab)
            #expect(panel.histogram.isHidden && !tab.preferences.textViewerSettings.pictureTools.histogram)
        }

        // Z: 100% at the middle and back to fit; R and ⇧R turn the picture on screen only.
        @Test func zZoomsTo100AndBackAndRTurnsThePicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "w.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 1000, color: .blue, to: harness.folder.appending("w.jpg"))
            }
            let w = real(harness, "w.jpg")
            let before = try Data(contentsOf: URL(fileURLWithPath: w))
            let viewer = try open(w, in: tab)
            let picture = viewer.imageView
            #expect(await waitUntil { picture.image != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(picture.scale < 1)
            try press("z", 6, in: tab)
            #expect(picture.isActualSize)
            try press("z", 6, in: tab)
            #expect(picture.fits)

            try press("r", 15, in: tab)
            #expect(picture.rotation.quarters == 1)
            #expect(picture.documentView?.frame.size == NSSize(width: 1000, height: 3000))
            #expect(picture.fits)
            try press("R", 15, [.shift], in: tab)
            try press("R", 15, [.shift], in: tab)
            #expect(picture.rotation.quarters == 3)
            // Nothing is written.
            #expect(try Data(contentsOf: URL(fileURLWithPath: w)) == before)
            // ⌥→ moves a picture wider than the pane sideways; → would be the next file.
            try press("r", 15, in: tab)
            #expect(picture.rotation.quarters == 0)
            try press("z", 6, in: tab)
            #expect(picture.isLargerThanPane && !picture.isGliding)
            try arrow(right: true, .option, in: tab)
            #expect(picture.isGliding)
            await drainMainQueue()
            #expect(viewer.path == DiskPath(w))
            // ⌥↓ moves it within as ⌥→ does, whatever its zoom; ⌥ with any arrow is the picture's.
            picture.stopGliding()
            #expect(!picture.isGliding)
            let down = String(try #require(UnicodeScalar(UInt16(NSDownArrowFunctionKey))))
            try press(down, 125, [.option, .function, .numericPad], in: tab)
            #expect(picture.isGliding)
            #expect(viewer.path == DiskPath(w))
        }

        // A picture smaller than the pane opens at 100%, the zoom Z would go to: Z enlarges it to fit the pane instead,
        // and Z again shows it as it opened, at 100%, so Z always changes what shows; the next picture opens fitted, as
        // pictures open, not at a 100% kept from a Z that only took the small one back to its own size.
        @Test func zOnAPictureSmallerThanThePaneEnlargesItToFit() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: harness.folder.appending("a.jpg"))
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .green, to: harness.folder.appending("b.jpg"))
            }
            let viewer = try open(real(harness, "a.jpg"), in: tab)
            let picture = viewer.imageView
            #expect(await waitUntil { picture.image != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(picture.isActualSize && picture.fit == .opening && picture.zoomTarget == 1)
            try press("z", 6, in: tab)
            #expect(picture.fits && picture.scale > 1)
            try press("z", 6, in: tab)
            #expect(picture.isActualSize && picture.fit == .opening)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "b.jpg")) && picture.image != nil })
            #expect(picture.fit == .opening && picture.scale < 1)

            // Z, Z, Z: fitted on this picture, and the next picture opens as pictures open (shrunk to fit, never
            // carrying an enlarged fit).
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "a.jpg")) && picture.image != nil })
            #expect(picture.isActualSize && picture.fit == .opening)
            for _ in 0..<3 { try press("z", 6, in: tab) }
            #expect(picture.fits && picture.scale > 1)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "b.jpg")) && picture.image != nil })
            #expect(picture.fit == .opening && picture.isAtFit && picture.scale < 1)
        }

        // The next picture gets what you chose: a number (carried at that percentage whatever its size), or Fit (the
        // next picture opens as pictures open: large shrunk to fit, small at its real size, never enlarged).
        @Test func nextPictureGetsChosenScaleOrOpensAsPicturesOpen() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "a_small2.jpg") {
                try TestPictures.writeJPEG(
                    width: 3000, height: 2000, color: .blue, to: harness.folder.appending("a_large.jpg"))
                try TestPictures.writeJPEG(
                    width: 300, height: 200, color: .green, to: harness.folder.appending("a_small1.jpg"))
                try TestPictures.writeJPEG(
                    width: 300, height: 200, color: .red, to: harness.folder.appending("a_small2.jpg"))
            }
            let large = real(harness, "a_large.jpg")
            let small1 = real(harness, "a_small1.jpg")
            let small2 = real(harness, "a_small2.jpg")
            let viewer = try open(large, in: tab)
            let picture = viewer.imageView
            #expect(await waitUntil { picture.image != nil })
            try #require(tab.window).layoutIfNeeded()

            // 1. Large photo, back to Fit by every route (⌘9, each preset's second press, ⌃Z, Z), then a small photo:
            //    the small photo opens at its real size (100%, .opening), never enlarged.
            let routes: [(String, () throws -> Void)] = [
                (
                    "Cmd+9",
                    {
                        #expect(viewer.zoom(.actualSize))
                        #expect(viewer.zoom(.fit))
                    }
                ),
                (
                    "25%",
                    {
                        #expect(viewer.runBarCommand(.viewerZoom25))
                        #expect(viewer.runBarCommand(.viewerZoom25))
                    }
                ),
                (
                    "50%",
                    {
                        #expect(viewer.runBarCommand(.viewerZoom50))
                        #expect(viewer.runBarCommand(.viewerZoom50))
                    }
                ),
                (
                    "100% (Ctrl+Z)",
                    {
                        try press("z", 6, .control, in: tab)
                        try press("z", 6, .control, in: tab)
                    }
                ),
                (
                    "200%",
                    {
                        #expect(viewer.runBarCommand(.viewerZoom200))
                        #expect(viewer.runBarCommand(.viewerZoom200))
                    }
                ),
                (
                    "Z",
                    {
                        try press("z", 6, in: tab)
                        try press("z", 6, in: tab)
                    }
                ),
            ]
            for (name, backToFit) in routes {
                if viewer.path != DiskPath(large) {
                    try arrow(right: false, in: tab)
                    #expect(await waitUntil { viewer.path == DiskPath(large) && picture.image != nil })
                }
                try backToFit()
                #expect(picture.fits, "\(name) returns large photo to fit")
                try arrow(right: true, in: tab)
                #expect(await waitUntil { viewer.path == DiskPath(small1) && picture.image != nil })
                #expect(
                    picture.isActualSize && picture.fit == .opening,
                    "\(name): small photo opens at real size, got scale \(picture.scale) fit \(picture.fit)")
            }

            // 2. Small photo enlarged to fit, then another small photo: opens at its real size.
            #expect(viewer.path == DiskPath(small1))
            #expect(viewer.zoom(.fit))
            #expect(picture.fits && picture.scale > 1)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(small2) && picture.image != nil })
            #expect(picture.isActualSize && picture.fit == .opening)

            // 3. Small photo enlarged to a chosen number with ⌘+, then another small photo AND a large photo: both open
            //    at that scale.
            #expect(viewer.zoom(.zoomIn))
            #expect(viewer.zoom(.zoomIn))
            let chosen = picture.scale
            #expect(chosen > 1.5 && picture.fit == .none)
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(small1) && picture.image != nil })
            #expect(abs(picture.scale - chosen) < 0.001 && picture.fit == .none)
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(large) && picture.image != nil })
            #expect(abs(picture.scale - chosen) < 0.001 && picture.fit == .none)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(small1) && picture.image != nil })
            #expect(abs(picture.scale - chosen) < 0.001 && picture.fit == .none)

            // Reset to opening on small1 via Fit -> step to small2 -> step back.
            #expect(viewer.zoom(.fit))
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(small2) && picture.image != nil })
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(small1) && picture.image != nil })
            #expect(picture.isActualSize && picture.fit == .opening)

            // 4. Small photo, ⌃Z enlarges to fit, ⌃Z back to 100%, then a large photo: opens at 100% (chosen number).
            try press("z", 6, .control, in: tab)
            #expect(picture.fits && picture.scale > 1)
            try press("z", 6, .control, in: tab)
            #expect(picture.isActualSize && picture.fit == .none)
            try arrow(right: false, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(large) && picture.image != nil })
            #expect(picture.isActualSize && picture.fit == .none)
        }

        // C: the picture shown stays on the left as the select; ← → step the candidate on the right, the selection the
        // two, the candidate leading; zoom, place and rotation move together; Esc ends it, the candidate alone.
        @Test func compareKeepsTheSelectAndStepsTheCandidate() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                try "notes\n".write(to: harness.folder.appending("0.txt"), atomically: true, encoding: .utf8)
                for (index, color) in [TestPictures.Color.red, .green, .blue, .grey].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let one = real(harness, "1.jpg")
            let viewer = try open(one, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(viewer.pictureCommandApplies(.viewerCompare))
            try press("c", 8, in: tab)
            #expect(viewer.isComparing)
            #expect(viewer.comparePath == DiskPath(real(harness, "2.jpg")))
            // The selection is the select and the candidate, the candidate leading.
            #expect(tab.activePane.content.selection.paths == [DiskPath(one), DiskPath(real(harness, "2.jpg"))])
            #expect(tab.activePane.content.selection.leadPath == DiskPath(real(harness, "2.jpg")))
            let candidate = viewer.pictures.candidate
            #expect(await waitUntil { candidate.drawn != nil })
            #expect(!candidate.panel.isHidden && candidate.panel.caption.stringValue == "Candidate: 2.jpg")
            #expect(viewer.pictures.main.panel.caption.stringValue == "Select: 1.jpg")
            // The bar names the candidate, which the arrows step, with its place among the folder's items.
            func barSays(_ id: String) -> String? {
                (identified("textViewer.\(id)", in: viewer.view).first as? NSTextField)?.stringValue
            }
            #expect(barSays("name") == "2.jpg")
            let items = tab.viewerStrip(of: tab.activePane).items
            let place = try #require(items.firstIndex(of: DiskPath(real(harness, "2.jpg"))))
            #expect(barSays("position") == "\(place + 1) of \(items.count)")

            // → steps the candidate through the pictures, past the text file, and stops at the last; ← back, past the
            // select, stops at the first.
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.comparePath == DiskPath(real(harness, "3.jpg")) })
            try arrow(right: true, in: tab)
            #expect(await waitUntil { viewer.comparePath == DiskPath(real(harness, "4.jpg")) })
            try arrow(right: true, in: tab)
            #expect(viewer.comparePath == DiskPath(real(harness, "4.jpg")))
            try arrow(right: false, in: tab)
            try arrow(right: false, in: tab)
            #expect(
                await waitUntil { viewer.comparePath == DiskPath(real(harness, "2.jpg")) },
                "\(viewer.comparePath ?? "")")
            try arrow(right: false, in: tab)
            #expect(viewer.comparePath == DiskPath(real(harness, "2.jpg")))
            #expect(viewer.path == DiskPath(one))
            #expect(await waitUntil { candidate.drawn != nil })

            // Zoom, place and rotation move together.
            try press("z", 6, in: tab)
            #expect(viewer.imageView.isActualSize && candidate.imageView.isActualSize)
            try press("r", 15, in: tab)
            #expect(candidate.imageView.rotation.quarters == 1)
            // Moved as the navigator moves it, by the person: the candidate goes the same way.
            viewer.imageView.move(middle: CGPoint(x: 0.25, y: 0.75))
            let middle = candidate.imageView.place.middle
            #expect(abs(middle.x - viewer.imageView.place.middle.x) < 0.02)
            #expect(abs(middle.y - viewer.imageView.place.middle.y) < 0.02)

            // Esc ends it, the two still selected, so the Viewer shows the two together, the
            // candidate leading; C compares them again.
            try press("\u{1b}", 53, in: tab)
            #expect(!viewer.isComparing && candidate.panel.isHidden)
            #expect(tab.activePane.content.selection.paths == [DiskPath(one), DiskPath(real(harness, "2.jpg"))])
            #expect(
                await waitUntil {
                    tab.activePane.viewer === viewer && viewer.showsSeveral
                        && viewer.pictures.pathsShown == [one, real(harness, "2.jpg")].map(DiskPath.init)
                })
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && !viewer.showsSeveral })
            try press("c", 8, in: tab)
            #expect(await waitUntil { !viewer.isComparing && viewer.showsSeveral })
        }

        // Stepping Compare's candidate, and beginning Compare, keep the select's turn, zoom and place: the candidate
        // opens as the select shows, and the select doesn't take the new candidate's upright fit.
        @Test func steppingTheCandidateKeepsTheSelectsTurnZoomAndPlace() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                for (index, color) in [TestPictures.Color.red, .green, .blue, .grey].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let (main, candidate) = (viewer.pictures.main, viewer.pictures.candidate)
            #expect(await waitUntil { main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            func candidateShows(_ name: String) async -> Bool {
                await waitUntil {
                    candidate.path == DiskPath(real(harness, name)) && candidate.drawn != nil
                        && candidate.imageView.pixelSize != .zero
                }
            }
            // Turned before Compare begins: the select stays turned, and the candidate opens so.
            try press("r", 15, in: tab)
            #expect(main.imageView.rotation.quarters == 1)
            try press("c", 8, in: tab)
            #expect(await candidateShows("2.jpg"))
            #expect(main.imageView.rotation.quarters == 1, "\(main.imageView.rotation.quarters)")
            #expect(candidate.imageView.rotation.quarters == 1)

            try press("r", 15, in: tab)
            #expect(main.imageView.rotation.quarters == 2 && candidate.imageView.rotation.quarters == 2)
            try arrow(right: true, in: tab)
            #expect(await candidateShows("3.jpg"))
            #expect(main.imageView.rotation.quarters == 2, "\(main.imageView.rotation.quarters)")
            #expect(candidate.imageView.rotation.quarters == 2)

            // Zoomed to 100% and moved: the next candidate opens there, and the select stays.
            try press("z", 6, in: tab)
            #expect(main.imageView.isActualSize)
            main.imageView.show(place: (1, CGPoint(x: 0.3, y: 0.7)))
            let place = main.imageView.place.middle
            try arrow(right: true, in: tab)
            #expect(await candidateShows("4.jpg"))
            #expect(main.imageView.isActualSize, "\(main.imageView.scale)")
            #expect(abs(main.imageView.place.middle.x - place.x) < 0.01)
            #expect(abs(main.imageView.place.middle.y - place.y) < 0.01)
            #expect(candidate.imageView.isActualSize)
            #expect(abs(candidate.imageView.place.middle.x - place.x) < 0.02)
            #expect(abs(candidate.imageView.place.middle.y - place.y) < 0.02)
            #expect(main.imageView.rotation.quarters == 2 && candidate.imageView.rotation.quarters == 2)
        }

        // Compare with two pictures: the candidate is the only other one, so → and ← beep and leave it, rather than
        // show the select on both sides, where the tag keys and Move to Trash would act on the picture kept.
        @Test func compareWithTwoPicturesKeepsTheOnlyCandidate() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "t.txt") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .red, to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: harness.folder.appending("2.jpg"))
                try "notes\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            }
            let (one, two) = (real(harness, "1.jpg"), real(harness, "2.jpg"))
            let viewer = try open(one, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try press("c", 8, in: tab)
            #expect(viewer.comparePath == DiskPath(two))
            for right in [true, false, true] {
                try arrow(right: right, in: tab)
                #expect(viewer.comparePath == DiskPath(two) && viewer.path == DiskPath(one))
                #expect(viewer.targetPath == DiskPath(two))
                #expect(tab.activePane.content.selection.paths == [DiskPath(one), DiskPath(two)])
                #expect(tab.activePane.content.selection.leadPath == DiskPath(two))
            }
        }

        // S makes the candidate the select and the picture after it the candidate, the old select leaving Compare;
        // ⇧S swaps the two. The selection is the two, the candidate leading, and the turn, zoom and place go on as they
        // were. With no picture after the candidate, S stops and nothing moves.
        @Test func makeSelectAndSwapMoveComparesPictures() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                for (index, color) in [TestPictures.Color.red, .green, .blue, .grey].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let name = { (path: String?) in path.map { ($0 as NSString).lastPathComponent } ?? "" }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let (main, candidate) = (viewer.pictures.main, viewer.pictures.candidate)
            #expect(await waitUntil { main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            // Outside Compare they don't apply, and beep.
            #expect(!viewer.pictureCommandApplies(.viewerMakeSelect))
            #expect(!viewer.pictureCommandApplies(.viewerSwapCompare))
            try press("s", 1, in: tab)
            #expect(viewer.path == DiskPath(real(harness, "1.jpg")) && !viewer.isComparing)

            try press("c", 8, in: tab)
            #expect(await waitUntil { candidate.drawn != nil })
            #expect(viewer.pictureCommandApplies(.viewerMakeSelect) && viewer.pictureCommandApplies(.viewerSwapCompare))
            // Turned and zoomed in on a place before the move.
            try press("r", 15, in: tab)
            try press("z", 6, in: tab)
            main.imageView.show(place: (1, CGPoint(x: 0.3, y: 0.6)))
            let place = main.imageView.place.middle

            try press("s", 1, in: tab)
            #expect(viewer.isComparing)
            #expect(name(viewer.path?.string) == "2.jpg" && name(viewer.comparePath?.string) == "3.jpg")
            #expect(
                tab.activePane.content.selection.paths == [
                    DiskPath(real(harness, "2.jpg")), DiskPath(real(harness, "3.jpg")),
                ])
            #expect(tab.activePane.content.selection.leadPath == DiskPath(real(harness, "3.jpg")))
            #expect(await waitUntil { main.drawn != nil && candidate.drawn != nil && main.path == viewer.path })
            #expect(main.panel.caption.stringValue == "Select: 2.jpg")
            #expect(candidate.panel.caption.stringValue == "Candidate: 3.jpg")
            #expect(main.imageView.rotation.quarters == 1 && candidate.imageView.rotation.quarters == 1)
            #expect(main.imageView.isActualSize && candidate.imageView.isActualSize)
            #expect(abs(main.imageView.place.middle.x - place.x) < 0.02, "\(main.imageView.place.middle)")
            #expect(abs(main.imageView.place.middle.y - place.y) < 0.02, "\(main.imageView.place.middle)")
            #expect(abs(candidate.imageView.place.middle.x - place.x) < 0.02)

            // ⇧S: the two change round.
            try press("S", 1, [.shift], in: tab)
            #expect(name(viewer.path?.string) == "3.jpg" && name(viewer.comparePath?.string) == "2.jpg")
            #expect(
                tab.activePane.content.selection.paths == [
                    DiskPath(real(harness, "2.jpg")), DiskPath(real(harness, "3.jpg")),
                ])
            #expect(tab.activePane.content.selection.leadPath == DiskPath(real(harness, "2.jpg")))
            #expect(await waitUntil { main.path == viewer.path && main.drawn != nil && candidate.drawn != nil })
            #expect(main.imageView.rotation.quarters == 1 && candidate.imageView.rotation.quarters == 1)

            // The candidate stepped to the last picture: S stops there, as → does, the two left as they are, and its
            // button and right-click item are dimmed, as Next Item's are at the last file; ⇧S makes the last the
            // select.
            // The bar's button, out of the bar by default and so hidden, takes its state all the same.
            let header = try #require(identified("textViewer.header", in: viewer.view).first)
            let button = try #require(
                header.subviews.first { $0.accessibilityIdentifier() == "textViewer.item.makeSelect" } as? NSButton)
            func makeSelectItem() -> NSMenuItem? {
                let panel = viewer.pictures.candidate.panel
                let point = panel.convert(NSPoint(x: panel.bounds.midX, y: panel.bounds.midY), to: nil)
                return viewer.fileContextMenu(at: point)?.items.first { $0.title == "Make Select" }
            }
            #expect(button.isEnabled && makeSelectItem()?.isEnabled == true)
            try arrow(right: true, in: tab)
            #expect(await waitUntil { name(viewer.comparePath?.string) == "4.jpg" })
            #expect(
                !viewer.pictureCommandApplies(.viewerMakeSelect) && viewer.pictureCommandApplies(.viewerSwapCompare))
            #expect(await waitUntil { !button.isEnabled })
            #expect(makeSelectItem()?.isEnabled == false)
            try press("s", 1, in: tab)
            #expect(
                viewer.isComparing && name(viewer.path?.string) == "3.jpg"
                    && name(viewer.comparePath?.string) == "4.jpg")
            #expect(
                tab.activePane.content.selection.paths == [
                    DiskPath(real(harness, "3.jpg")), DiskPath(real(harness, "4.jpg")),
                ])
            try press("S", 1, [.shift], in: tab)
            #expect(
                viewer.isComparing && name(viewer.path?.string) == "4.jpg"
                    && name(viewer.comparePath?.string) == "3.jpg")
            // After the candidate only the select: still nowhere to go. ← to the picture before, and it can again.
            #expect(await waitUntil { !button.isEnabled })
            try arrow(right: false, in: tab)
            #expect(await waitUntil { name(viewer.comparePath?.string) == "2.jpg" })
            #expect(await waitUntil { button.isEnabled })
            #expect(viewer.pictureCommandApplies(.viewerMakeSelect))

            // No file is a step of Back: the history is the folder's.
            #expect(tab.activePane.navigationHistory.current.map { samePath($0, real(harness, "4.jpg")) } != true)
        }

        // A link made the select by S: its original, found as the file is read, goes on as the select, Compare kept.
        @Test func makeSelectOnALinkKeepsCompare() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                let originals = harness.folder.url.appendingPathComponent("Originals")
                try FileManager.default.createDirectory(at: originals, withIntermediateDirectories: true)
                for (index, name) in ["1.jpg", "2.jpg", "Originals/o.jpg", "4.jpg"].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 800, height: 600, color: [TestPictures.Color.red, .green, .blue, .grey][index],
                        to: harness.folder.appending(name))
                }
                try FileManager.default.createSymbolicLink(
                    atPath: harness.folder.appending("3.jpg").path,
                    withDestinationPath: originals.appendingPathComponent("o.jpg").path)
            }
            let name = { (path: String?) in path.map { ($0 as NSString).lastPathComponent } ?? "" }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let (main, candidate) = (viewer.pictures.main, viewer.pictures.candidate)
            #expect(await waitUntil { main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            try press("c", 8, in: tab)
            #expect(await waitUntil { candidate.drawn != nil })
            try press("s", 1, in: tab)
            #expect(await waitUntil { name(viewer.comparePath?.string) == "3.jpg" && candidate.drawn != nil })
            try press("s", 1, in: tab)
            #expect(await waitUntil { name(main.path?.string) == "o.jpg" && main.drawn != nil })
            #expect(viewer.isComparing && name(viewer.comparePath?.string) == "4.jpg")
        }

        // With Sync Pictures off the keys act on the lead, Compare's candidate: Z, and Zoom In, Actual Size and Zoom to
        // Fit too, the select left as it is. The next candidate keeps the zoom of the one before, as a step alone does;
        // Compare begun over a select zoomed in opens the candidate fitted, as a file opens alone.
        @Test func withSyncOffCompareZoomsAndOpensTheCandidateAlone() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "3.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 3000, height: 2000, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let (main, candidate) = (viewer.pictures.main, viewer.pictures.candidate)
            #expect(await waitUntil { main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && candidate.drawn != nil })
            try press("l", 37, in: tab)
            #expect(!viewer.settings.pictureTools.sync)
            #expect(viewer.zoom(.actualSize))
            #expect(candidate.imageView.isActualSize && main.imageView.fit != .none)
            #expect(viewer.zoom(.fit))
            #expect(candidate.imageView.fit != .none && main.imageView.fit != .none)
            #expect(viewer.zoom(.zoomIn))
            #expect(candidate.imageView.fit == .none && main.imageView.fit != .none)
            #expect(viewer.zoom(.actualSize) && candidate.imageView.isActualSize)
            // The next candidate at the zoom of the one before, stepped to before it was drawn too; the select still
            // fitted.
            try arrow(right: true, in: tab)
            #expect(
                await waitUntil { viewer.comparePath == DiskPath(real(harness, "3.jpg")) && candidate.drawn != nil })
            #expect(candidate.imageView.isActualSize && main.imageView.fit != .none)
            try arrow(right: false, in: tab)
            try arrow(right: true, in: tab)
            #expect(
                await waitUntil { viewer.comparePath == DiskPath(real(harness, "3.jpg")) && candidate.drawn != nil })
            #expect(candidate.imageView.isActualSize, "the zoom kept through a step made before the picture came")

            // The select alone, zoomed in; Compare begun opens the candidate fitted.
            try press("c", 8, in: tab)
            #expect(await waitUntil { !viewer.isComparing })
            tab.activePane.content.select(paths: [DiskPath(real(harness, "1.jpg"))])
            #expect(
                await waitUntil {
                    !viewer.showsSeveral && main.drawn != nil && main.path == DiskPath(real(harness, "1.jpg"))
                })
            try press("z", 6, in: tab)
            #expect(main.imageView.isActualSize)
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && candidate.drawn != nil })
            #expect(candidate.imageView.fit != .none && main.imageView.isActualSize)
            try press("l", 37, in: tab)
        }

        // Compare ended, the two still selected show together, each fitted to its place, and the status bar's zoom says
        // the lead's new scale, not the one it had in Compare; the lead alone again fits the whole viewer, and the zoom
        // said follows again.
        @Test func theZoomSaidFollowsAPictureFittedAgainAfterCompare() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                for name in ["1.jpg", "2.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 4000, height: 3000, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && viewer.pictures.candidate.drawn != nil })
            window.layoutIfNeeded()
            let half = viewer.imageView.scale
            try press("\u{1b}", 53, in: tab)
            #expect(!viewer.isComparing)
            let lead = try #require(
                await waitUntil { viewer.showsSeveral && viewer.pictures.leadSlot?.drawn != nil }
                    ? viewer.pictures.leadSlot : nil)
            window.layoutIfNeeded()
            let together = "\(Int((lead.imageView.scale * 100).rounded()))%"
            #expect(await waitUntil { viewer.lastStatus?.contains(together) == true }, "\(viewer.lastStatus ?? "")")

            // The lead alone fits the whole viewer: larger than either half was.
            tab.activePane.content.select(paths: [DiskPath(real(harness, "2.jpg"))])
            #expect(await waitUntil { !viewer.showsSeveral && viewer.pictures.main.drawn != nil })
            window.layoutIfNeeded()
            #expect(viewer.imageView.scale > half * 1.2)
            let alone = "\(Int((viewer.imageView.scale * 100).rounded()))%"
            #expect(await waitUntil { viewer.lastStatus?.contains(alone) == true }, "\(viewer.lastStatus ?? "")")
        }

        // With two pictures, Make Select has no other to step to: it stops, Compare kept. Swap changes the two round.
        @Test func makeSelectWithTwoPicturesStops() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .red, to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: harness.folder.appending("2.jpg"))
            }
            let (one, two) = (real(harness, "1.jpg"), real(harness, "2.jpg"))
            let viewer = try open(one, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try press("c", 8, in: tab)
            try press("S", 1, [.shift], in: tab)
            #expect(viewer.isComparing && viewer.path == DiskPath(two) && viewer.comparePath == DiskPath(one))
            try press("s", 1, in: tab)
            #expect(viewer.isComparing && viewer.path == DiskPath(two) && viewer.comparePath == DiskPath(one))
            #expect(tab.activePane.content.selection.paths == [DiskPath(one), DiskPath(two)])
        }

        // A right-click in Compare has Make Select on the candidate and Swap on either picture, with their keys.
        @Test func compareRightClickHasMakeSelectAndSwap() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "3.jpg") {
                for (index, color) in [TestPictures.Color.red, .green, .blue].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 400, height: 300, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try press("c", 8, in: tab)
            try #require(tab.window).layoutIfNeeded()
            func titles(over panel: NSView) -> [NSMenuItem] {
                let point = panel.convert(NSPoint(x: panel.bounds.midX, y: panel.bounds.midY), to: nil)
                return viewer.fileContextMenu(at: point)?.items.filter { !$0.isSeparatorItem } ?? []
            }
            let overCandidate = titles(over: viewer.pictures.candidate.panel)
            let make = try #require(overCandidate.first { $0.title == "Make Select" })
            #expect(make.keyEquivalent == "s" && make.keyEquivalentModifierMask == [])
            let swap = try #require(overCandidate.first { $0.title == "Swap Select and Candidate" })
            #expect(swap.keyEquivalent.lowercased() == "s" && swap.keyEquivalentModifierMask.contains(.shift))
            // Above the file's own items.
            let titlesOnly = overCandidate.map(\.title)
            if let firstFileItem = titlesOnly.firstIndex(of: "Open With") ?? titlesOnly.firstIndex(of: "Open") {
                #expect(try #require(titlesOnly.firstIndex(of: "Make Select")) < firstFileItem)
            }
            let overSelect = titles(over: viewer.pictures.main.panel).map(\.title)
            #expect(!overSelect.contains("Make Select") && overSelect.contains("Swap Select and Candidate"))
            // Chosen, Make Select acts as S does.
            let item = try #require(overCandidate.first { $0.title == "Make Select" })
            _ = item.target?.perform(item.action)
            #expect(
                viewer.path == DiskPath(real(harness, "2.jpg"))
                    && viewer.comparePath == DiskPath(real(harness, "3.jpg")))
            // Outside Compare the right-click has neither.
            try press("\u{1b}", 53, in: tab)
            let outside = titles(over: viewer.pictures.main.panel).map(\.title)
            #expect(!outside.contains("Make Select") && !outside.contains("Swap Select and Candidate"))
        }

        // Over Neutral Gray and Black the viewer's bar, its filmstrip and find bar, and the pane's status bar take the
        // dark look, so a picture isn't framed by light bars; over Window, and for text, the theme's. In full screen a
        // picture has them dark whatever the background.
        @Test func theBarsAreDarkOverGreyAndBlack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "t.txt") {
                try TestPictures.writeJPEG(width: 400, height: 300, color: .blue, to: harness.folder.appending("p.jpg"))
                try "abc\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            }
            let pane = tab.activePane
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let status = pane.content.contentShell.pathBarRow
            func dark() -> Bool {
                viewer.filmstrip.appearance?.name == .darkAqua && viewer.findBar.appearance?.name == .darkAqua
                    && status.appearance?.name == .darkAqua
            }
            func theThemes() -> Bool {
                viewer.filmstrip.appearance == nil && viewer.findBar.appearance == nil && status.appearance == nil
            }
            #expect(!viewer.chromeIsDark && theThemes())
            viewer.pictureBackground = .black
            #expect(viewer.chromeIsDark && dark())
            viewer.pictureBackground = .neutralGrey
            #expect(dark())
            // Text keeps the theme's look, whatever the background; a picture again has them dark. Each selected, as the
            // Viewer view shows a file: shown behind the selection's back, the folder read again (the files just
            // written, heard of late) would show the selection again.
            pane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(await waitUntil { viewer.isText })
            #expect(!viewer.chromeIsDark && theThemes())
            pane.content.select(paths: [DiskPath(real(harness, "p.jpg"))])
            #expect(await waitUntil { viewer.chromeIsDark && dark() })
            viewer.pictureBackground = .window
            #expect(theThemes())
            // In full screen, dark over Window too.
            viewer.isInFullScreen = { _ in true }
            viewer.updateChromeLook()
            #expect(dark())
            viewer.isInFullScreen = { _ in false }
            viewer.updateChromeLook()
            #expect(theThemes())
            // Closed over Black: the status bar has the theme's look back.
            viewer.pictureBackground = .black
            #expect(dark())
            #expect(await tab.closeViewer(in: pane))
            #expect(status.appearance == nil)
        }

        // Z has no hold: a press held past the key's repeat delay toggles as a tap does, and stays. A click zooms at the
        // point clicked; where the picture rests zoomed is the place Z then zooms to, which the pane keeps, the next
        // picture too; Compare's candidate follows the select there.
        @Test func zZoomsWhereThePaneLastZoomedAndHasNoHold() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "q.jpg") {
                for name in ["p.jpg", "q.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 3000, height: 2000, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "p.jpg"), in: tab)
            let image = viewer.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            // A long press: zoomed, and it stays.
            window.sendEvent(try zKey(.keyDown, at: 100, in: window))
            tab.viewerKeyUp(try zKey(.keyUp, at: 100 + NSEvent.keyRepeatDelay + 0.3, in: window))
            #expect(image.isActualSize && abs(image.place.middle.x - 0.5) < 0.02)
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            // A click at the left zooms nothing; a double-click there zooms there, and once it rests, the pane keeps
            // the place.
            let canvas = try #require(image.documentView)
            let left = try onPicture(image, x: 0.2)
            func mouse(_ type: NSEvent.EventType, count: Int) throws -> NSEvent {
                try #require(
                    NSEvent.mouseEvent(
                        with: type, location: left, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: count, pressure: 1)
                )
            }
            canvas.mouseDown(with: try mouse(.leftMouseDown, count: 1))
            canvas.mouseUp(with: try mouse(.leftMouseUp, count: 1))
            #expect(image.fit != .none)
            canvas.mouseDown(with: try mouse(.leftMouseDown, count: 2))
            canvas.mouseUp(with: try mouse(.leftMouseUp, count: 2))
            #expect(image.isActualSize && image.place.middle.x < 0.4)
            #expect(await waitUntil { (tab.activePane.viewerLastPlace?.x ?? 1) < 0.4 })
            // Z fits, and Z zooms at that place again.
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            try press("z", 6, in: tab)
            #expect(image.isActualSize && image.place.middle.x < 0.4)
            // ⌃Z too, after a fit.
            try press("z", 6, in: tab)
            try press("z", 6, .control, in: tab)
            #expect(image.isActualSize && image.place.middle.x < 0.4)
            try press("z", 6, .control, in: tab)
            #expect(image.fit != .none)
            // Compare: the select leads at the place, the candidate linked.
            try press("c", 8, in: tab)
            let pictures = viewer.pictures
            #expect(await waitUntil { viewer.isComparing && pictures.candidate.drawn != nil })
            try press("z", 6, in: tab)
            #expect(pictures.main.imageView.isActualSize && pictures.main.imageView.place.middle.x < 0.4)
            #expect(pictures.candidate.imageView.isActualSize && pictures.candidate.imageView.place.middle.x < 0.4)
        }

        // In the Viewer view the commands act on the selection, as in any view: Copy Path copies the three selected
        // while the second shows, and Share… shares them. The List's columns are dimmed in the other views.
        @Test func inTheViewerTheCommandsActOnTheSelection() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, chosen) = try await threeSelected(harness)
            tab.perform(.viewAsIcons)
            #expect(!tab.canPerform(.showSizeColumn))
            tab.perform(.viewAsDetails)
            #expect(tab.canPerform(.showSizeColumn))
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(!tab.canPerform(.showSizeColumn))
            #expect(await waitUntil { viewer.path == DiskPath(chosen[0]) && viewer.shownBodyIsPicture })
            #expect(tab.runPaletteKeyCommand(.nextViewerFile))
            #expect(await waitUntil { viewer.path == DiskPath(chosen[1]) })
            #expect(tab.activePane.content.selection.paths == chosen.map(DiskPath.init))
            for command in [
                AppCommand.copyPath, .renameSelection, .duplicateSelection, .editTags, .shareSelection, .showInFinder,
            ] {
                #expect(tab.canPerform(command), "\(command)")
            }
            // As the list's: Open in Other Pane takes one item, Add to Favorites a folder. Reveal in Folder shows the
            // selection in the view the pane was in before.
            #expect(!tab.canPerform(.openSelectionInOtherPane) && tab.canPerform(.revealInFolder))
            #expect(!tab.canPerform(.toggleFavorite))
            #expect(tab.selectedPaths == chosen.map(DiskPath.init))
            tab.perform(.copyPath)
            #expect(harness.pasteboard.string(forType: .string) == chosen.joined(separator: "\n"))
            var shared: [[String]] = []
            tab.showSharePicker = { paths, _, _ in shared.append(paths.map(\.string)) }
            tab.perform(.shareSelection)
            tab.shareSelection(from: try #require(tab.window?.contentView))
            #expect(shared == [chosen, chosen])
        }

        // ⌃⌘Y, View ▸ Compare, from the list, does what Space and then C do: two pictures selected open in Compare in
        // the Viewer view, the first the select and the second the candidate. In the Viewer it is the viewer's C, and
        // ends Compare, the candidate alone. One picture selected is compared with the next in the
        // folder, the last with the one before it.
        @Test func compareFromTheListOpensTheSelectedPicturesInCompare() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, chosen) = try await threeSelected(harness)
            tab.activePane.content.select(paths: [DiskPath(chosen[0]), DiskPath(chosen[2])])
            #expect(tab.canPerform(.compare))
            tab.perform(.compare)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.isComparing })
            #expect(viewer.path == DiskPath(chosen[0]) && viewer.comparePath == DiskPath(chosen[2]))
            #expect(tab.shownViewMode == .viewer)
            // The candidate renamed (F2 takes it): Compare goes on with it under its new name.
            let renamed = real(harness, "3.jpg").replacingOccurrences(of: "/3.jpg", with: "/3 kept.jpg")
            try FileManager.default.moveItem(atPath: chosen[2], toPath: renamed)
            tab.viewersFollow([PathMove(from: DiskPath(chosen[2]), to: DiskPath(renamed))])
            #expect(viewer.isComparing && viewer.comparePath == DiskPath(renamed))
            #expect(viewer.pictures.candidate.label.name == "3 kept.jpg")
            try FileManager.default.moveItem(atPath: renamed, toPath: chosen[2])
            tab.viewersFollow([PathMove(from: DiskPath(renamed), to: DiskPath(chosen[2]))])
            #expect(tab.canPerform(.compare))
            tab.perform(.compare)
            #expect(
                await waitUntil { !viewer.isComparing && viewer.path == DiskPath(chosen[2]) }, "the candidate alone")
            _ = await tab.closeViewer(in: tab.activePane)
            #expect(tab.activePane.viewer == nil)

            tab.activePane.content.select(paths: [DiskPath(chosen[1])])
            tab.perform(.compare)
            let one = try #require(tab.activePane.viewer)
            #expect(await waitUntil { one.isComparing })
            #expect(one.path == DiskPath(chosen[1]) && one.comparePath == DiskPath(chosen[2]))
            _ = await tab.closeViewer(in: tab.activePane)

            let last = real(harness, "4.jpg")
            tab.activePane.content.select(paths: [DiskPath(last)])
            tab.perform(.compare)
            let fromLast = try #require(tab.activePane.viewer)
            #expect(await waitUntil { fromLast.isComparing })
            #expect(fromLast.path == DiskPath(last) && fromLast.comparePath == DiskPath(chosen[2]))
            _ = await tab.closeViewer(in: tab.activePane)

            tab.activePane.content.select(paths: [])
            #expect(!tab.canPerform(.compare))

            // Two shown together in the Viewer: Compare of them, the lead the select, the other the candidate; ended,
            // the two show together again.
            tab.activePane.content.select(paths: [DiskPath(chosen[0]), DiskPath(chosen[1])])
            #expect(tab.viewFile())
            let two = try #require(tab.activePane.viewer)
            #expect(await waitUntil { two.showsSeveral && two.pictures.severalPictures.count == 2 })
            #expect(tab.canPerform(.compare))
            tab.perform(.compare)
            // The lead, the last selected, is the select.
            #expect(await waitUntil { two.isComparing })
            #expect(two.path == DiskPath(chosen[1]) && two.comparePath == DiskPath(chosen[0]))
            tab.perform(.compare)
            #expect(await waitUntil { !two.isComparing && two.showsSeveral })
        }

        // Changing Use actual screen pixels for zoom in Preferences updates an open viewer (and Compare and several
        // shown) at once, and a newly opened viewer starts with it.
        @Test func viewerZoomPhysicalPixelsPreferenceUpdatesOpenAndNewViewers() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "b.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("a.jpg"))
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .green, to: harness.folder.appending("b.jpg"))
            }
            let a = real(harness, "a.jpg")
            let viewer = try open(a, in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            slot.imageView.backingScaleOverride = 2
            slot.imageView.actualSize()
            #expect(!slot.imageView.zoomUsesPhysicalPixels)
            #expect(abs(slot.imageView.magnification - 1) < 0.001)

            // Turning on physical pixels updates the open viewer immediately at 100%.
            tab.updatePreferences { $0.viewerZoomPhysicalPixels = true }
            #expect(slot.imageView.zoomUsesPhysicalPixels)
            #expect(viewer.pictures.candidate.imageView.zoomUsesPhysicalPixels)
            #expect(abs(slot.imageView.scale - 1) < 0.001)
            #expect(abs(slot.imageView.magnification - 0.5) < 0.001)

            // Closing and reopening starts with the chosen preference.
            _ = await tab.closeViewer(in: tab.activePane)
            let reopened = try open(a, in: tab)
            #expect(reopened.pictures.zoomUsesPhysicalPixels)
            #expect(reopened.pictures.main.imageView.zoomUsesPhysicalPixels)
        }
    }
}
