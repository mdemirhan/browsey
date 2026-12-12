import Foundation

/// What an editing key does to a text: the range it replaces, what it puts there, and the selection after.
public struct TextChange: Equatable, Sendable {
    public var range: NSRange
    public var replacement: String
    public var selection: NSRange

    public init(_ range: NSRange, _ replacement: String, selection: NSRange) {
        self.range = range
        self.replacement = replacement
        self.selection = selection
    }
}

/// How Return, Tab, Backspace and a closing bracket behave in a language: an indent kept from the line before, a list
/// carried on, a level deeper after an opening bracket.
public struct TextEditRules: Sendable {
    public let language: TextLanguage
    /// One level of indent: the file's own, else the language's usual one.
    public let indentation: Indentation

    public init(language: TextLanguage, indentation: Indentation?) {
        self.language = language
        // A tab in a TSV parts its fields: Tab types one, whatever the rows start with.
        self.indentation = language.id == "csv" ? .tabs : indentation ?? Self.usualIndentation(of: language)
    }

    /// YAML can't be indented with tabs, and Python is indented with four spaces by its own guide; every other text
    /// keeps the tab Tab has always typed.
    static func usualIndentation(of language: TextLanguage) -> Indentation {
        switch language.id {
        case "yaml": .spaces(2)
        case "python": .spaces(4)
        default: .tabs
        }
    }

    /// Prose and lists: a list goes on to the next line, and Tab on a list item nests it.
    public var continuesLists: Bool {
        if case .prose = language.editing { return true }
        return false
    }

    /// Code: a line after an opening bracket is a level deeper, and a closing bracket typed alone on a line goes a
    /// level back.
    public var indentsAfterOpeners: Bool { language.editing == .code }

    /// A line ending in `:` opens a block: Python's `if x:`, YAML's `key:`.
    var colonOpens: Bool { language.id == "python" || language.id == "yaml" }

    /// Whether `>` quotes go on to the next line, as in Markdown and in mail.
    var continuesQuotes: Bool { language.editing == .prose(quotes: true) }

    /// The columns a tab stands for, for spaces to line up with: the file's own width, else four.
    var width: Int {
        if case .spaces(let width) = indentation { return max(1, width) }
        return 4
    }

    /// One level of indent as it is typed.
    var unit: String {
        switch indentation {
        case .tabs: "\t"
        case .spaces(let width): String(repeating: " ", count: max(1, width))
        }
    }
}

/// The edits Return, Tab, Shift-Tab, Backspace and a closing bracket make, worked out from the text and the
/// selection. Each returns nil where the key does what it always does.
public enum TextEditing {
    private static let space: UInt16 = 0x20
    private static let tab: UInt16 = 0x09
    private static let newline: UInt16 = 0x0A

    // MARK: Return

