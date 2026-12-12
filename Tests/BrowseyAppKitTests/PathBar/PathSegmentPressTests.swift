import AppKit
// A segment of the path bar pressed through VoiceOver: a plain press, whatever key the last event held
import Testing

@testable import BrowseyAppKit

@MainActor
struct PathSegmentPressTests {
    // VoiceOver's press comes with no mouse event: it is a plain press, never one with ⌘ from the event last handled,
    // which would open the folder in a new tab.
    @Test func aVoiceOverPressIsAPlainPress() {
        let segment = PathSegmentView()
        var pressed: [NSEvent.ModifierFlags] = []
        segment.onClick = { pressed.append($0) }

        #expect(segment.accessibilityPerformPress())

        #expect(pressed == [[]])
    }
}
