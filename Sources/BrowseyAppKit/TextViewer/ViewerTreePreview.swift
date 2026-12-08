import AppKit
import BrowseyFoundation

/// A JSON file's Preview: its values as a tree whose objects and arrays open and close, each with its name or its place
/// beside it, in the theme's colors of the source. An object or an array says how many items it holds; a string is
/// shown as JSON writes it, in quotes, its line breaks as `\n`. A file of up to a thousand values opens whole; a larger
/// one with the items at its top open and what they hold closed. ⌥→ opens the items selected and ⌥← closes them (← and
/// → are the viewer's, to the next and the previous file), as does a double-click. Copy copies one value selected as
/// JSON, a string as its text, and several as JSON with their names.
@MainActor
final class ViewerTreePreview: NSView, NSOutlineViewDataSource, NSOutlineViewDelegate {
    var onEdit: () -> Void = {}
    var onMenu: (NSMenu?) -> NSMenu? = { $0 }

    let scrollView = NSScrollView()
    /// The columns' titles, over the scroll view.
    private(set) var titles: PreviewTitles!
    let outlineView = PreviewOutlineView()
    private(set) var root: JSONTreeNode?
    private var theme = TextViewerTheme.light[0]
    private var textSize: Double = 13
    /// The rows at the top: the whole's items, or the whole where it holds nothing or is a single value.
    private var topItems: [JSONTreeNode] = []

    /// How many values a file may hold to open whole; past it, the items at the top open, where there are this few.
    static let openWholeLimit = 1000
    static let openFirstLevelLimit = 50

    /// A value found: its places from the whole down, and whether its name or its value holds what was looked for.
    struct Found: Hashable, Sendable {
        let path: [Int]
        let inName: Bool
    }

    private(set) lazy var find = PreviewListFind<Found>(
        search: { [weak self] in
            guard let root = self?.root else { return nil }
            return { query, isCancelled in
                // Down the tree by a list of its own, in the order the text has it: a search runs on a thread with
                // a small stack.
                var found: [Found] = []
                var visited = 0
                var waiting: [(node: JSONTreeNode, path: [Int])] = [(root, [])]
                while let (node, path) = waiting.popLast() {
                    visited += 1
                    if visited % 4096 == 0, isCancelled() { return nil }
                    if !path.isEmpty, let name = Self.nameText(of: node), PreviewListFind<Found>.holds(name, query) {
                        found.append(Found(path: path, inName: true))
                    }
                    if let value = Self.scalarText(of: node), PreviewListFind<Found>.holds(value, query) {
                        found.append(Found(path: path, inName: false))
                    }
                    for (place, child) in node.children.enumerated().reversed() {
                        waiting.append((child, path + [place]))
                    }
                }
                return found
            }
        },
        reveal: { [weak self] found in self?.reveal(found) },
        repaint: { [weak self] in self?.repaint() })

