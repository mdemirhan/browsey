import AppKit
import BrowseyFoundation

/// Shared chrome, metrics and control styling for accent-tinted pane banners (`ListFilterBarView`,
/// `SidebarFilterBar`, `ViewerLiveTextBar`): an opaque `ContentBackdrop`, an accent wash (`theme.accent.softBg`,
/// or a danger wash while `isDanger` is set), and a 1 pt bottom hairline (`theme.accent.border` or `palette.danger`).
class PaneBannerBar: NSView, ThemeApplying {
    let backdrop = ContentBackdrop()
    /// The accent's wash over `backdrop` (or danger wash when `isDanger`).
    let tint = NSView()

    var theme = AppearanceModel.shared.theme
    /// True when the bar reports a danger/no-match state rather than the active accent tint.
    var isDanger = false

    override var isFlipped: Bool { true }
    /// Banner controls take pointer clicks without stealing keyboard focus from the pane below.
    override var acceptsFirstResponder: Bool { false }

    /// The bar's height, its 1 pt bottom edge included: room for the pane bars' 24 pt controls.
    static var height: Double { SelectionLayout.FilterBar.height }
    static var edgeWidth: CGFloat { CGFloat(SelectionLayout.FilterBar.edgeWidth) }
    static var gap: CGFloat { CGFloat(SelectionLayout.FilterBar.gap) }
    static var paddingLeft: CGFloat { CGFloat(SelectionLayout.FilterBar.paddingLeft) }
    static var paddingRight: CGFloat { CGFloat(SelectionLayout.FilterBar.paddingRight) }
    static let symbolPoints: CGFloat = CGFloat(SelectionLayout.FilterBar.symbolSize)
    static let symbolSide: CGFloat = 16
    static let iconSide: CGFloat = 22
    static var controlHeight: CGFloat { CGFloat(SystemButton.height) }

    /// The tint wash painted over `backdrop`.
    var washColor: RGBA {
        isDanger ? theme.palette.danger.withAlpha(SelectionLayout.FilterBar.dangerWashAlpha) : theme.accent.softBg
    }

    /// The 1 pt edge under the bar: the accent's border, or danger while `isDanger`.
    var edgeColor: RGBA { isDanger ? theme.palette.danger : theme.accent.border }

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(backdrop)
        tint.wantsLayer = true
        addSubview(tint)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        applyColors()
    }

    /// Updates the bar's wash and bottom hairline; subclasses override to tint their own controls.
    func applyColors() {
        tint.layer?.backgroundColor = NSColor(washColor).cgColor
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        NSColor(edgeColor).setFill()
        let edge = Self.edgeWidth
        NSRect(x: 0, y: bounds.height - edge, width: bounds.width, height: edge).fill()
    }

    override func layout() {
        super.layout()
        let contentHeight = max(0, bounds.height - Self.edgeWidth)
        backdrop.frame = NSRect(x: 0, y: 0, width: bounds.width, height: contentHeight)
        tint.frame = backdrop.frame
    }

    /// Places `view` vertically centered in the bar's content area above the bottom hairline.
    func placeCentered(_ view: NSView, x: CGFloat, width: CGFloat, height: CGFloat) {
        let middle = (bounds.height - Self.edgeWidth) / 2
        view.frame = NSRect(x: x, y: (middle - height / 2).rounded(), width: max(0, width), height: height)
    }

    // MARK: Shared controls & typography

    static func symbol(_ name: String, _ label: String) -> NSImage? {
        NSImage(systemSymbolName: name, accessibilityDescription: label)?
            .withSymbolConfiguration(.init(pointSize: symbolPoints, weight: .regular))
    }

    /// A 24 pt accessory bar button with a leading symbol and title.
    static func button(_ id: String, type: NSButton.ButtonType = .pushOnPushOff) -> NSButton {
        let button = NSButton()
        button.bezelStyle = .accessoryBarAction
        button.setButtonType(type)
        button.refusesFirstResponder = true
        button.imagePosition = .imageLeading
        button.setAccessibilityIdentifier(id)
        return button
    }

    /// Configures a borderless icon button (close, add, clear) matching the pane banners' symbol weight.
    static func configureIconButton(
        _ button: NSButton, symbol name: String, tip: String, id: String, target: AnyObject?, action: Selector? = nil
    ) {
        button.image = symbol(name, tip)
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.title = ""
        button.refusesFirstResponder = true
        button.toolTip = tip
        button.setAccessibilityIdentifier(id)
        button.target = target
        if let action { button.action = action }
    }

    /// Primary semibold label used for the banner's main title or filter term.
    static func titleLabel(_ text: String = "", id: String? = nil) -> ListLabel {
        let label = ListLabel()
        label.font = ThemeFonts.sans(DesignTokens.typeScale.body, .semibold)
        label.lineBreakMode = .byTruncatingTail
        label.stringValue = text
        if let id { label.setAccessibilityIdentifier(id) }
        return label
    }

    /// Secondary monospaced-digit label used for counts and status text beside the title.
    static func detailLabel(_ text: String = "", id: String? = nil) -> ListLabel {
        let label = ListLabel()
        label.font = NSFont.monospacedDigitSystemFont(ofSize: CGFloat(DesignTokens.typeScale.callout), weight: .regular)
        label.lineBreakMode = .byTruncatingTail
        label.stringValue = text
        if let id { label.setAccessibilityIdentifier(id) }
        return label
    }

    /// Accent-colored action link at the trailing end of the banner (such as Clear or Copy All Text).
    static func actionLink(_ title: String, id: String, target: AnyObject?, action: Selector?) -> LinkButton {
        let link = LinkButton(title: title, fontSize: DesignTokens.typeScale.body)
        link.setAccessibilityIdentifier(id)
        link.target = target
        link.action = action
        return link
    }
}
