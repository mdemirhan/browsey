// A PDF fitted to the pane's width fits the width that shows, beside a scroller of either style
import AppKit
import PDFKit
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct ViewerPDFFitTests {
    private func window(_ view: NSView, _ size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }

    /// `count` blank pages of `size`.
    private func document(_ count: Int, _ size: NSSize = NSSize(width: 600, height: 800)) throws -> PDFDocument {
        let document = PDFDocument()
        for number in 0..<count {
            let picture = NSImage(size: size, flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()
                return true
            }
            document.insert(try #require(PDFPage(image: picture)), at: number)
        }
        return document
    }

    private func scroll(_ view: ViewerPDFView) throws -> NSScrollView {
        try #require(view.documentView?.enclosingScrollView)
    }

    /// The pages, margins and all, are no wider than what the scroll view shows: nothing under a scroller, nothing to
    /// scroll sideways.
    private func fitsAcross(_ view: ViewerPDFView) throws {
        let scroll = try scroll(view)
        let pages = try #require(scroll.documentView)
        #expect(pages.frame.width <= scroll.contentView.bounds.width + 0.5)
        let page = try #require(view.currentPage)
        let drawn = view.convert(page.bounds(for: view.displayBox), from: page)
        #expect(drawn.maxX <= scroll.convert(scroll.contentView.frame, to: view).maxX + 0.5)
    }

    // Opened with legacy scroll bars, with overlay ones, and switched while it shows: the pages fit what shows each
    // time; beside an overlay scroller, which takes no width, at PDFKit's own fit.
    @Test func pagesFitTheWidthThatShowsWithEitherScroller() throws {
        for first in [NSScroller.Style.legacy, .overlay] {
            let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
            let window = window(view, view.frame.size)
            defer { window.close() }
            view.show(try document(8), keepingPlace: false)
            for style in [first, first == .legacy ? .overlay : .legacy, first] {
                ScrollerStyles.switchTo(style, in: view)
                #expect(ScrollerStyles.stillNeedingLayout(in: view).isEmpty)
                #expect(view.fitsWidth)
                try fitsAcross(view)
                if style == .legacy {
                    #expect(ScrollerStyles.showsLegacyScroller(try scroll(view)))
                    #expect(view.scaleFactor < view.scaleFactorForSizeToFit)
                } else {
                    #expect(abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.001)
                }
            }
        }
    }

    // With legacy scroll bars, → and ← turn the pages of a PDF fitted to the width rather than move it sideways.
    @Test func arrowsTurnPagesBesideALegacyScroller() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let window = window(view, view.frame.size)
        defer { window.close() }
        let document = try document(8)
        view.show(document, keepingPlace: false)
        ScrollerStyles.switchTo(.legacy, in: view)
        #expect(view.stepPage(forward: true))
        #expect(view.currentPage.flatMap { document.index(for: $0) } == 1)
        #expect(view.stepPage(forward: false))
        #expect(view.currentPage.flatMap { document.index(for: $0) } == 0)
    }

    // A page short enough to show whole needs no scroller: it fits the whole width, and fitting it doesn't bring a
    // scroller that would narrow it, take it away, and widen it again.
    @Test func aPageThatShowsWholeTakesTheWholeWidth() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 600))
        let window = window(view, view.frame.size)
        defer { window.close() }
        view.show(try document(1, NSSize(width: 800, height: 400)), keepingPlace: false)
        ScrollerStyles.switchTo(.legacy, in: view)
        #expect(ScrollerStyles.stillNeedingLayout(in: view).isEmpty)
        #expect(abs(view.scaleFactor - view.scaleFactorForSizeToFit) < 0.001)
        #expect(!ScrollerStyles.showsLegacyScroller(try scroll(view)))
        try fitsAcross(view)
    }

    // Resized, a PDF at the pane's width is fitted again; zoomed, it keeps its zoom; Zoom to Fit fits it again.
    @Test func itIsFittedAgainAsThePaneIsResizedUntilZoomed() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let window = window(view, view.frame.size)
        defer { window.close() }
        view.show(try document(8), keepingPlace: false)
        ScrollerStyles.switchTo(.legacy, in: view)
        let before = view.scaleFactor
        window.setContentSize(NSSize(width: 500, height: 500))
        ScrollerStyles.settle(view)
        #expect(view.scaleFactor < before)
        try fitsAcross(view)
        view.zoom(to: 2)
        window.setContentSize(NSSize(width: 800, height: 500))
        ScrollerStyles.settle(view)
        #expect(!view.fitsWidth)
        #expect(abs(view.scaleFactor - 2) < 0.001)
        view.fitWidth()
        ScrollerStyles.settle(view)
        #expect(view.fitsWidth)
        try fitsAcross(view)
    }

    // A width that needs no new scale (PDFKit's own first one fits it already) still tells a pinch from it.
    @Test func aPinchLeavesTheWidthWhenFittingItChangedNothing() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let window = window(view, view.frame.size)
        defer { window.close() }
        view.document = try document(8)
        ScrollerStyles.settle(view)
        view.scaleFactor = view.widthFitScale
        view.fitWidth()
        #expect(view.fitsWidth)
        view.scaleFactor = 1.7
        #expect(!view.fitsWidth)
    }

    // A scale this view didn't set, as a pinch sets it, is kept: the pane's width no longer holds it.
    @Test func aPinchLeavesTheWidth() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let window = window(view, view.frame.size)
        defer { window.close() }
        view.show(try document(8), keepingPlace: false)
        ScrollerStyles.settle(view)
        view.scaleFactor = 1.7
        #expect(!view.fitsWidth)
        window.setContentSize(NSSize(width: 500, height: 500))
        ScrollerStyles.settle(view)
        #expect(abs(view.scaleFactor - 1.7) < 0.001)
    }
}
