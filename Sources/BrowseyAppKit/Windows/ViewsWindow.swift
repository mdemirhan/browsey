// The Views window: every customized folder, every tab view and every window view (Layout ▸ Manage…)
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// The panes of the Views window, each with its own toolbar item; the window's title is the pane's.
enum ViewsWindowPane: String, CaseIterable, Sendable {
    case folderViews, tabViews, windowViews

    var title: String {
        switch self {
        case .folderViews: "Folder Views"
        case .tabViews: "Tab Views"
        case .windowViews: "Window Views"
        }
    }

    var symbol: String {
        switch self {
        case .folderViews: "folder.badge.gearshape"
        case .tabViews: "rectangle.split.2x1"
        case .windowViews: "macwindow"
        }
    }
}

/// The Views window, as Settings is laid out: a toolbar of three panes, its title the pane's. Folder Views is its
/// first pane, below; Tab Views and Window Views are `SavedViewsPane`s.
///
/// Folder Views: every folder customized on its own, as a tree, a customized folder inside another listed
/// under it. A row is the folder: its icon and where it is, and on the right whether its view applies to subfolders
/// and whether the folder is still there; what it keeps is in Folder View Options, as the row has no room for it. Remove forgets the selected folders' customizations (⌫ too),
/// leaving those of the folders inside them; Remove with Subfolders forgets those inside each selected folder too, and
/// nothing outside the selected folders. Remove All… forgets every one after asking, and Open (Return, or a
/// double-click) opens the folder in the window that asked. Esc closes the window.
@MainActor
final class ViewsWindowController: NSWindowController, NSWindowDelegate, NSOutlineViewDataSource,
    NSOutlineViewDelegate, NSToolbarDelegate
{
    /// The one window, opened from any explorer window.
    private(set) static var shared: ViewsWindowController?
    /// The explorer window that opened it last: a folder opens there, and a tab view is applied and edited there.
    private(set) weak var explorer: MainWindowController?
    private(set) var pane = ViewsWindowPane.folderViews
    private let folderPane = NSView()
    private(set) var tabViewsPane: SavedViewsPane!
    private(set) var windowViewsPane: SavedViewsPane!

    private let views: SharedFolderViews
    /// Opens a folder in the explorer window that asked last.
    private var open: (DiskPath) -> Void
    private let table = FolderViewsTable()
    private let scroll = NSScrollView()
    private let empty = NSStackView()
    private let remove = NSButton(title: "Remove", target: nil, action: nil)
    private let removeTree = NSButton(title: "Remove with Subfolders", target: nil, action: nil)
    private let removeAll = NSButton(title: "Remove All\u{2026}", target: nil, action: nil)
    private let openButton = NSButton(title: "Open", target: nil, action: nil)
    /// The folders at the top of the tree, each with the customized folders inside it.
    private var roots: [FolderViewNode] = []
    private var observer: (any NSObjectProtocol)?

    /// Shows the window, front, on `pane`, listing `folderViews` and the saved views `explorer` sees; a folder opens,
    /// and a tab view applies, in `explorer`.
    @discardableResult
    static func show(_ pane: ViewsWindowPane, folderViews: SharedFolderViews, explorer: MainWindowController?)
        -> ViewsWindowController
    {
        let controller =
            shared?.views === folderViews
            ? shared! : ViewsWindowController(views: folderViews, open: { _ in })
        shared = controller
        controller.present(pane, explorer: explorer)
        return controller
    }

    /// Shows this window, front, on `pane`, acting on `explorer`.
    func present(_ pane: ViewsWindowPane, explorer: MainWindowController?) {
        self.explorer = explorer
        open = { [weak explorer] path in
            guard let explorer else { return }
            explorer.window?.makeKeyAndOrderFront(nil)
            explorer.go(to: path)
        }
        reload()
        savedViewsChanged()
        select(pane)
        showWindow(nil)
        window?.makeKeyAndOrderFront(nil)
    }

    /// The saved views changed somewhere: the open window lists them as they are.
    static func savedViewsChanged() {
        shared?.savedViewsChanged()
    }

    /// The saved views changed: both lists show them as they are.
    func savedViewsChanged() {
        tabViewsPane.reload()
        windowViewsPane.reload()
    }

    /// Shows `pane`, its toolbar item selected and its name the window's title.
    func select(_ pane: ViewsWindowPane) {
        self.pane = pane
        window?.title = pane.title
        window?.toolbar?.selectedItemIdentifier = NSToolbarItem.Identifier(pane.rawValue)
        folderPane.isHidden = pane != .folderViews
        tabViewsPane.isHidden = pane != .tabViews
        windowViewsPane.isHidden = pane != .windowViews
        switch pane {
        case .folderViews: window?.makeFirstResponder(table)
        case .tabViews: tabViewsPane.takeKeyboard()
        case .windowViews: windowViewsPane.takeKeyboard()
        }
    }

    init(views: SharedFolderViews, open: @escaping (DiskPath) -> Void) {
        self.views = views
        self.open = open
        let window = FolderViewsPanel(
            contentRect: NSRect(x: 0, y: 0, width: 640, height: 440),
            styleMask: [.titled, .closable, .resizable, .miniaturizable], backing: .buffered, defer: false)
        window.title = ViewsWindowPane.folderViews.title
        window.minSize = NSSize(width: 560, height: 320)
        window.isReleasedWhenClosed = false
        window.setFrameAutosaveName("FolderCustomizations")
        super.init(window: window)
        window.delegate = self
        tabViewsPane = SavedViewsPane(kind: .tab, host: self)
        windowViewsPane = SavedViewsPane(kind: .window, host: self)
        let toolbar = NSToolbar(identifier: "views")
        toolbar.delegate = self
        toolbar.displayMode = .iconAndLabel
        window.toolbar = toolbar
        window.toolbarStyle = .preference
        build()
        observer = NotificationCenter.default.addObserver(
            forName: SharedFolderViews.didChange, object: views, queue: nil
        ) { [weak self] _ in MainActor.assumeIsolated { self?.reload() } }
        if window.frame.origin == .zero { window.center() }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    isolated deinit {
        if let observer { NotificationCenter.default.removeObserver(observer) }
    }

    // MARK: Building

    private func build() {
        guard let window = window?.contentView else { return }
        for pane in [folderPane, tabViewsPane!, windowViewsPane!] as [NSView] {
            pane.translatesAutoresizingMaskIntoConstraints = false
            window.addSubview(pane)
            NSLayoutConstraint.activate([
                pane.topAnchor.constraint(equalTo: window.topAnchor),
                pane.leadingAnchor.constraint(equalTo: window.leadingAnchor),
                pane.trailingAnchor.constraint(equalTo: window.trailingAnchor),
                pane.bottomAnchor.constraint(equalTo: window.bottomAnchor),
            ])
        }
        tabViewsPane.isHidden = true
        windowViewsPane.isHidden = true
        let content = folderPane
        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("folder"))
        column.resizingMask = .autoresizingMask
        table.addTableColumn(column)
        table.outlineTableColumn = column
        table.indentationPerLevel = 16
        table.autoresizesOutlineColumn = false
        table.headerView = nil
        table.style = .inset
        table.rowHeight = 30
        table.allowsMultipleSelection = true
        table.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        table.dataSource = self
        table.delegate = self
        table.target = self
        table.doubleAction = #selector(openSelected)
        table.onDelete = { [weak self] in self?.removeSelected() }
        table.onReturn = { [weak self] in self?.openSelected() }
        table.setAccessibilityIdentifier("folderViews.table")
        scroll.documentView = table
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.drawsBackground = false

        let symbol = NSImageView(
            image: NSImage(systemSymbolName: "folder.badge.gearshape", accessibilityDescription: nil) ?? NSImage())
        symbol.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 40, weight: .light)
        symbol.contentTintColor = .tertiaryLabelColor
        let emptyTitle = NSTextField(labelWithString: "No Folder Views")
        emptyTitle.font = .systemFont(ofSize: 15, weight: .semibold)
        emptyTitle.textColor = .secondaryLabelColor
        let emptyText = NSTextField(
            wrappingLabelWithString:
                "To give the folder you\u{2019}re in a view of its own, choose Layout \u{25B8} Remember View for This Folder."
        )
        emptyText.alignment = .center
        emptyText.textColor = .secondaryLabelColor
        emptyText.preferredMaxLayoutWidth = 320
        for view in [symbol, emptyTitle, emptyText] { empty.addArrangedSubview(view) }
        empty.orientation = .vertical
        empty.alignment = .centerX
        empty.spacing = 8
        empty.setCustomSpacing(12, after: symbol)

        remove.toolTip = "Removes the selected folders\u{2019} views. Folders inside them keep theirs."
        remove.setAccessibilityIdentifier("folderViews.remove")
        removeTree.toolTip =
            "Removes the selected folders\u{2019} views, and those of every folder inside them."
        removeTree.setAccessibilityIdentifier("folderViews.removeWithSubfolders")
        for (button, action) in [
            (remove, #selector(removeSelected)), (removeTree, #selector(removeSelectedWithSubfolders)),
            (removeAll, #selector(askToRemoveAll)), (openButton, #selector(openSelected)),
        ] {
            button.target = self
            button.action = action
            button.bezelStyle = .push
        }
        removeAll.setAccessibilityIdentifier("folderViews.removeAll")
        openButton.setAccessibilityIdentifier("folderViews.show")
        let bar = NSStackView(views: [remove, removeTree, NSView(), removeAll, openButton])
        bar.orientation = .horizontal
        bar.spacing = 8

        for view in [scroll, empty, bar] {
            view.translatesAutoresizingMaskIntoConstraints = false
            content.addSubview(view)
        }
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: content.topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: content.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: content.trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bar.topAnchor, constant: -10),
            empty.centerXAnchor.constraint(equalTo: scroll.centerXAnchor),
            empty.centerYAnchor.constraint(equalTo: scroll.centerYAnchor),
            bar.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            bar.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            bar.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -16),
        ])
    }

    /// The rows again from the folders as they are now, keeping the selection where its folders still are.
    func reload() {
        let selected = Set(selectedNodes.map { $0.view.path })
        roots = FolderViewNode.tree(views.views.all)
        table.reloadData()
        table.expandItem(nil, expandChildren: true)
        let rows = (0..<table.numberOfRows).filter { row in
            (table.item(atRow: row) as? FolderViewNode).map { selected.contains($0.view.path) } == true
        }
        table.selectRowIndexes(IndexSet(rows), byExtendingSelection: false)
        empty.isHidden = !roots.isEmpty
        scroll.isHidden = roots.isEmpty
        syncButtons()
    }

    private var selectedNodes: [FolderViewNode] {
        table.selectedRowIndexes.compactMap { table.item(atRow: $0) as? FolderViewNode }
    }

    private func syncButtons() {
        let selected = selectedNodes
        remove.isEnabled = !selected.isEmpty
        removeTree.isEnabled = !Self.insideAny(selected.map(\.view.path), of: views.views).isEmpty
        removeAll.isEnabled = !roots.isEmpty
        openButton.isEnabled = selected.count == 1 && FolderIdentity.isFolder(selected[0].view.path)
    }

    // MARK: Toolbar

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        ViewsWindowPane.allCases.map { NSToolbarItem.Identifier($0.rawValue) }
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbarSelectableItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarAllowedItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier itemIdentifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        guard let pane = ViewsWindowPane(rawValue: itemIdentifier.rawValue) else { return nil }
        let item = NSToolbarItem(itemIdentifier: itemIdentifier)
        item.label = pane.title
        item.image = NSImage(systemSymbolName: pane.symbol, accessibilityDescription: pane.title)
        item.target = self
        item.action = #selector(paneChosen(_:))
        return item
    }

    @objc private func paneChosen(_ item: NSToolbarItem) {
        guard let pane = ViewsWindowPane(rawValue: item.itemIdentifier.rawValue) else { return }
        select(pane)
    }

    // MARK: Outline

    func outlineView(_ outlineView: NSOutlineView, numberOfChildrenOfItem item: Any?) -> Int {
        (item as? FolderViewNode)?.children.count ?? roots.count
    }

    func outlineView(_ outlineView: NSOutlineView, child index: Int, ofItem item: Any?) -> Any {
        (item as? FolderViewNode)?.children[index] ?? roots[index]
    }

    func outlineView(_ outlineView: NSOutlineView, isItemExpandable item: Any) -> Bool {
        (item as? FolderViewNode)?.children.isEmpty == false
    }

    func outlineView(_ outlineView: NSOutlineView, viewFor tableColumn: NSTableColumn?, item: Any) -> NSView? {
        guard let node = item as? FolderViewNode else { return nil }
        return FolderViewRowView(node.summary, icon: node.icon)
    }

    func outlineViewSelectionDidChange(_ notification: Notification) { syncButtons() }

    /// What a row shows of a customized folder: the folder and whether its view covers the folders inside, not what
    /// the view keeps.
    struct Summary: Equatable {
        var name: String
        /// The folder as the row says it, "~/…" under the home folder.
        var path: String
        var subfolders: Bool
        /// Why the folder isn't there; nil when it is.
        var missing: String?
    }

    static func summary(_ view: FolderView) -> Summary {
        let missing =
            FolderIdentity.isFolder(view.path)
            ? nil : (view.path.isInside("/Volumes") ? "Disk Not Connected" : "Not Found")
        return Summary(
            name: FolderViewText.name(view.path), path: shortPath(view.path),
            subfolders: view.subfolders,
            missing: missing)
    }

    /// A path under the home folder starts with ~.
    static func shortPath(_ path: DiskPath) -> String {
        let home = DiskPath.home
        if path == home { return "~" }
        let text = path.string
        guard path.isInside(home), home.string.utf8.count > 1 else { return text }
        return "~" + text[text.utf8.index(text.utf8.startIndex, offsetBy: home.string.utf8.count)...]
    }

    // MARK: Actions

    @objc private func removeSelected() {
        let paths = selectedNodes.map(\.view.path)
        guard !paths.isEmpty else { return }
        views.update(from: nil) { views in
            for path in paths { views.remove(path) }
        }
    }

    /// The selected folders' customizations, and those of the folders inside each of them, at any depth: never one
    /// of a folder above, beside or outside a selected folder.
    @objc private func removeSelectedWithSubfolders() {
        let selected = selectedNodes.map(\.view.path)
        guard !selected.isEmpty else { return }
        let paths = selected + Self.insideAny(selected, of: views.views)
        views.update(from: nil) { views in
            for path in paths { views.remove(path) }
        }
    }

    /// The customized folders inside any of `paths` (not those folders themselves).
    static func insideAny(_ paths: [DiskPath], of views: FolderViews) -> [DiskPath] {
        let inside = Set(paths.flatMap { views.inside($0).map(\.path) })
        return inside.subtracting(paths).sorted()
    }

    @objc private func askToRemoveAll() {
        let count = views.views.all.count
        guard let window, count > 0 else { return }
        let alert = NSAlert()
        alert.messageText =
            count == 1 ? "Remove the folder view?" : "Remove all \(FormatLocale.count(count)) folder views?"
        alert.informativeText =
            (count == 1
                ? "This folder will use the window\u{2019}s view again."
                : "These folders will use the window\u{2019}s view again.") + " This can\u{2019}t be undone."
        alert.addButton(withTitle: count == 1 ? "Remove" : "Remove All")
        alert.addButton(withTitle: "Cancel")
        alert.buttons.first?.hasDestructiveAction = true
        alert.beginSheetModal(for: window) { [weak self] response in
            MainActor.assumeIsolated {
                guard response == .alertFirstButtonReturn else { return }
                self?.views.update(from: nil) { $0 = FolderViews() }
            }
        }
    }

    @objc private func openSelected() {
        let row = table.clickedRow >= 0 ? table.clickedRow : table.selectedRow
        guard let node = table.item(atRow: row) as? FolderViewNode, FolderIdentity.isFolder(node.view.path)
        else {
            return
        }
        open(node.view.path)
    }

    /// Esc closes the window, as it does a panel.
    @objc func cancel(_ sender: Any?) { window?.performClose(sender) }
    override func cancelOperation(_ sender: Any?) { window?.performClose(sender) }

    #if DEBUG
        /// Lists what `present` lists on `pane`, acting on `explorer`, with the window never put on screen, for tests.
        func listForTesting(_ pane: ViewsWindowPane, explorer: MainWindowController?) {
            self.explorer = explorer
            reload()
            savedViewsChanged()
            select(pane)
        }
        /// The window's rows, top to bottom, and its buttons, for tests.
        var shownRows: [FolderView] {
            (0..<table.numberOfRows).compactMap { (table.item(atRow: $0) as? FolderViewNode)?.view }
        }
        /// Where each row is in the tree: 0 at the top.
        var shownLevels: [Int] { (0..<table.numberOfRows).map { table.level(forRow: $0) } }
        var tableView: NSTableView { table }
        var removeButton: NSButton { remove }
        var removeWithSubfoldersButton: NSButton { removeTree }
        func pressRemoveWithSubfolders() { removeSelectedWithSubfolders() }
        var showButton: NSButton { openButton }
        func pressRemove() { removeSelected() }
        func pressShow() { openSelected() }
    #endif
}

