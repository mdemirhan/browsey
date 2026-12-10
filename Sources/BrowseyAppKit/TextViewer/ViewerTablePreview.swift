import AppKit
import BrowseyFoundation

/// A CSV or TSV file's Preview: its rows as a table, the first row as the columns' titles, as GitHub shows one. Each row
/// has its number in the file's data (the titles' row not counted) in a column of its own, in the theme's color of line
/// numbers; a column whose values are numbers is aligned right. A field's line breaks show as spaces, so each row is
/// one line. Copy copies the rows selected as tab-separated text, which a spreadsheet pastes as rows and columns.
@MainActor
final class ViewerTablePreview: NSView, NSTableViewDataSource, NSTableViewDelegate {
    var onEdit: () -> Void = {}
    var onMenu: (NSMenu?) -> NSMenu? = { $0 }

    let scrollView = NSScrollView()
    /// The columns' titles, over the scroll view.
    private(set) var titles: PreviewTitles!
    let tableView = PreviewTableView()
    private(set) var table: DelimitedText?
    private var theme = TextViewerTheme.light[0]
    private var textSize: Double = 13
    /// The columns aligned right: their values are numbers.
    private var numeric: Set<Int> = []
    /// The table's columns in view, whose cells are made: NSTableView makes a cell for every column of a row it shows,
    /// and a file of a hundred columns or more made thousands for each page scrolled. Nil until asked again.
    private var columnsInView: IndexSet?
    /// VoiceOver turned on or off: every column's cells are made, or only those in view.
    private var voiceOver: NSKeyValueObservation?

    struct Cell: Hashable, Sendable {
        /// The row among the rows under the titles, from 0, and the field.
        let row: Int
        let column: Int
    }

    private(set) lazy var find = PreviewListFind<Cell>(
        search: { [weak self] in
            guard let table = self?.table else { return nil }
            return { query, isCancelled in
                var found: [Cell] = []
                for (place, row) in table.rows.dropFirst().enumerated() {
                    if place % 4096 == 0, isCancelled() { return nil }
                    for (column, field) in row.enumerated() where PreviewListFind<Cell>.holds(field, query) {
                        found.append(Cell(row: place, column: column))
                    }
                }
                return found
            }
        },
        reveal: { [weak self] cell in self?.reveal(cell) },
        repaint: { [weak self] in self?.repaint() })

