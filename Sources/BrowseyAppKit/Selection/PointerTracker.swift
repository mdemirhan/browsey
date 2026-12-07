// The loop a press runs to follow the pointer until the button goes up (a click, a drag, a marquee)
import AppKit

extension NSEvent {
    /// How far a wheel event moves a list, down and to the right being positive. A wheel without precise deltas moves
    /// a set distance per line.
    @MainActor var wheelOffset: (top: Double, left: Double) {
        let scale = hasPreciseScrollingDeltas ? 1 : ItemGridScrollView.wheelLineStep
        return (-Double(scrollingDeltaY) * scale, -Double(scrollingDeltaX) * scale)
    }
}

/// Where a press gets the events that follow it. A view that tracks the mouse reads them from the window's queue; a test
/// that has no event loop sets `source` to events it holds.
@MainActor
enum PointerTracker {
    /// The next event of the kinds asked for, waiting up to `until` (nil: for ever); nil when none came in time.
    static var source: (NSWindow, NSEvent.EventTypeMask, Date?) -> NSEvent? = { window, mask, until in
        window.nextEvent(matching: mask, until: until ?? .distantFuture, inMode: .eventTracking, dequeue: true)
    }

    /// Whether the left button is held now: a loop that waits with a time limit stops when it went up unseen. A test
    /// that holds its own events says so too.
    static var buttonIsDown: () -> Bool = { NSEvent.pressedMouseButtons & 1 != 0 }

    static func next(in window: NSWindow, matching mask: NSEvent.EventTypeMask, until: Date? = nil) -> NSEvent? {
        source(window, mask, until)
    }
}