    /// Return: a new line at the indent of the line before the caret; in a list the next item, or, on an item with
    /// nothing in it, the end of the list (or a level out, where the item is nested); after an opening bracket a level
    /// deeper, the closing bracket after the caret on a line of its own. A line left with only its indent is left
    /// empty. `lineState` is the lexer's state at the start of the caret's line.
    public static func newline(
        in text: NSString, selection: NSRange, rules: TextEditRules, lineState: LexState = .normal
    ) -> TextChange {
        let lineStart = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let before = text.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        let afterRange = rest(of: text, from: NSMaxRange(selection))
        let after = text.substring(with: afterRange)
        let indent = String(before.prefix { $0 == " " || $0 == "\t" })
        func plain(_ inserted: String, caretAfter: Int? = nil) -> TextChange {
            let caret = selection.location + (caretAfter ?? (inserted as NSString).length)
            return TextChange(selection, inserted, selection: NSRange(location: caret, length: 0))
        }

        if listsApply(text, lineStart: lineStart, rules: rules, lineState: lineState),
            let item = ListItem(before as NSString, rules: rules)
        {
            let empty =
                item.content.allSatisfy { $0 == " " || $0 == "\t" }
                && after.allSatisfy { $0 == " " || $0 == "\t" }
            if empty, selection.length == 0 {
                return endItem(item, in: text, lineStart: lineStart, lineEnd: NSMaxRange(afterRange), rules: rules)
            }
            return plain("\n" + item.next)
        }

        // A line too long to lex (`SyntaxLexer.longestLine`) opens nothing: Return keeps its indent. The caret's line
        // is measured, the one a selection starts on, however many lines the selection takes.
        let lexable = lexedLength(of: text, lineStart: lineStart) <= SyntaxLexer.longestLine
        if rules.indentsAfterOpeners, lexable, let opener = lastOpener(before, rules: rules, lineState: lineState) {
            let deeper = indent + rules.unit
            let trimmed = after.drop { $0 == " " || $0 == "\t" }
            if let first = trimmed.first, first == closer(of: opener) {
                // `{|}` opens on a line of its own between the two, the closer back at the opener's indent.
                let leading = (after as NSString).length - (String(trimmed) as NSString).length
                let range = NSRange(location: selection.location, length: selection.length + leading)
                let inserted = "\n" + deeper + "\n" + indent
                let caret = selection.location + 1 + (deeper as NSString).length
                return TextChange(range, inserted, selection: NSRange(location: caret, length: 0))
            }
            return plain("\n" + deeper)
        }

        // Return on a line of only its indent leaves it empty, as code editors do, not with spaces at its end.
        let lineEnd = NSMaxRange(afterRange)
        if selection.length == 0, !indent.isEmpty, indent == before, after.allSatisfy({ $0 == " " || $0 == "\t" }) {
            let inserted = "\n" + indent
            return TextChange(
                NSRange(location: lineStart, length: lineEnd - lineStart), inserted,
                selection: NSRange(location: lineStart + (inserted as NSString).length, length: 0))
        }
        return plain("\n" + indent)
    }

    /// An item with nothing in it: a nested one a level out, the marker kept; else the marker taken away, so the
    /// list ends where the caret is.
    private static func endItem(
        _ item: ListItem, in text: NSString, lineStart: Int, lineEnd: Int, rules: TextEditRules
    ) -> TextChange {
        if item.marker != nil, let shorter = outdented(item.markerIndent, rules: rules) {
            let range = NSRange(
                location: lineStart + item.markerIndentStart, length: (item.markerIndent as NSString).length)
            let caret = lineEnd - range.length + (shorter as NSString).length
            return TextChange(range, shorter, selection: NSRange(location: caret, length: 0))
        }
        let kept = item.withoutLast
        let range = NSRange(location: lineStart, length: lineEnd - lineStart)
        return TextChange(range, kept, selection: NSRange(location: lineStart + (kept as NSString).length, length: 0))
    }

    // MARK: Tab and Shift-Tab

    /// Tab: the lines of a selection over several lines a level deeper; a list item nested a level deeper; else, in
    /// a file indented with spaces, spaces to the next stop. Nil types a tab, as always.
    public static func tab(in text: NSString, selection: NSRange, rules: TextEditRules, lineState: LexState = .normal)
        -> TextChange?
    {
        if spansLines(text, selection) { return shift(text, selection: selection, rules: rules, deeper: true) }
        let line = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let before = text.substring(with: NSRange(location: line.location, length: selection.location - line.location))
        // A quoted item isn't nested: its indent goes after the quote, which a line's shift can't reach.
        if listsApply(text, lineStart: line.location, rules: rules, lineState: lineState),
            let item = ListItem(text.substring(with: rest(of: text, from: line.location)) as NSString, rules: rules),
            item.marker != nil, item.lead.isEmpty
        {
            return shift(text, selection: selection, rules: rules, deeper: true)
        }
        guard case .spaces = rules.indentation else { return nil }
        let column = columns(before, rules: rules)
        let count = rules.width - column % rules.width
        let spaces = String(repeating: " ", count: count)
        return TextChange(selection, spaces, selection: NSRange(location: selection.location + count, length: 0))
    }

    /// Shift-Tab: the lines of the selection, or the caret's line, a level out. Nil where none of them is indented.
    public static func backtab(in text: NSString, selection: NSRange, rules: TextEditRules) -> TextChange? {
        shift(text, selection: selection, rules: rules, deeper: false)
    }

