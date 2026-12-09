import AppKit
import BrowseyFoundation
import CoreText

/// What a search matched, drawn in a name: a yellow box behind the text (`<mark>`), or on a selected item an underline
/// instead, which keeps the name's contrast.
@MainActor
enum MarkedName {
    private static var layout: SearchLayout { .standard }

    private static let clippingParagraph: NSParagraphStyle = {
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byClipping
        return paragraph
    }()

    static var markColor: NSColor {
        let layout = layout
        return NSColor(
            srgbRed: layout.markRed / 255, green: layout.markGreen / 255, blue: layout.markBlue / 255,
            alpha: layout.markAlpha)
    }

    /// One line of text and its marks, measured with the marks' padding (which takes room, as inline padding does).
    struct Line {
        let text: NSAttributedString
        let marks: [HighlightRange]
        /// The room before the first character, when a mark starts a left-to-right line.
        let leading: CGFloat
        let padding: CGFloat
        /// Whether the shaped line contains any right-to-left or non-monotonic run; when true, mark rectangles are read
        /// directly from the shaped Core Text runs rather than logical prefix widths.
        let usesGlyphSpans: Bool
        private let shapedLine: CTLine?

        init(_ string: String, marks: [HighlightRange], attributes: [NSAttributedString.Key: Any], padding: CGFloat) {
            let base = NSAttributedString(string: string, attributes: attributes)
            let baseLine = string.isEmpty ? nil : CTLineCreateWithAttributedString(base as CFAttributedString)
            let complexOrder = baseLine.map { TextShortening.hasComplexGlyphOrder($0) } ?? false
            usesGlyphSpans = complexOrder

            if complexOrder {
                text = base
                self.marks = marks
                leading = 0
                self.padding = 0
                shapedLine = baseLine
                return
            }

            let made = NSMutableAttributedString(attributedString: base)
            let units = string as NSString
            func addKern(at index: Int) {
                guard index >= 0, index < units.length else { return }
                let range = units.rangeOfComposedCharacterSequence(at: index)
                let current = (made.attribute(.kern, at: range.location, effectiveRange: nil) as? CGFloat) ?? 0
                made.addAttribute(.kern, value: current + padding, range: range)
            }
            if padding > 0 {
                for mark in marks {
                    addKern(at: mark.start - 1)
                    addKern(at: mark.end - 1)
                }
            }
            text = made
            self.marks = marks
            leading = padding > 0 && marks.first?.start == 0 ? padding : 0
            self.padding = padding
            shapedLine = nil
        }

        /// How far into a left-to-right line a unit offset is.
        func offset(_ index: Int) -> CGFloat {
            guard index > 0 else { return leading }
            let length = min(index, text.length)
            return leading + ceil(text.attributedSubstring(from: NSRange(location: 0, length: length)).size().width)
        }

        /// Visual horizontal spans `(left, right)` for `mark` relative to the line's left edge. On left-to-right lines
        /// this matches `offset(mark.start)...offset(mark.end)`; on RTL/bidirectional lines it reads glyph positions
        /// directly from the shaped Core Text runs so marks land on their visual glyphs (including mixed RTL + `.ext`).
        func visualSpans(for mark: HighlightRange) -> [(left: CGFloat, right: CGFloat)] {
            guard mark.end > mark.start else { return [] }
            guard usesGlyphSpans, let shapedLine else {
                return [(offset(mark.start), offset(mark.end))]
            }
            return Self.glyphSpans(of: mark, in: shapedLine)
        }

        var width: CGFloat {
            if usesGlyphSpans, let shapedLine {
                return ceil(CGFloat(CTLineGetTypographicBounds(shapedLine, nil, nil, nil)))
            }
            return offset(text.length)
        }