    override init(frame: NSRect) {
        super.init(frame: frame)
        tableView.dataSource = self
        tableView.delegate = self
        tableView.allowsMultipleSelection = true
        tableView.allowsColumnReordering = false
        tableView.allowsColumnResizing = true
        tableView.columnAutoresizingStyle = .noColumnAutoresizing
        tableView.style = .plain
        // The lines between the columns are drawn by the table and its rows (`PreviewTableView.drawColumnLines`):
        // the table's own grid placed a line for every column at each layout, most of what a wide file's scroll cost.
        tableView.gridStyleMask = []
        tableView.intercellSpacing = NSSize(width: 0, height: 0)
        tableView.setAccessibilityIdentifier("textViewer.tablePreview")
        tableView.onEdit = { [weak self] in self?.onEdit() }
        tableView.onMenu = { [weak self] in self?.menu() }
        tableView.onCopy = { [weak self] in self?.copySelection() ?? false }
        scrollView.documentView = tableView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        addSubview(scrollView)
        titles = PreviewTitles(table: tableView, scrollView: scrollView)
        addSubview(titles)
        // The columns in view change as the table scrolls sideways, the room changes or a column is sized.
        let center = NotificationCenter.default
        scrollView.contentView.postsBoundsChangedNotifications = true
        scrollView.contentView.postsFrameChangedNotifications = true
        for name in [NSView.boundsDidChangeNotification, NSView.frameDidChangeNotification] {
            center.addObserver(
                self, selector: #selector(columnsInViewMayHaveChanged), name: name, object: scrollView.contentView)
        }
        center.addObserver(
            self, selector: #selector(columnsInViewMayHaveChanged), name: NSTableView.columnDidResizeNotification,
            object: tableView)
        voiceOver = NSWorkspace.shared.observe(\.isVoiceOverEnabled) { [weak self] _, _ in
            Task { @MainActor in self?.voiceOverChanged() }
        }
    }

    /// The rows shown make their cells again, for every column with VoiceOver on (`isInView`).
    private func voiceOverChanged() {
        guard table != nil else { return }
        columnsInView = nil
        tableView.reloadData()
    }

    /// The columns in view now; the rows made so far get the cells of those that came into view.
    @objc private func columnsInViewMayHaveChanged() {
        guard let before = columnsInView else { return }
        let now = tableView.columnIndexes(in: tableView.visibleRect)
        columnsInView = now
        let came = now.subtracting(before)
        guard !came.isEmpty else { return }
        var rows = IndexSet()
        tableView.enumerateAvailableRowViews { _, row in rows.insert(row) }
        if !rows.isEmpty { tableView.reloadData(forRowIndexes: rows, columnIndexes: came) }
    }

    /// Whether the table's column `index` is in view, worked out once for the cells of a pass.
    private func isInView(column index: Int) -> Bool {
        // With VoiceOver on, every column has its cells, so none is out of its reach.
        if NSWorkspace.shared.isVoiceOverEnabled { return true }
        if columnsInView == nil { columnsInView = tableView.columnIndexes(in: tableView.visibleRect) }
        return columnsInView?.contains(index) ?? true
    }

    override func layout() {
        super.layout()
        titles.place(in: self, over: scrollView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Shows `table`; `keepingPlace`: the same file again (an edit), whose place stays.
    func show(_ table: DelimitedText, keepingPlace: Bool) {
        let place = scrollView.contentView.bounds.origin
        self.table = table
        numeric = Self.numericColumns(of: table)
        makeColumns()
        tableView.reloadData()
        if keepingPlace {
            scrollView.contentView.scroll(to: place)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else {
            PreviewListKeys.toEnd(tableView, top: true)
            tableView.deselectAll(nil)
        }
        find.contentChanged()
    }

    func clear() {
        find.stopFinding()
        table = nil
        tableView.reloadData()
    }

    func applyLook(theme: TextViewerTheme, textSize: Double) {
        let changedSize = textSize != self.textSize
        self.theme = theme
        self.textSize = textSize
        let background = NSColor(theme.background)
        tableView.backgroundColor = background
        scrollView.backgroundColor = background
        titles.header.background = background
        titles.height = ceil(textSize * 1.4) + 10
        needsLayout = true
        tableView.gridColor =
            NSColor(theme.currentLine).blended(withFraction: 0.5, of: NSColor(theme.gutterText))
            ?? .gridColor
        titles.header.lines = tableView.gridColor
        scrollView.appearance = NSAppearance(named: theme.appearance == .dark ? .darkAqua : .aqua)
        tableView.rowHeight = ceil(rowFont.ascender - rowFont.descender + rowFont.leading) + 6
        if changedSize, table != nil { makeColumns() }
        tableView.reloadData()
    }

    private var rowFont: NSFont { ThemeFonts.sans(textSize) }
    private var numberFont: NSFont { ThemeFonts.mono(max(9, textSize - 2)) }

    /// A column for the rows' numbers, then one for each field, as wide as what its first rows hold, within limits.
    private func makeColumns() {
        // The columns in view are asked again once the columns are made: taking them out moves the table's place,
        // whose notice would otherwise keep the columns in view of none, or ask for the rows of the text before.
        columnsInView = nil
        defer { columnsInView = nil }
        // Each column added lays the table out and tells whoever watches its frame, at a cost that grows with every
        // watcher in the app: a minute for a thousand columns in a process full of views. Told once at the end, as turning it on again does
        // when the frame has changed meanwhile.
        tableView.postsFrameChangedNotifications = false
        defer { tableView.postsFrameChangedNotifications = true }
        for column in tableView.tableColumns { tableView.removeTableColumn(column) }
        guard let table else { return }
        let count = table.rows.count
        let numbers = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("number"))
        numbers.title = ""
        numbers.width = Self.width(of: String(max(1, count - 1)), font: numberFont) + 16
        numbers.resizingMask = []
        tableView.addTableColumn(numbers)
        let titles = table.rows.first ?? []
        let sample = table.rows.prefix(201)
        for index in 0..<table.columnCount {
            let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier(String(index)))
            let title = index < titles.count ? Self.oneLine(titles[index]) : ""
            column.title = title
            column.headerCell.font = ThemeFonts.sans(max(9, textSize - 1), .semibold)
            column.headerCell.alignment = numeric.contains(index) ? .right : .left
            var widest = Self.width(of: title, font: ThemeFonts.sans(max(9, textSize - 1), .semibold))
            let fields = sample.dropFirst().lazy.compactMap { index < $0.count ? $0[index] : nil }
            for field in Self.longest(fields, count: Self.fieldsMeasured) where widest + 16 < Self.widestColumn {
                widest = max(widest, Self.width(of: Self.oneLine(field), font: rowFont))
            }
            column.width = min(max(widest + 16, 44), Self.widestColumn)
            column.minWidth = 24
            column.maxWidth = 4000
            tableView.addTableColumn(column)
        }
    }

    /// A column's width at first, at most.
    private static let widestColumn: CGFloat = 360
    /// How many of a column's first fields are measured: the longest. Measuring text is what costs, seconds for the
    /// first rows of a thousand columns, and a longer field is the wider one unless its letters are much narrower
    /// (`iiii` and `WW`), which the few next longest allow for.
    static let fieldsMeasured = 4

    /// The `count` longest of `fields` by their bytes, longest first: a count that costs nothing, and that an accent
    /// or a wide letter of Chinese or Japanese counts more of.
    static func longest(_ fields: some Sequence<String>, count: Int) -> [String] {
        var kept: [(field: String, length: Int)] = []
        for field in fields {
            let length = field.utf8.count
            guard kept.count < count || length > kept[kept.count - 1].length else { continue }
            let at = kept.firstIndex { $0.length < length } ?? kept.count
            kept.insert((field, length), at: at)
            if kept.count > count { kept.removeLast() }
        }
        return kept.map(\.field)
    }

    private static func width(of text: String, font: NSFont) -> CGFloat {
        ceil((String(text.prefix(200)) as NSString).size(withAttributes: [.font: font]).width)
    }

    /// A field as one line: its line breaks as spaces.
    static func oneLine(_ field: String) -> String {
        guard field.contains(where: \.isNewline) else { return field }
        return field.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    /// The columns whose values in the first rows under the titles are numbers, where most of them have one.
    static func numericColumns(of table: DelimitedText) -> Set<Int> {
        let sample = table.rows.dropFirst().prefix(200)
        var numeric: Set<Int> = []
        for index in 0..<table.columnCount {
            var numbers = 0
            var values = 0
            for row in sample where index < row.count {
                guard let isNumber = number(row[index]) else { continue }
                values += 1
                if isNumber { numbers += 1 }
                // More than a tenth of the sample not numbers: the column can't be one of numbers, however the rest go.
                if (values - numbers) * 10 > sample.count { break }
            }
            if values > 0, numbers * 10 >= values * 9 { numeric.insert(index) }
        }
        return numeric
    }

    /// Whether `field` is a number (`isNumber`), past the spaces around it; nil where it holds nothing else. A field of
    /// ASCII alone, as most of a table's are, is read by its bytes: trimmed and cleaned as text, a thousand columns'
    /// first 200 rows took a third of a second.
    static func number(_ field: String) -> Bool? {
        let utf8 = field.utf8
        guard utf8.allSatisfy({ $0 < 0x80 }) else {
            let trimmed = field.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : isNumber(trimmed)
        }
        func isSpace(_ byte: UInt8) -> Bool { byte == UInt8(ascii: " ") || byte == UInt8(ascii: "\t") }
        var start = utf8.startIndex
        var end = utf8.endIndex
        while start < end, isSpace(utf8[start]) { start = utf8.index(after: start) }
        while start < end, isSpace(utf8[utf8.index(before: end)]) { end = utf8.index(before: end) }
        guard start < end else { return nil }
        if utf8[start] == UInt8(ascii: "$") { start = utf8.index(after: start) }
        if start < end, utf8[utf8.index(before: end)] == UInt8(ascii: "%") { end = utf8.index(before: end) }
        let cleaned = utf8[start..<end].filter { $0 != UInt8(ascii: ",") && $0 != UInt8(ascii: "_") }
        return !cleaned.isEmpty && Double(String(decoding: cleaned, as: UTF8.self)) != nil
    }

    /// A number as a table writes one: a sign, digits with a point or a comma between groups, a percent, a currency.
    static func isNumber(_ field: String) -> Bool {
        var body = Substring(field)
        for mark in ["$", "€", "£", "¥"] where body.hasPrefix(mark) { body = body.dropFirst() }
        if body.hasSuffix("%") { body = body.dropLast() }
        let cleaned = body.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: "_", with: "")
        return !cleaned.isEmpty && Double(cleaned) != nil
    }

    // MARK: Rows

    func numberOfRows(in tableView: NSTableView) -> Int { max(0, (table?.rows.count ?? 0) - 1) }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard let table, let tableColumn else { return nil }
        let id = tableColumn.identifier
        if id.rawValue == "number" {
            let cell = cell(Self.numberCell)
            cell.set(String(row + 1), font: numberFont, color: NSColor(theme.gutterText), alignment: .right, mark: nil)
            return cell
        }
        let column = Int(id.rawValue) ?? 0
        // The rows' numbers are the table's first column, the fields' after it, in their order.
        guard isInView(column: column + 1), row + 1 < table.rows.count else { return nil }
        let cell = cell(Self.fieldCell)
        let fields = table.rows[row + 1]
        let text = column < fields.count ? Self.oneLine(fields[column]) : ""
        let place = Cell(row: row, column: column)
        let mark: NSColor? =
            find.shown == place ? FindColors.shown : find.marked.contains(place) ? FindColors.all : nil
        cell.set(
            text, font: rowFont, color: NSColor(theme.text), alignment: numeric.contains(column) ? .right : .left,
            mark: mark)
        return cell
    }

    /// The cells kept to be used again, the fields' all of one kind whatever their column.
    private static let numberCell = NSUserInterfaceItemIdentifier("number")
    private static let fieldCell = NSUserInterfaceItemIdentifier("field")

    private func cell(_ kind: NSUserInterfaceItemIdentifier) -> PreviewCell {
        tableView.makeView(withIdentifier: kind, owner: nil) as? PreviewCell ?? PreviewCell(identifier: kind)
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = PreviewRowView()
        view.stripe = row % 2 == 1 ? NSColor(theme.currentLine) : nil
        return view
    }

    // MARK: Find, Copy, pages

    private func reveal(_ cell: Cell) {
        guard cell.row < tableView.numberOfRows else { return }
        tableView.selectRowIndexes(IndexSet(integer: cell.row), byExtendingSelection: false)
        tableView.scrollRowToVisible(cell.row)
        let index = tableView.column(withIdentifier: NSUserInterfaceItemIdentifier(String(cell.column)))
        if index >= 0 { tableView.scrollColumnToVisible(index) }
    }

    /// The rows in view drawn again with their marks, in the columns in view only: the others have no cells, and are
    /// made with their marks as they come into view (`columnsInViewMayHaveChanged`). With VoiceOver on, every column
    /// has its cells (`isInView`), so all are drawn again.
    private func repaint() {
        let rows = tableView.rows(in: tableView.visibleRect)
        guard rows.length > 0 else { return }
        let columns =
            NSWorkspace.shared.isVoiceOverEnabled
            ? IndexSet(integersIn: 0..<tableView.numberOfColumns) : tableView.columnIndexes(in: tableView.visibleRect)
        tableView.reloadData(
            forRowIndexes: IndexSet(integersIn: rows.location..<NSMaxRange(rows)), columnIndexes: columns)
    }

    /// The rows selected, as tab-separated text, on the clipboard; false with none.
    private func copySelection() -> Bool {
        guard let table, !tableView.selectedRowIndexes.isEmpty else { return false }
        let lines = tableView.selectedRowIndexes.map { index in
            table.rows[index + 1].map { $0.replacingOccurrences(of: "\t", with: " ") }.map(Self.oneLine)
                .joined(separator: "\t")
        }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(lines.joined(separator: "\n"), forType: .string)
        return true
    }

    /// Copy, where rows are selected, over the file's items.
    /// Copy Selected Rows where rows are selected, sent to the table itself whatever has the keyboard (the find bar's field
    /// would copy its own text), over the file's items.
    private func menu() -> NSMenu? {
        onMenu(tableView.selectedRowIndexes.isEmpty ? nil : SelectionMenu.copy(SelectionMenu.copyRows, for: tableView))
    }

    /// The app's page and half-page keys: the row selected moves, or with none the rows (`PreviewListKeys.movePage`).
    func page(_ pages: CGFloat) {
        PreviewListKeys.movePage(tableView, by: pages)
    }

    /// Whether there is anything to select.
    var hasRows: Bool { tableView.numberOfRows > 0 }
}

/// The table and the tree of a Preview: Return is Edit, Space and ⇧Space a page, as in text being read; Home and End
/// the first and the last row, and the app's page keys a page or half of one, moving a row selected as in the file
/// list; Copy copies what is selected.
@MainActor
enum PreviewListKeys {
    static func handle(_ event: NSEvent, in table: NSTableView, onEdit: () -> Void) -> Bool {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers.flatMap(\.unicodeScalars.first).map { Int($0.value) } ?? 0
        switch (key, flags) {
        case (0x0D, []), (0x03, []): onEdit()
        case (0x20, []): page(table, by: 1)
        case (0x20, [.shift]): page(table, by: -1)
        case (NSHomeFunctionKey, []): moveToEnd(table, top: true)
        case (NSEndFunctionKey, []): moveToEnd(table, top: false)
        default: return false
        }
        return true
    }

