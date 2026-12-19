// The watch of what a scroll view shows: told of each change of its size or of the scroll view's style, once
import AppKit
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct VisibleAreaWatchTests {
    /// A scroll view of `height` over content `contentHeight` tall, in a window, with the overlay style.
    private func scroll(contentHeight: CGFloat) -> (NSWindow, NSScrollView) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = .overlay
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: contentHeight))
        window.contentView?.addSubview(scroll)
        scroll.tile()
        return (window, scroll)
    }

    /// The system's notice stood in for: the system's own reaches every scroll view of the process, those of tests
    /// running beside these too.
    private static let notice = Notification.Name("VisibleAreaWatchTests.styleNotice")

    private static func nextTurn() async {
        await withCheckedContinuation { done in RunLoop.main.perform(inModes: [.common]) { done.resume() } }
    }

    // Content that fits shows no scroller either way: the area keeps its size, and the change of style is told, once.
    // The system's notice of it, heard after, tells nothing more. Changed to the system's own style before the turn
    // waited for, so a style changed by other work in that turn (as the filmstrip's tests found in a full run) would
    // change nothing.
    @Test func aChangeOfStyleWithNoScrollerShowingIsToldOnce() async {
        let (window, scroll) = scroll(contentHeight: 50)
        defer { window.close() }
        let system = NSScroller.preferredScrollerStyle
        let other: NSScroller.Style = system == .legacy ? .overlay : .legacy
        scroll.scrollerStyle = other
        scroll.tile()
        var told = 0
        let watch = VisibleAreaWatch(scroll, styleNotice: Self.notice) { told += 1 }
        let size = scroll.contentView.bounds.size
        scroll.scrollerStyle = system
        scroll.tile()
        #expect(scroll.contentView.bounds.size == size)
        #expect(told == 1)
        NotificationCenter.default.post(name: Self.notice, object: nil)
        await Self.nextTurn()
        #expect(told == 1)
        scroll.scrollerStyle = other
        #expect(told == 2)
        withExtendedLifetime(watch) {}
    }

    // A legacy scroller coming with the style narrows the area as the style is set: the two told once, together, and a
    // style set again as it is tells nothing.
    @Test func aScrollerComingWithTheStyleIsToldForEach() {
        let (window, scroll) = scroll(contentHeight: 1000)
        defer { window.close() }
        var told = 0
        let watch = VisibleAreaWatch(scroll, styleNotice: Self.notice) { told += 1 }
        let width = scroll.contentView.bounds.width
        scroll.scrollerStyle = .legacy
        scroll.tile()
        #expect(scroll.contentView.bounds.width < width)
        #expect(told == 1)
        scroll.scrollerStyle = .legacy
        scroll.tile()
        #expect(told == 1)
        withExtendedLifetime(watch) {}
    }

    /// A scroll view whose style changes unheard by KVO, as AppKit may change it when the system's setting changes.
    private final class QuietStyleScrollView: NSScrollView {
        override class func automaticallyNotifiesObservers(forKey key: String) -> Bool {
            key == "scrollerStyle" ? false : super.automaticallyNotifiesObservers(forKey: key)
        }
    }

    // A style changed unheard, content that fits: the system's notice tells of it, on the next turn, once; a watch gone
    // between the notice and that turn tells nothing. The change is to the system's own style, so a style changed by
    // other work in that turn would change nothing.
    @Test func aStyleChangedUnheardIsToldByTheSystemsNotice() async {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 300, height: 200), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        defer { window.close() }
        let system = NSScroller.preferredScrollerStyle
        let scroll = QuietStyleScrollView(frame: NSRect(x: 0, y: 0, width: 300, height: 200))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.scrollerStyle = system == .legacy ? .overlay : .legacy
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 300, height: 50))
        window.contentView?.addSubview(scroll)
        var told = 0
        let watch = VisibleAreaWatch(scroll, styleNotice: Self.notice) { told += 1 }
        var gone: VisibleAreaWatch? = VisibleAreaWatch(scroll, styleNotice: Self.notice) { told += 100 }
        withExtendedLifetime(gone) {}
        scroll.scrollerStyle = system
        scroll.tile()
        #expect(told == 0)
        NotificationCenter.default.post(name: Self.notice, object: nil)
        gone = nil
        #expect(told == 0)
        await Self.nextTurn()
        #expect(told == 1)
        NotificationCenter.default.post(name: Self.notice, object: nil)
        await Self.nextTurn()
        #expect(told == 1)
        withExtendedLifetime(watch) {}
    }

    // Gone, it tells nothing.
    @Test func aWatchGoneTellsNothing() async {
        let (window, scroll) = scroll(contentHeight: 1000)
        defer { window.close() }
        var told = 0
        var watch: VisibleAreaWatch? = VisibleAreaWatch(scroll, styleNotice: Self.notice) { told += 1 }
        withExtendedLifetime(watch) {}
        watch = nil
        scroll.scrollerStyle = .legacy
        scroll.tile()
        NotificationCenter.default.post(name: Self.notice, object: nil)
        await Self.nextTurn()
        #expect(told == 0)
    }
}
