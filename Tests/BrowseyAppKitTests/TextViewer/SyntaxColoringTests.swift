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
    /// The viewer's text view showing `text`, colored as Swift, laid out as the viewer's source is.
    private func colored(_ text: String) -> (NSTextView, SyntaxColoring) {
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        manager.allowsNonContiguousLayout = true
        storage.addLayoutManager(manager)
        let container = NSTextContainer(size: NSSize(width: 600, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        manager.addTextContainer(container)
        let view = ViewerTextView(frame: scroll.bounds, textContainer: container)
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
    // close: after each edit the lines and their states are those worked out from the whole text anew, and the lines
    // in view are colored as the text colored anew is.
    @Test func editsKeepTheLinesAndStatesOfTheWholeText() throws {
        var random = SeededGenerator(seed: 0xC07B)
        let pieces = ["\n", "x", "let a = 1\n", "/* ", " */", "\"", "😀", "é\n\n", "// c\n", "\r\n", ""]
        var lines = (0..<200).map { "let value\($0) = \"text\" // line \($0)" }
        lines.insert("/* a comment", at: 20)
        lines.insert("that closes */", at: 30)
        let (view, coloring) = try laidOut(lines.joined(separator: "\n"))
        let storage = try #require(view.textStorage)
        let manager = try #require(view.layoutManager)
        let container = try #require(view.textContainer)
        for step in 0..<400 {
            let length = storage.length
            let location = Int.random(in: 0...length, using: &random)
            let removed = min(length - location, Int.random(in: 0...(step % 5 == 0 ? 300 : 3), using: &random))
            // Within a character's two UTF-16 units no edit is made, as typing makes none.
            let string = storage.string as NSString
            let range = string.rangeOfComposedCharacterSequences(for: NSRange(location: location, length: removed))
            // Laid out first, as the text on screen is when a key is typed: the coloring of the lines in view once
            // the edit is taken in asks for what is laid out.
            manager.ensureLayout(for: container)
            edit(view, range, pieces.randomElement(using: &random)!)
            let now = units(view)
            let starts = SyntaxColoring.lineStarts(of: now)
            #expect(coloring.lineStarts == starts, "step \(step)")
            let states = SyntaxColoring.states(now, starts: starts, lexer: SyntaxLexer(language: coloring.language))
            #expect(coloring.states == states, "step \(step)")
            if coloring.lineStarts != starts || coloring.states != states { return }
            let difference = try ColorsAnew.firstDifference(
                in: view, language: coloring.language, theme: coloring.theme)
            #expect(difference == nil, "step \(step): \(difference ?? "")")
            if difference != nil { return }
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
        view.isEditable = true
        return (view, coloring)
    }

    /// `string` in place of `range` of `view`'s text, through the view as every edit in the viewer is made: typing,
    /// pasting, Undo, Replace and Revert to Saved.
    private func edit(_ view: NSTextView, _ range: NSRange, _ string: String) {
        guard view.shouldChangeText(in: range, replacementString: string) else {
            Issue.record("the view refused the edit")
            return
        }
        view.replaceCharacters(in: range, with: string)
        view.didChangeText()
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

    /// Scrolled to `line`, the lines in and around the view have the colors of the same text colored anew, by
    /// character. Without a line, nothing is scrolled or laid out first: what is checked is what the edits left.
    private func colorsAreThoseOfTheTextAnew(
        _ view: NSTextView, _ coloring: SyntaxColoring, atLine line: Int? = nil
    ) throws -> Bool {
        if let line { try scroll(view, coloring, toLine: line) }
        let difference = try ColorsAnew.firstDifference(in: view, language: coloring.language, theme: coloring.theme)
        if let difference { Issue.record(Comment(rawValue: difference)) }
        return difference == nil
    }

    /// Whether any of `range` of `view`'s text has a color of its own.
    private func hasColor(_ view: NSTextView, in range: NSRange) throws -> Bool {
        let manager = try #require(view.layoutManager)
        var location = range.location
        while location < NSMaxRange(range) {
            var effective = NSRange()
            if manager.temporaryAttribute(.foregroundColor, atCharacterIndex: location, effectiveRange: &effective)
                != nil
            {
                return true
            }
            location = max(location + 1, NSMaxRange(effective))
        }
        return false
    }

    /// A minified line of code longer than any line written by hand, with a comment opened in it that a line written
    /// after it doesn't see.
    private let minified = String(repeating: "var a=1;/* x */", count: 1_500) + "/* open"

    // A line longer than the longest colored is shown without colors, and the lexer's state goes through it as it came
    // in: the lines around it are colored as they read on their own, a comment it opens closing nothing after it.
    @Test func aLineTooLongToColorIsShownWithoutColorsAndPassesItsStateOn() throws {
        #expect(minified.utf16.count > SyntaxColoring.longestColoredLine)
        let (view, coloring) = try laidOut("let before = 1\n" + minified + "\nlet after = 2")
        let text = view.string as NSString
        let long = coloring.lineRange(1, length: text.length)
        #expect(long.length == minified.utf16.count)
        #expect(try !hasColor(view, in: long))
        #expect(coloring.states == [.normal, .normal, .normal])
        #expect(try hasColor(view, in: text.range(of: "let before")))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        // The line after it, once in view, reads as code: the comment the long line opens closes nothing.
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 2))
        #expect(try hasColor(view, in: text.range(of: "let after")))
    }

    // A line of the longest colored ended by a carriage return as well as a line break is colored, and passes on the
    // state it ends in, as the whole text's states count it: the return isn't a unit of the line, also once it is
    // typed in.
    @Test func aLineOfTheLongestColoredEndedByCRLFIsColoredAndPassesItsStateOn() throws {
        let opens = String(repeating: "x", count: SyntaxColoring.longestColoredLine - 7) + "/* open"
        #expect(opens.utf16.count == SyntaxColoring.longestColoredLine)
        let (view, coloring) = try laidOut("let a = 1\r\n" + opens + "\r\nlet after = 2")
        let text = { view.string as NSString }
        #expect(coloring.lineRange(1, length: text().length).length == SyntaxColoring.longestColoredLine + 1)
        #expect(try hasColor(view, in: text().range(of: "/* open")))
        #expect(coloring.states[2] != .normal, "the comment it opens goes on")
        // Typed in, the line keeps its length: its state is worked out again as the whole text's would be.
        edit(view, NSRange(location: text().range(of: "/* open").location - 1, length: 1), "y")
        #expect(coloring.states[2] != .normal)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 2))
    }

    // A line typed past the longest colored loses its colors, and gets them back once shortened again; the lines after
    // it keep theirs as they read.
    @Test func aLineGrowingPastTheLongestColoredAndBackLosesAndRegainsItsColors() throws {
        let line = "let value = \"text\" // note"
        let (view, coloring) = try laidOut(line + "\nlet after = 2")
        let firstLine = { coloring.lineRange(0, length: (view.string as NSString).length) }
        #expect(try hasColor(view, in: firstLine()))
        let added = String(repeating: "x", count: SyntaxColoring.longestColoredLine)
        edit(view, NSRange(location: (line as NSString).length, length: 0), added)
        #expect(try !hasColor(view, in: firstLine()))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        edit(view, NSRange(location: (line as NSString).length, length: (added as NSString).length), "")
        #expect(try hasColor(view, in: firstLine()))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Typing in a minified file of megabytes on one line costs the coloring next to nothing a key: the line isn't lexed
    // or colored at each key, nor the paragraph AppKit tells of copied out to look for line breaks, which took two
    // seconds a key. Measured against the same typing with no coloring, as AppKit's own laying out of such a line is
    // most of what a key costs.
    @Test func typingInAMinifiedLineOfMegabytesCostsTheColoringLittle() async throws {
        let text = String(repeating: "var a=1;/* x */", count: 150_000)
        func typed(_ view: NSTextView) -> Double {
            view.setSelectedRange(NSRange(location: 1_000_000, length: 0))
            return CPUTime.measureThread {
                for _ in 0..<20 { view.insertText("q", replacementRange: view.selectedRange()) }
            }.seconds
        }
        let (plain, _) = try laidOut(text)
        plain.textStorage?.delegate = nil
        let withoutColors = typed(plain)
        let (view, coloring) = try laidOut(text)
        // As in the viewer: a text this large has its states worked out off the main thread before keys come.
        #expect(await waitUntil(timeout: .seconds(60)) { !coloring.states.isEmpty })
        #expect(coloring.lineStarts.count == 1)
        let withColors = typed(view)
        #expect(
            withColors < withoutColors * 1.5 + 0.2,
            "20 keys: \(withColors) s colored, \(withoutColors) s without")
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
        edit(view, NSRange(location: start, length: ("inside\n*/\n" as NSString).length), "")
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
        edit(view, NSRange(location: start, length: 0), "let x = 1\n/* opened\n")
        #expect(coloring.lineStarts.count == 141 + 2)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring, atLine: 70))
    }

    /// Lines of code with tokens of every kind after their names, a key typed in them leaves to be colored where they
    /// now are.
    private let tokens = (0..<30).map { "let value\($0) = \"text\" + 1 // note" }.joined(separator: "\n")

    // A key typed in the middle of a line in view, as typing puts it there: the line is colored as it now reads, its
    // tokens after the key where they now are, and so is a key typed after that one.
    @Test func typingAKeyInALineInViewColorsItsTokensWhereTheyAre() throws {
        let (view, coloring) = try laidOut(tokens)
        let start = (view.string as NSString).range(of: "value3 ").location
        view.setSelectedRange(NSRange(location: start, length: 0))
        view.insertText("x", replacementRange: view.selectedRange())
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        view.insertText("y", replacementRange: view.selectedRange())
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        view.deleteBackward(nil)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Coloring asked for at any time while the storage takes an edit in (a scroll the edit makes as the layout manager
    // takes it in, after the storage told of it) waits for the edit's end: nothing is colored where the characters
    // were before it, and the layout manager isn't made to make glyphs while the text is being edited.
    @Test func coloringAskedForDuringAnEditWaitsForItsEnd() throws {
        let (view, coloring) = try laidOut(tokens)
        let storage = try #require(view.textStorage)
        let start = (view.string as NSString).range(of: "value3 ").location
        let range = NSRange(location: start, length: 0)
        #expect(view.shouldChangeText(in: range, replacementString: "xyz"))
        storage.beginEditing()
        storage.replaceCharacters(in: range, with: "xyz")
        coloring.colorVisible()
        coloring.recolorAll()
        storage.endEditing()
        view.didChangeText()
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Coloring asked for during the layout managers' part of an edit (a scroll the edit makes as the view's layout
    // manager takes it in) waits for the edit's end: the line typed in, lexed anew and not colored yet, isn't colored
    // where its characters were before the key, and is colored as it now reads once the view says the text changed.
    // The text storage still says it is taking the edit in then (`editedMask`), which the wait goes by.
    @Test(arguments: [false, true])
    func coloringAskedForAsTheLayoutManagerTakesTheEditInWaits(whole: Bool) throws {
        let (view, coloring) = try laidOut(tokens)
        let storage = try #require(view.textStorage)
        let asking = AskingLayoutManager()
        asking.ask = {
            asking.masks.append(storage.editedMask)
            if whole { coloring.recolorAll() } else { coloring.colorVisible() }
        }
        storage.addLayoutManager(asking)
        defer { storage.removeLayoutManager(asking) }
        let start = (view.string as NSString).range(of: "value3 ").location
        view.setSelectedRange(NSRange(location: start, length: 0))
        view.insertText("xy", replacementRange: view.selectedRange())
        #expect(asking.masks == [[.editedCharacters, .editedAttributes]])
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // A line pasted into the text in view is colored, and the lines after it where they now are.
    @Test func aLinePastedInViewIsColored() throws {
        let (view, coloring) = try laidOut(tokens)
        let start = (view.string as NSString).range(of: "let value4 ").location
        view.setSelectedRange(NSRange(location: start, length: 0))
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("SyntaxColoringTests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        pasteboard.clearContents()
        pasteboard.setString("let pasted = \"text\" + 2 /* note */\n", forType: .string)
        #expect(view.readSelection(from: pasteboard, type: .string))
        #expect(view.string.contains("let pasted"))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // The whole text put in place of another, as Revert to Saved and Use Their Version put the file's: every line in
    // view is colored as it now reads.
    @Test func theWholeTextReplacedIsColoredAsItNowReads() throws {
        let (view, coloring) = try laidOut(tokens)
        let other = "/* the file's */\n" + (0..<30).map { "var other\($0) = 'c' - 2.5" }.joined(separator: "\n")
        edit(view, NSRange(location: 0, length: (view.string as NSString).length), other)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // A large text replaced whole (Revert to Saved, Use Their Version) has its states worked out off the main thread,
    // as a read text's are, not lexed line by line on it, which held a text of 10 MB there for seconds; once worked
    // out, it is colored as it now reads.
    @Test func aLargeTextReplacedWholeIsWorkedOutOffTheMainThread() async throws {
        let line = "let value = \"text\" + 1 // a note\n"
        let (view, coloring) = try laidOut(String(repeating: line, count: 400 * 1024 / line.utf8.count))
        // By `waitUntil`'s own turns, not the wall clock: in a full run the main actor this work ends on is shared
        // with a thousand other tests.
        try #require(await waitUntil(timeout: .seconds(60)) { !coloring.states.isEmpty })
        let long = "var other = 'c' - 2.5 // a comment long enough that 3,200 of these lines pass 256 KB\n"
        let other = "/* the file's */\n" + String(repeating: long, count: 3_200)
        edit(view, NSRange(location: 0, length: (view.string as NSString).length), other)
        #expect(coloring.states.isEmpty, "worked out off the main thread")
        #expect(coloring.lineStarts.count == 3_202)
        #expect(await waitUntil(timeout: .seconds(60)) { !coloring.states.isEmpty })
        #expect(coloring.states.count == 3_202)
        let difference = try await ColorsAnew.firstDifferenceOnceWorkedOut(
            in: view, language: coloring.language, theme: coloring.theme)
        #expect(difference == nil, "\(difference ?? "")")
    }

    // An edit that takes the text over the color limit leaves it without colors, and one that brings it back under
    // colors it whole as it now reads.
    @Test func anEditOverTheColorLimitAndBackColorsTheTextAnew() throws {
        let (view, coloring) = try laidOut(tokens)
        let storage = try #require(view.textStorage)
        coloring.colorLimit = storage.length + 5
        edit(view, NSRange(location: 0, length: 0), "/* over the limit */\n")
        #expect(!coloring.colorsOn && coloring.states.isEmpty)
        let manager = try #require(view.layoutManager)
        var colored = NSRange()
        let color = manager.temporaryAttribute(
            .foregroundColor, atCharacterIndex: 0, longestEffectiveRange: &colored,
            in: NSRange(location: 0, length: storage.length))
        #expect(color == nil && colored.length == storage.length, "no colors")
        edit(view, NSRange(location: 0, length: 21), "")
        #expect(coloring.colorsOn && !coloring.states.isEmpty)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Twenty lines pasted in the middle of the view, which doesn't scroll: every one of them is colored, and the lines
    // after them where they now are.
    @Test func manyLinesPastedInViewAreAllColored() throws {
        let (view, coloring) = try laidOut(tokens)
        let start = (view.string as NSString).range(of: "let value6 ").location
        let pasted = (0..<20).map { "var pasted\($0) = 'c' /* note */ + 2.5\n" }.joined()
        edit(view, NSRange(location: start, length: 0), pasted)
        #expect(view.visibleRect.minY == 0, "not scrolled")
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Lines pasted into a short text, past what was laid out before, and a short text put in place of the whole: every
    // line that comes into view is colored.
    @Test func linesPastedPastWhatWasLaidOutAreColored() throws {
        let (view, coloring) = try laidOut("let a = 1\n")
        let pasted = (0..<40).map { "var pasted\($0) = 'c' /* note */ + 2.5\n" }.joined()
        edit(view, NSRange(location: (view.string as NSString).length, length: 0), pasted)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        edit(view, NSRange(location: 0, length: (view.string as NSString).length), "")
        edit(view, NSRange(location: 0, length: 0), tokens)
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Text typed through an input method (a dead key's accent, a quote), marked while composed, then confirmed or
    // given up, mid-line, changing what the rest of the line is: the line is colored as it reads at each step.
    @Test func textComposedMidLineIsColoredAsItReads() throws {
        let (view, coloring) = try laidOut(tokens)
        let start = (view.string as NSString).range(of: "value3 ").location
        view.setSelectedRange(NSRange(location: start, length: 0))
        view.setMarkedText("\"", selectedRange: NSRange(location: 1, length: 0), replacementRange: view.selectedRange())
        #expect(view.hasMarkedText() && view.string.contains("let \"value3 "))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        view.insertText("\"", replacementRange: view.markedRange())
        #expect(!view.hasMarkedText())
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))

        // Composed, then given up: the text and its colors are as before.
        view.setMarkedText("/*", selectedRange: NSRange(location: 2, length: 0), replacementRange: view.selectedRange())
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
        view.setMarkedText("", selectedRange: NSRange(location: 0, length: 0), replacementRange: view.markedRange())
        view.unmarkText()
        #expect(!view.hasMarkedText() && !view.string.contains("/*"))
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
    }

    // Return typed so the text reaches a thousand lines widens the line numbers' gutter, which lays the text view out
    // again while the edit is being taken in: the lines after the key are colored where they now are all the same.
    @Test func anEditThatWidensTheLineNumbersColorsTheLinesWhereTheyAre() throws {
        let lines = (0..<999).map { "let value\($0) = \"text\" + 1 // note" }.joined(separator: "\n")
        let (view, coloring) = try laidOut(lines)
        let scroll = try #require(view.enclosingScrollView)
        let ruler = LineNumberRuler(textView: view)
        scroll.verticalRulerView = ruler
        scroll.hasVerticalRuler = true
        scroll.rulersVisible = true
        ruler.coloring = coloring
        coloring.onLinesChanged = { ruler.linesChanged() }
        ruler.linesChanged()
        let width = ruler.ruleThickness
        let start = (view.string as NSString).range(of: "value3 ").location
        view.setSelectedRange(NSRange(location: start, length: 0))
        view.insertText("x\n", replacementRange: view.selectedRange())
        #expect(coloring.lineStarts.count == 1_000)
        #expect(ruler.ruleThickness > width, "the gutter widened")
        #expect(try colorsAreThoseOfTheTextAnew(view, coloring))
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

    // Background lexing cancels promptly between lines, skips end-state work on the final line, and rapid language
    // switches publish only the latest language while preserving existing line starts.
    @Test func backgroundLexCancelsSkipsFinalLineAndReusesLineStartsOnLanguageSwitch() async throws {
        let swiftLexer = SyntaxLexer(language: TextLanguage.detect(fileName: "a.swift"))
        // Single giant line without a trailing newline: final line needs no endState work.
        let oneLine = Array(String(repeating: "let x = 1; ", count: 40_000).utf16)
        #expect(SyntaxColoring.states(oneLine, starts: [0], lexer: swiftLexer) == [.normal])
        // Same giant line with a trailing newline: two lines, both starting normal.
        let withNewline = oneLine + [10]
        #expect(
            SyntaxColoring.states(withNewline, starts: [0, oneLine.count + 1], lexer: swiftLexer) == [.normal, .normal])

        // Cancelled task returns nil immediately at entry even when line 0 is huge and followed by a newline.
        let cancelledGiant = await Task {
            withUnsafeCurrentTask { $0?.cancel() }
            return SyntaxColoring.states(
                withNewline, starts: [0, oneLine.count + 1], lexer: swiftLexer, checkCancellation: true)
        }.value
        #expect(cancelledGiant == nil)

        // Rapid language switches on a >256 KB text preserve lineStarts and publish states from the final language
        // (Python enters `.string` on line 1 for a triple-quoted string, whereas JSON stays `.normal`).
        let body = (0..<12_000).map { "value \($0) = hello world \($0)" }.joined(separator: "\n")
        let largeText = "\"\"\"\n\(body)\n\"\"\""
        let (view, coloring) = colored(largeText)
        let originalStarts = coloring.lineStarts
        let json = try #require(TextLanguage.with(id: "json"))
        let python = try #require(TextLanguage.with(id: "python"))
        let plain = try #require(TextLanguage.with(id: "plain"))
        coloring.setLanguage(json, lineStarts: coloring.lineStarts)
        coloring.setLanguage(python, lineStarts: coloring.lineStarts)
        #expect(coloring.lineStarts == originalStarts)
        #expect(await waitUntil(timeout: .seconds(15)) { coloring.states.count == originalStarts.count })
        #expect(coloring.language.id == "python")
        #expect(coloring.states[1].mode == .string)
        coloring.setLanguage(plain, lineStarts: coloring.lineStarts)
        #expect(coloring.lineStarts == originalStarts)
        #expect(coloring.states.isEmpty)
        _ = view
    }
}

/// What a text view's colors are checked against: the same text colored anew, every line of it.
@MainActor
enum ColorsAnew {
    /// The first character of the lines in and around `view`'s view (those it colors) whose color differs from the
    /// same text's colored anew as `language` in `theme`, said, or nil when none does.
    static func firstDifference(in view: NSTextView, language: TextLanguage, theme: TextViewerTheme) throws -> String? {
        try Anew(view, language: language, theme: theme).firstDifference(from: view)
    }

    /// `firstDifference` for a text of 256 KB or more, whose states the text colored anew works out off the main
    /// thread: they are waited for first.
    static func firstDifferenceOnceWorkedOut(
        in view: NSTextView, language: TextLanguage, theme: TextViewerTheme
    ) async throws -> String? {
        let anew = Anew(view, language: language, theme: theme)
        _ = await waitUntil(timeout: .seconds(60)) { !anew.coloring.colorsOn || !anew.coloring.states.isEmpty }
        return try anew.firstDifference(from: view)
    }

    /// The text of a view colored anew, in a view tall enough for every line.
    @MainActor private struct Anew {
        let manager = NSLayoutManager()
        let container: NSTextContainer
        /// Kept while the states are waited for: the coloring watches its clip view.
        let scroll: NSScrollView
        let fresh: NSTextView
        let coloring: SyntaxColoring

        init(_ view: NSTextView, language: TextLanguage, theme: TextViewerTheme) {
            let width = view.bounds.width
            scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: width, height: 100_000))
            let storage = NSTextStorage()
            storage.addLayoutManager(manager)
            container = NSTextContainer(size: NSSize(width: width, height: CGFloat.greatestFiniteMagnitude))
            manager.addTextContainer(container)
            fresh = NSTextView(frame: scroll.bounds, textContainer: container)
            scroll.documentView = fresh
            coloring = SyntaxColoring(textView: fresh, language: language, theme: theme)
            coloring.ignoresEdits = true
            fresh.string = view.string
            coloring.ignoresEdits = false
            coloring.textReplaced()
        }

        func firstDifference(from view: NSTextView) throws -> String? {
            manager.ensureLayout(for: container)
            coloring.recolorAll()
            try #require(fresh.visibleRect.height >= manager.usedRect(for: container).height, "every line in view")

            let text = view.string
            let shownManager = try #require(view.layoutManager)
            let visible = view.visibleRect.insetBy(dx: 0, dy: -view.visibleRect.height / 2)
            let glyphs = shownManager.glyphRange(forBoundingRect: visible, in: try #require(view.textContainer))
            let characters = shownManager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
            let length = (text as NSString).length
            for line in coloring.line(at: characters.location)...coloring.line(at: NSMaxRange(characters)) {
                let range = coloring.lineRange(line, length: length)
                for location in range.location..<NSMaxRange(range) {
                    let shown =
                        shownManager.temporaryAttribute(
                            .foregroundColor, atCharacterIndex: location, effectiveRange: nil)
                        as? NSColor
                    let anew =
                        manager.temporaryAttribute(.foregroundColor, atCharacterIndex: location, effectiveRange: nil)
                        as? NSColor
                    if shown != anew {
                        let at = "line \(line), character \(location - range.location)"
                        return "\(at): \(String(describing: shown)), anew \(String(describing: anew))"
                    }
                }
            }
            return nil
        }
    }
}

/// A layout manager that asks for something as it takes an edit in, after the view's own.
private final class AskingLayoutManager: NSLayoutManager {
    var ask: (() -> Void)?
    var masks: [NSTextStorageEditActions] = []

    override func processEditing(
        for textStorage: NSTextStorage, edited editMask: NSTextStorageEditActions, range newCharRange: NSRange,
        changeInLength delta: Int, invalidatedRange invalidatedCharRange: NSRange
    ) {
        super.processEditing(
            for: textStorage, edited: editMask, range: newCharRange, changeInLength: delta,
            invalidatedRange: invalidatedCharRange)
        ask?()
    }
}