    /// The rows a page or part of one further or back, as much of the last page as was in view staying in view.
    static func page(_ table: NSTableView, by pages: CGFloat) {
        let visible = table.visibleRect
        let height = visible.height * 0.9 * pages
        table.scrollToVisible(visible.offsetBy(dx: 0, dy: height))
    }

    /// The app's page and half-page keys: a row selected moves as far, alone, as in the file list, the view still
    /// where it lands in view, else scrolled as far as it moved, so it keeps its place on screen; at the first or the
    /// last row it stays. With none selected only the rows move, as text being read.
    static func movePage(_ table: NSTableView, by pages: CGFloat) {
        let lead = table.selectedRow
        guard lead >= 0, pages != 0 else {
            page(table, by: pages)
            return
        }
        let lines = SelectionNavigation.pageStepLineCount(
            viewportSize: table.visibleRect.height, lineExtent: table.rowHeight + table.intercellSpacing.height,
            size: abs(pages) < 1 ? .half : .full)
        let step = lines * max(1, Int(abs(pages)))
        select(max(0, min(table.numberOfRows - 1, lead + (pages > 0 ? step : -step))), in: table, from: lead)
    }

    /// Home and End: a row selected goes to the first or the last, alone, as in the file list; with none selected
    /// only the rows move.
    static func moveToEnd(_ table: NSTableView, top: Bool) {
        let selects = table.selectedRow >= 0
        toEnd(table, top: top)
        guard selects, table.numberOfRows > 0 else { return }
        table.selectRowIndexes(IndexSet(integer: top ? 0 : table.numberOfRows - 1), byExtendingSelection: false)
    }

