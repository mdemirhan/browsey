import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// How a view scrolls, for `RevealKeeper`.
@MainActor
protocol RevealScroller: AnyObject {
    var scrollOrigin: NSPoint { get }
    /// Whether the item at an index is in view as the view is scrolled now.
    func isInView(index: Int) -> Bool
    func bringIntoView(index: Int)
}

/// Keeps one item of a view (the selection's lead, or the item being renamed) in view. The item is brought into view
/// when it becomes the one to show, when it shows up in the list, when another order is chosen, and when asked again
/// (a refused name). When only the list changed around it, it is kept in view if it was in view, and otherwise the list
/// stays where it was scrolled. When the layout changed, it is kept in view unless the list was scrolled since: Back and
/// a tab coming back put back where the list was scrolled. A size step (bigger icons, wider columns) keeps it in view if
/// it was in view just before, and otherwise leaves the list where the step put it, as later layouts do until it is
/// shown again.
@MainActor
final class RevealKeeper {
    /// What asks for the item to be shown: the item by its path as its row spells it.
    struct Ask: Equatable {
        var path: DiskPath?
        var sortKey: String
        var askedAgain: Int
    }

    /// What happened since it last ran. The hook's effect runs on a change of the ask, the list or the layout.
    enum Change {
        case ask, list, layout, listAndLayout
    }

    /// The view just before the change: where it was scrolled, and whether the item was in view. A view whose places
    /// move with the list or its width (Rows, where a place depends on the shapes before it; any grid pushed back as a
    /// wider pane holds more a row) says it, as afterwards the item's old place, or a scroll the change made itself,
    /// would tell wrong.
    struct Before {
        var scroll: NSPoint
        var itemInView: Bool
    }

    private struct Seen {
        var ask: Ask
        /// Where the item stood when last found in the list; nil while it never was.
        var index: Int?
        var scroll: NSPoint
        /// A size step left it out of view on purpose: a layout doesn't bring it back.
        var heldOutOfView = false
    }

    private var seen: Seen?

    /// A new listing (a folder opened, other results): as the view made anew for it, with nothing seen (`key={viewKey}`).
    func forget() { seen = nil }

    /// `keepInView`. `index` is where the item stands in the list the view shows; `before`, the view just before the
    /// change, or nil where its places don't move with it (the List's rows), the item's old place then telling whether
    /// it was in view.
    func keepInView(_ change: Change, ask: Ask, index: Int?, before: Before? = nil, scroller: some RevealScroller) {
        if change == .ask, seen?.ask == ask { return }
        let sameAsk = seen?.ask == ask
        var held = sameAsk && seen?.heldOutOfView == true
        if let index {
            let origin = before?.scroll ?? scroller.scrollOrigin
            let moved = seen.map { abs(origin.x - $0.scroll.x) > 1 || abs(origin.y - $0.scroll.y) > 1 } ?? false
            let reveal: Bool
            if let seen, sameAsk, let seenIndex = seen.index {
                // Kept in view where it was in view.
                let wasInView = before?.itemInView ?? (seenIndex != index && scroller.isInView(index: seenIndex))
                switch change {
                case .list:
                    reveal = wasInView
                case .listAndLayout:
                    let unmoved = !seen.heldOutOfView && !moved
                    reveal = unmoved || wasInView
                case .layout:
                    // A lead the user scrolled to keep in view, the view since made wider or narrower, is kept too.
                    reveal = (!seen.heldOutOfView && !moved) || before?.itemInView == true
                case .ask:
                    reveal = !seen.heldOutOfView && !moved
                }
            } else {
                reveal = true
            }
            if reveal {
                scroller.bringIntoView(index: index)
                held = false
            } else if moved {
                // The user scrolled away from the lead (or back to it): remember whether it sits out of view so a
                // second filter-bar toggle or layout after a quiet row update does not snap back.
                held = !scroller.isInView(index: index)
            }
        }
        seen = Seen(
            ask: ask, index: index ?? (sameAsk ? seen?.index : nil), scroll: scroller.scrollOrigin, heldOutOfView: held)
    }

    /// A size step: the item is brought back into view when `wasInView` (it was in view just before the step), and
    /// otherwise left where the step put it.
    func keepInViewAfterStep(wasInView: Bool, ask: Ask, index: Int?, scroller: some RevealScroller) {
        if wasInView, let index { scroller.bringIntoView(index: index) }
        seen = Seen(
            ask: ask, index: index ?? (seen?.ask == ask ? seen?.index : nil), scroll: scroller.scrollOrigin,
            heldOutOfView: !wasInView && index != nil)
    }
}

extension ContentPaneHost {
    /// What asks a view to show its item. The Compact List follows only the lead: not the item being renamed, nor a
    /// refused name.
    func revealAsk(followingRename: Bool) -> RevealKeeper.Ask {
        let lead = selection.leadPath.map(DiskPath.init)
        let sortKey =
            search.map { "\($0.headerSortKey):\($0.sortDirection.rawValue)" }
            ?? "\(sortBy.rawValue):\(sortDirection.rawValue)"
        guard followingRename else { return RevealKeeper.Ask(path: lead, sortKey: sortKey, askedAgain: revealCount) }
        return RevealKeeper.Ask(
            path: inlineRename?.key ?? lead, sortKey: sortKey,
            askedAgain: (inlineRename?.refusalCount ?? 0) + revealCount)
    }
}
