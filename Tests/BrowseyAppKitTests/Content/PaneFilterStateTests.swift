// The tab hears of the filter bar's changes once, and only when what it keeps changed
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct PaneFilterStateTests {
    @Test func eachChangeAloneIsHeard() {
        let state = PaneFilterState()
        var heard = 0
        state.onChanged = { heard += 1 }
        state.filters.isShown = true
        state.openedByTyping = true
        state.filters.isShown = true
        #expect(heard == 2)
    }

    // A name typed while the bar was hidden shows it, opened by typing: what the tab keeps is the bar hidden, as
    // before, so it hears nothing.
    @Test func changesMadeAsOneAreHeardOnceAndOnlyWhenWhatIsKeptChanged() {
        let state = PaneFilterState()
        var heard = 0
        state.onChanged = { heard += 1 }
        state.update {
            state.filters.isShown = true
            state.openedByTyping = true
        }
        #expect(heard == 0)
        #expect(!state.kept.isShown)
        // Something chosen meanwhile keeps the bar: shown, as the tab now keeps it, heard once.
        state.update {
            state.openedByTyping = false
            state.filters.chosen[.tags] = [FilterValue.tag("Green").id]
        }
        #expect(heard == 1)
        #expect(state.kept.isShown)
    }
}
