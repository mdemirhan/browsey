import AppKit
import BrowseyFoundation
import BrowseyOperations

/// The review's state: the choices for all conflicts and per item, what is shown, and whether it is starting.
@MainActor
final class ReviewSheetModel {
    let report: CopyPasteAnalysisReport
    let review: ReviewReport
    let action: CopyLikeAction
    private(set) var policy: CopyPastePolicy
    private(set) var overrides: ReviewOverrides = [:]
    var showNewItems = false { didSet { refresh() } }
    var showAllRows = false { didSet { refresh() } }
    /// The rows' dates are written relative to when the sheet opened.
    let now: Double
    private(set) var summary = ReviewSummary()
    private(set) var rows: [ReviewRow] = []
    private(set) var text: ReviewSheetText
    private(set) var allConflicts: AllConflictsChoice?
    var onChange: () -> Void = {}

    init(report: CopyPasteAnalysisReport, action: CopyLikeAction, policy: CopyPastePolicy, now: Double) {
        self.report = report
        review = ReviewReport(report)
        self.action = action
        self.policy = policy
        self.now = now
        let summary = CopyPasteReview.summarize(review, policy: policy, overrides: [:])
        text = ReviewSheetText(
            review, action: action, summary: summary,
            trash: CopyPasteReview.trashCount(review, policy: policy, overrides: [:]))
        refresh()
    }

    var hasConflicts: Bool { summary.conflictTopLevelCount > 0 }
    /// The rows drawn: the first 300 until "Show all".
    var visibleRows: ArraySlice<ReviewRow> {
        showAllRows ? rows[...] : rows.prefix(CopyPasteSheetLayout.initialRowLimit)
    }
    var hiddenRowCount: Int { rows.count - visibleRows.count }

    /// "For all conflicts": the policy, and no choice per item.
    func choose(_ choice: AllConflictsChoice) {
        policy = CopyPasteReview.policy(for: choice, toleranceMs: review.newerToleranceMs)
        overrides = [:]
        refresh()
    }

    /// A row's choice.
    func choose(_ choice: CopyPasteChoice, for node: ReviewNode) {
        overrides = CopyPasteReview.overrides(setting: choice, for: node, policy: policy, overrides: overrides)
        refresh()
    }

    private func refresh() {
        summary = CopyPasteReview.summarize(review, policy: policy, overrides: overrides)
        rows = CopyPasteReview.rows(
            review, policy: policy, overrides: overrides, showNewItems: showNewItems || !hasConflicts, now: now,
            action: action)
        text = ReviewSheetText(
            review, action: action, summary: summary,
            trash: CopyPasteReview.trashCount(review, policy: policy, overrides: overrides))
        allConflicts = CopyPasteReview.currentAllConflictsChoice(review, policy, overrides)
        onChange()
    }

    /// The overrides the paste is started with.
    var nodeOverrides: [CopyPasteNodeOverride] {
        overrides.sorted { $0.key < $1.key }.map { CopyPasteNodeOverride(nodeId: $0.key, action: $0.value) }
    }
}

/// The review sheet: the items that already exist at the destination (or a very large
/// operation), each with what will happen to it. Nothing is replaced unless Replace is picked, and the start button
/// says so when it is.
@MainActor
final class CopyPasteReviewSheet: CopyPasteSheetView {
    let model: ReviewSheetModel
    let bar: ReviewBarView?
    let cancelButton = SystemButton(title: "Cancel")
    let primaryButton = SystemButton(title: "")
    private var rowViews: [String: ReviewRowView] = [:]
    private var shownRows: [ReviewRowView] = []
    private let moreLink = SheetLink(title: "")
    /// Closes it, nothing started.
    var onClose: () -> Void = {}
    /// Starts with the choices on screen.
    var onStart: () -> Void = {}
    /// Whether it is starting: the start button is busy (disabled) until the start failed.
    var starting = false {
        didSet {
            primaryButton.isEnabled = !starting
            primaryButton.setAccessibilityValue(starting ? "busy" : nil)
        }
    }

