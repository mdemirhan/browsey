import AppKit
import BrowseyFoundation

/// Colors a text view's text as its language says, only the lines on screen, as layout-manager temporary attributes:
/// the text storage keeps no colors, so a large file costs only what is shown. It keeps where each line starts and the
/// lexer's state at each line's start, so an edit re-lexes from its line only until the states agree again.
///
/// An edit is taken in as the text storage tells its delegate of it (the lines and the states), and colored once the
/// view says the text changed (`didChangeText`), as it does for every edit made through it, or, for text being
/// composed by an input method, which it says nothing of until confirmed, once the viewer's text view says the
/// composed text changed (`ViewerTextView.markedTextDidChange`). Colored as the storage tells of the edit, the colors
/// would be moved by the edit a second time: the layout manager, whose temporary attributes they are, takes the edit in
/// after the delegate, moving them with the characters (a key typed in a line leaving its later tokens a character
/// late). Nor can they be put on as the layout manager takes it in: the text is still being edited then, and a
/// temporary attribute makes the layout manager make glyphs, which it refuses. Whatever would lay the text out (the
/// line numbers' gutter widening) waits for the edit's end too.
@MainActor
final class SyntaxColoring: NSObject, NSTextStorageDelegate {
    private weak var textView: NSTextView?
    private(set) var language: TextLanguage
    private var lexer: SyntaxLexer
    var theme: TextViewerTheme {
        didSet { recolorAll() }
    }
    /// Over this many UTF-16 units the text is shown without colors.
    var colorLimit = 10 * 1024 * 1024
    /// A line longer than this many UTF-16 units, a carriage return ending it not counted, is shown without colors and
    /// passes the lexer's state on as it came in (`SyntaxLexer.longestLine`).
    nonisolated static let longestColoredLine = SyntaxLexer.longestLine

    /// Where each line starts, by UTF-16 offset: the first is 0.
    private(set) var lineStarts: [Int] = [0]
    /// The lexer's state at each line's start; empty while not worked out, or for text without colors.
    private(set) var states: [LexState] = []
    private var colored = IndexSet()
    private var buffer: [UInt16] = []
    private var generation = 0
    private var lexTask: Task<Void, Never>?
    /// While the whole text is set: `textReplaced()` follows.
    var ignoresEdits = false
    /// Called when the lines or their count changed, once the edit that changed them has ended: the line numbers are
    /// drawn again.
    var onLinesChanged: () -> Void = {}
    /// What the edits the text storage told of wait to do until the view says the text changed.
    private enum AfterEdit {
        /// The lines in view that aren't colored are colored: those the edits lexed anew among them.
        case color
        /// Every line's colors taken away, and those in view colored: the text was worked out whole, as an edit
        /// crossed the color limit or came while the states were still being worked out.
        case recolor
    }
    private var afterEdit: AfterEdit?
    /// The text storage is taking an edit in, from its first change to the layout manager's part in it: nothing is
    /// colored meanwhile, as a temporary attribute set then has the layout manager make glyphs, which it refuses while
    /// the text is being edited, and lands where the characters were before the edit. AppKit's own word for it, so
    /// it holds for the whole of the edit, a scroll it makes along the way included.
    private var takingEditIn: Bool { !(textView?.textStorage?.editedMask.isEmpty ?? true) }

