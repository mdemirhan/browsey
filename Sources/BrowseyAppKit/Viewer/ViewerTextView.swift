import AppKit
import BrowseyFoundation

/// The viewer's text, and Markdown's Preview, which is always in Read: the window treats it as a text field while it
/// has the keyboard, so ⌘C, ⌘V, ⌘A and ⌘Z act on the text and not on files.
final class ViewerTextView: NSTextView {
    /// Esc: Read from Edit, and from Read the viewer closes.
    var onCancel: (() -> Bool)?
    /// The keyboard came to the text or left it.
    var onFocusChange: () -> Void = {}
    /// Tab while reading: the next pane, as from a list.
    var onTab: () -> Void = {}
    /// Return while reading: Edit, as Esc in Edit is Read.
    var onEdit: () -> Void = {}
    /// The command of the app's own keys a key press is: the page keys move the text in Read and in Edit.
    var commandForKey: (NSEvent) -> ShortcutCommandID? = { _ in nil }
    /// A link clicked, its `.link` value: the viewer's to follow. Without it, the system opens the link's address.
    var onLink: ((Any) -> Void)?
    /// The text's own right-click menu with what the viewer adds below it, the file's items.
    var onMenu: ((NSMenu?) -> NSMenu?)?

    /// How Return, Tab, Shift-Tab, Backspace and a closing bracket edit the text: the file's language and indent.
    /// Nil for the plain keys (Markdown's Preview).
    var editRules: TextEditRules?
    /// The lexer's state at the start of the line a location is on, so a bracket in a string or a comment opens
    /// nothing and a list in a code block is only text.
    var lineState: (Int) -> LexState = { _ in .normal }

