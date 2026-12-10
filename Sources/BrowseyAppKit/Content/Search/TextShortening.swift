import AppKit
import BrowseyFoundation
import CoreText

/// Measures and shortens single-line names with Core Text, sharing the balanced Finder-style algorithm in
/// `ShortenedName`. Used by List, Compact List, Previews, Icons (line 2), and Filmstrip (2-line captions).
@MainActor
enum TextShortening {
    private struct WidthKey: Hashable {
        var text: StoredName
        var font: NSFont
    }

    private struct ShortenKey: Hashable {
        var text: StoredName
        var font: NSFont
        var maxWidthBits: UInt64
    }

    /// Bounded LRU caches of measured widths and shortened strings, halved under memory pressure so scrolling back
    /// through large folders avoids re-shaping the same names in Core Text.
    @MainActor
    private final class Cache {
        var widths = LRUCache<WidthKey, Double>(capacity: 20_000)
        var shortened = LRUCache<ShortenKey, ShortenedName.Result>(capacity: 20_000)

        init(pressure: MemoryPressure = .shared) {
            pressure.subscribe(self) { [weak self] _ in
                self?.widths.keepNewest((self?.widths.count ?? 0) / 2)
                self?.shortened.keepNewest((self?.shortened.count ?? 0) / 2)
            }
        }
    }

    private static let cache = Cache()
    private static var ellipsisWidths: [NSFont: Double] = [:]

    /// Typographic width of `text` on one line in `font`.
    static func width(_ text: String, font: NSFont) -> Double {
        guard !text.isEmpty else { return 0 }
        let key = WidthKey(text: StoredName(text), font: font)
        if let cached = cache.widths.read(key) { return cached }
        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: font]) as CFAttributedString)
        let measured = CTLineGetTypographicBounds(line, nil, nil, nil)
        cache.widths.write(measured, for: key)
        return measured
    }

    /// Cached width of `"…"` in `font`.
    static func ellipsisWidth(for font: NSFont) -> Double {
        if let cached = ellipsisWidths[font] { return cached }
        let measured = width(ShortenedName.ellipsis, font: font)
        ellipsisWidths[font] = measured
        return measured
    }

    /// Shortens `text` in the middle to fit `maxWidth` in `font`.
    static func shorten(_ text: String, maxWidth: Double, font: NSFont) -> String {
        shortenSplit(text, maxWidth: maxWidth, font: font).text
    }

    /// Shortens `text` in the middle to fit `maxWidth` in `font`, returning the display string and its exact UTF-16
    /// split offsets. Uses a single `CTLine`'s character offset table on left-to-right text and falls back to
    /// per-candidate measurement for right-to-left or kerning edge cases.
    static func shortenSplit(_ text: String, maxWidth: Double, font: NSFont) -> ShortenedName.Result {
        let fullUTF16 = text.utf16.count
        guard !text.isEmpty else {
            return ShortenedName.Result(text: text, headUTF16: 0, tailUTF16: 0, wasShortened: false)
        }
        let stored = StoredName(text)
        let widthKey = WidthKey(text: stored, font: font)
        if let knownWidth = cache.widths.read(widthKey), knownWidth <= maxWidth {
            return ShortenedName.Result(text: text, headUTF16: fullUTF16, tailUTF16: fullUTF16, wasShortened: false)
        }
        if maxWidth <= 0 {
            return ShortenedName.Result(
                text: ShortenedName.ellipsis, headUTF16: 0, tailUTF16: fullUTF16, wasShortened: true)
        }
        let shortenKey = ShortenKey(text: stored, font: font, maxWidthBits: maxWidth.bitPattern)
        if let cached = cache.shortened.read(shortenKey) { return cached }

        let line = CTLineCreateWithAttributedString(
            NSAttributedString(string: text, attributes: [.font: font]) as CFAttributedString)
        let fullWidth = CTLineGetTypographicBounds(line, nil, nil, nil)
        cache.widths.write(fullWidth, for: widthKey)
        if fullWidth <= maxWidth {
            return ShortenedName.Result(text: text, headUTF16: fullUTF16, tailUTF16: fullUTF16, wasShortened: false)
        }

        let result: ShortenedName.Result
        if hasComplexGlyphOrder(line) {
            result = ShortenedName.shortenSplit(text, maxWidth: maxWidth, measure: { width($0, font: font) })
        } else {
            let ellipsisW = ellipsisWidth(for: font)
            let candidate = ShortenedName.shortenSplit(
                text,
                maxWidth: maxWidth,
                ellipsisWidth: ellipsisW,
                prefixWidth: { _, utf16End in
                    utf16End == 0 ? 0 : Double(CTLineGetOffsetForStringIndex(line, utf16End, nil))
                },
                fitsCandidate: { _, _, headUTF16, tailUTF16 in
                    let headW = headUTF16 == 0 ? 0 : Double(CTLineGetOffsetForStringIndex(line, headUTF16, nil))
                    let tailW =
                        tailUTF16 == fullUTF16
                        ? 0 : fullWidth - Double(CTLineGetOffsetForStringIndex(line, tailUTF16, nil))
                    return headW + ellipsisW + tailW <= maxWidth
                })

            // Guard against a ligature or kerning pair at the cut point pushing the combined string slightly over
            // maxWidth.
            if candidate.text != ShortenedName.ellipsis, width(candidate.text, font: font) > maxWidth + 0.01 {
                result = ShortenedName.shortenSplit(text, maxWidth: maxWidth, measure: { width($0, font: font) })
            } else {
                result = candidate
            }
        }
        cache.shortened.write(result, for: shortenKey)
        return result
    }

    /// True when any run in `line` is right-to-left or has non-monotonic (reordered) glyph indices.
    nonisolated static func hasComplexGlyphOrder(_ line: CTLine) -> Bool {
        guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return false }
        return runs.contains {
            let status = CTRunGetStatus($0)
            return status.contains(.rightToLeft) || status.contains(.nonMonotonic)
        }
    }
}
