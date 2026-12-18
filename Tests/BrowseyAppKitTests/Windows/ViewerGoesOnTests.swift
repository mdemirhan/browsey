// The Viewer view goes on wherever the pane goes: the tree, the path bar, a folder's card,
// Enclosing Folder, Back and Forward; but a folder whose own view keeps another view shows it, the Viewer left as Esc
// leaves it, unless the pane goes there to show a file (Follow, Open in Other Pane, a Markdown
// link). Esc goes back to the view the pane had before it, never to one a folder's view showed on the way; new panes,
// tabs and windows go back to the same. Search results' Viewer view is theirs alone: a folder
// gone to from them, or the folder they cover once they are cleared, shows the pane's own view, and leaving the
// Viewer over them leaves their own view as it was. All this is with Settings → General ▸ Close the Viewer when opening
// another folder off; on, as at first, every folder shows as if the Viewer was left there, a file shown in its
// folder still keeping it.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerGoesOnTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            guard let resolved = realpath(harness.folder.path, nil) else { return harness.folder.path + "/" + name }
            defer { free(resolved) }
            let folder = String(cString: resolved)
            return name.isEmpty ? folder : folder + "/" + name
        }

        /// A tab on the harness's folder, in Icons, with two pictures in it and one in each of Alpha and Beta, and a
        /// folder Inner inside Alpha with a picture of its own; Close the Viewer when opening another folder off.
        private func opened(_ harness: ExplorerHarness) async throws -> MainWindowController {
            try FileManager.default.createDirectory(
                at: harness.folder.appending("Alpha/Inner"), withIntermediateDirectories: true)
            for (index, place) in ["p1.jpg", "p2.jpg", "Alpha/a.jpg", "Alpha/Inner/i.jpg", "Beta/b.jpg"].enumerated() {
                let color: TestPictures.Color = [.blue, .green, .red][index % 3]
                try TestPictures.writeJPEG(width: 60, height: 40, color: color, to: harness.folder.appending(place))
            }
            let tab = try await harness.open()
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = false }
            tab.perform(.refreshOrApplySearchSort)
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "p2.jpg"))) != nil })
            tab.perform(.viewAsIcons)
            return tab
        }

        /// The pane in `folder`, once every navigation asked of it has settled (counted as it is asked, before its
        /// read starts).
        @discardableResult
        private func arrive(_ tab: MainWindowController, at folder: String) async -> Bool {
            let pane = tab.activePane
            await withCheckedContinuation { (done: CheckedContinuation<Void, Never>) in
                pane.whenNavigationSettles { done.resume() }
            }
            return samePath(pane.shownFolderPath, folder) && pane.loaded
        }

        /// `folder` given a view of its own that keeps `view`, covering its subfolders where `subfolders`, saved; the
        /// pane goes back to where it was.
        private func giveView(
            _ view: ExplorerViewMode, to folder: String, subfolders: Bool = false, in tab: MainWindowController
        ) async {
            let pane = tab.activePane
            let back = pane.shownFolderPath?.string ?? ""
            if !samePath(back, folder) {
                tab.go(to: DiskPath(folder))
                #expect(await arrive(tab, at: folder))
            }
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(view) }
            if subfolders { pane.setFolderViewSubfolders(true) }
            tab.perform(.updateFolderView)
            #expect(pane.shownFolderView?.isOwnSaved == true && pane.shownFolderView?.hasUnsavedChanges == false)
            if !samePath(back, folder) {
                tab.go(to: DiskPath(back))
                #expect(await arrive(tab, at: back))
            }
        }

        // The Viewer view chosen by ⌘6 in a folder that keeps a view of its own is the pane's view, so it goes on into
        // a folder with none: the case where it was lost, the pane's own view never having become the Viewer.
        @Test func commandSixInAFolderWithItsOwnViewGoesOnIntoOneWithout() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            await giveView(.previewRows, to: real(harness, "Alpha"), in: tab)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.shownViewMode == .previewRows)
            pane.content.select(paths: [real(harness, "Alpha/a.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && pane.shownFolderView?.hasUnsavedChanges == false)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer && tab.viewerInView != nil)
            // Esc in Beta: the view the pane had, Icons; not Alpha's Preview Rows.
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .icons && pane.viewMode == .icons)
        }

        // Every way into a folder whose own view keeps another view leaves the Viewer view there, the pane going back
        // to its own view: the tree (a folder gone to), a folder's card (Open, Return),
        // Enclosing Folder, Back and Forward.
        @Test func everyWayIntoAFolderWithItsOwnViewLeavesTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let root = real(harness)
            let alpha = real(harness, "Alpha")
            let inner = real(harness, "Alpha/Inner")
            // Alpha and every folder in it in Preview Grid; the folder on screen in List.
            await giveView(.previewGrid, to: alpha, subfolders: true, in: tab)
            await giveView(.details, to: root, in: tab)
            #expect(pane.shownViewMode == .details)
            /// The Viewer view chosen again, then left on arriving in `folder`, which shows `view`.
            func leaves(at folder: String, showing view: ExplorerViewMode) async {
                #expect(await arrive(tab, at: folder))
                #expect(pane.content.mode == view && tab.viewerInView == nil)
                #expect(pane.viewMode == .icons && pane.shownFolderView?.hasUnsavedChanges == false)
            }
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            #expect(tab.viewFile())
            #expect(pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)

            // The folder's card's Open, into Alpha.
            pane.content.select(paths: [DiskPath(alpha)])
            #expect(await waitUntil { tab.viewerInView?.shownCard == .folder })
            tab.runCardAction(.folder, on: DiskPath(alpha))
            await leaves(at: alpha, showing: .previewGrid)
            // Return on a folder selected, into Inner, which takes Alpha's view.
            pane.content.select(paths: [DiskPath(inner)])
            tab.perform(.viewAsViewer)
            #expect(pane.content.mode == .viewer)
            tab.perform(.openSelection)
            await leaves(at: inner, showing: .previewGrid)
            // Enclosing Folder, then Back and Forward.
            tab.perform(.viewAsViewer)
            tab.perform(.goEnclosingFolder)
            await leaves(at: alpha, showing: .previewGrid)
            tab.perform(.viewAsViewer)
            tab.perform(.goBack)
            await leaves(at: inner, showing: .previewGrid)
            tab.perform(.viewAsViewer)
            tab.perform(.goForward)
            await leaves(at: alpha, showing: .previewGrid)
            // The tree: a folder gone to as the sidebar sends it.
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(root))
            await leaves(at: root, showing: .details)
            // Beta, with no view of its own: the pane's Icons, the Viewer not coming back.
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .icons)
        }

        // A folder with no view of its own, or whose view is the Viewer, keeps the pane's Viewer view; one that keeps
        // only other settings (the order) does too.
        @Test func aFolderWithoutAViewOfItsOwnKeepsTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let alpha = real(harness, "Alpha")
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            pane.setFolderViewKeeps(.sort, true)
            tab.perform(.updateFolderView)
            #expect(pane.shownFolderView?.isOwnSaved == true && pane.shownFolderView?.saved.view == nil)
            tab.go(to: DiskPath(real(harness)))
            #expect(await arrive(tab, at: real(harness)))
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
        }

        // A file shown in a folder whose own view keeps another view keeps the Viewer view there: Open in Other Pane
        // sends a file to a pane in the Viewer view, which goes to its folder and shows it.
        @Test func aFileShownInAFolderWithItsOwnViewKeepsTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let alpha = real(harness, "Alpha")
            await giveView(.details, to: alpha, in: tab)
            let source = tab.activePane
            let other = tab.openSecondPane()
            #expect(await waitUntil { other.firstReadFinished && !other.isNavigating })
            tab.focusPane(other)
            tab.perform(.viewAsViewer)
            #expect(other.viewMode == .viewer)
            tab.focusPane(source)
            let file = real(harness, "Alpha/a.jpg")
            tab.openFileInOtherPane(DiskPath(file))
            #expect(await waitUntil { samePath(other.shownFolderPath, alpha) && !other.isNavigating })
            #expect(await waitUntil { (tab.viewerOfView(in: other)?.path?.string ?? "") == file })
            #expect(other.content.mode == .viewer && other.viewMode == .viewer && other.showingFileIn == nil)
            #expect(other.viewAfterViewer == .details)
        }

        // With Close the Viewer when opening another folder, a folder with no view of its own shows the view the pane
        // had before the Viewer, and the next folder too; one whose own view is the Viewer still shows it.
        @Test func theSettingLeavesTheViewerInEveryFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let inner = real(harness, "Alpha/Inner")
            await giveView(.viewer, to: inner, in: tab)
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.content.mode == .icons && pane.viewMode == .icons && tab.viewerInView == nil)
            tab.go(to: DiskPath(inner))
            #expect(await arrive(tab, at: inner))
            #expect(pane.content.mode == .viewer)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .icons && pane.viewMode == .icons)
            // Off, the Viewer goes on into a folder with no view.
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = false }
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
        }

        // With the setting on, the folder on screen renamed is the same folder still: the pane follows it in the Viewer.
        @Test func theSettingKeepsTheViewerWhenItsFolderIsRenamed() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            let alpha = real(harness, "Alpha")
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            pane.content.select(paths: [real(harness, "Alpha/a.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            #expect(pane.content.mode == .viewer)
            let renamed = real(harness, "Alpha Renamed")
            try FileManager.default.moveItem(atPath: alpha, toPath: renamed)
            pane.followOnScreen([PathMove(from: DiskPath(alpha), to: DiskPath(renamed))])
            #expect(await arrive(tab, at: renamed))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
        }

        // With the setting on, a file sent to the other pane is still shown there in its Viewer view.
        @Test func theSettingKeepsTheViewerForAFileShownInItsFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            let source = tab.activePane
            let other = tab.openSecondPane()
            #expect(await waitUntil { other.firstReadFinished && !other.isNavigating })
            tab.focusPane(other)
            tab.perform(.viewAsViewer)
            tab.focusPane(source)
            let file = real(harness, "Alpha/a.jpg")
            tab.openFileInOtherPane(DiskPath(file))
            #expect(await waitUntil { samePath(other.shownFolderPath, real(harness, "Alpha")) && !other.isNavigating })
            #expect(await waitUntil { (tab.viewerOfView(in: other)?.path?.string ?? "") == file })
            #expect(other.content.mode == .viewer && other.viewMode == .viewer)
        }

        // The Viewer left in a folder with a view of its own goes back to the view the pane had, never to the one that
        // folder showed: no view of a folder leaks into the pane's own.
        @Test func leftInAFolderWithItsOwnViewThePaneGoesBackToItsOwn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            await giveView(.details, to: real(harness, "Alpha"), in: tab)
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.content.mode == .details && pane.viewMode == .icons && tab.viewerInView == nil)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .icons && pane.viewMode == .icons)
        }

        // A folder whose own view is the Viewer brings it; left for a folder with none, the Viewer goes on as the
        // pane's view, going back to the pane's own; and back in that folder, its own Viewer again.
        @Test func aFoldersOwnViewerGoesOnAsThePanes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let alpha = real(harness, "Alpha")
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: .previewRows) }
            tab.perform(.updateFolderView)
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .icons)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .icons)
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            #expect(pane.content.mode == .viewer && pane.viewMode == .icons && pane.viewAfterViewer == .previewRows)
        }

        // Another view chosen in the Viewer view, in a folder with a view of its own, is that folder's on screen, as
        // in any view, and the pane goes back to the view it had: the Viewer left doesn't come back in the next
        // folder.
        @Test func anotherViewChosenLeavesTheViewerForGood() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            await giveView(.details, to: real(harness, "Alpha"), in: tab)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            tab.perform(.viewAsViewer)
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
            tab.perform(.viewAsPreviewGrid)
            #expect(pane.content.mode == .previewGrid && pane.shownFolderView?.unsaved == [.view])
            #expect(pane.viewMode == .icons)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .icons)
        }

        /// Search results for "jpg" (Alpha/a.jpg and Beta/b.jpg) shown in the Viewer view chosen over them, from the
        /// harness's folder in `folderView`; the view they showed in before it.
        @discardableResult
        private func resultsInTheViewer(
            _ tab: MainWindowController, from folderView: ExplorerViewMode = .icons
        ) async throws -> ExplorerViewMode {
            let pane = tab.activePane
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["Alpha/a.jpg", "Beta/b.jpg"], false, false) }
            tab.search.session.submit("jpg")
            try #require(await waitUntil { pane.searchStore?.showsResults == true && pane.content.entries.count == 2 })
            let before = pane.searchViewMode
            pane.content.select(paths: [DiskPath(pane.content.entries[0].path.string)])
            tab.perform(.viewAsViewer)
            #expect(pane.searchViewMode == .viewer && pane.searchViewBeforeViewer == before)
            #expect(pane.viewMode == folderView, "a view chosen over the results leaves the folder's as it was")
            return before
        }

        // The Viewer view chosen over search results stays theirs: a folder gone to from them shows in its own view,
        // the pane's, and Back brings the results back in the Viewer view.
        @Test func theResultsViewerStaysWithThem() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            try await resultsInTheViewer(tab)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.searchStore?.showsResults == false && pane.content.mode == .icons && pane.viewMode == .icons)
            #expect(tab.viewerInView == nil)
            #expect(pane.searchViewMode == .viewer, "the results' own view is theirs")
            tab.perform(.goBack)
            #expect(await waitUntil { pane.searchStore?.showsResults == true && !pane.isNavigating })
            #expect(pane.content.mode == .viewer && pane.viewMode == .icons)
        }

        // The Viewer view gone into from the results, Back to them, Esc there, then a folder gone to from them: the
        // folder shows in the pane's own view, as the Viewer was the results' alone and was left.
        @Test func aFolderAfterTheResultsViewerWasLeftShowsThePanesView() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsList)
            let before = try await resultsInTheViewer(tab, from: .list)
            pane.content.select(paths: [real(harness, "Beta/b.jpg")].map(DiskPath.init))
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            tab.perform(.goBack)
            #expect(await waitUntil { pane.searchStore?.showsResults == true && !pane.isNavigating })
            #expect(pane.content.mode == .viewer)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == before && pane.searchViewMode == before)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.content.mode == .list && pane.viewMode == .list && tab.viewerInView == nil)
        }

        // The pane's own Viewer view, under results shown in their own view, goes on into a folder gone to from them,
        // as it would from the folder: it is the pane's view, not theirs.
        @Test func thePanesOwnViewerGoesOnFromTheResults() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["Alpha/a.jpg", "Beta/b.jpg"], false, false) }
            tab.search.session.submit("jpg")
            #expect(await waitUntil { pane.searchStore?.showsResults == true && pane.content.entries.count == 2 })
            #expect(pane.content.mode != .viewer)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)
        }

        // A search cleared while its results show in the Viewer view brings the folder back in the view it had before
        // the search, as in every other view; the results' own view stays the Viewer for the next search.
        @Test func clearingASearchInTheViewerGivesTheFoldersViewBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            try await resultsInTheViewer(tab)
            tab.search.session.clearCommittedSearch()
            #expect(await waitUntil { pane.searchStore?.showsResults == false })
            #expect(pane.content.mode == .icons && pane.viewMode == .icons && tab.viewerInView == nil)
            #expect(pane.searchViewMode == .viewer)
        }

        // Reveal in Folder over search results in the Viewer view opens the result's folder in the view the pane goes
        // back to, the result selected, and leaves the results' own view as it was: the Viewer still.
        @Test func revealInFolderOverResultsLeavesTheirViewAsItWas() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["Beta/b.jpg"], false, false) }
            tab.search.session.submit("b")
            try #require(await waitUntil { pane.searchStore?.showsResults == true && pane.content.entries.count == 1 })
            pane.content.select(paths: [DiskPath(pane.content.entries[0].path.string)])
            #expect(tab.viewFile())
            let appBefore = tab.preferences.searchViewMode
            #expect(pane.searchViewMode == .viewer && appBefore == .viewer)
            tab.revealFileShown(DiskPath(pane.content.entries[0].path.string))
            // Reveal looks the folder up on the disk first, then goes there.
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Beta")) })
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(await waitUntil { pane.content.mode == .icons && tab.viewerInView == nil })
            #expect(pane.content.selection.paths == [DiskPath(real(harness, "Beta/b.jpg"))])
            #expect(pane.searchViewMode == .viewer && tab.preferences.searchViewMode == appBefore)
            #expect(pane.viewMode == .icons)
        }

        // A tab view that starts in the Viewer makes it the pane's view, going back to its Closes To, and is left in a
        // folder that keeps a view of its own, as ⌘6's is.
        @Test func aTabViewsViewerIsLeftAsCommandSixs() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            await giveView(.details, to: real(harness, "Alpha"), in: tab)
            let keeps = TabViewKeeps(
                panes: 1, pane: PaneKeeps(view: FolderViewKeeps(view: .previewGrid), opensViewer: true))
            tab.updatePreferences { $0.tabViews = [TabView(id: "v", name: "V", keeps: keeps)] }
            tab.applyTabView(id: "v")
            #expect(await waitUntil { tab.viewerInView != nil })
            #expect(pane.viewMode == .viewer && pane.viewBeforeViewer == .previewGrid)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await arrive(tab, at: real(harness, "Alpha")))
            #expect(pane.content.mode == .details && pane.viewMode == .previewGrid && tab.viewerInView == nil)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .previewGrid)
        }

        // A new tab, and a second pane, from a pane in the Viewer view start in it on its selection, showing the same
        // file, going back to the view that pane goes back to.
        @Test func newTabsAndPanesGoBackToTheSameView() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsPreviewRows)
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            #expect(tab.viewFile())
            #expect(pane.viewBeforeViewer == .previewRows)

            let group = try #require(tab.group)
            group.openNewTab(from: tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            let copy = try #require(group.tabs.first { $0 !== tab })
            copy.servicesOverride = tab.servicesOverride
            let copied = copy.activePane
            #expect(await waitUntil { copied.firstReadFinished && !copied.isNavigating })
            #expect(copied.viewMode == .viewer && copied.viewBeforeViewer == .previewRows)
            let shown = real(harness, "p1.jpg")
            #expect(
                copied.content.selection.paths == [DiskPath(shown)] && copy.viewerOfView(in: copied)?.follows != true)
            #expect(await waitUntil { (copy.viewerOfView(in: copied)?.path?.string ?? "") == shown })
            #expect(await copy.closeViewer(in: copied))
            #expect(copied.content.mode == .previewRows)

            let second = tab.openSecondPane()
            #expect(await waitUntil { second.firstReadFinished && !second.isNavigating })
            #expect(second.viewMode == .viewer && second.viewBeforeViewer == .previewRows)
            #expect(second.content.selection.paths == [DiskPath(shown)])
            #expect(await waitUntil { (tab.viewerOfView(in: second)?.path?.string ?? "") == shown })
        }

        // A pane whose Viewer view is under search results shown in their own view keeps it in what is saved: it
        // comes back in the Viewer view over its folder, going back to the view it had.
        @Test func thePanesViewerUnderResultsIsSaved() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsPreviewGrid)
            tab.perform(.viewAsViewer)
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["p1.jpg"], false, false) }
            tab.search.session.submit("p")
            #expect(await waitUntil { pane.searchStore?.showsResults == true })
            #expect(pane.content.mode != .viewer)
            let saved = try #require(tab.savedViewer(of: pane))
            #expect(saved.path == nil && saved.before == .previewGrid && !saved.follows)
        }

        // The folder on screen renamed is the same folder still: the Viewer its view brought, closed for now, stays
        // closed, where the folder going elsewhere would open it again.
        @Test func aFolderRenamedKeepsItsViewerClosed() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            // The folder above keeps the Viewer for every folder in it, so Alpha has it under either name.
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: .previewRows) }
            pane.setFolderViewSubfolders(true)
            tab.perform(.updateFolderView)
            #expect(await tab.closeViewer(in: pane))
            let alpha = real(harness, "Alpha")
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            #expect(pane.content.mode == .viewer && pane.viewMode == .icons)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.viewerClosed && pane.content.mode == .previewRows)
            let renamed = real(harness, "Alpha Renamed")
            try FileManager.default.moveItem(atPath: alpha, toPath: renamed)
            pane.followOnScreen([PathMove(from: DiskPath(alpha), to: DiskPath(renamed))])
            #expect(await arrive(tab, at: renamed))
            #expect(pane.viewerClosed && pane.content.mode == .previewRows && tab.viewerInView == nil)
            // Gone to as another folder, its Viewer opens again.
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer)
        }

        // With no view before it (a pane that only ever showed the Viewer), Esc goes to Icons, as a new window starts.
        @Test func withNoViewBeforeItEscGoesToIcons() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsViewer)
            pane.viewBeforeViewer = nil
            tab.perform(.viewAsList)
            #expect(pane.viewMode == .list)
            tab.perform(.viewAsViewer)
            pane.viewBeforeViewer = nil
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .icons && pane.viewMode == .icons)
        }

        // Remember View, or Save in Folder View Options, after the Viewer came into the folder and was left there,
        // keep the view chosen: the Viewer left doesn't come back over it.
        @Test func savingAFoldersViewAfterLeavingTheViewerKeepsItLeft() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let alpha = real(harness, "Alpha")
            let beta = real(harness, "Beta")
            pane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            #expect(pane.content.mode == .viewer)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .icons)
            tab.perform(.rememberFolderView)
            #expect(pane.content.mode == .icons && pane.viewMode == .icons, "Remember View")
            #expect(pane.folderViews.views.own(DiskPath(alpha))?.keeps.view == .icons)
            // Another view chosen first, then remembered: the folder keeps it, and the pane goes back to the view its
            // Viewer went back to, as a setting a folder starts to keep is given back to the pane.
            let gamma = real(harness, "Gamma")
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(gamma))
            #expect(await arrive(tab, at: gamma))
            #expect(await tab.closeViewer(in: pane))
            tab.perform(.viewAsList)
            #expect(pane.viewMode == .list)
            tab.perform(.rememberFolderView)
            #expect(pane.folderViews.views.own(DiskPath(gamma))?.keeps.view == .list && pane.content.mode == .list)
            #expect(pane.viewMode == .icons, "the pane's own, as the Viewer went back to")
            // Save in Folder View Options: the View kept and List chosen there, over the Viewer come into the folder.
            tab.perform(.viewAsViewer)
            tab.go(to: DiskPath(beta))
            #expect(await arrive(tab, at: beta))
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.details) }
            #expect(await waitUntil { pane.content.mode == .details })
            tab.perform(.updateFolderView)
            #expect(pane.content.mode == .details && pane.viewMode == .icons, "Save")
            tab.go(to: DiskPath(root(harness)))
            #expect(await arrive(tab, at: root(harness)))
            #expect(pane.content.mode == .icons)
        }

        private func root(_ harness: ExplorerHarness) -> String { real(harness) }

        // With the setting off, ⌘-click's Open in New Tab from the Viewer view starts the tab in it, going back to the
        // same view; and from a folder whose own view brought the Viewer, a new tab on another folder starts in the
        // Viewer too, as the pane would going there.
        @Test func aTabOpenedOnAnotherFolderFromTheViewerStartsInIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let group = try #require(tab.group)
            tab.perform(.viewAsPreviewRows)
            tab.perform(.viewAsViewer)
            group.openTab(path: DiskPath(real(harness, "Beta")), from: tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            let opened = try #require(group.tabs.first { $0 !== tab })
            opened.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { opened.activePane.loaded && !opened.activePane.isNavigating })
            #expect(opened.activePane.viewMode == .viewer && opened.activePane.viewBeforeViewer == .previewRows)
            // A folder whose own view is the Viewer, the pane in Icons.
            #expect(await tab.closeViewer(in: pane))
            tab.perform(.viewAsIcons)
            let alpha = real(harness, "Alpha")
            tab.go(to: DiskPath(alpha))
            #expect(await arrive(tab, at: alpha))
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: .previewGrid) }
            tab.perform(.updateFolderView)
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .icons)
            #expect(tab.savedViewer(of: pane)?.before == .icons, "the pane's own view, not an older one")
            group.openTab(path: DiskPath(real(harness, "Gamma")), from: tab)
            #expect(await waitUntil { group.tabs.count == 3 })
            let third = try #require(group.tabs.first { $0 !== tab && $0 !== opened })
            third.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { third.activePane.loaded && !third.activePane.isNavigating })
            #expect(third.activePane.viewMode == .viewer && third.activePane.viewBeforeViewer == .icons)
        }

        // With Close the Viewer when opening another folder on, a tab or window opened from the Viewer on another folder
        // (Open in New Tab or Window, a folder from another app) starts in the view the pane had before the Viewer, and
        // a folder whose own view is the Viewer still shows it; one on the pane's own folder, or opened to show an item
        // in its folder (a file from another app), starts in the Viewer.
        @Test func theSettingStartsATabOnAnotherFolderOutsideTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let group = try #require(tab.group)
            let inner = real(harness, "Alpha/Inner")
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = true }
            await giveView(.viewer, to: inner, in: tab)
            tab.perform(.viewAsPreviewRows)
            tab.activePane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
            tab.perform(.viewAsViewer)
            #expect(tab.activePane.viewMode == .viewer)
            func openedTab(_ path: String, _ item: OpenedItem? = nil) async throws -> BrowserPane {
                let before = group.tabs.count
                group.openTab(path: DiskPath(path), from: tab, openedItem: item)
                // Given this harness's services before its first folder is read, which reads the folder's view.
                let opened = try #require(group.selected)
                opened.servicesOverride = tab.servicesOverride
                #expect(opened !== tab && group.tabs.count == before + 1)
                opened.ensureLoaded()
                #expect(await waitUntil { opened.activePane.firstReadFinished && !opened.activePane.isNavigating })
                group.select(tab)
                return opened.activePane
            }
            let beta = try await openedTab(real(harness, "Beta"))
            #expect(beta.viewMode == .previewRows && beta.content.mode == .previewRows)
            // A folder opened from another app.
            let fromApp = try await openedTab(real(harness, "Beta"), .folder)
            #expect(fromApp.viewMode == .previewRows && fromApp.content.mode == .previewRows)
            let own = try await openedTab(inner)
            #expect(own.viewMode == .previewRows, "the pane's own")
            #expect(own.content.mode == .viewer, "the folder's own view")
            let same = try await openedTab(real(harness))
            #expect(same.viewMode == .viewer && same.viewBeforeViewer == .previewRows)
            let file = try await openedTab(real(harness, "Beta"), .selecting([DiskPath(real(harness, "Beta/b.jpg"))]))
            #expect(file.viewMode == .viewer && file.viewBeforeViewer == .previewRows)
            // A folder opened in a new window, the same.
            group.openNewWindow(from: tab, path: DiskPath(real(harness, "Beta")))
            let window = try #require(harness.windows.newestGroup?.selected)
            window.servicesOverride = tab.servicesOverride
            #expect(harness.windows.count == 2)
            window.ensureLoaded()
            #expect(await waitUntil { window.activePane.firstReadFinished && !window.activePane.isNavigating })
            #expect(window.activePane.viewMode == .previewRows)
            // Off, a tab on another folder starts in the Viewer.
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = false }
            let off = try await openedTab(real(harness, "Beta"))
            #expect(off.viewMode == .viewer && off.viewBeforeViewer == .previewRows)
        }

        // A session an earlier version saved as a passing look (the pane's view another, a Viewer kept with it) comes
        // back with the Viewer as the pane's view, going back to the pane's own view, not to the view saved before it,
        // which may have been a folder's.
        @Test func anEarlierLookComesBackAsThePanesViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            #expect(pane.viewMode == .icons)
            tab.restoreViewer(ViewerPreference(path: DiskPath(real(harness, "p1.jpg")), before: .previewGrid), in: pane)
            #expect(pane.viewMode == .viewer && pane.viewBeforeViewer == .icons && pane.content.mode == .viewer)
            #expect(await waitUntil { (tab.viewerInView?.path?.string ?? "") == real(harness, "p1.jpg") })
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .icons)
        }

        // Search results shown in the Viewer over a folder in Icons: a tab view saved then keeps the folder's Icons,
        // not the results' Viewer.
        @Test func aTabViewSavedOverTheResultsViewerKeepsTheFoldersView() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["p1.jpg"], false, false) }
            tab.search.session.submit("p")
            try #require(await waitUntil { pane.searchStore?.showsResults == true && !pane.content.entries.isEmpty })
            pane.content.select(paths: [DiskPath(pane.content.entries[0].path.string)])
            tab.perform(.viewAsViewer)
            #expect(pane.content.mode == .viewer && pane.viewMode == .icons)
            let state = pane.tabViewState
            #expect(state.settings.view == .icons && !state.viewerInPlace && state.viewer == nil)
        }

        // A folder's own Viewer doesn't go on into a folder that takes another view from above; ⌘6 there, then a Save,
        // keeps the Viewer as the pane's, and the next folder, with no view of its own, stays in it.
        @Test func savingInAViewerChosenInAFolderWithAViewFromAboveKeepsIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let alpha = real(harness, "Alpha")
            let inner = real(harness, "Alpha/Inner")
            // Alpha keeps List for every folder in it; the folder on screen keeps the Viewer.
            await giveView(.details, to: alpha, subfolders: true, in: tab)
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: .icons) }
            tab.perform(.updateFolderView)
            tab.perform(.viewAsList)
            #expect(pane.shownFolderView?.unsaved == [.view])
            tab.perform(.revertFolderView)
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .icons)
            tab.go(to: DiskPath(inner))
            #expect(await arrive(tab, at: inner))
            #expect(pane.content.mode == .details && pane.viewMode == .icons && tab.viewerInView == nil)
            tab.perform(.viewAsViewer)
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)
            // A change in Folder View Options, saved: Inner gets a view of its own, keeping the view from above.
            pane.setFolderViewKeeps(.sort, true)
            tab.perform(.updateFolderView)
            #expect(pane.folderViews.views.own(DiskPath(inner)) != nil)
            #expect(pane.content.mode == .viewer && pane.viewMode == .viewer)
            tab.go(to: DiskPath(real(harness, "Beta")))
            #expect(await arrive(tab, at: real(harness, "Beta")))
            #expect(pane.content.mode == .viewer)
        }
    }
}