    /// Every line the selection is on a level deeper or a level out, as one change over those lines. Empty lines
    /// stay empty. The selection stays on the same characters.
    static func shift(_ text: NSString, selection: NSRange, rules: TextEditRules, deeper: Bool) -> TextChange? {
        let lines = linesRange(text, selection)
        var edits: [(location: Int, removed: Int, inserted: Int)] = []
        var replacement = ""
        var location = lines.location
        while location < NSMaxRange(lines) {
            let line = text.lineRange(for: NSRange(location: location, length: 0))
            let content = rest(of: text, from: line.location)
            var body = text.substring(with: line)
            if deeper {
                if content.length > 0 {
                    body = rules.unit + body
                    edits.append((line.location, 0, (rules.unit as NSString).length))
                }
            } else {
                let indent = String(body.prefix { $0 == " " || $0 == "\t" })
                if let shorter = outdented(indent, rules: rules) {
                    let removed = (indent as NSString).length - (shorter as NSString).length
                    body = shorter + String(body.dropFirst(indent.count))
                    edits.append((line.location + (shorter as NSString).length, removed, 0))
                }
            }
            replacement += body
            location = NSMaxRange(line)
        }
        guard !edits.isEmpty else { return nil }
        func moved(_ position: Int) -> Int {
            var shift = 0
            for edit in edits {
                if position == edit.location, edit.removed == 0 {
                    // An indent put in at a line's start: a selection starting there takes it in, a caret goes after.
                    if !(selection.length > 0 && position == selection.location) { shift += edit.inserted }
                } else if position >= edit.location + edit.removed {
                    shift += edit.inserted - edit.removed
                } else if position > edit.location {
                    shift += edit.location - position
                }
            }
            return position + shift
        }
        let start = moved(selection.location)
        let end = selection.length == 0 ? start : moved(NSMaxRange(selection))
        return TextChange(lines, replacement, selection: NSRange(location: start, length: max(0, end - start)))
    }

    /// `indent` a level shorter: a tab taken off its end, or the spaces back to the stop before. Nil where it's empty.
    static func outdented(_ indent: String, rules: TextEditRules) -> String? {
        guard let last = indent.last else { return nil }
        if last == "\t" { return String(indent.dropLast()) }
        let spaces = indent.reversed().prefix { $0 == " " }.count
        let column = columns(indent, rules: rules)
        let off = min(spaces, column % rules.width == 0 ? rules.width : column % rules.width)
        return String(indent.dropLast(off))
    }

    // MARK: Backspace

    /// Backspace: right after a list's marker, the marker goes and the item's text stays; in the indent of a file
    /// indented with spaces, the spaces back to the stop before. Nil deletes a character, as always.
    public static func deleteBackward(
        in text: NSString, selection: NSRange, rules: TextEditRules, lineState: LexState = .normal
    ) -> TextChange? {
        guard selection.length == 0, selection.location > 0 else { return nil }
        let lineStart = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
        let before = text.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        guard !before.isEmpty else { return nil }
        if listsApply(text, lineStart: lineStart, rules: rules, lineState: lineState),
            let item = ListItem(before as NSString, rules: rules), item.content.isEmpty
        {
            let kept = item.withoutLast
            let range = NSRange(location: lineStart, length: (before as NSString).length)
            return TextChange(
                range, kept, selection: NSRange(location: lineStart + (kept as NSString).length, length: 0))
        }
        guard case .spaces = rules.indentation, before.allSatisfy({ $0 == " " }), before.count > 1 else { return nil }
        let count = before.count % rules.width == 0 ? rules.width : before.count % rules.width
        guard count > 1 else { return nil }
        let range = NSRange(location: selection.location - count, length: count)
        return TextChange(range, "", selection: NSRange(location: range.location, length: 0))
    }

    // MARK: A closing bracket

