// The viewer's text beside its line numbers as their width changes: the text shown at the left edge stays there, never
// under the numbers nor apart from them.
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct ViewerTextScrollViewTests {
    /// Unwrapped text wider than its pane, with line numbers, in a window, laid out as the viewer's is.
    private func shown() -> (ViewerTextScrollView, ViewerTextView, LineNumberRuler, NSWindow) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 500, height: 300), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let scroll = ViewerTextScrollView(frame: NSRect(x: 0, y: 0, width: 500, height: 300))
        scroll.automaticallyAdjustsContentInsets = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = true
        let view = ViewerTextView(usingTextLayoutManager: false)
        view.isRichText = false
        view.font = ThemeFonts.mono(13)
        view.textContainerInset = NSSize(width: 6, height: 8)
        view.isHorizontallyResizable = true
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        view.textContainer?.widthTracksTextView = false
        view.textContainer?.containerSize = NSSize(
            width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        scroll.documentView = view
        window.contentView = scroll
        view.string = (1...40).map { "line \($0) " + String(repeating: "word ", count: 60) }.joined(separator: "\n")
        view.sizeToFit()
        let ruler = LineNumberRuler(textView: view)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        scroll.tile()
        return (scroll, view, ruler, window)
    }

    /// Where the text shows from, at the left edge beside the numbers, in the text view.
    private func shownAtLeft(_ scroll: NSScrollView) -> CGFloat {
        scroll.contentView.bounds.origin.x + scroll.contentView.contentInsets.left
    }

    // The numbers widening, as with Bigger Text, leave the text's start beside them, not under them.
    @Test func theTextsStartStaysBesideWideningNumbers() {
        let (scroll, _, ruler, window) = shown()
        defer { window.close() }
        #expect(shownAtLeft(scroll) == 0, "the text from its start")
        ruler.ruleThickness = 70
        scroll.tile()
        #expect(scroll.contentView.contentInsets.left == 70)
        #expect(shownAtLeft(scroll) == 0, "still from its start")
        ruler.ruleThickness = 40
        scroll.tile()
        #expect(shownAtLeft(scroll) == 0, "narrower: no gap beside the numbers")
    }

    // Scrolled sideways, the text at the left edge stays there as the numbers change width.
    @Test func textScrolledSidewaysStaysWhereItWas() {
        let (scroll, _, ruler, window) = shown()
        defer { window.close() }
        let clip = scroll.contentView
        clip.scroll(to: NSPoint(x: 200 - clip.contentInsets.left, y: clip.bounds.origin.y))
        scroll.reflectScrolledClipView(clip)
        #expect(shownAtLeft(scroll) == 200)
        ruler.ruleThickness = 70
        scroll.tile()
        #expect(shownAtLeft(scroll) == 200)
    }

    // Line Numbers turned off and on again: the text starts at the left edge, then beside the numbers.
    @Test func lineNumbersTurnedOffAndOnKeepTheTextsStart() {
        let (scroll, _, _, window) = shown()
        defer { window.close() }
        scroll.rulersVisible = false
        scroll.tile()
        #expect(shownAtLeft(scroll) == 0)
        scroll.rulersVisible = true
        scroll.tile()
        #expect(scroll.contentView.contentInsets.left > 0)
        #expect(shownAtLeft(scroll) == 0)
    }
}
