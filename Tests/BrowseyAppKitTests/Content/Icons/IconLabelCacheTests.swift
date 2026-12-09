// The names the Icons view remembers are laid out as a name laid out afresh is, keeping NFC and NFD apart
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct IconLabelCacheTests {
    private static let names = [
        "note.txt", "Quarterly Report – Brightwater Ceramics Q3 2026 final version.pdf", "İstanbul Gezi Planı.pages",
        "東京の写真 001.heic", "a very long name without any spaces_or_breaks_at_all_anywhere_in_it_at_all.swift",
    ]

    private func layOut(_ layout: IconGridLayout) -> [String: (fitted: IconLabelText.Fitted, width: Double)] {
        var out: [String: (IconLabelText.Fitted, Double)] = [:]
        for name in Self.names {
            let fitted = IconLabelText.fitLines(name: name, layout: layout)
            out[name] = (fitted, IconLabelText.width(fitted.joinedText, layout: layout))
        }
        return out
    }

    // Remembered, at every size, a name is fitted, wrapped and measured as it is the first time.
    @Test func aNameRememberedIsLaidOutAsAfresh() {
        for iconSize in [32.0, 64.0, 128.0] {
            var layout = DesignTokens.iconGrid
            layout.iconSize = iconSize
            IconLabelText.forgetNames()
            let afresh = layOut(layout)
            let remembered = layOut(layout)
            for name in Self.names {
                #expect(remembered[name]?.fitted == afresh[name]?.fitted, "\(name) at \(iconSize)")
                #expect(remembered[name]?.width == afresh[name]?.width, "\(name) at \(iconSize)")
            }
        }
    }

    // NFC and NFD spellings of the same accented filename never share a cache entry, in either insertion order, so
    // each keeps its exact UTF-16 units and search marks.
    @Test func cacheKeepsNFCAndNFDSpellingsSeparateInBothOrders() {
        let layout = DesignTokens.iconGrid
        let nfc = "caf\u{00E9}.txt"
        let nfd = "cafe\u{0301}.txt"
        let pattern = SearchResults.highlightPattern(query: "café", patternMode: .text, matchScope: .name)

        func verify(first: String, second: String) {
            IconLabelText.forgetNames()
            let fit1 = IconLabelText.fitLines(name: first, layout: layout)
            let fit2 = IconLabelText.fitLines(name: second, layout: layout)
            #expect(Array(fit1.joinedText.utf16) == Array(first.utf16))
            #expect(Array(fit2.joinedText.utf16) == Array(second.utf16))

            let marks1 = NameHighlight.marks(pattern, in: first)
            let marks2 = NameHighlight.marks(pattern, in: second)
            #expect(fit1.mapMarks(marks1) == marks1)
            #expect(fit2.mapMarks(marks2) == marks2)
            #expect(NameHighlight.mapToLabel(name: first, label: fit1.joinedText, marks: marks1) == marks1)
            #expect(NameHighlight.mapToLabel(name: second, label: fit2.joinedText, marks: marks2) == marks2)
        }

        verify(first: nfc, second: nfd)
        verify(first: nfd, second: nfc)
    }

    // Told macOS is short of memory, whatever the level, the oldest half of the names and their widths is let go.
    @Test func memoryPressureLetsGoOfTheOldestHalfOfTheNames() {
        let pressure = MemoryPressure()
        let remembered = IconLabelText.Remembered(pressure: pressure)
        func fitKey(_ index: Int) -> IconLabelText.FitKey {
            IconLabelText.FitKey(fontSize: 13, textWidth: 100, firstLineIndent: 0, name: StoredName("\(index)"))
        }
        func widthKey(_ index: Int) -> IconLabelText.WidthKey {
            IconLabelText.WidthKey(fontSize: 13, name: StoredName("\(index)"))
        }
        for index in 0..<10 {
            remembered.fitted.write(
                IconLabelText.Fitted(lines: ["name", "\(index)"], split: nil), for: fitKey(index))
            remembered.widths.write(Double(index), for: widthKey(index))
        }
        pressure.tell(.warning)
        #expect(remembered.fitted.count == 5 && remembered.widths.count == 5)
        #expect(remembered.fitted.peek(fitKey(9))?.lines == ["name", "9"] && remembered.fitted.peek(fitKey(4)) == nil)
        pressure.tell(.critical)
        #expect(remembered.fitted.count == 2 && remembered.widths.count == 2)
        remembered.forget()
        #expect(remembered.fitted.count == 0)
    }
}