    /// `row` alone selected; the view still where it is wholly in view, else scrolled as far as the selection moved
    /// from `lead`, and as far again as it takes where `lead` was out of view.
    private static func select(_ row: Int, in table: NSTableView, from lead: Int) {
        let target = table.rect(ofRow: row)
        let visible = table.visibleRect
        if target.minY < visible.minY || target.maxY > visible.maxY {
            table.scrollToVisible(visible.offsetBy(dx: 0, dy: target.minY - table.rect(ofRow: lead).minY))
            table.scrollRowToVisible(row)
        }
        table.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
    }

    /// The first row at the top, or the last at the bottom, under the columns' titles.
    static func toEnd(_ table: NSTableView, top: Bool) {
        guard table.numberOfRows > 0 else { return }
        table.scrollRowToVisible(top ? 0 : table.numberOfRows - 1)
        if top, let clip = table.enclosingScrollView?.contentView, clip.bounds.origin.x != 0 {
            table.scrollToVisible(NSRect(x: 0, y: table.visibleRect.minY, width: 1, height: 1))
        }
    }
}

final class PreviewTableView: NSTableView {
    var onEdit: () -> Void = {}
    var onMenu: () -> NSMenu? = { nil }
    var onCopy: () -> Bool = { false }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers.flatMap(\.unicodeScalars.first).map { Int($0.value) } ?? 0
        // ⌥→ and ⌥←: a column sideways, as they open and close a tree's items; → and ← are the viewer's files.
        if flags == .option, key == NSRightArrowFunctionKey || key == NSLeftArrowFunctionKey {
            scrollColumn(forward: key == NSRightArrowFunctionKey)
            return
        }
        if PreviewListKeys.handle(event, in: self, onEdit: onEdit) { return }
        super.keyDown(with: event)
    }

