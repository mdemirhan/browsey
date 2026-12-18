// Checks a PDF and what Quick Look shows in a pane's Viewer view: where they open, the keyboard, find, zoom and
// Copy over them, and a page Quick Look leaves empty asked for again
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import PDFKit
import Testing
import WebKit
import os

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerDocumentWindowTests {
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

        /// The name of the file a viewer shows, for a failure's message.
        private func shown(_ viewer: ViewerController) -> String {
            viewer.path?.name ?? "nothing"
        }

        /// Open in Other Pane on the file selected: the other pane in the Viewer view on it, once its folder is read.
        private func openInOtherPane(_ tab: MainWindowController) async throws -> (BrowserPane, ViewerController) {
            tab.perform(.openSelectionInOtherPane)
            #expect(await waitUntil { tab.otherPane?.viewer != nil })
            let pane = try #require(tab.otherPane)
            return (pane, try #require(pane.viewer))
        }

        // From one file Quick Look shows to another, the keyboard goes on into the new one: Quick Look takes away the
        // view the last one gave it to, and the window was left with it.
        @Test func theKeyboardGoesFromOneQuickLookPreviewToTheNext() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try Data([0, 1, 2, 3, 0, 0xFF, 0xFE, 0]).write(to: harness.folder.appending("c.bin"))
            try Data([0, 4, 5, 6, 0, 0xFF, 0xFE, 0]).write(to: harness.folder.appending("d.bin"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let (b, c, d) = (real(harness, "b.json"), real(harness, "c.bin"), real(harness, "d.bin"))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(d)) != nil })
            let window = try #require(tab.window)
            func previewHasKeyboard(_ viewer: ViewerController) -> Bool {
                viewer.quickLook.preview.map { (window.firstResponder as? NSView)?.isDescendant(of: $0) == true }
                    ?? false
            }
            select(b, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.isText })
            tab.focusPane(pane)
            tab.stepFile(by: 1)
            #expect(await waitUntil { (viewer.path?.string ?? "") == c && previewHasKeyboard(viewer) })
            tab.stepFile(by: 1)
            #expect(await waitUntil { (viewer.path?.string ?? "") == d })
            #expect(await waitUntil { previewHasKeyboard(viewer) }, "\(String(describing: window.firstResponder))")
            tab.stepFile(by: -1)
            #expect(await waitUntil { (viewer.path?.string ?? "") == c })
            #expect(await waitUntil { previewHasKeyboard(viewer) }, "\(String(describing: window.firstResponder))")
        }

        /// Quick Look stops the app when its view is closed out of a window: it is closed as the viewer leaves the
        /// window, whichever way it goes.
        @Test func aFileShownByQuickLookIsClosedAsItsViewerGoes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try Data([0, 1, 2, 3, 0, 0xFF, 0xFE, 0]).write(to: harness.folder.appending("c.bin"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let c = real(harness, "c.bin")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(c)) != nil })

            // In the Viewer view, then another view.
            select(c, in: tab)
            tab.perform(.viewFile)
            let inPlace = try #require(pane.viewer)
            #expect(await waitUntil { inPlace.quickLook.preview != nil })
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { pane.viewer == nil })
            #expect(inPlace.quickLook.preview == nil)

            // In the other pane, then Two Panes off, then on again with it shown anew.
            let (_, beside) = try await openInOtherPane(tab)
            #expect(await waitUntil { beside.quickLook.preview != nil })
            tab.perform(.toggleTwoPanes)
            #expect(beside.quickLook.preview == nil)
            tab.perform(.toggleTwoPanes)
            #expect(await waitUntil { tab.otherPane?.viewer != nil })
            let back = try #require(tab.otherPane?.viewer)
            #expect(await waitUntil { back.quickLook.preview != nil })

            // The window closed with it shown.
            tab.window?.close()
            #expect(back.quickLook.preview == nil)
        }

        // A PDF opens at the top of its first page, opened from the list, stepped to from text, from a PDF scrolled
        // down, and at a zoom kept from the one before: PDFKit kept a place a sixth of a page down as it set the scale.
        @Test func aPDFOpensAtTheTopOfItsFirstPage() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePDF(pages: 3, to: harness.folder.appending("p1.pdf"))
            try writePDF(pages: 3, to: harness.folder.appending("p2.pdf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let (p1, p2) = (real(harness, "p1.pdf"), real(harness, "p2.pdf"))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(p2)) != nil })
            func fromTop(_ viewer: ViewerController) -> CGFloat? {
                guard let scroll = viewer.pdfView.documentView?.enclosingScrollView, let pages = scroll.documentView
                else { return nil }
                let clip = scroll.contentView.bounds
                return pages.isFlipped ? clip.minY - pages.bounds.minY : pages.bounds.maxY - clip.maxY
            }
            func atTop(_ viewer: ViewerController) -> Bool { fromTop(viewer).map { abs($0) < 0.5 } ?? false }
            // The viewer has the path at once and reads the file after: until then the PDF before is still shown,
            // scrolled where it was left.
            func shows(_ viewer: ViewerController, _ path: String) -> Bool {
                (viewer.path?.string ?? "") == path && viewer.pdfView.document?.documentURL?.path == path
            }

            select(p1, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pdfView.document != nil })
            #expect(atTop(viewer), "\(String(describing: fromTop(viewer)))")
            viewer.pdfView.scroll(pages: 1.5)
            #expect(!atTop(viewer))
            tab.stepFile(by: 1)
            #expect(await waitUntil { shows(viewer, p2) })
            #expect(atTop(viewer), "\(String(describing: fromTop(viewer)))")
            // At a zoom kept from the one before.
            tab.perform(.increaseSize)
            viewer.pdfView.scroll(pages: 1)
            tab.stepFile(by: -1)
            #expect(await waitUntil { shows(viewer, p1) })
            #expect(!viewer.pdfView.fitsWidth)
            #expect(atTop(viewer), "\(String(describing: fromTop(viewer)))")
            // From text.
            tab.stepFile(by: -1)
            #expect(await waitUntil { viewer.isText })
            tab.stepFile(by: 1)
            #expect(await waitUntil { shows(viewer, p1) })
            #expect(atTop(viewer), "\(String(describing: fromTop(viewer)))")
        }

        // The text of a Word document can be selected, as a PDF's can: Quick Look turns selecting off in the web view it
        // shows one in, and the viewer turns it on again, for the next document too.
        @Test func aWordDocumentsTextCanBeSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            for (name, words) in [("w1.docx", "First document's words"), ("w2.docx", "Second document's words")] {
                let text = NSAttributedString(string: words + ".\nAnother paragraph.\n")
                let data = try text.data(
                    from: NSRange(location: 0, length: text.length),
                    documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
                try data.write(to: harness.folder.appending(name))
            }
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let (w1, w2) = (real(harness, "w1.docx"), real(harness, "w2.docx"))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(w2)) != nil })
            select(w1, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.hasKeyboard && viewer.quickLook.webView != nil }, "\(shown(viewer))")
            func evaluate(_ script: String) async -> String {
                guard let web = viewer.quickLook.webView else { return "" }
                return (try? await web.evaluateJavaScript(script) as? String) ?? ""
            }
            func selected() async -> String { await evaluate("window.getSelection().toString()") }
            // By the clock, as `waitUntil` waits: Quick Look reads the next document in a process of its own, which a
            // busy Mac can keep for seconds. Giving up, it says what the page showed and what was selected.
            func selectsAll(_ words: String) async -> String? {
                let deadline = ContinuousClock.now + .seconds(30)
                while ContinuousClock.now < deadline {
                    if viewer.hasKeyboard, viewer.performEdit(.editSelectAll), await selected().contains(words) {
                        return nil
                    }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                let page = await evaluate("document.body ? document.body.innerText.slice(0, 80) : 'no body'")
                // 39 characters, `<html><head></head><body></body></html>`: Quick Look's answer was empty.
                let html = await evaluate("String(document.documentElement.outerHTML.length)")
                return "page \"\(page)\" (\(html) characters of HTML), selected \"\(await selected())\", "
                    + "keyboard \(viewer.hasKeyboard), asked again \(viewer.quickLook.emptyPageRetries) times"
            }
            let first = await selectsAll("First document's words")
            #expect(first == nil, "\(first ?? "")")
            tab.stepFile(by: 1)
            #expect(await waitUntil { (viewer.path?.string ?? "") == w2 })
            let second = await selectsAll("Second document's words")
            #expect(second == nil, "\(second ?? "")")
        }

        // A document Quick Look shows in a web view says what it has selected when asked: nothing, and Copy is the file's
        // (a right-click has the file's menu alone); its text selected, Copy is the page's, leading the file's menu.
        @Test func aWordDocumentsCopyAndRightClickFollowWhatIsSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let text = NSAttributedString(string: "The document's words.\nAnother paragraph.\n")
            try text.data(
                from: NSRange(location: 0, length: text.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
            ).write(to: harness.folder.appending("w.docx"))
            // A window that writes, so Copy can put the file on the clipboard.
            let writing = try await WritingWindow.open(in: harness)
            let tab = writing.tab
            writing.select(["w.docx"])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.hasKeyboard && viewer.quickLook.webView != nil }, "\(shown(viewer))")
            let page = try #require(viewer.quickLook.webView)
            func titles(_ menu: NSMenu?) -> [String] {
                menu?.items.filter { !$0.isSeparatorItem && !$0.isHidden }.map(\.title) ?? []
            }
            // Quick Look reads the document in a process of its own: its words may come a moment after the page.
            func words() async -> String {
                (try? await page.evaluateJavaScript("document.body ? document.body.innerText : ''") as? String) ?? ""
            }
            let deadline = ContinuousClock.now + .seconds(30)
            while ContinuousClock.now < deadline, await !words().contains("document's words") {
                try await Task.sleep(for: .milliseconds(100))
            }
            #expect(await words().contains("document's words"))
            #expect(tab.window?.makeFirstResponder(page) == true && viewer.pageWithKeyboard === page)

            _ = try await page.evaluateJavaScript("window.getSelection().removeAllRanges()")
            #expect(await viewer.askPageSelection(page) == false)
            let unselected = titles(viewer.pageMenu(page, selected: await viewer.askPageSelection(page)))
            #expect(unselected.first == "Open" && !unselected.contains("Copy File"), "\(unselected)")
            // ⌘C with nothing selected copies the file.
            tab.perform(.editCopy)
            #expect(
                await waitUntil { tab.services.clipboard.contents.sourcePaths.map(\.name) == ["w.docx"] })

            _ = try await page.evaluateJavaScript("window.getSelection().selectAllChildren(document.body)")
            #expect(await viewer.askPageSelection(page) == true)
            let selected = try #require(viewer.pageMenu(page, selected: await viewer.askPageSelection(page)))
            #expect(
                titles(selected).first == "Copy Selected Text" && titles(selected).contains("Copy File"),
                "\(titles(selected))")
            #expect(selected.items.first?.target === page)
        }

        // A spreadsheet Quick Look shows is to look at, as a Keynote document is: its text isn't selected, ⌘C copies the
        // file, Select All has nothing to select, and the right-click is the file's menu alone.
        @Test func aSpreadsheetIsViewOnly() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try Self.writeSpreadsheet(
                rows: [["Region", "Sales"], ["North", "1200"], ["South", "950"]], to: harness.folder.appending("s.xlsx")
            )
            let writing = try await WritingWindow.open(in: harness)
            let tab = writing.tab
            writing.select(["s.xlsx"])
            tab.perform(.viewFile)
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.hasKeyboard && viewer.quickLook.webView != nil }, "\(shown(viewer))")
            let page = try #require(viewer.quickLook.webView)
            #expect(!viewer.quickLook.letsTextBeSelected)
            #expect(tab.window?.makeFirstResponder(page) == true)
            #expect(viewer.pageWithKeyboard == nil && !viewer.copiesWhatIsSelected)
            #expect(tab.viewerSelectAll(in: tab.activePane) == .nothing)
            let menu = viewer.fileMenuInPlaceOfTheirs(at: page)
            #expect(menu?.items.first?.title == "Open")
            #expect(menu?.items.contains { $0.title == SelectionMenu.copyText || $0.title == "Copy File" } == false)
            tab.perform(.editCopy)
            #expect(
                await waitUntil { tab.services.clipboard.contents.sourcePaths.map(\.name) == ["s.xlsx"] })
            // A Word document's text stays selectable.
            #expect(!QuickLookHost.isSpreadsheet(URL(fileURLWithPath: "/d/w.docx")))
            #expect(QuickLookHost.isSpreadsheet(URL(fileURLWithPath: "/d/s.xls")))
        }

        // Quick Look's page of a Word document that comes empty, as it does when quicklookd quits between making the page
        // and the web view asking it for it, is asked for again: the document shows, its text selectable, the keyboard
        // still in it. Quick Look's page emptied stands in for its empty answer, which only stopping quicklookd at that
        // moment brings on (`docs/process/debugging.md`).
        @Test func aWordDocumentsPageThatComesEmptyIsAskedForAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let text = NSAttributedString(string: "The document's words.\n")
            try text.data(
                from: NSRange(location: 0, length: text.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML]
            ).write(to: harness.folder.appending("e.docx"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let docx = real(harness, "e.docx")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(docx)) != nil })
            select(docx, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            func evaluate(_ script: String) async -> String {
                guard let web = viewer.quickLook.webView else { return "" }
                return (try? await web.evaluateJavaScript(script) as? String) ?? ""
            }
            // By the clock, as `waitUntil` waits, which can't wait on the page's answers.
            func eventually(_ condition: () async -> Bool) async -> Bool {
                let deadline = ContinuousClock.now + .seconds(30)
                while ContinuousClock.now < deadline {
                    if await condition() { return true }
                    try? await Task.sleep(for: .milliseconds(100))
                }
                return false
            }
            func selectsAll() async -> Bool {
                guard viewer.hasKeyboard, viewer.performEdit(.editSelectAll) else { return false }
                return await evaluate("window.getSelection().toString()").contains("The document's words")
            }
            let shown = await eventually(selectsAll)
            let first = await evaluate("document.body.innerText")
            #expect(shown, "page \"\(first)\"")
            let web = try #require(viewer.quickLook.webView)
            _ = try? await web.evaluateJavaScript("document.head.replaceChildren(); document.body.replaceChildren(); 0")
            let emptied = await evaluate("String(document.head.childNodes.length + document.body.childNodes.length)")
            #expect(emptied == "0")
            viewer.quickLook.checkEmptyPage(web)
            // Asked again once, or, on a busy Mac where the page asked again comes empty for a moment first, up to the
            // limit.
            let askedAgain = await eventually {
                let retries = viewer.quickLook.emptyPageRetries
                guard (1...QuickLookHost.emptyPageRetryLimit).contains(retries) else { return false }
                return await selectsAll()
            }
            let page = await evaluate("document.body.innerText")
            #expect(askedAgain, "asked again \(viewer.quickLook.emptyPageRetries) times, page \"\(page)\"")
        }

        /// ⌘F finds in a Word document as in a PDF, in the page Quick Look shows it in: without regard to case or
        /// accents, across a change of style in a word, every match marked and the first shown; the steps go round at
        /// the ends, the bar looks again in the next document, and Done takes the marks away.
        @Test func aWordDocumentFindsAsAPDFDoes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let first = NSMutableAttributedString(string: "The Lighthouse keeper.\nA líghthouse in Spain.\nlight")
            first.append(
                NSAttributedString(string: "house", attributes: [.font: NSFont.boldSystemFont(ofSize: 12)]))
            first.append(NSAttributedString(string: " again.\nNothing else.\n"))
            let second = NSAttributedString(string: "One lighthouse only.\n")
            for (name, text) in [("f1.docx", first), ("f2.docx", second)] {
                let data = try text.data(
                    from: NSRange(location: 0, length: text.length),
                    documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
                try data.write(to: harness.folder.appending(name))
            }
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let (f1, f2) = (real(harness, "f1.docx"), real(harness, "f2.docx"))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(f2)) != nil })
            select(f1, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.hasKeyboard && viewer.canFind }, "\(shown(viewer))")
            let window = try #require(tab.window)
            func marks() async -> Int {
                guard let web = viewer.quickLook.webView else { return -1 }
                let script = "(CSS.highlights.get('browsey-find') || new Set()).size"
                return (try? await web.evaluateJavaScript(script) as? NSNumber)?.intValue ?? -1
            }

            tab.perform(.focusFileSearch)
            #expect(!viewer.findBar.isHidden)
            #expect((window.firstResponder as? NSView)?.isDescendant(of: viewer.findBar) == true)
            #expect(viewer.findBar.field.placeholderString == "Find in Document")
            let find = viewer.quickLook.pageFind
            viewer.findBar.field.stringValue = "lighthouse"
            viewer.findBar.onChange("lighthouse")
            #expect(await waitUntil { !find.isFinding && find.matchCount == 3 }, "\(find.matchCount)")
            #expect(find.matchIndex == 0)
            #expect(await marks() == 3)
            viewer.findBar.onStep(true)
            #expect(await waitUntil { find.matchIndex == 1 })
            viewer.findBar.onStep(false)
            viewer.findBar.onStep(false)
            #expect(await waitUntil { find.matchIndex == 2 })

            // The next document is looked in again, the bar still open.
            tab.stepFile(by: 1)
            #expect(await waitUntil { (viewer.path?.string ?? "") == f2 })
            #expect(await waitUntil { !find.isFinding && find.matchCount == 1 }, "\(find.matchCount)")
            #expect(!viewer.findBar.isHidden)

            viewer.closeFind()
            #expect(viewer.findBar.isHidden && find.matchCount == 0)
            var left = await marks()
            for _ in 0..<40 where left != 0 {
                try? await Task.sleep(for: .milliseconds(50))
                left = await marks()
            }
            #expect(left == 0)
            #expect(
                viewer.quickLook.preview.map { (window.firstResponder as? NSView)?.isDescendant(of: $0) == true }
                    == true)
        }

        /// Markdown's Preview finds in its own bar, as a PDF does, without going to the source; an RTF document is shown
        /// as the document it is, by Quick Look, and found in too. Done takes the marks away.
        @Test func thePreviewAndAnRTFDocumentFindAsAPDFDoes() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# Notes\n\nThe **lighthouse** and the Lighthouse.\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let rich = NSAttributedString(string: "A líghthouse here.\nAnother lighthouse there.\n")
            try rich.data(
                from: NSRange(location: 0, length: rich.length),
                documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
            ).write(to: harness.folder.appending("r.rtf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let (notes, rtf) = (real(harness, "notes.md"), real(harness, "r.rtf"))
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(rtf)) != nil })
            select(notes, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.finder === viewer.previewFind && viewer.hasKeyboard }, "\(shown(viewer))")
            // The Preview is made off the main actor: it shows once made.
            #expect(await waitUntil { viewer.previewView.string.contains("lighthouse") })

            tab.perform(.focusFileSearch)
            #expect(!viewer.findBar.isHidden)
            #expect(viewer.findBar.field.placeholderString == "Find in Preview")
            #expect(viewer.finder === viewer.previewFind, "the Preview stays")
            viewer.findBar.field.stringValue = "lighthouse"
            viewer.findBar.onChange("lighthouse")
            let preview = viewer.previewFind
            #expect(preview.matchCount == 2 && preview.matchIndex == 0)
            viewer.findBar.onStep(true)
            viewer.findBar.onStep(true)
            #expect(preview.matchIndex == 0)
            let first = (viewer.previewView.string as NSString).range(of: "lighthouse")
            func marked() -> Bool {
                viewer.previewView.layoutManager?.temporaryAttribute(
                    .backgroundColor, atCharacterIndex: first.location, effectiveRange: nil) != nil
            }
            #expect(marked())
            viewer.closeFind()
            #expect(viewer.findBar.isHidden && preview.matchCount == 0 && !marked())

            // RTF, in Quick Look's text.
            tab.stepFile(by: 1)
            #expect(
                await waitUntil { (viewer.path?.string ?? "") == rtf && viewer.quickLook.textView != nil },
                "\(shown(viewer))")
            #expect(await waitUntil { viewer.canFind })
            tab.perform(.focusFileSearch)
            #expect(!viewer.findBar.isHidden)
            #expect(viewer.findBar.field.placeholderString == "Find in Document")
            viewer.findBar.field.stringValue = "lighthouse"
            viewer.findBar.onChange("lighthouse")
            #expect(viewer.quickLook.textFind.matchCount == 2)
            viewer.closeFind()
            #expect(viewer.quickLook.textFind.matchCount == 0)
        }

        /// The script in the page Quick Look shows a document in finds in a frame from another origin, as Quick Look
        /// shows a spreadsheet's sheet in, and reads a page of pictures, as Quick Look shows Keynote's slides and Pages'
        /// pages, as pages to step through.
        @Test func thePageScriptFindsInFramesAndStepsPagesOfPictures() async throws {
            let sheet = "<table><tr><td>Lighthouse north</td></tr><tr><td>l\u{ED}ghthouse south</td></tr></table>"
            let server = PageServer([
                "main": "<p>The lighthouse page.</p><iframe style='width: 500px; height: 200px'"
                    + " src='browsey-test://sheet/'></iframe>",
                "sheet": sheet,
            ])
            let configuration = WKWebViewConfiguration()
            configuration.setURLSchemeHandler(server, forURLScheme: "browsey-test")
            let web = WKWebView(frame: NSRect(x: 0, y: 0, width: 600, height: 400), configuration: configuration)
            QuickLookPageScript.install(in: web)
            web.load(URLRequest(url: try #require(URL(string: "browsey-test://main/"))))
            #expect(await waitUntil { !web.isLoading })
            let find = WebPageFind { web }
            find.find("lighthouse")
            #expect(await waitUntil { !find.isFinding })
            #expect(find.matchCount == 3, "\(find.matchCount)")
            #expect(find.matchIndex == 0)
            find.stepMatch(forward: false)
            #expect(await waitUntil { !find.isFinding && find.matchIndex == 2 })
            find.stopFinding()

            let picture = "<div><img width='500' height='400' src='data:image/gif;base64,R0lGODlhAQABAAAAACw='></div>"
            web.loadHTMLString(
                "<body style='margin: 0'>\(String(repeating: picture, count: 3))</body>", baseURL: nil)
            #expect(await waitUntil { !web.isLoading })
            let pages = try await QuickLookPageScript.call(web, ["action": "pages"])
            #expect((pages?["count"] as? NSNumber)?.intValue == 3)
            #expect((pages?["current"] as? NSNumber)?.intValue == 0)
            _ = try await QuickLookPageScript.call(web, ["action": "goToPage", "number": 2])
            let shown = try await QuickLookPageScript.call(web, ["action": "pages"])
            #expect((shown?["current"] as? NSNumber)?.intValue == 2)
        }

        // ⌘C over a PDF copies the file while nothing of its text is selected, and the text once some is.
        @Test func copyOverAPDFCopiesTheFileUnlessTextIsSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePDF(pages: 1, to: harness.folder.appending("d.pdf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let d = real(harness, "d.pdf")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(d)) != nil })
            select(d, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pdfView.document != nil })
            let window = try #require(tab.window)
            window.makeFirstResponder(viewer.pdfView)
            #expect(!viewer.copiesWhatIsSelected)
            viewer.pdfView.selectAll(nil)
            #expect(viewer.copiesWhatIsSelected)
        }

        /// A PDF is drawn by the viewer itself: it takes the keyboard as it opens at the pane's width, the size commands
        /// zoom it and Zoom to Fit takes it back to the pane's width, ← and → go to the next and previous file, the
        /// half-page keys move it, and Tab goes on to the next pane. Nothing else the viewer shows zooms.
        @Test func aPDFTakesTheKeyboardZoomsAndGoesOnToTheNextFile() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePDF(pages: 3, to: harness.folder.appending("d.pdf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let d = real(harness, "d.pdf")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(d)) != nil })
            let window = try #require(tab.window)
            #expect(!tab.canPerform(.zoomToFit))

            select(d, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 3 })
            let pdf = viewer.pdfView
            #expect(await waitUntil { window.firstResponder === pdf })
            window.layoutIfNeeded()
            #expect(pdf.fit == .width)
            #expect(tab.menuState.fileShown)
            #expect(tab.canPerform(.increaseSize) && tab.canPerform(.decreaseSize))
            #expect(pdf.fitsWidth && !tab.canPerform(.zoomToFit))

            let opened = pdf.scaleFactor
            tab.perform(.increaseSize)
            #expect(pdf.scaleFactor > opened)
            #expect(tab.canPerform(.zoomToFit))
            tab.perform(.resetSize)
            #expect(pdf.isActualSize)
            #expect(!tab.canPerform(.resetSize))
            tab.perform(.zoomToFit)
            #expect(pdf.fitsWidth)
            #expect(!tab.canPerform(.zoomToFit))
            window.layoutIfNeeded()
            #expect(abs(pdf.scaleFactor - opened) < 0.005)

            // Preset zoom toggles (25%, 50%, 100% / ⌃Z, 200%) work on PDFs too and toggle back to Fit Width.
            for (command, scale) in [
                (ShortcutCommandID.viewerZoom25, CGFloat(0.25)),
                (.viewerZoom50, 0.5),
                (.viewerZoomActual, 1),
                (.viewerZoom200, 2),
            ] {
                #expect(viewer.runBarCommand(command), "\(command) to \(scale)")
                #expect(abs(pdf.scaleFactor - scale) < 0.005 && !pdf.fitsWidth, "\(command) scale \(pdf.scaleFactor)")
                #expect(viewer.runBarCommand(command), "\(command) back to fit")
                #expect(pdf.fitsWidth, "\(command) fit width")
            }

            func send(_ characters: String, _ ignoring: String, _ keyCode: UInt16, _ flags: NSEvent.ModifierFlags = [])
                throws
            {
                window.sendEvent(
                    try #require(
                        NSEvent.keyEvent(
                            with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0,
                            windowNumber: window.windowNumber, context: nil, characters: characters,
                            charactersIgnoringModifiers: ignoring, isARepeat: false, keyCode: keyCode)))
            }
            // → and ← are the next and the previous file, from a PDF too; Go to Page and the page keys move its pages.
            let right = String(UnicodeScalar(UInt16(NSRightArrowFunctionKey))!)
            let left = String(UnicodeScalar(UInt16(NSLeftArrowFunctionKey))!)
            try send(right, right, 124, [.function, .numericPad])
            #expect(
                await waitUntil {
                    (viewer.path?.string ?? "") != d && viewer.file != nil && viewer.pdfView.document == nil
                })
            try send(left, left, 123, [.function, .numericPad])
            #expect(await waitUntil { (viewer.path?.string ?? "") == d && viewer.pdfView.document?.pageCount == 3 })
            #expect(await waitUntil { window.firstResponder === pdf })
            window.layoutIfNeeded()

            let clip = try #require(pdf.documentView?.enclosingScrollView?.contentView)
            let top = clip.bounds.origin.y
            try send("\u{4}", "d", 2, [.control])
            #expect(abs(clip.bounds.origin.y - top) >= clip.bounds.height / 2 - 1)
            // ⌘=, ⌘+'s other key, which the menu doesn't listen for.
            let fitted = pdf.scaleFactor
            try send("=", "=", 24, [.command])
            #expect(pdf.scaleFactor > fitted)

            try send("\t", "\t", 48)
            #expect(!viewer.hasKeyboard)

            // Text: the size commands change the text's size, ⌘= too, and nothing fits.
            tab.focusPane(pane)
            tab.stepFile(by: -1)
            #expect(await waitUntil { viewer.isText })
            #expect(viewer.pdfView.document == nil)
            #expect(tab.canPerform(.increaseSize) && !tab.canPerform(.zoomToFit) && !tab.canPerform(.resetSize))
            #expect(tab.menuState.fileShowsText)
            let size = viewer.settings.fontSize
            try send("=", "=", 24, [.command])
            #expect(await waitUntil { viewer.settings.fontSize == size + 1 })
            tab.perform(.resetSize)
            #expect(await waitUntil { viewer.settings.fontSize == ViewerSettings().fontSize })
        }

        /// A PDF's find bar marks every match and steps through them; Go to Page goes to a page by its number; Copy
        /// copies the text selected in it, not the file; and the next PDF opens at the zoom the one before was given.
        @Test func aPDFFindsGoesToAPageCopiesItsTextAndKeepsItsZoomForTheNext() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try writePDF(pages: 4, to: harness.folder.appending("d.pdf"))
            try writePDF(pages: 2, to: harness.folder.appending("e.pdf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let d = real(harness, "d.pdf")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "e.pdf"))) != nil })
            select(d, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 4 })
            let pdf = viewer.pdfView
            let window = try #require(tab.window)
            window.layoutIfNeeded()

            // Find, from the menu's ⌘F.
            #expect(viewer.canFind)
            tab.perform(.focusFileSearch)
            #expect(!viewer.findBar.isHidden)
            #expect((window.firstResponder as? NSView)?.isDescendant(of: viewer.findBar) == true)
            viewer.findBar.field.stringValue = "page"
            viewer.findBar.onChange("page")
            #expect(await waitUntil { !pdf.isFinding && pdf.matches.count == 4 })
            #expect(pdf.matchIndex == 0)
            viewer.findBar.onStep(true)
            #expect(pdf.matchIndex == 1)
            viewer.findBar.onStep(false)
            viewer.findBar.onStep(false)
            #expect(pdf.matchIndex == 3)
            viewer.closeFind()
            #expect(viewer.findBar.isHidden && pdf.matches.isEmpty && pdf.highlightedSelections == nil)
            #expect(window.firstResponder === pdf)

            // Go to Page.
            #expect(tab.canPerform(.goToPage))
            #expect(viewer.pageCount == 4)
            #expect(viewer.goToPage(2))
            #expect(await waitUntil { viewer.pageIndex == 2 })
            #expect(!viewer.goToPage(4))

            // Copy: the selected text goes on the clipboard, the file doesn't. The PDF and the window copy to the
            // harness's pasteboard, never to the one of the person at the Mac.
            let board = harness.pasteboard
            pdf.pasteboard = board
            board.clearContents()
            pdf.setCurrentSelection(
                pdf.document?.page(at: 0)?.selection(for: pdf.document!.page(at: 0)!.bounds(for: .mediaBox)),
                animate: false)
            tab.perform(.editCopy)
            #expect(board.string(forType: .string)?.contains("Page 1") == true)
            #expect((board.readObjects(forClasses: [NSURL.self]) as? [URL])?.isEmpty ?? true)

            // The zoom chosen goes on to the next PDF.
            tab.perform(.resetSize)
            #expect(pdf.isActualSize)
            tab.stepFile(by: 1)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 2 })
            #expect(viewer.pdfView.isActualSize)
            tab.perform(.zoomToFit)
            tab.stepFile(by: -1)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 4 })
            #expect(viewer.pdfView.fitsWidth)
        }

        /// A step from a PDF still being looked through to another PDF, with the find bar open, stops the search in the
        /// one left before it looks in the next: the first would go on through its pages, and be kept, until its end.
        @Test func aStepToAnotherPDFStopsTheSearchInTheOneLeft() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            // Long enough that its search is still going when the step comes: about a second here.
            try writePDF(pages: 1_500, to: harness.folder.appending("d.pdf"))
            try writePDF(pages: 2, to: harness.folder.appending("e.pdf"))
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let d = real(harness, "d.pdf")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "e.pdf"))) != nil })
            select(d, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 1_500 })
            let left = try #require(viewer.pdfView.document)
            // Told on PDFKit's own thread as it searches.
            let foundInLeft = OSAllocatedUnfairLock(initialState: 0)
            let counting = NotificationCenter.default.addObserver(
                forName: .PDFDocumentDidFindMatch, object: left, queue: nil
            ) { _ in foundInLeft.withLock { $0 += 1 } }
            defer { NotificationCenter.default.removeObserver(counting) }

            tab.perform(.focusFileSearch)
            viewer.findBar.field.stringValue = "page"
            viewer.findBar.onChange("page")
            #expect(await waitUntil { viewer.pdfView.matchIndex == 0 })
            #expect(left.isFinding, "still looking when the step comes")
            tab.stepFile(by: 1)
            #expect(await waitUntil { viewer.pdfView.document?.pageCount == 2 })
            #expect(await waitUntil { !left.isFinding })
            let found = foundInLeft.withLock { $0 }
            #expect(found < 1_500, "the search in the PDF left stopped: \(found) found")
            #expect(await waitUntil { !viewer.pdfView.isFinding && viewer.pdfView.matches.count == 2 })
        }

        /// A spreadsheet of `rows`, as Excel writes one: a zip of the workbook's parts, its cells strings of its own.
        static func writeSpreadsheet(rows: [[String]], to url: URL) throws {
            let scratch = try TemporaryDirectory(prefix: "browsey-xlsx")
            defer { scratch.remove() }
            func escaped(_ text: String) -> String {
                text.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            }
            let columns = "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init)
            let sheetRows = rows.enumerated().map { index, row in
                let cells = row.enumerated().map { column, value in
                    "<c r=\"\(columns[column])\(index + 1)\" t=\"inlineStr\"><is><t>\(escaped(value))</t></is></c>"
                }
                return "<row r=\"\(index + 1)\">\(cells.joined())</row>"
            }
            let parts: [String: String] = [
                "[Content_Types].xml": """
                <?xml version="1.0" encoding="UTF-8"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
                <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
                <Default Extension="xml" ContentType="application/xml"/>\
                <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\
                <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>\
                </Types>
                """,
                "_rels/.rels": """
                <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
                <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
                </Relationships>
                """,
                "xl/workbook.xml": """
                <?xml version="1.0" encoding="UTF-8"?><workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
                xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
                <sheets><sheet name="Sales" sheetId="1" r:id="rId1"/></sheets></workbook>
                """,
                "xl/_rels/workbook.xml.rels": """
                <?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
                <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>\
                </Relationships>
                """,
                "xl/worksheets/sheet1.xml": """
                <?xml version="1.0" encoding="UTF-8"?><worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">\
                <sheetData>\(sheetRows.joined())</sheetData></worksheet>
                """,
            ]
            for (name, text) in parts {
                let file = URL(fileURLWithPath: scratch.path + "/" + name)
                try FileManager.default.createDirectory(
                    at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                try text.write(to: file, atomically: true, encoding: .utf8)
            }
            let process = Process()
            process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
            process.currentDirectoryURL = URL(fileURLWithPath: scratch.path)
            process.arguments = ["-q", "-r", "made.xlsx"] + parts.keys.sorted()
            try process.run()
            process.waitUntilExit()
            #expect(process.terminationStatus == 0)
            try Data(contentsOf: URL(fileURLWithPath: scratch.path + "/made.xlsx")).write(to: url)
        }
    }
}

/// Serves a page and the frame in it from hosts of their own, as Quick Look serves a spreadsheet and its sheet: the page
/// can't reach into the frame.
private final class PageServer: NSObject, WKURLSchemeHandler {
    private let pages: [String: String]

    init(_ pages: [String: String]) {
        self.pages = pages
    }

    func webView(_ webView: WKWebView, start task: any WKURLSchemeTask) {
        let host = task.request.url?.host() ?? ""
        let data = Data("<!doctype html><meta charset='utf-8'><body>\(pages[host] ?? "")</body>".utf8)
        guard let url = task.request.url else { return }
        task.didReceive(
            URLResponse(url: url, mimeType: "text/html", expectedContentLength: data.count, textEncodingName: "utf-8"))
        task.didReceive(data)
        task.didFinish()
    }

    func webView(_ webView: WKWebView, stop task: any WKURLSchemeTask) {}
}