    /// Posted once text being composed by an input method (marked text) has changed in the text, or stopped being
    /// composed: the view posts `NSText.didChangeNotification` only once it is confirmed.
    static let markedTextDidChange = Notification.Name("ViewerTextView.markedTextDidChange")

    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        NotificationCenter.default.post(name: Self.markedTextDidChange, object: self)
    }

    override func unmarkText() {
        super.unmarkText()
        NotificationCenter.default.post(name: Self.markedTextDidChange, object: self)
    }

    // MARK: Editing keys

    /// The rules the editing keys follow now: while editing, one selection, nothing being composed.
    private var activeRules: TextEditRules? {
        guard isEditable, !hasMarkedText(), selectedRanges.count == 1 else { return nil }
        return editRules
    }

    /// Return keeps the line's indent, carries a list on (or ends it on an empty item) and opens a block a level
    /// deeper after a bracket. ⌥Return is a plain line break.
    override func insertNewline(_ sender: Any?) {
        guard let rules = activeRules else { return super.insertNewline(sender) }
        let selection = selectedRange()
        apply(
            TextEditing.newline(
                in: string as NSString, selection: selection, rules: rules, lineState: lineState(selection.location)))
    }

    /// Tab shifts the lines of a selection over several lines, or nests a list item, a level deeper; in a file
    /// indented with spaces it types spaces to the next stop. ⌥Tab types a tab.
    override func insertTab(_ sender: Any?) {
        let selection = selectedRange()
        guard let rules = activeRules else { return super.insertTab(sender) }
        let text = string as NSString
        guard
            let change = TextEditing.tab(
                in: text, selection: selection, rules: rules, lineState: lineState(selection.location))
        else {
            // Lines selected with nothing in them to shift: Tab leaves them, rather than typing a tab over them.
            if TextEditing.spansLines(text, selection) { return }
            return super.insertTab(sender)
        }
        // Lines shifted are a step of Undo of their own; spaces typed for a tab are typing.
        apply(change, ownUndo: change.range != selection || change.selection.length > 0)
    }

    /// Shift-Tab takes the lines of the selection, or the caret's line, a level out.
    override func insertBacktab(_ sender: Any?) {
        guard let rules = activeRules else { return super.insertBacktab(sender) }
        guard let change = TextEditing.backtab(in: string as NSString, selection: selectedRange(), rules: rules)
        else { return }
        apply(change, ownUndo: true)
    }

    /// Backspace just after a list's marker takes the marker away; in the indent of a file indented with spaces it
    /// takes a level of them.
    override func deleteBackward(_ sender: Any?) {
        let selection = selectedRange()
        guard let rules = activeRules,
            let change = TextEditing.deleteBackward(
                in: string as NSString, selection: selection, rules: rules, lineState: lineState(selection.location))
        else { return super.deleteBackward(sender) }
        apply(change)
    }

    /// A closing bracket typed on a line with only its indent goes a level back, under the line that opened it.
    override func insertText(_ string: Any, replacementRange: NSRange) {
        let selection = selectedRange()
        // Typed at the selection: an input method names the selection, or no range, as where it goes.
        guard replacementRange.location == NSNotFound || replacementRange == selection,
            let typed = string as? String, typed.count == 1,
            let rules = activeRules,
            let change = TextEditing.closer(
                typed, in: self.string as NSString, selection: selection, rules: rules, lineState: lineState)
        else { return super.insertText(string, replacementRange: replacementRange) }
        apply(change)
    }

    /// Makes `change` as typing is made: asked of the delegate, undoable, told of after. `ownUndo` makes it a step of
    /// its own, not part of the typing around it.
    private func apply(_ change: TextChange, ownUndo: Bool = false) {
        guard let storage = textStorage else { return }
        if ownUndo { breakUndoCoalescing() }
        guard shouldChangeText(in: change.range, replacementString: change.replacement) else { return }
        storage.replaceCharacters(
            in: change.range, with: NSAttributedString(string: change.replacement, attributes: typingAttributes))
        didChangeText()
        if ownUndo { breakUndoCoalescing() }
        setSelectedRange(change.selection)
        scrollRangeToVisible(change.selection)
    }

    /// A right-click: in Edit, Cut, Copy, Paste and Select All over the file's menu (`onMenu`); in Read, Copy alone
    /// over it where text is selected, a right-click on a word not selected selecting it first, as in any text on a
    /// Mac.
    override func menu(for event: NSEvent) -> NSMenu? {
        let own = super.menu(for: event)
        guard let onMenu else { return own }
        if isEditable { return onMenu(SelectionMenu.edit(for: self)) }
        return onMenu(selectedRange().length > 0 ? SelectionMenu.copy(for: self) : nil)
    }

    override func clicked(onLink link: Any, at charIndex: Int) {
        guard let onLink else { return super.clicked(onLink: link, at: charIndex) }
        onLink(link)
    }

    /// In Read, the keys a reader uses move the text, not an invisible caret: the arrows a line or a column, Space and
    /// Shift-Space a page, Home and End to the top and the bottom. The app's page and half-page keys move the text in
    /// Read, and the text and the caret with it in Edit.
    override func keyDown(with event: NSEvent) {
        switch commandForKey(event) {
        case .pageDown:
            page(1)
            return
        case .pageUp:
            page(-1)
            return
        case .halfPageDown:
            page(0.5)
            return
        case .halfPageUp:
            page(-0.5)
            return
        default:
            break
        }
        guard !isEditable else {
            super.keyDown(with: event)
            return
        }
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers.flatMap(\.unicodeScalars.first).map { Int($0.value) } ?? 0
        switch (key, flags) {
        case (NSUpArrowFunctionKey, []), (NSDownArrowFunctionKey, []):
            // A press glides a short way and a key held goes faster, as a PDF's arrows do; one line a repeat was slow.
            if !keyScroller.keyDown(event, horizontal: false) { scroll(lines: key == NSUpArrowFunctionKey ? -1 : 1) }
        case (NSLeftArrowFunctionKey, []): scroll(columns: -4)
        case (NSRightArrowFunctionKey, []): scroll(columns: 4)
        case (0x20, []): scroll(pages: 1)
        case (0x20, [.shift]): scroll(pages: -1)
        case (NSHomeFunctionKey, []), (NSUpArrowFunctionKey, [.command]): scrollToEdge(top: true)
        case (NSEndFunctionKey, []), (NSDownArrowFunctionKey, [.command]): scrollToEdge(top: false)
        case (0x09, []), (0x19, _), (0x09, [.shift]): onTab()
        case (0x0D, []), (0x03, []):
            caretOnScreen()
            onEdit()
        default: super.keyDown(with: event)
        }
    }

    /// A caret left off screen while reading goes to the first line shown, where editing begins.
    func caretOnScreen() {
        guard let manager = layoutManager, let container = textContainer else { return }
        let visible = visibleRect
        let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
        let shown = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let caret = selectedRange()
        if caret.location < shown.location || caret.location > NSMaxRange(shown) {
            setSelectedRange(NSRange(location: shown.location, length: 0))
        }
    }

    private var lineHeight: CGFloat {
        guard let font, let manager = layoutManager else { return 16 }
        return manager.defaultLineHeight(for: font)
    }

    func scroll(lines: CGFloat) { scrollBy(dx: 0, dy: lines * lineHeight) }

    private lazy var keyScroller = ViewerKeyScroller { [weak self] in self?.enclosingScrollView }

    /// Whether an arrow held down, or let go a moment ago, still moves the text.
    var isGliding: Bool { keyScroller.isMoving }

    /// An arrow let go: a glide eases to a stop.
    func arrowKeyUp(_ event: NSEvent) { keyScroller.keyUp(event) }

    /// A glide stops at once: another file is shown, or the text is edited.
    func stopGliding() { keyScroller.stop() }

    override func viewWillMove(toWindow newWindow: NSWindow?) {
        if newWindow == nil { keyScroller.stop() }
        super.viewWillMove(toWindow: newWindow)
    }

    func scroll(pages: CGFloat) {
        scrollBy(dx: 0, dy: distance(pages: pages))
    }

    private func distance(pages: CGFloat) -> CGFloat {
        let height = enclosingScrollView?.contentView.bounds.height ?? 400
        return pages * max(lineHeight, height - lineHeight * 2)
    }

    /// The column a caret moved a page at a time keeps, across lines shorter than it.
    private var pageColumn: CGFloat?
    private var movingByPage = false

    /// A page or part of one: in Edit the caret moves as far as the text, keeping its place on screen and its column;
    /// at the top or the bottom it goes to the first or the last line. In Read only the text moves.
    func page(_ pages: CGFloat) {
        let dy = distance(pages: pages)
        guard isEditable, let manager = layoutManager, let container = textContainer else {
            scrollBy(dx: 0, dy: dy)
            return
        }
        caretOnScreen()
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        let caret: NSPoint
        if manager.numberOfGlyphs == 0 {
            caret = .zero
        } else if location >= text.length, !manager.extraLineFragmentRect.isEmpty {
            caret = NSPoint(x: manager.extraLineFragmentRect.minX, y: manager.extraLineFragmentRect.midY)
        } else {
            let glyph = min(manager.glyphIndexForCharacter(at: location), manager.numberOfGlyphs - 1)
            let line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            let x =
                location >= text.length
                ? manager.boundingRect(forGlyphRange: NSRange(location: glyph, length: 1), in: container).maxX
                : line.minX + manager.location(forGlyphAt: glyph).x
            caret = NSPoint(x: x, y: line.midY)
        }
        let column = pageColumn ?? caret.x
        let y = caret.y + dy
        let used = manager.usedRect(for: container)
        let target: Int
        if y < used.minY {
            target = 0
        } else if y > used.maxY {
            target = text.length
        } else {
            let origin = textContainerOrigin
            target = characterIndexForInsertion(at: NSPoint(x: column + origin.x, y: y + origin.y))
        }
        scrollBy(dx: 0, dy: dy)
        movingByPage = true
        // At the start of a wrapped line: the caret is drawn there, not at the end of the line before, which may be
        // off screen and would be scrolled to.
        setSelectedRange(
            NSRange(location: min(target, text.length), length: 0), affinity: .downstream, stillSelecting: false)
        movingByPage = false
        pageColumn = column
        showCaretLine()
        scrollRangeToVisible(selectedRange())
    }

    /// The caret's line wholly on screen, the text moved as little as that takes. A page lands the caret's line where
    /// the caret's was, which can be a point past the top; the system's own scrolling would center it, a jump back.
    private func showCaretLine() {
        guard let manager = layoutManager, let clip = enclosingScrollView?.contentView else { return }
        let text = string as NSString
        let location = min(selectedRange().location, text.length)
        var line: NSRect
        if location >= text.length, !manager.extraLineFragmentRect.isEmpty {
            line = manager.extraLineFragmentRect
        } else if text.length > 0 {
            let glyph = manager.glyphIndexForCharacter(at: min(location, text.length - 1))
            line = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
        } else {
            return
        }
        line.origin.y += textContainerOrigin.y
        let shown = clip.bounds
        if line.minY < shown.minY {
            scrollBy(dx: 0, dy: line.minY - shown.minY)
        } else if line.maxY > shown.maxY {
            scrollBy(dx: 0, dy: min(line.maxY - shown.maxY, line.minY - shown.minY))
        }
    }

    /// The first character of the first line shown, even in part.
    var firstCharacterShown: Int {
        guard let manager = layoutManager, let container = textContainer, manager.numberOfGlyphs > 0 else { return 0 }
        var shown = visibleRect
        shown.origin.y -= textContainerOrigin.y
        shown.size.height = max(1, shown.height)
        let glyphs = manager.glyphRange(forBoundingRect: shown, in: container)
        return manager.characterIndexForGlyph(at: min(glyphs.location, manager.numberOfGlyphs - 1))
    }

    /// The line `location` is on at the top of what is shown; the first line with the space above it. The text is to
    /// be laid out as far as the line and a screen past it: laid out in parts, it places a line it hasn't reached by a
    /// guess.
    func scrollLineToTop(_ location: Int) {
        guard let manager = layoutManager, let clip = enclosingScrollView?.contentView else { return }
        let length = (string as NSString).length
        guard location > 0, length > 0 else {
            scrollToEdge(top: true)
            return
        }
        let line =
            location >= length && !manager.extraLineFragmentRect.isEmpty
            ? manager.extraLineFragmentRect
            : manager.lineFragmentRect(
                forGlyphAt: manager.glyphIndexForCharacter(at: min(location, length - 1)), effectiveRange: nil)
        guard line.minY > 0 else {
            scrollToEdge(top: true)
            return
        }
        scrollBy(dx: 0, dy: line.minY + textContainerOrigin.y - clip.bounds.origin.y)
    }

    func scroll(columns: CGFloat) {
        let width = (font.map { ("8" as NSString).size(withAttributes: [.font: $0]).width }) ?? 8
        scrollBy(dx: columns * width, dy: 0)
    }

    private func scrollToEdge(top: Bool) {
        scrollBy(dx: 0, dy: top ? -.greatestFiniteMagnitude / 4 : .greatestFiniteMagnitude / 4)
    }

    /// Moves what is shown within the text, its left edge kept beside the line numbers.
    private func scrollBy(dx: CGFloat, dy: CGFloat) {
        guard let scrollView = enclosingScrollView else { return }
        let clip = scrollView.contentView
        let inset = clip.contentInsets
        var origin = clip.bounds.origin
        let lowestX = -inset.left
        let lowestY = -inset.top
        origin.x = min(max(lowestX, origin.x + dx), max(lowestX, frame.width - clip.bounds.width + inset.right))
        origin.y = min(max(lowestY, origin.y + dy), max(lowestY, frame.height - clip.bounds.height + inset.bottom))
        clip.scroll(to: origin)
        scrollView.reflectScrolledClipView(clip)
    }
    var currentLineColor: NSColor = .clear {
        didSet { needsDisplay = true }
    }
    /// The theme's color of what is selected.
    var selectionColor: NSColor = .selectedTextBackgroundColor {
        didSet { showSelectionColor() }
    }
    /// The theme's color of a match found, which the match the find bar leaves selected is drawn in until the
    /// selection moves (`showFoundMatch`).
    var foundMatchColor: NSColor = .findHighlightColor {
        didSet { showSelectionColor() }
    }
    /// The match the find bar left selected, while it still is.
    private var foundMatch: NSRange?
    /// The selection the find bar moved to last, a match it found, until the selection is moved another way, the
    /// match is shown (`showFoundMatch`) or the text is another.
    private var selectedByFindBar: NSRange?

    /// The selection, if it is a match the find bar found, drawn in the theme's color of a match until it moves, so
    /// where the text was left shows; one made before, with nothing found since, keeps the color of a selection.
    func showFoundMatch() {
        let selection = selectedRange()
        foundMatch = selection.length > 0 && selection == selectedByFindBar ? selection : nil
        selectedByFindBar = nil
        showSelectionColor()
    }

    /// Another text: no match of the bar's is in it yet.
    override var string: String {
        didSet {
            selectedByFindBar = nil
            if foundMatch != nil {
                foundMatch = nil
                showSelectionColor()
            }
        }
    }

    /// Whether what moves the selection now is the find bar: it shows over this text, and the keyboard is in it or
    /// has just left it (Return in its field), not in the text.
    private var findBarMovesSelection: Bool {
        guard let scroll = enclosingScrollView, scroll.isFindBarVisible, let window else { return false }
        return window.firstResponder !== self
    }

    private func showSelectionColor() {
        selectedTextAttributes = [.backgroundColor: foundMatch == nil ? selectionColor : foundMatchColor]
        needsDisplay = true
    }

    override func cancelOperation(_ sender: Any?) {
        if onCancel?() == true { return }
        super.cancelOperation(sender)
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { onFocusChange() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { onFocusChange() }
        return resigned
    }

    override func setSelectedRanges(
        _ ranges: [NSValue], affinity: NSSelectionAffinity, stillSelecting flag: Bool
    ) {
        let before = selectedRange()
        super.setSelectedRanges(ranges, affinity: affinity, stillSelecting: flag)
        if !movingByPage { pageColumn = nil }
        // Moved while the find bar shows and the keyboard isn't in the text: the bar went to a match (the text, clicked
        // or typed in, has the keyboard; the bar opening again sets the selection there was, unmoved). Moved another
        // way, the selection is no longer the bar's, even where it comes back to the same text.
        if selectedRange() != before { selectedByFindBar = findBarMovesSelection ? selectedRange() : nil }
        if let foundMatch, selectedRange() != foundMatch {
            self.foundMatch = nil
            showSelectionColor()
        }
        needsDisplay = true
        enclosingScrollView?.verticalRulerView?.needsDisplay = true
    }

    /// The line marked as the caret's, while editing: the caret's, or that of a selection within one line. Its band
    /// is drawn under the text, and its number in the text's color.
    var markedLine: NSRange? {
        guard isEditable else { return nil }
        let text = string as NSString
        let selection = selectedRange()
        let location = min(selection.location, text.length)
        let line = text.lineRange(for: NSRange(location: location, length: 0))
        guard selection.length == 0 || NSMaxRange(selection) <= text.length && text.lineRange(for: selection) == line
        else { return nil }
        return line
    }

    /// The marked line's band, in the view, from where the text starts to the right edge: the rows of the line's
    /// own, not the empty row after a final line break, which is a line of its own.
    var markedLineBand: NSRect? {
        guard let line = markedLine, let manager = layoutManager, let container = textContainer else { return nil }
        var bounds = NSRect.null
        if line.length == 0 {
            // The empty line after a final line break, or the empty text: a line with no characters of its own.
            bounds = manager.extraLineFragmentRect
            if bounds.isEmpty, string.isEmpty {
                bounds.size.height = font?.boundingRectForFont.height ?? 16
            }
        } else {
            let glyphs = manager.glyphRange(forCharacterRange: line, actualCharacterRange: nil)
            manager.enumerateLineFragments(forGlyphRange: glyphs) { rect, _, _, _, _ in bounds = bounds.union(rect) }
        }
        guard !bounds.isNull else { return nil }
        bounds.origin.x = textContainerOrigin.x + container.lineFragmentPadding
        bounds.size.width = self.bounds.width - bounds.origin.x
        bounds.origin.y += textContainerOrigin.y
        return bounds
    }

    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard currentLineColor.alphaComponent > 0, let band = markedLineBand else { return }
        currentLineColor.setFill()
        band.intersection(rect).fill()
    }
}

