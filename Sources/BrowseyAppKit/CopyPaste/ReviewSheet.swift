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
    private let moreLink = SheetLink(title: "")
    /// "What happens", "From …" and "In …" over the rows' second lines.
    let headings = ReviewColumnHeadings()
    /// The rows listed: the first 300 until "Show all". Each is measured, and views are made only for those on screen
    /// and a margin around them, as thousands of views held the main thread for seconds: the window's layout engine
    /// takes longer for each frame set the more views it holds.
    private var listedRows: [ReviewRow] = []
    /// The width the listed rows keep at the right for their choices and chips: the widest of them, so the columns
    /// of every row line up with the headings.
    private var choiceReserve: CGFloat = 0
    /// Each listed row's top in the list and its height, at `measuredWidth`; measured again once the rows or the
    /// width change.
    private var rowTops: [CGFloat] = []
    private var rowHeights: [CGFloat] = []
    private var measuredWidth: CGFloat?
    /// Bumped as the rows change: a view shows its row again when it shows an older one.
    private var version = 0
    /// The views on screen, by row, and those put by, hidden, for the rows a scroll brings.
    private var liveViews: [Int: ReviewRowView] = [:]
    private var spareViews: [ReviewRowView] = []
    private var shown: [ObjectIdentifier: (index: Int, version: Int)] = [:]
    /// Measures a row's height, never in the window.
    private let measuringRow = ReviewRowView()
    /// Rows made beyond what is visible, above and below, so a scroll finds them there.
    private static let margin: CGFloat = 400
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
        addSubview(headings)
        headings.set(CopyPasteReview.columnTitles(model.review, action: model.action), conflicts: model.hasConflicts)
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
        scroll.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(listScrolled(_:)), name: NSView.boundsDidChangeNotification,
            object: scroll.contentView)
        // The list's view grows with the window too, which moves no bounds: the rows it now has room for are made.
        scroll.contentView.postsFrameChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(listScrolled(_:)), name: NSView.frameDidChangeNotification,
            object: scroll.contentView)
        model.onChange = { [weak self] in self?.update() }
        update()
    }

    @objc private func listScrolled(_ notification: Notification) {
        guard let width = measuredWidth else { return }
        placeVisibleRows(width: width)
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
        let focusedRow = focusedRowId
        let hadKeyboard = (window?.firstResponder as? NSView)?.isDescendant(of: self) ?? false
        listedRows = Array(model.visibleRows)
        version += 1
        measuredWidth = nil
        moreLink.title = ReviewSheetText.showAll(model.rows.count)
        moreLink.isHidden = model.hiddenRowCount == 0
        showsList = !model.rows.isEmpty
        headings.isHidden = !showsList
        // The rows on screen show the change at once, as a choice changes them, not at the next layout.
        if list.bounds.width > 0 {
            measureRows(width: list.bounds.width)
            placeVisibleRows(width: list.bounds.width)
        }
        restoreKeyboard(to: focusedRow, hadKeyboard: hadKeyboard)
        contentChanged()
        applyTheme(theme, throughSubviews: true)
    }

    /// The rows' views made now, in the list's order: those on screen and a margin around them.
    var rowViewsShown: [ReviewRowView] { liveViews.sorted { $0.key < $1.key }.map(\.value) }

    // MARK: Layout

    override func barHeight(forWidth width: CGFloat) -> CGFloat {
        (bar?.height(forWidth: width) ?? 0) + (headings.isHidden ? 0 : headings.height)
    }

    /// The bar, then the headings over the list.
    override func layoutBar(in rect: NSRect) {
        let headingsHeight = headings.isHidden ? 0 : headings.height
        bar?.frame = NSRect(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height - headingsHeight)
        headings.frame = NSRect(
            x: rect.minX, y: rect.maxY - headingsHeight, width: rect.width, height: headingsHeight)
    }

    override func layoutRows(width: CGFloat) -> CGFloat {
        let line = CGFloat(CopyPasteSheetLayout.border)
        if measuredWidth != width || rowHeights.count != listedRows.count { measureRows(width: width) }
        // Each row after the first starts with its 1 pt line; a row marked Replace has its tint under it too.
        var separators: [CGFloat] = []
        var tintedSeparators: [CGFloat] = []
        for index in listedRows.indices.dropFirst() {
            let y = rowTops[index] - line
            separators.append(y)
            if listedRows[index].choice == .overwrite { tintedSeparators.append(y) }
        }
        var y = listedRows.indices.last.map { rowTops[$0] + rowHeights[$0] } ?? listInsets.top
        if !moreLink.isHidden {
            if !listedRows.isEmpty {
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
        placeVisibleRows(width: width)
        return y - listInsets.top
    }

    /// Every listed row's height at `width`, by a view of its own that is never in the window.
    private func measureRows(width: CGFloat) {
        let line = CGFloat(CopyPasteSheetLayout.border)
        var y = listInsets.top
        rowTops = []
        rowHeights = []
        rowTops.reserveCapacity(listedRows.count)
        rowHeights.reserveCapacity(listedRows.count)
        var reserve: CGFloat = 0
        for (index, row) in listedRows.enumerated() {
            if index > 0 { y += line }
            measuringRow.configure(row, measuring: true) { _ in }
            let height = measuringRow.height(forWidth: width)
            reserve = max(reserve, measuringRow.trailingWidth)
            rowTops.append(y)
            rowHeights.append(height)
            y += height
        }
        measuredWidth = width
        choiceReserve = reserve
        headings.reserve = reserve
    }

    /// Makes views for the rows on screen and the margin around them, from those put by first, and puts by the rest.
    /// The row that has the keyboard keeps its view wherever it is scrolled to.
    private func placeVisibleRows(width: CGFloat) {
        guard rowHeights.count == listedRows.count else { return }
        let visible = scroll.contentView.bounds
        let top = visible.minY - Self.margin
        let bottom = top + max(visible.height, scroll.frame.height, 600) + 2 * Self.margin
        // The first row ending below `top`.
        var low = 0
        var high = listedRows.count
        while low < high {
            let middle = (low + high) / 2
            if rowTops[middle] + rowHeights[middle] < top { low = middle + 1 } else { high = middle }
        }
        var wanted = IndexSet()
        var index = low
        while index < listedRows.count, rowTops[index] <= bottom {
            wanted.insert(index)
            index += 1
        }
        let focused = window?.firstResponder as? NSView
        for (index, view) in liveViews where !wanted.contains(index) {
            if let focused, focused.isDescendant(of: view), listedRows.indices.contains(index) {
                wanted.insert(index)
                continue
            }
            liveViews[index] = nil
            view.isHidden = true
            spareViews.append(view)
        }
        for index in wanted {
            let view = liveViews[index] ?? takeView()
            liveViews[index] = view
            if shown[ObjectIdentifier(view)].map({ $0.index != index || $0.version != version }) ?? true {
                let row = listedRows[index]
                view.configure(row) { [weak self] choice in
                    self?.model.choose(choice, for: row.node)
                }
                shown[ObjectIdentifier(view)] = (index, version)
            }
            let frame = NSRect(x: 0, y: rowTops[index], width: width, height: rowHeights[index])
            view.choiceReserve = choiceReserve
            if view.frame != frame { view.frame = frame }
            if view.isHidden { view.isHidden = false }
        }
    }

    /// A view put by, or a new one in the list.
    private func takeView() -> ReviewRowView {
        if let view = spareViews.popLast() { return view }
        let view = ReviewRowView()
        list.addSubview(view)
        view.applyTheme(theme, throughSubviews: true)
        return view
    }

    /// The row whose choice has the keyboard.
    private var focusedRowId: String? {
        guard let focused = window?.firstResponder as? NSView else { return nil }
        return liveViews.values.first { focused.isDescendant(of: $0) }?.row?.id
    }

    /// After the rows changed: the keyboard stays with its row, wherever the row now is; where the row is gone or
    /// has no choice now, or the keyboard was on a view now hidden ("Show all"), which AppKit hands it to the window
    /// for, it goes back to the start button.
    private func restoreKeyboard(to id: String?, hadKeyboard: Bool) {
        guard let window, hadKeyboard else { return }
        if let id, let index = listedRows.firstIndex(where: { $0.id == id && $0.choice != nil }) {
            reveal(index)
            if let popUp = liveViews[index]?.popUp {
                if window.firstResponder !== popUp { moveKeyboard(to: popUp) }
                return
            }
        }
        let focused = window.firstResponder as? NSView
        let kept = focused.map { $0.isDescendant(of: self) && !$0.isHiddenOrHasHiddenAncestor } ?? false
        if id != nil || !kept, let start = initialResponder {
            window.makeFirstResponder(start)
        }
    }

    /// Scrolls row `index` into view and makes its view.
    private func reveal(_ index: Int) {
        guard rowTops.indices.contains(index), let width = measuredWidth else { return }
        list.scrollToVisible(NSRect(x: 0, y: rowTops[index], width: width, height: rowHeights[index]))
        placeVisibleRows(width: width)
    }

    // MARK: Keys

    override func focusOrder() -> [NSView] {
        var order: [NSView] = []
        if let bar { order += bar.focusOrder() }
        order += rowViewsShown.compactMap { $0.popUp.isHidden ? nil : $0.popUp }
        if !moreLink.isHidden { order.append(moreLink) }
        return order + buttons.filter(\.isEnabled)
    }

    /// Tab goes round the bar, the rows' choices, "Show all" and the buttons. The rows' choices go by the list, not by
    /// the views on screen: Tab into the list lands on the first row's, Shift-Tab into it on the last's, and from one
    /// row's to the next's, each made and scrolled to where it is off screen.
    override func cycleFocus(backward: Bool) {
        noteKeyboardMoved()
        let before = bar?.focusOrder() ?? []
        let after: [NSView] = (moreLink.isHidden ? [] : [moreLink]) + buttons.filter(\.isEnabled)
        let choices = listedRows.indices.filter { listedRows[$0].choice != nil }
        let focused = focusedControl
        enum Stop {
            case view(NSView)
            case row(Int)
        }
        func first() -> Stop? {
            before.first.map(Stop.view) ?? choices.first.map(Stop.row) ?? after.first.map(Stop.view)
        }
        func last() -> Stop? { after.last.map(Stop.view) ?? choices.last.map(Stop.row) ?? before.last.map(Stop.view) }
        let next: Stop?
        if let row = liveViews.first(where: { $0.value.popUp === focused })?.key {
            next =
                backward
                ? (choices.last { $0 < row }.map(Stop.row) ?? before.last.map(Stop.view) ?? last())
                : (choices.first { $0 > row }.map(Stop.row) ?? after.first.map(Stop.view) ?? first())
        } else if let index = before.firstIndex(where: { $0 === focused }) {
            next =
                backward
                ? (index > 0 ? .view(before[index - 1]) : last())
                : (index < before.count - 1
                    ? .view(before[index + 1]) : choices.first.map(Stop.row) ?? after.first.map(Stop.view))
        } else if let index = after.firstIndex(where: { $0 === focused }) {
            next =
                backward
                ? (index > 0
                    ? .view(after[index - 1]) : choices.last.map(Stop.row) ?? before.last.map(Stop.view) ?? last())
                : (index < after.count - 1 ? .view(after[index + 1]) : first())
        } else {
            next = backward ? last() : first()
        }
        switch next {
        case .view(let view): moveKeyboard(to: view)
        case .row(let index):
            reveal(index)
            if let popUp = liveViews[index]?.popUp { moveKeyboard(to: popUp) }
        case nil: break
        }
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
    @objc private func showAllPressed(_ sender: Any?) {
        guard !model.showAllRows else { return }
        model.showAllRows = true
    }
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

/// One item of the review, in two lines: its glyph and name (with the folder it is in when nested deeper than the
/// indent, or the name Keep Both gives), then what happens to it and what the two sides are, under the list's
/// headings; a third where the choice has more to say (where a merge adds, what Replace takes). Its choice at the right; in a
/// paste of both, whether it is moved or copied before that.
@MainActor
final class ReviewRowView: NSView, ThemeApplying {
    let glyph = SheetGlyphView(.file)
    let nameLabel = ThemedText { _ in NSAttributedString() }
    /// Where both are kept, "→ notes copy.txt" after the name: the arrow, and the name it gets in blue.
    let arrowLabel = ThemedText { _ in NSAttributedString() }
    let newNameLabel = ThemedText { _ in NSAttributedString() }
    let pathLabel = ThemedText { _ in NSAttributedString() }
    /// "Skipping", "Replacing" in the color of what happens.
    let actionLabel = ThemedText { _ in NSAttributedString() }
    /// The side being pasted and the one already there, under "From …" and "In …".
    let fromLabel = ThemedText { _ in NSAttributedString() }
    let intoLabel = ThemedText { _ in NSAttributedString() }
    let detailLabel: ThemedText
    let popUp = ReviewChoicePopUp()
    let intent = ReviewIntentChip()
    private(set) var row: ReviewRow?
    /// The width kept at the right for the choices and chips of every row, so the columns of all rows and the
    /// headings line up.
    var choiceReserve: CGFloat = 0 {
        didSet { if choiceReserve != oldValue { needsLayout = true } }
    }
    private var onChoice: (CopyPasteChoice) -> Void = { _ in }
    private var theme = AppearanceModel.shared.theme
    static let nameFont = ThemeFonts.sans(DesignTokens.typeScale.body, .medium)
    static let smallFont = ThemeFonts.sans(DesignTokens.typeScale.small)
    static let actionFont = ThemeFonts.sans(DesignTokens.typeScale.small, .semibold)
    /// The name's line and the small lines under it: the fonts' natural lines.
    private static let nameLine = ThemeFonts.normalLineHeight(nameFont)
    static let smallLine = ThemeFonts.normalLineHeight(smallFont)

    init() {
        detailLabel = ThemedText(wrapping: true) { _ in NSAttributedString() }
        super.init(frame: .zero)
        setAccessibilityElement(true)
        setAccessibilityRole(.row)
        setAccessibilityIdentifier("reviewSheet.row")
        nameLabel.lineBreakMode = .byTruncatingMiddle
        pathLabel.lineBreakMode = .byTruncatingTail
        nameLabel.setAccessibilityIdentifier("reviewSheet.row.name")
        newNameLabel.setAccessibilityIdentifier("reviewSheet.row.newName")
        arrowLabel.setAccessibilityElement(false)
        pathLabel.setAccessibilityIdentifier("reviewSheet.row.path")
        actionLabel.setAccessibilityIdentifier("reviewSheet.row.action")
        fromLabel.setAccessibilityIdentifier("reviewSheet.row.from")
        intoLabel.setAccessibilityIdentifier("reviewSheet.row.into")
        detailLabel.setAccessibilityIdentifier("reviewSheet.row.detail")
        for view in [
            glyph, nameLabel, arrowLabel, newNameLabel, pathLabel, actionLabel, fromLabel, intoLabel, detailLabel,
            popUp, intent,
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

    /// Shows `row`. `measuring`: only for its height, so its choice menu is sized, not filled.
    func configure(_ row: ReviewRow, measuring: Bool = false, onChoice: @escaping (CopyPasteChoice) -> Void) {
        self.row = row
        self.onChoice = onChoice
        measured = nil
        glyph.shape = row.kind == .folder ? .folder : .file
        let name = row.name
        let newName = row.keepBothName
        // Cut in the middle, as Finder cuts a name, so its end and its extension stay. Kept next to the one there,
        // the name it gets follows it: "notes.txt → notes copy.txt".
        nameLabel.content = { theme in Self.name(name, Self.nameFont, NSColor(theme.palette.textPrimary)) }
        arrowLabel.isHidden = newName == nil
        newNameLabel.isHidden = newName == nil
        arrowLabel.content = { theme in singleLineText([("\u{2192}", Self.nameFont, theme.palette.textSecondary)]) }
        newNameLabel.content = { theme in
            Self.name(newName ?? "", Self.nameFont, ReviewActionLook.keepingBoth.color(theme))
        }
        nameLabel.toolTip = newName.map { "\(row.relativePath) \u{2192} \($0)" } ?? row.relativePath
        newNameLabel.toolTip = nameLabel.toolTip
        let hint = ReviewSheetText.folderHint(row, maxIndentDepth: CopyPasteSheetLayout.maxIndentDepth)
        // Where both are kept, the new name takes the rest of the line; the name's tooltip still says where it is.
        pathLabel.isHidden = hint == nil || newName != nil
        pathLabel.toolTip = pathLabel.isHidden ? nil : hint
        pathLabel.content = { theme in singleLineText([(hint ?? "", Self.smallFont, theme.palette.textSecondary)]) }
        let look = ReviewActionLook(row)
        let action = row.action
        actionLabel.content = { theme in
            NSAttributedString(
                string: action, attributes: [.font: Self.actionFont, .foregroundColor: look.color(theme)])
        }
        let facts = row.facts
        fromLabel.content = { theme in facts.first.map { Self.factText($0, theme) } ?? NSAttributedString() }
        intoLabel.content = { theme in facts.count > 1 ? Self.factText(facts[1], theme) : NSAttributedString() }
        // The tooltip and VoiceOver say the column and the tag in words: "From “Downloads”: 2.1 MB · today · newer".
        fromLabel.toolTip = facts.first?.line
        intoLabel.toolTip = facts.count > 1 ? facts[1].line : nil
        fromLabel.setAccessibilityLabel(facts.first?.line)
        intoLabel.setAccessibilityLabel(facts.count > 1 ? facts[1].line : nil)
        let detail = row.detail
        detailLabel.isHidden = detail == nil
        detailLabel.content = { theme in
            let paragraph = NSMutableParagraphStyle()
            paragraph.lineBreakMode = .byWordWrapping
            return NSAttributedString(
                string: detail ?? "",
                attributes: [
                    .font: Self.smallFont, .foregroundColor: look.detailColor(theme), .paragraphStyle: paragraph,
                ])
        }
        if let choice = row.choice {
            popUp.isHidden = false
            if measuring {
                popUp.prepareWidth(row.choices, blockedReason: row.replaceBlockedReason)
            } else {
                popUp.set(
                    row.choices, selected: choice, blockedReason: row.replaceBlockedReason,
                    label: "Choice for \(row.relativePath)")
            }
        } else {
            popUp.isHidden = true
        }
        intent.isHidden = row.mode == nil
        if let mode = row.mode { intent.set(mode) }
        let renamed = newName.map { "Kept as \u{201C}\($0)\u{201D}" }
        let said = ([action, renamed].compactMap { $0 } + facts.map(\.line) + [detail].compactMap { $0 })
            .joined(separator: ". ")
        setAccessibilityLabel(row.relativePath)
        setAccessibilityHelp(said)
        needsLayout = true
        needsDisplay = true
    }

    /// A name on one line, cut in the middle.
    private static func name(_ name: String, _ font: NSFont, _ color: NSColor) -> NSAttributedString {
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingMiddle
        return NSAttributedString(
            string: name, attributes: [.font: font, .foregroundColor: color, .paragraphStyle: paragraph])
    }

    /// The widths of two names sharing `room`: each whole where both fit; else the shorter whole up to half, and the
    /// longer the rest.
    static func share(_ room: CGFloat, _ first: CGFloat, _ second: CGFloat) -> (CGFloat, CGFloat) {
        guard first + second > room else { return (first, second) }
        if first <= second {
            let kept = min(first, room / 2)
            return (kept, max(0, room - kept))
        }
        let kept = min(second, room / 2)
        return (max(0, room - kept), kept)
    }

    /// "2.1 MB · today, 9:02 AM ↑": the side's text, with a green arrow where it is the newer, or a gray "=" where
    /// the two look the same.
    private static func factText(_ fact: ReviewFact, _ theme: Theme) -> NSAttributedString {
        let text = NSMutableAttributedString(
            attributedString: singleLineText([(fact.text, smallFont, theme.palette.textPrimary)]))
        switch fact.tag {
        case ReviewFact.newerTag?:
            text.append(
                NSAttributedString(
                    string: " \u{2191}",
                    attributes: [.font: actionFont, .foregroundColor: ReviewActionLook.adding.color(theme)]))
        case ReviewFact.sameTag?:
            text.append(singleLineText([(" =", actionFont, theme.palette.textSecondary)]))
        default: break
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineBreakMode = .byTruncatingTail
        text.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: text.length))
        return text
    }

    var isReplacing: Bool { row?.choice == .overwrite }

    /// Where the name starts: indented by the row's depth, up to the deepest indent.
    private var nameX: CGFloat {
        let layout = CopyPasteSheetLayout.self
        let depth = min(row?.depth ?? 0, layout.maxIndentDepth)
        return CGFloat(layout.rowHorizontal + layout.glyphColumn + layout.rowColumnGap + Double(depth) * layout.indent)
    }

    /// This row's choice and chip, with the gaps before them.
    var trailingWidth: CGFloat {
        let gap = CGFloat(CopyPasteSheetLayout.rowColumnGap)
        var width: CGFloat = 0
        if !popUp.isHidden { width += popUp.preferredWidth + gap }
        if !intent.isHidden { width += intent.naturalSize.width + gap }
        return width
    }

    /// The lines under the name start where a top-level item's name does, and the third goes to the row's right.
    private func detailWidth(_ width: CGFloat) -> CGFloat {
        let layout = CopyPasteSheetLayout.self
        return max(1, width - CGFloat(layout.rowHorizontal) - ReviewColumns.textX)
    }

    private func detailHeight(_ width: CGFloat) -> CGFloat {
        detailLabel.isHidden ? 0 : ceil(detailLabel.height(forWidth: detailWidth(width)))
    }

    /// The height last measured, and the width it was for: the sheet asks twice for each layout.
    private var measured: (width: CGFloat, height: CGFloat)?

    func height(forWidth width: CGFloat) -> CGFloat {
        if let measured, measured.width == width { return measured.height }
        let layout = CopyPasteSheetLayout.self
        var content = Self.nameLine + CGFloat(layout.rowTextGap) + Self.smallLine
        if !detailLabel.isHidden { content += CGFloat(layout.rowTextGap) + detailHeight(width) }
        let height = max(content, CGFloat(DesignTokens.controlHeights.regular)) + 2 * CGFloat(layout.rowVertical)
        measured = (width, height)
        return height
    }

    func applyTheme(_ theme: Theme) {
        self.theme = theme
        needsDisplay = true
    }

    override func layout() {
        super.layout()
        let layout = CopyPasteSheetLayout.self
        let gap = CGFloat(layout.rowTextGap)
        let columnGap = CGFloat(layout.rowColumnGap)
        let right = bounds.width - CGFloat(layout.rowHorizontal)
        var y = CGFloat(layout.rowVertical)
        // Line 1: the glyph, the name and where it is, as far as the choice.
        let nameRight = right - trailingWidth
        let glyphSize = CGFloat(layout.glyphSize)
        let glyphX = nameX - columnGap - CGFloat(layout.glyphColumn)
        glyph.frame = NSRect(
            x: glyphX + (CGFloat(layout.glyphColumn) - glyphSize) / 2, y: y + (Self.nameLine - glyphSize) / 2,
            width: glyphSize, height: glyphSize)
        let room = max(0, nameRight - nameX)
        let nameHeight = ceil(nameLabel.height(forWidth: 10_000))
        if !newNameLabel.isHidden {
            // The name and the name it gets share the line, around the arrow.
            let arrowWidth = arrowLabel.naturalWidth + 1
            let space = columnGap / 2
            // Where the line is too short even for the arrow, it shows none of it rather than run into the choice.
            arrowLabel.isHidden = room < arrowWidth + 2 * space
            let (oldWidth, newWidth) = Self.share(
                max(0, room - arrowWidth - 2 * space), nameLabel.naturalWidth + 1, newNameLabel.naturalWidth + 1)
            nameLabel.frame = NSRect(x: nameX, y: y, width: oldWidth, height: nameHeight)
            arrowLabel.frame = NSRect(x: nameX + oldWidth + space, y: y, width: arrowWidth, height: nameHeight)
            newNameLabel.frame = NSRect(
                x: arrowLabel.frame.maxX + space, y: y, width: newWidth, height: nameHeight)
        } else if pathLabel.isHidden {
            nameLabel.frame = NSRect(x: nameX, y: y, width: room, height: nameHeight)
        } else {
            // The name keeps at least half the line; where it is in fills what is left.
            let nameWidth = min(nameLabel.naturalWidth + 1, max(room / 2, room - pathLabel.naturalWidth - columnGap))
            nameLabel.frame = NSRect(x: nameX, y: y, width: nameWidth, height: nameHeight)
            let pathHeight = ceil(pathLabel.height(forWidth: 10_000))
            let pathX = nameX + nameWidth + columnGap / 2
            pathLabel.frame = NSRect(
                x: pathX, y: y + (Self.nameLine - pathHeight) / 2 + 1, width: max(0, nameRight - pathX),
                height: pathHeight)
        }
        let linesMiddle = y + (Self.nameLine + gap + Self.smallLine) / 2
        y += Self.nameLine + gap
        // Line 2: what happens, and the two sides, in the columns the headings have.
        let columns = ReviewColumns(width: bounds.width, reserve: choiceReserve)
        for (label, column) in [(actionLabel, columns.action), (fromLabel, columns.from), (intoLabel, columns.into)] {
            let height = ceil(label.height(forWidth: 10_000))
            label.frame = NSRect(x: column.minX, y: y, width: column.width, height: height)
        }
        y += Self.smallLine + gap
        // Line 3: what the choice does, across the row.
        if !detailLabel.isHidden {
            detailLabel.frame = NSRect(
                x: ReviewColumns.textX, y: y, width: detailWidth(bounds.width), height: detailHeight(bounds.width) + 1)
        }
        // The choice and the chip, by the first two lines.
        var x = right
        if !popUp.isHidden {
            let width = popUp.preferredWidth
            let height = CGFloat(DesignTokens.controlHeights.regular)
            x -= width
            popUp.frame = NSRect(x: x, y: linesMiddle - height / 2, width: width, height: height)
            x -= columnGap
        }
        if !intent.isHidden {
            let size = intent.naturalSize
            intent.frame = NSRect(
                x: x - size.width, y: linesMiddle - size.height / 2, width: size.width, height: size.height)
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
