import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// One of the filter bar's menus, as a popover that stays open while values are chosen: each value with a ✓ when
/// chosen, a tag's dot, its title and how many items choosing it would leave, those chosen at another granularity
/// matching items here under "Selected", and those matching none under "Not in This Folder". A click, or Return on the
/// highlighted row, chooses or takes off a value and the counts follow; Esc or a click outside closes it. A long list
/// has a field to narrow it. Date includes a field picker at its top for all five date fields. Tags shows each tag's
/// tag key. It works and looks as Tags… does: ↓ and ↑ move a highlight, the field (or, in a short list, the list)
/// keeping the keyboard.
@MainActor
final class FilterChoicesPopover: NSObject, NSPopoverDelegate {
    let group: FilterGroup
    private let popover = NSPopover()
    /// The window it hangs from, which has the keyboard back when it closes by Escape.
    private weak var parent: NSWindow?
    let view: FilterChoicesView
    /// The rows as they are now, counted again after each choice.
    private let rows: () -> [FilterMenuRow]
    /// Whether this menu's values are still being read from disk.
    private let isLoading: () -> Bool
    private let onToggle: (String) -> Void
    private let onClearGroup: () -> Void
    /// For Date: the active date field (nil when a saved unknown field is suspended) and callback when changed.
    private let dateField: (() -> DateFilterField?)?
    private let onChooseDateField: ((DateFilterField) -> Void)?
    /// The tag keys' keys by tag (`FinderTag.key`), for Tags.
    let keys: [String: String]
    var onClose: () -> Void = {}

    static let width: CGFloat = 250
    static let rowHeight: CGFloat = TagsPopover.rowHeight
    /// From this many rows the list has a field to narrow it.
    static let filterFrom = 9

    /// `keys`: the tag keys' keys by tag, shown on Tags' rows; the other menus have none.
    init(
        group: FilterGroup, rows: @escaping () -> [FilterMenuRow], isLoading: @escaping () -> Bool = { false },
        onToggle: @escaping (String) -> Void, onClearGroup: @escaping () -> Void, keys: [String: String] = [:],
        dateField: (() -> DateFilterField?)? = nil, onChooseDateField: ((DateFilterField) -> Void)? = nil
    ) {
        self.group = group
        self.rows = rows
        self.isLoading = isLoading
        self.onToggle = onToggle
        self.onClearGroup = onClearGroup
        self.keys = keys
        self.dateField = dateField
        self.onChooseDateField = onChooseDateField
        view = FilterChoicesView(
            title: group.title, showsDateFieldPicker: group == .date && dateField != nil,
            loadingWord: group == .date ? "dates" : group.title.lowercased())
        super.init()
        view.owner = self
        let controller = NSViewController()
        controller.view = view
        popover.contentViewController = controller
        popover.behavior = .transient
        popover.animates = false
        popover.delegate = self
    }

    var isShown: Bool { popover.isShown }

    func show(from anchor: NSView) {
        refresh(keeping: nil)
        parent = anchor.window
        // A window that isn't on screen (a windowless test) shows nothing.
        guard anchor.window?.isVisible == true else { return }
        popover.show(relativeTo: anchor.bounds, of: anchor, preferredEdge: .maxY)
        // The field has the keyboard, as in Tags…; a short list without one has it itself (never the date picker).
        view.window?.makeFirstResponder(view.hasFilter ? view.filter : view)
    }

    func close() { popover.close() }

    /// Closed by Escape: the keyboard goes back to the pane in the window it hung from that last had it, as before it
    /// opened. A click outside needs none of this: the click gives the keyboard to where it lands.
    func closeByKey() {
        close()
        MainWindowController.keyboardBackFromPopover(in: parent)
    }

    nonisolated func popoverDidClose(_ notification: Notification) {
        MainActor.assumeIsolated { onClose() }
    }

