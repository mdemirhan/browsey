// A marked name drawn whole is drawn as AppKit drew it, or, where AppKit placed it otherwise (a glyph taller than the
// font, the foot of a descender), as the same name unmarked is
import AppKit
import BrowseyFoundation
import CoreText
import Testing

@testable import BrowseyAppKit

// One at a time: each draws through the main thread's graphics context, which another test would share.
@MainActor
@Suite(.serialized) struct MarkedNameDrawingTests {
    static let font = NSFont.systemFont(ofSize: 12)
    static let padding: CGFloat = 1

    /// Names of every kind of text a name holds: plain, accents in both spellings, ligatures, wide characters, emoji
    /// sequences, combining stacks, right to left alone and with a left-to-right extension, a tab, a long one.
    static let names = [
        "IMG_4021.JPG", "office affine ffl.txt", "café.txt", "cafe\u{0301}.txt", "İstanbul Gezi Planı.pages",
        "東京の写真 001.heic", "👨‍👩‍👧 family 🎉.png", "x\u{0327}\u{0302} combining.txt", "שלום עולם.txt",
        "مرحبا بالعالم.pdf", "abc שלום def.jpg", "a\tb tabbed.txt", "Zoë – résumé final (2).pdf",
        "-Users-demo-src-swiftproj-browsey--claude-worktrees-code-audit-followup-9419c2", "i", "",
    ]

    /// Names with no glyph taller than the font's ascent, which AppKit and Core Text place on the same baseline.
    static let plainNames = [
        "IMG_4021.JPG", "office affine ffl.txt", "café.txt", "cafe\u{0301}.txt", "İstanbul Gezi Planı.pages",
        "東京の写真 001.heic", "שלום עולם.txt", "abc שלום def.jpg", "Zoë – résumé final (2).pdf",
        "-Users-demo-src-swiftproj-browsey--claude-worktrees-code-audit-followup-9419c2", "a\tb tabbed.txt",
    ]

    /// Every match a filter of `letters` can mark in `name`: at its start, middle and end, several, the whole name.
    static func markSets(_ name: String) -> [[HighlightRange]] {
        let length = (name as NSString).length
        guard length > 0 else { return [[]] }
        var sets: [[HighlightRange]] = [
            [HighlightRange(start: 0, end: 1)], [HighlightRange(start: length - 1, end: length)],
            [HighlightRange(start: 0, end: length)],
        ]
        if length > 4 {
            let middle = (name as NSString).rangeOfComposedCharacterSequence(at: length / 2)
            sets.append([HighlightRange(start: middle.location, end: middle.location + middle.length)])
            sets.append([HighlightRange(start: 0, end: 2), HighlightRange(start: length - 2, end: length)])
        }
        return sets
    }

