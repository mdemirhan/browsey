// The Viewer's text, Markdown's Preview, the table and tree previews and the picture with each of the system's scroll
// bars, and as they change while the Viewer shows: these AppKit lays out itself
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import PDFKit
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerScrollerStylesTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            let path = harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// `name`, written with `text`, shown in the Viewer of a window, read.
        private func viewing(_ name: String, _ text: String, _ harness: ExplorerHarness) async throws
            -> ViewerController
        {
            try Data(text.utf8).write(to: harness.folder.appending(name))
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            let path = DiskPath(real(harness, name))
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: path) != nil })
            tab.activePane.content.select(paths: [path])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { !viewer.textView.string.isEmpty })
            tab.window?.setContentSize(NSSize(width: 900, height: 500))
            harness.layout(tab)
            return viewer
        }

        /// Long lines, more of them than show.
        private static let lines = (1...80).map { "line \($0) " + String(repeating: "word ", count: 40) }
            .joined(separator: "\n")

        // Wrapped, the text's lines wrap in what the text shows, less a legacy scroller beside it, so no word is under
        // the scroller, as the setting changes while the Viewer shows.
        @Test func wrappedTextWrapsBesideEitherScroller() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let viewer = try await viewing("long.txt", Self.lines, harness)
            if viewer.textView.textContainer?.widthTracksTextView != true {
                #expect(viewer.runBarCommand(.viewerWrapLines))
            }
            #expect(viewer.textView.textContainer?.widthTracksTextView == true)
            let scroll = viewer.scrollView
            ScrollerStyles.check(scroll) { _ in
                let clip = scroll.contentView
                let shown = clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right
                let text = viewer.textView
                #expect(text.frame.width == shown)
                let lines = (text.textContainer?.size.width ?? 0) + 2 * text.textContainerInset.width
                #expect(lines <= shown)
            }
        }

        // Markdown's Preview wraps in what it shows, less a legacy scroller beside it.
        @Test func markdownsPreviewWrapsBesideEitherScroller() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let markdown = (1...60).map { "Paragraph \($0): " + String(repeating: "word ", count: 40) }
                .joined(separator: "\n\n")
            let viewer = try await viewing("long.md", markdown, harness)
            let preview = viewer.markdownPreview
            #expect(await waitUntil { preview.text.length > 0 && !preview.scroll.isHiddenOrHasHiddenAncestor })
            ScrollerStyles.check(preview.scroll) { _ in
                #expect(preview.view.frame.width == preview.scroll.contentView.bounds.width)
                #expect((preview.view.textContainer?.size.width ?? 0) <= preview.view.frame.width)
            }
        }
    }
}

