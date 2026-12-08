// Where the viewer's text starts each line and the lexer's state there, kept through edits as they would be worked
// out anew, and worked out with a file's read
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct SyntaxColoringTests {
    /// A text view showing `text`, colored as Swift, laid out as the viewer's source is.
    private func colored(_ text: String) -> (NSTextView, SyntaxColoring) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        manager.allowsNonContiguousLayout = true
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        manager.addTextContainer(container)
        let view = NSTextView(frame: scroll.bounds, textContainer: container)
        scroll.documentView = view
        let coloring = SyntaxColoring(
            textView: view, language: TextLanguage.detect(fileName: "a.swift"), theme: TextViewerTheme.light[0])
        coloring.ignoresEdits = true
        view.string = text
        coloring.ignoresEdits = false
        coloring.textReplaced()
        return (view, coloring)
    }

    private func units(_ view: NSTextView) -> [UInt16] { Array((view.string as NSString as String).utf16) }

    // The lines worked out from a read text's UTF-8 are those worked out from its UTF-16: accents, CJK, characters
    // past U+FFFF, a CR inside a line, an empty text, and texts that start or end with a line break.
    @Test func lineStartsFromUTF8AreThoseFromUTF16() {
        let texts = [
            "", "\n", "a", "a\n", "\nb", "one\ntwo\n\nfour", "café\nnaïve\n", "日本語\nテキスト\n", "😀 emoji 👩‍👩‍👧\nnext 🇹🇷\n",
            "a\rb\nc", "\u{10FFFF}\n\u{FFFF}\n\u{E9}\n",
        ]
        for text in texts {
            #expect(
                SyntaxColoring.lineStarts(ofUTF8: text) == SyntaxColoring.lineStarts(of: Array(text.utf16)),
                "\(text.debugDescription)")
        }
    }

    // Typing, deleting and pasting across lines, with line breaks, characters past U+FFFF and comments that open and
    // close: after each edit the lines and their states are those worked out from the whole text anew.
    @Test func editsKeepTheLinesAndStatesOfTheWholeText() throws {
        var random = SeededGenerator(seed: 0xC07B)
        let pieces = ["\n", "x", "let a = 1\n", "/* ", " */", "\"", "😀", "é\n\n", "// c\n", "\r\n", ""]
        var lines = (0..<200).map { "let value\($0) = \"text\" // line \($0)" }
        lines.insert("/* a comment", at: 50)
        lines.insert("that closes */", at: 60)
        let (view, coloring) = colored(lines.joined(separator: "\n"))
        let storage = try #require(view.textStorage)
        for step in 0..<400 {
            let length = storage.length
            let location = Int.random(in: 0...length, using: &random)
            let removed = min(length - location, Int.random(in: 0...(step % 5 == 0 ? 300 : 3), using: &random))
            // Within a character's two UTF-16 units no edit is made, as typing makes none.
            let string = storage.string as NSString
            let range = string.rangeOfComposedCharacterSequences(for: NSRange(location: location, length: removed))
            // Its glyphs made first, as the text on screen has them when a key is typed: the coloring of the lines
            // in view as the edit is processed asks for them.
            view.layoutManager?.ensureGlyphs(forCharacterRange: NSRange(location: 0, length: length))
            storage.replaceCharacters(in: range, with: pieces.randomElement(using: &random)!)
            let now = units(view)
            let starts = SyntaxColoring.lineStarts(of: now)
            #expect(coloring.lineStarts == starts, "step \(step)")
            let states = SyntaxColoring.states(now, starts: starts, lexer: SyntaxLexer(language: coloring.language))
            #expect(coloring.states == states, "step \(step)")
            if coloring.lineStarts != starts || coloring.states != states { return }
        }
    }

    /// `text`, colored, its view as tall as the text laid out whole, the lines at its top colored as in view.
    private func laidOut(_ text: String) throws -> (NSTextView, SyntaxColoring) {
        let (view, coloring) = colored(text)
        view.isVerticallyResizable = true
        view.maxSize = NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude)
        try #require(view.layoutManager).ensureLayout(for: try #require(view.textContainer))
        view.sizeToFit()
        coloring.recolorAll()
        return (view, coloring)
    }

    /// `view` scrolled to put `line` at its top, laid out whole first: the lines that come into view are colored, as
    /// a scroll colors them.
    private func scroll(_ view: NSTextView, _ coloring: SyntaxColoring, toLine line: Int) throws {
        let manager = try #require(view.layoutManager)
        manager.ensureLayout(for: try #require(view.textContainer))
        view.sizeToFit()
        let glyph = manager.glyphIndexForCharacter(at: coloring.lineStarts[line])
        let top = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil).minY
        let clip = try #require(view.enclosingScrollView?.contentView)
        clip.scroll(to: NSPoint(x: 0, y: top))
        try #require(view.visibleRect.minY == top, "scrolled")
    }

    /// Scrolled to `line`, the lines in and around the view have the colors of the same text colored anew there, by
    /// character.
    private func colorsAreThoseOfTheTextAnew(
        _ view: NSTextView, _ coloring: SyntaxColoring, atLine line: Int
    ) throws -> Bool {
        try scroll(view, coloring, toLine: line)
        let (fresh, freshColoring) = try laidOut(view.string)
        try scroll(fresh, freshColoring, toLine: line)
        let manager = try #require(fresh.layoutManager)
        let around = fresh.visibleRect.insetBy(dx: 0, dy: -fresh.visibleRect.height / 2)
        let glyphs = manager.glyphRange(forBoundingRect: around, in: try #require(fresh.textContainer))
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let length = (fresh.string as NSString).length
        let lines = freshColoring.line(at: characters.location)...freshColoring.line(at: NSMaxRange(characters))
        for line in lines {
            let range = freshColoring.lineRange(line, length: length)
            for location in range.location..<NSMaxRange(range) {
                let shown =
                    view.layoutManager?.temporaryAttribute(
                        .foregroundColor, atCharacterIndex: location, effectiveRange: nil) as? NSColor
                let anew =
                    manager.temporaryAttribute(
                        .foregroundColor, atCharacterIndex: location, effectiveRange: nil) as? NSColor
                if shown != anew {
                    let at = "line \(line), character \(location - range.location)"
                    Issue.record("\(at): \(String(describing: shown)), anew \(String(describing: anew))")
                    return false
                }
            }
        }
        return true
    }

    /// 60 lines of code, a comment of four lines, 16 of code, a line that ends a comment, and 60 of code.
    private let commentedCode: String = {
        let code = { (name: String, count: Int) in (0..<count).map { "let \(name)\($0) = \"text\"" } }
        let lines = code("a", 60) + ["/* a comment", "inside", "inside", "*/"] + code("b", 16) + ["*/"] + code("c", 60)
        return lines.joined(separator: "\n")
    }()

    // An edit out of view takes two lines away and the end of a comment with them: the lines after it, lexed anew
    // until a line starts as it did, are in the comment now, and once in view they are colored as comment, the last
    // two of them (the line before the next "*/" and that line) too.
    @Test func deletingLinesWithTheEndOfACommentColorsTheLinesAfterAnew() throws {
        let (view, coloring) = try laidOut(commentedCode)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 70))
        // Colored in view before the edit, as they were shown: the edit is made with the view back at the top.
        try scroll(view, coloring, toLine: 0)
        let storage = try #require(view.textStorage)
        let start = (storage.string as NSString).range(of: "inside\ninside").location + 7
        storage.replaceCharacters(in: NSRange(location: start, length: ("inside\n*/\n" as NSString).length), with: "")
        #expect(coloring.lineStarts.count == 141 - 2)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 70))
    }

    // An edit out of view adds two lines and opens a comment: the lines after it, in the comment now until the next
    // "*/", are colored as comment once in view.
    @Test func insertingLinesThatOpenACommentColorsTheLinesAfterAnew() throws {
        let (view, coloring) = try laidOut(commentedCode)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 70))
        try scroll(view, coloring, toLine: 0)
        let storage = try #require(view.textStorage)
        let start = (storage.string as NSString).range(of: "let b2 ").location
        storage.replaceCharacters(in: NSRange(location: start, length: 0), with: "let x = 1\n/* opened\n")
        #expect(coloring.lineStarts.count == 141 + 2)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 70))
    }

    // The lines worked out with the read are taken as they are; ones that can't be the text's are worked out anew.
    @Test func linesGivenWithTheTextAreTakenUnlessTheyCantBeIts() {
        let (view, coloring) = colored("one\ntwo\nthree")
        coloring.textReplaced(lineStarts: [0, 4, 8])
        #expect(coloring.lineStarts == [0, 4, 8])
        coloring.textReplaced(lineStarts: [0, 4, 8, 400])
        #expect(coloring.lineStarts == SyntaxColoring.lineStarts(of: units(view)), "past the text's end")
        coloring.textReplaced(lineStarts: [])
        #expect(coloring.lineStarts == [0, 4, 8])
        coloring.textReplaced(lineStarts: [3, 4])
        #expect(coloring.lineStarts == [0, 4, 8], "not from the start")
    }

    // A text file's read gives its lines with it, as the view would work them out.
    @Test func aReadTextGivesItsLines() async throws {
        let folder = try TemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: folder.url) }
        let file = folder.url.appendingPathComponent("notes.txt")
        let text = "first\r\nsecond 😀\r\n\r\nfourth é"
        try text.write(to: file, atomically: true, encoding: .utf8)
        let read = await ViewerFile.read(file.path)
        guard case .text(let shown, _, _, _) = read.content else {
            Issue.record("not text: \(read.content)")
            return
        }
        #expect(read.lineStarts == SyntaxColoring.lineStarts(of: Array(shown.utf16)))
        #expect(read.lineStarts?.count == 4)
    }
}
