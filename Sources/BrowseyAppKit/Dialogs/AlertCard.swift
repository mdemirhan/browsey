import AppKit
import BrowseyFoundation

struct AlertButton {
    var title: String
    var variant: PushButtonVariant = .plain
    var action: @MainActor () -> Void
}

/// What sits under an alert's message: a field, a list.
@MainActor
protocol AlertAccessory: NSView {
    func height(forWidth width: CGFloat) -> CGFloat
    /// The least it can be drawn in when the window is too short for all of it, scrolling the rest; nil when it
    /// can't scroll and is always drawn whole.
    func scrollingHeight(forWidth width: CGFloat) -> CGFloat?
}

extension AlertAccessory {
    func scrollingHeight(forWidth width: CGFloat) -> CGFloat? { nil }
}

struct AlertContent {
    var title: String
    var message: String?
    /// Left to right; the default (Return) is drawn in the accent, on the right, or on top when they are stacked.
    var buttons: [AlertButton]
    /// Three or more are stacked, each as wide as the panel; nil decides by the count.
    var stacked: Bool?
    /// The wide form (520, left aligned, the buttons in a row on the right) for alerts that show more.
    var wide = false
    /// A button apart from the answers: at the left of a wide alert's row (Stop Copying), or in
    /// the first cell of a compact alert's row, as wide as its title (Cancel).
    var aside: AlertButton?
    var accessory: (any AlertAccessory)?
    /// Escape and ⌘.; nil leaves them doing nothing.
    var onEscape: (@MainActor () -> Void)?
    /// What Return does when no button or field takes it; nil presses the default button.
    var onReturn: (@MainActor () -> Void)?

    var isStacked: Bool { stacked ?? AlertButtons.isStacked(count: buttons.count) }
    /// A plain question lies on glass. One with more to read or fill in stays on the opaque panel.
    @MainActor var isOnGlass: Bool { !wide && accessory == nil }
}

/// A macOS alert: a bold title and a short message on a compact panel over the window, the buttons across the bottom,
/// no icon. A plain one lies on glass; a wide one, or one that holds a list or a field, is opaque, and the text of one
/// that holds them and isn't wide is centred. A click outside does nothing; it is answered with a button, Return or
/// Escape.
@MainActor
final class AlertCard: DialogPanelView {
    let content: AlertContent
    let titleLabel: ThemedText
    let messageLabel: ThemedText?
    private let messageStyle: TextStyle?
    let buttons: [SystemButton]
    let asideButton: SystemButton?