/// The table and tree previews and the picture scroll both ways, by design: each switched with either style keeps
/// working and settles.
@MainActor
@Suite struct ViewerBothWaysScrollerStylesTests {
    private func window(_ view: NSView, _ size: NSSize) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        return window
    }

    @Test func aTablePreviewSettlesWithEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let titles = (0..<30).map { "Column \($0)" }.joined(separator: ",")
            let body = (0..<200).map { row in (0..<30).map { "value \(row)-\($0)" }.joined(separator: ",") }
            let table = try #require(DelimitedText.parse(([titles] + body).joined(separator: "\n")))
            let view = ViewerTablePreview(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            view.applyLook(theme: ViewerTheme.light[0], textSize: 13)
            let window = window(view, view.frame.size)
            defer { window.close() }
            view.show(table, keepingPlace: false)
            view.layoutSubtreeIfNeeded()
            try ScrollerStyles.check(view) { _ in
                let scroll = try #require(view.tableView.enclosingScrollView)
                #expect(view.tableView.frame.width > scroll.contentView.bounds.width)
            }
        }
    }

    @Test func aTreePreviewSettlesWithEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let tree = ViewerTreePreview(frame: NSRect(x: 0, y: 0, width: 400, height: 200))
            let window = window(tree, tree.frame.size)
            defer { window.close() }
            let json = "{" + (0..<60).map { "\"key \($0)\": \($0)" }.joined(separator: ", ") + "}"
            guard case .success(let root) = try #require(JSONOutline.parse(json)) else {
                Issue.record("the JSON wasn't read")
                return
            }
            tree.show(root, keepingPlace: false)
            tree.outlineView.expandItem(nil, expandChildren: true)
            tree.layoutSubtreeIfNeeded()
            ScrollerStyles.check(tree)
        }
    }

    @Test func aPictureSettlesWithEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let view = ViewerImageView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
            let window = window(view, view.frame.size)
            defer { window.close() }
            let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
            let context = try #require(
                CGContext(
                    data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            let image = try #require(context.makeImage())
            view.show(
                DecodedPicture(image: image, isHDR: false), pixelSize: CGSize(width: 800, height: 600), kept: .none,
                scale: 1)
            view.show(place: (1, CGPoint(x: 0.5, y: 0.5)))
            view.layoutSubtreeIfNeeded()
            ScrollerStyles.check(view)
        }
    }

    // A tree whose rows fit across: its last column takes what the tree shows, less a legacy scroller beside it, so
    // nothing scrolls sideways.
    @Test func aTreeThatFitsAcrossDoesntScrollSidewaysBesideEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let tree = ViewerTreePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 200))
            let window = window(tree, tree.frame.size)
            defer { window.close() }
            let json = "{" + (0..<60).map { "\"k\($0)\": \($0)" }.joined(separator: ", ") + "}"
            guard case .success(let root) = try #require(JSONOutline.parse(json)) else {
                Issue.record("the JSON wasn't read")
                return
            }
            tree.show(root, keepingPlace: false)
            tree.outlineView.expandItem(nil, expandChildren: true)
            tree.layoutSubtreeIfNeeded()
            let scroll = try #require(tree.outlineView.enclosingScrollView)
            ScrollerStyles.check(tree) { _ in
                #expect(tree.outlineView.frame.width <= scroll.contentView.bounds.width + 0.5)
            }
        }
    }

    // A picture fitted to the pane, with its margin or none, stays whole in it and shows no scroller, either style.
    @Test(arguments: [true, false])
    func aFittedPictureStaysWholeWithEitherScroller(_ withMargin: Bool) throws {
        let margin = withMargin ? ViewerImageView.margin : 0
        let view = ViewerImageView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        let window = window(view, view.frame.size)
        defer { window.close() }
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 800 * 4, space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let image = try #require(context.makeImage())
        view.fitMargin = margin
        view.show(
            DecodedPicture(image: image, isHDR: false), pixelSize: CGSize(width: 800, height: 600), kept: .none,
            scale: 1)
        view.fitToPane()
        view.layoutSubtreeIfNeeded()
        ScrollerStyles.check(view, scrolls: false) { _ in
            #expect(view.fits)
            #expect(!view.isLargerThanPane)
            #expect(view.verticalScroller?.isHidden != false || view.scrollerStyle == .overlay)
        }
    }

    // A PDF with each style as it changes, its pages in PDFKit's own scroll view: it settles, nothing left to lay
    // out. How its pages fit beside each is ViewerPDFFitTests'.
    @Test func aPDFSettlesWithEitherScroller() throws {
        let view = ViewerPDFView(frame: NSRect(x: 0, y: 0, width: 500, height: 400))
        let window = window(view, view.frame.size)
        defer { window.close() }
        let document = PDFDocument()
        for number in 0..<8 {
            let picture = NSImage(size: NSSize(width: 600, height: 800), flipped: false) { rect in
                NSColor.white.setFill()
                rect.fill()
                return true
            }
            document.insert(try #require(PDFPage(image: picture)), at: number)
        }
        view.show(document, keepingPlace: false)
        view.layoutSubtreeIfNeeded()
        for style in [NSScroller.Style.legacy, .overlay, .legacy] {
            ScrollerStyles.switchTo(style, in: view)
            #expect(ScrollerStyles.stillNeedingLayout(in: view).isEmpty)
            let scroll = try #require(view.documentView?.enclosingScrollView)
            if style == .legacy { #expect(ScrollerStyles.showsLegacyScroller(scroll)) }
            #expect(view.fitsWidth)
        }
    }
}
