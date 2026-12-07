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
}