    override init(frame: NSRect) {
        super.init(frame: frame)
        outlineView.dataSource = self
        outlineView.delegate = self
        outlineView.allowsMultipleSelection = true
        outlineView.allowsColumnReordering = false
        outlineView.columnAutoresizingStyle = .lastColumnOnlyAutoresizingStyle
        outlineView.style = .plain
        outlineView.intercellSpacing = NSSize(width: 0, height: 0)
        outlineView.indentationPerLevel = 14
        outlineView.autoresizesOutlineColumn = false
        outlineView.setAccessibilityIdentifier("textViewer.treePreview")
        let name = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("name"))
        name.title = "Name"
        name.width = 240
        name.minWidth = 60
        let value = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("value"))
        value.title = "Value"
        value.width = 400
        value.minWidth = 60
        outlineView.addTableColumn(name)
        outlineView.addTableColumn(value)
        outlineView.outlineTableColumn = name
        outlineView.target = self
        outlineView.doubleAction = #selector(toggleClicked)
        outlineView.onEdit = { [weak self] in self?.onEdit() }
        outlineView.onMenu = { [weak self] in self?.menu() }
        outlineView.onCopy = { [weak self] in self?.copySelection() ?? false }
        scrollView.documentView = outlineView
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        addSubview(scrollView)
        titles = PreviewTitles(table: outlineView, scrollView: scrollView)
        addSubview(titles)
    }

    override func layout() {
        super.layout()
        titles.place(in: self, over: scrollView)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    /// Shows `root`; `keepingPlace`: the same file again (an edit), whose open items stay open, by their places, and
    /// whose place stays.
    func show(_ root: JSONTreeNode, keepingPlace: Bool) {
        let place = scrollView.contentView.bounds.origin
        let open = keepingPlace ? openPaths() : []
        // The marks named the nodes of the tree before.
        markedNames = []
        markedValues = []
        shownMark = nil
        self.root = root
        topItems = root.isContainer && !root.children.isEmpty ? root.children : [root]
        outlineView.reloadData()
        if keepingPlace {
            for path in open.sorted(by: { $0.count < $1.count }) {
                if let node = node(at: path) { outlineView.expandItem(node) }
            }
            scrollView.contentView.scroll(to: place)
            scrollView.reflectScrolledClipView(scrollView.contentView)
        } else {
            if root.count <= Self.openWholeLimit {
                outlineView.expandItem(nil, expandChildren: true)
            } else if topItems.count <= Self.openFirstLevelLimit {
                // The first level open, what it holds closed.
                for item in topItems where outlineView.isExpandable(item) { outlineView.expandItem(item) }
            }
            PreviewListKeys.toEnd(outlineView, top: true)
            outlineView.deselectAll(nil)
        }
        find.contentChanged()
    }

    func clear() {
        find.stopFinding()
        root = nil
        topItems = []
        outlineView.reloadData()
    }

    func applyLook(theme: TextViewerTheme, textSize: Double) {
        self.theme = theme
        self.textSize = textSize
        let background = NSColor(theme.background)
        outlineView.backgroundColor = background
        scrollView.backgroundColor = background
        titles.header.background = background
        titles.header.lines =
            NSColor(theme.currentLine).blended(withFraction: 0.5, of: NSColor(theme.gutterText))
            ?? .gridColor
        titles.height = ceil(textSize * 1.4) + 10
        needsLayout = true
        scrollView.appearance = NSAppearance(named: theme.appearance == .dark ? .darkAqua : .aqua)
        let font = ThemeFonts.mono(textSize)
        outlineView.rowHeight = ceil(font.ascender - font.descender + font.leading) + 6
        for column in outlineView.tableColumns {
            column.headerCell.font = ThemeFonts.sans(max(9, textSize - 1), .semibold)
        }
        outlineView.reloadData()
    }

    // MARK: Items

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        guard let node = item as? JSONTreeNode else { return topItems.count }
        return node.children.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        guard let node = item as? JSONTreeNode else { return topItems[index] }
        return node.children[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        guard let node = item as? JSONTreeNode else { return false }
        return !node.children.isEmpty && node !== rootShownAsRow
    }

    /// The whole, where it is a row of its own: a single value, or an object or array holding nothing.
    private var rootShownAsRow: JSONTreeNode? { topItems.first === root ? root : nil }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? JSONTreeNode, let tableColumn else { return nil }
        let id = tableColumn.identifier
        let cell =
            outlineView.makeView(withIdentifier: id, owner: nil) as? PreviewCell ?? PreviewCell(identifier: id)
        let font = ThemeFonts.mono(textSize)
        let isName = id.rawValue == "name"
        let text: String
        let color: NSColor
        if isName {
            if let name = node.name {
                text = name
                color = NSColor(theme.color(for: .property))
            } else {
                text = node.index.map(String.init) ?? ""
                color = NSColor(theme.gutterText)
            }
        } else {
            switch node.value {
            case .object, .array:
                let open = node.value == .object ? "{" : "["
                let close = node.value == .object ? "}" : "]"
                let count = node.children.count
                text = "\(open) \(count) \(count == 1 ? "item" : "items") \(close)"
                color = NSColor(theme.gutterText)
            case .string:
                text = Self.scalarText(of: node).map { JSONOutline.quoted(String($0.prefix(4000))) } ?? ""
                color = NSColor(theme.color(for: .string))
            case .number(let number):
                text = number
                color = NSColor(theme.color(for: .number))
            case .bool, .null:
                text = Self.scalarText(of: node) ?? ""
                color = NSColor(theme.color(for: .literal))
            }
        }
        cell.set(text, font: font, color: color, alignment: .left, mark: mark(of: node, inName: isName))
        return cell
    }

    func outlineView(_ outlineView: NSOutlineView, rowViewForItem item: Any) -> NSTableRowView? {
        let view = PreviewRowView()
        let row = outlineView.row(forItem: item)
        view.stripe = row >= 0 && row % 2 == 1 ? NSColor(theme.currentLine) : nil
        return view
    }

    func outlineViewItemDidExpand(_ notification: Notification) { restripe() }
    func outlineViewItemDidCollapse(_ notification: Notification) { restripe() }

    /// The rows' stripes, after rows came or went above them.
    private func restripe() {
        outlineView.enumerateAvailableRowViews { view, row in
            (view as? PreviewRowView)?.stripe = row % 2 == 1 ? NSColor(theme.currentLine) : nil
            view.needsDisplay = true
        }
    }

    /// A node's name as find looks in it: its name in an object.
    nonisolated static func nameText(of node: JSONTreeNode) -> String? { node.name }

    /// A value as find looks in it and Copy copies it: a string's text, a number as written, true, false or null; nil
    /// for an object or an array.
    nonisolated static func scalarText(of node: JSONTreeNode) -> String? {
        switch node.value {
        case .string(let string): string
        case .number(let number): number
        case .bool(let value): value ? "true" : "false"
        case .null: "null"
        case .object, .array: nil
        }
    }

    // MARK: Opening and closing

    @objc private func toggleClicked() {
        let row = outlineView.clickedRow
        guard row >= 0, let node = outlineView.item(atRow: row) as? JSONTreeNode,
            outlineView.isExpandable(node)
        else { return }
        if outlineView.isItemExpanded(node) {
            outlineView.collapseItem(node)
        } else {
            outlineView.expandItem(node)
        }
    }

    /// The places of the items open, from the whole down.
    private func openPaths() -> [[Int]] {
        var open: [[Int]] = []
        func visit(_ node: JSONTreeNode, _ path: [Int]) {
            for (place, child) in node.children.enumerated() where outlineView.isItemExpanded(child) {
                open.append(path + [place])
                visit(child, path + [place])
            }
        }
        if let root { visit(root, []) }
        return open
    }

    private func node(at path: [Int]) -> JSONTreeNode? {
        var node = root
        for place in path {
            guard let children = node?.children, place < children.count else { return nil }
            node = children[place]
        }
        return node
    }

    // MARK: Find, Copy, pages

    /// The nodes whose names and values find marks, and the one shown, worked out from the matches' places as they
    /// change, not for each cell drawn.
    private var markedNames: Set<ObjectIdentifier> = []
    private var markedValues: Set<ObjectIdentifier> = []
    private var shownMark: (node: ObjectIdentifier, inName: Bool)?

    /// The find's mark of `node`'s name or value.
    private func mark(of node: JSONTreeNode, inName: Bool) -> NSColor? {
        let id = ObjectIdentifier(node)
        if let shownMark, shownMark.node == id, shownMark.inName == inName { return FindColors.shown }
        return (inName ? markedNames : markedValues).contains(id) ? FindColors.all : nil
    }

    private func reveal(_ found: Found) {
        var node = root
        for place in found.path.dropLast() {
            guard let each = node, place < each.children.count else { return }
            node = each.children[place]
            if let node, node !== root { outlineView.expandItem(node) }
        }
        // The whole, a single value shown as the one row: found at no place within.
        let item: JSONTreeNode?
        if let last = found.path.last {
            guard let parent = node, last < parent.children.count else { return }
            item = parent.children[last]
        } else {
            item = rootShownAsRow
        }
        let row = item.map { outlineView.row(forItem: $0) } ?? -1
        guard row >= 0 else { return }
        outlineView.selectRowIndexes(IndexSet(integer: row), byExtendingSelection: false)
        outlineView.scrollRowToVisible(row)
    }

    private func repaint() {
        markedNames = []
        markedValues = []
        for found in find.marked {
            guard let node = node(at: found.path) else { continue }
            if found.inName {
                markedNames.insert(ObjectIdentifier(node))
            } else {
                markedValues.insert(ObjectIdentifier(node))
            }
        }
        shownMark = find.shown.flatMap { found in node(at: found.path).map { (ObjectIdentifier($0), found.inName) } }
        let rows = outlineView.rows(in: outlineView.visibleRect)
        guard rows.length > 0 else { return }
        outlineView.reloadData(
            forRowIndexes: IndexSet(integersIn: rows.location..<NSMaxRange(rows)),
            columnIndexes: IndexSet(integersIn: 0..<outlineView.numberOfColumns))
    }

    /// The rows selected on the clipboard, as `JSONOutline.text(ofSelected:in:)` writes them: one value as JSON, a
    /// string as its text; several as JSON with their names; false with none.
    private func copySelection() -> Bool {
        let nodes = outlineView.selectedRowIndexes.compactMap { outlineView.item(atRow: $0) as? JSONTreeNode }
        guard let root, let text = JSONOutline.text(ofSelected: Set(nodes.map(ObjectIdentifier.init)), in: root)
        else { return false }
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(text, forType: .string)
        return true
    }

    /// Copy Selected Rows where rows are selected, sent to the tree itself whatever has the keyboard (the find bar's field
    /// would copy its own text), over the file's items.
    private func menu() -> NSMenu? {
        onMenu(
            outlineView.selectedRowIndexes.isEmpty ? nil : SelectionMenu.copy(SelectionMenu.copyRows, for: outlineView))
    }

    /// The app's page and half-page keys: the row selected moves, or with none the rows (`PreviewListKeys.movePage`).
    func page(_ pages: CGFloat) {
        PreviewListKeys.movePage(outlineView, by: pages)
    }

    var hasRows: Bool { outlineView.numberOfRows > 0 }
}

final class PreviewOutlineView: NSOutlineView {
    var onEdit: () -> Void = {}
    var onMenu: () -> NSMenu? = { nil }
    var onCopy: () -> Bool = { false }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers.flatMap(\.unicodeScalars.first).map { Int($0.value) } ?? 0
        if flags == .option, key == NSRightArrowFunctionKey || key == NSLeftArrowFunctionKey {
            let opens = key == NSRightArrowFunctionKey
            for row in selectedRowIndexes {
                guard let item = item(atRow: row), isExpandable(item) else { continue }
                if opens { expandItem(item) } else { collapseItem(item) }
            }
            return
        }
        if PreviewListKeys.handle(event, in: self, onEdit: onEdit) { return }
        super.keyDown(with: event)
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