    init(textView: NSTextView, language: TextLanguage, theme: TextViewerTheme) {
        self.textView = textView
        self.language = language
        self.lexer = SyntaxLexer(language: language)
        self.theme = theme
        super.init()
        textView.textStorage?.delegate = self
        NotificationCenter.default.addObserver(
            self, selector: #selector(textChanged), name: NSText.didChangeNotification, object: textView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(textChanged), name: ViewerTextView.markedTextDidChange, object: textView)
        NotificationCenter.default.addObserver(
            self, selector: #selector(boundsChanged), name: NSView.boundsDidChangeNotification,
            object: textView.enclosingScrollView?.contentView)
        textView.enclosingScrollView?.contentView.postsBoundsChangedNotifications = true
    }

    isolated deinit {
        lexTask?.cancel()
    }

    var colorsOn: Bool {
        if case .plain = language.grammar { return false }
        return (textView?.textStorage?.length ?? 0) <= colorLimit
    }

    /// `lineStarts`: where the text set just now starts each line, worked out with its read (`lineStarts(ofUTF8:)`),
    /// or nil to work them out from the text.
    func setLanguage(_ language: TextLanguage, lineStarts known: [Int]? = nil) {
        self.language = language
        lexer = SyntaxLexer(language: language)
        textReplaced(lineStarts: known)
    }

    /// The whole text was set: lines and states are worked out again, the states off the main thread. `known`: where
    /// its lines start, worked out off the main thread as it was read, so a large file without colors isn't copied
    /// out of the text and gone through again here. `coloringNow` false: in the middle of an edit, the colors and the
    /// lines changed are left for the edit's end (`textChanged`), the colors only counted as gone.
    func textReplaced(lineStarts known: [Int]? = nil, coloringNow: Bool = true) {
        generation += 1
        lexTask?.cancel()
        lexTask = nil
        if coloringNow {
            // Colored whole from here: what an edit left to do is done.
            afterEdit = nil
            clearColors()
        } else {
            colored = []
        }
        guard let storage = textView?.textStorage else { return }
        let text = storage.string as NSString
        let length = text.length
        // Starts that can't be this text's (another text was set since they were worked out) are worked out anew.
        let known = known.flatMap { $0.first == 0 && $0.last.map { $0 <= length } == true ? $0 : nil }
        let colors = colorsOn
        var units: [UInt16] = []
        if known == nil || colors {
            units = [UInt16](repeating: 0, count: length)
            if length > 0 { text.getCharacters(&units, range: NSRange(location: 0, length: length)) }
        }
        lineStarts = known ?? Self.lineStarts(of: units)
        states = []
        if coloringNow { onLinesChanged() }
        guard colors else { return }
        let lexer = self.lexer
        let starts = lineStarts
        let generation = self.generation
        if length < 256 * 1024 {
            states = Self.states(units, starts: starts, lexer: lexer)
            if coloringNow { colorVisible() }
            return
        }
        lexTask = Task.detached(priority: .userInitiated) { [weak self] in
            guard let states = Self.states(units, starts: starts, lexer: lexer, checkCancellation: true) else { return }
            await MainActor.run { [weak self] in
                guard let self, self.generation == generation, !Task.isCancelled else { return }
                self.lexTask = nil
                self.states = states
                self.colorVisible()
            }
        }
    }

    nonisolated static func lineStarts(of units: [UInt16]) -> [Int] {
        var starts = [0]
        starts.reserveCapacity(units.count / 40 + 1)
        for (index, unit) in units.enumerated() where unit == 10 { starts.append(index + 1) }
        return starts
    }

    /// Where each line of `text` starts, by UTF-16 offset, as `lineStarts(of:)` gives them, worked out from its UTF-8
    /// bytes: off the main thread, as a file is read.
    nonisolated static func lineStarts(ofUTF8 text: String) -> [Int] {
        var text = text
        return text.withUTF8 { bytes in
            var starts = [0]
            starts.reserveCapacity(bytes.count / 40 + 1)
            var offset = 0
            for byte in bytes {
                // A character's first byte counts one UTF-16 unit, or two for one past U+FFFF (four bytes in UTF-8);
                // the bytes that go on a character count none.
                if byte & 0xC0 != 0x80 { offset += byte >= 0xF0 ? 2 : 1 }
                if byte == 10 { starts.append(offset) }
            }
            return starts
        }
    }

    /// Lines or UTF-16 units lexed between cooperative cancellation checks during background state computation.
    private nonisolated static let cancelCheckLines = 256
    private nonisolated static let cancelCheckUnits = 32_768

    nonisolated static func states(_ units: [UInt16], starts: [Int], lexer: SyntaxLexer) -> [LexState] {
        states(units, starts: starts, lexer: lexer, checkCancellation: false) ?? []
    }

    /// Computes the lexer state at the start of every line; returns nil if cancelled between logical lines.
    /// The final line's end state is never used by a following line and is skipped.
    nonisolated static func states(
        _ units: [UInt16], starts: [Int], lexer: SyntaxLexer, checkCancellation: Bool
    ) -> [LexState]? {
        if checkCancellation, Task.isCancelled { return nil }
        var states = [LexState]()
        states.reserveCapacity(starts.count)
        var state = LexState.normal
        var linesSinceCheck = 0
        var unitsSinceCheck = 0
        let cancelled = units.withUnsafeBufferPointer { all -> Bool in
            for (index, start) in starts.enumerated() {
                if checkCancellation, linesSinceCheck >= cancelCheckLines || unitsSinceCheck >= cancelCheckUnits {
                    if Task.isCancelled { return true }
                    linesSinceCheck = 0
                    unitsSinceCheck = 0
                }
                states.append(state)
                if index + 1 >= starts.count { break }
                var end = starts[index + 1] - 1
                if end > start && all[end - 1] == 13 { end -= 1 }
                let length = max(0, end - start)
                if length <= longestColoredLine {
                    state = lexer.endState(UnsafeBufferPointer(rebasing: all[start..<(start + length)]), from: state)
                }
                if checkCancellation {
                    linesSinceCheck += 1
                    unitsSinceCheck += length
                }
            }
            return false
        }
        return cancelled ? nil : states
    }

    /// The line `location` is on.
    func line(at location: Int) -> Int {
        var low = 0
        var high = lineStarts.count - 1
        while low < high {
            let mid = (low + high + 1) / 2
            if lineStarts[mid] <= location { low = mid } else { high = mid - 1 }
        }
        return low
    }

    /// The lexer's state at the start of the line `location` is on: normal while the states aren't worked out, or
    /// for text without colors.
    func state(at location: Int) -> LexState {
        let index = line(at: location)
        return index < states.count ? states[index] : .normal
    }

    func lineRange(_ line: Int, length: Int) -> NSRange {
        let start = lineStarts[line]
        let end = line + 1 < lineStarts.count ? lineStarts[line + 1] - 1 : length
        return NSRange(location: start, length: max(0, end - start))
    }

    // MARK: Edits

    nonisolated func textStorage(
        _ textStorage: NSTextStorage, didProcessEditing editedMask: NSTextStorageEditActions,
        range editedRange: NSRange,
        changeInLength delta: Int
    ) {
        guard editedMask.contains(.editedCharacters) else { return }
        MainActor.assumeIsolated { edited(editedRange, delta: delta) }
    }

    private func edited(_ range: NSRange, delta: Int) {
        guard let storage = textView?.textStorage else { return }
        let text = storage.string as NSString
        let length = text.length
        guard !ignoresEdits else { return }
        // Crossed the limit, the states are still being worked out, or the whole text was replaced (Revert to Saved,
        // Use Their Version, their Undo): worked out whole now, a large text's states off the main thread as a read
        // text's are, colored once the view says the text changed. Lexed line by line here, a replaced text of
        // megabytes would hold the main thread for seconds.
        if colorsOn != !states.isEmpty || (range.location == 0 && range.length == length) {
            textReplaced(coloringNow: false)
            afterEdit = .recolor
            return
        }
        let first = line(at: range.location)
        let oldEnd = range.location + range.length - delta
        // The lines the edit made: those starting in what it put in.
        // Found by the text's own search, not copied out and gone through: the range told of is the whole paragraph
        // the edit is in, which for a minified file is all of its megabytes at every key.
        var inserted: [Int] = []
        let scanEnd = min(range.location + range.length, length)
        var from = range.location
        while from < scanEnd {
            let found = text.range(of: "\n", options: .literal, range: NSRange(location: from, length: scanEnd - from))
            if found.location == NSNotFound { break }
            inserted.append(found.location + 1)
            from = found.location + 1
        }
        let insertedLines = inserted.count
        // The first line after what the edit took the place of, found by halves from the edit's line.
        var low = first + 1
        var high = lineStarts.count
        while low < high {
            let middle = (low + high) / 2
            if lineStarts[middle] > oldEnd { high = middle } else { low = middle + 1 }
        }
        let tailIndex = low
        let removedLines = tailIndex - (first + 1)
        // In place: the lines after it move by what the edit added or took away, and its own take the place of those
        // it took away. A keystroke in a file of a million lines allocates nothing.
        if delta != 0 {
            lineStarts.withUnsafeMutableBufferPointer { starts in
                for index in tailIndex..<starts.count { starts[index] += delta }
            }
        }
        lineStarts.replaceSubrange((first + 1)..<tailIndex, with: inserted)
        // Lines after the edit moved: what was colored is known colored where it now is, before the lines lexed anew
        // are taken out of it by their numbers now.
        let lineDelta = insertedLines - removedLines
        var shifted = IndexSet(colored.filter { $0 < first })
        if lineDelta == 0 {
            shifted.formUnion(IndexSet(colored.filter { $0 > first + insertedLines }))
        } else {
            for index in colored where index > first + removedLines { shifted.insert(index + lineDelta) }
        }
        colored = shifted
        if !states.isEmpty {
            states.replaceSubrange(
                (first + 1)..<min(tailIndex, states.count),
                with: repeatElement(LexState.normal, count: insertedLines))
            relex(from: first, through: first + insertedLines, text: text)
        }
        if afterEdit == nil { afterEdit = .color }
    }

    /// The view says the text changed: its edits are taken in, the layout manager's colors moved with the characters,
    /// and what the edits waited to do is done. The lines changed are told of here too, not as the storage tells of
    /// the edit: the line numbers' gutter widened then lays the text view out again, which the layout manager refuses
    /// while the text is being edited.
    @objc private func textChanged() {
        guard let after = afterEdit else { return }
        afterEdit = nil
        onLinesChanged()
        switch after {
        case .color: colorVisible()
        case .recolor: recolorAll()
        }
    }

    /// Lexes from `first`, past `last`, until a line starts in the state it had.
    private func relex(from first: Int, through last: Int, text: NSString) {
        var index = first
        let length = text.length
        while index < lineStarts.count {
            colored.remove(index)
            if index + 1 >= lineStarts.count { break }
            let range = lineRange(index, length: length)
            let end = endState(range, text: text, from: states[index])
            if index >= last && states[index + 1] == end { break }
            states[index + 1] = end
            index += 1
        }
    }

    /// Whether the line at `range` is short enough to color: its length up to `longestColoredLine`, a carriage return
    /// ending it not counted, as the states of the whole text count it.
    private static func colorsLine(_ range: NSRange, in text: NSString) -> Bool {
        range.length <= longestColoredLine
            || (range.length == longestColoredLine + 1 && text.character(at: NSMaxRange(range) - 1) == 13)
    }

    /// The lexer's state after the line at `range`: as it came in for a line too long to color.
    private func endState(_ range: NSRange, text: NSString, from state: LexState) -> LexState {
        guard Self.colorsLine(range, in: text) else { return state }
        return withLine(range, text: text) { lexer.endState($0, from: state) }
    }

    private func withLine<T>(_ range: NSRange, text: NSString, _ body: (UnsafeBufferPointer<UInt16>) -> T) -> T {
        if buffer.count < range.length { buffer = [UInt16](repeating: 0, count: max(range.length, 256)) }
        var length = range.length
        if length > 0 {
            buffer.withUnsafeMutableBufferPointer { pointer in
                text.getCharacters(pointer.baseAddress!, range: range)
            }
            if buffer[length - 1] == 13 { length -= 1 }
        }
        return buffer.withUnsafeBufferPointer { body(UnsafeBufferPointer(rebasing: $0[0..<length])) }
    }

    // MARK: Coloring what is on screen

    @objc private func boundsChanged() { colorVisible() }

    /// Every line's colors taken away and those in view colored anew; asked while an edit is being taken in, at the
    /// edit's end.
    func recolorAll() {
        if takingEditIn {
            afterEdit = .recolor
            return
        }
        clearColors()
        colorVisible()
    }

    /// Whether any of `range` has a color: its first run without one reaching its end says none does.
    private static func hasColor(_ manager: NSLayoutManager, in range: NSRange) -> Bool {
        guard range.length > 0 else { return false }
        var plain = NSRange()
        let color = manager.temporaryAttribute(
            .foregroundColor, atCharacterIndex: range.location, longestEffectiveRange: &plain, in: range)
        return color != nil || NSMaxRange(plain) < NSMaxRange(range)
    }

    private func clearColors() {
        colored = []
        guard let manager = textView?.layoutManager, let length = textView?.textStorage?.length else { return }
        manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: NSRange(location: 0, length: length))
    }