    /// A closing bracket typed where the line has only its indent before the caret: the indent of the line above if
    /// that line opened a block, else a level less than that line's, so the bracket lines up with the line that opened
    /// it; never further right than it is. Nil types it as it is. `lineState` gives the lexer's state at the start of
    /// the line a location is on.
    public static func closer(
        _ typed: String, in text: NSString, selection: NSRange, rules: TextEditRules,
        lineState: (Int) -> LexState = { _ in .normal }
    ) -> TextChange? {
        guard rules.indentsAfterOpeners, typed == "}" || typed == "]" || typed == ")", selection.length == 0
        else { return nil }
        let lineStart = text.lineRange(for: NSRange(location: selection.location, length: 0)).location
        guard lineState(lineStart).mode == .normal else { return nil }
        let before = text.substring(with: NSRange(location: lineStart, length: selection.location - lineStart))
        guard !before.isEmpty, before.allSatisfy({ $0 == " " || $0 == "\t" }) else { return nil }
        // The line above with something on it.
        var above = lineStart
        var previous: NSRange?
        while above > 0 {
            let line = text.lineRange(for: NSRange(location: above - 1, length: 0))
            let content = rest(of: text, from: line.location)
            if text.rangeOfCharacter(from: Self.notBlank, options: [], range: content).location != NSNotFound {
                previous = content
                break
            }
            above = line.location
        }
        // One too long to lex (`SyntaxLexer.longestLine`) isn't read for the block it opens: the bracket is typed as is.
        guard let previous, lexedLength(of: text, lineStart: previous.location) <= SyntaxLexer.longestLine else {
            return nil
        }
        let previousText = text.substring(with: previous)
        let previousIndent = String(previousText.prefix { $0 == " " || $0 == "\t" })
        let opens = lastOpener(previousText, rules: rules, lineState: lineState(previous.location)) != nil
        guard let target = opens ? previousIndent : outdented(previousIndent, rules: rules),
            columns(target, rules: rules) < columns(before, rules: rules)
        else { return nil }
        let range = NSRange(location: lineStart, length: (before as NSString).length)
        let inserted = target + typed
        return TextChange(
            range, inserted, selection: NSRange(location: lineStart + (inserted as NSString).length, length: 0))
    }

    // MARK: Lines

    /// Anything but a space or a tab.
    private static let notBlank = CharacterSet(charactersIn: " \t").inverted

    /// How much of the line from `lineStart` the lexer reads: its line break left out, and a CR ending it (a last line
    /// ending in one, or a line of a file broken by CRs alone), as the coloring counts a line for
    /// `SyntaxLexer.longestLine`.
    static func lexedLength(of text: NSString, lineStart: Int) -> Int {
        let line = rest(of: text, from: lineStart)
        guard line.length > 0, text.character(at: NSMaxRange(line) - 1) == 0x0D else { return line.length }
        return line.length - 1
    }

    /// From `location` to the end of its line, the line break left out.
    static func rest(of text: NSString, from location: Int) -> NSRange {
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        var end = NSMaxRange(line)
        if end > location, text.character(at: end - 1) == newline {
            end -= 1
            // A CRLF line in a file of LF lines keeps its CR.
            if end > location, text.character(at: end - 1) == 0x0D { end -= 1 }
        }
        return NSRange(location: location, length: max(0, end - location))
    }

    /// Whether the selection has a line break in it: Tab then shifts its lines, whole lines selected included.
    public static func spansLines(_ text: NSString, _ selection: NSRange) -> Bool {
        guard selection.length > 0 else { return false }
        return text.rangeOfCharacter(from: CharacterSet(charactersIn: "\n"), options: [], range: selection).location
            != NSNotFound
    }

    /// The whole lines the selection is on: one ending just after a line break leaves out the line after it.
    static func linesRange(_ text: NSString, _ selection: NSRange) -> NSRange {
        var last = NSMaxRange(selection)
        if selection.length > 0, last > selection.location, text.character(at: last - 1) == newline { last -= 1 }
        let first = text.lineRange(for: NSRange(location: selection.location, length: 0))
        let end = text.lineRange(for: NSRange(location: max(selection.location, last), length: 0))
        return NSRange(location: first.location, length: NSMaxRange(end) - first.location)
    }

    /// The column `prefix` ends at, a tab going on to the next stop.
    static func columns(_ prefix: String, rules: TextEditRules) -> Int {
        var column = 0
        for character in prefix {
            column = character == "\t" ? (column / rules.width + 1) * rules.width : column + 1
        }
        return column
    }

