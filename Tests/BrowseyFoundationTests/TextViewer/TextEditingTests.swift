import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

/// Return, Tab, Shift-Tab, Backspace and a closing bracket in the viewer's Edit. A text is written with `|` for the
/// caret, or `‹` and `›` around a selection, before and after the key.
@Suite struct TextEditingTests {
    private enum Key {
        case newline, tab, backtab, backspace
        case type(String)
    }

    /// `marked` after `key`, in `language` indented as `indentation` says; the text unchanged where the key does what
    /// it always does (nil).
    private func press(
        _ key: Key, _ marked: String, _ language: String = "plain", indentation: Indentation? = nil
    ) throws -> String? {
        let language = try #require(language == "plain" ? TextLanguage.plainText : TextLanguage.with(id: language))
        let rules = TextEditRules(language: language, indentation: indentation)
        let (text, selection) = try unmark(marked)
        let state = lineState(text, at: selection.location, language: language)
        let change: TextChange? =
            switch key {
            case .newline: TextEditing.newline(in: text, selection: selection, rules: rules, lineState: state)
            case .tab: TextEditing.tab(in: text, selection: selection, rules: rules, lineState: state)
            case .backtab: TextEditing.backtab(in: text, selection: selection, rules: rules)
            case .backspace: TextEditing.deleteBackward(in: text, selection: selection, rules: rules, lineState: state)
            case .type(let typed):
                TextEditing.closer(typed, in: text, selection: selection, rules: rules) {
                    lineState(text, at: $0, language: language)
                }
            }
        guard let change else { return nil }
        let edited = text.replacingCharacters(in: change.range, with: change.replacement) as NSString
        return mark(edited, change.selection)
    }

    private func unmark(_ marked: String) throws -> (NSString, NSRange) {
        if let caret = marked.range(of: "|") {
            let location = (String(marked[..<caret.lowerBound]) as NSString).length
            return (marked.replacingCharacters(in: caret, with: "") as NSString, NSRange(location: location, length: 0))
        }
        let open = try #require(marked.range(of: "‹"))
        let close = try #require(marked.range(of: "›"))
        let start = (String(marked[..<open.lowerBound]) as NSString).length
        let inside = (String(marked[open.upperBound..<close.lowerBound]) as NSString).length
        let text = marked.replacingOccurrences(of: "‹", with: "").replacingOccurrences(of: "›", with: "")
        return (text as NSString, NSRange(location: start, length: inside))
    }

    private func mark(_ text: NSString, _ selection: NSRange) -> String {
        if selection.length == 0 { return text.replacingCharacters(in: selection, with: "|") }
        let closed = text.replacingCharacters(in: NSRange(location: NSMaxRange(selection), length: 0), with: "›")
        return (closed as NSString).replacingCharacters(in: NSRange(location: selection.location, length: 0), with: "‹")
    }

    /// The lexer's state at the start of the line `location` is on, as the coloring keeps it.
    private func lineState(_ text: NSString, at location: Int, language: TextLanguage) -> LexState {
        let lexer = SyntaxLexer(language: language)
        let lineStart = text.lineRange(for: NSRange(location: location, length: 0)).location
        var state = LexState.normal
        for line in text.substring(to: lineStart).split(separator: "\n", omittingEmptySubsequences: false).dropLast() {
            var units = Array(line.utf16)
            if units.last == 0x0D { units.removeLast() }
            // A line too long to lex passes the state on as it came in, as the coloring has it.
            guard units.count <= SyntaxLexer.longestLine else { continue }
            state = units.withUnsafeBufferPointer { lexer.endState($0, from: state) }
        }
        return state
    }

    // MARK: The indent

    @Test func returnKeepsTheLinesIndent() throws {
        #expect(try press(.newline, "    hello|") == "    hello\n    |")
        #expect(try press(.newline, "\t\tfoo(x)|", "swift") == "\t\tfoo(x)\n\t\t|")
        // At the line's start, the line moves down as it is, no indent added before it.
        #expect(try press(.newline, "|    hello") == "\n|    hello")
        // In the indent, only the indent before the caret is kept.
        #expect(try press(.newline, "  |  hello") == "  \n  |  hello")
        // A selection is replaced.
        #expect(try press(.newline, "  a‹bc›d") == "  a\n  |d")
    }

