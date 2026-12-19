// The Viewer view's getting in and out and what is kept of it: Space, Return, a double-click and ⌘6 each choose it as
// the pane's view; Esc and the ✕ back to the view before; a duplicated or reopened tab back in the Viewer view on its
// file, read or edited as it was, its selection kept.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerViewStateTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            guard let resolved = realpath(harness.folder.path, nil) else { return harness.folder.path + "/" + name }
            defer { free(resolved) }
            let folder = String(cString: resolved)
            return name.isEmpty ? folder : folder + "/" + name
        }

        /// A tab on the harness's folder with three pictures and a text, read, in Icons.
        /// The folder's view keeps the parts of the Viewer's `viewer` keeps, with its values, on screen until Save.
        private func keepViewer(_ pane: BrowserPane, _ viewer: ViewerKeeps) {
            pane.setFolderViewKeeps(ViewerKeeps.Part.allCases.filter(viewer.keeps).map(FolderViewSetting.viewer), true)
            pane.changeShownFolderView { $0.viewer = viewer.applied(to: $0.viewer ?? ViewerKeeps()) }
        }

        /// A tab on three pictures and a text, read; Close the Viewer when opening another folder off.
        private func opened(_ harness: ExplorerHarness) async throws -> MainWindowController {
            for (index, color) in [TestPictures.Color.blue, .green, .red].enumerated() {
                try TestPictures.writeJPEG(
                    width: 60, height: 40, color: color, to: harness.folder.appending("p\(index + 1).jpg"))
            }
            try "words\n".write(to: harness.folder.appending("t.txt"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = false }
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "t.txt"))) != nil })
            tab.perform(.viewAsIcons)
            return tab
        }

        // Space chooses the Viewer view as ⌘6 does: the pane's view, saved so, Icons the view it goes back to; Esc
        // goes back to Icons. ⌘6 the same, and ⌘6 once in it changes nothing.
        @Test func spaceChoosesTheViewerAsCommandSixDoes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.viewMode == .viewer && tab.shownViewMode == .viewer && pane.content.mode == .viewer)
            #expect(pane.viewBeforeViewer == .icons)
            #expect(tab.savedPane(pane).viewMode == .viewer)
            #expect(tab.savedPane(pane).viewer?.before == .icons)
            #expect(await tab.closeViewer(in: pane))
            #expect(tab.shownViewMode == .icons && pane.viewMode == .icons)

            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && tab.shownViewMode == .viewer && pane.viewBeforeViewer == .icons)
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && pane.viewBeforeViewer == .icons, "⌘6 again changes nothing")
            #expect(await tab.closeViewer(in: pane))
            #expect(tab.shownViewMode == .icons && pane.viewMode == .icons)
        }

        // Space on a search result chooses the Viewer as the results' view, as ⌘6 over them does; Esc gives them back
        // the view they had, the pane's and the app's, so the next search opens in it. A search started from the
        // folder's Viewer view opens in the results' own view.
        @Test func spaceOnSearchResultsChoosesTheirViewerAndEscGivesTheirViewBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["p1.jpg", "p2.jpg"], false, false) }
            let pane = tab.activePane
            let before = (pane: pane.searchViewMode, app: tab.preferences.searchViewMode)
            #expect(before.pane != .viewer)
            tab.search.session.submit("p")
            try #require(await waitUntil { pane.searchStore?.showsResults == true && !pane.content.entries.isEmpty })
            pane.content.select(paths: [DiskPath(pane.content.entries[0].path.string)])
            #expect(tab.viewFile())
            #expect(tab.shownViewMode == .viewer && pane.searchViewMode == .viewer)
            #expect(pane.searchViewBeforeViewer == before.pane && pane.viewMode == .icons, "the folder's left alone")
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == before.pane && tab.shownViewMode == before.pane)
            #expect(pane.searchViewMode == before.pane && tab.preferences.searchViewMode == before.app)

            // The folder's Viewer view: a search starts, its results show in their own view; ended, the folder's
            // Viewer view is back.
            tab.search.session.hideResults()
            #expect(await waitUntil { pane.searchStore?.showsResults == false })
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            tab.search.session.submit("p")
            #expect(await waitUntil { pane.searchStore?.showsResults == true })
            #expect(pane.content.mode == before.pane && pane.viewMode == .viewer)
            tab.search.session.hideResults()
            #expect(await waitUntil { pane.searchStore?.showsResults == false && pane.content.mode == .viewer })
        }

        // In a folder whose own view keeps the view, the Viewer view leaves it unchanged (no mark of a change), Space
        // and ⌘6 alike: it is the pane's view, over the folder's.
        @Test func theViewerLeavesTheFoldersViewUnchanged() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.rememberFolderView()
            #expect(pane.folderView?.hasUnsavedChanges == false)
            pane.content.select(paths: [DiskPath(real(harness, "p2.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.folderView?.hasUnsavedChanges == false && pane.folderView?.shown.view == .icons)
            #expect(pane.viewMode == .viewer && pane.viewAfterViewer == .icons)
            #expect(await tab.closeViewer(in: pane))
            tab.perform(.viewAsViewer)
            #expect(pane.folderView?.hasUnsavedChanges == false && pane.folderView?.shown.view == .icons)
            #expect(pane.viewMode == .viewer && tab.shownViewMode == .viewer)
        }

        // Of the items whose entries changed, the Viewer draws again only those whose files did, by their date or size:
        // not one whose tags alone changed.
        @Test func onlyFilesThatChangedAreDrawnAgain() {
            // Made from JSON, as the listing's types have no public initializers.
            func entry(_ name: String, _ modified: Int64, _ size: Int64, tags: [FinderTagColor]? = nil)
                -> DirectoryEntry
            {
                var made = ContentModelTests.entry(name, size: size)
                made.modifiedMs = modified
                made.tagColors = tags
                return made
            }
            let before = [entry("a.jpg", 1, 10), entry("b.jpg", 1, 10), entry("c.jpg", 1, 10), entry("d.jpg", 1, 10)]
            let now = [
                entry("a.jpg", 2, 10), entry("b.jpg", 1, 11), entry("c.jpg", 1, 10, tags: [.red]),
                entry("d.jpg", 5, 50),
            ]
            let touched = ContentPaneController.filesTouched(
                ["/f/a.jpg", "/f/b.jpg", "/f/c.jpg"], before: before, now: now)
            #expect(touched == [DiskPath("/f/a.jpg"), DiskPath("/f/b.jpg")])
            #expect(ContentPaneController.filesTouched([], before: before, now: now).isEmpty)
        }

        // A tab come back in the Viewer view and not read yet (in the background) keeps it in what is saved of it.
        @Test func aTabNotReadYetKeepsItsViewerInWhatIsSaved() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let saved = try #require(tab.savedViewer(of: tab.activePane))
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            let copy = try #require(group.tabs.count == 2 ? group.tabs[1] : nil)
            // At once, before its first read shows the file.
            #expect(!copy.activePane.firstReadFinished)
            #expect(copy.savedViewer(of: copy.activePane) == saved)
        }

        // A tab not read yet whose folder was moved, or whose disk went, takes its new place: the file it came back on
        // was in the folder it left, and isn't saved of it.
        @Test func aTabNotReadYetThatTakesAnotherPlaceLetsGoOfItsFile() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            let copy = try #require(group.tabs.count == 2 ? group.tabs[1] : nil)
            let pane = copy.activePane
            #expect(!pane.firstReadFinished)
            #expect(copy.savedViewer(of: pane)?.path != nil)
            let moved = DiskPath(real(harness, "Moved"))
            #expect(pane.takePlace(path: moved, historyPaths: [moved], historyIndex: 0))
            #expect(pane.viewerComingBack == nil)
            #expect(copy.savedViewer(of: pane)?.path == nil)
        }

        /// A copy of `tab` as it is saved, in the background and not read yet, as a tab of a launch or of a window
        /// merged waits to be shown.
        private func unreadCopy(of tab: MainWindowController) throws -> (MainWindowController, ExplorerTabGroup) {
            let group = try #require(tab.group)
            group.addTabs([tab.openTab])
            let copy = try #require(group.tabs.last.flatMap { $0 === tab ? nil : $0 })
            #expect(!copy.activePane.loaded)
            return (copy, group)
        }

        /// `copy` comes to the front and reads its folder.
        private func shown(_ copy: MainWindowController, in group: ExplorerTabGroup) async {
            group.select(copy)
            copy.ensureLoaded()
            #expect(await waitUntil { copy.panes.allSatisfy(\.firstReadFinished) })
        }

        /// "café.txt" in the harness's folder, its "é" one scalar, which a restore asks the disk for where its row isn't
        /// found by its bytes; and the folder "Elsewhere" beside it.
        private func accented(_ harness: ExplorerHarness) -> (file: DiskPath, elsewhere: DiskPath) {
            let folder = DiskPath(real(harness))
            let file = folder.appending("caf\u{E9}.txt")
            // open(2) keeps the name as given; Foundation would decompose it.
            let made = Darwin.open(file.string, O_CREAT | O_WRONLY, 0o644)
            #expect(made >= 0)
            close(made)
            let elsewhere = folder.appending("Elsewhere")
            #expect(mkdir(elsewhere.string, 0o755) == 0)
            return (file, elsewhere)
        }

        // A tab not read yet whose folder was moved, or whose disk went, lets go of its file for good: its first read,
        // in the folder it was sent to, doesn't take the file back, nor ask the disk for it.
        @Test func aTabNotReadYetThatLetGoOfItsFileDoesNotTakeItBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (file, elsewhere) = accented(harness)
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [file])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.path == file })
            let (copy, group) = try unreadCopy(of: tab)
            let pane = copy.activePane
            #expect(pane.takePlace(path: elsewhere, historyPaths: [elsewhere], historyIndex: 0))
            #expect(pane.viewerComingBack == nil)

            await shown(copy, in: group)
            #expect(pane.shownFolderPath == elsewhere)
            #expect(pane.viewerComingBack == nil && pane.restoredFileLook == nil, "not held again, nor asked for")
            #expect(copy.savedViewer(of: pane)?.path == nil)
        }

        // A tab not read yet whose folder is renamed comes back on its file there, edited as it was: the file goes
        // with the folder, and is what is saved of the tab meanwhile.
        @Test func aTabNotReadYetFollowsItsFolderRenamedWithItsFile() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let work = DiskPath(real(harness, "Work"))
            #expect(mkdir(work.string, 0o755) == 0)
            try "work\n".write(toFile: work.appending("w.txt").string, atomically: true, encoding: .utf8)
            #expect(await tab.navigate(to: work))
            tab.activePane.content.select(paths: [work.appending("w.txt")])
            #expect(tab.viewFile())
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { viewer.isText })
            viewer.setEditing(true)
            #expect(tab.savedViewer(of: tab.activePane)?.editing == true)
            let (copy, group) = try unreadCopy(of: tab)

            let renamed = DiskPath(real(harness, "Work 2"))
            #expect(rename(work.string, renamed.string) == 0)
            group.followMovedItems([PathMove(from: work, to: renamed)])
            let moved = renamed.appending("w.txt")
            #expect(copy.activePane.folderPath == renamed)
            #expect(copy.activePane.viewerComingBack?.path == moved)
            #expect(copy.savedViewer(of: copy.activePane)?.path == moved)

            await shown(copy, in: group)
            #expect(await waitUntil { copy.viewerInView?.path == moved && copy.viewerInView?.isText == true })
            #expect(copy.viewerInView?.isEditing == true, "edited as it was")
        }

        // A tab not read yet saved on a file beside the other pane, in another folder, renamed before the tab is read:
        // the file goes along, and the tab comes back on it there.
        @Test func aTabNotReadYetOnAFileInAnotherFolderRenamedComesBackOnItThere() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let work = DiskPath(real(harness, "Work"))
            #expect(mkdir(work.string, 0o755) == 0)
            try "work\n".write(toFile: work.appending("w.txt").string, atomically: true, encoding: .utf8)
            tab.activePane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let group = try #require(tab.group)
            var saved = tab.openTab
            saved.viewer?.path = work.appending("w.txt")
            group.addTabs([saved])
            let copy = try #require(group.tabs.last.flatMap { $0 === tab ? nil : $0 })
            #expect(!copy.activePane.loaded)

            let renamed = DiskPath(real(harness, "Work 2"))
            #expect(rename(work.string, renamed.string) == 0)
            group.followMovedItems([PathMove(from: work, to: renamed)])
            let moved = renamed.appending("w.txt")
            #expect(copy.activePane.viewerComingBack?.path == moved)

            await shown(copy, in: group)
            #expect(await waitUntil { copy.viewerInView?.path == moved && copy.viewerInView?.isText == true })
            #expect(copy.activePane.shownFolderPath == renamed && copy.activePane.viewerComingBack == nil)
        }

        // A tab not read yet whose folder on screen is followed to a new place before it is read keeps its file only
        // where the move carried it there too.
        @Test func aTabNotReadYetFollowedElsewhereKeepsItsFileOnlyWhereItWentAlong() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let folder = DiskPath(real(harness))
            let moves = [PathMove(from: folder, to: folder.parent.appending(folder.name + " moved"))]

            let (copy, _) = try unreadCopy(of: tab)
            copy.activePane.followOnScreen(moves)
            #expect(copy.activePane.folderPath == moves[0].to)
            #expect(copy.activePane.viewerComingBack == nil, "not carried: let go of")
            #expect(copy.savedViewer(of: copy.activePane)?.path == nil)

            let (carried, _) = try unreadCopy(of: tab)
            carried.viewersFollow(moves)
            carried.activePane.followOnScreen(moves)
            #expect(carried.activePane.viewerComingBack?.path == moves[0].to.appending("t.txt"))
        }

        // A tab not read yet sent to another folder as its first read lets go of its file: it isn't held again there,
        // nor asked of the disk.
        @Test func aTabNotReadYetSentElsewhereLetsGoOfItsFile() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (file, elsewhere) = accented(harness)
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [file])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.path == file })
            let (copy, _) = try unreadCopy(of: tab)
            let pane = copy.activePane
            #expect(pane.viewerComingBack?.path == file)

            #expect(await pane.navigate(to: elsewhere, cause: .command))
            #expect(pane.firstReadFinished && pane.shownFolderPath == elsewhere)
            #expect(pane.viewerComingBack == nil && pane.restoredFileLook == nil, "not held again, nor asked for")
            #expect(copy.savedViewer(of: pane)?.path == nil)
        }

        // A tab not read yet whose file went before its first read is saved without it once read, though nothing it
        // shows changes: the folder left empty, it says so before its read as after.
        @Test func aTabNotReadYetWhoseFileWentIsSavedWithoutIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let work = DiskPath(real(harness, "Work"))
            #expect(mkdir(work.string, 0o755) == 0)
            try "work\n".write(toFile: work.appending("w.txt").string, atomically: true, encoding: .utf8)
            #expect(await tab.navigate(to: work))
            tab.activePane.content.select(paths: [work.appending("w.txt")])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let (copy, group) = try unreadCopy(of: tab)
            try FileManager.default.removeItem(atPath: work.appending("w.txt").string)

            await shown(copy, in: group)
            #expect(copy.activePane.viewerComingBack == nil)
            let saved = harness.store.windowPreferences(group.recordID).openTabs
            #expect(saved.count == 2 && saved.last?.viewer != nil && saved.last?.viewer?.path == nil, "\(saved)")
        }

        // The Viewer view in a folder that keeps its own view (List) comes back in the Viewer view, the folder's view
        // under it and the pane's own view before it (Icons) kept.
        @Test func theViewerInAFolderWithItsOwnViewComesBackInIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.setMode(.details)
            pane.rememberFolderView()
            #expect(pane.folderView?.isOwnSaved == true)
            pane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            #expect(await waitUntil { tab.viewerInView?.isText == true })
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            try #require(await waitUntil { group.tabs.count == 2 })
            let copy = group.tabs[1]
            copy.servicesOverride = tab.servicesOverride
            let copied = copy.activePane
            #expect(await waitUntil { copied.loaded && !copied.isNavigating })
            #expect(await waitUntil { (copy.viewerInView?.path?.string ?? "") == real(harness, "t.txt") })
            // The pane's own view stayed Icons: List was the folder's.
            #expect(copied.viewMode == .viewer && copied.shownViewMode == .viewer && copied.viewBeforeViewer == .icons)
            #expect(copied.folderView?.shown.view == .details && copied.viewAfterViewer == .details)
        }

        // A tab duplicated in the Viewer view comes back in it, going back to Icons, on the same file, read or edited as it was,
        // without changing what the app's next pane opens files in; with several selected, on the same several, the
        // same one leading.
        @Test func aDuplicatedTabComesBackInTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let text = real(harness, "t.txt")
            pane.content.select(paths: [DiskPath(text)])
            #expect(tab.viewFile())
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { viewer.isText })
            viewer.setEditing(true)
            let appEdits = tab.preferences.textViewerSettings.opensForEditing
            let saved = try #require(tab.savedViewer(of: pane))
            #expect(saved.mode == .inPlace && saved.before == .icons && saved.editing)
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            try #require(await waitUntil { group.tabs.count == 2 })
            let copy = group.tabs[1]
            copy.servicesOverride = tab.servicesOverride
            let copied = copy.activePane
            #expect(await waitUntil { copied.loaded && !copied.isNavigating })
            #expect(await waitUntil { (copy.viewerInView?.path?.string ?? "") == text })
            #expect(copied.viewMode == .viewer && copied.viewBeforeViewer == .icons)
            #expect(await waitUntil { copy.viewerInView?.isEditing == true }, "edited as it was")
            #expect(tab.preferences.textViewerSettings.opensForEditing == appEdits, "the app's own left as it was")
            #expect(copied.viewerDefaults.editing == pane.viewerDefaults.editing, "the pane's own choice as it was")

            // Several selected: the copy shows the same several, the same one leading.
            viewer.setEditing(false)
            let chosen = [real(harness, "p1.jpg"), text]
            pane.content.selectionChanged(
                ContentSelection(
                    paths: chosen.map(DiskPath.init), anchorPath: DiskPath(chosen[0]), leadPath: DiskPath(chosen[1])))
            #expect(await waitUntil { viewer.showsSeveral && viewer.pictures.pathsShown == chosen.map(DiskPath.init) })
            group.duplicateTab(tab)
            try #require(await waitUntil { group.tabs.count == 3 })
            let second = group.tabs[1]
            second.servicesOverride = tab.servicesOverride
            let secondPane = second.activePane
            #expect(await waitUntil { secondPane.loaded && !secondPane.isNavigating })
            #expect(
                await waitUntil {
                    second.viewerInView?.showsSeveral == true
                        && second.viewerInView?.pictures.pathsShown == chosen.map(DiskPath.init)
                })
            #expect(
                secondPane.content.selection.paths == chosen.map(DiskPath.init),
                "the selection carried, not narrowed to the lead")
            #expect(second.viewerInView?.severalLead == DiskPath(text))
        }

        // The Viewer view has its own Background Behind Pictures: chosen there, its pictures show on it, and Preview
        // Grid's stays as it was; the pane keeps it, and the app's next pane starts with it.
        @Test func theViewerHasItsOwnBackground() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let gridBefore = pane.content.columnState.previewLooks.grid.background
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.viewerInView)
            #expect(tab.canPerform(.pictureBackgroundBlack))
            tab.perform(.pictureBackgroundBlack)
            #expect(viewer.pictureBackground == .black && pane.content.pictureBackground == .black)
            #expect(pane.content.columnState.previewLooks.grid.background == gridBefore, "Preview Grid's own kept")
            #expect(pane.viewSizes?.viewerBackground == .black && tab.preferences.viewerBackground == .black)
            let checked = ApplicationMenu.itemStates(tab.menuState, window: .init(explorerFocused: true))
                .first { $0.id == AppCommand.pictureBackgroundBlack.rawValue }?.checked
            #expect(checked == true)
            tab.perform(.viewAsPreviewGrid)
            #expect(pane.content.pictureBackground == gridBefore)
        }

        // The Viewer view folds sidecars by its own choice (View ▸ Sidecar Files there), folded at first: the strip
        // shows the picture alone and a write on it carries its sidecar, as the Previews view does folded.
        @Test func theViewerFoldsSidecarsByItsOwnChoice() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "<x/>".write(to: harness.folder.appending("p1.xmp"), atomically: true, encoding: .utf8)
            let tab = try await opened(harness)
            let pane = tab.activePane
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "p1.xmp"))) != nil })
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(
                await waitUntil { !pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) },
                "folded at first")
            #expect(pane.content.foldsSidecars && tab.preferences.viewerSidecars == .fold)
            // Show as Files, then folded again.
            tab.perform(.sidecarsAsFiles)
            #expect(await waitUntil { pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            #expect(tab.preferences.viewerSidecars == .files)
            #expect(tab.canPerform(.sidecarsFolded))
            tab.perform(.sidecarsFolded)
            #expect(await waitUntil { !pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            #expect(pane.content.foldsSidecars && tab.preferences.viewerSidecars == .fold)
            let carried = pane.content.sidecarsCarried(
                with: [real(harness, "p1.jpg")].map(DiskPath.init), onlyWhenAllGo: false)
            #expect(carried.map(\.name) == ["p1.xmp"])
            let checked = ApplicationMenu.itemStates(tab.menuState, window: .init(explorerFocused: true))
                .first { $0.id == AppCommand.sidecarsFolded.rawValue }?.checked
            #expect(checked == true)
            // Icons shows every sidecar as a file, whatever the Viewer's choice.
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
        }

        // The Viewer view shows its own background and sidecar choice whatever view it came from, and the commands
        // change the Viewer's: the preview view left keeps its own, as Esc shows; ⌘6 shows the same.
        @Test func theViewerShowsItsOwnLookWhateverViewItCameFrom() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "<x/>".write(to: harness.folder.appending("p1.xmp"), atomically: true, encoding: .utf8)
            let tab = try await opened(harness)
            let pane = tab.activePane
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "p1.xmp"))) != nil })
            tab.perform(.viewAsPreviewGrid)
            tab.perform(.pictureBackgroundBlack)
            tab.perform(.sidecarsAsFiles)
            #expect(pane.content.columnState.previewSidecars.grid == .files)
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            let viewer = try #require(tab.viewerInView)
            #expect(pane.viewMode == .viewer && pane.content.mode == .viewer)
            // The Viewer's own: Window, and sidecars folded, not Preview Grid's black and as files.
            #expect(pane.content.pictureBackground == .window && viewer.pictureBackground == .window)
            #expect(await waitUntil { !pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            #expect(pane.content.foldsSidecars)
            // Grey in the Viewer is the Viewer's; Preview Grid's stays black.
            tab.perform(.pictureBackgroundNeutralGrey)
            #expect(viewer.pictureBackground == .neutralGrey && tab.preferences.viewerBackground == .neutralGrey)
            #expect(pane.content.columnState.previewLooks.grid.background == .black)
            // Sidecar Files in the Viewer is the Viewer's too.
            tab.perform(.sidecarsAsFiles)
            #expect(await waitUntil { pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            #expect(tab.preferences.viewerSidecars == .files && pane.content.columnState.previewSidecars.grid == .files)
            tab.perform(.sidecarsFolded)
            #expect(await waitUntil { !pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            #expect(tab.preferences.viewerSidecars == .fold && pane.content.columnState.previewSidecars.grid == .files)
            // Esc: Preview Grid as it was left, black and as files.
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.content.mode == .previewGrid && !pane.content.foldsSidecars)
            #expect(pane.content.pictureBackground == .black)
            #expect(await waitUntil { pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
            // ⌘6 chooses the Viewer: the same look as Space's.
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && pane.content.pictureBackground == .neutralGrey)
            #expect(await waitUntil { !pane.content.entryKeys.contains(DiskPath(real(harness, "p1.xmp"))) })
        }

        // The status bar keeps the folder view's symbol at its right end while the Viewer shows a file, with the dot
        // once a change made in the Viewer is the folder's view's, unsaved.
        @Test func theStatusBarShowsTheFolderViewInTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let bar = pane.content.contentShell.pathBarRow
            keepViewer(pane, ViewerKeeps(background: .window, sidecars: .files))
            tab.perform(.updateFolderView)
            #expect(bar.folderViewMark?.changed == false)
            tab.perform(.viewAsPreviewGrid)
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.viewMode == .viewer)
            #expect(await waitUntil { bar.fileStatus != nil })
            bar.needsLayout = true
            bar.layoutSubtreeIfNeeded()
            #expect(!bar.folderViewButton.isHidden)
            #expect(abs(bar.folderViewButton.frame.maxX - (bar.bounds.width - PathBarRowView.paddingInline)) < 0.5)
            // The file's text in the path's place, the selection's status on the right as in every view, then the
            // symbol.
            #expect(bar.pathBar.isHidden && !bar.status.isHidden)
            let text = try #require(bar.subviews.first { $0.accessibilityIdentifier() == "pathBarRow.fileStatus" })
            #expect(!text.isHidden && text.frame.width > 0 && text.frame.maxX <= bar.status.frame.minX)
            #expect(bar.status.frame.maxX <= bar.folderViewButton.frame.minX)
            // Black in the Viewer is the folder's view's, unsaved: the dot.
            tab.perform(.pictureBackgroundBlack)
            #expect(pane.folderView?.shown.viewer?.background == .black)
            #expect(bar.folderViewMark?.changed == true && !bar.folderViewButton.isHidden)
            // ⌘6 once in it: the same.
            tab.perform(.viewAsViewer)
            #expect(pane.viewMode == .viewer && bar.fileStatus != nil)
            bar.needsLayout = true
            bar.layoutSubtreeIfNeeded()
            #expect(!bar.folderViewButton.isHidden && bar.folderViewMark?.changed == true)
            #expect(abs(bar.folderViewButton.frame.maxX - (bar.bounds.width - PathBarRowView.paddingInline)) < 0.5)
        }

        // The status bar has the Viewer's options, as a preview view's: its Captions, Background and Sidecar Files,
        // left of the folder view's symbol under a file; what is chosen there is the Viewer's own.
        @Test func theStatusBarHasTheViewersOptions() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let bar = pane.content.contentShell.pathBarRow
            #expect(bar.previewOptions.isHidden, "Icons has none")
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { bar.fileStatus?.isEmpty == false })
            let options = bar.previewOptions
            #expect(
                !options.isHidden
                    && options.headings == ["Several Shown", "Filmstrip", "Background", "Sidecar Files"])
            #expect(
                options.checkedTitles == [
                    PreviewCaption.name.title, PreviewCaptionPlace.under.title, FilmstripCaption.none.title,
                    FilmstripSide.bottom.title, pane.content.pictureBackground.title,
                    pane.content.sidecarModeShown.title,
                ])
            bar.needsLayout = true
            bar.layoutSubtreeIfNeeded()
            let text = try #require(bar.subviews.first { $0.accessibilityIdentifier() == "pathBarRow.fileStatus" })
            #expect(text.frame.maxX <= options.frame.minX)
            #expect(options.frame.maxX <= bar.bounds.width - PathBarRowView.paddingInline)
            #expect(bar.folderViewButton.isHidden || options.frame.maxX <= bar.folderViewButton.frame.minX)

            let gridBefore = tab.preferences.previewLooks.grid
            try options.choose("Black")
            #expect(pane.content.pictureBackground == .black && options.checkedTitles.contains("Black"))
            #expect(tab.preferences.viewerBackground == .black)
            #expect(tab.preferences.previewLooks.grid == gridBefore, "the preview views' own are left as they were")
            try options.choose("Show as Files")
            #expect(pane.content.sidecarModeShown == .files && options.checkedTitles.last == "Show as Files")
            #expect(tab.preferences.viewerSidecars == .files)

            tab.perform(.viewAsList)
            #expect(bar.previewOptions.isHidden)
        }

        // Stepping to the next file, the bar stays the file's while that file is read, never the folder's line for a
        // moment, and a look begun has no folder's line before its file is read either.
        @Test func theStatusBarStaysTheFilesThroughAStep() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let bar = pane.content.contentShell.pathBarRow
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(bar.fileStatus != nil && bar.pathBar.isHidden)
            #expect(await waitUntil { bar.fileStatus?.hasPrefix("60 × 40") == true }, "\(bar.fileStatus ?? "none")")
            let selectionSays = bar.status.stringValue
            #expect(!bar.status.isHidden && selectionSays.hasPrefix("1 of "), "\(selectionSays)")
            for name in ["p2.jpg", "p3.jpg", "t.txt"] {
                #expect(tab.stepFile(by: 1))
                #expect(pane.content.selection.paths == [DiskPath(real(harness, name))])
                #expect(bar.fileStatus?.isEmpty == false && bar.pathBar.isHidden && !bar.status.isHidden, "\(name)")
                #expect(await waitUntil { pane.viewer?.isReadingFile == false }, "\(name)")
                #expect(bar.fileStatus?.isEmpty == false && bar.pathBar.isHidden, "\(name)")
            }
            #expect(await waitUntil { bar.fileStatus?.hasPrefix("1 line") == true }, "\(bar.fileStatus ?? "none")")
        }

        // A folder's view keeps the Viewer's background and sidecars whatever view it shows in: the Viewer shows them
        // there, and a change made in the Viewer is the view's, waiting for Save, the pane's own left as it was.
        @Test func aFolderViewKeepsTheViewersLook() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            keepViewer(pane, ViewerKeeps(background: .black, sidecars: .files))
            tab.perform(.updateFolderView)
            #expect(pane.folderView?.saved.viewer?.background == .black)
            #expect(pane.folderView?.saved.view == nil, "the view itself not kept")
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(pane.content.pictureBackground == .black)
            tab.perform(.pictureBackgroundNeutralGrey)
            #expect(pane.folderView?.shown.viewer?.background == .neutralGrey)
            #expect(pane.folderView?.hasUnsavedChanges == true)
            #expect(
                pane.viewSizes?.viewerBackground ?? .window == .window && tab.preferences.viewerBackground == .window)
            #expect(pane.content.pictureBackground == .neutralGrey)
        }

        // Remember View keeps the Viewer's look as set in the folder, and gives the pane its own back, and the app's,
        // as the pane had them when it came in: the folder's look is the folder's alone.
        @Test func rememberViewKeepsTheViewersLookAndPutsThePanesBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            tab.perform(.pictureBackgroundBlack)
            #expect(pane.viewSizes?.viewerBackground == .black && tab.preferences.viewerBackground == .black)
            tab.perform(.rememberFolderView)
            #expect(pane.folderView?.saved.viewer?.background == .black)
            #expect(pane.viewSizes?.viewerBackground == .window && tab.preferences.viewerBackground == .window)
            #expect(pane.content.pictureBackground == .black, "the folder's look shows")
        }

        // A folder's view keeps the Viewer's Read or Edit and picture tools with its look: a text opens as it says, the
        // tools show, a choice made in the viewer is the view's, waiting for Save, and the pane's own and the app's
        // stay as they were; no longer kept, the pane's own come back.
        @Test func aFolderViewKeepsTheViewersReadOrEditAndPictureTools() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let appEdits = tab.preferences.textViewerSettings.opensForEditing
            let appTools = tab.preferences.textViewerSettings.pictureTools
            var tools = PictureToolsShown()
            tools.histogram = true
            tools.filmstrip = false
            keepViewer(pane, ViewerKeeps(editing: !appEdits, pictureTools: tools))
            tab.perform(.updateFolderView)
            #expect(pane.folderView?.saved.viewer?.editing == !appEdits)
            pane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.viewerInView)
            #expect(viewer.opensForEditing == !appEdits && viewer.settings.pictureTools == tools)
            #expect(await waitUntil { viewer.isText && viewer.isEditing == !appEdits })
            // Chosen in the viewer: the folder's view's, the pane's own and the app's as they were.
            viewer.setEditing(appEdits, chosen: true)
            #expect(pane.folderView?.shown.viewer?.editing == appEdits && pane.folderView?.hasUnsavedChanges == true)
            var more = viewer.settings
            more.pictureTools.info = true
            viewer.settings = more
            viewer.onSettingsChange(more)
            #expect(pane.folderView?.shown.viewer?.pictureTools?.info == true)
            #expect(tab.preferences.textViewerSettings.opensForEditing == appEdits)
            #expect(tab.preferences.textViewerSettings.pictureTools == appTools)
            // Revert: the saved Read or Edit and tools again, on the text shown.
            pane.revertFolderView()
            #expect(viewer.isEditing == !appEdits && viewer.settings.pictureTools == tools)
            // Return and Esc there are this file's alone: the folder's view stays as saved, the pane's own as it was.
            if viewer.isEditing { viewer.textView.cancelOperation(nil) } else { viewer.textView.onEdit() }
            #expect(viewer.isEditing == appEdits)
            #expect(pane.folderView?.hasUnsavedChanges == false && viewer.opensForEditing == !appEdits)
            #expect(tab.preferences.textViewerSettings.opensForEditing == appEdits)
            // A choice in the bar there is the folder's view's, unsaved; Return or Esc back takes it back to the one
            // saved, as the bar's other choice would.
            viewer.setEditing(appEdits, chosen: true)
            #expect(pane.folderView?.hasUnsavedChanges == true)
            if viewer.isEditing { viewer.textView.cancelOperation(nil) } else { viewer.textView.onEdit() }
            #expect(viewer.isEditing == !appEdits)
            #expect(pane.folderView?.hasUnsavedChanges == false && viewer.opensForEditing == !appEdits)
            #expect(tab.preferences.textViewerSettings.opensForEditing == appEdits)
            if viewer.isEditing { viewer.textView.cancelOperation(nil) } else { viewer.textView.onEdit() }
            // No longer kept: the pane's own.
            pane.setFolderViewKeeps(FolderViewSetting.options(of: .viewer), false)
            #expect(viewer.isEditing == appEdits && viewer.settings.pictureTools == appTools)
            // A text with edits not saved stays in Edit when the folder's view says Read; the next opens in Read.
            pane.setFolderViewKeeps(FolderViewSetting.options(of: .viewer), true)
            pane.setFolderViewValue(.viewerEditing) { $0.viewer?.editing = true }
            #expect(await waitUntil { viewer.isEditing })
            viewer.textView.insertText("y", replacementRange: NSRange(location: 0, length: 0))
            #expect(await waitUntil { viewer.isDirty })
            pane.setFolderViewValue(.viewerEditing) { $0.viewer?.editing = false }
            #expect(viewer.isEditing && viewer.isDirty && !viewer.opensForEditing)
        }

        // Remember View in a folder where a picture tool was turned by hand: the folder keeps it, and the pane's own
        // and the app's go back to what they were as the pane came in.
        @Test func rememberViewKeepsAToolTurnedHereAndPutsThePanesBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let before = tab.preferences.textViewerSettings.pictureTools
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.viewerInView)
            var turned = viewer.settings
            turned.pictureTools.histogram.toggle()
            viewer.settings = turned
            viewer.onSettingsChange(turned)
            #expect(pane.viewSizes?.pictureTools == turned.pictureTools)
            #expect(tab.preferences.textViewerSettings.pictureTools == turned.pictureTools)
            tab.perform(.rememberFolderView)
            #expect(pane.folderView?.saved.viewer?.pictureTools == turned.pictureTools)
            #expect(pane.viewSizes?.pictureTools == before && tab.preferences.textViewerSettings.pictureTools == before)
            #expect(viewer.settings.pictureTools == turned.pictureTools, "the folder's show")
        }

        // Folder View Options in the Viewer view shows what shows: the View the Viewer, where the folder keeps none of
        // its own; the Viewer's options open, and Preview Grid's, the view left, a click away.
        @Test func folderViewOptionsInTheViewerShowWhatShows() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsPreviewGrid)
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.viewMode == .viewer)
            let popover = FolderViewPopover(pane: pane, tab: tab, dismiss: {})
            tab.folderViewPopover = popover
            defer { tab.folderViewPopover = nil }
            func control<T: NSView>(_ id: String, as type: T.Type) -> T? {
                func find(_ view: NSView) -> NSView? {
                    if view.accessibilityIdentifier() == id { return view }
                    return view.subviews.lazy.compactMap(find).first
                }
                return find(popover.contentView) as? T
            }
            // The View is the Viewer, what shows; the Viewer's options are open.
            #expect(control("folderViewPopover.view", as: NSPopUpButton.self)?.titleOfSelectedItem == "Viewer")
            #expect(control("folderViewPopover.size.previewGrid", as: NSView.self) == nil)
            for id in ["viewerBackground", "viewerSidecars", "viewerEditing"] {
                #expect(control("folderViewPopover.\(id)", as: NSPopUpButton.self)?.isEnabled == false, "\(id)")
            }
            let tools = try #require(control("folderViewPopover.pictureTools", as: NSPopUpButton.self))
            #expect(tools.pullsDown && tools.numberOfItems == PictureToolsShown.rows.count + 1)
            // Preview Grid's opened: its size, captions, background and sidecars.
            func choose(_ mode: ExplorerViewMode) throws {
                try #require(SheetInput.all(ViewOptionsPanel.self, in: popover.contentView).first).choose(mode)
            }
            try choose(.previewGrid)
            #expect(control("folderViewPopover.size.previewGrid", as: NSView.self) != nil)
            #expect(control("folderViewPopover.previewBackground", as: NSPopUpButton.self) != nil)
            #expect(control("folderViewPopover.previewSidecars", as: NSPopUpButton.self) != nil)
            try choose(.viewer)
            // Kept, a tool chosen there turns on and shows in the viewer; Read or Edit is the folder's too.
            try #require(control("folderViewPopover.keepView", as: NSButton.self)).performClick(nil)
            let pullDown = try #require(control("folderViewPopover.pictureTools", as: NSPopUpButton.self))
            #expect(pullDown.isEnabled)
            let histogram = try #require(PictureToolsShown.rows.firstIndex { $0.title == "Histogram" })
            let wasOn = pane.folderView?.shown.viewer?.pictureTools?.histogram == true
            pullDown.selectItem(at: histogram + 1)
            _ = pullDown.target?.perform(pullDown.action, with: pullDown)
            #expect(pane.folderView?.shown.viewer?.pictureTools?.histogram == !wasOn)
            #expect(tab.viewerInView?.settings.pictureTools.histogram == !wasOn)
            let editing = try #require(control("folderViewPopover.viewerEditing", as: NSPopUpButton.self))
            editing.selectItem(at: 1)
            _ = editing.target?.perform(editing.action, with: editing)
            #expect(pane.folderView?.shown.viewer?.editing == true && pane.viewerDefaults.editing)
            #expect(pane.shownViewMode == .viewer, "the Viewer stays")
            // One tool shown, its name the pull-down's title: every tool is still an item of its own, ticked as it is,
            // and the one chosen is the one that turns.
            var one = PictureToolsShown()
            one.filmstrip = false
            one.sync = false
            one.navigator = true
            pane.setFolderViewValue(.pictureTools) { $0.viewer?.pictureTools = one }
            let single = try #require(control("folderViewPopover.pictureTools", as: NSPopUpButton.self))
            #expect(single.numberOfItems == PictureToolsShown.rows.count + 1 && single.title == "Navigator")
            for (index, row) in PictureToolsShown.rows.enumerated() {
                #expect(single.item(at: index + 1)?.state == (row.title == "Navigator" ? .on : .off), "\(row.title)")
            }
            single.selectItem(at: histogram + 1)
            _ = single.target?.perform(single.action, with: single)
            let after = pane.folderView?.shown.viewer?.pictureTools
            #expect(after?.histogram == true && after?.navigator == true && after?.filmstrip == false)
        }

        // A folder whose view is the Viewer, closing to Preview Rows: coming back to it shows the Viewer, Close Viewer
        // goes to Preview Rows (no change of the folder's view: it stays the Viewer), the pane's own view as it was,
        // and ⌘6 back in is no change of the folder's view: the Viewer is then the pane's view, going back to Icons.
        @Test func aFolderInTheViewerClosesToTheViewItKeeps() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer) }
            pane.setFolderViewValue(.view) { $0.setViewerClosesTo(.previewRows) }
            tab.perform(.updateFolderView)
            #expect(pane.folderViews.views.own(DiskPath(real(harness)))?.keeps.viewerClosesTo == .previewRows)
            // Left for a folder with no view of its own, the Viewer the folder brought goes on, the pane's own view
            // now, going back to Icons.
            await tab.navigate(to: DiskPath(real(harness, "Alpha")))
            #expect(await waitUntil { !tab.isNavigating })
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .viewer && pane.viewAfterViewer == .icons)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.shownViewMode == .icons && pane.viewMode == .icons)
            await tab.navigate(to: DiskPath(real(harness)))
            #expect(await waitUntil { !tab.isNavigating && pane.shownViewMode == .viewer })
            #expect(pane.viewMode == .icons && pane.viewAfterViewer == .previewRows, "the folder's own Viewer")
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.shownViewMode == .previewRows && pane.shownFolderView?.hasUnsavedChanges == false)
            #expect(pane.viewMode == .icons)
            tab.perform(.viewAsViewer)
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .viewer && pane.viewBeforeViewer == .icons)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false)
            // Another Closes To on screen stays as the Viewer is chosen again.
            pane.setFolderViewValue(.view) { $0.setViewerClosesTo(.list) }
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: pane.viewerClosesTo(leaving: $0.view)) }
            #expect(pane.folderView?.shown.viewerClosesTo == .list)
        }

        /// How the folder's own Viewer is closed.
        enum WayOut: String, CaseIterable, Sendable { case closeViewer, closeCommand, closeButton }
        /// What is done once it is closed.
        enum Then: String, CaseIterable, Sendable {
            case commandSix, chooseView, viewChosenInOptions, closesToChanged, save, revert, leaveAndReturn,
                saveTabView,
                saveSession, space, searchResultsView
        }
        struct Closed: CustomStringConvertible, Sendable {
            let out: WayOut
            let then: Then
            var description: String { "\(out.rawValue), then \(then.rawValue)" }
        }
        nonisolated static let closedCases = WayOut.allCases.flatMap { out in
            Then.allCases.map { Closed(out: out, then: $0) }
        }

        // The folder's own Viewer, closed by any way, shows the view it closes to with the folder's view still the
        // Viewer: nothing to save. ⌘6 opens it again as it was; a view chosen is a change; leaving the folder and
        // coming back opens it again; a tab view or a session saved meanwhile keeps what shows.
        @Test(arguments: Self.closedCases)
        func theFoldersViewerClosedIsNoChange(_ step: Closed) async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let root = real(harness)
            pane.setFolderViewKeeps(.view, true)
            pane.setFolderViewValue(.view) { $0.setView(.viewer, closingTo: .previewRows) }
            tab.perform(.updateFolderView)
            await tab.navigate(to: DiskPath(real(harness, "Alpha")))
            #expect(await waitUntil { !tab.isNavigating })
            await tab.navigate(to: DiskPath(root))
            #expect(await waitUntil { !tab.isNavigating && pane.shownViewMode == .viewer && pane.viewer != nil })
            let saved = try #require(pane.shownFolderView?.saved)
            func clean(_ note: String) {
                #expect(pane.shownFolderView?.hasUnsavedChanges == false, "\(step): \(note)")
                #expect(pane.content.contentShell.pathBarRow.folderViewMark?.changed == false, "\(step): \(note)")
            }

            switch step.out {
            case .closeViewer: #expect(await tab.closeViewer(in: pane))
            case .closeCommand: #expect(try #require(pane.viewer).runBarCommand(.closeViewer))
            case .closeButton:
                let close = try #require(
                    SheetInput.control("textViewer.close", in: pane.content.container, as: NSButton.self))
                close.performClick(nil)
            }
            #expect(await waitUntil { pane.shownViewMode == .previewRows }, "\(step)")
            #expect(pane.content.mode == .previewRows && pane.viewer == nil)
            clean("closed")
            #expect(pane.shownKeeps.view == .viewer && pane.shownKeeps.viewerClosesTo == .previewRows)
            #expect(pane.viewMode == .icons, "the pane's own view stays")
            // Folder View Options says the folder's view: the Viewer.
            let popover = FolderViewPopover(pane: pane, tab: tab, dismiss: {})
            let viewPopUp = SheetInput.control(
                "folderViewPopover.view", in: popover.contentView, as: NSPopUpButton.self)
            #expect(viewPopUp?.titleOfSelectedItem == "Viewer")

            switch step.then {
            case .commandSix:
                tab.perform(.viewAsViewer)
                #expect(pane.shownViewMode == .viewer && pane.viewAfterViewer == .previewRows)
                clean("opened again")
                #expect(await tab.closeViewer(in: pane))
                #expect(pane.shownViewMode == .previewRows && pane.viewMode == .icons)
                clean("closed again")
            case .chooseView:
                tab.perform(.viewAsIcons)
                #expect(pane.shownViewMode == .icons && pane.shownFolderView?.unsaved == [.view])
                // ⌘6 from Icons closes to Icons, where it came from: what it closes to is changed, unsaved.
                tab.perform(.viewAsViewer)
                #expect(pane.shownViewMode == .viewer && pane.viewAfterViewer == .icons)
                #expect(pane.shownFolderView?.unsaved == [.view])
                #expect(await tab.closeViewer(in: pane))
                #expect(pane.shownViewMode == .icons && pane.shownFolderView?.unsaved == [.view])
            case .viewChosenInOptions:
                pane.setFolderViewValue(.view) { $0.setView(.icons) }
                #expect(pane.shownViewMode == .icons && pane.shownFolderView?.unsaved == [.view])
                // Reverted, the folder's view is the Viewer again, open.
                tab.perform(.revertFolderView)
                #expect(await waitUntil { pane.shownViewMode == .viewer })
                clean("reverted")
            case .closesToChanged:
                // The view showing is the folder's Closes To, whatever it is changed to; Revert brings it back.
                pane.setFolderViewValue(.view) { $0.setViewerClosesTo(.icons) }
                #expect(pane.shownViewMode == .icons && pane.content.mode == .icons)
                #expect(pane.shownFolderView?.unsaved == [.view])
                tab.perform(.revertFolderView)
                #expect(pane.shownViewMode == .previewRows && pane.content.mode == .previewRows)
                clean("reverted")
            case .searchResultsView:
                // A view chosen for search results is theirs: the folder's Viewer stays closed for when they end.
                try await search(tab, for: "p")
                tab.setMode(.details)
                #expect(pane.searchViewMode == .details)
                tab.search.session.hideResults()
                #expect(await waitUntil { !tab.search.showsResults })
                #expect(pane.shownViewMode == .previewRows && pane.content.mode == .previewRows)
                clean("after the search")
            case .save:
                // Remember View keeps every setting as on screen: the folder's view, the Viewer closing to Preview Rows.
                tab.perform(.rememberFolderView)
                let kept = pane.folderViews.views.own(DiskPath(root))?.keeps
                #expect(kept?.view == .viewer && kept?.viewerClosesTo == saved.viewerClosesTo)
                #expect(pane.shownViewMode == .previewRows)
                clean("remembered")
            case .revert:
                pane.setFolderViewKeeps(.sort, true)
                #expect(pane.shownFolderView?.unsaved == [.sort])
                tab.perform(.revertFolderView)
                #expect(pane.shownViewMode == .previewRows)
                clean("reverted")
            case .leaveAndReturn:
                await tab.navigate(to: DiskPath(real(harness, "Alpha")))
                #expect(await waitUntil { !tab.isNavigating && pane.shownViewMode == .icons })
                await tab.navigate(to: DiskPath(root))
                #expect(await waitUntil { !tab.isNavigating && pane.shownViewMode == .viewer })
                #expect(pane.viewAfterViewer == .previewRows)
                clean("back")
            case .saveTabView:
                #expect(pane.tabViewState.settings.view == .previewRows, "what shows")
            case .saveSession:
                let session = tab.savedPane(pane)
                #expect(session.viewer == nil && session.viewMode == .icons && session.path == DiskPath(root))
            case .space:
                pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
                #expect(tab.viewFile())
                #expect(pane.viewMode == .viewer && pane.viewAfterViewer == .previewRows)
                clean("opened again by Space")
                #expect(await tab.closeViewer(in: pane))
                #expect(pane.shownViewMode == .previewRows && pane.viewMode == .icons)
                clean("after Space")
            }
        }

        /// Search results over the pane's folder, as typing in the search field and Return bring them.
        private func search(_ tab: MainWindowController, for text: String) async throws {
            tab.search.session.engine = FakeSearchEngine()
            tab.search.session.timers = TestTimers()
            let field = try #require(tab.searchField)
            field.stringValue = text
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            _ = tab.search.session.submit(text)
            #expect(await waitUntil { tab.search.showsResults })
        }

        // In a folder kept in another view, ⌘6 makes the Viewer the pane's view, the folder's view unchanged; closing
        // it goes back to the folder's view, nothing to save, the pane's view as it was.
        @Test func commandSixInAFolderKeptInAnotherViewLeavesItUnchanged() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.setFolderViewKeeps(.view, true)
            tab.perform(.updateFolderView)
            #expect(pane.shownFolderView?.saved.view == .icons)
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            #expect(pane.shownViewMode == .viewer && pane.viewMode == .viewer)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false)
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.shownViewMode == .icons && pane.content.mode == .icons && pane.viewMode == .icons)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false)
            #expect(pane.shownFolderView?.shown.view == .icons && !pane.viewerClosed)
        }

        // Remember View in the Viewer view keeps the Viewer, whichever way it came, closing to the view it goes back
        // to there: the folder's own where it keeps one.
        @Test func rememberViewInTheViewerKeepsTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            tab.perform(.viewAsPreviewGrid)
            pane.setFolderViewKeeps(.view, true)
            tab.perform(.updateFolderView)
            tab.perform(.viewAsIcons)
            #expect(pane.shownFolderView?.unsaved == [.view])
            tab.perform(.revertFolderView)
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.viewAfterViewer == .previewGrid)
            pane.rememberFolderView()
            let kept = pane.folderViews.views.own(DiskPath(real(harness)))?.keeps
            #expect(kept?.view == .viewer && kept?.viewerClosesTo == .previewGrid)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false && pane.shownViewMode == .viewer)
            // Closed now, it is the folder's own Viewer closed for now: Preview Grid shows, nothing to save.
            #expect(await tab.closeViewer(in: pane))
            #expect(pane.shownViewMode == .previewGrid && pane.viewerClosed)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false)
        }

        // A name typed in the list shows in the Viewer view's filter bar as an item, nothing typed into it: no Fuzzy and
        // Contains, an ✕ that takes it off; Add Name to Filters keeps it as one of the bar's filters.
        @Test func aNameTypedShowsInTheViewersBar() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let content = tab.activePane.content
            content.setFilter("p")
            content.applyPendingFilter()
            #expect(content.filterBarShows)
            content.select(paths: [DiskPath(real(harness, "p2.jpg"))])
            tab.perform(.viewAsViewer)
            let bar = content.container.filterBar
            #expect(!bar.isHidden && bar.modes.isHidden && !bar.clearName.isHidden && !bar.add.isHidden)
            #expect(!content.entryKeys.contains(DiskPath(real(harness, "t.txt"))), "the strip filtered")
            #expect(tab.canPerform(.togglePinFilter))
            bar.clearName.performClick(nil)
            #expect(await waitUntil { content.filter.isEmpty && bar.isHidden })
            #expect(content.entryKeys.contains(DiskPath(real(harness, "t.txt"))))
            // Typed again in the list, then kept as a filter from the Viewer view.
            tab.perform(.viewAsIcons)
            content.setFilter("p")
            content.applyPendingFilter()
            tab.perform(.viewAsViewer)
            tab.perform(.togglePinFilter)
            #expect(content.filter.isEmpty && content.paneFilters.names.map(\.text) == ["p"])
            #expect(!bar.isHidden && bar.clearName.isHidden)
        }

        // A filter of the bar that comes to hide the file shown moves the lead on to the next file the strip shows.
        @Test func aFilterHidingTheFileShownMovesTheLeadOn() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let content = tab.activePane.content
            content.setPaneFilters(PaneFilters(isShown: true, names: [NameFilter(text: "p", mode: .contains)]))
            content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { (viewer.path?.string ?? "") == real(harness, "p1.jpg") })
            content.setNameFilter(at: 0, to: NameFilter(text: "p2", mode: .contains))
            #expect(await waitUntil { content.selection.paths == [DiskPath(real(harness, "p2.jpg"))] })
            #expect(await waitUntil { (viewer.path?.string ?? "") == real(harness, "p2.jpg") })
        }

        // The Viewer view however it came, Space too, is what Remember View, a tab view saved and the Keep box keep:
        // the Viewer, closing to the view it goes back to: a look that saved nothing is no more.
        @Test func theViewerIsKeptAsTheViewWhicheverWayItCame() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            #expect(pane.shownKeeps.view == .viewer && pane.shownKeeps.viewerClosesTo == .icons)
            let state = pane.tabViewState
            #expect(state.settings.view == .viewer && state.settings.viewerClosesTo == .icons && state.viewerInPlace)
            pane.setFolderViewKeeps(.view, true)
            #expect(pane.folderView?.shown.view == .viewer && pane.folderView?.shown.viewerClosesTo == .icons)
            pane.rememberFolderView()
            #expect(pane.folderViews.views.own(DiskPath(real(harness)))?.keeps.view == .viewer)
        }

        // A view chosen in Folder View Options over the Viewer view with edits not saved asks about them first: Cancel
        // keeps the Viewer view, over the view now chosen; Don't Save shows that view.
        @Test func aViewChosenInFolderViewOptionsOverTheViewerAsksFirst() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            pane.rememberFolderView()
            pane.content.select(paths: [DiskPath(real(harness, "t.txt"))])
            #expect(tab.viewFile())
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { viewer.isText })
            viewer.setEditing(true)
            viewer.textView.insertText("more ", replacementRange: NSRange(location: 0, length: 0))
            pane.setFolderViewValue(.view) { $0.setView(.details) }
            #expect(await waitUntil { tab.frontAlert != nil })
            #expect(pane.content.mode == .viewer, "the Viewer stays while it asks")
            try #require(tab.frontAlert?.buttons.first { $0.title == "Cancel" }).performClick(nil)
            #expect(await waitUntil { pane.viewMode == .viewer })
            #expect(pane.content.mode == .viewer && viewer.isDirty && pane.folderView?.shown.view == .details)
            #expect(pane.viewBeforeViewer == .icons)
            // The same view chosen again, the folder's now: it asks again, and Don't Save shows it.
            pane.setFolderViewValue(.view) { $0.setView(.details) }
            #expect(await waitUntil { tab.frontAlert != nil })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Don\u{2019}t Save" }).performClick(nil)
            #expect(await waitUntil { pane.content.mode == .details })
            #expect(pane.viewMode == .icons && tab.viewerInView == nil)
        }

        // The Viewer view is left in a folder that keeps a view of its own, Space's as ⌘6's:
        // the folder's view shows, and the next folder without one the view the pane had before.
        @Test func theViewerIsLeftInAFolderWithItsOwnView() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            try "inside\n".write(to: harness.folder.appending("Alpha/a.txt"), atomically: true, encoding: .utf8)
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "Alpha/a.txt"))) != nil })
            pane.setFolderViewValue(.view) { $0.setView(.details) }
            pane.rememberFolderView()
            tab.go(to: DiskPath(real(harness)))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "p1.jpg"))) != nil })
            pane.content.select(paths: [DiskPath(real(harness, "p1.jpg"))])
            #expect(tab.viewFile())
            tab.go(to: DiskPath(real(harness, "Alpha")))
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Alpha")) && !tab.isNavigating })
            #expect(pane.content.mode == .details && tab.shownViewMode == .details && pane.viewMode == .icons)
            #expect(pane.shownFolderView?.hasUnsavedChanges == false && tab.viewerInView == nil)
            tab.go(to: DiskPath(real(harness)))
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness)) && !tab.isNavigating })
            #expect(pane.content.mode == .icons, "the Viewer left stays left")
        }

        // Over search results, which come without their tags, the strip asks for the tags of its places on screen and
        // shows their dots, as the results' lists do.
        @Test func theStripShowsTheTagsOfSearchResults() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try TestPictures.writeJPEG(width: 60, height: 40, color: .red, to: harness.folder.appending("q.jpg"))
            try FinderTags.write(
                [FinderTag(name: "Red", color: .red)], to: DiskPath(harness.folder.appending("q.jpg").path))
            let tab = try await opened(harness)
            let engine = FakeSearchEngine()
            tab.search.session.engine = engine
            tab.search.session.timers = TestTimers()
            engine.finds = { _ in (["p1.jpg", "q.jpg"], false, false) }
            let pane = tab.activePane
            tab.search.session.submit("p")
            try #require(await waitUntil { pane.searchStore?.showsResults == true && pane.content.entries.count == 2 })
            pane.content.select(paths: [DiskPath(pane.content.entries[0].path.string)])
            #expect(tab.viewFile())
            harness.layout(tab)
            let viewer = try #require(tab.viewerInView)
            let shownBefore = viewer.filmstrip.listsShown
            // The dots come as the tags are read, in place: the strip neither made again nor scrolled back.
            #expect(
                await waitUntil {
                    viewer.strip?.filmstripItems.contains {
                        $0.path.string.hasSuffix("q.jpg") && $0.tagColors == [.red]
                    }
                        == true
                })
            #expect(viewer.filmstrip.listsShown == shownBefore)
        }

        // A saved record of the Viewer view keeps the view before it; one that doesn't say it has none.
        @Test func theViewerRecordKeepsTheViewBefore() throws {
            let kept = ViewerPreference(path: "/a/b.txt", before: .icons)
            let data = try JSONEncoder().encode(kept)
            #expect(try JSONDecoder().decode(ViewerPreference.self, from: data) == kept)
            let node = try JSONDecoder().decode(JSONNode.self, from: data)
            #expect(ViewerPreference.sanitize(node)?.before == .icons)
            let earlier = try JSONDecoder().decode(
                JSONNode.self, from: Data(#"{"mode":"inPlace","path":"/a/b.txt","preview":true,"editing":false}"#.utf8))
            #expect(ViewerPreference.sanitize(earlier) == ViewerPreference(path: "/a/b.txt"))
            #expect(ViewerPreference(path: "/a", before: .viewer).before == nil)
        }
    }
}