/// The viewer text's scroll view. The line numbers lie over the text's clip view, which AppKit insets by their width;
/// as that width changes (the text bigger or smaller, a line count gaining a digit, Line Numbers turned on or off) it
/// changes the inset but not where the clip view is scrolled, so the text ran under the numbers or left a gap beside
/// them. The text shown at the left edge stays there instead.
final class ViewerTextScrollView: NSScrollView {
    override func tile() {
        let clip = contentView
        let shownAtLeft = clip.bounds.origin.x + clip.contentInsets.left
        super.tile()
        let inset = clip.contentInsets
        let lowest = -inset.left
        let highest = max(lowest, (documentView?.frame.width ?? 0) - clip.bounds.width + inset.right)
        let x = min(max(lowest, shownAtLeft - inset.left), highest)
        guard abs(clip.bounds.origin.x - x) > 0.5 else { return }
        clip.scroll(to: NSPoint(x: x, y: clip.bounds.origin.y))
        reflectScrolledClipView(clip)
    }
}

/// The line numbers beside the text, from the coloring's line starts.
final class LineNumberRuler: NSRulerView {
    weak var coloring: SyntaxColoring?
    var textColor: NSColor = .secondaryLabelColor
    /// The marked line's number, in the text's color: lighter than the others in a dark theme, darker in a light one.
    var markedTextColor: NSColor = .labelColor
    var backgroundColor: NSColor = .clear
    var font: NSFont = ThemeFonts.mono(11)

