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
