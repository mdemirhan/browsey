import AppKit
import BrowseyFoundation

/// One side of a conflict in the review: "Pasting" or "Already there" with its tags beside it ("newer", "larger",
/// "same size and date"), then what the item is ("2.1 MB · today, 9:02 AM"), in a card with a light edge, as the
/// alert during a paste draws its two.
@MainActor
final class ReviewFactCard: NSView, ThemeApplying {
    let label = ThemedText { _ in NSAttributedString() }
    let value: ThemedText
    private(set) var tags: [ReviewTagPill] = []
    private var theme = AppearanceModel.shared.theme
    private static let labelFont = ThemeFonts.sans(DesignTokens.typeScale.small, .semibold)
    private static let valueFont = ThemeFonts.sans(DesignTokens.typeScale.body)

    override init(frame: NSRect) {
        value = ThemedText(wrapping: true) { _ in NSAttributedString() }
        super.init(frame: frame)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityIdentifier("reviewSheet.row.fact")
        label.setAccessibilityIdentifier("reviewSheet.row.fact.label")
        value.setAccessibilityIdentifier("reviewSheet.row.fact.value")
        label.lineBreakMode = .byTruncatingTail
        addSubview(label)
        addSubview(value)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    private var fact: ReviewFact?

    /// Shows `fact`; the same one again changes nothing, as a row's facts don't change with its choice.
    func set(_ fact: ReviewFact) {
        guard fact != self.fact else { return }
        self.fact = fact
        let text = fact.label
        label.content = { theme in singleLineText([(text, Self.labelFont, theme.palette.textSecondary)]) }
        let shown = fact.text
        value.content = { theme in
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            return NSAttributedString(
                string: shown,
                attributes: [
                    .font: Self.valueFont, .foregroundColor: NSColor(theme.palette.textPrimary),
                    .paragraphStyle: paragraph,
                ])
        }
        for tag in tags { tag.removeFromSuperview() }
        tags = fact.tags.map { ReviewTagPill($0, good: fact.tag != ReviewFact.sameTag) }
        for tag in tags { addSubview(tag) }
        let description = ([fact.label] + fact.tags).joined(separator: ", ")
        setAccessibilityLabel("\(description): \(fact.text)")
        needsLayout = true
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    private var insets: NSSize {
        NSSize(
            width: CGFloat(CopyPasteSheetLayout.border + CopyPasteSheetLayout.factCardPaddingX),
            height: CGFloat(CopyPasteSheetLayout.border + CopyPasteSheetLayout.factCardPaddingY))
    }

    /// As tall as a tag whether the card has one or not, so the values of two cards side by side line up.
    private var labelLineHeight: CGFloat {
        max(ceil(label.height(forWidth: 10_000)), CGFloat(CopyPasteSheetLayout.tagHeight))
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let inner = max(1, width - 2 * insets.width)
        return 2 * insets.height + labelLineHeight + CGFloat(CopyPasteSheetLayout.cardInnerGap)
            + ceil(value.height(forWidth: inner))
    }

    override func layout() {
        super.layout()
        let inner = max(0, bounds.width - 2 * insets.width)
        let line = labelLineHeight
        var y = insets.height
        // The tags go right after the label; the label gives way to them where the card is narrow.
        let tagsWidth = tags.reduce(0) { $0 + $1.intrinsicContentSize.width + CGFloat(CopyPasteSheetLayout.tagGap) }
        let labelWidth = min(label.naturalWidth, max(0, inner - tagsWidth))
        let labelHeight = ceil(label.height(forWidth: 10_000))
        label.frame = NSRect(x: insets.width, y: y + (line - labelHeight) / 2, width: labelWidth, height: labelHeight)
        var x = insets.width + labelWidth
        for tag in tags {
            let size = tag.intrinsicContentSize
            x += CGFloat(CopyPasteSheetLayout.tagGap)
            tag.frame = NSRect(x: x, y: y + (line - size.height) / 2, width: size.width, height: size.height)
            x += size.width
        }
        y += line + CGFloat(CopyPasteSheetLayout.cardInnerGap)
        value.frame = NSRect(x: insets.width, y: y, width: inner, height: ceil(value.height(forWidth: inner)) + 1)
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = CGFloat(DesignTokens.radii.menu)
        let half = CGFloat(CopyPasteSheetLayout.border) / 2
        let edge = NSBezierPath(roundedRect: bounds.insetBy(dx: half, dy: half), xRadius: radius, yRadius: radius)
        edge.lineWidth = CGFloat(CopyPasteSheetLayout.border)
        NSColor(theme.palette.borderLight).setStroke()
        edge.stroke()
    }
}

/// A tag beside a card's label: "newer" and "larger" in green, "same size and date" in gray.
@MainActor
final class ReviewTagPill: NSView, ThemeApplying {
    let text: String
    /// Green: the side it is on is the newer or the larger. Gray: the two look the same.
    let good: Bool
    private var theme = AppearanceModel.shared.theme
    private static let font = ThemeFonts.sans(DesignTokens.typeScale.small, .medium)

    init(_ text: String, good: Bool) {
        self.text = text
        self.good = good
        super.init(frame: .zero)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override var intrinsicContentSize: NSSize {
        let size = (text as NSString).size(withAttributes: [.font: Self.font])
        return NSSize(
            width: ceil(size.width) + 2 * CGFloat(CopyPasteSheetLayout.tagPaddingX),
            height: CGFloat(CopyPasteSheetLayout.tagHeight))
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    /// The green of the system, darker on a light background so the word reads.
    private var ink: NSColor {
        guard good else { return NSColor(theme.palette.textSecondary) }
        return theme.isDark ? .systemGreen : NSColor.systemGreen.shadow(withLevel: 0.35) ?? .systemGreen
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = CGFloat(DesignTokens.radii.xs)
        let fill =
            good ? NSColor.systemGreen.withAlphaComponent(0.16) : NSColor(theme.palette.neutralInk.withAlpha(0.08))
        fill.setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
        let attributes: [NSAttributedString.Key: Any] = [.font: Self.font, .foregroundColor: ink]
        let size = (text as NSString).size(withAttributes: attributes)
        (text as NSString).draw(
            at: NSPoint(x: CGFloat(CopyPasteSheetLayout.tagPaddingX), y: (bounds.height - size.height) / 2),
            withAttributes: attributes)
    }
}

/// The outcome line's symbol and color, by the row's choice: what happens to the item, at a glance.
enum ReviewOutcomeLook {
    case replace, merge, keepBoth, leftOut, none

    init(_ choice: CopyPasteChoice?) {
        switch choice {
        case .overwrite: self = .replace
        case .merge: self = .merge
        case .keepBoth: self = .keepBoth
        case .skip: self = .leftOut
        case nil: self = .none
        }
    }

    var symbol: String? {
        switch self {
        case .replace: "trash"
        case .merge: "arrow.triangle.merge"
        case .keepBoth: "plus.square.on.square"
        case .leftOut: "minus.circle"
        case .none: nil
        }
    }

    /// The words' color: Merge's are the text's own, as words in the accent read as a link; its symbol keeps it.
    @MainActor func textColor(_ theme: Theme) -> NSColor {
        self == .merge ? NSColor(theme.palette.textPrimary) : color(theme)
    }

    /// The symbol's color.
    @MainActor func color(_ theme: Theme) -> NSColor {
        switch self {
        case .replace: NSColor(theme.palette.danger)
        case .merge: NSColor(theme.accent.solid)
        case .keepBoth: theme.isDark ? .systemGreen : NSColor.systemGreen.shadow(withLevel: 0.35) ?? .systemGreen
        case .leftOut, .none: NSColor(theme.palette.textSecondary)
        }
    }
}
