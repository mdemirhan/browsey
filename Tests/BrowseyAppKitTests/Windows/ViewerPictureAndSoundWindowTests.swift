// Checks a picture and a sound in a pane's Viewer view: Copy over a picture, its zoom kept for the next, the next
// opening on the same part, and a sound played and sought with the keys
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import PDFKit
import Testing
import WebKit

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerPictureAndSoundWindowTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            let path = harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab on the harness's folder with two text files beside its folders, read.
        private func tabWithFiles(_ harness: ExplorerHarness) async throws -> MainWindowController {
            try "let a = 1\n".write(to: harness.folder.appending("a.swift"), atomically: true, encoding: .utf8)
            try "{\"b\": 2}\n".write(to: harness.folder.appending("b.json"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            #expect(
                await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(real(harness, "b.json"))) != nil })
            return tab
        }

        private func select(_ path: String, in tab: MainWindowController) {
            tab.activePane.content.select(paths: [DiskPath(path)])
        }

        /// Over a picture, Copy takes the file shown, as Cut does, not the picture's pixels; Add to Copied, Add to Cut
        /// and Remove from Clipboard act on it too, never on the list's selection under it.
        @Test func overAPictureCopyAndTheClipboardsOwnTakeTheFileShown() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePNG(width: 400, height: 300, to: harness.folder.appending("p.png"))
            try writePNG(width: 40, height: 30, to: harness.folder.appending("q.png"))
            let tab = try await tabWithFiles(harness)
            let operations = AppWriteOperations(
                userData: harness.folder.url, directoryService: DirectoryService(), windows: harness.windows,
                trash: .standIn, emptyTrash: { (true, nil) }, log: { _ in })
            defer { withExtendedLifetime(operations) {} }
            let pane = tab.activePane
            let shown = real(harness, "p.png")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "q.png"))) != nil })
            select(shown, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.imageView.image != nil })
            #expect(viewer.keyboardInPages && !viewer.copiesWhatIsSelected)
            let clipboard = tab.services.clipboard
            tab.perform(.editCopy)
            #expect(clipboard.contents.sourcePaths == [DiskPath(shown)])
            #expect(tab.canPerform(.removeFromClipboard))
            tab.perform(.removeFromClipboard)
            #expect(clipboard.contents.sourcePaths.isEmpty)
            #expect(tab.canPerform(.addToCopied) && tab.canPerform(.addToCut))
            tab.perform(.addToCopied)
            #expect(clipboard.contents.sourcePaths == [DiskPath(shown)])
            // Stepped on, Add to Copied adds the next file shown.
            tab.stepFile(by: 1)
            #expect(await waitUntil { viewer.imageView.pixelSize.width == 40 })
            tab.perform(.addToCopied)
            #expect(Set(clipboard.contents.sourcePaths) == [DiskPath(shown), DiskPath(real(harness, "q.png"))])

            // Over text, with the keyboard in it, they act on the file shown too; under a dialog they wait.
            let text = real(harness, "a.swift")
            _ = await tab.closeViewer(in: pane)
            #expect(pane.viewer == nil)
            select(text, in: tab)
            tab.perform(.viewFile)
            let textViewer = try #require(pane.viewer)
            #expect(await waitUntil { textViewer.isText && textViewer.textHasKeyboard })
            #expect(tab.canPerform(.addToCut))
            tab.perform(.addToCut)
            #expect(clipboard.contents.sourcePaths.contains(DiskPath(text)))
            #expect(tab.canPerform(.removeFromClipboard))
            let scrim = InWindowAlerts.present(
                AlertContent(
                    title: "T", message: nil, buttons: [AlertButton(title: "OK", variant: .plain) {}], stacked: nil,
                    accessory: nil, onEscape: {}), in: try #require(tab.window))
            #expect(!tab.canPerform(.removeFromClipboard))
            scrim.dismiss()
        }

        /// A picture opens fitted and never enlarged; it zooms, shows at its actual size (its pixels as points) and
        /// fits the pane, enlarged if small; the next picture opens at the zoom chosen; Space isn't Quick Look's while
        /// a file has the keyboard.
        @Test func aPictureZoomsFitsAndKeepsItsZoomForTheNext() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePNG(width: 4000, height: 3000, to: harness.folder.appending("p.png"))
            try writePNG(width: 40, height: 30, to: harness.folder.appending("q.png"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "q.png"))) != nil })
            select(real(harness, "p.png"), in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.imageView.image != nil })
            let picture = viewer.imageView
            let window = try #require(tab.window)
            window.layoutIfNeeded()
            #expect(picture.pixelSize == NSSize(width: 4000, height: 3000))
            #expect(picture.scale < 1 && picture.fit == .opening)
            #expect(viewer.hasKeyboard && viewer.keyboardInPages)
            #expect(tab.canPerform(.increaseSize) && tab.canPerform(.resetSize) && tab.canPerform(.zoomToFit))

            tab.perform(.resetSize)
            #expect(picture.isActualSize)
            tab.perform(.increaseSize)
            #expect(picture.scale > 1)
            tab.perform(.resetSize)

            // The small one opens at its actual size too, then fits the pane, enlarged.
            tab.stepFile(by: 1)
            #expect(await waitUntil { viewer.imageView.pixelSize.width == 40 })
            #expect(picture.isActualSize)
            tab.perform(.zoomToFit)
            #expect(picture.fits && picture.scale > 1)
            tab.stepFile(by: -1)
            #expect(await waitUntil { viewer.imageView.pixelSize.width == 4000 })
            #expect(picture.fit == .opening && picture.isAtFit && picture.scale < 1)

            // Space with the keyboard in the picture is the picture's, not Quick Look's.
            var quickLooked: [String] = []
            tab.showQuickLook = { quickLooked.append($0.string) }
            window.makeFirstResponder(viewer.keyboardView)
            window.sendEvent(
                try #require(
                    NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: " ",
                        charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49)))
            #expect(quickLooked.isEmpty)
        }

        /// Zoomed in, the next picture opens on the same part of the scene, as a share of its width and height: one
        /// half the size, then, from one turned, the point turned back upright. Fitted, the next opens fitted.
        @Test func theNextPictureZoomedInOpensOnTheSamePart() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePNG(width: 4000, height: 3000, to: harness.folder.appending("shot1.png"))
            try writePNG(width: 2000, height: 1500, to: harness.folder.appending("shot2.png"))
            try writePNG(width: 3000, height: 4000, to: harness.folder.appending("shot3.png"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "shot3.png"))) != nil })
            select(real(harness, "shot1.png"), in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.imageView.image != nil })
            let picture = viewer.imageView
            try #require(tab.window).layoutIfNeeded()
            func near(_ point: CGPoint, _ x: CGFloat, _ y: CGFloat) -> Bool {
                abs(point.x - x) < 0.01 && abs(point.y - y) < 0.01
            }

            tab.perform(.resetSize)
            picture.move(middle: CGPoint(x: 0.75, y: 0.25))
            #expect(near(picture.place.middle, 0.75, 0.25), "\(picture.place.middle)")
            tab.stepFile(by: 1)
            #expect(
                await waitUntil { picture.pixelSize.width == 2000 && picture.image != nil },
                "\(String(describing: viewer.path)) \(picture.pixelSize)")
            #expect(picture.isActualSize)
            #expect(near(picture.place.middle, 0.75, 0.25), "\(picture.place.middle)")

            // Turned a quarter to the right, (0.6, 0.3) on screen is (0.3, 0.4) of the picture upright, where the next
            // one, opening upright, shows.
            #expect(viewer.runPictureCommand(.viewerRotateRight))
            picture.move(middle: CGPoint(x: 0.6, y: 0.3))
            #expect(near(picture.place.middle, 0.6, 0.3), "\(picture.place.middle)")
            tab.stepFile(by: 1)
            #expect(await waitUntil { picture.pixelSize.width == 3000 && picture.image != nil })
            #expect(picture.rotation == PictureRotation() && picture.isActualSize)
            #expect(near(picture.place.middle, 0.3, 0.4), "\(picture.place.middle)")

            // Fitted, the one before opens fitted, whole.
            tab.perform(.zoomToFit)
            tab.stepFile(by: -1)
            #expect(await waitUntil { picture.pixelSize.width == 2000 && picture.image != nil })
            #expect(picture.fit == .opening && picture.isAtFit)
        }

        /// A sound or a movie plays in the pane, paused as it opens: Space plays and pauses, ⌥→ and ⌥← go five seconds
        /// forward and back, and it stops as the viewer closes.
        @Test func aSoundPlaysWithSpaceAndSeeksWithTheArrows() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writeWAV(seconds: 12, to: harness.folder.appending("m.wav"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let m = real(harness, "m.wav")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(m)) != nil })
            select(m, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.mediaView.player != nil })
            let media = viewer.mediaView
            let window = try #require(tab.window)
            #expect(await waitUntil { viewer.keyboardInPages })
            #expect(!media.isPlaying)
            #expect(!tab.canPerform(.increaseSize) && !tab.canPerform(.goToPage))
            func send(_ characters: String, _ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                            windowNumber: window.windowNumber, context: nil, characters: characters,
                            charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode)))
            }
            try send(" ", 49)
            #expect(await waitUntil { media.isPlaying })
            try send(" ", 49)
            #expect(await waitUntil { !media.isPlaying })
            let right = String(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!)
            let left = String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!)
            let start = media.player?.currentTime().seconds ?? 0
            try send(right, 124, [.option, .function, .numericPad])
            #expect(await waitUntil { (media.player?.currentTime().seconds ?? 0) >= start + 4.9 })
            try send(left, 123, [.option, .function, .numericPad])
            #expect(await waitUntil { abs((media.player?.currentTime().seconds ?? 0) - start) < 0.1 })

            try send(" ", 49)
            #expect(await waitUntil { media.isPlaying })
            #expect(await tab.closeViewer(in: pane))
            #expect(await waitUntil { pane.viewer == nil })
            #expect(!media.isPlaying)
        }
    }
}
