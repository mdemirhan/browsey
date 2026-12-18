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
    /// The focus point the camera used, and the scores worked out for the picture shown.
    @MainActor
    @Suite struct PictureFocusAndScoresWindowTests: PictureViewerWindowKit {
        /// A JPEG where its camera says it focused: EXIF's subject area, a box of 160 by 120 pixels around `middle`.
        private func writeFocused(_ url: URL, middle: (Int, Int)?) throws {
            var exif = TestPictures.Exif()
            exif.subjectArea = middle.map { [$0.0, $0.1, 160, 120] }
            try TestPictures.writeJPEG(width: 1600, height: 1200, color: .blue, exif: exif, to: url)
        }

        private func near(_ one: CGRect?, _ other: CGRect) -> Bool {
            guard let one else { return false }
            return [one.minX - other.minX, one.minY - other.minY, one.width - other.width, one.height - other.height]
                .allSatisfy { abs($0) < 0.001 }
        }

        // A turns the focus point on: the area the file records is marked over the picture, and the next picture's
        // too; a picture whose file records none has nothing marked and the status bar says so; A again turns it off,
        // and the pane keeps it as its other tools.
        @Test func theFocusPointIsMarkedWhereTheCameraFocused() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "3.jpg") {
                try writeFocused(harness.folder.appending("1.jpg"), middle: (400, 300))
                try writeFocused(harness.folder.appending("2.jpg"), middle: (1200, 900))
                try writeFocused(harness.folder.appending("3.jpg"), middle: nil)
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            #expect(viewer.pictureCommandApplies(.viewerFocusPoint))
            // Off at first: nothing read, nothing marked.
            #expect(slot.panel.marks.focus.isEmpty && slot.focusAreas == nil)
            try press("a", 0, in: tab)
            #expect(viewer.settings.pictureTools.focusPoint)
            #expect(
                await waitUntil { near(slot.panel.marks.focus.first, CGRect(x: 0.2, y: 0.2, width: 0.1, height: 0.1)) })
            #expect(viewer.pictures.focusNote == nil)
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil })
            #expect(
                await waitUntil { near(slot.panel.marks.focus.first, CGRect(x: 0.7, y: 0.7, width: 0.1, height: 0.1)) })
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "3.jpg")) && slot.focusAreas == [] })
            #expect(slot.panel.marks.focus.isEmpty && viewer.pictures.focusNote == "No focus point recorded")
            #expect(await waitUntil { viewer.lastStatus?.contains("No focus point recorded") == true })
            // A camera whose files the reader doesn't know (a Nikon, a Canon CR3): its point isn't read, not "none".
            slot.takeFocusAreas([], knowsCamera: false)
            #expect(viewer.pictures.focusNote == "Focus point not read for this camera")
            try press("a", 0, in: tab)
            #expect(!viewer.settings.pictureTools.focusPoint && viewer.pictures.focusNote == nil)
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil })
            await drainMainQueue()
            #expect(!slot.isFindingFocus && slot.panel.marks.focus.isEmpty && slot.focusAreas == nil)
        }

        // ⇧A zooms to where the camera focused, as ⇧Z zooms to a face: at the zoom last chosen in the pane, 100% at
        // first, as Z zooms; zoomed in already, at that zoom. No focus point: a beep, and the picture stays fitted.
        @Test func zoomToFocusPointGoesThereAtTheZoomZUses() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "2.jpg") {
                try writeFocused(harness.folder.appending("1.jpg"), middle: (1000, 700))
                try writeFocused(harness.folder.appending("2.jpg"), middle: nil)
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let image = slot.imageView
            #expect(await waitUntil { slot.drawn != nil })
            try press("A", 0, .shift, in: tab)
            #expect(await waitUntil { image.fit == .none && viewer.pictures.faceRank == 0 })
            #expect(image.isActualSize)
            #expect(image.place.middle.x > 0.55 && image.place.middle.y > 0.5)
            // A zoom chosen: ⇧A from fitted takes it, as Z does.
            #expect(viewer.zoom(to: 2))
            try press("z", 6, in: tab)
            #expect(image.fit != .none)
            try press("A", 0, .shift, in: tab)
            #expect(await waitUntil { image.fit == .none && abs(image.scale - 2) < 0.001 })
            // Zoomed in already, at that zoom.
            #expect(viewer.zoom(to: 3))
            try press("A", 0, .shift, in: tab)
            await drainMainQueue()
            #expect(!slot.isFindingFocus && abs(image.scale - 3) < 0.001)
            // No focus point recorded: a notification says so, and the picture stays as it opened, at the zoom the one
            // before had.
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "2.jpg")) && slot.drawn != nil })
            let before = image.place
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            try press("A", 0, .shift, in: tab)
            #expect(await waitUntil { told == [PictureSlot.noFocusPoint(knowsCamera: slot.focusKnowsCamera)] })
            #expect(viewer.pictures.faceRank == nil && image.place.scale == before.scale)
            #expect(image.place.middle == before.middle)
        }

        // ⇧A on a file from a camera whose focus point isn't read (a Nikon): the notification says that, not that the
        // file records none, as the status bar does.
        @Test func zoomToFocusPointOnACameraNotReadSaysSo() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                var exif = TestPictures.Exif()
                exif.make = "NIKON CORPORATION"
                exif.model = "NIKON Z 8"
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .blue, exif: exif, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            try press("A", 0, .shift, in: tab)
            #expect(await waitUntil { told == ["Focus point not read for this camera"] })
            #expect(viewer.pictures.faceRank == nil && slot.imageView.fit != .none)
        }

        // ⇧A pressed before the picture is drawn (just stepped to) doesn't beep: it goes to the focus point once the
        // picture shows, the presses made meanwhile adding up as steps.
        @Test func zoomToFocusPointPressedBeforeThePictureIsDrawnGoesThereOnceItIs() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try writeFocused(harness.folder.appending("1.jpg"), middle: (1000, 700))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            let image = slot.imageView
            var told: [String] = []
            viewer.pictures.tellNothingToZoomTo = { told.append($0) }
            #expect(slot.drawn == nil)
            viewer.pictures.zoomToSpot(.focus, by: 1)
            #expect(await waitUntil { slot.drawn != nil && image.fit == .none && viewer.pictures.faceRank == 0 })
            #expect(image.place.middle.x > 0.55 && image.place.middle.y > 0.5)
            #expect(told.isEmpty)
        }

        // The marks are placed on the picture as it is drawn: turned with it, so the area at the picture's top left is
        // at its top right once turned right.
        @Test func theFocusPointTurnsWithThePicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try writeFocused(harness.folder.appending("1.jpg"), middle: (160, 120))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil })
            let share = CGRect(x: 0.05, y: 0.05, width: 0.1, height: 0.1)
            let frame = slot.imageView.pictureFrame
            let upright = slot.imageView.rect(ofUprightShare: share)
            #expect(abs(upright.minX - frame.minX - frame.width * 0.05) < 1)
            try press("r", 15, in: tab)
            #expect(await waitUntil { slot.imageView.rotation.quarters == 1 })
            let turned = slot.imageView.rect(ofUprightShare: share)
            let turnedFrame = slot.imageView.pictureFrame
            #expect(
                turned.maxX > turnedFrame.midX && abs(turnedFrame.maxX - turned.maxX - turnedFrame.width * 0.05) < 1)
        }

        // Q turns Scores on: "Scoring…" while the picture is scored, then its panel and its faces' boxes, worked out
        // once for the file however often Scores is turned off and on; off, nothing shows and nothing is worked out.
        // (Vision's own scoring is `PictureScorerTests`'.)
        @Test func scoresAreWorkedOutOnceForThePictureShown() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1600, height: 1200, color: .grey, blackColumns: 400, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.isReadNow })
            #expect(viewer.pictureCommandApplies(.viewerScores) && slot.panel.scores.isHidden)
            let calls = ScorerCalls()
            slot.scorer = { url, _, image, _ in
                await calls.add(url.lastPathComponent)
                // The picture drawn is what is scored.
                return PictureScores(sharpness: image.width > 0 ? 64 : 0, quality: 70, faces: [])
            }
            try press("q", 12, in: tab)
            #expect(viewer.settings.pictureTools.scores)
            #expect(!slot.panel.scores.isHidden && slot.panel.scores.scores == nil)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil })
            let scores = try #require(slot.scores)
            #expect(scores.faces.isEmpty && scores.sharpness == 64 && slot.panel.scores.scores == scores)
            #expect(await calls.names == ["1.jpg"])
            try press("q", 12, in: tab)
            #expect(slot.panel.scores.isHidden && slot.panel.marks.faces.isEmpty)
            try press("q", 12, in: tab)
            #expect(!slot.panel.scores.isHidden && slot.panel.scores.scores == scores)
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(await calls.names == ["1.jpg"])
            // The faces Scores found are boxed over the picture, an eye closed or not.
            let face = ScoredFace(box: CGRect(x: 0.4, y: 0.3, width: 0.1, height: 0.12), quality: 66, eyesClosed: true)
            slot.takeScores(PictureScores(sharpness: 40, quality: 50, faces: [face]))
            #expect(slot.panel.marks.faces == [face] && slot.panel.scores.scores?.eyesClosed == 1)
        }

        // A step through pictures with Scores on scores only the one stopped on, not those passed before the rest;
        // each scored keeps its scores while it shows, and is scored again once shown again after another.
        @Test func aQuickStepScoresOnlyThePictureStoppedOn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg", "4.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1200, height: 800, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.isReadNow })
            let calls = ScorerCalls()
            slot.scorer = { url, _, _, _ in
                await calls.add(url.lastPathComponent)
                return PictureScores(sharpness: 70, quality: 60, faces: [])
            }
            try press("q", 12, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil })
            for _ in 0..<3 { try press(arrow(NSRightArrowFunctionKey), 124, in: tab) }
            #expect(
                await waitUntil {
                    viewer.path == DiskPath(real(harness, "4.jpg")) && slot.drawn != nil && slot.isReadNow
                })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil })
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(await calls.names == ["1.jpg", "4.jpg"])
            // Stepped back to one scored before: scored again, as it is shown again.
            try press(arrow(NSLeftArrowFunctionKey), 123, in: tab)
            #expect(
                await waitUntil {
                    viewer.path == DiskPath(real(harness, "3.jpg")) && slot.drawn != nil && slot.isReadNow
                })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil })
            #expect(await calls.names == ["1.jpg", "4.jpg", "3.jpg"])
        }

        // In Compare each picture has its own panel; once both are scored, the sharper by enough says "Sharper", and
        // neither does when they are near; the candidate stepped to isn't the sharper until it is scored.
        @Test func compareSaysWhichPictureIsSharper() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "3.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1200, height: 800, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let pictures = viewer.pictures
            #expect(await waitUntil { pictures.main.drawn != nil })
            for slot in [pictures.main, pictures.candidate] {
                slot.scorer = { _, _, _, _ in PictureScores(sharpness: 50, quality: nil, faces: []) }
            }
            try press("c", 8, in: tab)
            #expect(await waitUntil { viewer.isComparing && pictures.candidate.drawn != nil })
            try press("q", 12, in: tab)
            #expect(await waitUntil { pictures.main.scores != nil && pictures.candidate.scores != nil })
            #expect(!pictures.main.isSharper && !pictures.candidate.isSharper)
            pictures.candidate.takeScores(
                PictureScores(sharpness: 50 + PictureScores.sharperBy, quality: nil, faces: []))
            #expect(pictures.candidate.isSharper && !pictures.main.isSharper)
            pictures.main.takeScores(PictureScores(sharpness: 90, quality: nil, faces: []))
            #expect(pictures.main.isSharper && !pictures.candidate.isSharper)
            #expect(!pictures.main.panel.scores.isLine && !pictures.candidate.panel.scores.isLine)
            try press(arrow(NSRightArrowFunctionKey), 124, in: tab)
            #expect(await waitUntil { viewer.comparePath == DiskPath(real(harness, "3.jpg")) })
            #expect(!pictures.main.isSharper && pictures.candidate.scores == nil)
        }

        // A picture hidden (behind several shown, in a pane not laid out yet) has nothing worked out: not when Scores is
        // turned on, not when its rest ends; shown again, itself or a view it is in, it is scored.
        @Test func aHiddenPictureIsNotScoredUntilShownAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.isReadNow })
            let calls = ScorerCalls()
            slot.scorer = { url, _, _, _ in
                await calls.add(url.lastPathComponent)
                return PictureScores(sharpness: 70, quality: 60, faces: [])
            }
            slot.panel.isHidden = true
            // Turned on as its menu item does: a hidden picture has no keyboard for the key.
            #expect(viewer.runPictureCommand(.viewerScores))
            #expect(viewer.settings.pictureTools.scores)
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(await calls.names.isEmpty && slot.scores == nil)
            // Hidden during the rest: dropped, and begun again once shown.
            slot.panel.isHidden = false
            await timers.advanceAndDrain(.milliseconds(20))
            slot.panel.isHidden = true
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(await calls.names.isEmpty && slot.scores == nil)
            // Shown again, as a view it is in shows again too (a pane's cell laid out at last): its tools run.
            slot.panel.superview?.isHidden = true
            slot.panel.isHidden = false
            await timers.advanceAndDrain(.milliseconds(300))
            #expect(await calls.names.isEmpty && slot.scores == nil)
            slot.panel.superview?.isHidden = false
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil })
            #expect(await calls.names == ["1.jpg"])
        }

        // Make Select and Swap move a file from one side to the other: what was found of it goes with it, so the new
        // select is neither scored nor read again, and Swap's candidate keeps the old select's scores.
        @Test func makeSelectAndSwapKeepWhatWasFound() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "4.jpg") {
                for name in ["1.jpg", "2.jpg", "3.jpg", "4.jpg"] {
                    try TestPictures.writeJPEG(
                        width: 1200, height: 800, color: .blue, to: harness.folder.appending(name))
                }
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let pictures = viewer.pictures
            #expect(await waitUntil { pictures.main.drawn != nil && pictures.main.isReadNow })
            let calls = ScorerCalls()
            for slot in [pictures.main, pictures.candidate] {
                slot.scorer = { url, _, _, _ in
                    await calls.add(url.lastPathComponent)
                    return PictureScores(
                        sharpness: url.lastPathComponent == "2.jpg" ? 80 : 50, quality: nil, faces: [])
                }
            }
            try press("c", 8, in: tab)
            #expect(
                await waitUntil {
                    viewer.isComparing && pictures.candidate.drawn != nil && pictures.candidate.isReadNow
                })
            try press("q", 12, in: tab)
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { pictures.main.scores != nil && pictures.candidate.scores != nil })
            #expect(await calls.names.sorted() == ["1.jpg", "2.jpg"])
            #expect(pictures.candidate.isSharper)
            // Swap: 2 is the select, 1 the candidate, each with its scores, nothing scored again.
            try press("S", 1, .shift, in: tab)
            #expect(
                await waitUntil {
                    pictures.main.path == DiskPath(real(harness, "2.jpg"))
                        && pictures.candidate.path == DiskPath(real(harness, "1.jpg"))
                })
            #expect(pictures.main.scores?.sharpness == 80 && pictures.candidate.scores?.sharpness == 50)
            #expect(pictures.main.isSharper && !pictures.candidate.isSharper)
            await timers.advanceAndDrain(.milliseconds(400))
            #expect(await calls.names.sorted() == ["1.jpg", "2.jpg"])
            // Make Select: the candidate (1) becomes the select, keeping its scores; the next shot (3) is scored.
            try press("s", 1, in: tab)
            #expect(
                await waitUntil {
                    pictures.main.path == DiskPath(real(harness, "1.jpg")) && pictures.candidate.drawn != nil
                        && pictures.candidate.isReadNow
                })
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { pictures.candidate.scores != nil })
            #expect(pictures.main.scores?.sharpness == 50)
            #expect(await calls.names.sorted() == ["1.jpg", "2.jpg", "3.jpg"])
        }

        // What is handed over of a file as it was before it changed on disk (another date) is refused, and the file
        // is scored anew; of the file as it is, it is taken.
        @Test func findingsOfAFileAsItWasAreRefused() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.isReadNow })
            slot.scorer = { _, _, _, _ in
                try? await Task.sleep(for: .seconds(1))
                return PictureScores(sharpness: 70, quality: nil, faces: [])
            }
            try press("q", 12, in: tab)
            var stale = slot.found
            stale.scores = PictureScores(sharpness: 1, quality: nil, faces: [])
            stale.modified = Date(timeIntervalSince1970: 0)
            slot.takeHanded(stale)
            #expect(slot.scores == nil)
            var same = slot.found
            same.scores = PictureScores(sharpness: 2, quality: nil, faces: [])
            slot.takeHanded(same)
            #expect(slot.scores?.sharpness == 2)
        }

        // A picture renamed while it is scored is scored under its new name: the work let go with the old one is begun
        // again, and the focus point read again with it.
        @Test func aPictureRenamedWhileScoredIsScoredStill() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await tab(harness, last: "1.jpg") {
                try TestPictures.writeJPEG(
                    width: 1200, height: 800, color: .blue, to: harness.folder.appending("1.jpg"))
            }
            let viewer = try open(real(harness, "1.jpg"), in: tab)
            let timers = TestTimers()
            viewer.setTimers(timers)
            let slot = viewer.pictures.main
            #expect(await waitUntil { slot.drawn != nil && slot.isReadNow })
            let calls = ScorerCalls()
            let firstCallHold = ScorerGate()
            slot.scorer = { url, _, _, _ in
                await calls.add(url.lastPathComponent)
                if url.lastPathComponent == "1.jpg" { await firstCallHold.wait() }
                return PictureScores(sharpness: 70, quality: 60, faces: [])
            }
            try press("q", 12, in: tab)
            try press("a", 0, in: tab)
            // The rest passed and the scorer at work.
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { firstCallHold.entered })
            #expect(await calls.names == ["1.jpg"] && slot.scores == nil)
            let renamed = real(harness, "1.jpg").replacingOccurrences(of: "1.jpg", with: "one.jpg")
            try FileManager.default.moveItem(atPath: real(harness, "1.jpg"), toPath: renamed)
            slot.moved(to: DiskPath(renamed))
            firstCallHold.release()
            await timers.advanceAndDrain(PictureSlot.scoringRest + .milliseconds(50))
            #expect(await waitUntil { slot.scores != nil && !slot.panel.scores.isHidden })
            #expect(await calls.names == ["1.jpg", "one.jpg"])
            #expect(slot.panel.scores.scores?.sharpness == 70)
        }
    }
}

/// Holds a test scorer call in flight until released so rename-during-scoring needs no wall-clock sleep.
@MainActor
private final class ScorerGate {
    private(set) var entered = false
    private var open = false
    private var waiter: CheckedContinuation<Void, Never>?

    func wait() async {
        entered = true
        guard !open else { return }
        await withCheckedContinuation { waiter = $0 }
    }

    func release() {
        open = true
        waiter?.resume()
        waiter = nil
    }
}

/// The pictures a test's scorer was asked to score, in order.
private actor ScorerCalls {
    private(set) var names: [String] = []
    func add(_ name: String) { names.append(name) }
}
