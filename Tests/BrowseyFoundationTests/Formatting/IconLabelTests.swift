// Balanced Finder-style middle shortening: unit cases and seeded invariant sweeps
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct IconLabelTests {
    private func shorten(_ text: String, limit: Double, measure: (String) -> Double = { Double($0.count) }) -> String {
        ShortenedName.shorten(text, maxWidth: limit, measure: measure)
    }

    @Test func returnsTextThatFitsUnchanged() {
        #expect(shorten("notes.txt", limit: 20) == "notes.txt")
        #expect(shorten("notes.txt", limit: 9) == "notes.txt")
        #expect(shorten("", limit: 0) == "")
        #expect(shorten("", limit: 10) == "")
    }

    @Test func splitsBalancedAroundEllipsisWithNoSpecialExtensionHandling() {
        // Equal halves on plain strings.
        #expect(shorten("abcdefghijklmnop", limit: 9) == "abcd…mnop")
        // Long extension is cut right through, just like Finder does.
        let longExt = "a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.logloglogloglog"
        let cut = shorten(longExt, limit: 24)
        #expect(cut.count <= 24)
        #expect(cut.contains("…"))
        #expect(cut.hasSuffix("logloglog"))
        #expect(!cut.contains(".log"))
    }

    @Test func stripsWhitespaceTouchingEllipsisOnBothSides() {
        // Space right before and right after the ellipsis are both dropped, and freed room goes to the other side.
        #expect(
            shorten("a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.log", limit: 23)
                == "a b c d e f…d e f g.log")
        let spaced = shorten("some other filenamethatdoesnthavespaces.log", limit: 22)
        #expect(!spaced.contains(" …"))
        #expect(!spaced.contains("… "))
        #expect(spaced.hasPrefix("some other…"))
        // Multiple spaces in the middle collapse cleanly without leaving spaces next to the ellipsis.
        #expect(shorten("abc       def", limit: 7) == "abc…def")
        // Leading and trailing spaces of the name itself are kept when not touching the ellipsis.
        let padded = shorten("  hello wonderful world  ", limit: 13)
        #expect(padded.hasPrefix("  "))
        #expect(padded.hasSuffix("  "))
        #expect(!padded.contains(" …") && !padded.contains("… "))
    }

    @Test func extendsHeadWhenTailTrimmingLeavesRoom() {
        // Wide characters at the tail stop the tail early; Step 3 fills leftover room on the head.
        func width(_ text: String) -> Double {
            text.reduce(0.0) { $0 + ($1 == "W" ? 5.0 : 1.0) }
        }
        // "abcdefghijWWWW" (total 30), limit 12, ellipsis 1 -> available 11, half 5.5 -> head = "abcde" (5),
        // tail budget 6 -> only one "W" (5) fits, leaving 1 unit -> Step 3 extends head to "abcdef" (6).
        let result = shorten("abcdefghijWWWW", limit: 12, measure: width)
        #expect(result == "abcdef…W")
        #expect(width(result) == 12)
    }

    @Test func handlesVeryNarrowAndDegenerateWidths() {
        #expect(shorten("abcdefghij.txt", limit: 0) == "…")
        #expect(shorten("abcdefghij.txt", limit: -5) == "…")
        #expect(shorten("abcdefghij.txt", limit: 1) == "…")
        // Width 2 fits 1 char + ellipsis.
        let two = shorten("abcdefghij.txt", limit: 2)
        #expect(two.count == 2 && two.contains("…"))
        // All-whitespace string that overflows collapses cleanly to ellipsis.
        #expect(shorten("          ", limit: 4) == "…")
    }

    @Test func neverSplitsGraphemeClusters() {
        // Multi-scalar ZWJ emoji family and NFD decomposed accents stay whole.
        let family = "👩‍👩‍👧‍👦"
        let emojiName = String(repeating: family, count: 10) + ".png"
        let shortened = shorten(emojiName, limit: 9)
        #expect(shortened == String(repeating: family, count: 4) + "…" + ".png")
        #expect(shortened.count == 9)

        // NFD "e" + combining acute accent (2 scalars, 1 Character) is never cut between base and accent.
        let eAcute = "e\u{0301}"
        let nfdName = String(repeating: eAcute, count: 12) + ".txt"
        let nfdShort = shorten(nfdName, limit: 9)
        #expect(nfdShort == String(repeating: eAcute, count: 4) + "…" + ".txt")
        for ch in nfdShort where ch != "…" && ch != "." && ch != "t" && ch != "x" {
            #expect(String(ch) == eAcute)
        }
    }

    @Test func handlesNamesThatAlreadyContainEllipsisWithExactSplitOffsets() {
        let name = "first…part very long middle section end…part.txt"
        let split = ShortenedName.shortenSplit(name, maxWidth: 22, measure: { Double($0.count) })
        #expect(split.text.count <= 22)
        #expect(split.wasShortened)
        let match = NameHighlight.match(HighlightPattern(regex: "end…part", ignoreCase: false), in: name)!
        let mapped = NameHighlight.mapToSplit(headLength: split.headUTF16, tailStart: split.tailUTF16, match: match)
        #expect(!mapped.isEmpty)

        // Ambiguous repeating literal ellipsis: "a…a…a…a…a…a" (11 chars) at limit 7 -> "a…a…a…a" (head 3, tail 8).
        // Using exact split offsets marks all 3 characters of the prefix match (0..<3) and maps a hidden middle match
        // (4..<5) to the inserted ellipsis at index 3, never the literal ellipsis at index 1.
        let ambiguous = "a…a…a…a…a…a"
        let ambiguousSplit = ShortenedName.shortenSplit(ambiguous, maxWidth: 7, measure: { Double($0.count) })
        #expect(ambiguousSplit == ShortenedName.Result(text: "a…a…a…a", headUTF16: 3, tailUTF16: 8, wasShortened: true))
        #expect(
            NameHighlight.mapToSplit(
                headLength: ambiguousSplit.headUTF16, tailStart: ambiguousSplit.tailUTF16,
                match: HighlightRange(start: 0, end: 3)) == [HighlightRange(start: 0, end: 3)])
        #expect(
            NameHighlight.mapToSplit(
                headLength: ambiguousSplit.headUTF16, tailStart: ambiguousSplit.tailUTF16,
                match: HighlightRange(start: 4, end: 5)) == [HighlightRange(start: 3, end: 4)])
        #expect(
            NameHighlight.mapToSplit(
                headLength: ambiguousSplit.headUTF16, tailStart: ambiguousSplit.tailUTF16,
                match: HighlightRange(start: 8, end: 11)) == [HighlightRange(start: 4, end: 7)])
    }

    @Test func seededPropertySweepHoldsEveryInvariant() {
        var rng = SeededGenerator(seed: 0xF1AD_E457)
        let pieces = [
            "a", "b", " ", "  ", "_", ".", "log", "ARW", "e\u{0301}", "写", "👩‍👩‍👧‍👦", "…", "2021", "final",
        ]
        // Deterministic proportional-like width function.
        func fakeWidth(_ text: String) -> Double {
            text.reduce(0.0) { total, ch in
                if ch == "…" { return total + 3.0 }
                if ch.isWhitespace { return total + 1.5 }
                if ch == "写" || ch == "👩‍👩‍👧‍👦" { return total + 6.0 }
                return total + 2.0 + Double((ch.unicodeScalars.first?.value ?? 0) % 3)
            }
        }

        for _ in 0..<250 {
            let count = Int.random(in: 1...25, using: &rng)
            let name = (0..<count).map { _ in pieces.randomElement(using: &rng)! }.joined()
            let fullWidth = fakeWidth(name)
            for fraction in [0.0, 0.1, 0.25, 0.45, 0.65, 0.85, 1.0, 1.2] {
                let limit = fullWidth * fraction
                let split = ShortenedName.shortenSplit(name, maxWidth: limit, measure: fakeWidth)
                let result = split.text
                if fullWidth <= limit {
                    #expect(result == name && !split.wasShortened)
                    continue
                }
                if limit >= fakeWidth("…") {
                    #expect(fakeWidth(result) <= limit + 0.001, "overflowed: \(result) for \(name) at \(limit)")
                } else {
                    #expect(result == "…" && split.headUTF16 == 0 && split.tailUTF16 == name.utf16.count)
                    continue
                }
                #expect(split.wasShortened)
                #expect(split.headUTF16 < split.tailUTF16)
                // Exact UTF-16 split reconstructs `result` and has no whitespace touching the inserted ellipsis.
                let nameUnits = Array(name.utf16)
                let headText = String(decoding: nameUnits[..<split.headUTF16], as: UTF16.self)
                let tailText = String(decoding: nameUnits[split.tailUTF16...], as: UTF16.self)
                #expect(headText + "…" + tailText == result)
                #expect(headText.last?.isWhitespace != true)
                #expect(tailText.first?.isWhitespace != true)

                // Exact split mapping puts a hidden middle match squarely on the inserted ellipsis at `headUTF16`.
                let mid = (split.headUTF16 + split.tailUTF16) / 2
                let mappedMid = NameHighlight.mapToSplit(
                    headLength: split.headUTF16, tailStart: split.tailUTF16,
                    match: HighlightRange(start: mid, end: mid + 1))
                #expect(mappedMid == [HighlightRange(start: split.headUTF16, end: split.headUTF16 + 1)])
            }
        }
    }
}
