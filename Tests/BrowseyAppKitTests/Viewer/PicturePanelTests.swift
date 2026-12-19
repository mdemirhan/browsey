import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Testing

@testable import BrowseyAppKit

/// What is drawn over a picture in the viewer.
@MainActor
struct PicturePanelTests {
    // Compare's caption has the top left and the histogram the top right; in a half too narrow for both side by side
    // the histogram goes under the caption, and back to the top once the caption is gone.
    @Test func theHistogramGoesUnderCompareCaptionWhereAHalfIsTooNarrowForBoth() {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        panel.histogram.isHidden = false
        panel.caption.stringValue = "Candidate: DSC01234-final-edit.ARW"
        panel.caption.isHidden = false
        panel.layoutSubtreeIfNeeded()
        #expect(!panel.caption.frame.intersects(panel.histogram.frame))
        #expect(panel.histogram.frame.minY == PicturePanel.margin, "a wide half keeps both at the top")

        panel.frame.size.width = 420
        panel.layoutSubtreeIfNeeded()
        #expect(!panel.caption.frame.intersects(panel.histogram.frame))
        #expect(panel.histogram.frame.minY > panel.caption.frame.maxY)
        #expect(panel.histogram.frame.maxX == panel.bounds.maxX - PicturePanel.margin)

        panel.caption.isHidden = true
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
        #expect(panel.histogram.frame.minY == PicturePanel.margin)
    }

