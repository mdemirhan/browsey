import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// A link clicked in Markdown's Preview: a heading of the file, a file or a folder on the disk, one that isn't
    /// there, and a web page.
    @MainActor
    @Suite struct MarkdownLinkWindowTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            let path = harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// `notes.md` with `markdown` beside `b.json` and the folder Alpha, shown in the Viewer view, read.
        private func notesInPlace(
            _ harness: ExplorerHarness, _ markdown: String
        ) async throws -> (MainWindowController, ViewerController) {
            try markdown.write(to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            try "{\"b\": 2}\n".write(to: harness.folder.appending("b.json"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(notes)) != nil })
            tab.activePane.content.select(paths: [DiskPath(notes)])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.isText && viewer.previewText.length > 0 })
            return (tab, viewer)
        }

        /// Clicks the link whose text is `text` in the Preview.
        private func click(_ text: String, in viewer: ViewerController) throws {
            let shown = viewer.previewText
            let range = (shown.string as NSString).range(of: text)
            try #require(range.location != NSNotFound, "\(text) is in the Preview")
            let link = try #require(shown.attribute(.link, at: range.location, effectiveRange: nil))
            viewer.previewView.clicked(onLink: link, at: range.location)
        }

        // A file in the same folder is selected and shows in the Viewer view in place of the one read; Back and
        // Forward go between folders only, so it is no step of theirs. Esc leaves the Viewer view, the file selected.
        @Test func aLinkToAFileSelectsItInTheViewer() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await notesInPlace(harness, "# Notes\n\nSee [the data](b.json).\n")
            let pane = tab.activePane
            let data = real(harness, "b.json")
            let history = pane.navigationHistory

            try click("the data", in: viewer)
            #expect(await waitUntil { viewer.path == DiskPath(data) && viewer.isText })
            #expect(pane.viewer === viewer && tab.shownViewMode == .viewer)
            #expect(viewer.textView.string == "{\"b\": 2}\n")
            #expect(pane.content.selection.paths == [DiskPath(data)])
            #expect(pane.navigationHistory == history, "no step of Back")

            try #require(pane.viewer).previewView.cancelOperation(nil)
            #expect(await waitUntil { pane.viewer == nil })
            #expect(pane.content.selection.paths == [DiskPath(data)])
        }

        // A link to a heading of the file brings it to the top of the Preview, whatever its letter case; one to a
        // file in another folder goes to that folder, a step of Back, the Viewer view kept, and selects the file, its
        // Preview at the heading the link names. Back goes back to the folder the link was in, leaving the Viewer.
        @Test func aLinkToAHeadingGoesThereInThisFileOrTheOneItNames() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let filler = (0..<200).map { "Paragraph \($0)." }.joined(separator: "\n\n")
            // Each heading has a page after it, so it can come to the top.
            let guideText = "# Guide\n\n\(filler)\n\n## Usage `now`\n\nRun it.\n\n\(filler)\n"
            try guideText.write(to: harness.folder.appending("Alpha/guide.md"), atomically: true, encoding: .utf8)
            let markdown =
                "# Notes\n\n[Later](#The-End) and [the guide](Alpha/guide.md#usage-now)\n\n\(filler)\n\n## The End\n\nDone.\n\n\(filler)\n"
            let (tab, viewer) = try await notesInPlace(harness, markdown)
            let pane = tab.activePane
            let clip = try #require(viewer.previewView.enclosingScrollView).contentView
            func topLine(_ viewer: ViewerController) -> Int? {
                MarkdownRendering.sourceLine(
                    at: viewer.previewView.firstCharacterShown, in: viewer.previewView.attributedString())
            }
            let endLine = try #require(MarkdownLink.headingLine("the-end", in: markdown))
            let history = pane.navigationHistory

            try click("Later", in: viewer)
            #expect(clip.bounds.origin.y > 0)
            #expect(topLine(viewer) == endLine)
            #expect(pane.navigationHistory == history, "a heading is no step of Back")

            clip.scroll(to: .zero)
            try click("the guide", in: viewer)
            let guide = real(harness, "Alpha/guide.md")
            #expect(await waitUntil { pane.viewer?.path == DiskPath(guide) && pane.viewer?.isText == true })
            let opened = try #require(pane.viewer)
            #expect(samePath(pane.shownFolderPath, real(harness, "Alpha")) && tab.shownViewMode == .viewer)
            #expect(pane.content.selection.paths == [DiskPath(guide)])
            let usage = try #require(MarkdownLink.headingLine("usage-now", in: guideText))
            #expect(await waitUntil { topLine(opened) == usage }, "\(String(describing: topLine(opened)))")

            // Back is going to another folder: the Viewer is left there, as Close the Viewer when opening another
            // folder is on at first.
            tab.perform(.goBack)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, ".")) })
            #expect(tab.shownViewMode != .viewer)
        }

        // Another file starts at its top, by a link or by Next Item, wherever the Preview of the one before was
        // scrolled to.
        @Test func anotherFileShownStartsAtItsTop() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let filler = (0..<200).map { "Paragraph \($0)." }.joined(separator: "\n\n")
            try "# Other\n\n\(filler)\n".write(
                to: harness.folder.appending("other.md"), atomically: true, encoding: .utf8)
            let (tab, viewer) = try await notesInPlace(harness, "# Notes\n\n\(filler)\n\n[The other](other.md)\n")
            let clip = try #require(viewer.previewView.enclosingScrollView).contentView
            func scrollDown() {
                clip.scroll(to: NSPoint(x: 0, y: 2000))
                clip.enclosingScrollView?.reflectScrolledClipView(clip)
            }
            scrollDown()
            #expect(clip.bounds.origin.y > 1000)

            try click("The other", in: viewer)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "other.md")) && viewer.isText })
            // Its Preview is made off the main thread: shown once made, at its top.
            #expect(await waitUntil { viewer.previewText.string.hasPrefix("Other") })
            #expect(clip.bounds.origin.y == 0)

            scrollDown()
            tab.stepFile(by: -1)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "notes.md")) && viewer.isText })
            #expect(await waitUntil { viewer.previewText.string.hasPrefix("Notes") })
            #expect(clip.bounds.origin.y == 0)
        }

        // A link to a file in another folder that keeps its own view: the pane goes there, the Viewer view staying over
        // that view, the file selected and shown.
        @Test func aLinkIntoAFolderWithItsOwnViewShowsTheFile() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# Inside\n".write(to: harness.folder.appending("Alpha/in.md"), atomically: true, encoding: .utf8)
            let (tab, viewer) = try await notesInPlace(harness, "# Notes\n\nSee [inside](Alpha/in.md).\n")
            let pane = tab.activePane
            // Alpha keeps List as its own view.
            #expect(await tab.navigate(to: DiskPath(real(harness, "Alpha"))))
            tab.setMode(.details)
            pane.rememberFolderView()
            tab.goBack(nil)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "")) && !pane.isNavigating })
            pane.content.select(paths: [real(harness, "notes.md")].map(DiskPath.init))
            tab.perform(.viewFile)
            let shown = try #require(tab.viewerInView)
            #expect(await waitUntil { shown.isText && shown.previewText.length > 0 })
            try click("inside", in: shown)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Alpha")) })
            #expect(await waitUntil { tab.viewerInView?.path == DiskPath(real(harness, "Alpha/in.md")) })
            #expect(
                pane.shownViewMode == .viewer
                    && pane.content.selection.paths == [DiskPath(real(harness, "Alpha/in.md"))])
            _ = viewer
        }

        // A link to a file the folder doesn't show (a hidden one, with hidden files off) says so and leaves the file
        // shown.
        @Test func aLinkToAFileNotShownSaysSo() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "root = true\n".write(to: harness.folder.appending(".editorconfig"), atomically: true, encoding: .utf8)
            let (tab, viewer) = try await notesInPlace(harness, "# Notes\n\nSee [the settings](.editorconfig).\n")
            let notes = real(harness, "notes.md")
            try click("the settings", in: viewer)
            #expect(await waitUntil { tab.frontAlert != nil })
            #expect(tab.frontAlert?.titleLabel.stringValue == "The Linked File Isn\u{2019}t Shown")
            #expect(viewer.path == DiskPath(notes) && tab.activePane.content.selection.paths == [DiskPath(notes)])
            DialogKeys.press(KeyCode.returnKey, "\r", in: tab.window)
            #expect(await waitUntil { tab.frontAlert == nil })
        }

        // A link that another app acts on (its own scheme) is asked about first, Cancel the default: Open hands it to
        // the system, Cancel doesn't. One no app opens beeps and opens nothing. An email address opens at once.
        @Test func aLinkToAnotherAppIsAskedAboutFirst() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await notesInPlace(
                harness,
                "# Notes\n\n[Settings](x-apple-systempreferences:com.apple.Lock), [Nowhere](nothing-opens:a) and "
                    + "[Mail](mailto:a@example.com)\n")
            var handed: [URL] = []
            tab.openFile = { handed.append($0) }
            tab.linkApp = { $0.scheme == "nothing-opens" ? nil : "System Settings" }

            try click("Settings", in: viewer)
            #expect(await waitUntil { tab.frontAlert != nil })
            #expect(tab.frontAlert?.titleLabel.stringValue == "Open This Link in \u{201C}System Settings\u{201D}?")
            #expect(handed.isEmpty)
            DialogKeys.press(KeyCode.returnKey, "\r", in: tab.window)
            #expect(await waitUntil { tab.frontAlert == nil })
            #expect(handed.isEmpty, "Return is Cancel")

            try click("Settings", in: viewer)
            #expect(await waitUntil { tab.frontAlert != nil })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Open" }).performClick(nil)
            #expect(await waitUntil { handed == [URL(string: "x-apple-systempreferences:com.apple.Lock")!] })

            try click("Nowhere", in: viewer)
            try click("Mail", in: viewer)
            #expect(tab.frontAlert == nil)
            #expect(
                handed == [
                    URL(string: "x-apple-systempreferences:com.apple.Lock")!, URL(string: "mailto:a@example.com")!,
                ])
        }

        // A folder opens in the pane as a step of Back, the Viewer view left; one that isn't there says so and leaves
        // the file shown; a web page is handed to the system, and the file stays.
        @Test func aFolderOpensAMissingItemSaysSoAndAWebPageGoesToTheSystem() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await notesInPlace(
                harness, "# Notes\n\n[Gone](gone.md), [the site](https://example.com/a) and [Alpha](Alpha)\n")
            let pane = tab.activePane
            var handed: [URL] = []
            tab.openFile = { handed.append($0) }

            try click("Gone", in: viewer)
            #expect(await waitUntil { tab.frontAlert != nil })
            #expect(tab.frontAlert?.titleLabel.stringValue == "The Linked Item Can\u{2019}t Be Found")
            #expect(pane.viewer === viewer)
            DialogKeys.press(KeyCode.returnKey, "\r", in: tab.window)
            #expect(await waitUntil { tab.frontAlert == nil })

            try click("the site", in: viewer)
            #expect(handed == [URL(string: "https://example.com/a")!])
            #expect(pane.viewer === viewer)

            // A folder: the pane goes there, a step of Back, leaving the Viewer view, as Close the Viewer when opening
            // another folder is on at first.
            try click("Alpha", in: viewer)
            #expect(await waitUntil { samePath(pane.shownFolderPath, real(harness, "Alpha")) })
            #expect(tab.shownViewMode != .viewer)
            #expect(pane.navigationHistory.backTarget.map { samePath($0, real(harness, ".")) } == true)
        }

        // In a Viewer view following the other pane, a file a link leads to is selected there, and the Viewer view stops
        // following, so the other pane's selection doesn't take it away again.
        @Test func aFollowingViewerViewsLinkSelectsTheFileAndStopsFollowing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# Notes\n\nSee [the data](b.json).\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            try "{\"b\": 2}\n".write(to: harness.folder.appending("b.json"), atomically: true, encoding: .utf8)
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { tab.activePane.content.listedEntry(at: DiskPath(notes)) != nil })
            tab.activePane.content.select(paths: [DiskPath(notes)])
            tab.perform(.openSelectionInOtherPane)
            #expect(await waitUntil { tab.otherPane?.viewer != nil })
            let other = try #require(tab.otherPane)
            let viewer = try #require(other.viewer)
            #expect(viewer.follows)
            #expect(await waitUntil { viewer.isText && viewer.previewText.length > 0 })

            try click("the data", in: viewer)
            #expect(await waitUntil { viewer.path == DiskPath(real(harness, "b.json")) && viewer.isText })
            #expect(!viewer.follows && other.content.selection.paths == [DiskPath(real(harness, "b.json"))])
        }
    }
}
