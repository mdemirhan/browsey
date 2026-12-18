import Foundation
import Testing

@testable import BrowseyFoundation

// Settings ▸ New windows and tabs open in: the one answer every way a new tab or window opens asks, and a saved tab
// moved to the folder it names.
struct NewWindowsOpenInTests {
    private func tab(_ path: String, view: ExplorerViewMode = .list, viewer: ViewerPreference? = nil)
        -> OpenTabPreference
    {
        OpenTabPreference(
            path: DiskPath(path), treeRootPath: "/Users/demo", favoritePath: DiskPath(path), viewMode: view,
            searchViewMode: .details,
            sortBy: .size, sortDirection: .desc, includeHidden: true, foldersFirst: true, favoritesExpanded: true,
            locationsExpanded: true, viewer: viewer)
    }

    @Test func currentFolderNamesNoFolderAndHomeAndOtherNameTheirs() {
        var preferences = AppPreferences.defaults()
        #expect(preferences.newWindowsFolderPath(home: "/Users/demo") == nil)
        preferences.newWindowsOpenIn = .home
        #expect(preferences.newWindowsFolderPath(home: "/Users/demo") == "/Users/demo")
        // Other before a folder is chosen opens as Current Folder.
        preferences.newWindowsOpenIn = .other
        #expect(preferences.newWindowsFolderPath(home: "/Users/demo") == nil)
        preferences.newWindowsFolder = "/Volumes/Work/Jobs"
        #expect(preferences.newWindowsFolderPath(home: "/Users/demo") == "/Volumes/Work/Jobs")
        // The folder chosen is kept while another choice is made.
        preferences.newWindowsOpenIn = .currentFolder
        #expect(preferences.newWindowsFolderPath(home: "/Users/demo") == nil)
        #expect(preferences.newWindowsFolder == "/Volumes/Work/Jobs")
    }

    @Test func aSavedTabMovedToAnotherFolderKeepsItsViewAndDropsItsFavorite() {
        let saved = tab("/Users/demo/Projects")
        let moved = saved.opening("/Users/demo", leavesViewer: true)
        #expect(moved.path == "/Users/demo")
        #expect(moved.favoritePath == nil)
        #expect(moved.viewMode == .list && moved.sortBy == .size && moved.sortDirection == .desc)
        #expect(moved.includeHidden)
        #expect(moved.treeRootPath == "/Users/demo")
        // On its own folder it is as it was, favorite and all.
        #expect(saved.opening("/Users/demo/Projects", leavesViewer: true) == saved)
    }

    @Test func aSavedTabInTheViewerOnAnotherFolderFollowsCloseTheViewer() {
        let viewer = ViewerPreference(path: "/Users/demo/Projects/a.jpg", before: .previewGrid)
        let saved = tab("/Users/demo/Projects", view: .viewer, viewer: viewer)
        let left = saved.opening("/Users/demo", leavesViewer: true)
        #expect(left.viewMode == .previewGrid)
        #expect(left.viewer == nil)
        let kept = saved.opening("/Users/demo", leavesViewer: false)
        #expect(kept.viewMode == .viewer)
        #expect(kept.viewer == ViewerPreference(path: nil, before: .previewGrid))
        // On its own folder it stays on its file.
        #expect(saved.opening("/Users/demo/Projects", leavesViewer: true).viewer == viewer)
    }

    // A folder whose view is the Viewer saves the pane's own view with the Viewer beside it: moved, it keeps no file,
    // which would send the tab back to that file's folder as it opens.
    @Test func aSavedTabInItsFoldersViewerKeepsNoFileOnAnotherFolder() {
        let viewer = ViewerPreference(path: "/Users/demo/Photos/cat.jpg", before: .icons)
        let saved = tab("/Users/demo/Photos", view: .icons, viewer: viewer)
        let left = saved.opening("/Users/demo", leavesViewer: true)
        #expect(left.viewMode == .icons)
        #expect(left.viewer == nil)
        let kept = saved.opening("/Users/demo", leavesViewer: false)
        #expect(kept.viewMode == .viewer)
        #expect(kept.viewer == ViewerPreference(path: nil, before: .icons))
    }
}
