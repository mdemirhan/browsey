import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import WebKit

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// The Preview of HTML, SVG, CSV and JSON in a pane's Viewer view: each opens as its Preview, as Markdown does, takes
    /// the keys of the text in Read, and shows the edits typed in its source.
    @MainActor
    @Suite struct ViewerPreviewsWindowTests {
        private func real(_ harness: ExplorerHarness, _ name: String) -> String {
            let path = harness.folder.path + "/" + name
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        /// A tab on the harness's folder with `files` written in it, and the viewer on the first of them.
        private func viewer(
            _ harness: ExplorerHarness, _ files: KeyValuePairs<String, String>
        ) async throws -> (MainWindowController, ViewerController) {
            for (name, text) in files {
                try text.write(to: harness.folder.appending(name), atomically: true, encoding: .utf8)
            }
            let tab = try await harness.open()
            tab.perform(.refreshOrApplySearchSort)
            let pane = tab.activePane
            let first = real(harness, files.first!.key)
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(first)) != nil })
            pane.content.select(paths: [DiskPath(first)])
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { (viewer.path?.string ?? "") == first && viewer.isText })
            return (tab, viewer)
        }

        private func press(
            _ characters: String, _ keyCode: UInt16, in window: NSWindow, _ flags: NSEvent.ModifierFlags = []
        ) throws {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: keyCode))
            (window.firstResponder as? NSView)?.keyDown(with: event)
        }

        // A CSV file opens as a table, the first row its columns' titles: it takes the keyboard, Return is Edit in the
        // source, a row typed there is in the table once Esc is Read again, and find finds in its cells.
        @Test func aCSVFileIsATableThatShowsItsEdits() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await self.viewer(
                harness, ["people.csv": "name,city\nAda,Oslo\n\"Bob, Jr.\",Kyoto\n"])
            func table() -> ViewerTablePreview? {
                viewer.richPreviewIfMade?.tableIfMade.flatMap { $0.isHidden ? nil : $0 }
            }
            #expect(await waitUntil { table()?.table?.rows.count == 3 })
            let shown = try #require(table())
            #expect(shown.tableView.numberOfRows == 2)
            #expect(shown.tableView.tableColumns.map(\.title) == ["", "name", "city"])
            #expect(viewer.scrollView.isHidden)
            tab.focusPane(tab.activePane)
            let window = try #require(tab.window)
            #expect(await waitUntil { window.firstResponder === shown.tableView })

            try press("\r", 36, in: window)
            #expect(viewer.isEditing && !viewer.scrollView.isHidden)
            let end = (viewer.textView.string as NSString).length
            viewer.textView.setSelectedRange(NSRange(location: end, length: 0))
            viewer.textView.insertText("Cy,Lima\n", replacementRange: NSRange(location: end, length: 0))
            viewer.textView.cancelOperation(nil)
            #expect(!viewer.isEditing)
            #expect(await waitUntil { table()?.table?.rows.last == ["Cy", "Lima"] })
            #expect(await waitUntil { window.firstResponder === shown.tableView })

            let finder = try #require(viewer.finder)
            finder.find("KYOTO")
            #expect(await waitUntil { !finder.isFinding && finder.matchCount == 1 })
            #expect(shown.tableView.selectedRow == 1)
        }

        // JSON opens as a tree in the order its text has, and JSON that isn't says where; Source or Preview chosen is
        // one choice for every file that has a Preview, Markdown's too.
        @Test func jsonIsATreeOrSaysWhereItIsntJSON() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await self.viewer(
                harness,
                [
                    "data.json": #"{"zeta": 1, "alpha": [true, null], "mid": {"x": "y"}}"#,
                    "error.json": "{\n  \"a\": 1,\n  \"b\": \n}\n", "notes.md": "# Notes\n",
                ])
            func tree() -> ViewerTreePreview? {
                viewer.richPreviewIfMade?.treeIfMade.flatMap { $0.isHidden ? nil : $0 }
            }
            #expect(await waitUntil { tree()?.root != nil })
            let shown = try #require(tree())
            #expect(shown.root?.children.map(\.name) == ["zeta", "alpha", "mid"])
            // Small enough to open whole: three at the top, two in the array, one in the object.
            #expect(shown.outlineView.numberOfRows == 6)

            // The ⋯ menu's Source or Preview, Revert to Saved and Wrap Lines, from the command palette.
            #expect(tab.paletteKeyCommandCanRun(.viewerPreview) == true)
            #expect(tab.paletteKeyCommandCanRun(.viewerRevert) == false)
            #expect(tab.runPaletteKeyCommand(.viewerPreview))
            #expect(!viewer.scrollView.isHidden && viewer.richPreviewIfMade?.isHidden == true)
            #expect(tab.runPaletteKeyCommand(.viewerPreview))
            #expect(await waitUntil { tree() != nil && viewer.scrollView.isHidden })
            let wraps = viewer.settings.wrapLines
            #expect(tab.runPaletteKeyCommand(.viewerWrapLines))
            #expect(viewer.settings.wrapLines == !wraps)
            #expect(tab.runPaletteKeyCommand(.viewerWrapLines))

            tab.activePane.content.select(paths: [real(harness, "error.json")].map(DiskPath.init))
            #expect(await waitUntil { viewer.richPreviewIfMade?.messageShown != nil })
            #expect(viewer.richPreviewIfMade?.messageShown?.contains("Line 4, column 1") == true)

            viewer.setPreview(false, chosen: true)
            #expect(!viewer.scrollView.isHidden)
            tab.activePane.content.select(paths: [real(harness, "notes.md")].map(DiskPath.init))
            #expect(await waitUntil { (viewer.path?.string ?? "") == real(harness, "notes.md") && viewer.isText })
            #expect(!viewer.scrollView.isHidden && viewer.previewView.enclosingScrollView?.isHidden == true)
            viewer.setPreview(true, chosen: true)
        }

        // An HTML page shows as a browser draws it, with its style sheet beside it, but none of its scripts run, and
        // edits not saved show once it is read again.
        @Test func anHTMLPageShowsWithoutItsScriptsAndWithItsEdits() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let page = """
                <html><head><title>Kept</title><link rel="stylesheet" href="site.css">
                <script>document.title = "Ran";</script></head>
                <body><p id="p">The keeper's log.</p></body></html>
                """
            let (_, viewer) = try await self.viewer(
                harness, ["page.html": page, "site.css": "p { color: rgb(255, 0, 0); }"])
            func web() -> WKWebView? { viewer.richPreviewIfMade?.webIfMade?.webView }
            func ask(_ script: String) async -> String? {
                guard let web = web() else { return nil }
                return try? await web.callAsyncJavaScript(script, arguments: [:], contentWorld: .defaultClient)
                    as? String
            }
            #expect(await waitUntil { web().map { !$0.isLoading && $0.url != nil } ?? false })
            var color: String?
            for _ in 0..<40 where color != "rgb(255, 0, 0)" {
                color = await ask("return getComputedStyle(document.getElementById('p')).color")
                if color != "rgb(255, 0, 0)" { try await Task.sleep(for: .milliseconds(50)) }
            }
            #expect(color == "rgb(255, 0, 0)")
            #expect(await ask("return document.title") == "Kept")

            viewer.setEditing(true)
            let text = viewer.textView.string as NSString
            let at = text.range(of: "</body>").location
            viewer.textView.setSelectedRange(NSRange(location: at, length: 0))
            viewer.textView.insertText("<p>Added.</p>", replacementRange: NSRange(location: at, length: 0))
            viewer.setEditing(false)
            var body: String?
            for _ in 0..<80 where body?.contains("Added.") != true {
                body = await ask("return document.body ? document.body.innerText : ''")
                if body?.contains("Added.") != true { try await Task.sleep(for: .milliseconds(50)) }
            }
            #expect(body?.contains("Added.") == true)
        }

        // A page says what it has selected when asked: with nothing, ⌘C copies the file and a right-click has the
        // file's menu; with text selected, Copy is the page's, leading the file's menu, whose Copy is Copy File. None
        // of WebKit's own items show.
        @Test func anHTMLPagesCopyAndRightClickFollowWhatIsSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "<html><body><p id=\"p\">The keeper's log.</p></body></html>".write(
                to: harness.folder.appending("page.html"), atomically: true, encoding: .utf8)
            // A window that writes, so Copy can put the file on the clipboard.
            let writing = try await WritingWindow.open(in: harness)
            let tab = writing.tab
            writing.select(["page.html"])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { (viewer.path?.string ?? "") == real(harness, "page.html") })
            func web() -> WKWebView? { viewer.richPreviewIfMade?.webIfMade?.webView }
            #expect(await waitUntil { web().map { !$0.isLoading && $0.url != nil } ?? false })
            let page = try #require(web())
            let window = try #require(tab.window)
            #expect(window.makeFirstResponder(page))
            #expect(viewer.pageWithKeyboard === page)
            func titles(_ menu: NSMenu?) -> [String] {
                menu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title) ?? []
            }

            // Nothing selected: the file.
            #expect(await viewer.askPageSelection(page) == false)
            #expect(!viewer.copiesWhatIsSelected)
            let unselected = titles(viewer.pageMenu(page, selected: await viewer.askPageSelection(page)))
            #expect(unselected.contains("Copy") && !unselected.contains("Copy File"), "\(unselected)")
            tab.perform(.editCopy)
            #expect(
                await waitUntil { tab.services.clipboard.contents.sourcePaths.map(\.name) == ["page.html"] })

            // Text selected: the page's Copy.
            _ = try await page.callAsyncJavaScript(
                "getSelection().selectAllChildren(document.getElementById('p'))", arguments: [:],
                contentWorld: .defaultClient)
            #expect(await viewer.askPageSelection(page) == true)
            #expect(viewer.copiesWhatIsSelected)
            let selected = try #require(viewer.pageMenu(page, selected: await viewer.askPageSelection(page)))
            #expect(
                titles(selected).first == "Copy Selected Text" && titles(selected).contains("Copy File"),
                "\(titles(selected))")
            #expect(selected.items.first?.target === page && selected.items.first?.action == #selector(NSText.copy(_:)))
        }

        // A right-click on a page or a drawing has the file's menu in place of WebKit's: a drawing's opens at once; a
        // page's once the page has said what it has selected, Copy Selected Text on top, for the latest right-click
        // alone. It opens from the run loop, not from a task, so the menu's own tasks (Open With's apps, the tags'
        // colors) run while it is open.
        @Test func aRightClickOnAPageOpensTheFilesMenuOnceThePageHasAnswered() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"/>"#
            let (tab, viewer) = try await self.viewer(
                harness, ["page.html": "<html><body><p id=\"p\">The keeper's log.</p></body></html>", "logo.svg": svg])
            func web() -> WKWebView? { viewer.richPreviewIfMade?.webIfMade?.webView }
            #expect(await waitUntil { web().map { !$0.isLoading && $0.url != nil } ?? false })
            let page = try #require(web())
            let window = try #require(tab.window)
            harness.layout(tab)
            final class Opened {
                var menus: [NSMenu] = []
                var taskRanWhileOpen = false
            }
            let opened = Opened()
            tab.popUpViewerMenu = { menu, _, _ in
                opened.menus.append(menu)
                // As a menu tracks the mouse: a run loop of its own, in which a task of the main actor's must run.
                var ran = false
                Task { @MainActor in ran = true }
                let until = Date().addingTimeInterval(1)
                while !ran, Date() < until { RunLoop.current.run(mode: .eventTracking, before: until) }
                opened.taskRanWhileOpen = ran
            }
            func rightClick(on view: NSView) -> NSEvent? {
                let point = view.convert(NSPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)
                return NSEvent.mouseEvent(
                    with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            }

            _ = try await page.callAsyncJavaScript(
                "getSelection().selectAllChildren(document.getElementById('p'))", arguments: [:],
                contentWorld: .defaultClient)
            // Two right-clicks before the page answers: the menu of the latest opens, once.
            #expect(tab.handleViewerRightClick(try #require(rightClick(on: page))))
            #expect(tab.handleViewerRightClick(try #require(rightClick(on: page))))
            #expect(opened.menus.isEmpty)
            #expect(await waitUntil { !opened.menus.isEmpty })
            // The page answers in the order it is asked: once it has answered one more question, its answers to both
            // right-clicks are in, and the main queue's turns run what they left for the run loop.
            _ = await viewer.askPageSelection(page)
            await drainMainQueue()
            #expect(opened.menus.count == 1)
            #expect(opened.menus.first?.items.first?.title == "Copy Selected Text")
            #expect(opened.taskRanWhileOpen)
            // The window losing the keyboard before the page answers: no menu opens over whatever is in front now.
            opened.menus = []
            #expect(tab.handleViewerRightClick(try #require(rightClick(on: page))))
            tab.windowDidResignKey(Notification(name: NSWindow.didResignKeyNotification, object: window))
            _ = await viewer.askPageSelection(page)
            await drainMainQueue()
            #expect(opened.menus.isEmpty)

            // A drawing: the file's menu at once, no Copy over it.
            opened.menus = []
            tab.activePane.content.select(paths: [real(harness, "logo.svg")].map(DiskPath.init))
            #expect(await waitUntil { viewer.richPreviewIfMade?.showsDrawing == true })
            harness.layout(tab)
            let drawing = try #require(web())
            #expect(tab.handleViewerRightClick(try #require(rightClick(on: drawing))))
            #expect(opened.menus.count == 1)
            // Opened at once from the window's own handling of the press: here the test's task
            // calls it, so whether other tasks run while it is open says nothing of the app's.
            #expect(opened.menus.first?.items.first?.title != "Copy Selected Text")
        }

        // What is selected in a form's field, or in a frame of an old frameset page, is a selection of the page's.
        @Test func aFieldsSelectionAndAFramesCountAsThePagesSelection() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (tab, viewer) = try await self.viewer(
                harness,
                [
                    "form.html": "<html><body><input id=\"q\" value=\"harbour tides\"></body></html>",
                    "frames.html": "<html><frameset rows=\"*\"><frame src=\"inner.html\"></frameset></html>",
                    "inner.html": "<html><body><p id=\"p\">Inner words.</p></body></html>",
                ])
            func web() -> WKWebView? { viewer.richPreviewIfMade?.webIfMade?.webView }
            func loaded(_ name: String) async -> Bool {
                // The web view showing that file's page, loaded: the one before stays until the next one loads.
                await waitUntil {
                    guard (viewer.path?.string ?? "") == self.real(harness, name), let page = web(), !page.isLoading,
                        let shown = page.url.flatMap(PreviewPages.path(of:))
                    else { return false }
                    return samePath(shown, self.real(harness, name))
                }
            }
            #expect(await loaded("form.html"))
            let page = try #require(web())
            #expect(await viewer.askPageSelection(page) == false)
            _ = try await page.callAsyncJavaScript(
                "const q = document.getElementById('q'); q.focus(); q.setSelectionRange(0, 7)", arguments: [:],
                contentWorld: .defaultClient)
            #expect(await viewer.askPageSelection(page) == true)

            tab.activePane.content.select(paths: [real(harness, "frames.html")].map(DiskPath.init))
            #expect(await loaded("frames.html"))
            #expect(await viewer.askPageSelection(page) == false)
            let selectInFrame = """
                const inner = document.querySelector('frame').contentDocument;
                inner.getSelection().selectAllChildren(inner.getElementById('p'));
                """
            // The frame loads after its page: asked until its words are there to select.
            var selected: Bool?
            for _ in 0..<40 where selected != true {
                _ = try? await page.callAsyncJavaScript(selectInFrame, arguments: [:], contentWorld: .defaultClient)
                selected = await viewer.askPageSelection(page)
                if selected != true { try await Task.sleep(for: .milliseconds(50)) }
            }
            #expect(selected == true)
        }

        // An SVG drawing has no text to select: its right-click is the file's menu alone.
        @Test func anSVGDrawingsRightClickIsTheFilesMenu() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let svg =
                #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10"/></svg>"#
            let (_, viewer) = try await self.viewer(harness, ["logo.svg": svg])
            #expect(await waitUntil { viewer.richPreviewIfMade?.showsDrawing == true })
            let page = try #require(viewer.richPreviewIfMade?.webIfMade?.webView)
            #expect(viewer.page(at: page) == nil)
            let menu = viewer.fileMenuInPlaceOfTheirs(at: page)
            let titles = menu?.items.filter { !$0.isSeparatorItem }.map(\.title) ?? []
            #expect(titles.contains("Copy") && !titles.contains("Copy File") && titles.contains("Move to Trash"))
        }

        // An SVG drawing opens fitted to the room, and zooms as a picture: in and out from there, to its own size, and
        // back to fit.
        @Test func anSVGDrawingZoomsAsAPicture() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let svg =
                #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"><rect width="20" height="10"/></svg>"#
            let (_, viewer) = try await self.viewer(harness, ["logo.svg": svg])
            #expect(await waitUntil { viewer.richPreviewIfMade?.showsDrawing == true })
            let web = try #require(viewer.richPreviewIfMade?.webIfMade)
            #expect(web.drawingScale == 1)
            #expect(web.drawingSize == CGSize(width: 20, height: 10))
            let steps = try #require(viewer.zoomSteps)
            #expect(steps.contains(.zoomIn) && steps.contains(.zoomOut) && steps.contains(.actualSize))
            #expect(!steps.contains(.fit))
            #expect(viewer.zoom(.zoomIn))
            #expect(abs(web.drawingScale - ViewerWebPreview.drawingStep) < 0.001)
            #expect(viewer.zoom(.actualSize))
            #expect(abs(web.drawingScale - (web.drawingActualScale ?? 0)) < 0.001)
            #expect(viewer.zoom(.fit))
            #expect(web.drawingScale == 1)
            // No find in a drawing: its text is a picture's.
            #expect(viewer.finder == nil)
        }

        // The find bar open over a table closes as the viewer steps to what has nothing to find, a drawing or JSON that
        // can't be read, rather than staying open and finding nothing.
        @Test func theFindBarClosesWhereThereIsNothingToFind() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let svg = #"<svg xmlns="http://www.w3.org/2000/svg" width="20" height="10"/>"#
            let (tab, viewer) = try await self.viewer(
                harness, ["data.csv": "name\nAda\n", "logo.svg": svg, "error.json": "{\"a\": }"])
            let pane = tab.activePane
            func findOverTheTable() async {
                pane.content.select(paths: [real(harness, "data.csv")].map(DiskPath.init))
                #expect(await waitUntil { viewer.richPreviewIfMade?.tableIfMade?.isHidden == false })
                viewer.showFind()
                viewer.findBar.field.stringValue = "Ada"
                #expect(viewer.findBarIfMade?.isHidden == false)
            }
            await findOverTheTable()
            pane.content.select(paths: [real(harness, "logo.svg")].map(DiskPath.init))
            #expect(await waitUntil { viewer.richPreviewIfMade?.showsDrawing == true })
            #expect(viewer.findBarIfMade?.isHidden == true)

            await findOverTheTable()
            pane.content.select(paths: [real(harness, "error.json")].map(DiskPath.init))
            #expect(await waitUntil { viewer.richPreviewIfMade?.messageShown != nil })
            #expect(viewer.findBarIfMade?.isHidden == true)
        }

        // JSON that is a single value is one row, which find selects as it would any other.
        @Test func findSelectsASingleValue() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (_, viewer) = try await self.viewer(harness, ["value.json": #""hello""#])
            func tree() -> ViewerTreePreview? {
                viewer.richPreviewIfMade?.treeIfMade.flatMap { $0.isHidden ? nil : $0 }
            }
            #expect(await waitUntil { tree()?.root != nil })
            let shown = try #require(tree())
            #expect(shown.outlineView.numberOfRows == 1)
            let finder = try #require(viewer.finder)
            finder.find("hell")
            #expect(await waitUntil { !finder.isFinding && finder.matchCount == 1 })
            #expect(shown.outlineView.selectedRow == 0)
        }

        // A page whose process stops is made again, but not again within a minute: a page that stops it each time it
        // loads isn't loaded over and over.
        @Test func aPageWhoseProcessStopsIsMadeAgainNotOverAndOver() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let (_, viewer) = try await self.viewer(harness, ["page.html": "<p>Hi</p>"])
            #expect(await waitUntil { viewer.richPreviewIfMade?.webIfMade?.webView?.url != nil })
            let preview = try #require(viewer.richPreviewIfMade?.webIfMade)
            let web = try #require(preview.webView)
            #expect(preview.reloadedAfterStop == nil)
            preview.webViewWebContentProcessDidTerminate(web)
            let first = try #require(preview.reloadedAfterStop)
            #expect(first.made == preview.shows)
            preview.webViewWebContentProcessDidTerminate(web)
            #expect(preview.reloadedAfterStop?.at == first.at)
        }
    }
}
