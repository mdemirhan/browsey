// The search suggestions' box casts the shadow of the rounded box it fills, given with each layout, when it floats
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SearchSuggestionsViewTests {
    @Test func aFloatingBoxCastsTheShadowOfItsRoundedBox() throws {
        let floating = SearchSuggestionsView(floating: true, identifier: "search.suggestions")
        floating.frame = NSRect(x: 0, y: 0, width: 320, height: 200)
        floating.needsLayout = true
        floating.layoutSubtreeIfNeeded()
        let radius = CGFloat(DesignTokens.radii.menu)
        let path = try #require(floating.layer?.shadowPath)
        #expect(path == CGPath(roundedRect: floating.bounds, cornerWidth: radius, cornerHeight: radius, transform: nil))
        // Laid out again at another size, the shadow follows.
        floating.frame = NSRect(x: 0, y: 0, width: 400, height: 120)
        floating.needsLayout = true
        floating.layoutSubtreeIfNeeded()
        #expect(floating.layer?.shadowPath?.boundingBox == floating.bounds)

        // One that sits in its place casts none.
        let placed = SearchSuggestionsView(floating: false, identifier: "search.suggestions")
        placed.frame = NSRect(x: 0, y: 0, width: 320, height: 200)
        placed.needsLayout = true
        placed.layoutSubtreeIfNeeded()
        #expect(placed.layer?.shadowPath == nil)
    }

    // More rows than the room, with each of the system's scroll bars, changed while they show: the rows are as wide as
    // what the list shows, and the list asks for a legacy scroller's room beside them only when they don't all fit in
    // the height it is given.
    @Test func theRowsFitBesideEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let view = SearchSuggestionsView(floating: true, identifier: "search.suggestions")
            let list = try #require(SearchQuerySuggestions.make(query: "category:", caret: 9))
            view.show(list)
            let height = view.height(fitting: 140)
            #expect(view.preferredHeight > height)
            view.frame = NSRect(x: 0, y: 0, width: 320, height: height)
            view.layoutSubtreeIfNeeded()
            let scroll = try #require(ScrollerStyles.scrollViews(in: view).first)
            let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            let rowsWidth = view.rows.contentWidth + 2 * SearchSuggestionsView.padding
            ScrollerStyles.check(view) { style in
                #expect(view.rows.frame.width == scroll.contentView.bounds.width)
                #expect(view.preferredWidth(height: height) == rowsWidth + (style == .legacy ? scroller : 0))
                #expect(view.preferredWidth(height: view.preferredHeight) == rowsWidth)
            }
        }
    }
}