    init(model: ReviewSheetModel) {
        self.model = model
        bar = model.hasConflicts ? ReviewBarView(model: model) : nil
        super.init(identifier: "reviewSheet")
        if let bar {
            addSubview(bar)
            bar.onChoose = { [weak self] in self?.model.choose($0) }
            bar.onToggleNewItems = { [weak self] in
                guard let self else { return }
                self.model.showNewItems.toggle()
            }
        }
        cancelButton.target = self
        cancelButton.action = #selector(cancelPressed(_:))
        cancelButton.setAccessibilityIdentifier("reviewSheet.cancel")
        primaryButton.target = self
        primaryButton.action = #selector(primaryPressed(_:))
        primaryButton.setAccessibilityIdentifier("reviewSheet.primary")
        buttons = [cancelButton, primaryButton]
        moreLink.target = self
        moreLink.action = #selector(showAllPressed(_:))
        moreLink.setAccessibilityIdentifier("reviewSheet.showAll")
        list.addSubview(moreLink)
        model.onChange = { [weak self] in self?.update() }
        update()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// The review grows with the window, so its rows' lines have room.
    override var maxWidth: CGFloat { CGFloat(CopyPasteSheetLayout.reviewMaxWidth) }

    /// Draws what the model says now.
    func update() {
        let text = model.text
        setTitle(text.title, message: text.message)
        primaryButton.title = text.primaryLabel
        primaryButton.isDefault = !text.replacing
        primaryButton.isDestructive = text.replacing
        note.set(text.note, warning: text.noteIsWarning)
        bar?.update()
        var next: [String: ReviewRowView] = [:]
        shownRows = model.visibleRows.map { row in
            let view = rowViews[row.id] ?? ReviewRowView()
            if view.superview !== list { list.addSubview(view) }
            view.configure(row, addsLabel: text.addsLabel) { [weak self] choice in
                self?.model.choose(choice, for: row.node)
            }
            next[row.id] = view
            return view
        }
        for (id, view) in rowViews where next[id] == nil { view.removeFromSuperview() }
        rowViews = next
        moreLink.title = ReviewSheetText.showAll(model.rows.count)
        moreLink.isHidden = model.hiddenRowCount == 0
        showsList = !model.rows.isEmpty
        contentChanged()
        applyTheme(theme, throughSubviews: true)
    }

    var rowViewsShown: [ReviewRowView] { shownRows }

    // MARK: Layout

    override func barHeight(forWidth width: CGFloat) -> CGFloat {
        bar?.height(forWidth: width) ?? 0
    }

    override func layoutBar(in rect: NSRect) {
        bar?.frame = rect
    }

    override func layoutRows(width: CGFloat) -> CGFloat {
        var y = listInsets.top
        var separators: [CGFloat] = []
        var tintedSeparators: [CGFloat] = []
        // Each row after the first starts with its 1 pt line.
        let line = CGFloat(CopyPasteSheetLayout.border)
        for (index, view) in shownRows.enumerated() {
            if index > 0 {
                separators.append(y)
                // The line is the row's top border: a row marked Replace has its tint under it too.
                if view.isReplacing { tintedSeparators.append(y) }
                y += line
            }
            let height = view.height(forWidth: width)
            let frame = NSRect(x: 0, y: y, width: width, height: height)
            // The sheet lays out every row to measure itself, then again to place them: a frame set again unchanged
            // still costs the window's layout engine, in proportion to the views already in it.
            if view.frame != frame { view.frame = frame }
            y += height
        }
        if !moreLink.isHidden {
            if !shownRows.isEmpty {
                separators.append(y)
                y += line
            }
            let layout = CopyPasteSheetLayout.self
            let size = moreLink.preferredSize
            moreLink.frame = NSRect(
                x: CGFloat(layout.rowHorizontal), y: y + CGFloat(layout.rowVertical), width: size.width,
                height: size.height)
            y += size.height + 2 * CGFloat(layout.rowVertical)
        }
        list.separators = separators
        list.tintedSeparators = tintedSeparators
        return y - listInsets.top
    }

    // MARK: Keys

    override func focusOrder() -> [NSView] {
        var order: [NSView] = []
        if let bar { order += bar.focusOrder() }
        order += shownRows.compactMap { $0.popUp.isHidden ? nil : $0.popUp }
        if !moreLink.isHidden { order.append(moreLink) }
        return order + buttons.filter(\.isEnabled)
    }

    override var initialResponder: NSView? { primaryButton.isEnabled ? primaryButton : cancelButton }

    override func handleKey(_ event: NSEvent) -> Bool {
        if KeyCode.isCancel(event) {
            onClose()
            return true
        }
        if super.handleKey(event) { return true }
        guard KeyCode.isReturn(event), event.modifierFlags.intersection([.command, .control, .option]).isEmpty else {
            return false
        }
        let responder = window?.firstResponder
        // Other controls (menus, Cancel, links) handle Return themselves. The "For all conflicts" bar doesn't: Return
        // presses the default button while it has the keyboard, as in a macOS dialog (the owner, 2026-12-14).
        if responder !== primaryButton {
            if let button = responder as? SystemButton {
                button.perform()
                return true
            }
            if let link = responder as? SheetLink {
                link.perform()
                return true
            }
            if responder is NSPopUpButton { return true }
        }
        // Return starts the operation, unless it replaces something: that takes a click (or Space) on the red
        // button, so it never happens by reflex.
        if !model.text.replacing, primaryButton.isEnabled { onStart() }
        return true
    }

    @objc private func cancelPressed(_ sender: Any?) { onClose() }
    @objc private func primaryPressed(_ sender: Any?) { onStart() }
    @objc private func showAllPressed(_ sender: Any?) { model.showAllRows = true }
}

/// "For all conflicts:", its buttons, the new items' link and the hint.
@MainActor
final class ReviewBarView: NSView, ThemeApplying {
    let label: ThemedText
    let control: AllConflictsControl
    let link = SheetLink(title: "")
    let hint: ThemedText
    private let model: ReviewSheetModel
    private var theme = AppearanceModel.shared.theme
    var onChoose: (AllConflictsChoice) -> Void = { _ in }
    var onToggleNewItems: () -> Void = {}
    private let hintStyle: TextStyle