    /// Draws a line at the right of each column in `area` (in the table), into `view` (the table or a row), in the grid's
    /// color; only the columns drawn, however many the table has.
    func drawColumnLines(in area: NSRect, into view: NSView) {
        guard gridStyleMask.isEmpty, tableColumns.count > 0 else { return }
        gridColor.setFill()
        let scale = view.window?.backingScaleFactor ?? 2
        for column in columnIndexes(in: area) {
            let edge = rect(ofColumn: column).maxX
            let line = NSRect(x: edge - 1 / scale, y: area.minY, width: 1 / scale, height: area.height)
            view.convert(line, from: self).fill()
        }
    }

    override func drawBackground(inClipRect clipRect: NSRect) {
        super.drawBackground(inClipRect: clipRect)
        drawColumnLines(in: clipRect, into: self)
    }

    /// The next column brought to the left edge, or the one before; the first and the last stop it.
    func scrollColumn(forward: Bool) {
        guard let clip = enclosingScrollView?.contentView else { return }
        let left = clip.bounds.minX
        let edges = (0..<numberOfColumns).map { rect(ofColumn: $0).minX }
        let target =
            forward
            ? edges.first { $0 > left + 0.5 } ?? left
            : edges.last { $0 < left - 0.5 } ?? 0
        let wanted = NSRect(origin: NSPoint(x: target, y: clip.bounds.minY), size: clip.bounds.size)
        clip.scroll(to: clip.constrainBoundsRect(wanted).origin)
        enclosingScrollView?.reflectScrolledClipView(clip)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let row = self.row(at: convert(event.locationInWindow, from: nil))
        if row >= 0, !selectedRowIndexes.contains(row) {
            selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        }
        return onMenu()
    }

