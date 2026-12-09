// The name under an icon or a two-line filmstrip caption: wrapped on two lines, line 2 shortened in the middle like
// Finder does, measured with TextKit and Core Text in the label's font and width.
import AppKit
import BrowseyFoundation

/// The text of two-line names (Icons view and two-line Viewer filmstrip captions): line 1 wraps naturally and stays
/// fixed, and the remainder is shortened in the middle via `TextShortening` when it does not fit on line 2.
@MainActor
enum IconLabelText {
    /// Exact UTF-16 split offsets in the original name when line 2 was shortened in the middle.
    struct Split: Equatable {
        var headUTF16: Int
        var tailUTF16: Int
    }

    /// The explicit lines fitted for a name (at most two), plus the exact UTF-16 split offsets when shortened.
    struct Fitted: Equatable {
        var lines: [String]
        var split: Split?

        /// Lines concatenated without inserting a break (matches the original string when unshortened, and aligns with
        /// `NameHighlight.mapToSplit` UTF-16 offsets across `lines`).
        var joinedText: String { lines.joined() }

        /// Lines joined with an explicit newline between line 1 and line 2 so multi-line drawing (`FilmstripView`)
        /// preserves the exact line break without pulling the ellipsis from line 2 onto line 1.
        var multilineText: String {
            guard lines.count >= 2 else { return lines.first ?? "" }
            let first = lines[0]
            return first.last?.isNewline == true ? first + lines[1] : first + "\n" + lines[1]
        }

        /// Maps search `marks` (from the full name) onto `lines` using exact split offsets when shortened.
        func mapMarks(_ marks: [HighlightRange]) -> [HighlightRange] {
            guard !marks.isEmpty else { return [] }
            guard let split else { return marks }
            return NameHighlight.mapToSplit(headLength: split.headUTF16, tailStart: split.tailUTF16, marks: marks)
        }
    }

    /// Byte-exact cache key for two-line fitting (`StoredName` distinguishes NFC and NFD spellings).
    struct FitKey: Hashable {
        var fontSize: Double
        var textWidth: Double
        var firstLineIndent: Double
        var name: StoredName
    }

    /// Byte-exact cache key for single-line width measurements.
    struct WidthKey: Hashable {
        var fontSize: Double
        var name: StoredName
    }

    /// The label's font: the system font at `layout.labelFontSize`.
    static func font(_ layout: IconGridLayout) -> NSFont {
        ThemeFonts.sans(layout.labelFontSize)
    }

    /// A wrapping engine per font size, kept: making one for each name would be slow.
    @MainActor
    private final class Wrapper {
        let storage = NSTextStorage()
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        let font: NSFont

        init(fontSize: Double) {
            font = ThemeFonts.sans(fontSize)
            container.lineFragmentPadding = 0
            container.lineBreakMode = .byWordWrapping
            manager.addTextContainer(container)
            storage.addLayoutManager(manager)
        }