    init(_ content: AlertContent) {
        self.content = content
        let layout = DialogLayout.Alert.self
        // The system's alert on glass is left aligned too.
        let alignment: NSTextAlignment = content.wide || content.isOnGlass ? .left : .center
        let titleStyle = TextStyle(
            font: ThemeFonts.sans(DesignTokens.typeScale.body, .bold), color: { $0.palette.textPrimary },
            lineHeight: layout.titleLineHeight, alignment: alignment)
        titleLabel = ThemedText(content.title, style: titleStyle, wrapping: true)
        titleLabel.setAccessibilityIdentifier("alert.title")
        if let message = content.message, !message.isEmpty {
            let style = TextStyle(
                font: ThemeFonts.sans(DesignTokens.typeScale.small),
                color: { [onGlass = content.isOnGlass] in onGlass ? GlassSurface.text($0) : $0.palette.textSecondary },
                lineHeight: layout.messageLineHeight, alignment: alignment)
            let label = ThemedText(message, style: style, wrapping: true)
            label.setAccessibilityIdentifier("alert.message")
            messageLabel = label
            messageStyle = style
        } else {
            messageLabel = nil
            messageStyle = nil
        }
        let height = content.wide ? DesignTokens.controlHeights.regular : DesignTokens.controlHeights.large
        func make(_ button: AlertButton) -> SystemButton {
            let push = SystemButton(title: button.title)
            push.isDefault = button.variant == .default
            push.isDestructive = button.variant == .destructive
            push.controlHeight = height
            push.setAccessibilityIdentifier("alert.button")
            return push
        }
        buttons = content.buttons.map(make)
        asideButton = content.aside.map(make)
        super.init(cornerRadius: CGFloat(DesignTokens.radii.dialog))
        setAccessibilityElement(true)
        setAccessibilityRole(.sheet)
        setAccessibilityLabel(content.title)
        setAccessibilityIdentifier("alert")
        addSubview(titleLabel)
        if let messageLabel { addSubview(messageLabel) }
        if let accessory = content.accessory { addSubview(accessory) }
        for (index, button) in buttons.enumerated() {
            button.target = self
            button.action = #selector(pressed(_:))
            button.tag = index
            // The default opens focused, without a ring until Tab is used.
            button.suppressesFocusRing = button.isDefault
            addSubview(button)
        }
        if let asideButton {
            asideButton.target = self
            asideButton.action = #selector(pressedAside(_:))
            addSubview(asideButton)
        }
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    var defaultButton: SystemButton? { buttons.first { $0.isDefault } }

    /// A new message while the alert is up, in the same place and style; an alert made with none keeps none.
    func setMessage(_ text: String) {
        guard let messageLabel, let messageStyle else { return }
        messageLabel.content = { messageStyle.string(text, $0) }
        needsLayout = true
        superview?.needsLayout = true
    }

    override func applyTheme(_ theme: Theme) {
        super.applyTheme(theme)
        layer?.masksToBounds = false
        if content.isOnGlass { GlassSurface.install(in: self, radius: GlassSurface.alertRadius) }
    }

    // MARK: DialogPanel

    /// The default button, or the accessory's field.
    override var initialResponder: NSView? {
        if let field = (content.accessory as? TextPromptAccessory)?.field { return field }
        return defaultButton ?? buttons.last
    }

    /// The accessory's height when the window is too short for all of it: its list scrolls in that much.
    private var accessoryLimit: CGFloat?

    override func panelSize(in size: NSSize) -> NSSize {
        let layout = DialogLayout.Alert.self
        let inset = content.wide ? layout.wideViewportInset : layout.viewportInset
        let width = min(content.wide ? layout.wideWidth : layout.width, max(0, size.width - inset))
        // An alert is never taller than the window, as long as what it lists can scroll: its title, message and
        // buttons stay in view, and the list takes what room is left, down to a few lines.
        accessoryLimit = nil
        var height = measure(width: width)
        let room = max(0, size.height - inset)
        if height > room, let accessory = content.accessory {
            let inner = max(0, width - 2 * padding.horizontal)
            if let least = accessory.scrollingHeight(forWidth: inner) {
                let whole = accessory.height(forWidth: inner)
                let limit = max(least, whole - (height - room)).rounded(.down)
                if limit < whole {
                    accessoryLimit = limit
                    height = measure(width: width)
                }
            }
        }
        return NSSize(width: width, height: height)
    }

    override func handleKey(_ event: NSEvent) -> Bool {
        // Tab goes round the alert's controls (the scrim's).
        if event.keyCode == KeyCode.tab { return false }
        if KeyCode.isCancel(event) {
            // Escape while text is being composed cancels the composition, not the alert.
            if let editor = window?.firstResponder as? NSTextView, editor.hasMarkedText() { return false }
            content.onEscape?()
            return true
        }
        let plain = event.modifierFlags.intersection([.command, .control, .option]).isEmpty
        // A list too long for the window scrolls with the arrows, Page Up and Down, Home and End; Tab stays on the
        // buttons.
        if plain, let list = content.accessory as? DetailListView, list.scroll(byKey: event.keyCode) { return true }
        guard KeyCode.isReturn(event), plain else {
            // The keys typed while an alert without a field is up go nowhere; Space presses the focused
            // button, or checks the focused checkbox.
            guard plain, !(content.accessory is TextPromptAccessory) else { return false }
            if event.charactersIgnoringModifiers == " ", let button = window?.firstResponder as? NSButton,
                button.isDescendant(of: self)
            {
                if let system = button as? SystemButton {
                    system.perform()
                } else if button.isEnabled {
                    button.performClick(nil)
                }
            }
            return true
        }
        // A focused button takes Return itself; a field submits its form.
        if let button = window?.firstResponder as? SystemButton, button.isDescendant(of: self) {
            button.perform()
            return true
        }
        if let prompt = content.accessory as? TextPromptAccessory, prompt.holdsKeyboard {
            prompt.submit()
            return true
        }
        if let onReturn = content.onReturn {
            onReturn()
        } else {
            defaultButton?.perform()
        }
        return true
    }

    /// Presses the button titled `title`, as a click on it does.
    func press(_ title: String) {
        (buttons + [asideButton].compactMap { $0 }).first { $0.title == title }?.perform()
    }

    @objc private func pressed(_ sender: SystemButton) {
        guard content.buttons.indices.contains(sender.tag) else { return }
        content.buttons[sender.tag].action()
    }

    @objc private func pressedAside(_ sender: SystemButton) {
        content.aside?.action()
    }

    // MARK: Layout

    private var padding: (top: CGFloat, horizontal: CGFloat, bottom: CGFloat) {
        let layout = DialogLayout.Alert.self
        return content.wide
            ? (CGFloat(layout.widePadding), CGFloat(layout.widePadding), CGFloat(layout.widePadding))
            : (CGFloat(layout.paddingTop), CGFloat(layout.paddingHorizontal), CGFloat(layout.paddingBottom))
    }

    private var buttonHeight: CGFloat {
        CGFloat(content.wide ? DesignTokens.controlHeights.regular : DesignTokens.controlHeights.large)
    }

    private func accessoryHeight(_ accessory: any AlertAccessory, forWidth width: CGFloat) -> CGFloat {
        let whole = accessory.height(forWidth: width)
        return accessoryLimit.map { min($0, whole) } ?? whole
    }

    /// The panel's height at `width`: the texts wrapped, the accessory, the buttons.
    private func measure(width: CGFloat) -> CGFloat {
        let layout = DialogLayout.Alert.self
        let inner = max(0, width - 2 * padding.horizontal)
        // Each text at its height in whole points, as laid out (`layout`).
        var height = padding.top + ceil(titleLabel.height(forWidth: inner))
        if let messageLabel { height += CGFloat(layout.messageGap) + ceil(messageLabel.height(forWidth: inner)) }
        if let accessory = content.accessory {
            height +=
                CGFloat(content.wide ? layout.wideAccessoryGap : layout.accessoryGap)
                + accessoryHeight(accessory, forWidth: inner)
        }
        height += CGFloat(layout.buttonsGap)
        let rows =
            content.isStacked && !content.wide
            ? buttons.count + (asideButton == nil ? 0 : 1) : (buttons.isEmpty && asideButton == nil ? 0 : 1)
        height += CGFloat(rows) * buttonHeight + CGFloat(max(0, rows - 1)) * CGFloat(layout.buttonSpacing)
        return ceil(height + padding.bottom)
    }

    override func layout() {
        super.layout()
        let layout = DialogLayout.Alert.self
        let inner = max(0, bounds.width - 2 * padding.horizontal)
        let x = padding.horizontal
        var y = padding.top
        // Each text takes its height in whole points, so what comes under it starts on one: a list starting between
        // two was moved by its clip view onto the screen's pixels, and showed scrolled a fraction from its top, with
        // that fraction to scroll where it had nothing to.
        let titleHeight = ceil(titleLabel.height(forWidth: inner))
        titleLabel.frame = NSRect(x: x, y: y, width: inner, height: titleHeight)
        y += titleHeight
        if let messageLabel {
            y += CGFloat(layout.messageGap)
            let height = ceil(messageLabel.height(forWidth: inner))
            messageLabel.frame = NSRect(x: x, y: y, width: inner, height: height)
            y += height
        }
        if let accessory = content.accessory {
            y += CGFloat(content.wide ? layout.wideAccessoryGap : layout.accessoryGap)
            let height = accessoryHeight(accessory, forWidth: inner)
            accessory.frame = NSRect(x: x, y: y, width: inner, height: height)
            y += height
        }
        y += CGFloat(layout.buttonsGap)
        let spacing = CGFloat(layout.buttonSpacing)
        if content.wide {
            // A row on the right, each as wide as its title; the aside button at the left.
            layoutButtonRow(buttons, right: x + inner, y: y, height: buttonHeight, gap: spacing)
            if let asideButton {
                asideButton.frame = NSRect(x: x, y: y, width: asideButton.preferredWidth, height: buttonHeight)
            }
        } else if content.isStacked {
            if let asideButton {
                let fit = min(inner, titleWidth(asideButton) + CGFloat(2 * SystemButton.horizontalPadding))
                asideButton.frame = NSRect(x: x, y: y, width: fit, height: buttonHeight)
                y += buttonHeight + spacing
            }
            for button in buttons {
                button.frame = NSRect(x: x, y: y, width: inner, height: buttonHeight)
                y += buttonHeight + spacing
            }
        } else if !buttons.isEmpty || asideButton != nil {
            // The width split evenly. The aside button takes the first cell but not its width: it sits at the cell's
            // left, as wide as its title.
            let cells = buttons.count + (asideButton == nil ? 0 : 1)
            let count = CGFloat(cells)
            let width = (inner - spacing * (count - 1)) / count
            if let asideButton {
                let fit = min(width, titleWidth(asideButton) + CGFloat(2 * SystemButton.horizontalPadding))
                asideButton.frame = NSRect(x: x, y: y, width: fit, height: buttonHeight)
            }
            for (index, button) in buttons.enumerated() {
                let cell = index + cells - buttons.count
                button.frame = NSRect(
                    x: x + CGFloat(cell) * (width + spacing), y: y, width: width, height: buttonHeight)
            }
        }
    }

    /// A push button's title as drawn (an alert's buttons have no minimum width).
    private func titleWidth(_ button: SystemButton) -> CGFloat {
        guard let font = button.font else { return 0 }
        return (button.title as NSString).size(withAttributes: [.font: font]).width
    }
}

/// The lines an alert lists under its message: a tinted box, the names one under another. In a window too short for
/// them all, the box scrolls.
@MainActor
final class DetailListView: NSView, AlertAccessory, ThemeApplying {
    let rows: [ThemedText]
    let scroll = NSScrollView()
    private let lines = FlippedView()
    private var theme = AppearanceModel.shared.theme
    /// Lays the lines out again when a scroller of the legacy style comes or goes (a window too short for them, or the
    /// system's setting changed while the alert shows).
    private var visibleArea: VisibleAreaWatch?
    /// The lines shown at least when the box scrolls: lines of text, so a few long names that wrap scroll too.
    static let scrollingLines = 3

