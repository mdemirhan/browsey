// Checks Markdown's Preview in a pane's Viewer view: the pictures it names, made off the main thread and kept on screen
// until then, given way to by another file's, and its find, which looks once as it shows and follows the pictures that
// land
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Holds each Markdown Preview being made until the test lets it go, by the order it was asked for.
private final class PreviewGates: @unchecked Sendable {
    private let lock = NSLock()
    private var gates: [DispatchSemaphore] = []
    private var texts: [String] = []
    private var finished = 0
    private var letGoOf = Set<Int>()

    var asked: [String] { lock.withLock { texts } }
    var made: Int { lock.withLock { finished } }

    /// Called off the main actor, as the Preview is made: waits until let go.
    func wait(for markdown: String) {
        let gate = DispatchSemaphore(value: 0)
        lock.withLock {
            gates.append(gate)
            texts.append(markdown)
        }
        gate.wait()
        lock.withLock { finished += 1 }
    }

    func letGo(_ index: Int) {
        // One not asked for (a test that failed before it was) is nothing to let go.
        let gate = lock.withLock {
            gates.indices.contains(index) && letGoOf.insert(index).inserted ? gates[index] : nil
        }
        gate?.signal()
    }

    func letGoOfAll() {
        for index in lock.withLock({ gates.indices }) { letGo(index) }
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerMarkdownPreviewWindowTests {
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

        // A Markdown file's Preview shows the pictures beside it from the first, and one added in Edit once it is
        // read, back in Read.
        @Test func theMarkdownPreviewShowsPicturesOnTheDiskAndOneAddedInEdit() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            func png(_ width: Int) throws -> Data {
                let rep = try #require(
                    NSBitmapImageRep(
                        bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: 10, bitsPerSample: 8,
                        samplesPerPixel: 3, hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB,
                        bytesPerRow: 0, bitsPerPixel: 0))
                return try #require(rep.representation(using: .png, properties: [:]))
            }
            try png(30).write(to: harness.folder.appending("one.png"))
            try png(20).write(to: harness.folder.appending("two.png"))
            try "# Notes\n\n![one](one.png)\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notes)) != nil })
            select(notes, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            func widths() -> [CGFloat] {
                var found: [CGFloat] = []
                let text = viewer.previewText
                text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
                    if let cell = (value as? NSTextAttachment)?.attachmentCell { found.append(cell.cellSize().width) }
                }
                return found
            }
            // The text shows first, and the picture once it is read.
            #expect(await waitUntil { viewer.isText })
            #expect(await waitUntil { widths() == [30] }, "\(widths())")

            // The file changed on disk, and its picture with it: the picture is read again.
            try png(40).write(to: harness.folder.appending("one.png"))
            try "# Notes\n\n![one](one.png)\n\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            #expect(await waitUntil { widths() == [40] }, "\(widths())")

            // Read again with its picture gone: the picture shown before gives way to its text.
            try FileManager.default.removeItem(at: harness.folder.appending("one.png"))
            try "# Notes\n\n![one](one.png)\n\n\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            #expect(await waitUntil { widths().isEmpty && viewer.previewText.string.contains("one") }, "\(widths())")
            try png(40).write(to: harness.folder.appending("one.png"))
            try "# Notes\n\n![one](one.png)\n\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            #expect(await waitUntil { widths() == [40] }, "\(widths())")

            viewer.setEditing(true)
            viewer.textView.insertText("![two](two.png)\n\n", replacementRange: NSRange(location: 9, length: 0))
            viewer.setEditing(false)
            #expect(await waitUntil { widths() == [20, 40] }, "\(widths())")
        }