/// A customized folder in the tree, with the customized folders inside it.
final class FolderViewNode {
    let view: FolderView
    /// The customized folder it's listed under; nil at the top.
    let parent: String?
    var children: [FolderViewNode] = []
    /// What its row shows, the folder looked for on the disk once for each time the rows are made again (`reload`),
    /// not each time its row is drawn again as it scrolls back in.
    @MainActor private(set) lazy var summary = ViewsWindowController.summary(view)
    /// Its folder's icon, or a plain folder's when it isn't there; looked up once, as `summary`.
    @MainActor private(set) lazy var icon: NSImage =
        summary.missing == nil
        ? NSWorkspace.shared.icon(forFile: NSString(string: summary.path).expandingTildeInPath)
        : NSWorkspace.shared.icon(for: .folder)

    init(_ view: FolderView, parent: String?) {
        self.view = view
        self.parent = parent
    }

    /// `views` as a tree: each under the nearest folder above it that is customized too, each level by name. A
    /// folder is one by its path's bytes, as its view is kept: two whose paths differ only in how an accent is
    /// encoded are two rows.
    static func tree(_ views: [FolderView]) -> [FolderViewNode] {
        let paths = Set(views.map { $0.path })
        func parent(of path: DiskPath) -> String? {
            var current = path.parent
            while current != path {
                if paths.contains(current) { return current.string }
                if current.string.utf8.count <= 1 { return nil }
                current = current.parent
            }
            return nil
        }
        var nodes: [DiskPath: FolderViewNode] = [:]
        for view in views {
            let path = view.path
            nodes[path] = FolderViewNode(view, parent: parent(of: path))
        }
        var roots: [FolderViewNode] = []
        for node in nodes.values {
            if let above = node.parent, let parent = nodes[DiskPath(above)] {
                parent.children.append(node)
            } else {
                roots.append(node)
            }
        }
        // Inside a folder, by where each is from it; at the top, the home folder's first.
        let home = DiskPath.home
        func key(_ node: FolderViewNode) -> (Int, String) {
            let path = node.view.path
            guard let parent = node.parent else {
                return (path.isAtOrInside(home) ? 0 : 1, path.string)
            }
            // What follows the folder above and its slash, counted in bytes as the two paths are matched.
            let text = path.string
            let rest = text.utf8.index(text.utf8.startIndex, offsetBy: parent == "/" ? 1 : parent.utf8.count + 1)
            return (0, String(text[rest...]))
        }
        func sorted(_ nodes: [FolderViewNode]) -> [FolderViewNode] {
            for node in nodes { node.children = sorted(node.children) }
            return nodes.sorted {
                let (a, b) = (key($0), key($1))
                if a.0 != b.0 { return a.0 < b.0 }
                let order = a.1.localizedStandardCompare(b.1)
                // Two names that read the same go by their bytes, so the rows have one order.
                return order == .orderedSame ? DiskPath(a.1) < DiskPath(b.1) : order == .orderedAscending
            }
        }
        return sorted(roots)
    }
}