    // The navigator has the top left too, while a picture is zoomed past the pane: in a pane too narrow for it beside
    // the histogram, the histogram goes under it, and back to the top once the picture fits again.
    @Test func theHistogramGoesUnderTheNavigatorWhereThePaneIsTooNarrowForBoth() throws {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 420, height: 600))
        panel.histogram.isHidden = false
        panel.layoutSubtreeIfNeeded()
        #expect(panel.histogram.frame.minY == PicturePanel.margin)
        let context = try #require(
            CGContext(
                data: nil, width: 40, height: 30, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        panel.showNavigator(
            image, shown: CGSize(width: 4000, height: 3000), rotation: PictureRotation(),
            share: CGRect(x: 0, y: 0, width: 0.1, height: 0.1))
        #expect(!panel.navigator.isHidden)
        #expect(!panel.navigator.frame.intersects(panel.histogram.frame))
        #expect(panel.histogram.frame.minY > panel.navigator.frame.maxY)
        panel.layoutSubtreeIfNeeded()
        #expect(!panel.navigator.frame.intersects(panel.histogram.frame))
        panel.hideNavigator()
        #expect(panel.histogram.frame.minY == PicturePanel.margin)
    }

    /// A picture of one color, `width` by `height`, drawn in `panel` fitted.
    private func draw(in panel: PicturePanel, width: Int = 1200, height: Int = 800) throws {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        panel.imageView.show(
            DecodedPicture(image: image, isHDR: false), pixelSize: CGSize(width: width, height: height), kept: .fit,
            scale: 1)
    }

    private let scores = PictureScores(
        sharpness: 82, quality: 71,
        faces: [
            ScoredFace(box: .zero, quality: 60, eyesClosed: true),
            ScoredFace(box: .zero, quality: 50, eyesClosed: false),
        ])

    // The scores' panel has the top right, under the histogram where it shows, and under Compare's caption where the
    // half is too narrow for both side by side; none overlaps another.
    @Test func theScoresPanelGoesUnderTheHistogramAndTheCaption() throws {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        try draw(in: panel)
        panel.scores.show(scores, isLine: false, isSharper: true)
        panel.scores.isHidden = false
        panel.layoutSubtreeIfNeeded()
        #expect(panel.scores.frame.minY == PicturePanel.margin)
        #expect(panel.scores.frame.maxX == panel.bounds.maxX - PicturePanel.margin)
        panel.histogram.isHidden = false
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
        #expect(!panel.scores.frame.intersects(panel.histogram.frame))
        #expect(panel.scores.frame.minY > panel.histogram.frame.maxY)
        panel.frame.size.width = 420
        panel.caption.stringValue = "Candidate: DSC01234-final-edit.ARW"
        panel.caption.isHidden = false
        panel.layoutSubtreeIfNeeded()
        for view in [panel.caption, panel.histogram] as [NSView] {
            #expect(!panel.scores.frame.intersects(view.frame))
        }
        // Its width is the panel's, whatever the half's.
        #expect(panel.scores.frame.width == PictureScoresView.width)
    }

    // Among several shown, the line sits at the right of the picture's foot: above the caption's band where captions
    // are On Top, and clear of the stars at the bottom left.
    @Test func theScoresLineKeepsClearOfTheCaptionAndTheStars() throws {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
        panel.overlay.isHidden = false
        try draw(in: panel)
        panel.scores.show(scores, isLine: true, isSharper: false)
        panel.scores.isHidden = false
        // As the slot does once the picture's view is laid out (`ViewerImageView.onLayout`).
        func laidOut() {
            panel.layoutSubtreeIfNeeded()
            panel.pictureMoved()
        }
        laidOut()
        let drawn = panel.convert(panel.imageView.pictureFrame, from: panel.imageView)
        #expect(panel.scores.frame.maxY == drawn.maxY - 8 && panel.scores.frame.maxX == drawn.maxX - 8)
        panel.overlay.look = PlaceOverlay.Look(
            captions: .details, captionPlace: .over, name: "a.jpg", details: "1/250 s")
        laidOut()
        #expect(panel.overlay.footBand == 42)
        #expect(panel.scores.frame.maxY <= drawn.maxY - panel.overlay.footBand - 8)
        panel.overlay.look = PlaceOverlay.Look(
            captions: .name, captionPlace: .under, name: "a.jpg", rating: .stars(4))
        laidOut()
        #expect(panel.overlay.footBand == 0 && panel.overlay.footStarsWidth > 0)
        #expect(panel.scores.frame.minX >= drawn.minX + panel.overlay.footStarsWidth)
    }

    // VoiceOver hears every line of the panel, and "Sharper" where it says so.
    @Test func theScoresPanelIsSpokenWhole() {
        let spoken = PictureScoresView.spoken(scores, isSharper: true)
        #expect(spoken == "Scores, Sharpness 82, Sharp, Quality 71, 2 faces, 1 with eyes closed, Sharper")
        #expect(
            PictureScoresView.spoken(PictureScores(sharpness: 20, quality: nil, faces: []), isSharper: false)
                == "Scores, Sharpness 20, Blurry, No faces")
    }

    // The brief bottom-right notice sits clear of Info over Picture's tags and facts (and of the top-right histogram in
    // a short panel), returning to the corner once the tags or info go.
    @Test func theNoticeKeepsClearOfTagsFactsAndHistogram() throws {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 900, height: 600))
        panel.notice.schedule = { _, _ in ToastCenter.Cancel {} }
        panel.showNotice("Subject 1 of 2 · no faces")
        panel.layoutSubtreeIfNeeded()
        #expect(panel.notice.frame.maxX == panel.bounds.maxX - PicturePanel.margin)
        #expect(panel.notice.frame.maxY == panel.bounds.maxY - PicturePanel.margin)

        // Info over Picture with tags at the bottom right: the notice stacks above the tags panel.
        let cameraFacts = PictureFacts(
            make: "Sony", model: "ILCE-1", lens: "FE 70-200mm", exposureTime: 0.001, fNumber: 2.8, iso: 400)
        panel.info.show(
            name: "2021_09_05_155347_1.ARW", facts: cameraFacts, tags: [.green], tagNames: ["Green"])
        panel.info.isHidden = false
        panel.layoutSubtreeIfNeeded()
        let tags = try #require(panel.info.tagsFrame)
        let facts = try #require(panel.info.factsFrame)
        #expect(!panel.notice.frame.intersects(tags))
        #expect(!panel.notice.frame.intersects(facts))
        #expect(panel.notice.frame.maxY == tags.minY - 8)
        #expect(panel.notice.frame.maxX == panel.bounds.maxX - PicturePanel.margin)

        // Narrow Compare half with no tags: the notice sits above facts where they would collide horizontally.
        panel.frame.size.width = 340
        panel.info.show(name: "2021_09_05_155347_1.ARW", facts: cameraFacts, tags: [], tagNames: [])
        panel.layoutSubtreeIfNeeded()
        let narrowFacts = try #require(panel.info.factsFrame)
        #expect(!panel.notice.frame.intersects(narrowFacts))
        #expect(panel.notice.frame.maxY == narrowFacts.minY - 8)

        // Short wide panel with both histogram and tags: stacking above tags would hit the histogram, so the notice
        // sits beside the tags on the bottom row, clear of both the histogram and facts.
        panel.frame.size = NSSize(width: 900, height: 196)
        panel.histogram.isHidden = false
        panel.info.show(
            name: "1.ARW", facts: PictureFacts(make: "Sony", model: "ILCE-1"), tags: [.green], tagNames: ["Green"])
        panel.layoutSubtreeIfNeeded()
        let shortTags = try #require(panel.info.tagsFrame)
        let shortFacts = try #require(panel.info.factsFrame)
        #expect(!panel.notice.frame.intersects(panel.histogram.frame))
        #expect(!panel.notice.frame.intersects(shortTags))
        #expect(!panel.notice.frame.intersects(shortFacts))
        #expect(panel.notice.frame.maxX == shortTags.minX - 8)

        // With Info hidden again, the notice returns to the bottom-right corner.
        panel.frame.size = NSSize(width: 900, height: 600)
        panel.info.isHidden = true
        panel.needsLayout = true
        panel.layoutSubtreeIfNeeded()
        #expect(panel.notice.frame.maxX == panel.bounds.maxX - PicturePanel.margin)
        #expect(panel.notice.frame.maxY == panel.bounds.maxY - PicturePanel.margin)
    }

    // Among several shown, the notice sits at the picture's foot, above any caption band and Scores line, and clear of
    // bottom-left stars when Scores is off.
    @Test func theNoticeAmongSeveralKeepsClearOfCaptionScoresAndStars() throws {
        let panel = PicturePanel(frame: NSRect(x: 0, y: 0, width: 420, height: 320))
        panel.notice.schedule = { _, _ in ToastCenter.Cancel {} }
        panel.overlay.isHidden = false
        try draw(in: panel)
        panel.showNotice("Subject 1 of 2 · no faces")
        func laidOut() {
            panel.layoutSubtreeIfNeeded()
            panel.pictureMoved()
        }
        panel.overlay.look = PlaceOverlay.Look(
            captions: .details, captionPlace: .over, name: "a.jpg", details: "1/250 s")
        laidOut()
        let drawn = panel.convert(panel.imageView.pictureFrame, from: panel.imageView)
        #expect(panel.notice.frame.maxY <= drawn.maxY - panel.overlay.footBand - 8)

        panel.scores.show(scores, isLine: true, isSharper: false)
        panel.scores.isHidden = false
        laidOut()
        #expect(!panel.notice.frame.intersects(panel.scores.frame))
        #expect(panel.notice.frame.maxY == panel.scores.frame.minY - 8)

        panel.scores.isHidden = true
        panel.overlay.look = PlaceOverlay.Look(
            captions: .name, captionPlace: .under, name: "a.jpg", rating: .stars(4))
        laidOut()
        #expect(panel.notice.frame.minX >= drawn.minX + panel.overlay.footStarsWidth)
    }

    // Showing the notice again cancels the earlier timer and restarts its hold; firing the latest hides it.
    @Test func theNoticeTimerResetsOnReshowAndCancelsOnHide() throws {
        let notice = PictureNoticeView()
        var pending: [(cancelled: Bool, work: @MainActor () -> Void)] = []
        notice.schedule = { _, work in
            let index = pending.count
            pending.append((false, work))
            return ToastCenter.Cancel { pending[index].cancelled = true }
        }
        notice.show("Subject 1 of 2 · no faces")
        #expect(!notice.isHidden && notice.stringValue == "Subject 1 of 2 · no faces")
        try #require(pending.count == 1)

        notice.show("Subject 2 of 2 · no faces")
        try #require(pending.count == 2)
        #expect(pending[0].cancelled)
        // Stale timer firing does nothing.
        pending[0].work()
        #expect(!notice.isHidden && notice.stringValue == "Subject 2 of 2 · no faces")

        // Latest timer hides it.
        pending[1].work()
        #expect(notice.isHidden && notice.stringValue.isEmpty)

        // Explicit hide cancels its pending timer.
        notice.show("Subject 1 of 1 · no faces")
        try #require(pending.count == 3)
        #expect(!pending[2].cancelled)
        notice.hide()
        #expect(notice.isHidden && pending[2].cancelled)

        // Detaching from a window hides the notice and cancels its timer so reattaching never leaves it stuck visible.
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [.titled], backing: .buffered,
            defer: false)
        window.contentView?.addSubview(notice)
        notice.show("Face 1 of 2")
        try #require(pending.count == 4)
        #expect(!notice.isHidden && !pending[3].cancelled)
        notice.removeFromSuperview()
        #expect(notice.isHidden && pending[3].cancelled)
    }
}

/// Scores worked out by Vision and Core Image on the Mac, on pictures made here with no face.
struct PictureScorerTests {
    // A picture with edges scores sharper than the same with none; no face is found in either; the copy scored is no
    // larger than the size scores are worked out at.
    @Test func picturesWithNoFaceAreScored() throws {
        let edged = try #require(
            TestPictures.image(width: 1600, height: 1200, color: .grey, blackColumns: 400, whiteColumns: 200))
        let flat = try #require(TestPictures.image(width: 1600, height: 1200, color: .grey))
        let sharp = PictureScorer.scores(of: PictureReader.shrunk(edged, to: PictureScores.scoredSide), focus: [])
        let none = PictureScorer.scores(of: PictureReader.shrunk(flat, to: PictureScores.scoredSide), focus: [])
        #expect(sharp.faces.isEmpty && none.faces.isEmpty)
        #expect(none.sharpness == 0 && sharp.sharpness > none.sharpness)
        let shrunk = PictureReader.shrunk(edged, to: PictureScores.scoredSide)
        #expect(max(shrunk.width, shrunk.height) == PictureScores.scoredSide)
        #expect(PictureReader.shrunk(shrunk, to: 4000) === shrunk)
    }
}
