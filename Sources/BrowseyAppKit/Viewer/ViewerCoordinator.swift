// What a window keeps for its Viewer views, apart from each pane's: Follow between its two panes, the viewers saved
// with the tab, the second pane's viewer ⌘\ closed, the requests waiting on a page, and the folder watch its viewers use
import AppKit
import BrowseyFoundation

/// The latest of a window's requests that wait on a viewer's page to say what it has selected (a right-click on it,
/// ⌘C over it): one begun lets go of those before it, and the window losing the keyboard or closing lets go of all.
struct ViewerPageRequests {
    private var number = 0

    /// A request begun, the ones before it let go: what to check for as its answer comes.
    mutating func begin() -> Int {
        number += 1
        return number
    }

    /// Every request under way is let go.
    mutating func invalidate() {
        number += 1
    }

    /// Whether `request` is still the latest, nothing having let it go.
    func isCurrent(_ request: Int) -> Bool { request == number }
}

/// What a window keeps for its Viewer views, apart from each pane's, and Follow's run of selections: owned by the
/// window (`MainWindowController.viewerCoordinator`).
@MainActor
final class ViewerCoordinator {
    weak var tab: MainWindowController?

    /// How long after the last change of selection the Viewer view following it selects the same items: as long as
    /// the Info panel waits (`InfoMetrics.fetchDelay`), so holding an arrow key reads only where it stops.
    static let followDelay: TimeInterval = 0.08

    /// Counts a Viewer view's following of the other pane, so only the last selection of a run is followed.
    private var followNumber = 0
    private var followTimer: TimerToken?
    /// How the viewers watch their files' folders; nil for FSEvents, a test's fake otherwise.
    var watchFolder: ViewerFileTracking.WatchFolder?
    /// What the window last saved of its panes' viewers (`MainWindowController.viewersChanged`).
    var keptViewers: [ViewerPreference?] = []
    /// The file the second pane showed when ⌘\ closed it, for ⌘\ to bring back with it.
    var closedSecondViewer: ViewerPreference?
    /// The latest right-click on a web page in a viewer, and ⌘C over one.
    var pageRequests = ViewerPageRequests()

    isolated deinit {
        followTimer?.cancel()
    }

    /// The window closes: nothing waiting is followed or answered any more.
    func windowClosing() {
        followNumber += 1
        followTimer?.cancel()
        followTimer = nil
        pageRequests.invalidate()
    }

    /// The selection of `pane` changed: the other pane, in the Viewer view with Follow on, selects the same items
    /// `followDelay` after the last change; in its own folder, gone to first (`MainWindowController.showFollowed`). A
    /// file there with edits not saved is asked about first, as any change of its selection asks; Cancel keeps it.
    func followSelection(of pane: BrowserPane) {
        guard let tab, let follower = tab.follower(of: pane), !tab.mirrors(pane, in: follower) else { return }
        followNumber += 1
        follow(pane, number: followNumber)
    }

    /// The follow of `pane`'s selection numbered `number`, a moment from now, if no later one came meanwhile. While a
    /// question is open (edits not saved), it waits for the answer, so no second question stacks on the first.
    private func follow(_ pane: BrowserPane, number: Int) {
        guard let tab else { return }
        followTimer?.cancel()
        followTimer = tab.clock.schedule(after: Self.followDelay) { [weak self, weak pane] in
            guard let self, let tab = self.tab, let pane, number == self.followNumber else { return }
            self.followTimer = nil
            guard let follower = tab.follower(of: pane) else { return }
            // Either pane asking, or waiting for its save: the selection followed may still be taken back.
            if follower.viewerAsking || pane.viewerAsking || tab.isDialogOpen {
                return self.follow(pane, number: number)
            }
            tab.showFollowed(pane, in: follower)
        }
    }
}
