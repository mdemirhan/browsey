import Foundation

/// Shortens a name in its middle, as Finder does: roughly equal visual width on each side of "…", cut at character
/// (grapheme) boundaries, with no whitespace touching "…" on either side.
public enum ShortenedName {
    public static let ellipsis = "…"

    /// Replaces every Unicode line-break code unit (LF, VT, FF, CR, NEL, U+2028, U+2029) with a space one-for-one in
    /// UTF-16 units so a name with embedded line breaks draws on one line while preserving every UTF-16 offset.
    public static func singleLine(_ text: String) -> String {
        func isLineBreak(_ unit: UInt16) -> Bool {
            (unit >= 0x000A && unit <= 0x000D) || unit == 0x0085 || unit == 0x2028 || unit == 0x2029
        }
        guard text.utf16.contains(where: isLineBreak) else { return text }
        let units = text.utf16.map { isLineBreak($0) ? UInt16(0x0020) : $0 }
        return String(decoding: units, as: UTF16.self)
    }

    /// The shortened string together with its exact UTF-16 split offsets in the original text.
    /// When the text fit unchanged, `wasShortened` is `false` and `headUTF16 == tailUTF16 == text.utf16.count`.
    /// When shortened, `text` is `source[..<headUTF16] + "…" + source[tailUTF16...]`.
    public struct Result: Equatable, Sendable {
        public var text: String
        public var headUTF16: Int
        public var tailUTF16: Int
        public var wasShortened: Bool

        public init(text: String, headUTF16: Int, tailUTF16: Int, wasShortened: Bool) {
            self.text = text
            self.headUTF16 = headUTF16
            self.tailUTF16 = tailUTF16
            self.wasShortened = wasShortened
        }
    }

    /// Shortens `text` to fit within `maxWidth`, measuring widths with `measure`.
    public static func shorten(_ text: String, maxWidth: Double, measure: (String) -> Double) -> String {
        shortenSplit(text, maxWidth: maxWidth, measure: measure).text
    }

    /// Shortens `text` to fit within `maxWidth`, returning both the display string and exact UTF-16 split offsets.
    public static func shortenSplit(_ text: String, maxWidth: Double, measure: (String) -> Double) -> Result {
        shortenSplit(text, maxWidth: maxWidth, measure: measure, fits: { measure($0.text) <= maxWidth })
    }

    /// Shortens `text` to fit within `maxWidth`, measuring halves with `measure` and testing full candidates (with
    /// their exact UTF-16 split offsets) via `fits`.
    public static func shortenSplit(
        _ text: String,
        maxWidth: Double,
        measure: (String) -> Double,
        fits: (Result) -> Bool
    ) -> Result {
        let fullLength = text.utf16.count
        let unchanged = Result(text: text, headUTF16: fullLength, tailUTF16: fullLength, wasShortened: false)
        if text.isEmpty || fits(unchanged) { return unchanged }
        let ellipsisWidth = measure(ellipsis)
        return shortenSplit(
            text,
            maxWidth: maxWidth,
            ellipsisWidth: ellipsisWidth,
            prefixWidth: { end, _ in measure(String(text[..<end])) },
            fitsCandidate: { headEnd, tailStart, headUTF16, tailUTF16 in
                let candidate = Result(
                    text: String(text[..<headEnd]) + ellipsis + String(text[tailStart...]),
                    headUTF16: headUTF16,
                    tailUTF16: tailUTF16,
                    wasShortened: true)
                return fits(candidate)
            })
    }

    /// Core balanced middle-shortening shared by general string measurement and single-line Core Text offset
    /// measurement (where prefix/suffix widths are O(1) lookups by UTF-16 offset).
    public static func shortenSplit(
        _ text: String,
        maxWidth: Double,
        ellipsisWidth: Double,
        prefixWidth: (_ end: String.Index, _ utf16End: Int) -> Double,
        fitsCandidate: (_ headEnd: String.Index, _ tailStart: String.Index, _ headUTF16: Int, _ tailUTF16: Int) -> Bool
    ) -> Result {
        let fullUTF16 = text.utf16.count
        if text.isEmpty {
            return Result(text: text, headUTF16: 0, tailUTF16: 0, wasShortened: false)
        }
        let ellipsisOnly = Result(text: ellipsis, headUTF16: 0, tailUTF16: fullUTF16, wasShortened: true)
        if maxWidth <= 0 { return ellipsisOnly }

        var indices: [String.Index] = []
        var utf16: [Int] = []
        var isSpace: [Bool] = []
        var offset = 0
        var idx = text.startIndex
        while idx < text.endIndex {
            indices.append(idx)
            utf16.append(offset)
            let ch = text[idx]
            isSpace.append(ch.isWhitespace)
            offset += ch.utf16.count
            idx = text.index(after: idx)
        }
        indices.append(text.endIndex)
        utf16.append(offset)
        let n = isSpace.count
        if n == 0 {
            return Result(text: text, headUTF16: fullUTF16, tailUTF16: fullUTF16, wasShortened: false)
        }

        if !fitsCandidate(indices[0], indices[n], 0, utf16[n]) {
            return ellipsisOnly
        }

        func headEnd(_ count: Int) -> Int {
            var end = count
            while end > 0, isSpace[end - 1] { end -= 1 }
            return end
        }

        func tailStart(_ count: Int) -> Int {
            var start = n - count
            while start < n, isSpace[start] { start += 1 }
            return start
        }

        let half = max(0, (maxWidth - ellipsisWidth) / 2)

        // Step 1: longest prefix (trimmed of trailing whitespace) up to half the non-ellipsis width.
        var low = 0
        var high = n - 1
        while low < high {
            let mid = (low + high + 1) / 2
            let end = headEnd(mid)
            let ok =
                prefixWidth(indices[end], utf16[end]) <= half
                && fitsCandidate(indices[end], indices[n], utf16[end], utf16[n])
            if ok { low = mid } else { high = mid - 1 }
        }
        var h = headEnd(low)

        // Step 2: longest non-overlapping suffix (trimmed of leading whitespace) fitting the remaining width.
        low = 0
        high = n - h - 1
        while low < high {
            let mid = (low + high + 1) / 2
            let start = tailStart(mid)
            if fitsCandidate(indices[h], indices[start], utf16[h], utf16[start]) {
                low = mid
            } else {
                high = mid - 1
            }
        }
        let t = tailStart(low)

        // Step 3: if whitespace trimming or a wide character on the tail left room on the head, extend the head.
        var next = h
        while next < t - 1, isSpace[next] { next += 1 }
        if next < t - 1, fitsCandidate(indices[next + 1], indices[t], utf16[next + 1], utf16[t]) {
            low = next + 1
            high = t - 1
            while low < high {
                let mid = (low + high + 1) / 2
                let end = headEnd(mid)
                if fitsCandidate(indices[end], indices[t], utf16[end], utf16[t]) {
                    low = mid
                } else {
                    high = mid - 1
                }
            }
            h = headEnd(low)
        }

        return Result(
            text: String(text[..<indices[h]]) + ellipsis + String(text[indices[t]...]),
            headUTF16: utf16[h],
            tailUTF16: utf16[t],
            wasShortened: true)
    }
}