    init(textView: NSTextView) {
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 40
    }

    required init(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func linesChanged() {
        let count = coloring?.lineStarts.count ?? 1
        let digits = max(3, String(count).count)
        let width = ceil(("8" as NSString).size(withAttributes: [.font: font]).width * CGFloat(digits)) + 20
        if abs(ruleThickness - width) > 0.5 {
            ruleThickness = width
            scrollView?.tile()
        }
        needsDisplay = true
    }

    /// The index of the marked line's number: the line the caret is on as the numbers count lines, at line breaks
    /// alone, where the text's own lines also end at a lone carriage return or a line separator.
    var markedLineIndex: Int? {
        guard let coloring, let line = (clientView as? ViewerTextView)?.markedLine else { return nil }
        return coloring.line(at: line.location)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        backgroundColor.setFill()
        bounds.fill()
        guard let textView = clientView as? NSTextView, let manager = textView.layoutManager,
            let container = textView.textContainer, let coloring
        else { return }
        let text = textView.string as NSString
        let visible = textView.visibleRect
        let glyphs = manager.glyphRange(forBoundingRect: visible, in: container)
        let characters = manager.characterRange(forGlyphRange: glyphs, actualGlyphRange: nil)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: textColor]
        var markedAttributes = attributes
        markedAttributes[.foregroundColor] = markedTextColor
        let marked = markedLineIndex
        let offset = convert(NSPoint.zero, from: textView).y + textView.textContainerOrigin.y
        let length = text.length
        var line = coloring.line(at: characters.location)
        while line < coloring.lineStarts.count {
            let start = coloring.lineStarts[line]
            if start > NSMaxRange(characters) && start > characters.location { break }
            let glyph: Int
            var lineRect: NSRect
            if start >= length {
                // The empty last line after a final line break.
                guard start == length, length > 0 else { break }
                lineRect = manager.extraLineFragmentRect
                guard !lineRect.isEmpty else { break }
            } else {
                glyph = manager.glyphIndexForCharacter(at: start)
                lineRect = manager.lineFragmentRect(forGlyphAt: glyph, effectiveRange: nil)
            }
            let label = "\(line + 1)" as NSString
            let drawn = line == marked ? markedAttributes : attributes
            let size = label.size(withAttributes: drawn)
            let y = lineRect.minY + offset + (lineRect.height - size.height) / 2
            label.draw(at: NSPoint(x: ruleThickness - size.width - 10, y: y), withAttributes: drawn)
            line += 1
        }
    }
}