        /// The ranges (UTF-16) of the lines the text wraps into at `width`.
        func lines(_ text: String, width: Double, firstLineIndent: CGFloat = 0) -> [NSRange] {
            container.size = NSSize(width: max(1, width), height: CGFloat.greatestFiniteMagnitude)
            let paragraph = NSMutableParagraphStyle()
            paragraph.firstLineHeadIndent = firstLineIndent
            storage.setAttributedString(
                NSAttributedString(string: text, attributes: [.font: font, .paragraphStyle: paragraph]))
            manager.ensureLayout(for: container)
            var ranges: [NSRange] = []
            let glyphs = manager.glyphRange(for: container)
            manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, range, _ in
                ranges.append(self.manager.characterRange(forGlyphRange: range, actualGlyphRange: nil))
            }
            return ranges
        }
    }

    private static var wrappers: [Double: Wrapper] = [:]

    private static func wrapper(fontSize: Double) -> Wrapper {
        if let made = wrappers[fontSize] { return made }
        let made = Wrapper(fontSize: fontSize)
        wrappers[fontSize] = made
        return made
    }

    /// The names fitted (with their explicit lines and split offsets) and their single-line widths, keyed by byte-exact
    /// `StoredName` so NFC and NFD encodings never collide. Each keeps `IconLabel.fittedLabelCacheMax`, more than a
    /// folder of ten thousand items needs, the least recently used let go first; half go when macOS is short of memory.
    @MainActor
    final class Remembered {
        var fitted = LRUCache<FitKey, Fitted>(capacity: IconLabel.fittedLabelCacheMax)
        var widths = LRUCache<WidthKey, Double>(capacity: IconLabel.fittedLabelCacheMax)

        /// Gives back the oldest half of the names whatever the level, as they are small.
        init(pressure: MemoryPressure = .shared) {
            pressure.subscribe(self) { [weak self] _ in self?.keepNewestHalf() }
        }

        private func keepNewestHalf() {
            fitted.keepNewest(fitted.count / 2)
            widths.keepNewest(widths.count / 2)
        }

        func forget() {
            fitted.removeAll()
            widths.removeAll()
        }
    }

    private static let remembered = Remembered()

    /// Lets go of every name remembered: for tests, which start from none.
    static func forgetNames() {
        remembered.forget()
    }

    /// The width `text` takes on one line.
    static func width(_ text: String, layout: IconGridLayout) -> Double {
        let key = WidthKey(fontSize: layout.labelFontSize, name: StoredName(text))
        if let cached = remembered.widths.read(key) { return cached }
        let result = TextShortening.width(text, font: wrapper(fontSize: layout.labelFontSize).font)
        remembered.widths.write(result, for: key)
        return result
    }

    /// Fits `name` into at most two explicit lines for Icons view, keeping line 1 intact and middle-shortening the
    /// remainder onto line 2 when needed.
    static func fitLines(name: String, layout: IconGridLayout, firstLineIndent: CGFloat = 0) -> Fitted {
        fitLines(
            name: name, fontSize: layout.labelFontSize, textWidth: layout.labelTextWidth,
            firstLineIndent: firstLineIndent)
    }

    /// Fits `name` into at most two explicit lines for any sans font size and width (shared by Icons view and two-line
    /// Filmstrip captions).
    static func fitLines(name: String, fontSize: Double, textWidth: Double, firstLineIndent: CGFloat = 0) -> Fitted {
        let key = FitKey(
            fontSize: fontSize, textWidth: textWidth, firstLineIndent: Double(firstLineIndent), name: StoredName(name))
        if let cached = remembered.fitted.read(key) { return cached }
        let result = fitLinesNow(
            name: name, fontSize: fontSize, textWidth: textWidth, firstLineIndent: firstLineIndent)
        remembered.fitted.write(result, for: key)
        return result
    }

    /// Convenience returning the joined text of `fitLines`.
    static func fit(name: String, layout: IconGridLayout, firstLineIndent: CGFloat = 0) -> String {
        fitLines(name: name, layout: layout, firstLineIndent: firstLineIndent).joinedText
    }

    private static func fitLinesNow(
        name: String, fontSize: Double, textWidth: Double, firstLineIndent: CGFloat
    ) -> Fitted {
        let engine = wrapper(fontSize: fontSize)
        let wrapped = engine.lines(name, width: textWidth, firstLineIndent: firstLineIndent)
        let string = name as NSString
        if wrapped.count <= IconLabel.lineCount {
            return Fitted(lines: wrapped.map { string.substring(with: $0) }, split: nil)
        }
        let firstLength = wrapped[0].location + wrapped[0].length
        let firstLine = string.substring(to: firstLength)
        // Flatten any embedded line breaks in the remainder 1-for-1 in UTF-16 units so line 2 cannot break into a
        // third line and all UTF-16 highlight offsets stay aligned.
        let remainder = ShortenedName.singleLine(string.substring(from: firstLength))

        // Shorten the remainder for line 2 with balanced middle truncation; if TextKit's line wrapper disagrees with
        // Core Text at the width edge, fall back directly to TextKit's one-line acceptance check so line 2 never wraps.
        var chosen = TextShortening.shortenSplit(remainder, maxWidth: max(0, textWidth), font: engine.font)
        if engine.lines(chosen.text, width: textWidth).count > 1 {
            chosen = ShortenedName.shortenSplit(
                remainder,
                maxWidth: max(0, textWidth),
                measure: { TextShortening.width($0, font: engine.font) },
                fits: { engine.lines($0.text, width: textWidth).count <= 1 })
        }
        let split: Split? =
            chosen.wasShortened
            ? Split(headUTF16: firstLength + chosen.headUTF16, tailUTF16: firstLength + chosen.tailUTF16)
            : nil
        return Fitted(lines: [firstLine, chosen.text], split: split)
    }
}