    @Test func returnOnALineOfOnlyItsIndentLeavesItEmpty() throws {
        #expect(try press(.newline, "\tfoo()\n\t|", "swift") == "\tfoo()\n\n\t|")
        #expect(try press(.newline, "    |  ", indentation: .spaces(4)) == "\n    |")
        // Text after the caret: the line keeps its indent and the text moves down.
        #expect(try press(.newline, "  |x") == "  \n  |x")
    }

    // MARK: Lists

    @Test func returnCarriesAListOn() throws {
        #expect(try press(.newline, "- milk|", "markdown") == "- milk\n- |")
        #expect(try press(.newline, "  * eggs|", "markdown") == "  * eggs\n  * |")
        #expect(try press(.newline, "+ one|") == "+ one\n+ |")
        #expect(try press(.newline, "• one|") == "• one\n• |")
        #expect(try press(.newline, "-   wide|", "markdown") == "-   wide\n-   |")
        #expect(try press(.newline, "> said|", "markdown") == "> said\n> |")
        #expect(try press(.newline, "> - quoted item|", "markdown") == "> - quoted item\n> - |")
    }

    @Test func numbersCountOn() throws {
        #expect(try press(.newline, "1. first|", "markdown") == "1. first\n2. |")
        #expect(try press(.newline, "9) ninth|") == "9) ninth\n10) |")
        #expect(try press(.newline, "   12. twelfth|", "markdown") == "   12. twelfth\n   13. |")
    }

    @Test func aTaskGoesOnUnchecked() throws {
        #expect(try press(.newline, "- [x] done|", "markdown") == "- [x] done\n- [ ] |")
        #expect(try press(.newline, "- [ ] todo|", "markdown") == "- [ ] todo\n- [ ] |")
        // A box with no space after it is a task's too: empty, it ends the list, as `- [ ] ` does.
        #expect(try press(.newline, "- [ ]|", "markdown") == "|")
    }

    @Test func numbersKeepTheirZeros() throws {
        #expect(try press(.newline, "01. first|", "markdown") == "01. first\n02. |")
        #expect(try press(.newline, "09. ninth|", "markdown") == "09. ninth\n10. |")
    }

    @Test func returnInAnItemsTextMovesTheRestToTheNextItem() throws {
        #expect(try press(.newline, "- milk| and eggs", "markdown") == "- milk\n- | and eggs")
    }

    @Test func returnOnAnEmptyItemEndsTheList() throws {
        #expect(try press(.newline, "- a\n- |", "markdown") == "- a\n|")
        #expect(try press(.newline, "1. a\n2. |", "markdown") == "1. a\n|")
        #expect(try press(.newline, "- [ ] |", "markdown") == "|")
        #expect(try press(.newline, "> |", "markdown") == "|")
        // An empty item in a quote ends the list, the quote kept; an empty nested quote goes a level out.
        #expect(try press(.newline, "> - |", "markdown") == "> |")
        #expect(try press(.newline, "> > |", "markdown") == "> |")
        // A CRLF line in a file of LF lines.
        #expect(try press(.newline, "- a\n- |\r\n", "markdown") == "- a\n|\r\n")
    }

    @Test func returnOnAnEmptyNestedItemTakesItALevelOut() throws {
        #expect(try press(.newline, "- a\n\t- |", "markdown") == "- a\n- |")
        #expect(try press(.newline, "- a\n    - |", "markdown", indentation: .spaces(2)) == "- a\n  - |")
    }

