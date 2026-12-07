// The Viewer's filmstrip has a size and captions of its own (the owner, 2026-12-07): View ▸ Captions ▸ Filmstrip and
// the status bar's options choose its names, None, One Line or Two Lines, in the Viewer view, its top edge dragged its size, said in
// the status bar as it goes; the pane keeps them, and the app's as set last; a folder's view keeps them on its
// Filmstrip line.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerFilmstripTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            guard let resolved = realpath(harness.folder.path, nil) else { return harness.folder.path + "/" + name }
            defer { free(resolved) }
            return String(cString: resolved) + "/" + name
        }

        /// A tab on the harness's folder with two pictures, `p1.jpg` shown in the Viewer view.
        private func opened(_ harness: ExplorerHarness) async throws -> (MainWindowController, TextViewerController) {
            try TestPictures.writeJPEG(width: 60, height: 40, color: .blue, to: harness.folder.appending("p1.jpg"))
            try TestPictures.writeJPEG(width: 60, height: 40, color: .green, to: harness.folder.appending("p2.jpg"))
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: real(harness, "p2.jpg")) != nil })
            tab.perform(.viewAsIcons)
            #expect(!tab.canPerform(.filmstripCaptionsOneLine), "the Viewer's alone")
            tab.activePane.content.select(paths: [real(harness, "p1.jpg")])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.activePane.viewer)
            return (tab, viewer)
        }

        private func checked(_ tab: MainWindowController, _ command: AppCommand) -> Bool? {
            ApplicationMenu.itemStates(tab.menuState, window: .init(explorerFocused: true))
                .first { $0.id == command.rawValue }?.checked
        }

        // At first no captions and places of 64 points; Below makes the strip a line taller, kept by the pane and the
        // app, checked in the menu and listed in the status bar's options.
        @Test func theCaptionsAreChosenFromTheMenuAndKept() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await opened(harness)
            let pane = tab.activePane
            let strip = viewer.filmstrip
            #expect(strip.look == .first && strip.stripHeight == FilmstripView.height)
            #expect(checked(tab, .filmstripCaptionNone) == true)
            #expect(tab.canPerform(.filmstripCaptionsOneLine) && tab.canPerform(.filmstripCaptionNone))
            tab.perform(.filmstripCaptionsOneLine)
            #expect(pane.content.viewerFilmstrip == FilmstripLook(caption: .oneLine))
            #expect(strip.look.caption == .oneLine)
            #expect(strip.stripHeight == FilmstripView.height + FilmstripView.captionRoom(.oneLine))
            #expect(tab.preferences.viewerFilmstrip.caption == .oneLine)
            #expect(checked(tab, .filmstripCaptionsOneLine) == true && checked(tab, .filmstripCaptionNone) == false)
            let bar = pane.content.contentShell.pathBarRow
            #expect(bar.filmstripCaption == .oneLine)
            // Two lines: a line taller again.
            tab.perform(.filmstripCaptionsTwoLines)
            #expect(strip.look.caption == .twoLines)
            #expect(strip.stripHeight == FilmstripView.height + FilmstripView.captionRoom(.twoLines))
            #expect(checked(tab, .filmstripCaptionsTwoLines) == true)
            // None again: the strip as tall as at first.
            tab.perform(.filmstripCaptionNone)
            #expect(strip.look.caption == FilmstripCaption.none && strip.stripHeight == FilmstripView.height)
            // The Viewer's own captions, those of several shown together, are apart.
            #expect(pane.content.viewerCaptions == ViewerKeeps.firstCaptions)
        }

        // The edge let go at another size: the pane keeps it, the places drawn at it, and the app's from then on.
        @Test func theSizeDraggedIsKept() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await opened(harness)
            let pane = tab.activePane
            let strip = viewer.filmstrip
            let bar = pane.content.contentShell.pathBarRow
            #expect(await waitUntil { bar.fileStatus?.isEmpty == false })
            strip.onResize(80, false)
            #expect(bar.fileNote == "Filmstrip: 80 pt", "said as it goes")
            #expect(pane.content.viewerFilmstrip.size == 64, "kept once let go")
            strip.onResize(96, true)
            #expect(bar.fileNote == "Filmstrip: 96 pt")
            #expect(pane.content.viewerFilmstrip.size == 96)
            #expect(strip.look.size == 96 && strip.placeRect(of: 0).width == 96)
            #expect(strip.stripHeight == FilmstripView.height + 32)
            #expect(tab.preferences.viewerFilmstrip.size == 96)
            // Out of the Viewer and back, the same.
            tab.perform(.viewAsIcons)
            tab.perform(.viewAsViewer)
            #expect(try #require(pane.viewer).filmstrip.look.size == 96)
            // Changed while the Viewer was away (as a folder's view or a tab view changes it), the kept Viewer comes
            // back with the change.
            tab.perform(.viewAsIcons)
            pane.content.viewerFilmstripChanged(FilmstripLook(size: 120, caption: .twoLines))
            tab.perform(.viewAsViewer)
            #expect(try #require(pane.viewer).filmstrip.look == FilmstripLook(size: 120, caption: .twoLines))
        }

        // A folder's view that keeps the Filmstrip line takes a change made there, on screen until Save.
        @Test func aFoldersViewKeepsTheFilmstripLine() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await opened(harness)
            let pane = tab.activePane
            pane.setFolderViewKeeps(.viewerFilmstrip, true)
            tab.perform(.updateFolderView)
            tab.perform(.filmstripCaptionsOneLine)
            #expect(pane.folderView?.shown.viewer?.filmstrip?.caption == .oneLine)
            #expect(pane.folderView?.unsaved == [.viewerFilmstrip])
            #expect(viewer.filmstrip.look.caption == .oneLine)
            #expect(tab.preferences.viewerFilmstrip.caption == FilmstripCaption.none, "the folder's, not the pane's")
        }
    }
}
