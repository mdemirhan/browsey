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
    /// Sync Pictures, focus peaking and the faces: moving pictures shown together as one, the edges marked, and Zoom to Next
    /// Face.
    @MainActor
    @Suite struct PictureSyncAndFacesWindowTests: PictureViewerWindowKit {
        /// A click in the middle of `view`, with ⌥ held where `option` says, as the system sends it.
        /// A double-click in the middle of `view`, ⌥ held where `option`: its two clicks, the second's count 2, as the
        /// mouse makes them.
        private func doubleClick(_ view: ViewerImageView, option: Bool, in tab: MainWindowController) throws {
            let window = try #require(tab.window)
            let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
            let modifiers: NSEvent.ModifierFlags = option ? [.option] : []
            let frameView = try #require(window.contentView?.superview)
            let target = try #require(frameView.hitTest(point))
            #expect(target.isDescendant(of: view), "\(target)")
            for count in 1...2 {
                target.mouseDown(
                    with: try #require(
                        MouseEvents.event(
                            .leftMouseDown, at: point, in: window, clickCount: count, modifiers: modifiers)))
                target.mouseUp(
                    with: try #require(
                        MouseEvents.event(.leftMouseUp, at: point, in: window, clickCount: count, modifiers: modifiers))
                )
            }
        }

        /// A face at `x` across the middle of a picture, its eyes at `x`.
        private func face(at x: CGFloat) -> PictureFace {
            PictureFace(box: CGRect(x: x - 0.03, y: 0.45, width: 0.06, height: 0.08), eyes: CGPoint(x: x, y: 0.5))
        }

        // Sync Pictures, on at first, moves Compare's two as one: a plain drag moves both the same distance, each
        // keeping its own place against the other, and an ⌥-drag moves one alone. L turns it off, moving nothing: a
        // plain drag then moves one, an ⌥-drag both, and Z zooms the candidate, the lead, alone. On again, Z lines them
        // up.
        @Test func syncPicturesMovesComparesTwoAsOne() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                for (index, color) in [TestPictures.Color.red, .green].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 3000, height: 2000, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            #expect(!viewer.pictureCommandApplies(.viewerSyncPictures), "one picture shown")
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && viewer.pictures.candidate.drawn != nil })
            #expect(viewer.pictureCommandApplies(.viewerSyncPictures) && viewer.settings.pictureTools.sync)
            try press("z", 6, in: tab)
            let select = viewer.pictures.main.imageView
            let candidate = viewer.pictures.candidate.imageView
            #expect(select.isActualSize && candidate.isActualSize)
            let before = (select.place.middle, candidate.place.middle)
            #expect(abs(before.0.x - before.1.x) < 0.001)

            // ⌥ moves one alone.
            try drag(candidate, by: NSSize(width: 120, height: 0), option: true, in: tab)
            #expect(abs(select.place.middle.x - before.0.x) < 0.0001, "\(select.place.middle)")
            #expect(candidate.place.middle.x < before.1.x - 0.01, "\(candidate.place.middle)")
            #expect(viewer.pictures.candidate.panel.caption.stringValue == "Candidate: 2.jpg")
            let difference = candidate.place.middle.x - select.place.middle.x

            // A plain drag moves both, the difference kept.
            try drag(select, by: NSSize(width: -80, height: 0), option: false, in: tab)
            #expect(select.place.middle.x > before.0.x + 0.005)
            #expect(abs(candidate.place.middle.x - select.place.middle.x - difference) < 0.002)

            // L turns Sync Pictures off, moving nothing.
            let placed = (select.place.middle, candidate.place.middle)
            try press("l", 37, in: tab)
            #expect(!viewer.settings.pictureTools.sync)
            #expect(select.place.middle == placed.0 && candidate.place.middle == placed.1)
            try drag(select, by: NSSize(width: 60, height: 0), option: false, in: tab)
            #expect(select.place.middle.x < placed.0.x - 0.005 && candidate.place.middle == placed.1)
            let alone = select.place.middle
            try drag(select, by: NSSize(width: 60, height: 0), option: true, in: tab)
            #expect(select.place.middle.x < alone.x - 0.005 && candidate.place.middle.x < placed.1.x - 0.005)
            // Z acts on the lead alone: the candidate fits, the select stays at 100%.
            try press("z", 6, in: tab)
            #expect(candidate.fit != .none && select.isActualSize)

            // On again: Z on the select zooms both to its zoom at the same place of each.
            try press("l", 37, in: tab)
            #expect(viewer.settings.pictureTools.sync && candidate.fit != .none && select.isActualSize)
            try press("z", 6, in: tab)
            #expect(select.fit != .none && candidate.fit != .none)
            try press("z", 6, in: tab)
            #expect(select.isActualSize && candidate.isActualSize)
            #expect(abs(select.place.middle.x - candidate.place.middle.x) < 0.001)
        }

        // With Sync Pictures on, an ⌥-double-click zooms one picture alone; a window made larger then fits the select
        // again as a layout does, which zooms nothing else (only what the person does moves the others); a plain
        // double-click on the select lines both up at 100%, at the same place of each.
        @Test func syncFollowsOnlyWhatThePersonDoes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                for (index, color) in [TestPictures.Color.red, .green].enumerated() {
                    try TestPictures.writeJPEG(
                        width: 3000, height: 2000, color: color, to: harness.folder.appending("\(index + 1).jpg"))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && viewer.pictures.candidate.drawn != nil })
            window.layoutIfNeeded()
            let select = viewer.pictures.main.imageView
            let candidate = viewer.pictures.candidate.imageView
            #expect(select.fit != .none && candidate.fit != .none)

            try doubleClick(candidate, option: true, in: tab)
            #expect(candidate.isActualSize && select.fit != .none)

            var frame = window.frame
            frame.size.width += 200
            window.setFrame(frame, display: false)
            window.layoutIfNeeded()
            #expect(select.fit != .none && candidate.isActualSize)

            try doubleClick(select, option: false, in: tab)
            #expect(select.isActualSize && candidate.isActualSize)
            #expect(abs(select.place.middle.x - candidate.place.middle.x) < 0.001)
            #expect(abs(select.place.middle.y - candidate.place.middle.y) < 0.001)
        }

        // ⌃P marks the edges in focus over the picture, from the picture drawn; a picture of one color has none to
        // mark; ⌃P again takes them away, and the pane keeps the tool on or off.
        @Test func focusPeakingMarksTheEdgesOfThePictureShown() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .grey, blackColumns: 400, to: harness.folder.appending("1.jpg"))
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .grey, to: harness.folder.appending("2.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            #expect(viewer.pictureCommandApplies(.viewerFocusPeaking))
            #expect(viewer.pictures.main.imageView.peaking == nil)
            try press("p", 35, .control, in: tab)
            #expect(viewer.settings.pictureTools.focusPeaking)
            #expect(await waitUntil { viewer.pictures.main.imageView.peaking != nil })
            // The next picture, of one color: nothing marked.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(
                await waitUntil {
                    viewer.path == DiskPath(real(harness, "2.jpg")) && viewer.pictures.main.drawn != nil
                        && !viewer.pictures.main.isUpdatingPeaking
                })
            await drainMainQueue()
            #expect(viewer.pictures.main.imageView.peaking == nil)
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(await waitUntil { viewer.pictures.main.imageView.peaking != nil })
            try press("p", 35, .control, in: tab)
            #expect(!viewer.settings.pictureTools.focusPeaking && viewer.pictures.main.imageView.peaking == nil)
        }

        // A picture left for a file that isn't one: the slot keeps no focus peaking's marks of it.
        @Test func focusPeakingGoesWithThePicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.txt") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .grey, blackColumns: 400, to: harness.folder.appending("1.jpg"))
                try "notes\n".write(to: harness.folder.appending("2.txt"), atomically: true, encoding: .utf8)
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let image = viewer.pictures.main.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try press("p", 35, .control, in: tab)
            #expect(await waitUntil { image.peaking != nil })
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.isText })
            #expect(image.peaking == nil && image.image == nil)
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil && image.peaking != nil })
            try press("p", 35, .control, in: tab)
            #expect(!viewer.settings.pictureTools.focusPeaking)
        }

        // Zoomed past the picture drawn onto a part with nothing sharp in it: the part's marks are none, and the marks
        // of the picture drawn, made smaller, give way all the same, so a soft part isn't marked sharp.
        @Test func focusPeakingOfAPartWithNothingSharpMarksNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "big.jpg") {
                try TestPictures.writeJPEG(
                    width: 8000, height: 5000, color: .grey, blackColumns: 4000, to: harness.folder.appending("big.jpg")
                )
            }
            let viewer = try open(real(harness, "big.jpg"), in: tab)
            let view = viewer.pictures.main.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            try press("p", 35, .control, in: tab)
            #expect(await waitUntil { view.peaking != nil && view.showsPeakingOfPictureDrawn })
            // At 100% on the grey, far from the edge between black and grey.
            view.show(place: (1, CGPoint(x: 0.85, y: 0.5)))
            #expect(await waitUntil(timeout: .seconds(60)) { view.detailPeakingRect != nil })
            #expect(view.detailPeaking == nil && !view.showsPeakingOfPictureDrawn)
            #expect(try #require(view.detailPeakingRect).minX > 4000)
            try press("p", 35, .control, in: tab)
            #expect(view.detailPeakingRect == nil && view.peaking == nil)
        }

        // A picture larger than the screen zoomed to 100%: the part shown is marked at its own pixels, the part on
        // screen and a margin, not the whole picture, and the marks of the picture drawn give way to them.
        @Test func focusPeakingMarksThePartShownAtItsOwnPixels() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "big.jpg") {
                try TestPictures.writeJPEG(
                    width: 8000, height: 5000, color: .grey, blackColumns: 4000, to: harness.folder.appending("big.jpg")
                )
            }
            let viewer = try open(real(harness, "big.jpg"), in: tab)
            let view = viewer.pictures.main.imageView
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            try #require(tab.window).layoutIfNeeded()
            try press("p", 35, .control, in: tab)
            #expect(await waitUntil { view.peaking != nil })
            try press("z", 6, in: tab)
            #expect(await waitUntil(timeout: .seconds(60)) { view.detailPeaking != nil })
            let rect = try #require(view.detailPeakingRect)
            #expect(
                rect.contains(view.visiblePixelRect.integral.insetBy(dx: 1, dy: 1)), "\(rect) \(view.visiblePixelRect)")
            #expect(rect.width < 8000 && rect.height <= 5000)
            // Fitted again, the picture drawn's marks show whole, the part's gone.
            try press("z", 6, in: tab)
            #expect(await waitUntil { view.detailPeaking == nil && view.peaking != nil })
            try press("p", 35, .control, in: tab)
            #expect(view.detailPeaking == nil && view.peaking == nil)
        }

        // ⇧Z on a picture with no face and no subject: a notification says so once Vision has looked, nothing moves, and the walk
        // hasn't begun.
        @Test func zoomToNextFaceWithNoFaceLeavesThePictureFitted() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            #expect(await waitUntil { viewer.pictures.main.drawn != nil })
            #expect(viewer.pictureCommandApplies(.viewerZoomToFace))
            #expect(FaceFinder.faces(in: try #require(viewer.pictures.main.drawn?.image)).isEmpty)
            viewer.pictures.main.subjectFinder = { _ in [] }
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { told == ["No faces or subjects found"] })
            #expect(viewer.pictures.main.imageView.fit != .none && viewer.pictures.faceRank == nil)
        }

        // ⇧Z pressed again while Vision still looks at the picture waits for what it finds rather than looking again;
        // faces found in a picture read again meanwhile (changed on disk) aren't taken for its faces.
        @Test func theFacesAreLookedForOnceAndOnlyForThePictureShown() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let gate = FacesGate()
            let face = PictureFace(box: CGRect(x: 0.6, y: 0.4, width: 0.1, height: 0.1))
            slot.faceFinder = { _ in await gate.look(finding: [face]) }
            // No subject either, where its faces are let go: a beep.
            slot.subjectFinder = { _ in [] }
            for _ in 0..<3 { try press("Z", 6, .shift, in: tab) }
            #expect(await waitUntil { gate.looks == 1 })
            await drainMainQueue()
            #expect(gate.looks == 1)
            gate.open()
            #expect(await waitUntil { viewer.pictures.faceRank == 0 })
            #expect(slot.imageView.place.middle.x > 0.6)

            // Read again as the file changed (a new date), the picture's faces are looked for anew once it is read; read
            // again once more while they are, what that look finds is of the picture as it was, and let go: no face, a
            // beep. (Read again with nothing changed but its sidecar, its faces are kept: below.)
            try press("z", 6, in: tab)
            #expect(slot.imageView.fit != .none && viewer.pictures.faceRank == nil)
            gate.close()
            try FileManager.default.setAttributes(
                [.modificationDate: Date().addingTimeInterval(60)], ofItemAtPath: real(harness, "1.jpg"))
            slot.readAgain()
            #expect(await waitUntil { slot.isReadNow && slot.drawn != nil })
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { gate.looks == 2 })
            slot.readAgain()
            gate.open()
            #expect(await waitUntil { told == ["No faces or subjects found"] })
            #expect(viewer.pictures.faceRank == nil && slot.imageView.fit != .none)
            // That read again ends first: one read again before it ends keeps what it kept (no face), so the faces
            // given below would be dropped and looked for again, as a busy run showed.
            #expect(await waitUntil { slot.isReadNow && slot.drawn != nil })

            // Read again with its file unchanged (a sidecar's stars changed): what was found stays, nothing looked at
            // again.
            let looks = gate.looks
            slot.takeFaces([face])
            slot.readAgain()
            #expect(await waitUntil { slot.isReadNow && slot.drawn != nil })
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { viewer.pictures.faceRank == 0 })
            #expect(gate.looks == looks)
        }

        // Zoomed in, ⇧Z, then Z fitting the picture while Vision still looks at it: the fit stands, the faces found
        // after it don't zoom the picture back in.
        @Test func aFitWhileTheFacesAreLookedForStands() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let gate = FacesGate()
            let face = PictureFace(box: CGRect(x: 0.6, y: 0.4, width: 0.1, height: 0.1))
            slot.faceFinder = { _ in await gate.look(finding: [face]) }
            #expect(viewer.zoom(to: 2))
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { gate.looks == 1 })
            try press("z", 6, in: tab)
            #expect(slot.imageView.fit != .none)
            gate.open()
            #expect(await waitUntil { gate.finished == 1 && !slot.isFindingFaces })
            await drainMainQueue()
            #expect(slot.imageView.fit != .none && viewer.pictures.faceRank == nil)
        }

        // ⇧Z on a picture with no face goes to its subjects, the largest first, round, as it goes round faces, with no
        // outline drawn over the picture: a brief bottom-right notice and the status bar say which; fitted again, both
        // clear.
        @Test func withNoFaceZoomToNextFaceGoesToTheSubjects() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            var fireNoticeTimer: (@MainActor () -> Void)?
            slot.panel.notice.schedule = { _, work in
                fireNoticeTimer = work
                return ToastCenter.Cancel {}
            }
            #expect(await waitUntil { slot.drawn != nil })
            slot.takeFaces([])
            let large = CGRect(x: 0.5, y: 0.4, width: 0.3, height: 0.3)
            let small = CGRect(x: 0.1, y: 0.1, width: 0.1, height: 0.1)
            slot.takeSubjects([large, small])
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { viewer.pictures.faceRank == 0 && slot.imageView.fit == .none })
            #expect(slot.subjectShown == large && !slot.panel.marks.hasMarks)
            #expect(!slot.panel.notice.isHidden && slot.panel.notice.stringValue == "Subject 1 of 2 · no faces")
            #expect(viewer.pictures.walkNote == "Subject 1 of 2 · no faces")
            // ⇧A on a picture with no focus point says so and leaves the walk through the subjects as it was.
            slot.takeFocusAreas([])
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            try press("A", 0, .shift, in: tab)
            #expect(await waitUntil { told == ["No focus point recorded"] })
            #expect(viewer.pictures.faceRank == 0 && slot.subjectShown == large)
            #expect(await waitUntil { viewer.lastStatus?.contains("Subject 1 of 2 · no faces") == true })
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { viewer.pictures.faceRank == 1 && slot.subjectShown == small })
            #expect(slot.panel.notice.stringValue == "Subject 2 of 2 · no faces")
            try press("D", 2, .shift, in: tab)
            #expect(await waitUntil { viewer.pictures.faceRank == 0 && slot.subjectShown == large })
            #expect(slot.panel.notice.stringValue == "Subject 1 of 2 · no faces")
            // After its hold ends, the floating notice hides while the status bar note stays until fitted.
            fireNoticeTimer?()
            #expect(slot.panel.notice.isHidden)
            #expect(viewer.pictures.walkNote == "Subject 1 of 2 · no faces")
            // Pressing ⇧Z again on a single-subject picture brings the floating notice back.
            slot.takeSubjects([large])
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { !slot.panel.notice.isHidden })
            #expect(slot.panel.notice.stringValue == "Subject 1 of 1 · no faces")
            try press("z", 6, in: tab)
            #expect(slot.imageView.fit != .none && slot.subjectShown == nil && slot.panel.notice.isHidden)
            #expect(viewer.pictures.walkNote == nil)
            // A picture with faces walks them, never its subjects, showing "Face 1 of N" in the HUD and status bar.
            slot.takeFaces([PictureFace(box: CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.1))])
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { viewer.pictures.faceRank == 0 && slot.imageView.fit == .none })
            #expect(slot.subjectShown == nil && !slot.panel.notice.isHidden)
            #expect(slot.panel.notice.stringValue == "Face 1 of 1" && viewer.pictures.walkNote == "Face 1 of 1")
            #expect(await waitUntil { viewer.lastStatus?.contains("Face 1 of 1") == true })
        }

        // D (and its alternate ⇧Z) goes round the faces at the zoom the picture has, ⇧D the other way; a picture fitted
        // takes the zoom last chosen in the pane, at first 100%, showing "Face M of N" in the HUD and status bar while
        // zoomed.
        @Test func theFacesGoRoundAtTheZoomChosen() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let pictures = viewer.pictures
            let image = pictures.main.imageView
            let notice = pictures.main.panel.notice
            var fireNoticeTimer: (@MainActor () -> Void)?
            notice.schedule = { _, work in
                fireNoticeTimer = work
                return ToastCenter.Cancel {}
            }
            #expect(await waitUntil { pictures.main.drawn != nil })
            pictures.main.takeFaces([
                PictureFace(box: CGRect(x: 0.1, y: 0.4, width: 0.1, height: 0.1)),
                PictureFace(box: CGRect(x: 0.7, y: 0.4, width: 0.1, height: 0.1)),
            ])
            #expect(viewer.pictureCommandApplies(.viewerZoomToPreviousFace))
            try press("d", 2, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            #expect(abs(image.scale - 1) < 0.001 && image.place.middle.x < 0.5)
            #expect(!notice.isHidden && notice.stringValue == "Face 1 of 2" && pictures.walkNote == "Face 1 of 2")
            #expect(await waitUntil { viewer.lastStatus?.contains("Face 1 of 2") == true })
            #expect(viewer.zoom(to: 2))
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 1 })
            #expect(abs(image.scale - 2) < 0.001 && image.place.middle.x > 0.5)
            #expect(notice.stringValue == "Face 2 of 2" && pictures.walkNote == "Face 2 of 2")
            // After the last, the first again, still at 200%.
            try press("d", 2, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            #expect(abs(image.scale - 2) < 0.001)
            #expect(notice.stringValue == "Face 1 of 2" && pictures.walkNote == "Face 1 of 2")
            // After its hold ends, the HUD hides while the status bar note stays until fitted.
            fireNoticeTimer?()
            #expect(notice.isHidden && pictures.walkNote == "Face 1 of 2")
            // Fitted, then D: at the zoom last chosen in the pane; ⇧D goes back round to the last.
            try press("z", 6, in: tab)
            #expect(image.fit != .none && pictures.faceRank == nil && pictures.walkNote == nil && notice.isHidden)
            try press("d", 2, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            #expect(abs(image.scale - 2) < 0.001)
            #expect(!notice.isHidden && notice.stringValue == "Face 1 of 2")
            try press("D", 2, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 1 })
            #expect(notice.stringValue == "Face 2 of 2" && pictures.walkNote == "Face 2 of 2")
            try press("D", 2, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            #expect(notice.stringValue == "Face 1 of 2" && pictures.walkNote == "Face 1 of 2")
            // Panning away clears the status bar note and floating HUD, while keeping the walk's place so D moves on.
            image.move(middle: CGPoint(x: 0.5, y: 0.5))
            #expect(pictures.walkNote == nil && notice.isHidden)
            #expect(await waitUntil { viewer.lastStatus?.contains("Face") == false })
            try press("d", 2, in: tab)
            #expect(await waitUntil { pictures.faceRank == 1 })
            #expect(!notice.isHidden && notice.stringValue == "Face 2 of 2" && pictures.walkNote == "Face 2 of 2")
        }

        // ⇧Z, then Z fitting the picture again: the walk starts over, and Compare begun after it opens both pictures
        // fitted, the candidate not sent to a face of the rank left from before.
        @Test func aPictureFittedAgainStartsTheFacesOver() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                for name in ["1.jpg", "2.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let pictures = viewer.pictures
            #expect(await waitUntil { pictures.main.drawn != nil })
            pictures.main.takeFaces([PictureFace(box: CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.1))])
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            #expect(pictures.main.imageView.fit == .none)
            try press("z", 6, in: tab)
            #expect(pictures.main.imageView.fit != .none && pictures.faceRank == nil)
            try press("c", 8, in: tab)
            #expect(
                await waitUntil {
                    viewer.isComparing && pictures.candidate.drawn != nil && !pictures.candidate.isFindingFaces
                })
            await drainMainQueue()
            #expect(pictures.candidate.imageView.fit != .none)
        }

        // In Compare each picture takes its own face at the walk's step, round its own faces: a
        // select with one face stays on it while the candidate's three go round, though one is in the select's spot.
        @Test func compareWalksEachPicturesOwnFaces() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                for name in ["1.jpg", "2.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let pictures = viewer.pictures
            #expect(await waitUntil { pictures.main.drawn != nil })
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && pictures.candidate.drawn != nil })
            pictures.main.takeFaces([face(at: 0.5)])
            pictures.candidate.takeFaces([face(at: 0.35), face(at: 0.5), face(at: 0.65)])
            let gap = { pictures.candidate.imageView.place.middle.x - pictures.main.imageView.place.middle.x }
            for (rank, expected) in [(0, -0.15), (0, 0.0), (0, 0.15), (0, -0.15)] {
                try press("d", 2, in: tab)
                #expect(await waitUntil { pictures.faceRank == rank && abs(gap() - expected) < 0.002 }, "\(gap())")
            }
            try press("D", 2, .shift, in: tab)
            #expect(await waitUntil { abs(gap() - 0.15) < 0.002 }, "back: the candidate's last face")
        }

        // In Compare the walk goes on as the candidate steps and through Make Select: the count isn't started over by
        // another candidate, nor by the candidate made the select.
        @Test func compareGoesOnCountingAsTheCandidateSteps() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            // A fourth picture, for Make Select to step on to: from the last, it stops.
            let tab = try await tab(harness, last: "4.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg", "4.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1600, height: 1200, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let pictures = viewer.pictures
            #expect(await waitUntil { pictures.main.drawn != nil })
            let three = [face(at: 0.2), face(at: 0.5), face(at: 0.8)]
            let one = [face(at: 0.35)]
            pictures.main.faceFinder = { _ in three }
            pictures.candidate.faceFinder = { _ in one }
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && pictures.candidate.drawn != nil })
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 0 })
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 1 })
            // Another candidate: the next ⇧Z is the third face, not the first again.
            try arrow(right: true, in: tab)
            #expect(
                await waitUntil {
                    viewer.comparePath == DiskPath(real(harness, "3.jpg")) && pictures.candidate.drawn != nil
                })
            try press("Z", 6, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 2 })
            // The candidate made the select: ⇧D goes back to the second face of the new select, as the count says. Its
            // faces, three, are the file's and go with it to the select.
            pictures.candidate.takeFaces(three)
            try press("s", 1, in: tab)
            #expect(await waitUntil { pictures.main.path == viewer.path && pictures.main.drawn != nil })
            #expect(viewer.isComparing && viewer.path == DiskPath(real(harness, "3.jpg")) && pictures.faceRank == 2)
            try press("D", 2, .shift, in: tab)
            #expect(await waitUntil { pictures.faceRank == 1 })
        }
    }
}

/// Stands in for Vision looking for faces: counts the looks, and holds each until opened.
@MainActor
private final class FacesGate {
    private(set) var looks = 0
    private(set) var finished = 0
    private var isOpen = false
    private var waiting: [CheckedContinuation<Void, Never>] = []

    func look(finding faces: [PictureFace]) async -> [PictureFace] {
        looks += 1
        if !isOpen { await withCheckedContinuation { waiting.append($0) } }
        finished += 1
        return faces
    }

    func open() {
        isOpen = true
        let held = waiting
        waiting = []
        for each in held { each.resume() }
    }

    func close() { isOpen = false }
}
