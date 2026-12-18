// The Viewer view does what a list does where nothing of its own stands in the way: Return on any card runs its button,
// a double-click in the strip opens what a list's double-click opens, as Opening Files says for the preview views, a
// right-click with no item shown gives the folder's menu, items cut or copied are marked in the strip, Quick Look and
// Share start from the item's place, and several items shown together have the Viewer's own captions, as its other
// options are its own.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerAsAListTests {
        private func real(_ harness: ExplorerHarness, _ name: String = "") -> String {
            guard let resolved = realpath(harness.folder.path, nil) else { return harness.folder.path + "/" + name }
            defer { free(resolved) }
            let folder = String(cString: resolved)
            return name.isEmpty ? folder : folder + "/" + name
        }

        /// A tab on the harness's folder with two pictures, an app, an installer, a script, a web link and a link to
        /// the installer, read, in Icons.
        private func opened(_ harness: ExplorerHarness) async throws -> MainWindowController {
            let folder = harness.folder
            try TestPictures.writeJPEG(width: 60, height: 40, color: .blue, to: folder.appending("p1.jpg"))
            try TestPictures.writeJPEG(width: 60, height: 40, color: .green, to: folder.appending("p2.jpg"))
            try Data([0, 1, 2, 3]).write(to: folder.appending("c.pkg"))
            try "#!/bin/sh\necho hi\n".write(to: folder.appending("f.command"), atomically: true, encoding: .utf8)
            let webloc = try PropertyListSerialization.data(
                fromPropertyList: ["URL": "https://example.com/page"], format: .xml, options: 0)
            try webloc.write(to: folder.appending("e.webloc"))
            try FileManager.default.createDirectory(
                at: folder.appending("Tool.app/Contents/MacOS"), withIntermediateDirectories: true)
            let info = try PropertyListSerialization.data(
                fromPropertyList: [
                    "CFBundleShortVersionString": "3.2", "CFBundlePackageType": "APPL",
                    "CFBundleIdentifier": "com.example.browsey-test-tool",
                ], format: .xml, options: 0)
            try info.write(to: folder.appending("Tool.app/Contents/Info.plist"))
            try FileManager.default.createSymbolicLink(
                atPath: folder.appending("Setup link").path, withDestinationPath: folder.appending("Beta/c.pkg").path)
            try Data([0, 1]).write(to: folder.appending("Beta/c.pkg"))
            let tab = try await harness.open()
            // The Viewer view goes on into the folders gone to.
            tab.updatePreferences { $0.leavesViewerInAnotherFolder = false }
            tab.perform(.refreshOrApplySearchSort)
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "Setup link"))) != nil }
            )
            tab.perform(.viewAsIcons)
            return tab
        }

        /// `path` selected alone, shown in the Viewer view.
        private func show(_ path: String, in tab: MainWindowController) throws -> ViewerController {
            tab.activePane.content.select(paths: [DiskPath(path)])
            if tab.activePane.viewer == nil { tab.perform(.viewFile) }
            return try #require(tab.activePane.viewer)
        }

        /// Return pressed with the keyboard in the viewer, given to its own keys as the window gives them: no window
        /// event is sent.
        private func pressReturn(in viewer: ViewerController) throws -> Bool {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
            let root = try #require(viewer.view as? ViewerRootView)
            return root.onKey(event)
        }

        // Return on any card does what its button does, as Return opens what a list opens: an app, an installer, a
        // script and a web link are handed to macOS; a link whose original isn't shown shows the original.
        @Test func returnOnAnyCardRunsItsButton() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            var handed: [String] = []
            tab.openFile = { handed.append($0.path) }
            for name in ["Tool.app", "c.pkg", "f.command", "e.webloc"] {
                let viewer = try show(real(harness, name), in: tab)
                #expect(await waitUntil { viewer.fileName == name && viewer.shownCard != nil }, "\(name)")
                #expect(try pressReturn(in: viewer), "\(name)")
                #expect(await waitUntil { handed.last == real(harness, name) }, "\(name): \(handed)")
            }
            #expect(handed.count == 4)
            let viewer = try show(real(harness, "Setup link"), in: tab)
            #expect(await waitUntil { viewer.shownCard == .link })
            #expect(try pressReturn(in: viewer))
            #expect(await waitUntil { samePath(tab.activePane.shownFolderPath, real(harness, "Beta")) })
            #expect(
                await waitUntil { tab.activePane.content.selection.paths == [DiskPath(real(harness, "Beta/c.pkg"))] })
            // Over a picture Return does nothing, as before.
            tab.go(to: DiskPath(real(harness)))
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "p1.jpg"))) != nil })
            let picture = try show(real(harness, "p1.jpg"), in: tab)
            #expect(await waitUntil { picture.fileName == "p1.jpg" && picture.file != nil })
            #expect(try !pressReturn(in: picture))
        }

        // A double-click in the strip opens what a list's double-click opens: an app is handed to macOS, a folder goes
        // in, the pane staying in the Viewer view, whatever Opening Files says; a picture follows Opening Files' column
        // for Preview Grid and Rows, shown already under Show in Viewer (as at first), opened in its app under Open
        // with its app, ⌥ making the other choice once.
        @Test func aDoubleClickInTheStripOpensWhatAListOpens() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            var handed: [String] = []
            tab.openFile = { handed.append($0.path) }
            #expect(tab.preferences.doubleClickAction(in: .previews) == .viewer)
            _ = try show(real(harness, "Tool.app"), in: tab)
            let app = try #require(pane.content.position(of: DiskPath(real(harness, "Tool.app"))))
            tab.filmstripOpened(app, in: pane)
            #expect(await waitUntil { handed == [real(harness, "Tool.app")] })
            let picture = real(harness, "p1.jpg")
            pane.content.select(paths: [DiskPath(picture)])
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(picture))), in: pane)
            // Nothing to wait for but a picture shown already: the folder after it is the mark it opened nothing.
            pane.content.select(paths: [real(harness, "Alpha")].map(DiskPath.init))
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(real(harness, "Alpha")))), in: pane)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Alpha")) && !pane.isNavigating })
            #expect(pane.content.mode == .viewer && handed == [real(harness, "Tool.app")], "the picture opened nothing")

            tab.go(to: DiskPath(real(harness)))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(picture)) != nil && !pane.isNavigating })
            _ = try show(picture, in: tab)
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(picture))), option: true, in: pane)
            #expect(await waitUntil { handed.last == picture }, "⌥ opens it in its app: \(handed)")
            tab.updatePreferences { $0.previewsDoubleClickAction = .open }
            handed = []
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(picture))), in: pane)
            #expect(await waitUntil { handed == [picture] }, "Open with its app: \(handed)")
            handed = []
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(picture))), option: true, in: pane)
            pane.content.select(paths: [real(harness, "Beta")].map(DiskPath.init))
            tab.filmstripOpened(try #require(pane.content.position(of: DiskPath(real(harness, "Beta")))), in: pane)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Beta")) && !pane.isNavigating })
            #expect(pane.content.mode == .viewer && handed.isEmpty, "⌥ shows it, shown already; a folder goes in")
        }

        // A right-click on the large area with no item shown gives the folder's menu, as a list's empty part does.
        @Test func aRightClickWithNoItemShownGivesTheFoldersMenu() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            tab.activePane.content.select(paths: [])
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.showsNothing })
            let titles = try #require(viewer.fileContextMenu()).items.map(\.title)
            #expect(titles.contains("New Folder"), "\(titles)")
            #expect(titles.contains { $0.hasPrefix("Paste") }, "\(titles)")
        }

        // Items cut or copied are marked in the strip as in the list, the mark gone once the clipboard lets them go.
        @Test func itemsCutOrCopiedAreMarkedInTheStrip() async throws {
            let harness = try ExplorerHarness.windowless()
            for name in ["p1.jpg", "p2.jpg"] {
                try TestPictures.writeJPEG(width: 60, height: 40, color: .blue, to: harness.folder.appending(name))
            }
            let window = try await WritingWindow.open(in: harness)
            let tab = window.tab
            let p1 = window.folder.appendingPathComponent("p1.jpg").path
            window.select(["p1.jpg"])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.filmstrip.items.contains { $0.path == DiskPath(p1) } })
            #expect(viewer.filmstrip.clipboardMark(DiskPath(p1)) == nil)
            tab.perform(.cutSelection)
            #expect(await waitUntil { viewer.filmstrip.clipboardMark(DiskPath(p1)) == .cut })
            tab.perform(.copySelection)
            #expect(await waitUntil { viewer.filmstrip.clipboardMark(DiskPath(p1)) == .copy })
            tab.perform(.clearClipboard)
            #expect(await waitUntil { viewer.filmstrip.clipboardMark(DiskPath(p1)) == nil })
            // The badge has the place's bottom right corner, the tags the top right: they never meet.
            let place = NSRect(x: 0, y: 0, width: FilmstripView.place, height: FilmstripView.place)
            let badge = FilmstripView.clipboardBadge(in: place)
            #expect(place.contains(badge) && !badge.intersects(FilmstripView.tagBackdrop(in: place, count: 7)))
            await window.close()
        }

        // The Viewer view has its own captions for several shown: View ▸ Captions works in it and changes its own,
        // Preview Grid's left as they were; the pane keeps them, and a folder's view that keeps them keeps the change,
        // unsaved.
        @Test func theViewerHasItsOwnCaptions() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let pane = tab.activePane
            let grid = pane.content.columnState.previewLooks.grid
            pane.content.selectionChanged(
                ContentSelection(paths: [real(harness, "p1.jpg"), real(harness, "p2.jpg")].map(DiskPath.init)))
            tab.perform(.viewAsViewer)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.showsSeveral })
            #expect(viewer.placeCaptions() == (.name, .under), "names under at first")
            #expect(tab.canPerform(.previewCaptionDetails) && tab.canPerform(.previewCaptionsOver))
            tab.perform(.previewCaptionDetails)
            tab.perform(.previewCaptionsOver)
            #expect(pane.content.viewerCaptions == PreviewCaptions(caption: .details, place: .over))
            #expect(viewer.placeCaptions() == (.details, .over))
            #expect(pane.content.columnState.previewLooks.grid == grid, "Preview Grid's as they were")
            #expect(tab.preferences.viewerCaptions == PreviewCaptions(caption: .details, place: .over))
            let checked = ApplicationMenu.itemStates(tab.menuState, window: .init(explorerFocused: true))
                .first { $0.id == AppCommand.previewCaptionDetails.rawValue }?.checked
            #expect(checked == true)
            // No captions: where they go is dimmed.
            tab.perform(.previewCaptionNone)
            #expect(!tab.canPerform(.previewCaptionsUnder))
            // Kept by the folder's view: a change is its, on screen until Save.
            pane.setFolderViewKeeps(.viewerCaptions, true)
            tab.perform(.updateFolderView)
            tab.perform(.previewCaptionName)
            #expect(pane.folderView?.shown.viewer?.captions?.caption == .name)
            #expect(pane.folderView?.unsaved == [.viewerCaptions])
            #expect(viewer.placeCaptions().captions == .name)
        }

        // Quick Look and Share start from the item's place in the strip, the picture it draws there.
        @Test func quickLookAndShareStartFromTheStrip() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await opened(harness)
            let p1 = real(harness, "p1.jpg")
            let viewer = try show(p1, in: tab)
            #expect(await waitUntil { viewer.filmstrip.items.contains { $0.path == DiskPath(p1) } })
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            let content = tab.activePane.content
            let frame = try #require(
                QuickLookItemFrame.screenFrame(of: DiskPath(p1), entries: content.entries, in: content.view))
            let drawn = try #require(viewer.filmstrip.windowPicture(of: DiskPath(p1)))
            #expect(frame == tab.window?.convertToScreen(drawn.rect))
            #expect(
                QuickLookItemFrame.picture(of: DiskPath(p1), entries: content.entries, in: content.view)?.image != nil)
            // The strip hidden: no place to start from.
            viewer.filmstrip.isHidden = true
            #expect(QuickLookItemFrame.screenFrame(of: DiskPath(p1), entries: content.entries, in: content.view) == nil)
        }
    }
}