        private static func glyphSpans(of mark: HighlightRange, in line: CTLine) -> [(left: CGFloat, right: CGFloat)] {
            guard let runs = CTLineGetGlyphRuns(line) as? [CTRun] else { return [] }
            var spans: [(CGFloat, CGFloat)] = []
            for run in runs {
                let count = CTRunGetGlyphCount(run)
                guard count > 0 else { continue }
                let runRange = CTRunGetStringRange(run)
                let runStart = runRange.location
                let runEnd = runRange.location + runRange.length
                if runEnd <= mark.start || runStart >= mark.end { continue }

                var indices = [CFIndex](repeating: 0, count: count)
                CTRunGetStringIndices(run, CFRange(location: 0, length: count), &indices)
                var positions = [CGPoint](repeating: .zero, count: count)
                CTRunGetPositions(run, CFRange(location: 0, length: count), &positions)
                var advances = [CGSize](repeating: .zero, count: count)
                CTRunGetAdvances(run, CFRange(location: 0, length: count), &advances)

                // Derive logical cluster ends in UTF-16 order so LTR, RTL, and `.nonMonotonic` runs all work.
                let clusterEnd = clusterEnds(for: indices, runEnd: runEnd)

                var spanMin: CGFloat?
                var spanMax: CGFloat?
                for i in 0..<count {
                    let gStart = indices[i]
                    let gEnd = max(gStart + 1, clusterEnd[gStart] ?? runEnd)
                    if gStart < mark.end && gEnd > mark.start {
                        let left = positions[i].x
                        let right = left + advances[i].width
                        spanMin = spanMin.map { min($0, left) } ?? left
                        spanMax = spanMax.map { max($0, right) } ?? right
                    } else if let lo = spanMin, let hi = spanMax {
                        spans.append((lo, hi))
                        spanMin = nil
                        spanMax = nil
                    }
                }
                if let lo = spanMin, let hi = spanMax {
                    spans.append((lo, hi))
                }
            }
            spans.sort { $0.0 < $1.0 }
            var merged: [(CGFloat, CGFloat)] = []
            for span in spans {
                if let last = merged.last, span.0 <= last.1 + 0.5 {
                    merged[merged.count - 1].1 = max(last.1, span.1)
                } else {
                    merged.append(span)
                }
            }
            return merged
        }

        /// Logical UTF-16 cluster end for each distinct glyph string index in a run, independent of visual glyph order.
        static func clusterEnds(for indices: [CFIndex], runEnd: Int) -> [CFIndex: CFIndex] {
            let starts = Array(Set(indices)).sorted()
            var ends: [CFIndex: CFIndex] = Dictionary(minimumCapacity: starts.count)
            for (pos, start) in starts.enumerated() {
                ends[start] = pos + 1 < starts.count ? starts[pos + 1] : runEnd
            }
            return ends
        }
    }

    /// Draws `line` from `origin` in a box `width` wide; the marks behind the text, or underlines under it.
    static func draw(
        _ line: Line, at origin: NSPoint, width: CGFloat, lineHeight: CGFloat, font: NSFont, color: NSColor,
        underlined: Bool, truncates: Bool, inTheMiddle: Bool = false, in view: NSView
    ) {
        let layout = layout
        let clipRight = origin.x + width
        let boxHeight = font.ascender - font.descender
        if !underlined {
            markColor.setFill()
            for mark in line.marks {
                for span in line.visualSpans(for: mark) {
                    let left = max(origin.x, origin.x + span.left - line.padding)
                    let right = min(clipRight, origin.x + span.right)
                    guard right > left else { continue }
                    let rect = NSRect(x: left, y: origin.y, width: right - left, height: boxHeight)
                    let radius = CGFloat(DesignTokens.radii.xs)
                    NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
                }
            }
        }
        let copy = NSMutableAttributedString(attributedString: line.text)
        let fullRange = NSRange(location: 0, length: copy.length)
        if truncates {
            let paragraph = NSMutableParagraphStyle()
            paragraph.alignment = .left
            paragraph.lineBreakMode = inTheMiddle ? .byTruncatingMiddle : .byTruncatingTail
            // The marks are placed by measuring the text at its own spacing. Text cut with an ellipsis is otherwise
            // squeezed a little first, which leaves a mark far into a long name off to the right of its letters.
            paragraph.allowsDefaultTighteningForTruncation = false
            copy.addAttribute(.paragraphStyle, value: paragraph, range: fullRange)
        } else {
            copy.addAttribute(.paragraphStyle, value: clippingParagraph, range: fullRange)
        }
        let options: NSString.DrawingOptions =
            truncates ? [.usesLineFragmentOrigin, .truncatesLastVisibleLine] : [.usesLineFragmentOrigin]
        copy.draw(
            with: NSRect(
                x: origin.x + line.leading, y: origin.y,
                width: max(0, width - line.leading), height: lineHeight),
            options: options)
        guard underlined else { return }
        color.setFill()
        let baseline = origin.y + font.ascender
        for mark in line.marks {
            for span in line.visualSpans(for: mark) {
                let left = max(origin.x, origin.x + span.left)
                let right = min(clipRight, origin.x + span.right - line.padding)
                guard right > left else { continue }
                NSRect(
                    x: left, y: baseline + CGFloat(layout.underlineOffset), width: right - left,
                    height: CGFloat(layout.underlineThickness)
                ).fill()
            }
        }
    }