    @objc func copy(_ sender: Any?) {
        if !onCopy() { NSSound.beep() }
    }

    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        if item.action == #selector(copy(_:)) { return !selectedRowIndexes.isEmpty }
        return super.validateUserInterfaceItem(item)
    }
}

/// A row of the table or the tree, every other one on the theme's color of the caret's line, as a striped table is.
/// The columns' titles of the table and the tree, on the theme's background with the grid's lines between them and
/// under them: the system's own header paints a background of its own over any.
final class PreviewHeaderView: NSTableHeaderView {
    var background: NSColor = .textBackgroundColor {
        didSet { needsDisplay = true }
    }
    var lines: NSColor = .gridColor {
        didSet { needsDisplay = true }
    }

    override var isOpaque: Bool { true }

    override func draw(_ dirtyRect: NSRect) {
        background.setFill()
        dirtyRect.fill()
        guard let table = tableView else { return }
        let scale = window?.backingScaleFactor ?? 2
        lines.setFill()
        for (index, column) in table.tableColumns.enumerated() {
            let rect = headerRect(ofColumn: index)
            guard rect.intersects(dirtyRect) else { continue }
            drawTitle(of: column, in: rect)
            NSRect(x: rect.maxX - 1 / scale, y: rect.minY + 4, width: 1 / scale, height: rect.height - 8).fill()
        }
        NSRect(x: dirtyRect.minX, y: bounds.maxY - 1 / scale, width: dirtyRect.width, height: 1 / scale).fill()
    }

    /// A column's title, in the middle of its height, aligned as its column and cut short with an ellipsis.
    private func drawTitle(of column: NSTableColumn, in rect: NSRect) {
        let cell = column.headerCell
        let font = cell.font ?? .systemFont(ofSize: NSFont.systemFontSize)
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = cell.alignment
        paragraph.lineBreakMode = .byTruncatingTail
        let height = ceil(font.ascender - font.descender + font.leading)
        (cell.stringValue as NSString).draw(
            with: NSRect(x: rect.minX + 6, y: rect.midY - height / 2, width: rect.width - 12, height: height),
            options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine],
            attributes: [.font: font, .foregroundColor: NSColor.headerTextColor, .paragraphStyle: paragraph])
    }
}

/// The columns' titles over a Preview's table or tree, apart from its scroll view, as the List's are: rows scrolled up
/// go under the bar's edge, not under the titles, which the system draws see-through with the rows fading below them.
/// They follow the table sideways, and dragging between two resizes a column.
final class PreviewTitles: NSView {
    let header = PreviewHeaderView()
    private let clip = NSClipView()
    private weak var scrollView: NSScrollView?
    /// As tall as the titles' font needs.
    var height: CGFloat = 28

