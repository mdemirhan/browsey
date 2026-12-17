// The name under an icon or a two-line filmstrip caption: wrapped on two lines, line 2 shortened in the middle like
// Finder does, measured and wrapped purely with Core Text (`CTTypesetter` / `CTLine`) so line fitting is fast and safe
// to pre-warm off the main thread.
import AppKit
import BrowseyFoundation
import CoreText

/// The text of two-line names (Icons view and two-line Viewer filmstrip captions): line 1 wraps naturally and stays
/// fixed, and the remainder is shortened in the middle via `TextShortening` when it does not fit on line 2.
@MainActor
enum IconLabelText {
    /// Exact UTF-16 split offsets in the original name when line 2 was shortened in the middle.
    struct Split: Equatable, Sendable {
        var headUTF16: Int
        var tailUTF16: Int
    }

    /// The explicit lines fitted for a name (at most two), plus the exact UTF-16 split offsets when shortened.
    struct Fitted: Equatable, Sendable {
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

    /// Byte-exact cache key for two-line fitting (`NameKeys.Exact` distinguishes NFC and NFD spellings).
    struct FitKey: Hashable, Sendable {
        var fontSize: Double
        var textWidth: Double
        var firstLineIndent: Double
        var name: NameKeys.Exact
    }

    /// Byte-exact cache key for single-line width measurements.
    struct WidthKey: Hashable, Sendable {
        var fontSize: Double
        var name: NameKeys.Exact
    }

    /// Pre-warmed result computed off the main thread for one item's label.
    struct PrewarmedEntry: Sendable {
        var fitKey: FitKey
        var fitted: Fitted
        var widthKey: WidthKey
        var width: Double
    }

    /// The label's font: the system font at `layout.labelFontSize`.
    static func font(_ layout: IconGridLayout) -> NSFont {
        font(size: layout.labelFontSize)
    }

    private static var fonts: [Double: NSFont] = [:]

    private static func font(size: Double) -> NSFont {
        if let cached = fonts[size] { return cached }
        let made = ThemeFonts.sans(size)
        fonts[size] = made
        return made
    }

    /// The names fitted (with their explicit lines and split offsets) and their single-line widths, keyed by byte-exact
    /// `NameKeys.Exact` so NFC and NFD encodings never collide. Each keeps `IconLabel.fittedLabelCacheMax`, more than a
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

    /// Whether `name` at `(fontSize, textWidth, firstLineIndent = 0)` is already in the fitted cache.
    static func isFitted(name: String, layout: IconGridLayout) -> Bool {
        let key = FitKey(
            fontSize: layout.labelFontSize, textWidth: layout.labelTextWidth, firstLineIndent: 0,
            name: NameKeys.Exact(name))
        return remembered.fitted.peek(key) != nil
    }

    /// Stores a batch of off-thread pre-warmed entries into the main-actor LRU caches.
    static func storePrewarmed(_ batch: [PrewarmedEntry]) {
        for entry in batch {
            remembered.fitted.write(entry.fitted, for: entry.fitKey)
            remembered.widths.write(entry.width, for: entry.widthKey)
        }
    }

    static func width(_ text: String, layout: IconGridLayout) -> Double {
        let key = WidthKey(fontSize: layout.labelFontSize, name: NameKeys.Exact(text))
        if let cached = remembered.widths.read(key) { return cached }
        let result = TextShortening.width(text, font: font(size: layout.labelFontSize))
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
            fontSize: fontSize, textWidth: textWidth, firstLineIndent: Double(firstLineIndent),
            name: NameKeys.Exact(name))
        if let cached = remembered.fitted.read(key) { return cached }
        let font = font(size: fontSize)
        let result = fitLinesCore(
            name: name, font: font, textWidth: textWidth, firstLineIndent: firstLineIndent,
            ellipsisWidth: TextShortening.ellipsisWidth(for: font))
        remembered.fitted.write(result, for: key)
        return result
    }

    /// Convenience returning the joined text of `fitLines`.
    static func fit(name: String, layout: IconGridLayout, firstLineIndent: CGFloat = 0) -> String {
        fitLines(name: name, layout: layout, firstLineIndent: firstLineIndent).joinedText
    }