    /// The width `drawName` takes for `name`, marks and their padding included, rounded up to whole points.
    static func nameWidth(_ name: String, marks: [HighlightRange], font: NSFont?) -> CGFloat {
        guard let font else { return 0 }
        let single = ShortenedName.singleLine(name)
        if !marks.isEmpty {
            return Line(single, marks: marks, attributes: [.font: font], padding: CGFloat(layout.markPaddingHorizontal))
                .width
        }
        return ceil(CGFloat(TextShortening.width(single, font: font)))
    }

    /// Fits `name` and its search `marks` into `room`, shortening in the middle like Finder when it overflows and
    /// mapping the marks onto the exact split offsets (marking `"…"` when a match fell in the hidden middle).
    static func fitName(
        _ name: String, marks: [HighlightRange], attributes: [NSAttributedString.Key: Any], padding: CGFloat,
        room: CGFloat
    ) -> Line {
        let single = ShortenedName.singleLine(name)
        let font = (attributes[.font] as? NSFont) ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        if marks.isEmpty {
            let shown = TextShortening.shorten(single, maxWidth: Double(room), font: font)
            return Line(shown, marks: [], attributes: attributes, padding: 0)
        }
        let full = Line(single, marks: marks, attributes: attributes, padding: padding)
        if full.width <= room { return full }
        var bestResult: ShortenedName.Result?
        var best = Line(
            ShortenedName.ellipsis,
            marks: NameHighlight.mapToSplit(headLength: 0, tailStart: single.utf16.count, marks: marks),
            attributes: attributes, padding: padding)
        let result = ShortenedName.shortenSplit(
            single,
            maxWidth: Double(room),
            measure: { TextShortening.width($0, font: font) },
            fits: { candidate in
                let mapped =
                    candidate.wasShortened
                    ? NameHighlight.mapToSplit(
                        headLength: candidate.headUTF16, tailStart: candidate.tailUTF16, marks: marks)
                    : marks
                let line = Line(candidate.text, marks: mapped, attributes: attributes, padding: padding)
                let ok = line.width <= room
                if ok {
                    best = line
                    bestResult = candidate
                }
                return ok
            })
        if bestResult == result { return best }
        let mapped =
            result.wasShortened
            ? NameHighlight.mapToSplit(headLength: result.headUTF16, tailStart: result.tailUTF16, marks: marks)
            : marks
        return Line(result.text, marks: mapped, attributes: attributes, padding: padding)
    }

    /// Draws `name` on one line inside `bounds`, shortened in the middle like Finder when it does not fit, with any
    /// search `ranges` marked on what remains visible (or on `"…"` when hidden in the middle).
    static func drawName(
        _ name: String, ranges: [HighlightRange], in bounds: NSRect, of view: NSView,
        lineHeight: CGFloat, font: NSFont, color: NSColor, underlined: Bool, centred: Bool = false
    ) {
        let single = ShortenedName.singleLine(name)
        let y = bounds.minY + (bounds.height - lineHeight) / 2
        if ranges.isEmpty {
            let shown = TextShortening.shorten(single, maxWidth: Double(bounds.width), font: font)
            let x: CGFloat
            if centred, shown != single {
                let drawnWidth = min(bounds.width, ceil(CGFloat(TextShortening.width(shown, font: font))))
                x = bounds.minX + max(0, ((bounds.width - drawnWidth) / 2).rounded())
            } else {
                x = bounds.minX
            }
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: color, .paragraphStyle: clippingParagraph,
            ]
            (shown as NSString).draw(
                with: NSRect(x: x, y: y, width: max(0, bounds.width - (x - bounds.minX)), height: lineHeight),
                options: [.usesLineFragmentOrigin], attributes: attributes)
            return
        }
        let padding = CGFloat(layout.markPaddingHorizontal)
        let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
        let fitted = fitName(single, marks: ranges, attributes: attributes, padding: padding, room: bounds.width)
        let x: CGFloat =
            centred
            ? bounds.minX + max(0, ((bounds.width - min(bounds.width, fitted.width)) / 2).rounded())
            : bounds.minX
        draw(
            fitted, at: NSPoint(x: x, y: y), width: max(0, bounds.width - (x - bounds.minX)),
            lineHeight: lineHeight, font: font, color: color, underlined: underlined, truncates: false, in: view)
    }
}
