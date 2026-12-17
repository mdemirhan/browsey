// The pane's filter bar as the tab keeps it: its filters, and whether only a typed name opened it
import BrowseyFoundation

/// The pane's filter bar: whether it shows, the names added to it and the values chosen in its menus. Shown, they
/// narrow every folder the pane goes to; hidden, they are kept and nothing filters. The tab keeps it as it changes
/// (`onChanged`), at once, as quit writes only what the tab last kept.
@MainActor
final class PaneFilterState {
    /// The bar was shown or hidden, or a filter in it changed.
    var onChanged: (() -> Void)?

    /// Set while several changes are made as one (`update`), so the tab hears of them once.
    private var holdingNotice = false

    var filters = PaneFilters() {
        didSet { if !holdingNotice, filters != oldValue { onChanged?() } }
    }

    /// The bar shows only because a name was typed while it was hidden: it goes again when the name ends, unless
    /// something was chosen in it meanwhile.
    var openedByTyping = false {
        didSet { if !holdingNotice, openedByTyping != oldValue { onChanged?() } }
    }

    /// The bar as the tab keeps it, at quit, in a tab view and in a copy of the tab: as it shows, but for a bar that
    /// only a typed name opened, which goes with the name.
    var kept: PaneFilters {
        var kept = filters
        if openedByTyping { kept.isShown = false }
        return kept
    }

    /// `change` made to the filters and to `openedByTyping` together: the tab hears of it once, and only when what it
    /// keeps changed.
    func update(_ change: () -> Void) {
        let before = kept
        let wasHolding = holdingNotice
        holdingNotice = true
        change()
        holdingNotice = wasHolding
        if !wasHolding, kept != before { onChanged?() }
    }
}
