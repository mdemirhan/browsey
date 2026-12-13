// The caret's line in Edit: its band under the text, from where the text starts and over the line's own rows, and its
// number in the gutter, the one the numbers count the caret on.
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerCaretLineTests {
    /// The viewer's text in Edit showing `text`, `width` wide, with its line numbers, laid out as the viewer's is.
    private func editing(_ text: String, width: CGFloat = 600) -> (ViewerTextView, LineNumberRuler, SyntaxColoring) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 400))
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        manager.addTextContainer(container)
        let view = ViewerTextView(frame: scroll.bounds, textContainer: container)
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.isRichText = false
        view.font = ThemeFonts.mono(13)
        scroll.documentView = view
        let coloring = SyntaxColoring(
            textView: view, language: TextLanguage.detect(fileName: "a.txt"), theme: TextViewerTheme.light[0])
        coloring.ignoresEdits = true
        view.string = text
        coloring.ignoresEdits = false
        coloring.textReplaced()
        let ruler = LineNumberRuler(textView: view)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        ruler.coloring = coloring
        view.isEditable = true
        manager.ensureLayout(for: container)
        return (view, ruler, coloring)
    }

    private func caret(_ view: ViewerTextView, at location: Int) {
        view.setSelectedRange(NSRange(location: location, length: 0))
    }

    /// The height of the row the character at `location` is laid out in.
    private func rowHeight(_ view: ViewerTextView, at location: Int) throws -> CGFloat {
        let manager = try #require(view.layoutManager)
        return manager.lineFragmentRect(forGlyphAt: manager.glyphIndexForCharacter(at: location), effectiveRange: nil)
            .height
    }

    // The band starts where the line's first character does, past the inset and the line's padding, and runs to the
    // right edge.
    @Test func theBandStartsWhereTheTextStarts() throws {
        let (view, _, _) = editing("let a = 1\nlet b = 2")
        caret(view, at: 10)
        let band = try #require(view.markedLineBand)
        let padding = try #require(view.textContainer).lineFragmentPadding
        #expect(band.minX == view.textContainerOrigin.x + padding)
        #expect(band.maxX == view.bounds.maxX)
        let manager = try #require(view.layoutManager)
        let first = manager.location(forGlyphAt: manager.glyphIndexForCharacter(at: 10)).x
        #expect(abs(band.minX - (view.textContainerOrigin.x + first)) < 0.5, "at the line's first character")
        #expect(band.height == (try rowHeight(view, at: 10)))
    }

    // The last line of a text that ends in a line break is one row: the empty line after the break is a line of its
    // own, marked only with the caret on it.
    @Test func theLastLineBeforeAFinalBreakIsOneRow() throws {
        for (text, location) in [("a\nb\n", 2), ("a\n\n", 2), ("only\n", 0)] {
            let (view, _, _) = editing(text)
            caret(view, at: location)
            let band = try #require(view.markedLineBand)
            #expect(band.height == (try rowHeight(view, at: location)), "\(text.debugDescription) at \(location)")
        }
        let (view, ruler, _) = editing("a\nb\n")
        caret(view, at: 4)
        let band = try #require(view.markedLineBand)
        let extra = try #require(view.layoutManager).extraLineFragmentRect
        #expect(band.minY == extra.minY + view.textContainerOrigin.y)
        #expect(band.height == extra.height)
        #expect(ruler.markedLineIndex == 2, "the empty line's number")
    }

    // A wrapped line's band covers each of its rows.
    @Test func aWrappedLinesBandCoversItsRows() throws {
        let long = String(repeating: "word ", count: 60)
        let (view, _, _) = editing("first\n\(long)\nlast", width: 200)
        caret(view, at: 8)
        let band = try #require(view.markedLineBand)
        let row = try rowHeight(view, at: 8)
        #expect(band.height > row * 2, "several rows")
        let manager = try #require(view.layoutManager)
        let lastRow = manager.lineFragmentRect(
            forGlyphAt: manager.glyphIndexForCharacter(at: 6 + (long as NSString).length - 1), effectiveRange: nil)
        #expect(band.maxY == lastRow.maxY + view.textContainerOrigin.y)
    }

    // The number marked is the line the caret is on as the numbers count, at line breaks alone: after a lone
    // carriage return the caret is still on that numbered line. Read, and a selection over several lines, mark none.
    @Test func theNumberMarkedIsTheCaretsLine() throws {
        let (view, ruler, _) = editing("50%\r100%\nnext\n\u{2028}after")
        caret(view, at: 1)
        #expect(ruler.markedLineIndex == 0)
        caret(view, at: 6)
        #expect(ruler.markedLineIndex == 0, "after a lone carriage return")
        caret(view, at: 10)
        #expect(ruler.markedLineIndex == 1)
        caret(view, at: 17)
        #expect(ruler.markedLineIndex == 2, "after a line separator")
        view.setSelectedRange(NSRange(location: 9, length: 2))
        #expect(ruler.markedLineIndex == 1, "a selection within one line")
        view.setSelectedRange(NSRange(location: 1, length: 10))
        #expect(ruler.markedLineIndex == nil && view.markedLineBand == nil, "a selection over several lines")
        caret(view, at: 10)
        view.isEditable = false
        #expect(ruler.markedLineIndex == nil && view.markedLineBand == nil, "Read")
    }
}
