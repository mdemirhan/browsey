import AppKit
import BrowseyFoundation

/// Where a review row's second line puts what happens and the two sides, and the headings above the list put their
/// titles: from where a top-level item's name starts to the choices, "What happens" its own width, the two sides
/// half each of the rest.
struct ReviewColumns {
    let action: NSRect
    let from: NSRect
    let into: NSRect

    /// Where the lines under a row's name start: after the glyph column of a top-level item.
    static var textX: CGFloat {
        let layout = CopyPasteSheetLayout.self
        return CGFloat(layout.rowHorizontal + layout.glyphColumn + layout.rowColumnGap)
    }

    /// `reserve`: the width kept at the right for the rows' choices and chips, with their gaps.
    init(width: CGFloat, reserve: CGFloat) {
        let layout = CopyPasteSheetLayout.self
        let gap = CGFloat(layout.rowColumnGap)
        let x = Self.textX
        let right = max(x, width - CGFloat(layout.rowHorizontal) - reserve)
        let actionWidth = min(CGFloat(layout.actionColumn), max(0, right - x))
        action = NSRect(x: x, y: 0, width: actionWidth, height: 0)
        let rest = max(0, right - action.maxX - 2 * gap)
        from = NSRect(x: action.maxX + gap, y: 0, width: floor(rest / 2), height: 0)
        into = NSRect(x: from.maxX + gap, y: 0, width: rest - from.width, height: 0)
    }
}

/// The color of what happens to a row's item: green where it is added, gray where it is left out, blue where both
/// are kept, purple where folders are merged, red where one is replaced.
enum ReviewActionLook {
    case adding, skipping, keepingBoth, merging, replacing

    init(_ row: ReviewRow) {
        switch row.choice {
        case .overwrite: self = .replacing
        case .merge: self = .merging
        case .keepBoth: self = .keepingBoth
        case .skip: self = .skipping
        // Replace if Newer leaves an item it would replace with no choice of its own; its words say so.
        case nil: self = row.tone == .muted ? .skipping : .adding
        }
    }

    /// The system's hues, darker on a light background and lighter on a dark one, so a small word reads at 4.5:1
    /// or more on the sheet and on a row tinted for Replace.
    @MainActor func color(_ theme: Theme) -> NSColor {
        func rgb(_ light: UInt32, _ dark: UInt32) -> NSColor {
            let value = theme.isDark ? dark : light
            return NSColor(
                srgbRed: CGFloat((value >> 16) & 0xFF) / 255, green: CGFloat((value >> 8) & 0xFF) / 255,
                blue: CGFloat(value & 0xFF) / 255, alpha: 1)
        }
        switch self {
        case .adding: return rgb(0x197A33, 0x30D158)
        case .skipping: return NSColor(theme.palette.textSecondary)
        case .keepingBoth: return rgb(0x0A64D6, 0x409CFF)
        case .merging: return rgb(0x8E3FC0, 0xCC73F5)
        case .replacing: return NSColor(theme.palette.danger)
        }
    }

    /// The third line's color: red where it says what Replace takes, else the secondary text's.
    @MainActor func detailColor(_ theme: Theme) -> NSColor {
        self == .replacing ? NSColor(theme.palette.danger) : NSColor(theme.palette.textSecondary)
    }
}

/// The titles over the review's columns: "What happens", "From “Downloads”", "In “Photos”", a line under them.
@MainActor
final class ReviewColumnHeadings: NSView, ThemeApplying {
    let actionLabel = ThemedText { _ in NSAttributedString() }
    let fromLabel = ThemedText { _ in NSAttributedString() }
    let intoLabel = ThemedText { _ in NSAttributedString() }
    var reserve: CGFloat = 0 {
        didSet { if reserve != oldValue { needsLayout = true } }
    }
    private var theme = AppearanceModel.shared.theme
    private static let font = ThemeFonts.sans(DesignTokens.typeScale.small, .semibold)

    init() {
        super.init(frame: .zero)
        setAccessibilityIdentifier("reviewSheet.headings")
        for (label, id) in [(actionLabel, "action"), (fromLabel, "from"), (intoLabel, "into")] {
            label.lineBreakMode = .byTruncatingTail
            label.setAccessibilityIdentifier("reviewSheet.headings.\(id)")
            addSubview(label)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    /// `conflicts`: whether anything is already there; a paste with none has no second side to title.
    func set(_ titles: ReviewColumnTitles, conflicts: Bool) {
        let into = conflicts ? titles.into : ""
        for (label, title) in [(actionLabel, "What happens"), (fromLabel, titles.from), (intoLabel, into)] {
            label.content = { theme in singleLineText([(title, Self.font, theme.palette.textSecondary)]) }
        }
        needsLayout = true
    }

    var height: CGFloat {
        ThemeFonts.normalLineHeight(Self.font) + 2 * CGFloat(CopyPasteSheetLayout.headingsVertical)
            + CGFloat(CopyPasteSheetLayout.border)
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let columns = ReviewColumns(width: bounds.width, reserve: reserve)
        let y = CGFloat(CopyPasteSheetLayout.headingsVertical)
        for (label, column) in [(actionLabel, columns.action), (fromLabel, columns.from), (intoLabel, columns.into)] {
            label.frame = NSRect(
                x: column.minX, y: y, width: column.width, height: ceil(label.height(forWidth: 10_000)))
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        let line = CGFloat(CopyPasteSheetLayout.border)
        let border = theme.palette.borderLight
        NSColor(border.withAlpha(border.alpha * CopyPasteSheetLayout.rowSeparatorAlpha)).setFill()
        NSRect(x: 0, y: bounds.height - line, width: bounds.width, height: line).fill()
    }
}
