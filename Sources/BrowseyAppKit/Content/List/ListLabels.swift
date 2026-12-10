// The text of the List view's cells: laid out by hand, with no inset, drawn in the theme's fonts
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// A line of text in a cell. The text starts at the left edge of its frame, and the pointer
/// goes through it to the row.
class ListLabel: NSTextField {
    override class var cellClass: AnyClass? {
        get { ThemedTextCell.self }
        set {}
    }

    init() {
        super.init(frame: .zero)
        isEditable = false
        isSelectable = false
        isBordered = false
        drawsBackground = false
        focusRingType = .none
        usesSingleLineMode = true
        lineBreakMode = .byTruncatingTail
        cell?.wraps = false
        cell?.isScrollable = false
        cell?.truncatesLastVisibleLine = true
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// The height one line of the text takes: the font's own line (ascent, descent and leading).
    var lineHeight: CGFloat {
        guard let font else { return 0 }
        return font.ascender - font.descender + font.leading
    }

    /// The width the text takes on one line.
    var textWidth: CGFloat {
        guard let font else { return 0 }
        return (stringValue as NSString).size(withAttributes: [.font: font]).width
    }
}

/// A line of text in a List row: drawn whole into its layer's picture (`PictureLabel`), once each time what it shows
/// changes. Drawn by AppKit as a text field, the row's text was drawn a strip at a time as each row scrolled in, and
/// took most of a frame of the scroll. The text starts at the left edge, in the middle of the view's height, and ends
/// in an ellipsis where the column is too narrow. What else was measured for the List's rows is in
/// `docs/records/list-and-icons-text/`.
class RowTextLabel: PictureLabel {
    /// Where the text sits in the view's width: the size ends at its column's right edge.
    var alignment = NSTextAlignment.left {
        didSet { if alignment != oldValue { needsDisplay = true } }
    }

    override func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        guard let font else { return nil }
        return LabelPictureKey(
            kind: .rowText, width: width, height: height, scaleBits: Double(scale).bitPattern,
            appearance: appearance, spaceHash: spaceHash, font: font,
            textColor: LabelColorStamp(textColor ?? .labelColor), pillColor: nil,
            alignment: alignment.rawValue, firstLineIndentBits: 0, lines: [StoredName(stringValue)])
    }

    override func drawDirectly(in context: CGContext) -> Bool {
        guard let font else { return true }
        let y = (bounds.height - lineHeight) / 2
        LabelPictures.drawCoreTextLine(
            stringValue, in: context, x: 0, baselineY: y + font.ascender, maxWidth: bounds.width,
            font: font, color: textColor ?? .labelColor, alignment: alignment, truncateTail: true)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let font else { return }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        (stringValue as NSString).draw(
            with: NSRect(x: 0, y: (bounds.height - lineHeight) / 2, width: bounds.width, height: lineHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: font, .foregroundColor: textColor ?? NSColor.labelColor, .paragraphStyle: paragraph])
    }

    /// Where a line of text goes in a row `height` high: as wide as given, on whole pixels, from the pixel above the
    /// centred line to as far from the bottom, so the line is centred in it as in the row, and the picture is the
    /// view's size exactly. The text itself is drawn on the next whole pixel down, under a pixel lower than centred.
    static func lineFrame(x: CGFloat, width: CGFloat, height: CGFloat, lineHeight: CGFloat, scale: CGFloat) -> NSRect {
        let top = ((height - lineHeight) / 2 * scale).rounded(.down) / scale
        return PictureLabel.onWholePixels(
            NSRect(x: x, y: top, width: width, height: max(0, height - 2 * top)), scale: scale)
    }
}

/// The name of a file: shortened in the middle like Finder when the column is too narrow. Holds the whole name and
/// draws it itself.
final class NameLabel: RowTextLabel {
    /// What a search matched, in the whole name; underlined instead of boxed on a selected row.
    var marks: [HighlightRange] = [] {
        didSet {
            guard marks != oldValue else { return }
            invalidateTextWidth()
            needsDisplay = true
        }
    }
    var marksUnderlined = false {
        didSet { if marksUnderlined != oldValue { needsDisplay = true } }
    }

    override func measureTextWidth() -> CGFloat {
        MarkedName.nameWidth(stringValue, marks: marks, font: font)
    }

    override func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        guard marks.isEmpty, let font else { return nil }
        return LabelPictureKey(
            kind: .listName, width: width, height: height, scaleBits: Double(scale).bitPattern,
            appearance: appearance, spaceHash: spaceHash, font: font,
            textColor: LabelColorStamp(textColor ?? .labelColor), pillColor: nil,
            alignment: NSTextAlignment.left.rawValue, firstLineIndentBits: 0, lines: [StoredName(stringValue)])
    }

    override func drawDirectly(in context: CGContext) -> Bool {
        guard marks.isEmpty else { return false }
        let font = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color = textColor ?? .labelColor
        let single = ShortenedName.singleLine(stringValue)
        let shown = TextShortening.shorten(single, maxWidth: Double(bounds.width), font: font)
        let y = (bounds.height - lineHeight) / 2
        LabelPictures.drawCoreTextLine(
            shown, in: context, x: 0, baselineY: y + font.ascender, maxWidth: bounds.width,
            font: font, color: color)
        return true
    }

    override func draw(_ dirtyRect: NSRect) {
        let font = font ?? NSFont.systemFont(ofSize: NSFont.systemFontSize)
        let color = textColor ?? .labelColor
        MarkedName.drawName(
            stringValue, ranges: marks, in: bounds, of: self,
            lineHeight: lineHeight, font: font, color: color, underlined: marksUnderlined)
    }
}

