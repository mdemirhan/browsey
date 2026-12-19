import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Testing

@testable import BrowseyAppKit

/// The viewer's Markdown Preview.
@MainActor
struct MarkdownRenderingTests {
    private func paragraphs(_ text: NSAttributedString) -> [(text: String, style: NSParagraphStyle?, font: NSFont?)] {
        var found: [(String, NSParagraphStyle?, NSFont?)] = []
        let string = text.string as NSString
        var start = 0
        while start < string.length {
            let range = string.paragraphRange(for: NSRange(location: start, length: 0))
            let line = string.substring(with: range).trimmingCharacters(in: .newlines)
            found.append(
                (
                    line, text.attribute(.paragraphStyle, at: range.location, effectiveRange: nil) as? NSParagraphStyle,
                    text.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
                ))
            start = NSMaxRange(range)
        }
        return found
    }

    // A table is drawn as one: each cell a paragraph in its own block of one text table, at its row and column, the
    // header row bold, each column aligned as the Markdown says; the paragraphs around it are in no table.
    @Test func aTableIsDrawnAsATableOfItsRowsAndColumns() throws {
        let markdown = "Intro\n\n| Part | Where |\n|:---|---:|\n| **Web** app | `app/` |\n| API | `infra/` |\n\nAfter"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let found = paragraphs(rendered)
        #expect(found.map(\.text) == ["Intro", "Part", "Where", "Web app", "app/", "API", "infra/", "After"])
        #expect(found.first?.style?.textBlocks.isEmpty == true)
        #expect(found.last?.style?.textBlocks.isEmpty == true)
        let cells = try found[1...6].map { paragraph in
            try #require(paragraph.style?.textBlocks.first as? NSTextTableBlock, "\(paragraph.text) is in a table")
        }
        #expect(Set(cells.map { ObjectIdentifier($0.table) }).count == 1, "one table")
        #expect(cells[0].table.numberOfColumns == 2)
        #expect(cells.map(\.startingRow) == [0, 0, 1, 1, 2, 2])
        #expect(cells.map(\.startingColumn) == [0, 1, 0, 1, 0, 1])
        #expect(found[1...6].map { $0.style?.alignment } == [.natural, .right, .natural, .right, .natural, .right])
        let bold = { (font: NSFont?) in font.map { NSFontManager.shared.traits(of: $0).contains(.boldFontMask) } }
        #expect(bold(found[1].font) == true && bold(found[2].font) == true, "the header row is bold")
        #expect(bold(found[5].font) == false, "a body cell isn't")
    }

    // Bold, italic, both, and bold code keep their faces when the Preview is made off the main thread, as the viewer
    // makes it: by the fonts' descriptors, never the main thread's font manager.
    @Test func emphasisKeepsItsFacesMadeOffTheMainThread() async throws {
        let theme = ViewerTheme.light[0]
        let made = await Task.detached {
            MarkdownRendering.made(
                "**bold** *italic* ***both*** **`code`** plain", theme: theme, fontSize: 13, file: nil,
                images: MarkdownImages())
        }.value.text
        let string = made.string as NSString
        func traits(_ word: String) -> NSFontDescriptor.SymbolicTraits? {
            let range = string.range(of: word)
            guard range.location != NSNotFound else { return nil }
            return (made.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont)?.fontDescriptor
                .symbolicTraits
        }
        #expect(traits("bold")?.contains(.bold) == true && traits("bold")?.contains(.italic) == false)
        #expect(traits("italic")?.contains(.italic) == true && traits("italic")?.contains(.bold) == false)
        #expect(traits("both")?.isSuperset(of: [.bold, .italic]) == true)
        #expect(traits("code")?.isSuperset(of: [.bold, .monoSpace]) == true)
        #expect(traits("plain")?.isDisjoint(with: [.bold, .italic]) == true)
    }

