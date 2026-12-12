import AppKit
// A group's header given its place at every step of a scroll: laid out again only when where its title starts changes
import Testing

@testable import BrowseyAppKit

@MainActor
struct GroupHeaderViewTests {
    // A grid gives each header on screen its title's inset at every step of a scroll (`pinned`): the same inset lays
    // nothing out, another does.
    @Test func theSameInsetLaysNothingOutAgain() {
        let header = GroupHeaderView(frame: NSRect(x: 0, y: 0, width: 300, height: GroupHeaderView.gridHeight))
        header.leadingInset = 16
        header.layoutSubtreeIfNeeded()
        #expect(!header.needsLayout)

        header.leadingInset = 16

        #expect(!header.needsLayout)

        header.leadingInset = 20

        #expect(header.needsLayout)
    }
}