        // Read further down, then Edit scrolled back to the file's first line, a block of HTML over several lines:
        // back in Read, the Preview is at its top, the block's start, not at the block's last line.
        @Test func leavingEditAtAnHTMLBlocksLinePutsTheBlocksStartAtTheTop() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let rest = (1...120).map { "Line \($0) of the notes." }.joined(separator: "\n\n")
            try "<pre>/away [note]\n/change [small]\nR = default</pre>\n\n### Backlog\n\n\(rest)\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notes)) != nil })
            select(notes, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.previewText.string.contains("Line 120") }, "\(shown(viewer))")
            let preview = try #require(viewer.previewView.enclosingScrollView)
            func top(_ scroll: NSScrollView) -> CGFloat { scroll.contentView.bounds.origin.y }
            viewer.previewView.scrollLineToTop((viewer.previewText.string as NSString).range(of: "Line 40").location)
            #expect(top(preview) > 0)

            viewer.setEditing(true)
            viewer.textView.scrollLineToTop(0)
            #expect(top(viewer.scrollView) == 0)
            viewer.setEditing(false)
            #expect(await waitUntil { top(preview) == 0 }, "the Preview's top is at \(top(preview))")
        }

        // Markdown's Preview is made off the main actor. Made again from the same file (edits
        // read back here), the Preview it showed stays on screen until the new one is made, never empty; a Preview made
        // for text asked for before another is let go when it comes after; what the find bar looks for is found in the
        // one made, and marked there.
        @Test func thePreviewIsMadeOffTheMainActorAndKeepsWhatItShowedUntilThen() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# Notes\n\nThe lighthouse.\n".write(
                to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notes)) != nil })
            select(notes, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            let timers = TestTimers()
            viewer.setTimers(timers)
            #expect(await waitUntil { viewer.previewText.string.contains("The lighthouse.") }, "\(shown(viewer))")
            // The next Previews are made only when let go, one at a time, in the order they were asked for.
            let gates = PreviewGates()
            // Whatever the test finds, nothing is left held.
            defer { gates.letGoOfAll() }
            let made = viewer.makePreview
            viewer.makePreview = { markdown, theme, size, file, images in
                gates.wait(for: markdown)
                return made(markdown, theme, size, file, images)
            }

            // Edited, then read: the Preview shown before stays while the new one is made.
            viewer.setEditing(true)
            viewer.textView.insertText("First edit. ", replacementRange: NSRange(location: 9, length: 0))
            viewer.setEditing(false)
            #expect(await waitUntil { gates.asked.count == 1 })
            await timers.advanceAndDrain(MainWindowController.viewerOpeningLimit + .milliseconds(150))
            #expect(
                viewer.previewText.string.contains("The lighthouse.") && !viewer.previewText.string.contains("First"))

            // Asked again before it is made: the one asked for first, made last, is let go.
            viewer.setEditing(true)
            viewer.textView.insertText("Second edit. ", replacementRange: NSRange(location: 9, length: 0))
            viewer.setEditing(false)
            #expect(await waitUntil { gates.asked.count == 2 })
            tab.perform(.focusFileSearch)
            viewer.findBar.field.stringValue = "edit"
            viewer.findBar.onChange("edit")
            gates.letGo(1)
            #expect(await waitUntil { viewer.previewText.string.contains("Second edit.") })
            #expect(viewer.previewFind.matchCount == 2, "found in the Preview made, not in the one before")
            let first = (viewer.previewText.string as NSString).range(of: "edit")
            #expect(
                viewer.previewView.layoutManager?.temporaryAttribute(
                    .backgroundColor, atCharacterIndex: first.location, effectiveRange: nil) != nil)
            gates.letGo(0)
            #expect(await waitUntil { gates.made == 2 })
            await drainMainQueue()
            #expect(viewer.previewText.string.contains("Second edit. First edit."), "the one asked for first is let go")
            #expect(viewer.previewFind.matchCount == 2)
        }

        // Stepped from one Markdown file's Preview to another's, the one before shows while the next is made, for as long
        // as the Viewer view coming up waits at most, then none: another file's Preview never stays over this one.
        @Test func anotherFilesPreviewGivesWayOnceTheViewerWouldHaveCome() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# One\n\nThe first file.\n".write(
                to: harness.folder.appending("a1.md"), atomically: true, encoding: .utf8)
            try "# Two\n\nThe second file.\n".write(
                to: harness.folder.appending("a2.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            // After a.swift and before b.json, the next of each other.
            let first = real(harness, "a1.md")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "a2.md"))) != nil })
            select(first, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.previewText.string.contains("The first file.") }, "\(shown(viewer))")
            let gates = PreviewGates()
            defer { gates.letGoOfAll() }
            let made = viewer.makePreview
            viewer.makePreview = { markdown, theme, size, file, images in
                gates.wait(for: markdown)
                return made(markdown, theme, size, file, images)
            }
            let timers = TestTimers()
            viewer.setTimers(timers)
            #expect(tab.stepFile(by: 1))
            #expect(await waitUntil { gates.asked.count == 1 })
            #expect(viewer.previewText.string.contains("The first file."), "kept while the next is made")
            await timers.advanceAndDrain(MainWindowController.viewerOpeningLimit)
            #expect(viewer.previewText.length == 0, "\(viewer.previewText.string)")
            gates.letGo(0)
            #expect(await waitUntil { viewer.previewText.string.contains("The second file.") })
        }

        // Stepped onto another Markdown file with the find bar open, its Preview is searched once as it shows, not again
        // as the text it replaces would be.
        @Test func aPreviewSteppedOntoWithFindOpenIsSearchedOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            try "# One\n\nThe first file.\n".write(
                to: harness.folder.appending("a1.md"), atomically: true, encoding: .utf8)
            try "# Two\n\nThe second file, a file again.\n".write(
                to: harness.folder.appending("a2.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(real(harness, "a2.md"))) != nil })
            select(real(harness, "a1.md"), in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.previewText.string.contains("The first file.") }, "\(shown(viewer))")
            tab.perform(.focusFileSearch)
            viewer.findBar.field.stringValue = "file"
            viewer.findBar.onChange("file")
            #expect(await waitUntil { viewer.previewFind.matchCount == 1 })
            let before = viewer.previewFind.searches
            #expect(tab.stepFile(by: 1))
            #expect(await waitUntil { viewer.previewFind.matchCount == 2 }, "\(shown(viewer))")
            #expect(viewer.previewText.string.contains("The second file"))
            #expect(viewer.previewFind.searches - before == 1)
        }

        // The Preview's find bar open as its picture is read: the Preview drawn again with the picture in place of its
        // description, the matches are marked where they now are and the count says how many are left. (Read again
        // for its picture, the file is found in again from its first match, as a file shown anew is.)
        @Test func thePreviewsFindMarksFollowThePicturesThatLand() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let rep = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 30, pixelsHigh: 10, bitsPerSample: 8, samplesPerPixel: 3,
                    hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let png = try #require(rep.representation(using: .png, properties: [:]))
            let markdown = "# Notes\n\n![lighthouse](light.png)\n\nThe lighthouse and the Lighthouse.\n"
            try markdown.write(to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            let tab = try await tabWithFiles(harness)
            let pane = tab.activePane
            let notes = real(harness, "notes.md")
            #expect(await waitUntil { pane.content.listedEntry(at: DiskPath(notes)) != nil })
            select(notes, in: tab)
            tab.perform(.viewFile)
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { viewer.finder === viewer.previewFind && viewer.isText }, "\(shown(viewer))")
            let preview = viewer.previewView
            func pictures() -> Int {
                var count = 0
                preview.textStorage?.enumerateAttribute(
                    .attachment, in: NSRange(location: 0, length: preview.textStorage?.length ?? 0)
                ) { value, _, _ in if value != nil { count += 1 } }
                return count
            }
            func matches() -> [NSRange] {
                let string = preview.string as NSString
                var found: [NSRange] = []
                var rest = NSRange(location: 0, length: string.length)
                while true {
                    let range = string.range(of: "lighthouse", options: [.caseInsensitive], range: rest)
                    guard range.location != NSNotFound else { return found }
                    found.append(range)
                    rest = NSRange(location: NSMaxRange(range), length: string.length - NSMaxRange(range))
                }
            }
            func marked() -> [NSRange] {
                guard let layout = preview.layoutManager else { return [] }
                let length = (preview.string as NSString).length
                var runs: [NSRange] = []
                var location = 0
                while location < length {
                    var range = NSRange()
                    let value = layout.temporaryAttribute(
                        .backgroundColor, atCharacterIndex: location, longestEffectiveRange: &range,
                        in: NSRange(location: 0, length: length))
                    if value != nil { runs.append(range) }
                    location = max(NSMaxRange(range), location + 1)
                }
                return runs
            }
            // No picture yet: its description is text, and found, once the Preview, made off the main actor, shows.
            #expect(await waitUntil { preview.string.contains("Lighthouse") })
            #expect(pictures() == 0)
            tab.perform(.focusFileSearch)
            viewer.findBar.field.stringValue = "lighthouse"
            viewer.findBar.onChange("lighthouse")
            let find = viewer.previewFind
            #expect(find.matchCount == 3)
            viewer.findBar.onStep(false)
            #expect(find.matchIndex == 2)
            #expect(marked() == matches())

            // The picture comes, and the file is read again for it: it takes the place of its description.
            try png.write(to: harness.folder.appending("light.png"))
            try (markdown + "\n").write(to: harness.folder.appending("notes.md"), atomically: true, encoding: .utf8)
            #expect(await waitUntil { pictures() == 1 }, "the picture is read")
            #expect(await waitUntil { find.matchCount == 2 }, "\(find.matchCount)")
            #expect(find.matchIndex == 0, "found again from the first as the file was read again, and kept")
            #expect(matches().count == 2)
            #expect(marked() == matches(), "marked \(marked()), matches \(matches())")
            #expect(!viewer.findBar.isHidden)
            viewer.closeFind()
            #expect(marked().isEmpty)
        }
    }
}