    /// Pure Core Text batch pre-warmer safe to execute on background threads. Checks `isCancelled` between names so
    /// cancellation stops immediately even inside Dispatch workers.
    nonisolated static func prewarmBatch(
        names: [String], fontSize: Double, textWidth: Double, isCancelled: @Sendable () -> Bool = { false }
    ) -> [PrewarmedEntry] {
        let font = NSFont.systemFont(ofSize: CGFloat(fontSize), weight: .regular)
        let ellipsisW = TextShortening.measureWidthUncached(ShortenedName.ellipsis, font: font)
        var out: [PrewarmedEntry] = []
        out.reserveCapacity(names.count)
        for name in names {
            if isCancelled() || Task.isCancelled { break }
            let fitted = fitLinesCore(
                name: name, font: font, textWidth: textWidth, firstLineIndent: 0, ellipsisWidth: ellipsisW)
            let joined = fitted.joinedText
            let width = TextShortening.measureWidthUncached(joined, font: font)
            out.append(
                PrewarmedEntry(
                    fitKey: FitKey(
                        fontSize: fontSize, textWidth: textWidth, firstLineIndent: 0, name: NameKeys.Exact(name)),
                    fitted: fitted,
                    widthKey: WidthKey(fontSize: fontSize, name: NameKeys.Exact(joined)),
                    width: width))
        }
        return out
    }

    /// Pure Core Text two-line fitter using `CTTypesetter` for line 1 and line 2 break checks and `TextShortening` for
    /// balanced middle truncation on line 2 when needed. Safe to invoke on any thread.
    nonisolated static func fitLinesCore(
        name: String, font: NSFont, textWidth: Double, firstLineIndent: CGFloat, ellipsisWidth: Double? = nil
    ) -> Fitted {
        let ns = name as NSString
        let total = ns.length
        guard total > 0 else { return Fitted(lines: [], split: nil) }

        let attr = NSAttributedString(string: name, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(attr as CFAttributedString)
        let line1Width = max(1, textWidth - Double(firstLineIndent))
        let count1 = max(1, CTTypesetterSuggestLineBreak(typesetter, 0, line1Width))
        if count1 >= total {
            return Fitted(lines: [name], split: nil)
        }

        let line2Width = max(1, textWidth)
        let count2 = max(1, CTTypesetterSuggestLineBreak(typesetter, count1, line2Width))
        if count1 + count2 >= total {
            let line1 = ns.substring(with: NSRange(location: 0, length: count1))
            let line2 = ns.substring(with: NSRange(location: count1, length: total - count1))
            // Keep hard-newline parity: if line 2 ends with a hard newline, flatten so it stays on 2 lines.
            if line2.last?.isNewline != true {
                return Fitted(lines: [line1, line2], split: nil)
            }
        }

        let firstLine = ns.substring(to: count1)
        // Flatten any embedded line breaks in the remainder 1-for-1 in UTF-16 units so line 2 cannot break into a
        // third line and all UTF-16 highlight offsets stay aligned.
        let remainder = ShortenedName.singleLine(ns.substring(from: count1))
        let maxW = max(0, textWidth)
        var (chosen, _) = TextShortening.shortenSplitUncached(
            remainder, maxWidth: maxW, font: font, ellipsisWidth: ellipsisWidth)
        if !fitsOnOneLine(chosen.text, font: font, width: line2Width) {
            chosen = ShortenedName.shortenSplit(
                remainder,
                maxWidth: maxW,
                measure: { TextShortening.measureWidthUncached($0, font: font) },
                fits: { fitsOnOneLine($0.text, font: font, width: line2Width) })
        }
        let split: Split? =
            chosen.wasShortened
            ? Split(headUTF16: count1 + chosen.headUTF16, tailUTF16: count1 + chosen.tailUTF16)
            : nil
        return Fitted(lines: [firstLine, chosen.text], split: split)
    }

    private nonisolated static func fitsOnOneLine(_ text: String, font: NSFont, width: Double) -> Bool {
        let ns = text as NSString
        let total = ns.length
        guard total > 0 else { return true }
        let attr = NSAttributedString(string: text, attributes: [.font: font])
        let typesetter = CTTypesetterCreateWithAttributedString(attr as CFAttributedString)
        return CTTypesetterSuggestLineBreak(typesetter, 0, width) >= total
    }
}