/// The window of customized folders: Esc closes it, wherever the keyboard is in it.
final class FolderViewsPanel: NSWindow {
    override func cancelOperation(_ sender: Any?) { performClose(sender) }

    override func keyDown(with event: NSEvent) {
        if event.keyCode == 53 { performClose(nil) } else { super.keyDown(with: event) }
    }
}

/// The list of customized folders: ⌫ removes the selected ones and Return opens the one selected.
final class FolderViewsTable: NSOutlineView {
    var onDelete: () -> Void = {}
    var onReturn: () -> Void = {}

    override func keyDown(with event: NSEvent) {
        switch event.keyCode {
        case 51, 117: onDelete()
        case 36, 76: onReturn()
        case 53: window?.performClose(nil)
        default: super.keyDown(with: event)
        }
    }
}

/// One customized folder on one line: its icon and its path, and on the right Subfolders when its view covers the
/// folders inside, and why it isn't there when it isn't. On a selected row's accent color, the path and tags turn
/// white, as a selected row's text does.
final class FolderViewRowView: NSTableCellView {
    private var path = NSTextField()
    private var tags: [FolderViewTag] = []
    private var missing = false

    override var backgroundStyle: NSView.BackgroundStyle {
        didSet {
            let selected = backgroundStyle == .emphasized
            path.textColor =
                selected ? .alternateSelectedControlTextColor : missing ? .secondaryLabelColor : .labelColor
            for tag in tags { tag.selected = selected }
        }
    }