    /// Whether the line at `lineStart` can be a list item: lists go on in its format, and it isn't inside a fenced
    /// code block, a literal block or a comment. A line that starts in one and ends out of it (the line that ends a
    /// reStructuredText block by its indent, a fence's closing line) is out of it.
    static func listsApply(_ text: NSString, lineStart: Int, rules: TextEditRules, lineState: LexState) -> Bool {
        guard rules.continuesLists else { return false }
        guard inBlock(lineState) else { return true }
        // A line too long to lex (`SyntaxLexer.longestLine`) ends in the block it started in, as its colors have it.
        let line = rest(of: text, from: lineStart)
        guard lexedLength(of: text, lineStart: lineStart) <= SyntaxLexer.longestLine else { return false }
        let units = Array(text.substring(with: line).utf16)
        let lexer = SyntaxLexer(language: rules.language)
        return !inBlock(units.withUnsafeBufferPointer { lexer.endState($0, from: lineState) })
    }

    static func inBlock(_ state: LexState) -> Bool {
        switch state.mode {
        case .fence, .block, .blockScalar, .blockComment, .string, .markupComment: true
        default: false
        }
    }

    // MARK: Openers

    /// The opening bracket (or Python's and YAML's `:`) that ends what is before the caret, past any comment after
    /// it, where it isn't in a string or a comment itself.
    static func lastOpener(_ before: String, rules: TextEditRules, lineState: LexState) -> Character? {
        let units = Array(before.utf16)
        var tokens: [SyntaxToken] = []
        let lexer = SyntaxLexer(language: rules.language)
        let end = units.withUnsafeBufferPointer { lexer.lex($0, from: lineState, into: &tokens) }
        // Still inside a string or a comment the line opened: no block opens.
        guard end.mode == .normal || end.mode == .embedded else { return nil }
        // Each unit's kind, so a long line's walk back costs its length.
        var kinds = [SyntaxKind?](repeating: nil, count: units.count)
        for token in tokens {
            let start = max(0, token.location)
            let end = min(units.count, token.location + token.length)
            if start < end { for offset in start..<end { kinds[offset] = token.kind } }
        }
        func kind(at offset: Int) -> SyntaxKind? { kinds[offset] }
        var index = units.count - 1
        while index >= 0 {
            let unit = units[index]
            if unit == space || unit == tab || kind(at: index) == .comment {
                index -= 1
                continue
            }
            if kind(at: index) == .string { return nil }
            switch unit {
            case 0x7B: return "{"
            case 0x5B: return "["
            case 0x28: return "("
            case 0x3A where rules.colonOpens: return ":"
            default: return nil
            }
        }
        return nil
    }

    static func closer(of opener: Character) -> Character? {
        switch opener {
        case "{": "}"
        case "[": "]"
        case "(": ")"
        default: nil
        }
    }
}

/// The start of a line that is a list item or a quote: its indent, a `>` quote (Markdown, mail), the indent inside
/// the quote, the marker (`-`, `*`, `+`, `•`, `1.`, `1)`, AsciiDoc's `**` and `.`) with the spaces after it, and a
/// task's box. Read from the line's start up to the caret.
struct ListItem {
    /// Everything before the marker's own indent: the line's indent and the quote.
    var lead: String
    /// The spaces just before the marker, where it is nested.
    var markerIndent: String
    /// Where `markerIndent` starts in the line, in UTF-16 units.
    var markerIndentStart: Int
    /// The marker and the spaces after it, `1. `, `- `; nil for a quote alone.
    var marker: String?
    /// A task's box with its space, `[ ] `.
    var box: String?
    /// What follows, up to the caret.
    var content: String

