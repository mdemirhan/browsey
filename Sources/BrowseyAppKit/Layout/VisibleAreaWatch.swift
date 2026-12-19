// What a scroll view shows, as the system's scroll bars leave it
import AppKit

/// Tells its owner each time the area a scroll view shows changes size: the scroll view resized, or a scroller of the
/// legacy style coming or going, as content grows past the view or shrinks back, or as the system's setting changes
/// while the app runs (System Settings ▸ Appearance ▸ Show scroll bars, or a mouse plugged in or out with
/// "Automatically"). A legacy scroller takes its width from the content as it shows, where an overlay one takes none,
/// so whatever sizes the content by the area it is seen in lays it out again here.
///
/// Told too when the scroll view's style changes with no change to the area's size: no scroller shows (content that
/// fits), yet what is laid out for the style (a gutter kept for an overlay scroller, room for a legacy one) changes.
/// The style is heard by its setter (KVO), and by the system's notice that its setting changed, after which it is asked
/// on the next turn: AppKit sets each scroll view's on that notice in an order of its own, and need not do it through
/// the setter.
///
/// Told only when the size or the style really changed, once for each change, on the main thread; nothing after the
/// watch is gone.
@MainActor
final class VisibleAreaWatch {
    private var token: (any NSObjectProtocol)?
    private var styleToken: (any NSObjectProtocol)?
    private var styleWatch: NSKeyValueObservation?
    private var lastSize: NSSize
    private var lastStyle: NSScroller.Style
    private weak var scroll: NSScrollView?
    private let changed: @MainActor () -> Void

    /// `styleNotice`: the system's notice that its setting changed. A test gives one of its own, as the system's is the
    /// whole process's, other tests' views too.
    init(
        _ scroll: NSScrollView,
        styleNotice: Notification.Name = NSScroller.preferredScrollerStyleDidChangeNotification,
        changed: @escaping @MainActor () -> Void
    ) {
        let clip = scroll.contentView
        clip.postsFrameChangedNotifications = true
        lastSize = clip.bounds.size
        lastStyle = scroll.scrollerStyle
        self.scroll = scroll
        self.changed = changed
        token = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: clip, queue: .main
        ) { [weak self, weak clip] _ in
            MainActor.assumeIsolated {
                guard let self, let clip, clip.bounds.size != self.lastSize else { return }
                self.lastSize = clip.bounds.size
                // A change of style that came with it is told with it, not again after.
                if let style = self.scroll?.scrollerStyle { self.lastStyle = style }
                self.changed()
            }
        }
        styleWatch = scroll.observe(\.scrollerStyle) { [weak self] _, _ in
            MainActor.assumeIsolated { self?.styleMayHaveChanged() }
        }
        styleToken = NotificationCenter.default.addObserver(
            forName: styleNotice, object: nil, queue: .main
        ) { [weak self] _ in
            RunLoop.main.perform(inModes: [.common]) {
                MainActor.assumeIsolated { self?.styleMayHaveChanged() }
            }
        }
    }

    private func styleMayHaveChanged() {
        guard let scroll, scroll.scrollerStyle != lastStyle else { return }
        lastStyle = scroll.scrollerStyle
        changed()
    }

    isolated deinit {
        if let token { NotificationCenter.default.removeObserver(token) }
        if let styleToken { NotificationCenter.default.removeObserver(styleToken) }
    }
}

extension NSScrollView {
    /// The width of what the scroll view shows: its own, less a vertical scroller of the legacy style while one shows.
    var visibleWidth: CGFloat { contentView.bounds.width }

    /// The width a vertical scroller of the legacy style takes from the content while it shows; 0 for an overlay one,
    /// which floats over the content.
    var legacyScrollerWidth: CGFloat {
        guard scrollerStyle == .legacy else { return 0 }
        return NSScroller.scrollerWidth(for: verticalScroller?.controlSize ?? .regular, scrollerStyle: .legacy)
    }
}