    /// Colors the lines in and around the view that aren't colored. Asked while an edit is being taken in, it waits
    /// for the view to say the text changed.
    func colorVisible() {
        if takingEditIn {
            if afterEdit == nil { afterEdit = .color }
            return
        }
        guard let textView, let manager = textView.layoutManager, let container = textView.textContainer,
            !states.isEmpty, states.count == lineStarts.count
        else { return }
        let text = textView.textStorage?.string as NSString? ?? ""
        let visible = textView.visibleRect.insetBy(dx: 0, dy: -textView.visibleRect.height / 2)
        let glyphs = manager.glyphRange(forBoundingRectWithoutAdditionalLayout: visible, in: container)
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let first = line(at: characters.location)
        let last = line(at: NSMaxRange(characters))
        guard first <= last else { return }
        var tokens: [SyntaxToken] = []
        for index in first...last where !colored.contains(index) {
            let range = lineRange(index, length: text.length)
            tokens.removeAll(keepingCapacity: true)
            // A line too long to color is shown as it is, though it may have had colors before it grew: they are taken
            // away only where it has some, as taking them from the whole of a line of megabytes has the layout manager
            // draw all of it again, at every key typed in it.
            if Self.colorsLine(range, in: text) {
                _ = withLine(range, text: text) { lexer.lex($0, from: states[index], into: &tokens) }
                manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
            } else if Self.hasColor(manager, in: range) {
                manager.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
            }
            for token in tokens {
                manager.addTemporaryAttribute(
                    .foregroundColor, value: NSColor(theme.color(for: token.kind)),
                    forCharacterRange: NSRange(location: range.location + token.location, length: token.length))
            }
            colored.insert(index)
        }
    }
}