    /// `body` drawn in a flipped context at two pixels to the point, as the labels' pictures are, and its bytes.
    func pixels(width: Int = 360, height: Int = 24, _ body: () -> Void) throws -> [UInt8] {
        let space = try #require(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try #require(
            CGContext(
                data: nil, width: width * 2, height: height * 2, bitsPerComponent: 8, bytesPerRow: width * 8,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue))
        context.translateBy(x: 0, y: CGFloat(height * 2))
        context.scaleBy(x: 2, y: -2)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(cgContext: context, flipped: true)
        body()
        NSGraphicsContext.restoreGraphicsState()
        let data = try #require(context.data)
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: width * height * 16))
    }

    /// How AppKit drew a line whole before: its text in a box from `x`, on the same baseline, but clipped as a name
    /// with no marks is, 2 points past the font's ascent and descent. AppKit clipped a marked line to its box exactly,
    /// which took the last row of pixels off a descender where the box's foot crossed it; unmarked names never lost it,
    /// and now marked ones keep it too.
    func drawnByAppKit(_ line: MarkedName.Line, at origin: NSPoint, width: CGFloat, lineHeight: CGFloat) {
        let copy = NSMutableAttributedString(attributedString: line.text)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .left
        paragraph.lineBreakMode = .byClipping
        copy.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: copy.length))
        let x = origin.x + line.leading
        let width = max(0, width - line.leading)
        guard let context = NSGraphicsContext.current?.cgContext, width > 0 else { return }
        context.saveGState()
        context.clip(to: CGRect(x: x, y: origin.y - 2, width: width, height: lineHeight + 4))
        copy.draw(
            with: NSRect(x: x, y: origin.y, width: width, height: lineHeight + 2), options: [.usesLineFragmentOrigin])
        context.restoreGState()
    }

    // A marked line drawn whole, of a name with no glyph taller than the font, has the pixels AppKit drew it with, in
    // any color and appearance, with the marks' room, cut off at its width; only its foot is clipped as an unmarked
    // name's is.
    @Test(arguments: [NSAppearance.Name.aqua, .darkAqua])
    func aLineDrawnWholeIsDrawnAsAppKitDrewIt(appearance: NSAppearance.Name) async throws {
        let lineHeight = Self.font.ascender - Self.font.descender
        let look = try #require(NSAppearance(named: appearance))
        for name in Self.plainNames {
            var failure: Error?
            look.performAsCurrentDrawingAppearance {
                do { try drawnAsAppKitDrewIt(name, lineHeight: lineHeight) } catch { failure = error }
            }
            if let failure { throw failure }
            await Task.yield()
        }
    }

    func drawnAsAppKitDrewIt(_ name: String, lineHeight: CGFloat) throws {
        for color in [
            NSColor.labelColor, .white, .systemRed, NSColor(srgbRed: 0.2, green: 0.5, blue: 0.9, alpha: 0.7),
        ] {
            for marks in Self.markSets(name) {
                let line = MarkedName.Line(
                    name, marks: marks, attributes: [.font: Self.font, .foregroundColor: color],
                    padding: Self.padding)
                for width in [line.width, (line.width / 2).rounded()] {
                    let origin = NSPoint(x: 3, y: 2)
                    let now = try pixels {
                        MarkedName.draw(
                            line, at: origin, width: width, lineHeight: lineHeight, font: Self.font,
                            truncates: false, in: NSView())
                    }
                    let before = try pixels {
                        drawMarks(line, at: origin, width: width)
                        drawnByAppKit(line, at: origin, width: width, lineHeight: lineHeight)
                    }
                    #expect(now == before, "\(name) \(marks) \(color) width \(width)")
                    let narrow = try pixels {
                        MarkedName.draw(
                            line, at: origin, width: line.leading, lineHeight: lineHeight, font: Self.font,
                            truncates: false, in: NSView())
                    }
                    let narrowBefore = try pixels {
                        drawMarks(line, at: origin, width: line.leading)
                        drawnByAppKit(line, at: origin, width: line.leading, lineHeight: lineHeight)
                    }
                    #expect(narrow == narrowBefore, "\(name) \(marks) no room past the marks' own")
                }
            }
        }
    }

    /// The marks' boxes as `MarkedName.draw` draws them.
    func drawMarks(_ line: MarkedName.Line, at origin: NSPoint, width: CGFloat) {
        MarkedName.markColor.setFill()
        let clipRight = origin.x + width
        for mark in line.marks {
            for span in line.visualSpans(for: mark) {
                let left = max(origin.x, origin.x + span.left - line.padding)
                let right = min(clipRight, origin.x + span.right)
                guard right > left else { continue }
                let rect = NSRect(
                    x: left, y: origin.y, width: right - left, height: Self.font.ascender - Self.font.descender)
                let radius = CGFloat(DesignTokens.radii.xs)
                NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            }
        }
    }

    // A name drawn whole sits where it sits unmarked, emoji and stacked accents included, so it doesn't move as a
    // filter comes to mark it.
    @Test func aLineDrawnWholeSitsWhereTheNameUnmarkedDoes() throws {
        let lineHeight = Self.font.ascender - Self.font.descender
        for name in Self.names where !name.isEmpty && !name.contains("\t") {
            let line = MarkedName.Line(
                name, marks: [], attributes: [.font: Self.font, .foregroundColor: NSColor.labelColor], padding: 0)
            let origin = NSPoint(x: 3, y: 2)
            let width = line.width
            let marked = try pixels {
                MarkedName.draw(
                    line, at: origin, width: width, lineHeight: lineHeight, font: Self.font,
                    truncates: false, in: NSView())
            }
            let unmarked = try pixels {
                guard let context = NSGraphicsContext.current?.cgContext else { return }
                LabelPictures.drawCoreTextLine(
                    name, in: context, x: origin.x, baselineY: origin.y + Self.font.ascender, maxWidth: width,
                    font: Self.font, color: .labelColor)
            }
            #expect(marked == unmarked, "\(name)")
        }
    }
}
