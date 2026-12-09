// Finder-style middle shortening, Core Text width measurement, two-line wrapping, and search highlight placement
import AppKit
import BrowseyFoundation
import CoreText
import Testing

@testable import BrowseyAppKit

@MainActor
struct MarkedNameTests {
    static let name = "-Users-demo-src-swiftproj-browsey--claude-worktrees-code-audit-followup-9419c2"

    /// Renders `line` into a 2x Retina bitmap and returns it.
    func render(
        _ line: MarkedName.Line, width: CGFloat, canvasWidth: Int = 700, font: NSFont,
        color: NSColor = .black, underlined: Bool = false, truncates: Bool = true
    ) throws -> NSBitmapImageRep {
        let size = NSSize(width: CGFloat(canvasWidth), height: 24)
        let rep = try #require(
            NSBitmapImageRep(
                bitmapDataPlanes: nil, pixelsWide: canvasWidth * 2, pixelsHigh: Int(size.height) * 2,
                bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                bytesPerRow: 0, bitsPerPixel: 0))
        let context = try #require(NSGraphicsContext(bitmapImageRep: rep))
        NSGraphicsContext.saveGraphicsState()
        context.cgContext.scaleBy(x: 2, y: 2)
        context.cgContext.translateBy(x: 0, y: size.height)
        context.cgContext.scaleBy(x: 1, y: -1)
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context.cgContext, flipped: true)
        MarkedName.draw(
            line, at: NSPoint(x: 0, y: 2), width: width, lineHeight: 20, font: font, color: color,
            underlined: underlined, truncates: truncates, in: NSView())
        NSGraphicsContext.restoreGraphicsState()
        return rep
    }

    /// The pixels of `line` drawn `width` wide, at two to the point, in the columns `from..<upTo` points.
    func pixels(
        _ line: MarkedName.Line, width: CGFloat, from: CGFloat = 0, upTo: CGFloat, font: NSFont,
        truncates: Bool = true
    ) throws -> [[UInt8]] {
        let rep = try render(line, width: width, font: font, truncates: truncates)
        let data = try #require(rep.bitmapData)
        let startByte = Int(from * 2) * 4
        let countBytes = Int((upTo - from) * 2) * 4
        return (0..<rep.pixelsHigh).map { row in
            Array(UnsafeBufferPointer(start: data + row * rep.bytesPerRow + startByte, count: countBytes))
        }
    }

    @Test func aMarkStaysOnItsLettersWhenTheNameIsCutShort() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let start = (Self.name as NSString).range(of: "browsey").location
        let match = HighlightRange(start: start, end: start + "browsey".utf16.count)
        let line = MarkedName.Line(
            Self.name, marks: [match], attributes: [.font: font, .foregroundColor: NSColor.black], padding: 2)
        let markEnd = line.offset(match.end)
        // Cut well after the mark, so what is up to its end shows in both: it draws the same as in the whole name.
        let cut = markEnd + 120
        try #require(cut < line.width)
        let whole = try pixels(line, width: line.width + 10, upTo: markEnd, font: font)
        let short = try pixels(line, width: cut, upTo: markEnd, font: font)
        try #require(!whole.isEmpty && whole.count == short.count)
        let differing = zip(whole, short).reduce(0) { count, rows in
            count + zip(rows.0, rows.1).filter { $0 != $1 }.count
        }
        #expect(differing == 0)
    }

    // Finder parity on proportional SF Pro 13pt: balanced halves, no spaces touching ellipsis, long extensions cut.
    @Test func matchesFinderBalancedMiddleShorteningInSystemFont() {
        let font = NSFont.systemFont(ofSize: 13)
        let width: Double = 148
        #expect(
            TextShortening.shorten(
                "a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.log", maxWidth: width, font: font)
                == "a b c d e f…c d e f g.log")
        #expect(
            TextShortening.shorten(
                "a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.logloglogloglog", maxWidth: width,
                font: font) == "a b c d e f…loglogloglog")
        #expect(
            TextShortening.shorten("some other filenamethatdoesnthavespaces.log", maxWidth: width, font: font)
                == "some other…spaces.log")
        #expect(
            TextShortening.shorten("someother filenamethatdoesnthavespaces.log", maxWidth: width, font: font)
                == "someother…espaces.log")
        #expect(
            TextShortening.shorten("That gives you two clean options copy", maxWidth: width, font: font)
                == "That gives…ptions copy")
        #expect(
            TextShortening.shorten("That gives you two clean options copy 4.loglog", maxWidth: width, font: font)
                == "That gives…opy 4.loglog")
        #expect(TextShortening.shorten("2021_09_05_154928.ARW", maxWidth: width, font: font) == "2021_09_0…4928.ARW")
        #expect(TextShortening.shorten("2021_09_11_150159.ARW", maxWidth: width, font: font) == "2021_09_1…50159.ARW")
        #expect(TextShortening.shorten("2021_09_11_150159.xmp", maxWidth: width, font: font) == "2021_09_1…150159.xmp")
        // Never overflows the requested width.
        for sample in [
            "a really long folder name that doesnt fit into a single line.log",
            "TestDisk1.sparseimage", "2021_09_13_173332_2.ARW", "fi_fl_AV_ffi_ligatures_long_name_test.pdf",
        ] {
            for target in [20.0, 50.0, 90.0, 130.0, 148.0, 220.0] {
                let cut = TextShortening.shorten(sample, maxWidth: target, font: font)
                if target >= TextShortening.ellipsisWidth(for: font) {
                    #expect(TextShortening.width(cut, font: font) <= target + 0.05, "\(cut) at \(target)")
                }
            }
        }
    }

    @Test func handlesRightToLeftFilenamesWithoutOverflow() {
        let font = NSFont.systemFont(ofSize: 13)
        let arabic = "ملف طويل جدا باللغة العربية لا يتسع في سطر واحد.pdf"
        let shortened = TextShortening.shorten(arabic, maxWidth: 140, font: font)
        #expect(shortened != arabic)
        #expect(shortened.contains("…"))
        #expect(TextShortening.width(shortened, font: font) <= 140.05)
        #expect(!shortened.contains(" …") && !shortened.contains("… "))
    }

    // In a mixed Hebrew + `.pdf` filename, `.pdf` renders on the left and the Hebrew stem on the right. Both the
    // yellow highlight pill and the selected-row underline land on the actual visual glyphs, verified against
    // independent glyph bounds and rendered bitmap pixels.
    @Test func marksLandOnVisualGlyphsInMixedRTLFilenamesForPillAndUnderline() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let hebrew = "שלום עולם.pdf"
        let pdfRange = (hebrew as NSString).range(of: ".pdf")
        let wordRange = (hebrew as NSString).range(of: "שלום")
        let pdfMark = HighlightRange(start: pdfRange.location, end: pdfRange.location + pdfRange.length)
        let wordMark = HighlightRange(start: wordRange.location, end: wordRange.location + wordRange.length)

        // Independently obtain expected visual bounds from Core Text runs overlapping `.pdf` (`.` and `pdf` may be
        // separate runs because `.` is bidi-neutral).
        let referenceLine = CTLineCreateWithAttributedString(
            NSAttributedString(string: hebrew, attributes: [.font: font]) as CFAttributedString)
        let runs = try #require(CTLineGetGlyphRuns(referenceLine) as? [CTRun])
        var pdfMinX = CGFloat.greatestFiniteMagnitude
        var pdfMaxX: CGFloat = 0
        for run in runs {
            let r = CTRunGetStringRange(run)
            if r.location >= pdfRange.location && r.location + r.length <= pdfRange.location + pdfRange.length {
                var pos = CGPoint.zero
                CTRunGetPositions(run, CFRange(location: 0, length: 1), &pos)
                let w = CGFloat(CTRunGetTypographicBounds(run, CFRange(location: 0, length: 0), nil, nil, nil))
                pdfMinX = min(pdfMinX, pos.x)
                pdfMaxX = max(pdfMaxX, pos.x + w)
            }
        }
        let pdfWidth = pdfMaxX - pdfMinX
        let totalWidth = CGFloat(CTLineGetTypographicBounds(referenceLine, nil, nil, nil))
        // Sanity check: in RTL base direction `.pdf` sits on the left near 0, Hebrew word on the right.
        try #require(pdfMinX < 1 && pdfWidth > 15 && totalWidth > pdfWidth + 30)

        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let pdfLine = MarkedName.Line(hebrew, marks: [pdfMark], attributes: attrs, padding: 2)
        let wordLine = MarkedName.Line(hebrew, marks: [wordMark], attributes: attrs, padding: 2)
        #expect(pdfLine.usesGlyphSpans && wordLine.usesGlyphSpans)

        let pdfSpans = pdfLine.visualSpans(for: pdfMark)
        let wordSpans = wordLine.visualSpans(for: wordMark)
        #expect(pdfSpans.count == 1 && wordSpans.count == 1)
        #expect(abs(pdfSpans[0].left - pdfMinX) < 1 && abs(pdfSpans[0].right - pdfMaxX) < 1)
        #expect(wordSpans[0].left > pdfWidth + 10 && wordSpans[0].right <= totalWidth + 1)

        // Bitmap check 1: yellow pill (`underlined: false`) AND opaque black glyph ink for `.pdf` both sit on the left
        // (and zero glyph ink shifts to the right edge of the oversized 160pt box).
        func pixelCounts(in rep: NSBitmapImageRep, xRange: Range<Int>) throws -> (yellow: Int, darkInk: Int) {
            let data = try #require(rep.bitmapData)
            var yellow = 0
            var darkInk = 0
            for y in 0..<rep.pixelsHigh {
                for x in (xRange.lowerBound * 2)..<(xRange.upperBound * 2) {
                    let off = y * rep.bytesPerRow + x * 4
                    let (r, g, b, a) = (data[off], data[off + 1], data[off + 2], data[off + 3])
                    if a > 20 && Int(r) > Int(b) + 40 && Int(g) > Int(b) + 30 {
                        yellow += 1
                    } else if a > 80 && r < 80 && g < 80 && b < 80 {
                        darkInk += 1
                    }
                }
            }
            return (yellow, darkInk)
        }

        let pdfPillRep = try render(
            pdfLine, width: 160, canvasWidth: 160, font: font, underlined: false, truncates: false)
        let pdfLeft = try pixelCounts(in: pdfPillRep, xRange: 0..<Int(pdfWidth.rounded(.up)))
        let pdfRight = try pixelCounts(in: pdfPillRep, xRange: Int(pdfWidth.rounded(.up)) + 10..<140)
        let farRight = try pixelCounts(in: pdfPillRep, xRange: Int(totalWidth.rounded(.up)) + 10..<160)
        #expect(pdfLeft.yellow > 100 && pdfLeft.darkInk > 20)
        #expect(pdfRight.yellow == 0)
        #expect(farRight.darkInk == 0 && farRight.yellow == 0)

        let wordPillRep = try render(
            wordLine, width: 160, canvasWidth: 160, font: font, underlined: false, truncates: false)
        let wordLeft = try pixelCounts(in: wordPillRep, xRange: 0..<Int(pdfWidth.rounded(.down)))
        let wordRight = try pixelCounts(
            in: wordPillRep, xRange: Int(wordSpans[0].left)..<Int(wordSpans[0].right.rounded(.up)))
        #expect(wordLeft.yellow == 0 && wordLeft.darkInk > 20)
        #expect(wordRight.yellow > 100 && wordRight.darkInk > 20)

        // Bitmap check 2: selected-row underline (`underlined: true`) in bright red with opaque blue text verifies
        // BOTH the underline and the `.pdf` glyph ink sit in the left columns (not shifted to the right of the box).
        let underlineLine = MarkedName.Line(
            hebrew, marks: [pdfMark], attributes: [.font: font, .foregroundColor: NSColor.systemBlue], padding: 2)
        let underlineRep = try render(
            underlineLine, width: 160, canvasWidth: 160, font: font, color: .systemRed, underlined: true,
            truncates: false)
        let uData = try #require(underlineRep.bitmapData)
        var leftRed = 0
        var rightRed = 0
        var leftBlue = 0
        var farRightBlue = 0
        for y in 0..<underlineRep.pixelsHigh {
            for x in 0..<(160 * 2) {
                let off = y * underlineRep.bytesPerRow + x * 4
                let (r, g, b, a) = (uData[off], uData[off + 1], uData[off + 2], uData[off + 3])
                guard a > 20 else { continue }
                let isRed = Int(r) > Int(b) + 60 && Int(r) > Int(g) + 40
                let isBlue = Int(b) > Int(r) + 40
                if isRed {
                    if x < Int(pdfWidth.rounded(.up)) * 2 + 2 { leftRed += 1 } else { rightRed += 1 }
                } else if isBlue {
                    if x < Int(pdfWidth.rounded(.up)) * 2 + 2 { leftBlue += 1 }
                    if x >= (Int(totalWidth.rounded(.up)) + 10) * 2 { farRightBlue += 1 }
                }
            }
        }
        #expect(leftRed > 20 && leftBlue > 20)
        #expect(rightRed == 0 && farRightBlue == 0)

        // Non-monotonic LTR shaping (Devanagari pre-base vowel sign ि U+093F reordered visually before क U+0915)
        // routes through glyph-span placement so the mark covers the reordered visual cluster rather than a logical
        // prefix width.
        let devanagari = "किताब.pdf"
        let vowelMark = HighlightRange(start: 1, end: 2)
        let devLine = MarkedName.Line(devanagari, marks: [vowelMark], attributes: attrs, padding: 2)
        let devCT = CTLineCreateWithAttributedString(
            NSAttributedString(string: devanagari, attributes: [.font: font]) as CFAttributedString)
        if TextShortening.hasComplexGlyphOrder(devCT) {
            #expect(devLine.usesGlyphSpans)
        }
        let devSpans = devLine.visualSpans(for: vowelMark)
        #expect(!devSpans.isEmpty && devSpans[0].left >= 0 && devSpans[0].right <= devLine.width)
        let reorderedEnds = MarkedName.Line.clusterEnds(for: [4, 0, 2, 0], runEnd: 7)
        #expect(reorderedEnds == [0: 2, 2: 4, 4: 7])
    }

    // Single-line labels flatten embedded newlines 1-for-1 in UTF-16 units so the extension stays visible on the one
    // line and search matches past the newline keep exact offsets.
    @Test func singleLineLabelsFlattenEmbeddedNewlinesAndKeepExtensionAndMarks() throws {
        let font = NSFont.systemFont(ofSize: 13)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let name = "report\nfinal.pdf"
        let pdfRange = (name as NSString).range(of: "pdf")
        let pdfMark = HighlightRange(start: pdfRange.location, end: pdfRange.location + pdfRange.length)
        let room = MarkedName.nameWidth(name, marks: [pdfMark], font: font) + 20
        let unmarked = MarkedName.fitName(name, marks: [], attributes: attrs, padding: 0, room: room)
        #expect(unmarked.text.string == "report final.pdf")
        let marked = MarkedName.fitName(name, marks: [pdfMark], attributes: attrs, padding: 2, room: room)
        #expect(marked.text.string == "report final.pdf")
        #expect(marked.marks == [pdfMark])
        let ns = marked.text.string as NSString
        #expect(ns.substring(with: NSRange(location: pdfMark.start, length: pdfMark.end - pdfMark.start)) == "pdf")
    }

    // Search marks map cleanly across head, hidden middle (marking "…"), tail, and ambiguous literal ellipses — and
    // the fitted marked line (including horizontal highlight padding) always stays within `room`.
    @Test func fitNameMapsSearchMarksAcrossMiddleCutAndRespectsPaddingWidth() throws {
        let font = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        let attrs: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: NSColor.black]
        let padding: CGFloat = 2
        let full = "2021_09_05_meeting_notes_154928.ARW"
        let room: CGFloat = 155

        func range(of needle: String, in text: String) throws -> HighlightRange {
            let found = (text as NSString).range(of: needle)
            try #require(found.location != NSNotFound)
            return HighlightRange(start: found.location, end: found.location + found.length)
        }
        func markedSubstrings(_ line: MarkedName.Line) -> [String] {
            let ns = line.text.string as NSString
            return line.marks.map { ns.substring(with: NSRange(location: $0.start, length: $0.end - $0.start)) }
        }

        // 1. Match in the head stays in the head.
        let headFit = MarkedName.fitName(
            full, marks: [try range(of: "2021", in: full)], attributes: attrs, padding: padding, room: room)
        #expect(headFit.width <= room)
        #expect(markedSubstrings(headFit) == ["2021"])

        // 2. Match in the tail shifts to its new position after "…".
        let tailFit = MarkedName.fitName(
            full, marks: [try range(of: "4928", in: full)], attributes: attrs, padding: padding, room: room)
        #expect(tailFit.width <= room)
        #expect(markedSubstrings(tailFit) == ["4928"])

        // 3. Match completely hidden in the middle highlights "…" itself.
        let midFit = MarkedName.fitName(
            full, marks: [try range(of: "meeting", in: full)], attributes: attrs, padding: padding, room: room)
        #expect(midFit.width <= room)
        #expect(markedSubstrings(midFit) == ["…"])

        // 4. Multiple matches across head + hidden middle + tail all map accurately and fit room.
        let multiMarks = [
            try range(of: "2021", in: full),
            try range(of: "meeting", in: full),
            try range(of: "ARW", in: full),
        ]
        let multiFit = MarkedName.fitName(full, marks: multiMarks, attributes: attrs, padding: padding, room: room)
        #expect(multiFit.width <= room)
        #expect(markedSubstrings(multiFit) == ["2021", "…", "ARW"])

        // 5. Ambiguous repeating literal ellipses map strictly by exact split offsets, never capturing an earlier "…".
        let ambiguous = "a…a…a…a…a…a"
        let mono = NSFont.monospacedSystemFont(ofSize: 13, weight: .regular)
        let monoAttrs: [NSAttributedString.Key: Any] = [.font: mono, .foregroundColor: NSColor.black]
        let sevenWide = ceil(CGFloat(TextShortening.width("a…a…a…a", font: mono)))
        let ambigFit = MarkedName.fitName(
            ambiguous, marks: [HighlightRange(start: 0, end: 3)], attributes: monoAttrs, padding: 0, room: sevenWide)
        #expect(ambigFit.text.string == "a…a…a…a")
        #expect(ambigFit.marks == [HighlightRange(start: 0, end: 3)])
        let ambigMidFit = MarkedName.fitName(
            ambiguous, marks: [HighlightRange(start: 4, end: 5)], attributes: monoAttrs, padding: 0, room: sevenWide)
        #expect(ambigMidFit.text.string == "a…a…a…a")
        #expect(ambigMidFit.marks == [HighlightRange(start: 3, end: 4)])

        // 6. Pixel verification: a tail highlight renders identically in the fitted line to drawing the same shortened
        // string unclipped, proving the pill sits on the exact pixels of the tail letters.
        let tailMark = try #require(tailFit.marks.first)
        let tailLeft = max(0, tailFit.offset(tailMark.start) - tailFit.padding)
        let tailRight = tailFit.offset(tailMark.end)
        let drawnFitted = try pixels(
            tailFit, width: room, from: tailLeft, upTo: tailRight, font: font, truncates: false)
        let drawnWide = try pixels(tailFit, width: 500, from: tailLeft, upTo: tailRight, font: font, truncates: false)
        try #require(!drawnFitted.isEmpty && drawnFitted.count == drawnWide.count)
        let diff = zip(drawnFitted, drawnWide).reduce(0) { count, rows in
            count + zip(rows.0, rows.1).filter { $0 != $1 }.count
        }
        #expect(diff == 0)

        // 7. Very narrow room degrades gracefully to "…" without crashing.
        let tinyFit = MarkedName.fitName(
            full, marks: [try range(of: "meeting", in: full)], attributes: attrs, padding: padding, room: 0)
        #expect(tinyFit.text.string == "…")
        #expect(markedSubstrings(tinyFit) == ["…"])

        // 8. Edge marks (start at 0, end at string end, ligatures at cut points, zero padding, RTL truncation) never
        // overflow `room`, and fitting into `nameWidth` never truncates.
        let edgeSamples: [(String, [String])] = [
            ("fi_fl_ffi_office_report_2026_final.pdf", ["fi", "office", "pdf"]),
            ("2021_09_05_meeting_notes_154928.ARW", ["2021", "ARW"]),
            ("a_very_long_filename_ending_with_match.swift", ["swift"]),
            ("ab\tc.txt", ["b"]),
            ("ملف طويل جدا باللغة العربية لا يتسع في سطر واحد.pdf", ["العربية", ".pdf"]),
        ]
        let defaultPadding = CGFloat(SearchLayout.standard.markPaddingHorizontal)
        for (sample, needles) in edgeSamples {
            let sampleMarks = try needles.map { try range(of: $0, in: sample) }
            let exact = MarkedName.nameWidth(sample, marks: sampleMarks, font: font)
            let lineWidth = MarkedName.Line(sample, marks: sampleMarks, attributes: attrs, padding: defaultPadding)
                .width
            #expect(exact == lineWidth, "nameWidth mismatch for \(sample)")
            let unclipped = MarkedName.fitName(
                sample, marks: sampleMarks, attributes: attrs, padding: defaultPadding, room: exact)
            #expect(unclipped.text.string == sample, "unexpected truncation at exact width for \(sample)")
            for target: CGFloat in [40, 80, 120, 155, 200] {
                for pad: CGFloat in [0, defaultPadding, padding] {
                    let fitted = MarkedName.fitName(
                        sample, marks: sampleMarks, attributes: attrs, padding: pad, room: target)
                    if fitted.text.string != ShortenedName.ellipsis {
                        #expect(fitted.width <= target, "\(sample) pad=\(pad) room=\(target) width=\(fitted.width)")
                    }
                }
            }
        }

        // 9. Mixed-direction filename whose shortened form removes all RTL text retains LTR mark padding and fits room.
        let mixedRTL = "prefix_latin_ملف طويل جدا باللغة العربية لا يتسع في سطر واحد_suffix_end.pdf"
        let mixedMarks = [try range(of: "prefix", in: mixedRTL), try range(of: "pdf", in: mixedRTL)]
        let mixedFit = MarkedName.fitName(mixedRTL, marks: mixedMarks, attributes: attrs, padding: padding, room: 110)
        #expect(mixedFit.text.string.contains(ShortenedName.ellipsis))
        #expect(!mixedFit.text.string.unicodeScalars.contains { (0x0600...0x06FF).contains($0.value) })
        #expect(!mixedFit.usesGlyphSpans)
        #expect(mixedFit.padding == padding)
        #expect(mixedFit.width <= 110)

        // 10. Half-point room with an RTL filename never returns a non-ellipsis line wider than room.
        let shortRTL = "ملف.pdf"
        let shortRTLMarks = [try range(of: "pdf", in: shortRTL)]
        let halfPointFit = MarkedName.fitName(
            shortRTL, marks: shortRTLMarks, attributes: attrs, padding: defaultPadding, room: 47.5)
        #expect(halfPointFit.width <= 47.5)

        // 11. Shortened LTR filename containing a tab keeps letters that fit beside the tab after exact shaping.
        let tabbed = "ab\tc.txt"
        let tabbedMarks = [try range(of: "txt", in: tabbed)]
        let tabbedFit = MarkedName.fitName(
            tabbed, marks: tabbedMarks, attributes: attrs, padding: defaultPadding, room: 54)
        #expect(tabbedFit.text.string == "ab\(ShortenedName.ellipsis)c.txt")
        #expect(tabbedFit.width <= 54)
    }

    // Two-line wrapping (Icons view and two-line Filmstrip captions): line 1 stays fixed (ellipsis never pulled onto
    // line 1), embedded newlines stay within 2 lines, and line 2 middle-shortens like Finder.
    @Test func twoLineFitPreservesLineOneHandlesNewlinesAndMatchesFinderIconView() {
        let iconWidth = DesignTokens.iconGrid.labelTextWidth
        let fontSize = DesignTokens.iconGrid.labelFontSize
        let cases = [
            "a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.log",
            "a b c d e f g h j k l m n o p q r s t u w z a b c d e f g.logloglogloglog",
            "a really long folder name that doesnt fit into a single line.log",
            "some other filenamethatdoesnthavespaces.log",
            "That gives you two clean options copy 4.loglog",
            "very_long_single_word_without_any_spaces_at_all_1234567890.swift",
        ]
        for sample in cases {
            let fitted = IconLabelText.fitLines(name: sample, fontSize: fontSize, textWidth: iconWidth)
            #expect(fitted.lines.count == 2, "expected 2 lines for \(sample), got \(fitted.lines)")
            #expect(!fitted.lines[0].contains("…"), "ellipsis pulled onto line 1 for \(sample): \(fitted.lines)")
            #expect(fitted.lines[1].contains("…"), "expected line 2 middle ellipsis for \(sample), got \(fitted.lines)")
            #expect(
                !fitted.lines[1].contains(" …") && !fitted.lines[1].contains("… "),
                "space touching ellipsis in \(fitted.lines[1])")
        }

        // Regression: short first line before a long wrapped word must NOT pull the ellipsis up onto line 1,
        // both in Icons (`lines`) and in Filmstrip (`multilineText`).
        let pullUp = "Hi abcdefghijklmnopqrstuvwxyz a b c d e f g h i j k l m n o.txt"
        let pullFit = IconLabelText.fitLines(name: pullUp, fontSize: 13, textWidth: 100)
        #expect(pullFit.lines.count == 2)
        #expect(pullFit.lines[0] == "Hi ")
        #expect(!pullFit.lines[0].contains("…"))
        #expect(pullFit.lines[1].contains("…") && pullFit.lines[1].hasSuffix(".txt"))
        let filmstripParagraph = NSMutableParagraphStyle()
        filmstripParagraph.lineBreakMode = .byWordWrapping
        let storage = NSTextStorage(
            string: pullFit.multilineText,
            attributes: [.font: ThemeFonts.sans(13), .paragraphStyle: filmstripParagraph])
        let manager = NSLayoutManager()
        let container = NSTextContainer(size: NSSize(width: 100, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        manager.addTextContainer(container)
        storage.addLayoutManager(manager)
        manager.ensureLayout(for: container)
        var renderedLines: [String] = []
        let glyphs = manager.glyphRange(for: container)
        manager.enumerateLineFragments(forGlyphRange: glyphs) { _, _, _, range, _ in
            let charRange = manager.characterRange(forGlyphRange: range, actualGlyphRange: nil)
            renderedLines.append((pullFit.multilineText as NSString).substring(with: charRange))
        }
        #expect(renderedLines.count == 2)
        #expect(!renderedLines[0].contains("…"))
        #expect(renderedLines[1].contains("…") && renderedLines[1].hasSuffix(".txt"))

        // Regression: embedded newlines never escape the 2-line limit and keep the suffix visible & marks aligned.
        let hardBreaks = "a\nb\nc.jpg"
        let hardFit = IconLabelText.fitLines(name: hardBreaks, fontSize: 11, textWidth: 80)
        #expect(hardFit.lines.count == 2)
        #expect(hardFit.lines[0] == "a\n")
        #expect(hardFit.lines[1] == "b c.jpg")
        #expect(hardFit.multilineText == "a\nb c.jpg")
        let jpgRange = (hardBreaks as NSString).range(of: "c.jpg")
        #expect(
            hardFit.mapMarks([HighlightRange(start: jpgRange.location, end: jpgRange.location + jpgRange.length)])
                == [HighlightRange(start: 4, end: 9)])

        let longHardBreaks = "a\nvery long second line\nand third line_154928.jpg"
        let longHardFit = IconLabelText.fitLines(name: longHardBreaks, fontSize: 11, textWidth: 80)
        #expect(longHardFit.lines.count == 2)
        #expect(longHardFit.lines[0] == "a\n")
        #expect(longHardFit.lines[1].contains("…") && longHardFit.lines[1].hasSuffix(".jpg"))

        // NEL (U+0085) and CRLF in remainder are flattened 1-for-1 in UTF-16 units so Filmstrip stays on 2 lines.
        let nelBreaks = "a\nb\u{0085}c.jpg"
        let nelFit = IconLabelText.fitLines(name: nelBreaks, fontSize: 11, textWidth: 80)
        #expect(nelFit.lines == ["a\n", "b c.jpg"])
        #expect(nelFit.multilineText == "a\nb c.jpg")
        let crlfBreaks = "a\r\nb\r\nc.jpg"
        let crlfFit = IconLabelText.fitLines(name: crlfBreaks, fontSize: 11, textWidth: 80)
        #expect(crlfFit.lines.count == 2)
        #expect(crlfFit.lines[1] == "b  c.jpg")
        #expect(crlfFit.joinedText.utf16.count == crlfBreaks.utf16.count)

        // Works with firstLineIndent (tag dots on line 1) keeping line 1 intact and ellipsis on line 2.
        let indented = IconLabelText.fitLines(
            name: "Panorama of the Miradouro da Senhora do Monte at sunset.jpeg",
            fontSize: fontSize, textWidth: iconWidth, firstLineIndent: 18)
        #expect(indented.lines.count == 2)
        #expect(!indented.lines[0].contains("…"))
        #expect(indented.lines[1].contains("…") && indented.lines[1].hasSuffix(".jpeg"))

        // Filmstrip two-line font size (11 pt) at narrow thumbnail widths.
        let filmstrip = IconLabelText.fitLines(
            name: "2021_09_05_Panorama_Miradouro_da_Senhora_do_Monte_154928.ARW", fontSize: 11, textWidth: 68)
        #expect(filmstrip.lines.count == 2)
        #expect(!filmstrip.lines[0].contains("…"))
        #expect(filmstrip.lines[1].contains("…") && filmstrip.lines[1].hasSuffix(".ARW"))
    }
}
