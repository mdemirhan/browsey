// The Viewer's filmstrip has a size and captions of its own, and a side: View ▸
// Captions ▸ Filmstrip and the status bar's options choose its names, None, One Line or Two Lines, in the Viewer view,
// the options, the ⋯ menu and the palette its side, at the bottom or on the right, its inner edge dragged its size,
// said in the status bar as it goes; the pane keeps them, and the app's as set last; a folder's view keeps them on its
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
        private func opened(_ harness: ExplorerHarness) async throws -> (MainWindowController, ViewerController) {
            try TestPictures.writeJPEG(width: 60, height: 40, color: .blue, to: harness.folder.appending("p1.jpg"))
            try TestPictures.writeJPEG(width: 60, height: 40, color: .green, to: harness.folder.appending("p2.jpg"))
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "p2.jpg"))) != nil })
            tab.perform(.viewAsIcons)
            #expect(!tab.canPerform(.filmstripCaptionsOneLine), "the Viewer's alone")
            tab.activePane.content.select(paths: [real(harness, "p1.jpg")].map(DiskPath.init))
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
            #expect(strip.look == .first && strip.stripThickness == FilmstripView.thickness)
            #expect(checked(tab, .filmstripCaptionNone) == true)
            #expect(tab.canPerform(.filmstripCaptionsOneLine) && tab.canPerform(.filmstripCaptionNone))
            tab.perform(.filmstripCaptionsOneLine)
            #expect(pane.content.viewerFilmstrip == FilmstripLook(caption: .oneLine))
            #expect(strip.look.caption == .oneLine)
            #expect(strip.stripThickness == FilmstripView.thickness + FilmstripView.captionRoom(.oneLine))
            #expect(tab.preferences.viewerFilmstrip.caption == .oneLine)
            #expect(checked(tab, .filmstripCaptionsOneLine) == true && checked(tab, .filmstripCaptionNone) == false)
            let bar = pane.content.contentShell.pathBarRow
            #expect(bar.filmstrip?.caption == .oneLine)
            // Two lines: a line taller again.
            tab.perform(.filmstripCaptionsTwoLines)
            #expect(strip.look.caption == .twoLines)
            #expect(strip.stripThickness == FilmstripView.thickness + FilmstripView.captionRoom(.twoLines))
            #expect(checked(tab, .filmstripCaptionsTwoLines) == true)
            // None again: the strip as tall as at first.
            tab.perform(.filmstripCaptionNone)
            #expect(strip.look.caption == FilmstripCaption.none && strip.stripThickness == FilmstripView.thickness)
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
            #expect(strip.stripThickness == FilmstripView.thickness + 32)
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

        // On Right, from the options or the palette: the strip runs down the Viewer's right side under its bar, the
        // file shown beside it; the pane keeps it, and the app's from then on, checked in the menus and listed in the
        // status bar's options. Its left edge dragged sizes it as its top edge did. At Bottom puts it back. Outside the
        // Viewer view it can't be chosen.
        @Test func theSideIsChosenAndKept() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await opened(harness)
            let pane = tab.activePane
            let strip = viewer.filmstrip
            #expect(checked(tab, .filmstripAtBottom) == true && checked(tab, .filmstripOnRight) == false)
            // The palette runs them as it runs a menu item, checked and dimmed as the menus have them; a key given one in
            // Settings is the viewer's while it has the keyboard, as the bar's other commands are.
            #expect(CommandPalette.run(of: .filmstripOnRight) == .menuItem(AppCommand.filmstripOnRight.rawValue))
            #expect(viewer.barCommandApplies(.filmstripOnRight))
            #expect(viewer.runBarCommand(.filmstripOnRight))
            #expect(pane.content.viewerFilmstrip == FilmstripLook(side: .right))
            #expect(tab.preferences.viewerFilmstrip.side == .right)
            #expect(checked(tab, .filmstripOnRight) == true && checked(tab, .filmstripAtBottom) == false)
            #expect(pane.content.contentShell.pathBarRow.filmstrip?.side == .right)
            #expect(strip.isVertical && strip.look.side == .right)
            // Laid out on its side, then told, as the next turn tells it, the depth it has there: with legacy scroll bars
            // a scroller across its places, which more places than show bring, widens it by its own width.
            viewer.view.layoutSubtreeIfNeeded()
            strip.tellPendingThicknessForTesting()
            viewer.view.layoutSubtreeIfNeeded()
            let bounds = viewer.view.bounds
            #expect(strip.frame.maxX == bounds.maxX && strip.frame.width == strip.stripThickness, "\(strip.frame)")
            #expect(strip.frame.maxY == bounds.maxY && strip.frame.minY >= ViewerHeaderView.height, "\(strip.frame)")
            // Names make each place's step longer, not the strip wider.
            tab.perform(.filmstripCaptionsTwoLines)
            #expect(strip.stripThickness == FilmstripView.thickness)
            strip.onResize(96, true)
            #expect(pane.content.viewerFilmstrip == FilmstripLook(size: 96, caption: .twoLines, side: .right))
            #expect(FilmstripView.thickness(for: strip.look) == FilmstripView.thickness + 32)
            viewer.view.layoutSubtreeIfNeeded()
            strip.tellPendingThicknessForTesting()
            viewer.view.layoutSubtreeIfNeeded()
            #expect(strip.frame.width == strip.stripThickness, "\(strip.frame)")
            // Out of the Viewer and back, still on the right; then at the bottom again, as wide as the Viewer.
            tab.perform(.viewAsIcons)
            #expect(!tab.canPerform(.filmstripOnRight) && !tab.canPerform(.filmstripAtBottom))
            tab.perform(.viewAsViewer)
            let back = try #require(pane.viewer)
            #expect(back.filmstrip.look.side == .right)
            tab.perform(.filmstripAtBottom)
            back.view.layoutSubtreeIfNeeded()
            #expect(!back.filmstrip.isVertical && back.filmstrip.frame.width == back.view.bounds.width)
            #expect(tab.preferences.viewerFilmstrip.side == .bottom)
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
            // The side too, on the same line.
            tab.perform(.filmstripOnRight)
            #expect(pane.folderView?.shown.viewer?.filmstrip?.side == .right)
            #expect(viewer.filmstrip.isVertical)
            #expect(tab.preferences.viewerFilmstrip.side == .bottom, "the folder's, not the pane's")
        }
    }
}
