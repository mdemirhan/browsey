// What a pane is asked to go to, and how
import BrowseyFoundation
import Foundation

/// How a navigation treats what is on screen.
struct NavigationOptions: OptionSet, Sendable {
    let rawValue: UInt8

    /// Search results on screen stay (an order, hidden files, a tab coming back): opening a folder puts them away
    /// otherwise.
    static let keepingSearch = NavigationOptions(rawValue: 1 << 0)
    /// The folder is on screen and is only read again: no "Loading…", and a read that fails shows nothing.
    static let quiet = NavigationOptions(rawValue: 1 << 1)
    /// It is read in place, its selection and scroll staying.
    static let keepingSelection = NavigationOptions(rawValue: 1 << 2)
    /// In another order, which shows the lead in its new place, or the top with nothing selected
    /// (`ContentPaneController.show`).
    static let reordered = NavigationOptions(rawValue: 1 << 3)
    /// The folder shows as it was left: its selection and where it was scrolled, as Back does.
    static let restoringView = NavigationOptions(rawValue: 1 << 4)
    /// The pane's first folder counts as gone to (the one step of its history is there already).
    static let arrives = NavigationOptions(rawValue: 1 << 5)
}

/// A folder a pane is asked to go to (`BrowserPane.attemptNavigation`), and how.
struct NavigationRequest {
    typealias HistoryMove = MainWindowController.HistoryMove
    typealias ReadFailure = MainWindowController.ReadFailure

    var path: DiskPath
    var history: HistoryMove = .push
    /// How the sidebar reached it, which decides how its tree follows and which of its rows is selected.
    var open: SidebarOpen = .other
    var cause: NavigationCause
    var options: NavigationOptions = []
    /// What a folder that can't be read does; by default only the sidebar's favorites, locations and links open
    /// anyway.
    var readFailure: ReadFailure?
    /// Go To's: a folder that can't be read leaves the one on screen, and the read's message goes here instead.
    var goToFailure: ((String) -> Void)?
    /// The arrival of a window view's tab this navigation is part of.
    var arrivalID: Int?

    /// The pane follows the disk, or reads its folder again.
    static func followDisk(
        _ path: DiskPath, history: HistoryMove, open: SidebarOpen = .other, readFailure: ReadFailure? = nil,
        options: NavigationOptions = []
    ) -> NavigationRequest {
        NavigationRequest(
            path: path, history: history, open: open, cause: .followingDisk, options: options, readFailure: readFailure)
    }

    /// The folder on screen read again where it stands: the selection, the search results and the place in the history
    /// stay, nothing says "Loading…", and one that is gone doesn't open, so that the folder above can.
    static func reloadInPlace(_ path: DiskPath, open: SidebarOpen) -> NavigationRequest {
        followDisk(
            path, history: .none, open: open, readFailure: .opensUnlessGone,
            options: [.keepingSearch, .quiet, .keepingSelection])
    }

    /// The folder on screen read again in another order or with other items, in place of its step of the history.
    static func reorder(_ path: DiskPath, open: SidebarOpen, reordered: Bool) -> NavigationRequest {
        followDisk(
            path, history: .replace, open: open,
            options: reordered ? [.keepingSearch, .keepingSelection, .reordered] : [.keepingSearch, .keepingSelection])
    }

    /// The pane taken back where a drag's springs took it from, as they took it: a command, its history and sidebar row
    /// put back by the caller once it has opened.
    static func comeBack(to path: DiskPath) -> NavigationRequest {
        NavigationRequest(
            path: path, history: .none, open: SidebarOpen(origin: .alias), cause: .command, options: .restoringView,
            readFailure: .leavesFolderOnScreen)
    }
}