    init?(_ line: NSString, rules: TextEditRules) {
        let units = Array((line as String).utf16)
        var index = 0
        func skipSpaces() {
            while index < units.count, units[index] == 0x20 || units[index] == 0x09 { index += 1 }
        }
        func string(_ from: Int, _ to: Int) -> String {
            line.substring(with: NSRange(location: from, length: to - from))
        }
        skipSpaces()
        let lineIndentEnd = index
        // A quote: one `>` or more, each with the spaces after it.
        var quoteEnd = lineIndentEnd
        if rules.continuesQuotes {
            while index < units.count, units[index] == 0x3E {
                index += 1
                skipSpaces()
                quoteEnd = index
            }
        }
        let quoted = quoteEnd > lineIndentEnd
        if quoted {
            // The spaces after the last `>` are the quote's own, and nesting inside a quote isn't shifted.
            markerIndentStart = quoteEnd
        } else {
            markerIndentStart = 0
            index = lineIndentEnd
        }
        let markerStart = index
        var markerEnd: Int?
        if index < units.count {
            let unit = units[index]
            let asciiDoc: Bool = {
                if case .asciiDoc = rules.language.grammar { return true }
                return false
            }()
            if unit == 0x2D || unit == 0x2B || unit == 0x2022 {  // - + •
                markerEnd = index + 1
            } else if unit == 0x2A {  // *
                var end = index + 1
                if asciiDoc { while end < units.count, units[end] == 0x2A { end += 1 } }
                // An Org heading is a `*` at the line's start; its list items are indented.
                let orgHeading: Bool = {
                    if case .org = rules.language.grammar { return markerStart == 0 }
                    return false
                }()
                if !orgHeading { markerEnd = end }
            } else if unit == 0x2E, asciiDoc {  // AsciiDoc's `.`, `..`
                var end = index + 1
                while end < units.count, units[end] == 0x2E { end += 1 }
                markerEnd = end
            } else if (0x30...0x39).contains(unit) {
                var end = index
                while end < units.count, end - index < 9, (0x30...0x39).contains(units[end]) { end += 1 }
                if end < units.count, units[end] == 0x2E || units[end] == 0x29 { markerEnd = end + 1 }
            }
        }
        // A Markdown rule (`* * *`, `- - -`) is no list: in a quote it is the quote's text, which goes on.
        if markerEnd != nil, case .markdown = rules.language.grammar, Self.isRule(line.substring(from: markerStart)) {
            markerEnd = nil
        }
        // The marker counts only with a space or a tab after it: `-x`, `*bold*` and `1.5` are text.
        if let end = markerEnd, end < units.count, units[end] == 0x20 || units[end] == 0x09 {
            index = end
            skipSpaces()
            self.marker = string(markerStart, index)
            if quoted {
                markerIndent = ""
                lead = string(0, markerStart)
            } else {
                markerIndent = string(0, markerStart)
                lead = ""
            }
        } else if quoted {
            index = quoteEnd
            marker = nil
            markerIndent = ""
            lead = string(0, quoteEnd)
        } else {
            return nil
        }
        // A task's box: `[ ]`, `[x]`, `[X]`, with a space after it.
        if marker != nil, index + 2 < units.count, units[index] == 0x5B, units[index + 2] == 0x5D,
            [0x20, 0x78, 0x58].contains(units[index + 1]), index + 3 == units.count || units[index + 3] == 0x20
        {
            let end = min(units.count, index + 4)
            box = string(index, end)
            index = end
        } else {
            box = nil
        }
        content = string(index, units.count)
    }

    /// What the next item's line starts with: the same indent, quote and marker, a number one more, an empty box.
    var next: String {
        var next = lead + markerIndent
        if let marker {
            let digits = marker.prefix { $0.isASCII && $0.isNumber }
            if !digits.isEmpty, let number = Int(digits) {
                // `01.` goes on as `02.`, its zeros kept.
                var following = String(number + 1)
                if digits.first == "0" {
                    following = String(repeating: "0", count: max(0, digits.count - following.count)) + following
                }
                next += following + marker.dropFirst(digits.count)
            } else {
                next += marker
            }
        }
        if box != nil { next += "[ ] " }
        return next
    }

    /// The line's start with its innermost part taken away: the marker (with its box), else the last `>` of the
    /// quote with the spaces after it, so `> > ` becomes `> `.
    var withoutLast: String {
        if marker != nil { return lead + markerIndent }
        guard let last = lead.lastIndex(of: ">") else { return lead }
        return String(lead[..<last])
    }

    /// A thematic break: three or more of one of `-`, `*`, `_`, with spaces between.
    static func isRule(_ text: String) -> Bool {
        let marks = text.filter { $0 != " " && $0 != "\t" }
        guard marks.count >= 3, let first = marks.first, "-*_".contains(first) else { return false }
        return marks.allSatisfy { $0 == first }
    }
}