    init(lines: [String]) {
        let style = TextStyle(
            font: ThemeFonts.sans(DesignTokens.typeScale.small), color: { $0.palette.textSecondary },
            lineHeight: DialogLayout.DetailList.lineHeight)
        rows = lines.map { ThemedText($0, style: style, wrapping: true) }
        super.init(frame: .zero)
        setAccessibilityIdentifier("alert.detailList")
        // Its corners clip what scrolls. An overlay scroller lies over the text; a legacy one takes its room beside the
        // lines, which wrap in what is left, so none is cut under it.
        wantsLayer = true
        layer?.cornerRadius = CGFloat(DesignTokens.radii.control)
        layer?.masksToBounds = true
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsetsZero
        scroll.documentView = self.lines
        visibleArea = VisibleAreaWatch(scroll) { [weak self] in self?.needsLayout = true }
        addSubview(scroll)
        for row in rows {
            row.setAccessibilityIdentifier("alert.detailList.item")
            self.lines.addSubview(row)
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let list = DialogLayout.DetailList.self
        return ceil(textHeight(forWidth: width, rows: rows[...]) + 2 * CGFloat(list.paddingVertical))
    }

    func scrollingHeight(forWidth width: CGFloat) -> CGFloat? {
        let list = DialogLayout.DetailList.self
        let lines = CGFloat(Self.scrollingLines) * Self.line + 2 * CGFloat(list.paddingVertical)
        return min(height(forWidth: width), ceil(lines))
    }

    /// One line of the list's text.
    private static var line: CGFloat {
        ceil(CGFloat(DesignTokens.typeScale.small * DialogLayout.DetailList.lineHeight))
    }

    private func textHeight(forWidth width: CGFloat, rows: ArraySlice<ThemedText>) -> CGFloat {
        let list = DialogLayout.DetailList.self
        let inner = max(0, width - 2 * CGFloat(list.paddingHorizontal))
        let text = rows.reduce(0) { $0 + $1.height(forWidth: inner) }
        return text + CGFloat(max(0, rows.count - 1)) * CGFloat(list.rowGap)
    }

    /// Whether the box is shorter than its lines, so they scroll.
    var scrolls: Bool { bounds.height < height(forWidth: bounds.width) }

    /// ↑ and ↓ a line, Page Up and Page Down a box less a line, Home and End to either end; false when the key is
    /// none of those or the lines all show.
    func scroll(byKey keyCode: UInt16) -> Bool {
        guard scrolls else { return false }
        let clip = scroll.contentView
        let line = Self.line
        let page = max(line, clip.bounds.height - line)
        let end = max(0, lines.frame.height - clip.bounds.height)
        var y = clip.bounds.origin.y
        switch keyCode {
        case KeyCode.up: y -= line
        case KeyCode.down: y += line
        case KeyCode.pageUp: y -= page
        case KeyCode.pageDown: y += page
        case KeyCode.home: y = 0
        case KeyCode.end: y = end
        default: return false
        }
        clip.scroll(to: NSPoint(x: 0, y: min(max(0, y), end)))
        scroll.reflectScrolledClipView(clip)
        return true
    }

    override func layout() {
        super.layout()
        let list = DialogLayout.DetailList.self
        // The box's padding is inside what scrolls, so the first and last lines scroll clear of its edge.
        scroll.frame = bounds
        // The height at the box's width first, so the width read is the one a legacy scroller leaves once it came or
        // went for it.
        lines.frame.size.height = max(height(forWidth: bounds.width), bounds.height)
        let inner = max(0, scroll.visibleWidth - 2 * CGFloat(list.paddingHorizontal))
        var y = CGFloat(list.paddingVertical)
        for row in rows {
            let height = row.height(forWidth: inner)
            row.frame = NSRect(x: CGFloat(list.paddingHorizontal), y: y, width: inner, height: ceil(height))
            y += height + CGFloat(list.rowGap)
        }
        let whole = rows.isEmpty ? 0 : y - CGFloat(list.rowGap) + CGFloat(list.paddingVertical)
        lines.frame = NSRect(x: 0, y: 0, width: scroll.visibleWidth, height: max(ceil(whole), bounds.height))
    }

    override func draw(_ dirtyRect: NSRect) {
        let radius = CGFloat(DesignTokens.radii.control)
        NSColor(theme.palette.bgHover).setFill()
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}