    // A cell left empty is a cell of its own, so the cells after it stay in their columns: first, in the middle and
    // last in a row, in the header row, and in the table's last row.
    @Test func anEmptyCellKeepsTheCellsAfterItInTheirColumns() throws {
        let markdown =
            "| | Spice | Note |\n|---|---|---|\n| | salt, black pepper | |\n| egg | | to taste |\n| a | b | |"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let found = paragraphs(rendered)
        #expect(
            found.map(\.text) == [
                "", "Spice", "Note", "", "salt, black pepper", "", "egg", "", "to taste", "a", "b", "",
            ])
        let cells = try found.map { paragraph in
            try #require(paragraph.style?.textBlocks.first as? NSTextTableBlock, "\(paragraph.text) is in a table")
        }
        #expect(Set(cells.map { ObjectIdentifier($0.table) }).count == 1, "one table")
        #expect(cells.map(\.startingRow) == [0, 0, 0, 1, 1, 1, 2, 2, 2, 3, 3, 3])
        #expect(cells.map(\.startingColumn) == [0, 1, 2, 0, 1, 2, 0, 1, 2, 0, 1, 2])
    }

    // A row with no text at all, the header row too, is a row of empty cells, so the rows after it stay in place.
    @Test func aRowWithNothingInItKeepsItsPlace() throws {
        let markdown = "| | |\n|---|---|\n| a | b |\n| | |\n| c | d |"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let found = paragraphs(rendered)
        #expect(found.map(\.text) == ["", "", "a", "b", "", "", "c", "d"])
        let cells = try found.map { paragraph in
            try #require(paragraph.style?.textBlocks.first as? NSTextTableBlock, "\(paragraph.text) is in a table")
        }
        #expect(cells.map(\.startingRow) == [0, 0, 1, 1, 2, 2, 3, 3])
        #expect(cells.map(\.startingColumn) == [0, 1, 0, 1, 0, 1, 0, 1])
    }

    // A line break between paragraphs carries no code background, link or strikethrough, which TextKit would paint
    // to the end of the line: after a paragraph ending in code, a cell in code, a link, and before a code block.
    @Test func noLineBreakCarriesAnInlineBackground() {
        let markdown =
            "Run `make`\n\n| A |\n|---|\n| `x` |\n\n[link](https://example.com)\n\nThen:\n\n```sh\nbun install\n```"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let string = rendered.string as NSString
        for ending in ["make", "x", "link", "Then:"] {
            let found = string.range(of: ending)
            let index = NSMaxRange(found)
            let isBreak = found.location != NSNotFound && index < string.length && string.character(at: index) == 10
            #expect(isBreak, "a line break after \(ending)")
            guard found.location != NSNotFound, index < string.length else { continue }
            #expect(rendered.attribute(.backgroundColor, at: index, effectiveRange: nil) == nil, "after \(ending)")
            #expect(rendered.attribute(.link, at: index, effectiveRange: nil) == nil, "after \(ending)")
        }
    }

    // An item of a nested list is one paragraph with one bullet, its code and emphasis in its line: a run of it is in
    // every item around it too, and only the innermost is its own. Its bullet or number is the list right around it.
    @Test func aNestedListItemIsOneParagraphWithOneBullet() {
        let markdown = "* **Top** `⌘V`\n  * Press `⌘V` *after* copying.\n    * Deeper `x` here\n\n1. One\n   * inner\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(
            paragraphs(rendered).map(\.text) == [
                "•\tTop ⌘V", "•\tPress ⌘V after copying.", "•\tDeeper x here", "1.\tOne", "•\tinner",
            ])
        let indents = paragraphs(rendered).map { $0.style?.headIndent ?? 0 }
        #expect(indents == [22, 44, 66, 22, 44])
    }

    // Each piece of the Preview knows the Markdown line it comes from, so the source and the Preview keep their place
    // between them: a line in a block is shown at the block's start, and a blank line at the block before it.
    @Test func eachPieceKnowsTheLineOfTheMarkdownItComesFrom() {
        let markdown = "# Title\n\nOne *two*\nthree\n\n- a\n- b\n\n```\ncode\nmore\n```\n\n| A |\n|---|\n| x |\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let string = rendered.string as NSString
        func line(of piece: String) -> Int? {
            MarkdownRendering.sourceLine(at: string.range(of: piece).location, in: rendered)
        }
        #expect(line(of: "Title") == 1)
        #expect(line(of: "One") == 3)
        #expect(line(of: "three") == 4)
        #expect(line(of: "a") == 6)
        #expect(line(of: "b") == 7)
        #expect(line(of: "code") == 9)
        #expect(line(of: "x") == 16)
        func shown(_ line: Int) -> String {
            let location = MarkdownRendering.location(ofSourceLine: line, in: rendered)
            return string.substring(with: NSRange(location: location, length: min(3, string.length - location)))
        }
        #expect(shown(1) == "Tit")
        #expect(shown(2) == "Tit")
        #expect(shown(3) == "One")
        #expect(shown(10).hasPrefix("cod"))
        #expect(shown(100) == "x")
        #expect(MarkdownRendering.sourceLine(at: string.length, in: rendered) == nil)
    }

    // A line in a block of HTML is shown at the block's start, however many lines and paragraphs its tags make of it,
    // so leaving Edit with the block's line at the top puts the block's start at the top of the Preview: a `<pre>`,
    // paragraphs, a list, a table, `<details>`, a rule, a centered block. In a paragraph broken by `<br>`, each line is
    // its own, as in any paragraph.
    @Test func aLineInABlockOfHTMLIsShownAtTheBlocksStart() {
        let blocks = [
            "<pre>\nfirst\nsecond\nthird\n</pre>",
            "<p>first</p>\n<p>second</p>\n<p>third</p>",
            "<ul>\n<li>first</li>\n<li>second</li>\n</ul>",
            "<table>\n<tr><td>first</td><td>one</td></tr>\n<tr><td>second</td><td>two</td></tr>\n</table>",
            "<details>\n<summary>first</summary>\nsecond\n</details>",
            "<hr>\n<p>first</p>\n<p>second</p>",
            "<div align=\"center\">\n<h1>first</h1>\n<p>second</p>\n</div>",
        ]
        for block in blocks {
            let markdown = "Intro\n\n" + block + "\n\n## After\n\nThe end.\n"
            let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
            let string = rendered.string as NSString
            let start = string.range(of: block.hasPrefix("<hr>") ? "─" : "first").location
            for line in 3..<(3 + block.components(separatedBy: "\n").count) {
                #expect(
                    MarkdownRendering.location(ofSourceLine: line, in: rendered) == start, "line \(line) of \(block)")
            }
            let after = (markdown.components(separatedBy: "\n").firstIndex(of: "## After") ?? 0) + 1
            #expect(
                MarkdownRendering.location(ofSourceLine: after, in: rendered) == string.range(of: "After").location,
                "after \(block)")
            #expect(MarkdownRendering.location(ofSourceLine: 1, in: rendered) == 0)
        }
        let broken = MarkdownRendering.render(
            "Intro\n\nfirst<br>\nsecond<br>\nthird\n\n## After\n", theme: ViewerTheme.light[0], fontSize: 13)
        let string = broken.string as NSString
        for (line, word) in [(3, "first"), (4, "second"), (5, "third"), (7, "After")] {
            #expect(
                MarkdownRendering.location(ofSourceLine: line, in: broken) == string.range(of: word).location,
                "line \(line) of the paragraph broken by <br>")
        }
    }

    /// Where each piece's first character sits once `text` is laid out 600 points wide: the baseline's height from the
    /// top.
    private func baselines(_ text: NSAttributedString) -> (String) -> CGFloat? {
        let storage = NSTextStorage(attributedString: text)
        let layout = NSLayoutManager()
        storage.addLayoutManager(layout)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        layout.addTextContainer(container)
        layout.ensureLayout(for: container)
        return { piece in
            let range = (storage.string as NSString).range(of: piece)
            guard range.location != NSNotFound else { return nil }
            let glyph = layout.glyphIndexForCharacter(at: range.location)
            return layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
                + layout.location(forGlyphAt: glyph).y
        }
    }

    // A code block is spaced as a paragraph: no empty line after it, so a heading is as far below it as below a
    // paragraph, and its lines are one block, with no paragraph's space between them; the same in a list, and last in
    // the file, where nothing follows its last line.
    @Test func aCodeBlockIsSpacedAsAParagraph() throws {
        let theme = ViewerTheme.dark[0]
        let code = MarkdownRendering.render(
            "```\nfirst\nsecond\n```\n### Heading\n", theme: theme, fontSize: 13)
        let prose = MarkdownRendering.render("Plain\n\n### Heading\n", theme: theme, fontSize: 13)
        let inCode = baselines(code)
        let inProse = baselines(prose)
        let afterCode = try #require(inCode("Heading")) - #require(inCode("second"))
        let afterProse = try #require(inProse("Heading")) - #require(inProse("Plain"))
        #expect(abs(afterCode - afterProse) < 3, "a heading \(afterCode) below code, \(afterProse) below a paragraph")
        let lineStep = try #require(inCode("second")) - #require(inCode("first"))
        #expect(lineStep < 13 * 1.5, "code's lines \(lineStep) apart")
        #expect(!code.string.contains("second\n\n"), "no empty line after the code")
        let string = code.string as NSString
        for line in ["first", "second"] {
            let end = NSMaxRange(string.range(of: line))
            #expect(code.attribute(.backgroundColor, at: end, effectiveRange: nil) != nil, "\(line)'s band runs across")
        }

        let listed = MarkdownRendering.render("- item\n\n  ```\n  a\n  b\n  ```\n- next\n", theme: theme, fontSize: 13)
        #expect(paragraphs(listed).map(\.text) == ["•\titem", "a", "b", "•\tnext"])
        let last = MarkdownRendering.render("Text\n\n```\none\ntwo\n```\n", theme: theme, fontSize: 13)
        #expect(last.string.hasSuffix("one\ntwo\n"))
        let styles = paragraphs(last).map { $0.style?.paragraphSpacing ?? -1 }
        #expect(styles[1] == 0 && styles[2] > 0, "space after the code's last line only: \(styles)")
    }

    private func png(width: Int, height: Int) throws -> Data {
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height, bitsPerSample: 8, samplesPerPixel: 3,
                hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        return try #require(rep.representation(using: .png, properties: [:]))
    }

    private func pictures(_ text: NSAttributedString) -> [NSSize] {
        var found: [NSSize] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? MarkdownImageCell {
                found.append(cell.cellSize())
            }
        }
        return found
    }

    // A picture on the disk, by a path relative to the file or a `file:` address, takes the place of its text once it
    // is read; until then it is named as one to read. One on the web is never named, and it and one that isn't there
    // keep their text.
    @Test func aPictureOnTheDiskShowsOnceReadAndOneOnTheWebKeepsItsText() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        try FileManager.default.createDirectory(
            at: folder.url.appendingPathComponent("images"), withIntermediateDirectories: false)
        let cat = folder.url.appendingPathComponent("images/cat.png")
        let dog = folder.url.appendingPathComponent("dog.png")
        try png(width: 40, height: 20).write(to: cat)
        try png(width: 10, height: 30).write(to: dog)
        let file = folder.url.appendingPathComponent("README.md")
        let markdown =
            "# Pets\n\n![a cat](images/cat.png)\n\n- ![the dog](\(dog.absoluteString))\n\n"
            + "![a badge](https://example.com/badge.svg) and ![gone](gone.png) and ![a cat again](./images/cat.png)"
        let theme = ViewerTheme.light[0]

        let first = MarkdownRendering.render(
            markdown, theme: theme, fontSize: 13, file: file, images: MarkdownImages())
        let gone = folder.url.appendingPathComponent("gone.png")
        #expect(first.untried == [cat, dog, gone].map(\.standardizedFileURL), "each once, the web's not at all")
        #expect(first.named == first.untried)
        #expect(pictures(first.text).isEmpty)
        #expect(first.text.string.contains("a cat"))

        let read = MarkdownImages.read(first.untried, spent: 0)
        #expect(read.bytes > 0)
        let second = MarkdownRendering.render(markdown, theme: theme, fontSize: 13, file: file, images: read)
        #expect(second.untried.isEmpty, "what wasn't read isn't asked for again")
        #expect(second.named == first.named, "named still, to be read again with the file")
        #expect(
            pictures(second.text) == [
                NSSize(width: 40, height: 20), NSSize(width: 10, height: 30), NSSize(width: 40, height: 20),
            ])
        let string = second.text.string
        for text in ["a cat", "the dog"] { #expect(!string.contains(text), "\(text) is its picture") }
        for text in ["a badge", "gone"] { #expect(string.contains(text), "\(text) keeps its text") }
        #expect(string.contains("•\t\u{FFFC}"), "a list item keeps its bullet before its picture")
        #expect(paragraphs(second.text).first { $0.text == "\u{FFFC}" }?.style?.lineHeightMultiple == 1)
    }

    // A read of a file's pictures stops between two pictures once it is cancelled, as when another file shows: none
    // after is read or counted as tried.
    @Test func aCancelledReadOfPicturesReadsNoMore() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let urls = (0..<3).map { folder.url.appendingPathComponent("p\($0).png") }
        for url in urls { try png(width: 10, height: 10).write(to: url) }
        let whole = MarkdownImages.read(urls, spent: 0)
        #expect(whole.hasPictures && urls.allSatisfy { whole[$0] != nil })
        let cancel = ReadCancel()
        cancel.cancel()
        let stopped = MarkdownImages.read(urls, spent: 0, cancel: cancel)
        #expect(!stopped.hasPictures && stopped.bytes == 0)
        #expect(urls.allSatisfy { !stopped.tried($0) }, "nothing after the stop is taken as unreadable")
    }

    // A picture is shrunk to fit what is left of its line from where it starts, and never made larger.
    @Test func aPictureFitsItsLineAndIsNeverEnlarged() throws {
        let cell = MarkdownImageCell(picture: NSImage(size: NSSize(width: 400, height: 200)))
        let container = NSTextContainer(size: NSSize(width: 1000, height: 1000))
        container.lineFragmentPadding = 5
        func frame(_ width: CGFloat, at x: CGFloat = 0) -> NSSize {
            cell.cellFrame(
                for: container, proposedLineFragment: NSRect(x: 0, y: 0, width: width, height: 20),
                glyphPosition: NSPoint(x: x, y: 0), characterIndex: 0
            ).size
        }
        #expect(frame(1000) == NSSize(width: 400, height: 200))
        #expect(frame(211) == NSSize(width: 200, height: 100))
        #expect(frame(231, at: 20) == NSSize(width: 200, height: 100), "after a list's bullet")

        // Hung from a line of text, it goes below the baseline by all but the text's height above it.
        let hung = MarkdownImageCell(picture: NSImage(size: NSSize(width: 400, height: 200)), hangsFrom: 15)
        let placed = hung.cellFrame(
            for: container, proposedLineFragment: NSRect(x: 0, y: 0, width: 211, height: 20), glyphPosition: .zero,
            characterIndex: 0)
        #expect(placed == NSRect(x: 0, y: -85, width: 200, height: 100))
    }

    // A picture that starts a list item has the bullet at its top, on the first line of the picture; one that starts
    // a paragraph of its own stands on its line as before.
    @Test func aListItemsBulletIsAtTheTopOfItsPicture() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let lake = folder.url.appendingPathComponent("lake.png")
        try png(width: 100, height: 200).write(to: lake)
        let file = folder.url.appendingPathComponent("README.md")
        let markdown = "![lake](lake.png)\n\n- ![lake](lake.png)\n"
        let images = MarkdownImages.read([lake], spent: 0)
        let text = MarkdownRendering.render(
            markdown, theme: ViewerTheme.light[0], fontSize: 13, file: file, images: images
        ).text
        var cells: [MarkdownImageCell] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let cell = (value as? NSTextAttachment)?.attachmentCell as? MarkdownImageCell { cells.append(cell) }
        }
        #expect(cells.map { $0.hangsFrom == nil } == [true, false])

        let view = NSTextView(frame: NSRect(x: 0, y: 0, width: 600, height: 800))
        view.textStorage?.setAttributedString(text)
        let layout = try #require(view.layoutManager)
        layout.ensureLayout(for: try #require(view.textContainer))
        let bullet = (text.string as NSString).range(of: "•").location
        let glyph = layout.glyphIndexForCharacter(at: bullet)
        let line = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        #expect(line.height < 210, "the line is the picture's height: \(line)")
        #expect(layout.location(forGlyphAt: glyph).y < 25, "the bullet is on the picture's first line")
    }

    // Past the budget for one file's pictures, a picture isn't read and keeps its text.
    @Test func aPicturePastTheBudgetIsNotRead() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let cat = folder.url.appendingPathComponent("cat.png")
        try png(width: 40, height: 20).write(to: cat)
        let read = MarkdownImages.read([cat], spent: MarkdownImages.budget - 100)
        #expect(read[cat] == nil)
        #expect(read.tried(cat))
        #expect(read.bytes == 0)
        // What a picture takes is told before it is decoded, from its size in pixels, as what it then takes.
        #expect(QuickLookThumbnailRenderer.imagePixels(cat, side: MarkdownImages.side).map { $0 * 4 } == 40 * 20 * 4)
        #expect(MarkdownImages.read([cat], spent: 0).bytes == 40 * 20 * 4)
    }

    // A picture that is a symbolic link shows as the file it leads to; a link to nothing keeps its text.
    @Test func aPictureThatIsALinkIsReadAsItsOriginal() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        try png(width: 40, height: 20).write(to: folder.url.appendingPathComponent("cat.png"))
        let link = folder.url.appendingPathComponent("link.png")
        try FileManager.default.createSymbolicLink(atPath: link.path, withDestinationPath: "cat.png")
        let broken = folder.url.appendingPathComponent("broken.png")
        try FileManager.default.createSymbolicLink(atPath: broken.path, withDestinationPath: "gone.png")
        let read = MarkdownImages.read([link, broken], spent: 0)
        #expect(read[link]?.size == NSSize(width: 40, height: 20))
        #expect(read[broken] == nil)
        #expect(read.tried(broken))
    }

    // An HTML `<img>`, as a README writes one to size or center a picture: its picture on the disk at the size given,
    // the tags around it left out, centered as the HTML says, in a paragraph of its own; read with the file too. One
    // on the web keeps its description, and the tags of other HTML are left out.
    @Test func anHTMLPictureShowsAtItsSizeCenteredAndTheTagsAroundItGo() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        try FileManager.default.createDirectory(
            at: folder.url.appendingPathComponent("docs"), withIntermediateDirectories: false)
        let shot = folder.url.appendingPathComponent("docs/search.png")
        try png(width: 400, height: 200).write(to: shot)
        let file = folder.url.appendingPathComponent("README.md")
        let markdown = """
            Intro

            <p align="center">
              <img src="docs/search.png" alt="Search &amp; results" width="300">
            </p>

            ## Next

            <img src="https://example.com/x.png" alt="from the web"> and <b>bold</b>
            """
        let theme = ViewerTheme.light[0]
        let first = MarkdownRendering.render(markdown, theme: theme, fontSize: 13, file: file, images: MarkdownImages())
        #expect(first.untried == [shot.standardizedFileURL])
        #expect(first.text.string.contains("Search & results"), "its description until it is read")
        #expect(!first.text.string.contains("<p"), "the tags around a picture go")

        #expect(first.named == first.untried)
        let read = MarkdownImages.read(first.untried, spent: 0)
        #expect(read[shot] != nil)
        let second = MarkdownRendering.render(markdown, theme: theme, fontSize: 13, file: file, images: read)
        #expect(pictures(second.text) == [NSSize(width: 300, height: 150)])
        let found = paragraphs(second.text)
        #expect(found.map(\.text) == ["Intro", "\u{FFFC}", "Next", "from the web and bold"])
        #expect(found[1].style?.alignment == .center)
        #expect(found[3].style?.alignment != .center)
    }

    // An `<img>` tag's attributes, in either quotes or none, a size in pixels only, the source read from the file's
    // folder; text between tags kept with its spaces made one, none at a paragraph's start or end.
    @Test func anHTMLPicturesAttributesAreRead() throws {
        let file = URL(fileURLWithPath: "/Users/me/notes/README.md")
        var open: [MarkdownHTML.Tag] = []
        let parts = MarkdownHTML.parts(
            of: "<div>\n <IMG SRC='a b.png' width=120px height=\"50%\">\n  Caption <i>here</i>\n</div>",
            file: file, open: &open)
        let picture = MarkdownHTML.Picture(
            url: URL(fileURLWithPath: "/Users/me/notes/a b.png"), alt: "", width: 120, height: nil)
        #expect(
            parts == [
                .picture(picture, []), .text(" Caption ", []), .text("here", [MarkdownHTML.Tag(name: "i")]),
            ])
        #expect(open.isEmpty)
        #expect(MarkdownHTML.isCentered("<p align=center>"))
        #expect(MarkdownHTML.isCentered("<center>"))
        #expect(!MarkdownHTML.isCentered("<p align=\"left\">"))
        let sized = MarkdownHTML.Picture(url: nil, alt: "", width: nil, height: 30)
        #expect(sized.size(of: NSSize(width: 40, height: 20)) == NSSize(width: 60, height: 30))
    }

    // HTML is read as a browser shows it: an element's tags are left out, a closing tag closes the tags opened inside
    // it, one left open stays open for the HTML after it, comments and scripts show nothing, a block element breaks
    // the paragraph, and a tag of no HTML element is text as written.
    @Test func htmlIsReadAsABrowserShowsIt() {
        var open: [MarkdownHTML.Tag] = []
        func read(_ html: String) -> [MarkdownHTML.Part] { MarkdownHTML.parts(of: html, file: nil, open: &open) }
        let bold = MarkdownHTML.Tag(name: "b")
        #expect(read("<b>") == [] && open == [bold])
        #expect(read("<i>x</b>y") == [.text("x", [bold, MarkdownHTML.Tag(name: "i")]), .text("y", [])])
        #expect(open.isEmpty)
        #expect(
            read("<!-- a\nnote --><span>kept</span> <script>alert(1)</script><style>p {}</style>") == [
                .text("kept", [])
            ])
        #expect(read("Vec<String> and <T>") == [.text("Vec<String> and <T>", [])])
        #expect(
            read("<p>one</p>\n<p>two<br>three</p>") == [
                .text("one", []), .paragraphBreak, .text("two\u{2028}three", []),
            ])
        #expect(read("a &amp; b &copy; c&nbsp;d") == [.text("a & b © c d", [])])
        #expect(
            read("<table><tr><th>A</th><th>B</th></tr><tr><td>1</td><td>2</td></tr></table>") == [
                .text("A B", []), .paragraphBreak, .text("1 2", []),
            ])
        let file = URL(fileURLWithPath: "/Users/me/notes/README.md")
        _ = MarkdownHTML.parts(of: "<a href=\"docs/Guide.md#setup\">", file: file, open: &open)
        #expect(open.first?.link == URL(string: "file:///Users/me/notes/docs/Guide.md#setup"))
    }

    // The tags that style text style the Markdown they hold: bold, italic, keys and code, raised and lowered, struck,
    // underlined and marked, each in its own face; a tag left open goes no further than its paragraph, a comment
    // shows nothing, and a tag of no HTML element shows as written.
    @Test func inlineHTMLStylesTheTextItHolds() throws {
        let markdown = """
            <b>bold</b> <i>slanted</i> <kbd>Key</kbd> x<sup>up</sup> H<sub>down</sub>O <s>gone</s> <u>under</u> \
            <mark>marked</mark> <!-- note -->Vec<String> <b>open

            after
            """
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let string = rendered.string as NSString
        func value(_ key: NSAttributedString.Key, at word: String) -> Any? {
            let range = string.range(of: word)
            return range.location == NSNotFound ? nil : rendered.attribute(key, at: range.location, effectiveRange: nil)
        }
        func traits(_ word: String) -> NSFontDescriptor.SymbolicTraits? {
            (value(.font, at: word) as? NSFont)?.fontDescriptor.symbolicTraits
        }
        #expect(!rendered.string.contains("<b>") && !rendered.string.contains("note"))
        #expect(rendered.string.contains("Vec<String>"))
        #expect(traits("bold")?.contains(.bold) == true)
        #expect(traits("slanted")?.contains(.italic) == true)
        #expect(traits("Key")?.contains(.monoSpace) == true && value(.backgroundColor, at: "Key") != nil)
        #expect((value(.baselineOffset, at: "up") as? CGFloat ?? 0) > 0)
        #expect((value(.baselineOffset, at: "down") as? CGFloat ?? 0) < 0)
        #expect(value(.strikethroughStyle, at: "gone") != nil)
        #expect(value(.underlineStyle, at: "under") != nil)
        #expect(value(.backgroundColor, at: "marked") != nil)
        #expect(traits("open")?.contains(.bold) == true)
        #expect(traits("after")?.contains(.bold) == false, "a tag left open ends with its paragraph")
        #expect(value(.backgroundColor, at: "after") == nil)
    }

    // Block HTML as READMEs write it: a comment shows nothing and takes no place, a centered heading is a centered
    // heading, `<details>` shows open with its summary bold, `<br>` breaks a table cell's line, a script shows
    // nothing, and a centered row of badges on the web is their descriptions, each a link.
    @Test func blockHTMLShowsAsAReadmeMeansIt() throws {
        let markdown = """
            <!--
            hidden note
            -->

            <h1 align="center">Title</h1>

            <details>
            <summary>More</summary>

            Inside

            </details>

            | a | b |
            |---|---|
            | one<br>two | x |

            <script>alert(1)</script>

            <p align="center">
              <a href="https://example.com/ci"><img src="https://example.com/ci.svg" alt="CI"></a>
              <a href="https://example.com/docs"><img src="https://example.com/docs.svg" alt="Docs"></a>
            </p>
            """
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let found = paragraphs(rendered)
        #expect(found.map(\.text) == ["Title", "More", "Inside", "a", "b", "one\u{2028}two", "x", "CI Docs"])
        #expect(found[0].style?.alignment == .center)
        #expect((found[0].font?.pointSize ?? 0) > 20, "a heading's size")
        #expect(found[1].font.map { $0.fontDescriptor.symbolicTraits.contains(.bold) } == true)
        #expect(found[7].style?.alignment == .center)
        let string = rendered.string as NSString
        let link = { (word: String) in
            rendered.attribute(.link, at: string.range(of: word).location, effectiveRange: nil) as? URL
        }
        #expect(link("CI") == URL(string: "https://example.com/ci"))
        #expect(link("Docs") == URL(string: "https://example.com/docs"))
        #expect(rendered.attribute(.link, at: string.range(of: " Docs").location, effectiveRange: nil) == nil)
    }

    // HTML laid out over several lines, as a formatter writes it, shows as written on one: a row of linked badges, a
    // logo for the light or dark look, an HTML table, with one space between words and none at a line's start or end
    // or in a link's end; a rule; a list item starting with a tag keeps its bullet; `<li>` in a table's cell starts
    // a line; two HTML blocks in a quote are two paragraphs; `Result<A, B>` in HTML is text.
    @Test func htmlOverSeveralLinesShowsAsABrowserShowsIt() throws {
        let markdown = """
            <p align="center">
              <a href="https://example.com/ci">
                <img src="https://example.com/ci.svg" alt="CI">
              </a>
              <a href="https://example.com/docs">
                <img src="https://example.com/docs.svg" alt="Docs">
              </a>
            </p>

            <picture>
              <source media="(prefers-color-scheme: dark)" srcset="dark.png">
              <img alt="Logo" src="https://example.com/light.png">
            </picture>

            <table>
              <tr>
                <th>A</th>
                <th>B</th>
              </tr>
            </table>

            <hr>

            - <b>Bold</b> start
            - <!-- note --> plain

            | Keys |
            |---|
            | <ul><li>copy</li><li>paste</li></ul> |

            > <p>First</p>
            >
            > <p>Second</p>

            <p>Returns Result<A, B></p>
            """
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(
            paragraphs(rendered).map(\.text) == [
                "CI Docs", "Logo", "A B", String(repeating: "─", count: 24), "•\tBold start", "•\tplain", "Keys",
                "copy\u{2028}paste", "First", "Second", "Returns Result<A, B>",
            ])
        let string = rendered.string as NSString
        let docs = NSMaxRange(string.range(of: "Docs"))
        #expect(rendered.attribute(.link, at: docs - 1, effectiveRange: nil) != nil)
        #expect(docs == string.length || rendered.attribute(.link, at: docs, effectiveRange: nil) == nil)
    }

    // An HTML link is a link, read from the Markdown file's folder; an HTML anchor that shows nothing leads to what
    // follows it.
    @Test func anHTMLLinkLeadsWhereItSays() throws {
        let file = URL(fileURLWithPath: "/Users/me/notes/README.md")
        let markdown = "See <a href=\"docs/Guide.md\">the guide</a>.\n\n<a name=\"first-run\"></a>\n## Setup\n"
        let made = MarkdownRendering.made(
            markdown, theme: ViewerTheme.light[0], fontSize: 13, file: file, images: MarkdownImages()
        ).text
        let string = made.string as NSString
        let link = made.attribute(.link, at: string.range(of: "the guide").location, effectiveRange: nil) as? URL
        #expect(link == URL(fileURLWithPath: "/Users/me/notes/docs/Guide.md"))
        #expect(
            MarkdownLink.target(of: link as Any, shown: DiskPath(file.path))
                == .disk(
                    path: "/Users/me/notes/docs/Guide.md", heading: nil))
        let line = try #require(MarkdownLink.headingLine("first-run", in: markdown))
        #expect(line == 3)
        let location = try #require(MarkdownRendering.location(fromSourceLine: line, in: made))
        #expect(string.substring(from: location).hasPrefix("Setup"))
    }

    // `<br>` starts its line at the line's start: the Markdown's own line break after it is a space to the parser, and
    // the next line doesn't start with it.
    @Test func aLineAfterALineBreakTagStartsAtItsStart() {
        let markdown = "<code>/away [note]<br>\n/change <request><br>\nR = default\n</code>\n\nOne<br>\ntwo\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(
            paragraphs(rendered).map { $0.text.trimmingCharacters(in: .whitespaces) } == [
                "/away [note]\u{2028}/change <request>\u{2028}R = default", "One\u{2028}two",
            ])
    }

    // `<pre>` keeps its spaces and its lines, blank ones too, in the code's font, leaving out the line break after its
    // opening tag and the space before its closing one; `<code>` in it is no smaller; its line breaks carry no
    // background.
    @Test func preformattedHTMLKeepsItsSpacesAndLines() throws {
        var open: [MarkdownHTML.Tag] = []
        let pre = MarkdownHTML.Tag(name: "pre")
        #expect(
            MarkdownHTML.parts(of: "<pre>\n  fn main() {\n\n      go(a  b)\n  }\n</pre>\n", file: nil, open: &open) == [
                .text("  fn main() {\u{2028}\u{2028}      go(a  b)\u{2028}  }", [pre])
            ])
        #expect(open.isEmpty)
        let markdown = "<pre>\nfirst\n\n  second\n</pre>\n\n<pre><code>\nthird\n</code></pre>\n\nAfter\n"
        #expect(
            MarkdownHTML.parts(of: "<pre><code>\r\nthird\r\n</code></pre>", file: nil, open: &open) == [
                .text("third", [pre, MarkdownHTML.Tag(name: "code")])
            ])
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(paragraphs(rendered).map(\.text) == ["first\u{2028}\u{2028}  second", "third", "After"])
        let string = rendered.string as NSString
        func font(_ word: String) throws -> NSFont {
            try #require(rendered.attribute(.font, at: string.range(of: word).location, effectiveRange: nil) as? NSFont)
        }
        #expect(try font("second").isFixedPitch && font("third").isFixedPitch)
        #expect(try font("second").pointSize == font("third").pointSize)
        #expect(try !font("After").isFixedPitch)
        let lineBreak = NSMaxRange(string.range(of: "first"))
        #expect(rendered.attribute(.backgroundColor, at: lineBreak - 1, effectiveRange: nil) != nil)
        #expect(
            rendered.attribute(.backgroundColor, at: lineBreak, effectiveRange: nil) == nil,
            "a line break's background would be painted to the end of its line")
    }

    // A task's `[ ]` or `[x]` starting a list item is a box, in the bullet's place or after the number; brackets
    // anywhere else, code starting an item among them, are text.
    @Test func aTaskInAListShowsItsBox() {
        let markdown =
            "- [ ] todo **now**\n- [x] done\n- [X] Done\n\n1. [ ] first\n\n* plain [ ] text\n* [ ]\n* `[x] code`\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(
            paragraphs(rendered).map(\.text) == [
                "☐\ttodo now", "☑\tdone", "☑\tDone", "1.\t☐ first", "•\tplain [ ] text", "•\t[ ]",
                "•\t[x] code",
            ])
    }

    // What a `<script>` or a `<style>` holds styles nothing, tags written in its code too.
    @Test func whatAScriptHoldsStylesNothing() {
        var open: [MarkdownHTML.Tag] = []
        #expect(
            MarkdownHTML.parts(
                of: "<script>document.write('<b><a href=\"y\">')</script>after", file: nil, open: &open)
                == [.text("after", [])])
        #expect(open.isEmpty)
        // A `<style>` a script writes doesn't end the script.
        #expect(
            MarkdownHTML.parts(
                of: "<script>var css = '<style>b{}</style>'; x = '<b>';</script>after", file: nil, open: &open)
                == [.text("after", [])])
        #expect(!MarkdownHTML.isCentered("<script>var x = '<style></style><center>';</script>"))
        #expect(
            MarkdownHTML.parts(of: "<style>i { }</i></style><i>it</i>", file: nil, open: &open) == [
                .text("it", [MarkdownHTML.Tag(name: "i")])
            ])
    }

    // A picture after a `<br>` is the same picture again, shown again.
    @Test func thePictureAgainAfterALineBreakTagShowsAgain() throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let star = folder.url.appendingPathComponent("star.png")
        try png(width: 10, height: 10).write(to: star)
        let file = folder.url.appendingPathComponent("README.md")
        let images = MarkdownImages.read([star], spent: 0)
        let text = MarkdownRendering.render(
            "![s](star.png)<br>![s](star.png)\n", theme: ViewerTheme.light[0], fontSize: 13, file: file,
            images: images
        ).text
        #expect(pictures(text).count == 2)
    }

    // A `[ ]` in bold, a quote or a heading in a list item is text, not a task; a picture after a task's box, or an
    // HTML picture starting an item, hangs from the bullet's line.
    @Test func onlyPlainBracketsStartingAnItemAreATaskAndAPictureAfterTheBoxHangs() throws {
        let markdown = "- **[x] important**\n- > [ ] quote\n- # [ ] Title\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        #expect(!rendered.string.contains("☐") && !rendered.string.contains("☑"), "\(rendered.string)")

        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let lake = folder.url.appendingPathComponent("lake.png")
        try png(width: 100, height: 200).write(to: lake)
        let file = folder.url.appendingPathComponent("README.md")
        let text = MarkdownRendering.render(
            "- [ ] ![lake](lake.png)\n\n- <img src=\"lake.png\">\n\n- [ ] <img src=\"lake.png\">\n\n"
                + "- <div><img src=\"lake.png\"> text <img src=\"lake.png\"></div>\n", theme: ViewerTheme.light[0],
            fontSize: 13,
            file: file, images: MarkdownImages.read([lake], spent: 0)
        ).text
        var hangs: [Bool] = []
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, _, _ in
            if let picture = value as? MarkdownPicture { hangs.append(picture.hangsFrom != nil) }
        }
        // Only the first of the same picture twice in an item's HTML hangs.
        #expect(hangs == [true, true, true, true, false])
    }

    // The rest of what HTML and line breaks show: a `<pre>`'s blank last line before `</code>` goes, a tag of no
    // element in it keeps its lines, `<code>` in `<b>` is bold, a line break starts its line with no space and no new
    // paragraph, and only a block's own `align` or `<center>` centers it.
    @Test func preformattedEndsLineBreaksAndCenteringShowAsABrowserShowsThem() throws {
        var open: [MarkdownHTML.Tag] = []
        let (pre, code) = (MarkdownHTML.Tag(name: "pre"), MarkdownHTML.Tag(name: "code"))
        #expect(
            MarkdownHTML.parts(of: "<pre><code>\nlet x = 1\n</code>\n</pre>", file: nil, open: &open) == [
                .text("let x = 1", [pre, code])
            ])
        #expect(
            MarkdownHTML.parts(of: "<pre><command>\n  --flag  x\n</pre>", file: nil, open: &open) == [
                .text("<command>\u{2028}  --flag  x", [pre])
            ])
        let bold = MarkdownRendering.render("<b><code>x</code></b>\n", theme: ViewerTheme.light[0], fontSize: 13)
        let font = try #require(bold.attribute(.font, at: 0, effectiveRange: nil) as? NSFont)
        #expect(font.isFixedPitch && font.fontDescriptor.symbolicTraits.contains(.bold))
        let breaks = MarkdownRendering.render(
            "one<br> two\n\nthree  \nfour\n", theme: ViewerTheme.light[0], fontSize: 13)
        #expect(paragraphs(breaks).map(\.text) == ["one\u{2028}two", "three\u{2028}four"])
        #expect(MarkdownHTML.isCentered("<div align=\"center\">") && MarkdownHTML.isCentered("<center>"))
        for html in [
            "<!-- <center> -->", "<table><tr><th align=\"center\">A</th></tr></table>",
            "<script>'<center>'</script>", "<pre>&lt;p align=\"center\"&gt;</pre>",
        ] {
            #expect(!MarkdownHTML.isCentered(html), "\(html)")
        }
    }

    // A size past any screen, or no number at all, is taken as no larger than a picture is read.
    @Test func aPicturesSizePastAnyScreenIsKeptFinite() {
        var open: [MarkdownHTML.Tag] = []
        for width in ["infinity", "1e308", "nan"] {
            let parts = MarkdownHTML.parts(of: "<img src=\"a.png\" width=\"\(width)\">", file: nil, open: &open)
            guard case .picture(let picture, _)? = parts.first else {
                Issue.record("no picture for \(width)")
                continue
            }
            let size = picture.size(of: NSSize(width: 10, height: 10))
            #expect(size.width.isFinite && size.height.isFinite, "\(width): \(size)")
        }
    }

    // A list's bullet is the block's, not its first word's; a list in a quote is inside the quote's indent; an
    // item's second paragraph lines up with its text.
    @Test func aBulletIsTheBlocksAndAnItemsParagraphsLineUp() throws {
        let markdown = "- [link](https://example.com) text\n- **bold**\n\n> - quoted\n\n- one\n\n  two\n"
        let rendered = MarkdownRendering.render(markdown, theme: ViewerTheme.light[0], fontSize: 13)
        let string = rendered.string as NSString
        var bullet = string.range(of: "•")
        #expect(rendered.attribute(.link, at: bullet.location, effectiveRange: nil) == nil)
        bullet = string.range(
            of: "•", range: NSRange(location: NSMaxRange(bullet), length: string.length - NSMaxRange(bullet)))
        let font = try #require(rendered.attribute(.font, at: bullet.location, effectiveRange: nil) as? NSFont)
        #expect(!font.fontDescriptor.symbolicTraits.contains(.bold))
        let found = paragraphs(rendered)
        let quoted = try #require(found.first { $0.text.hasSuffix("quoted") }?.style)
        let plain = try #require(found.first { $0.text.hasSuffix("one") }?.style)
        #expect(quoted.headIndent > plain.headIndent, "\(quoted.headIndent) \(plain.headIndent)")
        let two = try #require(found.first { $0.text == "two" }?.style)
        #expect(two.firstLineHeadIndent == two.headIndent)
    }

    // The entities READMEs write show as their characters, by number too; one not known stays as written.
    @Test func entitiesShowAsTheirCharacters() {
        var open: [MarkdownHTML.Tag] = []
        #expect(
            MarkdownHTML.parts(
                of: "<p>a &mdash; b &#8212; &#x2014; &amp;lt; &apos; &bogus; &#0;</p>", file: nil, open: &open)
                == [.text("a — b — — &lt; ' &bogus; &#0;", [])])
    }
}
