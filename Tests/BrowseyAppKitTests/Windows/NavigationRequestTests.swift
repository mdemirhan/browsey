// What each kind of navigation asks of the pane
import Testing

@testable import BrowseyAppKit

@MainActor
struct NavigationRequestTests {
    // Read again in place: nothing moves in the history, the search results, the selection and the scroll stay, no
    // "Loading…" shows, and a folder gone doesn't open, so that the one above can.
    @Test func aReloadInPlaceKeepsWhatIsOnScreen() {
        let request = NavigationRequest.reloadInPlace("/p/a", open: SidebarOpen(origin: .alias))
        #expect(request.path == "/p/a" && request.cause == .followingDisk)
        guard case .none = request.history else {
            Issue.record("history \(request.history)")
            return
        }
        #expect(request.options == [.keepingSearch, .quiet, .keepingSelection])
        guard case .opensUnlessGone = request.readFailure else {
            Issue.record("readFailure")
            return
        }
        #expect(request.open.origin == .alias)
    }

    // A new order replaces the folder's step of the history, keeping the search results and the selection; only a
    // change of order says so.
    @Test func aReorderReplacesItsStepAndSaysWhetherTheOrderChanged() {
        let reordered = NavigationRequest.reorder("/p/a", open: .other, reordered: true)
        guard case .replace = reordered.history else {
            Issue.record("history \(reordered.history)")
            return
        }
        #expect(reordered.options == [.keepingSearch, .keepingSelection, .reordered])
        #expect(reordered.cause == .followingDisk && reordered.readFailure == nil)
        let same = NavigationRequest.reorder("/p/a", open: .other, reordered: false)
        #expect(same.options == [.keepingSearch, .keepingSelection])
    }

    // Undoing a drag's springs is a command, which asks about unsaved edits, and leaves the folder on screen where
    // the folder can't be read.
    @Test func comingBackIsACommandThatLeavesTheFolderOnScreenWhereItCantBeRead() {
        let request = NavigationRequest.comeBack(to: "/p/a")
        #expect(request.cause == .command && request.options == .restoringView)
        guard case .none = request.history else {
            Issue.record("history \(request.history)")
            return
        }
        guard case .leavesFolderOnScreen = request.readFailure else {
            Issue.record("readFailure")
            return
        }
        #expect(request.open.origin == .alias)
    }

    // Following the disk asks nothing and keeps nothing it isn't told to.
    @Test func followingTheDiskTakesOnlyWhatItIsGiven() {
        let request = NavigationRequest.followDisk("/p/a", history: .replace)
        #expect(request.cause == .followingDisk && request.options.isEmpty && request.readFailure == nil)
        #expect(request.open == .other && request.goToFailure == nil && request.arrivalID == nil)
    }
}