    init(_ summary: ViewsWindowController.Summary, icon image: NSImage) {
        super.init(frame: .zero)
        let icon = NSImageView(image: image)
        icon.imageScaling = .scaleProportionallyUpOrDown
        icon.alphaValue = summary.missing == nil ? 1 : 0.45
        missing = summary.missing != nil
        path = NSTextField(labelWithString: summary.path)
        path.font = .systemFont(ofSize: NSFont.systemFontSize)
        path.textColor = missing ? .secondaryLabelColor : .labelColor
        path.lineBreakMode = .byTruncatingMiddle
        path.toolTip = summary.path
        path.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        if let missing = summary.missing { tags.append(FolderViewTag(missing, tint: .systemOrange)) }
        if summary.subfolders { tags.append(FolderViewTag("Subfolders", tint: .controlAccentColor)) }
        for view in [icon, path] {
            view.translatesAutoresizingMaskIntoConstraints = false
            addSubview(view)
        }
        NSLayoutConstraint.activate([
            icon.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            icon.centerYAnchor.constraint(equalTo: centerYAnchor),
            icon.widthAnchor.constraint(equalToConstant: 20),
            icon.heightAnchor.constraint(equalToConstant: 20),
            path.leadingAnchor.constraint(equalTo: icon.trailingAnchor, constant: 8),
            path.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
        setAccessibilityLabel(summary.name)
        // A row with no tags gives its path the whole width.
        guard !tags.isEmpty else {
            path.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor, constant: -8).isActive = true
            return
        }
        let tagRow = NSStackView(views: tags)
        tagRow.orientation = .horizontal
        tagRow.spacing = 4
        tagRow.translatesAutoresizingMaskIntoConstraints = false
        addSubview(tagRow)
        NSLayoutConstraint.activate([
            tagRow.leadingAnchor.constraint(greaterThanOrEqualTo: path.trailingAnchor, constant: 12),
            tagRow.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            tagRow.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    #if DEBUG
        /// The path's field and the tags, for tests.
        var pathField: NSTextField { path }
        var tagViews: [FolderViewTag] { tags }
    #endif
}

/// A small rounded label on a folder's row, in its tint; white on a selected row.
final class FolderViewTag: NSView {
    private let tint: NSColor
    private let field: NSTextField
    var selected = false {
        didSet {
            field.textColor = selected ? .alternateSelectedControlTextColor : tint
            needsDisplay = true
        }
    }

    init(_ text: String, tint: NSColor) {
        self.tint = tint
        field = NSTextField(labelWithString: text)
        super.init(frame: .zero)
        field.font = .systemFont(ofSize: NSFont.smallSystemFontSize - 1, weight: .medium)
        field.textColor = tint
        field.translatesAutoresizingMaskIntoConstraints = false
        addSubview(field)
        NSLayoutConstraint.activate([
            field.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 7),
            field.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -7),
            field.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            field.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
        ])
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    #if DEBUG
        var text: String { field.stringValue }
    #endif

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.cornerRadius = 5
        let fill =
            selected
            ? NSColor.alternateSelectedControlTextColor.withAlphaComponent(0.22)
            : tint.withAlphaComponent(0.14)
        effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = fill.cgColor }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }
}