    init(table: NSTableView, scrollView: NSScrollView) {
        super.init(frame: .zero)
        table.headerView = nil
        header.tableView = table
        clip.drawsBackground = false
        clip.documentView = header
        addSubview(clip)
        self.scrollView = scrollView
        let center = NotificationCenter.default
        scrollView.contentView.postsBoundsChangedNotifications = true
        center.addObserver(
            self, selector: #selector(follow), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)
        table.postsFrameChangedNotifications = true
        center.addObserver(self, selector: #selector(follow), name: NSView.frameDidChangeNotification, object: table)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override func layout() {
        super.layout()
        clip.frame = bounds
        follow()
    }

    /// The titles as wide as the table, moved sideways as it is.
    @objc private func follow() {
        guard let table = header.tableView, let scrollView else { return }
        header.frame = NSRect(x: 0, y: 0, width: max(table.frame.width, bounds.width), height: bounds.height)
        clip.scroll(to: NSPoint(x: scrollView.contentView.bounds.origin.x, y: 0))
        header.needsDisplay = true
    }

    /// The titles at the top of `container` (not flipped), and `scrollView` under them.
    func place(in container: NSView, over scrollView: NSScrollView) {
        let bounds = container.bounds
        frame = NSRect(x: 0, y: bounds.height - height, width: bounds.width, height: height)
        scrollView.frame = NSRect(x: 0, y: 0, width: bounds.width, height: max(0, bounds.height - height))
    }
}

final class PreviewRowView: NSTableRowView {
    var stripe: NSColor?

    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        if let stripe {
            stripe.setFill()
            bounds.fill()
        }
        // The lines between the columns over the stripe, as under the rows (`PreviewTableView`).
        if let table = superview as? PreviewTableView {
            table.drawColumnLines(in: convert(dirtyRect, to: table), into: self)
        }
    }
}

/// A cell of the table or the tree: one line of text, cut short with an ellipsis, on the find's mark where it matches.
/// It draws its text itself, with no text field and no constraints: each page of new rows laid its cells' constraints
/// out anew, most of what scrolling a table cost. On a row selected where the table has the keyboard, on the accent,
/// its text is drawn in the color the system gives text there, a cell find marked keeping its own on its mark.
final class PreviewCell: NSTableCellView {
    private(set) var text = NSAttributedString()
    private(set) var mark: NSColor?
    private var alignment: NSTextAlignment = .left
    /// The space at each side of the text.
    static let inset: CGFloat = 6

    init(identifier: NSUserInterfaceItemIdentifier) {
        super.init(frame: .zero)
        self.identifier = identifier
        setAccessibilityElement(true)
        setAccessibilityRole(.staticText)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override var isFlipped: Bool { true }

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet { if backgroundStyle != oldValue { needsDisplay = true } }
    }

    func set(_ text: String, font: NSFont, color: NSColor, alignment: NSTextAlignment, mark: NSColor?) {
        set(
            NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: color]), alignment: alignment,
            mark: mark)
    }

    func set(_ text: NSAttributedString, alignment: NSTextAlignment, mark: NSColor?) {
        self.text = text
        self.alignment = alignment
        self.mark = mark
        toolTip = text.length > 40 ? String(text.string.prefix(2000)) : nil
        setAccessibilityValue(text.string)
        needsDisplay = true
    }

    /// The text as it is drawn: in the color for text on the accent while its row is selected there, unless find
    /// marked it; cut short with an ellipsis, aligned as its column is.
    var shownText: NSAttributedString {
        let shown = NSMutableAttributedString(attributedString: text)
        let whole = NSRange(location: 0, length: shown.length)
        if backgroundStyle == .emphasized, mark == nil {
            shown.addAttribute(.foregroundColor, value: NSColor.alternateSelectedControlTextColor, range: whole)
        }
        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = alignment
        paragraph.lineBreakMode = .byTruncatingTail
        shown.addAttribute(.paragraphStyle, value: paragraph, range: whole)
        return shown
    }

    /// The line the text is drawn on, its height the font's, in the middle of the cell.
    var lineRect: NSRect {
        let font = text.length > 0 ? text.attribute(.font, at: 0, effectiveRange: nil) as? NSFont : nil
        let height = font.map { ceil($0.ascender - $0.descender + $0.leading) } ?? 0
        return NSRect(
            x: Self.inset, y: ((bounds.height - height) / 2).rounded(.down),
            width: max(0, bounds.width - Self.inset * 2),
            height: height)
    }

    override func draw(_ dirtyRect: NSRect) {
        let line = lineRect
        guard line.width > 0, line.height > 0 else { return }
        if let mark {
            mark.setFill()
            line.fill(using: .sourceOver)
        }
        shownText.draw(with: line, options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine])
    }
}
