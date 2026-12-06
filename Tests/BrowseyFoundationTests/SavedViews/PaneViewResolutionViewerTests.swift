// Which view a folder shows and where the Viewer view goes back to: the pane's Viewer view over any folder's view, a
// folder's own Viewer closed for now showing what it closes to, and Icons where nothing says otherwise
import Foundation
import Testing

@testable import BrowseyFoundation

struct PaneViewResolutionViewerTests {
    private func folder(_ view: ExplorerViewMode, closesTo: ExplorerViewMode? = nil) -> FolderViewKeeps {
        FolderViewKeeps(view: view, viewerClosesTo: closesTo)
    }

    // The pane's Viewer view shows over whatever a folder's view keeps, its own Viewer closed for now too; any other
    // view of the pane gives way to the folder's.
    @Test func thePanesViewerShowsOverAnyFoldersView() {
        for kept in ExplorerViewMode.menuOrder {
            for closed in [false, true] {
                #expect(
                    PaneViewResolution.shownView(pane: .viewer, folder: folder(kept), viewerClosed: closed) == .viewer)
            }
        }
        #expect(PaneViewResolution.shownView(pane: .viewer, folder: nil, viewerClosed: false) == .viewer)
        #expect(PaneViewResolution.shownView(pane: .icons, folder: folder(.details), viewerClosed: false) == .details)
        #expect(PaneViewResolution.shownView(pane: .icons, folder: nil, viewerClosed: false) == .icons)
        #expect(PaneViewResolution.shownView(pane: .icons, folder: FolderViewKeeps(), viewerClosed: false) == .icons)
    }

    // A folder's own Viewer shows until it is closed for now, then the view it closes to; one that says none, Icons.
    @Test func aFoldersOwnViewerClosedShowsWhatItClosesTo() {
        let own = folder(.viewer, closesTo: .previewRows)
        #expect(PaneViewResolution.shownView(pane: .list, folder: own, viewerClosed: false) == .viewer)
        #expect(PaneViewResolution.shownView(pane: .list, folder: own, viewerClosed: true) == .previewRows)
        let earlier = try? JSONDecoder().decode(FolderViewKeeps.self, from: Data(#"{"view":"viewer"}"#.utf8))
        #expect(PaneViewResolution.shownView(pane: .list, folder: earlier, viewerClosed: true) == .icons)
        // Closed for now means nothing for a folder whose view isn't the Viewer.
        #expect(PaneViewResolution.shownView(pane: .list, folder: folder(.details), viewerClosed: true) == .details)
    }

    // Leaving the Viewer view shows the folder's own view, or what its own Viewer closes to; with none, the view the
    // pane had before it, never the Viewer; with none of that, Icons.
    @Test func leavingTheViewerShowsTheFoldersViewElseThePanes() {
        #expect(PaneViewResolution.viewAfterViewer(paneBefore: .list, folder: folder(.details)) == .details)
        #expect(
            PaneViewResolution.viewAfterViewer(paneBefore: .list, folder: folder(.viewer, closesTo: .previewGrid))
                == .previewGrid)
        #expect(PaneViewResolution.viewAfterViewer(paneBefore: .list, folder: nil) == .list)
        #expect(PaneViewResolution.viewAfterViewer(paneBefore: .viewer, folder: nil) == .icons)
        #expect(PaneViewResolution.viewAfterViewer(paneBefore: nil, folder: nil) == .icons)
        #expect(PaneViewResolution.paneViewAfterViewer(nil) == FolderViewKeeps.viewerClosesToFirst)
        #expect(FolderViewKeeps.viewerClosesToFirst == .icons)
    }
}