    init(model: ReviewSheetModel) {
        self.model = model
        let labelStyle = TextStyle(
            font: ThemeFonts.sans(DesignTokens.typeScale.body, .medium), color: { $0.palette.textPrimary })
        label = ThemedText(ReviewSheetText.allConflictsLabel, style: labelStyle)
        control = AllConflictsControl(
            choices: CopyPasteReview.allConflictsChoices(model.review), value: model.allConflicts)
        let hintStyle = TextStyle(
            font: ThemeFonts.sans(DesignTokens.typeScale.callout), color: { $0.palette.textSecondary })
        self.hintStyle = hintStyle
        hint = ThemedText("", style: hintStyle, wrapping: true)
        super.init(frame: .zero)
        setAccessibilityIdentifier("reviewSheet.bar")
        hint.setAccessibilityIdentifier("reviewSheet.hint")
        link.setAccessibilityIdentifier("reviewSheet.newItems")
        addSubview(label)
        addSubview(control)
        addSubview(link)
        addSubview(hint)
        control.onChange = { [weak self] in self?.onChoose($0) }
        link.target = self
        link.action = #selector(linkPressed(_:))
        update()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func update() {
        control.value = model.allConflicts
        let hintText = CopyPasteReview.describe(model.allConflicts, model.review, verb: model.text.verb)
        let style = hintStyle
        hint.content = { style.string(hintText, $0) }
        if let show = model.text.showNewItemsLabel {
            link.isHidden = false
            link.title = model.showNewItems ? ReviewSheetText.hideNewItems : show
            link.setAccessibilityExpanded(model.showNewItems)
        } else {
            link.isHidden = true
        }
        needsLayout = true
    }

    func focusOrder() -> [NSView] {
        [control.tabStop].compactMap { $0 } + (link.isHidden ? [] : [link])
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    /// The label and the buttons share a line where both fit; else the label goes above them.
    private func labelBesideControl(_ inner: CGFloat) -> Bool {
        label.naturalWidth + CGFloat(CopyPasteSheetLayout.barColumnGap) + control.preferredSize.width <= inner
    }

    private var controlLineHeight: CGFloat {
        max(control.preferredSize.height, ceil(label.height(forWidth: 10_000)))
    }

    /// The hint's width: the line wraps before the new items' link at its right.
    private func hintWidth(_ inner: CGFloat) -> CGFloat {
        link.isHidden ? inner : max(0, inner - link.preferredSize.width - CGFloat(CopyPasteSheetLayout.barColumnGap))
    }

    private func hintLineHeight(_ inner: CGFloat) -> CGFloat {
        max(hint.normalLineBoxHeight(forWidth: hintWidth(inner)), link.isHidden ? 0 : link.preferredSize.height)
    }

    func height(forWidth width: CGFloat) -> CGFloat {
        let layout = CopyPasteSheetLayout.self
        let inner = max(0, width - 2 * CGFloat(layout.barHorizontal))
        let labelAbove =
            labelBesideControl(inner) ? 0 : ceil(label.height(forWidth: 10_000)) + CGFloat(layout.barRowGap)
        return 2 * CGFloat(layout.border) + 2 * CGFloat(layout.barVertical) + labelAbove + controlLineHeight
            + CGFloat(layout.barRowGap) + hintLineHeight(inner)
    }

    override func layout() {
        super.layout()
        let layout = CopyPasteSheetLayout.self
        let inner = max(0, bounds.width - 2 * CGFloat(layout.barHorizontal))
        var top = CGFloat(layout.border + layout.barVertical)
        var x = CGFloat(layout.barHorizontal)
        let labelWidth = label.naturalWidth
        let labelHeight = ceil(label.height(forWidth: 10_000))
        let size = control.preferredSize
        if labelBesideControl(inner) {
            let line = controlLineHeight
            label.frame = NSRect(x: x, y: top + (line - labelHeight) / 2, width: labelWidth, height: labelHeight)
            x += labelWidth + CGFloat(layout.barColumnGap)
            control.frame = NSRect(x: x, y: top + (line - size.height) / 2, width: size.width, height: size.height)
            top += line + CGFloat(layout.barRowGap)
        } else {
            label.frame = NSRect(x: x, y: top, width: labelWidth, height: labelHeight)
            top += labelHeight + CGFloat(layout.barRowGap)
            control.frame = NSRect(x: x, y: top, width: size.width, height: size.height)
            top += controlLineHeight + CGFloat(layout.barRowGap)
        }
        let hintHeight = ceil(hint.height(forWidth: hintWidth(inner)))
        hint.frame = NSRect(x: CGFloat(layout.barHorizontal), y: top, width: hintWidth(inner), height: hintHeight)
        let linkSize = link.preferredSize
        link.frame = NSRect(
            x: CGFloat(layout.barHorizontal) + inner - linkSize.width, y: top, width: linkSize.width,
            height: linkSize.height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let palette = theme.palette
        // The neutral ink at 2.5% over the sheet.
        NSColor(palette.neutralInk.withAlpha(CopyPasteSheetLayout.barInkAlpha)).setFill()
        bounds.fill(using: .sourceOver)
        NSColor(palette.borderLight).setFill()
        let line = CGFloat(CopyPasteSheetLayout.border)
        NSRect(x: 0, y: 0, width: bounds.width, height: line).fill(using: .sourceOver)
        NSRect(x: 0, y: bounds.height - line, width: bounds.width, height: line).fill(using: .sourceOver)
    }

    @objc private func linkPressed(_ sender: Any?) { onToggleNewItems() }
}

/// Whether an item of a paste that copies some items and moves others is moved or copied: "Move" or "Copy" on a
/// tinted capsule of its own, before the row's choice.
@MainActor
final class ReviewIntentChip: NSView {
    private let label = ThemedText { _ in NSAttributedString() }
    private(set) var mode: ReviewMode = .copy
    private static let font = ThemeFonts.sans(DesignTokens.typeScale.small, .semibold)
    private static let paddingX: CGFloat = 6
    private static let paddingY: CGFloat = 2

    override init(frame: NSRect) {
        super.init(frame: frame)
        addSubview(label)
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
        setAccessibilityIdentifier("reviewSheet.row.intent")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func set(_ mode: ReviewMode) {
        self.mode = mode
        let text = mode == .cut ? "Move" : "Copy"
        label.content = { theme in
            singleLineText([(text, Self.font, mode == .cut ? theme.palette.textPrimary : theme.accent.solid)])
        }
        setAccessibilityLabel(mode == .cut ? "Moved" : "Copied")
        needsLayout = true
        needsDisplay = true
    }

    var naturalSize: NSSize {
        NSSize(
            width: ceil(label.naturalWidth) + 2 * Self.paddingX,
            height: ceil(label.height(forWidth: 10_000)) + 2 * Self.paddingY)
    }

    override func layout() {
        super.layout()
        label.frame = bounds.insetBy(dx: Self.paddingX, dy: Self.paddingY)
    }

    override func draw(_ dirtyRect: NSRect) {
        let theme = AppearanceModel.shared.theme
        let fill =
            mode == .cut
            ? theme.palette.textSecondary.withAlpha(0.14) : theme.accent.solid.withAlpha(0.14)
        NSColor(fill).setFill()
        let radius = DesignTokens.radii.xs
        NSBezierPath(roundedRect: bounds, xRadius: radius, yRadius: radius).fill()
    }
}

/// One item of the review: its glyph, name ("→ new name" when kept next to the existing one),
/// where it is when nested deeper than the indent, what will happen to it, and its choice (or "Adds"); in a paste of
/// both, whether it is moved or copied before that.
@MainActor
final class ReviewRowView: NSView, ThemeApplying {
    let glyph = SheetGlyphView(.file)
    let nameLabel = ThemedText { _ in NSAttributedString() }
    let pathLabel = ThemedText { _ in NSAttributedString() }
    /// "Pasting" and "Already there", side by side, or one above the other where the row is narrow.
    let factCards = [ReviewFactCard(), ReviewFactCard()]
    /// A folder's "Inside: 12 new · 3 with the same name · 2 only in the one already there".
    let contentsLabel: ThemedText
    /// What the choice does: its symbol, then its words, in the color of what happens.
    let outcomeSymbol = NSImageView()
    let detailLabel: ThemedText
    let popUp = ReviewChoicePopUp()
    let addsLabel = ThemedText { _ in NSAttributedString() }
    let intent = ReviewIntentChip()
    private(set) var row: ReviewRow?
    private var onChoice: (CopyPasteChoice) -> Void = { _ in }
    private var theme = AppearanceModel.shared.theme
    private static let font = ThemeFonts.sans(DesignTokens.typeScale.body)
    private static let nameFont = ThemeFonts.sans(DesignTokens.typeScale.body, .medium)

    init() {
        contentsLabel = ThemedText(wrapping: true) { _ in NSAttributedString() }
        detailLabel = ThemedText(wrapping: true) { _ in NSAttributedString() }
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
        setAccessibilityIdentifier("reviewSheet.row")
        nameLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setAccessibilityIdentifier("reviewSheet.row.name")
        detailLabel.setAccessibilityIdentifier("reviewSheet.row.detail")
        contentsLabel.setAccessibilityIdentifier("reviewSheet.row.contents")
        outcomeSymbol.setAccessibilityElement(false)
        outcomeSymbol.imageScaling = .scaleProportionallyDown
        pathLabel.setAccessibilityIdentifier("reviewSheet.row.path")
        addsLabel.setAccessibilityIdentifier("reviewSheet.row.adds")
        for view in [glyph, nameLabel, pathLabel] + factCards + [
            contentsLabel, outcomeSymbol, detailLabel, popUp, addsLabel, intent,
        ]
            as [NSView]
        {
            addSubview(view)
        }
        popUp.target = self
        popUp.action = #selector(choicePicked(_:))
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func configure(_ row: ReviewRow, addsLabel adds: String, onChoice: @escaping (CopyPasteChoice) -> Void) {
        self.row = row
        self.onChoice = onChoice
        measured = nil
        glyph.shape = row.kind == .folder ? .folder : .file
        let name = row.name
        // Cut in the middle, as Finder cuts a name, so its end and its extension stay.
        nameLabel.content = { theme in
            let text = NSMutableAttributedString(
                attributedString: singleLineText([(name, Self.nameFont, theme.palette.textPrimary)]))
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byTruncatingMiddle
            text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
            return text
        }
        for (card, fact) in zip(factCards, row.facts) { card.set(fact) }
        for card in factCards { card.isHidden = row.facts.count != factCards.count }
        let contents = row.contents
        contentsLabel.isHidden = contents == nil
        let contentsStyle = TextStyle(
            font: Self.font, color: { $0.palette.textSecondary },
            lineHeight: Double(Self.lineHeight) / Double(Self.font.pointSize))
        contentsLabel.content = { contentsStyle.string(contents ?? "", $0) }
        nameLabel.toolTip = row.relativePath
        let hint = ReviewSheetText.folderHint(row, maxIndentDepth: CopyPasteSheetLayout.maxIndentDepth)
        pathLabel.isHidden = hint == nil
        pathLabel.toolTip = hint
        pathLabel.content = { theme in
            singleLineText(
                [(hint ?? "", Self.font, theme.palette.textSecondary)])
        }
        let detail = row.detail
        let look = ReviewOutcomeLook(row.choice)
        outcome = look
        outcomeSymbol.isHidden = look.symbol == nil
        detailLabel.content = { theme in
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            paragraph.minimumLineHeight = Self.lineHeight
            paragraph.maximumLineHeight = Self.lineHeight
            return NSAttributedString(
                string: detail,
                attributes: [.font: Self.font, .foregroundColor: look.textColor(theme), .paragraphStyle: paragraph])
        }
        showOutcomeSymbol()
        if let choice = row.choice {
            popUp.isHidden = false
            addsLabel.isHidden = true
            popUp.set(
                row.choices, selected: choice, blockedReason: row.replaceBlockedReason,
                label: "Choice for \(row.relativePath)")
        } else {
            popUp.isHidden = true
            addsLabel.isHidden = false
            addsLabel.content = { theme in
                singleLineText([(adds, Self.font, theme.palette.textSecondary)])
            }
        }
        intent.isHidden = row.mode == nil
        if let mode = row.mode { intent.set(mode) }
        setAccessibilityLabel(row.relativePath)
        needsLayout = true
        needsDisplay = true
    }

    var isReplacing: Bool { row?.choice == .overwrite }

    private var leftPadding: CGFloat {
        let layout = CopyPasteSheetLayout.self
        let depth = min(row?.depth ?? 0, layout.maxIndentDepth)
        return CGFloat(layout.rowHorizontal + Double(depth) * layout.indent)
    }

    private var trailingWidth: CGFloat {
        popUp.isHidden ? addsLabel.naturalWidth : popUp.preferredWidth
    }

    /// The chip's width with its gap, when the row has one.
    private var intentWidth: CGFloat {
        intent.isHidden ? 0 : intent.naturalSize.width + CGFloat(CopyPasteSheetLayout.rowColumnGap)
    }

    private func textWidth(_ width: CGFloat) -> CGFloat {
        let layout = CopyPasteSheetLayout.self
        return max(
            0,
            width - leftPadding - CGFloat(layout.glyphColumn) - 2 * CGFloat(layout.rowColumnGap) - trailingWidth
                - intentWidth - CGFloat(layout.rowHorizontal))
    }

    /// A line of the row's text: the font's natural line, 15 at 13 pt.
    private static let lineHeight = ThemeFonts.normalLineHeight(font)

    private var outcome = ReviewOutcomeLook.none

    /// The outcome's symbol in its color, drawn again with the theme.
    private func showOutcomeSymbol() {
        guard let name = outcome.symbol else { return }
        let size = CGFloat(CopyPasteSheetLayout.outcomeSymbolSize)
        let configuration = NSImage.SymbolConfiguration(pointSize: size - 2, weight: .regular)
            .applying(NSImage.SymbolConfiguration(paletteColors: [outcome.color(theme)]))
        outcomeSymbol.image = NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(configuration)
    }

    /// The cards side by side while each has room, else one above the other.
    private func cardsSideBySide(_ inner: CGFloat) -> Bool {
        let layout = CopyPasteSheetLayout.self
        return inner >= 2 * CGFloat(layout.factCardMinWidth) + CGFloat(layout.factCardGap)
    }

    private func cardsHeight(_ inner: CGFloat) -> CGFloat {
        let gap = CGFloat(CopyPasteSheetLayout.factCardGap)
        if cardsSideBySide(inner) {
            let width = (inner - gap) / 2
            return factCards.map { $0.height(forWidth: width) }.max() ?? 0
        }
        return factCards.reduce(0) { $0 + $1.height(forWidth: inner) } + gap / 2
    }

    /// The outcome's width: the line less its symbol, where it has one.
    private func outcomeWidth(_ inner: CGFloat) -> CGFloat {
        guard !outcomeSymbol.isHidden else { return inner }
        let layout = CopyPasteSheetLayout.self
        return max(1, inner - CGFloat(layout.outcomeSymbolSize + layout.outcomeSymbolGap))
    }

    /// The detail's height: it wraps where it is long, each line at `lineHeight`.
    private func detailHeight(_ inner: CGFloat) -> CGFloat {
        max(Self.lineHeight, ceil(detailLabel.height(forWidth: outcomeWidth(inner))))
    }

    private func contentsHeight(_ inner: CGFloat) -> CGFloat {
        max(Self.lineHeight, ceil(contentsLabel.height(forWidth: inner)))
    }

    private var showsCards: Bool { !(factCards.first?.isHidden ?? true) }

    private func textHeight(_ inner: CGFloat) -> CGFloat {
        let gap = CGFloat(CopyPasteSheetLayout.rowTextGap)
        var height = Self.lineHeight
        if !pathLabel.isHidden { height += gap + Self.lineHeight }
        if showsCards { height += 2 * gap + cardsHeight(inner) }
        if !contentsLabel.isHidden { height += gap + contentsHeight(inner) }
        if showsCards { height += gap }
        return height + gap + detailHeight(inner)
    }

    /// The height last measured, and the width it was for: the sheet asks twice for each layout.
    private var measured: (width: CGFloat, height: CGFloat)?

    func height(forWidth width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let layout = CopyPasteSheetLayout.self
        let content = max(
            textHeight(textWidth(width)), CGFloat(layout.glyphSize), CGFloat(DesignTokens.controlHeights.regular))
        let height = content + 2 * CGFloat(layout.rowVertical)
        measured = (width, height)
        return height
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        showOutcomeSymbol()
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let layout = CopyPasteSheetLayout.self
        let height = bounds.height
        let glyphX = leftPadding
        let x = glyphX + CGFloat(layout.glyphColumn + layout.rowColumnGap)
        // The glyph, the choice and the chip are centered on the cards where the row has them, so a folder's row,
        // whose "Inside" line lies under its cards, lines up as a file's does; else on the row.
        var middle = height / 2
        let inner = textWidth(bounds.width)
        let gap = CGFloat(layout.rowTextGap)
        // Each line takes 15; the labels keep their own height, so no descender is cut.
        var y = (height - textHeight(inner)) / 2
        let nameHeight = ceil(nameLabel.height(forWidth: 10_000))
        nameLabel.frame = NSRect(x: x, y: y, width: inner, height: nameHeight)
        y += Self.lineHeight + gap
        if !pathLabel.isHidden {
            let pathHeight = ceil(pathLabel.height(forWidth: 10_000))
            pathLabel.frame = NSRect(x: x, y: y, width: inner, height: pathHeight)
            y += Self.lineHeight + gap
        }
        if showsCards {
            y += gap
            let cardGap = CGFloat(layout.factCardGap)
            if cardsSideBySide(inner) {
                let width = (inner - cardGap) / 2
                let height = cardsHeight(inner)
                for (index, card) in factCards.enumerated() {
                    card.frame = NSRect(x: x + CGFloat(index) * (width + cardGap), y: y, width: width, height: height)
                }
                middle = y + height / 2
                y += height + gap
            } else {
                let top = y
                for card in factCards {
                    let height = card.height(forWidth: inner)
                    card.frame = NSRect(x: x, y: y, width: inner, height: height)
                    y += height + cardGap / 2
                }
                middle = (top + y - cardGap / 2) / 2
                y += gap - cardGap / 2
            }
        }
        if !contentsLabel.isHidden {
            let height = contentsHeight(inner)
            contentsLabel.frame = NSRect(x: x, y: y, width: inner, height: height + 1)
            y += height + gap
        }
        if showsCards { y += gap }
        var detailX = x
        if !outcomeSymbol.isHidden {
            let size = CGFloat(layout.outcomeSymbolSize)
            outcomeSymbol.frame = NSRect(x: x, y: y + (Self.lineHeight - size) / 2, width: size, height: size)
            detailX += size + CGFloat(layout.outcomeSymbolGap)
        }
        detailLabel.frame = NSRect(x: detailX, y: y, width: outcomeWidth(inner), height: detailHeight(inner) + 1)
        let glyphSize = CGFloat(layout.glyphSize)
        glyph.frame = NSRect(
            x: glyphX + (CGFloat(layout.glyphColumn) - glyphSize) / 2, y: middle - glyphSize / 2, width: glyphSize,
            height: glyphSize)
        let trailing = trailingWidth
        let right = bounds.width - CGFloat(layout.rowHorizontal)
        if popUp.isHidden {
            let addsHeight = ceil(addsLabel.height(forWidth: 10_000))
            addsLabel.frame = NSRect(
                x: right - trailing, y: middle - addsHeight / 2, width: trailing, height: addsHeight)
        } else {
            let popHeight = CGFloat(DesignTokens.controlHeights.regular)
            popUp.frame = NSRect(x: right - trailing, y: middle - popHeight / 2, width: trailing, height: popHeight)
        }
        if !intent.isHidden {
            let size = intent.naturalSize
            intent.frame = NSRect(
                x: right - trailing - CGFloat(layout.rowColumnGap) - size.width, y: middle - size.height / 2,
                width: size.width, height: size.height)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        guard isReplacing else { return }
        // The danger color at 7%.
        NSColor(theme.palette.danger.withAlpha(CopyPasteSheetLayout.replacingAlpha)).setFill()
        bounds.fill(using: .sourceOver)
    }

    @objc private func choicePicked(_ sender: Any?) {
        guard let choice = popUp.choice else { return }
        onChoice(choice)
    }
}
