// The names the Icons view remembers are laid out as a name laid out afresh is, keeping NFC and NFD apart
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing
import os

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

    // Off-thread Core Text batch pre-warming produces the exact same fitted lines and widths as main-thread calls,
    // including CJK, RTL, and combining-mark names.
    @Test func offThreadCoreTextPrewarmMatchesMainThreadFitting() async {
        let layout = DesignTokens.iconGrid
        let samples =
            Self.names + [
                "مرحبا بالعالم هذا اسم ملف طويل جداً للتجربة.pdf",
                "cafe\u{0301} re\u{0301}sume\u{0301} final draft 2026 version 2.docx",
                "日本語の長いファイル名テスト資料最終版2026年12月.pages",
            ]
        let fontSize = layout.labelFontSize
        let textWidth = layout.labelTextWidth
        let batch = await Task.detached {
            IconLabelText.prewarmBatch(names: samples, fontSize: fontSize, textWidth: textWidth)
        }.value
        #expect(batch.count == samples.count)
        IconLabelText.forgetNames()
        IconLabelText.storePrewarmed(batch)
        for (name, entry) in zip(samples, batch) {
            #expect(IconLabelText.isFitted(name: name, layout: layout))
            let cachedFit = IconLabelText.fitLines(name: name, layout: layout)
            #expect(cachedFit == entry.fitted)
            #expect(IconLabelText.width(cachedFit.joinedText, layout: layout) == entry.width)
        }
        // Re-evaluating freshly without cache yields identical results.
        IconLabelText.forgetNames()
        for (name, entry) in zip(samples, batch) {
            let fresh = IconLabelText.fitLines(name: name, layout: layout)
            #expect(fresh == entry.fitted)
            #expect(IconLabelText.width(fresh.joinedText, layout: layout) == entry.width)
        }
    }

    // LabelPictures reuses rendered label bitmaps across recycled views with identical text/style, invalidates when
    // color/pill/indent/appearance/UTF-8 bytes differ, and drops entries under memory pressure.
    @Test func labelBitmapCacheReusesAndEvictsCleanly() throws {
        LabelPictures.forget()
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 200, height: 80), styleMask: [.borderless], backing: .buffered,
            defer: true)
        window.contentView?.wantsLayer = true

        let a = CompactNameLabel()
        let b = CompactNameLabel()
        for label in [a, b] {
            label.frame = NSRect(x: 0, y: 0, width: 140, height: 18)
            label.font = NSFont.systemFont(ofSize: 13)
            label.textColor = .labelColor
            label.stringValue = "Quarterly Report.pdf"
            window.contentView?.addSubview(label)
        }
        a.displayIfNeeded()
        b.displayIfNeeded()
        let imgA = try #require(a.layer?.contents) as AnyObject
        let imgB = try #require(b.layer?.contents) as AnyObject
        #expect(imgA === imgB)

        // Changing text color produces a distinct bitmap.
        b.textColor = .white
        b.displayIfNeeded()
        let imgWhite = try #require(b.layer?.contents) as AnyObject
        #expect(imgWhite !== imgA)

        // Memory pressure store relieves cleanly.
        let pressure = MemoryPressure()
        let store = LabelPictures.Store(pressure: pressure)
        let cg = try #require(a.layer?.contents as! CGImage?)
        let key = try #require(
            a.pictureCacheKey(width: cg.width, height: cg.height, scale: 2, appearance: "aqua", spaceHash: 1))
        store.cache.write(cg, for: key)
        #expect(store.cache.count == 1)
        pressure.tell(.critical)
        #expect(store.cache.count == 0)
        LabelPictures.forget()
    }

    // Off-thread pre-warming batches stop promptly when the explicit cancellation flag flips, and
    // TextShortening.isPrepared distinguishes cached from uncached names accurately.
    @Test func prewarmBatchStopsOnExplicitCancellationAndChecksPrepared() {
        let names = (0..<50).map { "Long Document Name Number \($0) – Final Version 2026.pdf" }
        let counter = OSAllocatedUnfairLock(initialState: 0)
        let iconPartial = IconLabelText.prewarmBatch(
            names: names, fontSize: 13, textWidth: 96,
            isCancelled: {
                counter.withLock { count in
                    count += 1
                    return count > 5
                }
            })
        #expect(iconPartial.count == 5)

        let shortCounter = OSAllocatedUnfairLock(initialState: 0)
        let shortPartial = TextShortening.prewarmBatch(
            names: names, fontSize: 13, maxWidth: 120,
            isCancelled: {
                shortCounter.withLock { count in
                    count += 1
                    return count > 4
                }
            })
        #expect(shortPartial.count == 4)

        let font = NSFont.systemFont(ofSize: 13, weight: .regular)
        let probeShort = "z_probe_short_\(UUID().uuidString).txt"
        let probeLong = "z_probe_very_long_filename_for_shortening_\(UUID().uuidString)_final.pdf"
        #expect(!TextShortening.isPrepared(probeShort, maxWidth: 140, font: font))
        #expect(!TextShortening.isPrepared(probeLong, maxWidth: 140, font: font))
        let batch = TextShortening.prewarmBatch(names: [probeShort, probeLong], fontSize: 13, maxWidth: 140)
        TextShortening.storePrewarmed(batch, font: font)
        #expect(TextShortening.isPrepared(probeShort, maxWidth: 140, font: font))
        #expect(TextShortening.isPrepared(probeLong, maxWidth: 140, font: font))
    }
}