    /// The rows counted again, narrowed by what the field holds; the value `id` stays highlighted.
    func refresh(keeping id: String?) {
        let hadFilter = view.hasFilter
        let responderBefore = view.window?.firstResponder
        let filterOwnedFocus =
            responderBefore === view.filter
            || (responderBefore as? NSTextView)?.delegate as AnyObject? === view.filter
        let listOwnedFocus = responderBefore === view
        if let dateField { view.selectDateField(dateField()) }
        let all = rows()
        let loading = isLoading()
        let typed = view.filter.stringValue
        // Keep the search control visible while it still contains text so typed text never filters behind a hidden field.
        let filtering = all.count >= Self.filterFrom || !typed.isEmpty
        let matcher = typed.isEmpty ? nil : NameMatcher(typed, mode: .contains)
        let shown = matcher.map { matcher in all.filter { matcher.matches($0.value.title) } } ?? all
        view.show(
            shown, filtering: filtering, anyChosen: all.contains(where: \.isChosen),
            loading: loading, keeping: id)
        // As tall as every row (and any section headings) needs, whatever the field leaves: it doesn't jump while typing.
        let extraHeadings =
            (all.contains { $0.section == .selected } ? 1 : 0) + (all.contains { $0.section == .missing } ? 1 : 0)
        let size = view.fittingSize(listed: all.count + extraHeadings, loading: loading)
        popover.contentSize = size
        if !popover.isShown {
            view.frame.size = size
        } else if !hadFilter, view.hasFilter, listOwnedFocus {
            view.window?.makeFirstResponder(view.filter)
        } else if hadFilter, !view.hasFilter, filterOwnedFocus {
            view.window?.makeFirstResponder(view)
        }
    }

    /// What the field holds changed: the first value left is highlighted, for Return to take, as in Tags….
    func filterChanged() {
        refresh(keeping: nil)
        if !view.filter.stringValue.isEmpty { view.selectFirst() }
    }

    func choose(_ row: FilterMenuRow) {
        onToggle(row.value.id)
        refresh(keeping: row.value.id)
    }

    func clearGroup() {
        onClearGroup()
        refresh(keeping: view.highlighted?.value.id)
    }

    /// Switches the Date menu's field, resetting any search text and highlight before refreshing. Always forwards to
    /// the controller so choosing Date Modified clears a suspended unfamiliar saved field.
    func chooseDateField(_ field: DateFilterField) {
        guard let onChooseDateField else { return }
        if dateField?() == field { return }
        view.filter.stringValue = ""
        onChooseDateField(field)
        refresh(keeping: nil)
    }

    /// The tag key's key of a value of Tags, for its row.
    func key(of value: FilterValue) -> String? {
        guard group == .tags, value.id.hasPrefix("tag:") else { return nil }
        return keys[String(value.id.dropFirst(4))]
    }

    /// Chooses the value titled `title`, as a click on its row does; false when there is none (scripted runs).
    func choose(title: String) -> Bool {
        guard let row = rows().first(where: { $0.value.title == title }) else { return false }
        choose(row)
        return true
    }

    /// Chooses the value with exact `id`, as a click on its row does; false when there is none (scripted runs/tests).
    func choose(id: String) -> Bool {
        guard let row = rows().first(where: { $0.value.id == id }) else { return false }
        choose(row)
        return true
    }
}

/// The popover's content: its title, optional Date field picker, optional search field, optional loading status, the
/// values and, at the foot, Clear for this menu and how the keys work, laid out as Tags… is.
final class FilterChoicesView: NSView, NSTableViewDataSource, NSTableViewDelegate, NSSearchFieldDelegate {
    weak var owner: FilterChoicesPopover?
    private let title: NSTextField
    let dateFieldPicker = NSPopUpButton(frame: .zero, pullsDown: false)
    let filter = NSSearchField()
    let loadingLabel = NSTextField(labelWithString: "")
    let table = NSTableView()
    private let scroll = NSScrollView()
    let clear = LinkButton(title: "Clear", fontSize: DesignTokens.typeScale.callout)
    private let hint = NSTextField(labelWithString: "↑↓ Move  ↩ Apply")
    private let empty = NSTextField(labelWithString: "Nothing here has any")
    /// The rows, with optional "Selected" and "Not in This Folder" headings.
    private(set) var items: [Item] = []
    private(set) var hasFilter = false
    private(set) var showsLoadingStatus = false
    let showsDateFieldPicker: Bool
    private let loadingWord: String

    enum Item {
        case value(FilterMenuRow)
        case heading(String)

        var row: FilterMenuRow? {
            if case .value(let row) = self { row } else { nil }
        }
    }

    static let inset = TagsPopoverView.inset
    static let titleHeight = TagsPopoverView.titleHeight
    static let pickerHeight: CGFloat = 22
    static let loadingHeight: CGFloat = 16
    static let filterHeight = TagsPopoverView.filterHeight
    static let footHeight = TagsPopoverView.footHeight