    @Test func whatOnlyLooksLikeAListIsText() throws {
        #expect(try press(.newline, "-x|", "markdown") == "-x\n|")
        #expect(try press(.newline, "*bold*|", "markdown") == "*bold*\n|")
        #expect(try press(.newline, "1.5 litres|") == "1.5 litres\n|")
        #expect(try press(.newline, "* * *|", "markdown") == "* * *\n|")
        #expect(try press(.newline, "- - -|", "markdown") == "- - -\n|")
        // A rule in a quote is the quote's text: the quote goes on.
        #expect(try press(.newline, "> - - -|", "markdown") == "> - - -\n> |")
        #expect(try press(.newline, "> * * *|", "markdown") == "> * * *\n> |")
        // An Org heading, not an item.
        #expect(try press(.newline, "* Heading|", "org") == "* Heading\n|")
        // In a fenced code block a list is only text.
        #expect(try press(.newline, "```\n- not a list|", "markdown") == "```\n- not a list\n|")
        // Code carries no list on.
        #expect(try press(.newline, "- item|", "swift") == "- item\n|")
        #expect(try press(.newline, "- item|", "yaml") == "- item\n|")
        // A CSV's rows are fields, whatever they start with, and Tab types the tab that parts them.
        #expect(try press(.newline, "- a,b|", "csv") == "- a,b\n|")
        #expect(try press(.tab, "-\tn/a\t3|", "csv", indentation: .spaces(2)) == nil)
    }

    @Test func aListAfterABlockIsAList() throws {
        // The first line after a reStructuredText comment starts in the block it ends.
        #expect(try press(.newline, ".. note\n\n- item|", "rst") == ".. note\n\n- item\n- |")
        #expect(try press(.newline, "```\n```\n- item|", "markdown") == "```\n```\n- item\n- |")
    }

    @Test func aLogIsEditedAsPlainText() throws {
        #expect(try press(.newline, "- checked the disk|", "log") == "- checked the disk\n- |")
        #expect(try press(.newline, "> from the run|", "log") == "> from the run\n> |")
        // Colored as code is, but a `{` at a line's end opens nothing.
        #expect(try press(.newline, "  payload {|", "log") == "  payload {\n  |")
    }

    @Test func anIgnoreListOnlyKeepsTheIndent() throws {
        #expect(try press(.newline, "build/{a,b}/{|", "ignore") == "build/{a,b}/{\n|")
        #expect(try press(.newline, "- x|", "ignore") == "- x\n|")
    }