/// What a search result's folder shows in its column: whole and from the left when it fits; otherwise it loses its
/// start, whole characters at a time, and what is left ends flush with the right edge after an ellipsis.
@MainActor
enum FolderColumnText {
    struct Fit: Equatable {
        var text: String
        var isCut: Bool
    }

    static func fit(_ text: String, width: CGFloat, font: NSFont) -> Fit {
        func measure(_ string: String) -> CGFloat { (string as NSString).size(withAttributes: [.font: font]).width }
        if measure(text) <= width { return Fit(text: text, isCut: false) }
        let characters = Array(text)
        var low = 0
        var high = characters.count
        // The most characters kept from the end that fit beside the ellipsis.
        while low < high {
            let middle = (low + high + 1) / 2
            if measure("…" + String(characters.suffix(middle))) <= width { low = middle } else { high = middle - 1 }
        }
        return Fit(text: "…" + String(characters.suffix(low)), isCut: true)
    }
}

/// The folder of a search result; it holds the whole label, and draws what fits.
final class FolderColumnLabel: RowTextLabel {
    override func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        nil
    }

    override func drawDirectly(in context: CGContext) -> Bool {
        false
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let font else { return }
        let fit = FolderColumnText.fit(stringValue, width: bounds.width, font: font)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = fit.isCut ? .right : .left
        paragraph.lineBreakMode = .byClipping
        // Slack past the left edge, so the fit above isn't cut again where its measure and the drawing differ.
        let slack = TextBoxCell.slack
        (fit.text as NSString).draw(
            with: NSRect(
                x: fit.isCut ? -slack : 0, y: (bounds.height - lineHeight) / 2,
                width: bounds.width + slack, height: lineHeight),
            options: [.usesLineFragmentOrigin],
            attributes: [
                .font: font, .foregroundColor: textColor ?? NSColor.labelColor, .paragraphStyle: paragraph,
            ])
    }
}

/// The fonts of the List's rows and header.
@MainActor
enum ListFonts {
    /// A row's text: the name size, with tabular figures, so the digits line up in a column.
    static func row(_ layout: DetailsLayout) -> NSFont {
        NSFont.monospacedDigitSystemFont(ofSize: CGFloat(layout.cellFontSize), weight: .regular)
    }

    /// Permissions: the monospace font, at the row's size.
    static func permissions(_ layout: DetailsLayout) -> NSFont {
        NSFont.monospacedSystemFont(ofSize: CGFloat(layout.cellFontSize), weight: .regular)
    }

    /// A column title; the one the list is sorted by is semibold.
    static func header(_ layout: DetailsLayout, active: Bool) -> NSFont {
        ThemeFonts.sans(layout.headerFontSize, active ? .semibold : .regular)
    }
}

/// The Tags cell: each tag's dot and its name, one after another with commas, as Finder's Tags column has them. A tag
/// without a color has a ring in the text's color; the text ends in an ellipsis where the column is too narrow.
final class TagsLabel: RowTextLabel {
    var tags: [FinderTag] = [] {
        didSet {
            guard tags != oldValue else { return }
            invalidateTextWidth()
            needsDisplay = true
        }
    }

    static let dotDiameter: CGFloat = 8
    /// The space after a dot, before its name.
    static let dotGap: CGFloat = 4

    override func measureTextWidth() -> CGFloat {
        guard let font else { return 0 }
        return Self.text(tags, font: font, color: textColor ?? .labelColor).size().width
    }

    override func pictureCacheKey(
        width: Int, height: Int, scale: CGFloat, appearance: String, spaceHash: Int
    ) -> LabelPictureKey? {
        nil
    }

    override func drawDirectly(in context: CGContext) -> Bool {
        false
    }

    override func draw(_ dirtyRect: NSRect) {
        guard !tags.isEmpty, let font else { return }
        let text = Self.text(tags, font: font, color: textColor ?? .labelColor)
        let y = (bounds.height - lineHeight) / 2
        text.draw(
            with: NSRect(x: 0, y: y, width: bounds.width, height: lineHeight),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }

    /// The cell's text: dots drawn at the time they are drawn, so they take the appearance they are drawn in.
    static func text(_ tags: [FinderTag], font: NSFont, color: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        let attributes: [NSAttributedString.Key: Any] = [
            .font: font, .foregroundColor: color, .paragraphStyle: paragraph,
        ]
        let result = NSMutableAttributedString()
        for (index, tag) in tags.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: ", ", attributes: attributes)) }
            // The dot and the space after it, one picture: a kern after an attachment isn't kept.
            let attachment = NSTextAttachment()
            attachment.image = dot(tag.color, ring: color)
            attachment.bounds = NSRect(
                x: 0, y: (font.capHeight - dotDiameter) / 2, width: dotDiameter + dotGap, height: dotDiameter)
            let dot = NSMutableAttributedString(attachment: attachment)
            dot.addAttributes(attributes, range: NSRange(location: 0, length: dot.length))
            result.append(dot)
            result.append(NSAttributedString(string: tag.name, attributes: attributes))
        }
        return result
    }

    private static func dot(_ color: FinderTagColor?, ring: NSColor) -> NSImage {
        NSImage(size: NSSize(width: dotDiameter + dotGap, height: dotDiameter), flipped: false) { _ in
            let rect = NSRect(x: 0, y: 0, width: dotDiameter, height: dotDiameter)
            if let color {
                color.dotColor.setFill()
                NSBezierPath(ovalIn: rect).fill()
            } else {
                ring.withAlphaComponent(0.7).setStroke()
                let path = NSBezierPath(ovalIn: rect.insetBy(dx: 0.75, dy: 0.75))
                path.lineWidth = 1.5
                path.stroke()
            }
            return true
        }
    }
}