    init(title text: String, showsDateFieldPicker: Bool = false, loadingWord: String? = nil) {
        title = NSTextField(labelWithString: text)
        self.showsDateFieldPicker = showsDateFieldPicker
        self.loadingWord = loadingWord ?? text.lowercased()
        super.init(frame: NSRect(x: 0, y: 0, width: FilterChoicesPopover.width, height: 200))
        title.font = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
        title.alignment = .center

        dateFieldPicker.controlSize = .small
        dateFieldPicker.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        dateFieldPicker.autoenablesItems = false
        dateFieldPicker.isHidden = !showsDateFieldPicker
        for field in DateFilterField.allCases {
            dateFieldPicker.addItem(withTitle: field.title)
            dateFieldPicker.lastItem?.representedObject = field.rawValue
        }
        dateFieldPicker.target = self
        dateFieldPicker.action = #selector(dateFieldPicked)
        dateFieldPicker.setAccessibilityIdentifier("filterChoices.dateField")
        dateFieldPicker.setAccessibilityLabel("Date field")

        filter.placeholderString = "Filter \(text)"
        empty.stringValue = "Nothing here has any \(text.lowercased())"
        filter.delegate = self
        filter.sendsSearchStringImmediately = true
        filter.setAccessibilityIdentifier("filterChoices.filter")

        loadingLabel.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        loadingLabel.textColor = .secondaryLabelColor
        loadingLabel.alignment = .center
        loadingLabel.stringValue = "Reading \(self.loadingWord)\u{2026}"
        loadingLabel.isHidden = true
        loadingLabel.setAccessibilityIdentifier("filterChoices.loading")

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        table.addTableColumn(column)
        table.headerView = nil
        table.rowHeight = FilterChoicesPopover.rowHeight
        table.intercellSpacing = .zero
        table.backgroundColor = .clear
        table.style = .plain
        table.selectionHighlightStyle = .regular
        table.refusesFirstResponder = true
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.action = #selector(clicked)
        table.setAccessibilityIdentifier("filterChoices.list")
        scroll.documentView = table
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        clear.target = self
        clear.action = #selector(clearPressed)
        clear.toolTip = "Clear every value chosen in this menu"
        clear.setAccessibilityIdentifier("filterChoices.clear")
        hint.font = .systemFont(ofSize: NSFont.smallSystemFontSize)
        hint.textColor = .secondaryLabelColor
        hint.alignment = .right
        hint.lineBreakMode = .byTruncatingHead
        empty.textColor = .secondaryLabelColor
        empty.alignment = .center
        for subview in [title, dateFieldPicker, filter, loadingLabel, scroll, clear, hint, empty] as [NSView] {
            addSubview(subview)
        }
        setAccessibilityIdentifier("filterChoices")
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    func selectDateField(_ field: DateFilterField?) {
        guard showsDateFieldPicker else { return }
        if let field, let index = DateFilterField.allCases.firstIndex(of: field) {
            if dateFieldPicker.numberOfItems > DateFilterField.allCases.count {
                dateFieldPicker.removeItem(at: DateFilterField.allCases.count)
            }
            if dateFieldPicker.indexOfSelectedItem != index { dateFieldPicker.selectItem(at: index) }
        } else {
            if dateFieldPicker.numberOfItems == DateFilterField.allCases.count {
                dateFieldPicker.addItem(withTitle: "Unavailable")
                dateFieldPicker.lastItem?.isEnabled = false
                dateFieldPicker.lastItem?.representedObject = nil
            }
            dateFieldPicker.selectItem(at: DateFilterField.allCases.count)
        }
    }

    /// The size for `listed` rows (headings among them), up to as many as Tags… shows.
    func fittingSize(listed: Int, loading: Bool = false) -> NSSize {
        let rows = max(loading && listed == 0 ? 0 : 1, min(TagsPopover.mostRowsShown, listed))
        return NSSize(
            width: FilterChoicesPopover.width,
            height: Self.inset + Self.titleHeight + 8
                + (showsDateFieldPicker ? Self.pickerHeight + 8 : 0)
                + (hasFilter ? Self.filterHeight + 8 : 0)
                + (loading ? Self.loadingHeight + 6 : 0)
                + CGFloat(rows) * FilterChoicesPopover.rowHeight + 8 + Self.footHeight + 4)
    }

    /// Shows `rows`, the value `id` highlighted. When that value has left the list (a value chosen elsewhere, taken
    /// off), the one now in its place is, so the keyboard carries on from there.
    func show(_ rows: [FilterMenuRow], filtering: Bool, anyChosen: Bool, loading: Bool = false, keeping id: String?) {
        let previous = table.selectedRow
        hasFilter = filtering
        filter.isHidden = !filtering
        showsLoadingStatus = loading
        loadingLabel.isHidden = !loading

        var made: [Item] = rows.filter { $0.section == .offered }.map { .value($0) }
        let selected = rows.filter { $0.section == .selected }
        if !selected.isEmpty { made += [.heading("Selected")] + selected.map { .value($0) } }
        let missing = rows.filter { $0.section == .missing }
        if !missing.isEmpty { made += [.heading("Not in This Folder")] + missing.map { .value($0) } }
        items = made

        empty.stringValue =
            filter.stringValue.isEmpty
            ? "Nothing here has any \(title.stringValue.lowercased())" : "Nothing matches"
        empty.isHidden = loading || !rows.isEmpty
        clear.isEnabled = anyChosen
        table.reloadData()
        if let id, let index = items.firstIndex(where: { $0.row?.value.id == id }) {
            select(index)
        } else if id != nil, previous >= 0,
            let near = items.indices.first(where: { $0 >= previous && items[$0].row != nil })
                ?? items.indices.last(where: { items[$0].row != nil })
        {
            select(near)
        } else {
            table.deselectAll(nil)
        }
        needsLayout = true
    }

    func select(_ index: Int) {
        guard items.indices.contains(index), items[index].row != nil else { return }
        table.selectRowIndexes(IndexSet(integer: index), byExtendingSelection: false)
        table.scrollRowToVisible(index)
    }

    func selectFirst() {
        if let first = items.indices.first(where: { items[$0].row != nil }) { select(first) }
    }

    /// The value highlighted, which Return takes.
    var highlighted: FilterMenuRow? {
        items.indices.contains(table.selectedRow) ? items[table.selectedRow].row : nil
    }

    override func layout() {
        super.layout()
        let inset = Self.inset
        let width = bounds.width - 2 * inset
        var y = inset
        title.frame = NSRect(x: inset, y: y, width: width, height: Self.titleHeight)
        y += Self.titleHeight + 8
        if showsDateFieldPicker {
            dateFieldPicker.frame = NSRect(x: inset, y: y, width: width, height: Self.pickerHeight)
            y += Self.pickerHeight + 8
        }
        if hasFilter {
            filter.frame = NSRect(x: inset, y: y, width: width, height: Self.filterHeight)
            y += Self.filterHeight + 8
        }
        if showsLoadingStatus {
            loadingLabel.frame = NSRect(x: inset, y: y, width: width, height: Self.loadingHeight)
            y += Self.loadingHeight + 6
        }
        let listHeight = max(0, bounds.height - y - 8 - Self.footHeight - 4)
        scroll.frame = NSRect(x: inset - 4, y: y, width: width + 8, height: listHeight)
        table.tableColumns.first?.width = scroll.contentSize.width
        empty.frame = NSRect(x: inset, y: y + 4, width: width, height: 17)
        y += listHeight + 8
        let clearSize = clear.preferredSize
        clear.frame = NSRect(
            x: inset, y: y + (Self.footHeight - clearSize.height) / 2, width: clearSize.width,
            height: clearSize.height)
        hint.frame = NSRect(
            x: inset + clearSize.width + 8, y: y + 6, width: max(0, width - clearSize.width - 8),
            height: Self.footHeight - 8)
    }

    func numberOfRows(in tableView: NSTableView) -> Int { items.count }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell =
            tableView.makeView(withIdentifier: FilterChoiceCell.identifier, owner: nil) as? FilterChoiceCell
            ?? FilterChoiceCell()
        let tags = owner?.group == .tags
        switch items[row] {
        case .value(let value): cell.show(value, tags: tags, key: owner?.key(of: value.value))
        case .heading(let text): cell.showHeading(text, tags: tags)
        }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = TagChecklistRowView()
        // As in Tags…, a line between one's own tags and the seven colors, and before No Tags.
        if owner?.group == .tags, row > 0, let rank = items[row].row?.value.rank.first,
            let above = items[row - 1].row?.value.rank.first
        {
            view.lineAbove = rank != above
        }
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { items[row].row != nil }

    @objc private func clicked() {
        let row = table.clickedRow
        guard items.indices.contains(row), let value = items[row].row else { return }
        owner?.choose(value)
    }

    @objc private func clearPressed() { owner?.clearGroup() }

    @objc private func dateFieldPicked() {
        guard let raw = dateFieldPicker.selectedItem?.representedObject as? String,
            let field = DateFilterField(rawValue: raw)
        else { return }
        owner?.chooseDateField(field)
    }

    // MARK: The keyboard

    func controlTextDidChange(_ notification: Notification) { owner?.filterChanged() }

    func control(_ control: NSControl, textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        command(selector)
    }

    /// A short list has no field: the list itself has the keyboard, with the same keys.
    override var acceptsFirstResponder: Bool { !hasFilter }

    override func keyDown(with event: NSEvent) {
        interpretKeyEvents([event])
    }

    override func doCommand(by selector: Selector) {
        if !command(selector) { super.doCommand(by: selector) }
    }

    /// The keys of Tags…: ↓ and ↑ move the highlight, Return chooses or takes off the value highlighted (nothing
    /// with none), Esc empties the field, then closes.
    func command(_ selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.moveDown(_:)), #selector(NSResponder.moveUp(_:)):
            let down = selector == #selector(NSResponder.moveDown(_:))
            let selectable = items.map { $0.row != nil }
            if let next = ChecklistKeys.step(from: table.selectedRow, down: down, selectable: selectable) {
                select(next)
            }
            return true
        case #selector(NSResponder.insertNewline(_:)):
            if let row = highlighted { owner?.choose(row) }
            return true
        case #selector(NSResponder.cancelOperation(_:)):
            if filter.stringValue.isEmpty {
                owner?.closeByKey()
            } else {
                filter.stringValue = ""
                owner?.filterChanged()
            }
            return true
        default:
            return false
        }
    }
}