    @Test func tomlOpensAsCode() throws {
        #expect(try press(.newline, "deps = [|", "toml", indentation: .spaces(2)) == "deps = [\n  |")
        #expect(try press(.newline, "point = {|}", "toml", indentation: .spaces(2)) == "point = {\n  |\n}")
        #expect(
            try press(.type("]"), "deps = [\n  \"a\",\n  |", "toml", indentation: .spaces(2))
                == "deps = [\n  \"a\",\n]|")
        #expect(try press(.newline, "# a note [|", "toml") == "# a note [\n|")
    }

    @Test func otherDocumentFormatsCarryTheirListsOn() throws {
        #expect(try press(.newline, "** nested|", "asciidoc") == "** nested\n** |")
        #expect(try press(.newline, ". step|", "asciidoc") == ". step\n. |")
        #expect(try press(.newline, "  * item|", "org") == "  * item\n  * |")
        #expect(try press(.newline, "+ numbered|", "typst") == "+ numbered\n+ |")
    }

    // MARK: Openers

    @Test func returnAfterAnOpenerIsALevelDeeper() throws {
        #expect(try press(.newline, "func a() {|", "swift") == "func a() {\n\t|")
        #expect(try press(.newline, "    let x = [|", "swift", indentation: .spaces(4)) == "    let x = [\n        |")
        #expect(try press(.newline, "if x {  // why|", "swift") == "if x {  // why\n\t|")
        #expect(try press(.newline, "def f(x):|", "python") == "def f(x):\n    |")
        #expect(try press(.newline, "key:|", "yaml") == "key:\n  |")
        #expect(try press(.newline, "a {|", "css") == "a {\n\t|")
        // A line that starts in a block it ends opens as any line does.
        #expect(try press(.newline, "run: >\n  echo\nenv:|", "yaml") == "run: >\n  echo\nenv:\n  |")
        #expect(try press(.newline, "/* a\n*/ func f() {|", "swift") == "/* a\n*/ func f() {\n\t|")
    }

    @Test func returnBetweenBracketsPutsTheCloserOnItsOwnLine() throws {
        #expect(try press(.newline, "func a() {|}", "swift") == "func a() {\n\t|\n}")
        #expect(try press(.newline, "  call(|)", "swift", indentation: .spaces(2)) == "  call(\n    |\n  )")
    }

    @Test func anOpenerInAStringOrACommentOpensNothing() throws {
        #expect(try press(.newline, "let s = \"{|", "swift") == "let s = \"{\n|")
        #expect(try press(.newline, "let s = \"{\"|", "swift") == "let s = \"{\"\n|")
        #expect(try press(.newline, "// see {|", "swift") == "// see {\n|")
        #expect(try press(.newline, "/* a\n b {|", "swift") == "/* a\n b {\n |")
        // A colon opens only in Python and YAML.
        #expect(try press(.newline, "case .a:|", "swift") == "case .a:\n|")
        #expect(try press(.newline, "x = {'a': 1}|", "python") == "x = {'a': 1}\n|")
    }

    // A line too long to lex (a minified file's) opens no block: Return keeps its indent, and a closer after it is
    // typed as it is. One of the longest lexed still opens one.
    @Test func aLineTooLongToLexOpensNoBlock() throws {
        let longest = String(repeating: "x", count: SyntaxLexer.longestLine - 2) + " {"
        let past = "x" + longest
        #expect((longest as NSString).length == SyntaxLexer.longestLine)
        #expect(try press(.newline, longest + "|", "swift") == longest + "\n\t|")
        #expect(try press(.newline, past + "|", "swift") == past + "\n|")
        #expect(try press(.newline, "\t" + past + "|", "swift") == "\t" + past + "\n\t|")
        #expect(try press(.type("}"), longest + "\n\t|", "swift") == longest + "\n}|")
        #expect(try press(.type("}"), past + "\n\t|", "swift") == nil)
        // A selection of many short lines, longer than that in all, replaced by Return: the line it starts on is
        // measured, which opens its block as ever.
        let many = String(repeating: "abc\n", count: SyntaxLexer.longestLine / 4 + 10)
        #expect(try press(.newline, "if ok {‹" + many + "›}", "swift") == "if ok {\n\t|\n}")
        // A CR ending the line isn't counted, as the coloring doesn't count it: a CRLF line, or a last line with a
        // CR of its own.
        #expect(try press(.newline, longest + "|\r\nx", "swift") == longest + "\n\t|\r\nx")
        #expect(try press(.newline, longest + "|\r", "swift") == longest + "\n\t|\r")
        #expect(try press(.newline, past + "|\r", "swift") == past + "\n|\r")
    }

    // Return and a closer by a minified file's line of megabytes read nothing of it: a key costs about what it does
    // anywhere, where lexing the line for the block it might open took over a second at each.
    @Test func returnAndACloserByALineOfMegabytesCostLittle() throws {
        let line = String(repeating: "var a=1;/* x */", count: 150_000)
        let rules = TextEditRules(language: try #require(TextLanguage.with(id: "javascript")), indentation: nil)
        let text = (line + "\n\t") as NSString
        let (_, spent) = CPUTime.measureThread {
            _ = TextEditing.newline(
                in: text, selection: NSRange(location: (line as NSString).length, length: 0), rules: rules)
            _ = TextEditing.closer("}", in: text, selection: NSRange(location: text.length, length: 0), rules: rules)
        }
        #expect(spent < 0.3, "\(spent) s")
    }

    @Test func aCloserTypedAloneOnALineGoesALevelBack() throws {
        #expect(try press(.type("}"), "if x {\n\tfoo()\n\t|", "swift") == "if x {\n\tfoo()\n}|")
        #expect(try press(.type("]"), "[\n    1,\n    |", "json", indentation: .spaces(4)) == "[\n    1,\n]|")
        #expect(try press(.type(")"), "f(\n\t\ta,\n\t\t|", "c") == "f(\n\t\ta,\n\t)|")
        // Right after the line that opened the block, back to that line's indent.
        #expect(try press(.type("}"), "\tif x {\n\t\t|", "swift") == "\tif x {\n\t}|")
        // Already back a level (Backspace first): no further.
        #expect(try press(.type("}"), "func a() {\n\tif x {\n\t\tfoo()\n\t|", "swift") == nil)
        // Nothing above it: as typed.
        #expect(try press(.type("}"), "\t|", "swift") == nil)
        // After text on the line, or with no indent, or in prose, it is typed as it is.
        #expect(try press(.type("}"), "\tfoo|", "swift") == nil)
        #expect(try press(.type("}"), "|", "swift") == nil)
        #expect(try press(.type("}"), "\t|", "markdown") == nil)
        #expect(try press(.type("a"), "\t|", "swift") == nil)
    }

    // MARK: Tab and Shift-Tab

    @Test func tabShiftsTheLinesOfASelection() throws {
        #expect(try press(.tab, "‹a\nb›\nc", "swift") == "‹\ta\n\tb›\nc")
        #expect(try press(.tab, "x‹a\nb›", "swift", indentation: .spaces(2)) == "  x‹a\n  b›")
        // Whole lines selected, up to the next line's start: that line isn't shifted.
        #expect(try press(.tab, "‹a\n›b", "swift") == "‹\ta\n›b")
        // Empty lines stay empty.
        #expect(try press(.tab, "‹a\n\nb›", "swift") == "‹\ta\n\n\tb›")
    }

    @Test func shiftTabTakesLinesALevelOut() throws {
        #expect(try press(.backtab, "‹\ta\n\tb›", "swift") == "‹a\nb›")
        #expect(try press(.backtab, "\t\tfo|o", "swift") == "\tfo|o")
        #expect(try press(.backtab, "      fo|o", "swift", indentation: .spaces(4)) == "    fo|o")
        #expect(try press(.backtab, "  fo|o", "swift", indentation: .spaces(4)) == "fo|o")
        #expect(try press(.backtab, "‹\ta\nb›", "swift") == "‹a\nb›")
        #expect(try press(.backtab, "fo|o", "swift") == nil)
        // A caret inside the indent taken away goes to where the indent now ends.
        #expect(try press(.backtab, "\t|\tfoo", "swift") == "\t|foo")
    }

    @Test func tabOnAListItemNestsIt() throws {
        #expect(try press(.tab, "- a\n- b|", "markdown") == "- a\n\t- b|")
        #expect(try press(.tab, "- a\n- |", "markdown", indentation: .spaces(2)) == "- a\n  - |")
        #expect(try press(.backtab, "- a\n\t- b|", "markdown") == "- a\n- b|")
        // A line that isn't an item types a tab, and so does an item in a quote, whose nesting goes after the `>`.
        #expect(try press(.tab, "plain|", "markdown") == nil)
        #expect(try press(.tab, "> - two|", "markdown") == nil)
        // Lines selected with nothing in them are left.
        #expect(try press(.tab, "a\n‹\n\n›b", "swift") == nil)
    }

    @Test func tabInAFileIndentedWithSpacesTypesSpacesToTheNextStop() throws {
        #expect(try press(.tab, "|x", "swift", indentation: .spaces(4)) == "    |x")
        #expect(try press(.tab, "ab|", "swift", indentation: .spaces(4)) == "ab  |")
        #expect(try press(.tab, "|", "python") == "    |")
        #expect(try press(.tab, "|", "swift") == nil)
    }

    // MARK: Backspace

    @Test func backspaceAfterAMarkerTakesTheMarkerAway() throws {
        #expect(try press(.backspace, "- |", "markdown") == "|")
        #expect(try press(.backspace, "  - |text", "markdown") == "  |text")
        #expect(try press(.backspace, "1. |", "markdown") == "|")
        #expect(try press(.backspace, "- [ ] |", "markdown") == "|")
        #expect(try press(.backspace, "> - |", "markdown") == "> |")
        #expect(try press(.backspace, "> > |", "markdown") == "> |")
        #expect(try press(.backspace, ">>>|") == ">>|")
        #expect(try press(.backspace, "- a|", "markdown") == nil)
        #expect(try press(.backspace, "- |", "swift") == nil)
    }

    @Test func backspaceInASpacedIndentTakesALevel() throws {
        #expect(try press(.backspace, "        |x", "swift", indentation: .spaces(4)) == "    |x")
        #expect(try press(.backspace, "      |", "swift", indentation: .spaces(4)) == "    |")
        #expect(try press(.backspace, "     |", "swift", indentation: .spaces(4)) == nil)
        #expect(try press(.backspace, "  a  |", "swift", indentation: .spaces(4)) == nil)
        #expect(try press(.backspace, "\t\t|", "swift") == nil)
    }
}