/// A value of a filter menu, as a tag of Tags… shows: ✓ when chosen, a tag's dot (a ring for one's own), its title,
/// its tag key, and how many items choosing it would leave.
final class FilterChoiceCell: NSTableCellView {
    static let identifier = NSUserInterfaceItemIdentifier("filterChoiceCell")
    private let mark = NSTextField(labelWithString: "")
    private let dot = TagDotView()
    private let name = NSTextField(labelWithString: "")
    private let count = NSTextField(labelWithString: "")
    /// The tag key's key, for a tag that has one.
    private let key = TagKeyLabel.make()
    /// Tags' rows leave room for a dot, so every name of the menu starts at one place.
    private var dotRoom = false

    init() {
        super.init(frame: .zero)
        identifier = Self.identifier
        mark.font = .systemFont(ofSize: 12, weight: .bold)
        mark.alignment = .center
        name.lineBreakMode = .byTruncatingTail
        count.font = .monospacedDigitSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .regular)
        count.textColor = .secondaryLabelColor
        count.alignment = .right
        for subview in [mark, dot, name, key, count] as [NSView] { addSubview(subview) }
        textField = name
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    func show(_ row: FilterMenuRow, tags: Bool, key shortcut: String? = nil) {
        key.stringValue = shortcut ?? ""
        mark.stringValue = row.isChosen ? "✓" : ""
        dotRoom = tags
        dot.isHidden = !tags || row.value.id == FilterValue.noTags.id
        dot.color = ListFilterBarView.tagColor(named: row.value.title)
        name.stringValue = row.value.title
        name.font = .systemFont(ofSize: NSFont.systemFontSize)
        name.textColor = row.countKnown && row.count == 0 && !row.isChosen ? .secondaryLabelColor : .labelColor
        count.stringValue = row.countKnown ? FormatLocale.count(row.count) : ""

        setAccessibilityIdentifier("filterChoices.row")
        setAccessibilityLabel(row.value.title)
        setAccessibilityValue(row.isChosen ? "Chosen" : "Not chosen")
        needsLayout = true
    }

    func showHeading(_ text: String, tags: Bool) {
        key.stringValue = ""
        mark.stringValue = ""
        dotRoom = tags
        dot.isHidden = true
        name.stringValue = text
        name.font = .systemFont(ofSize: NSFont.smallSystemFontSize, weight: .semibold)
        name.textColor = .secondaryLabelColor
        count.stringValue = ""
        setAccessibilityIdentifier("filterChoices.heading")
        setAccessibilityLabel(text)
        setAccessibilityValue(nil)
        needsLayout = true
    }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { dot.emphasized = backgroundStyle == .emphasized }
    }

    override func layout() {
        super.layout()
        let height = bounds.height
        let line: CGFloat = 17
        let y = (height - line) / 2
        mark.frame = NSRect(x: 4, y: y, width: 16, height: line)
        dot.frame = NSRect(x: 24, y: (height - 10) / 2, width: 10, height: 10)
        let countWidth = count.stringValue.isEmpty ? 0 : ceil(count.intrinsicContentSize.width) + 4
        // The count and the key, smaller, on the line of the name.
        let small = TagKeyLabel.y(of: count, height: line, onLineOf: name, nameY: y, nameHeight: line)
        count.frame = NSRect(x: bounds.width - 6 - countWidth, y: small, width: countWidth, height: line)
        key.frame = TagKeyLabel.frame(
            of: key, before: count.frame.minX, in: bounds, countRoom: 36, y: small, height: line)
        let nameX: CGFloat = dotRoom ? 40 : 24
        name.frame = NSRect(x: nameX, y: y, width: max(0, key.frame.minX - nameX - 6), height: line)
    }
}
