// Window View Options: the sheet that saves a window view, its tabs kept as they are or opened with tab views
import AppKit
import BrowseyFoundation

/// The sheet over a window that saves it as a window view, its two parts in a sidebar as Tab View Options has them:
/// Tabs (how many, what each opens with: the tab as it is now, the settings it keeps of its own, a plain new tab or a
/// tab view; and the tab in front) and Window (the window's size, as now, saved, typed, maximized or full screen, its
/// folder tree and Info panel, each kept only if checked). A tab's own settings are changed in Tab View Options, which
/// Edit… opens over this sheet: the sheet doesn't repeat its rows. Its controls are made once; `refresh` shows the
/// draft in them.
@MainActor
final class WindowViewOptionsSheet: SavedViewSheet {
    override class var width: Double { 640 }
    override var rowsWidth: Double { contentWidth - Self.sidebarWidth - Self.sidebarGap }

    private(set) var draft: WindowViewDraft
    private let saved: [WindowView]
    private let tabViews: [TabView]
    /// A saved window view's settings, as the sheet shows them, for the one chosen by name.
    private let load: (WindowView) -> WindowViewDraft
    /// What each tab's pop-up offers now, in its order, the separator before the tab views as nil.
    private var tabItems: [[WindowViewDraft.TabChoice?]] = []

    var onSave: (WindowViewDraft) -> Void = { _ in }
    /// Edit… of a tab kept with settings of its own: Tab View Options over this sheet for tab `index`, showing `keeps`;
    /// `done` takes what it keeps once Done is pressed, and isn't called on Cancel.
    var editTab: (_ index: Int, _ keeps: TabViewKeeps, _ done: @escaping (TabViewKeeps) -> Void) -> Void = { _, _, _ in
    }

    /// The tabs shown before their list scrolls.
    static let tabsShown = 6

    /// The size choices offered now, in the Size pop-up's order.
    private var sizeChoices: [WindowViewDraft.SizeChoice] = []
    /// The number of tabs the list was last laid out for.
    private var tabsLaidOut = 0

    private let subtitle = NSTextField(labelWithString: "")

    /// The sheet's parts: the window's tabs, and the window's own.
    enum Part: String, CaseIterable { case tabs, window }
    private(set) var shownPart = Part.tabs
    private lazy var sidebar: SheetSidebar = {
        let sidebar = SheetSidebar(identifier: "windowViewOptions.parts")
        sidebar.chosen = { [weak self] id in
            guard let self, let part = Part(rawValue: id) else { return }
            shownPart = part
            refresh()
        }
        return sidebar
    }()
    private lazy var tabsPage = page(
        "How many tabs the window opens with, what each one opens with, and the tab in front.",
        [(card([plainRow("Number of Tabs", countPopUp), tabScroll, plainRow("Front Tab", frontPopUp)]), 0)])
    private lazy var windowPage = page(
        "What the window keeps of its own. What isn\u{2019}t checked comes from the window you open it from.",
        [(windowCard, 0)])
    private lazy var body = sidebarBody(sidebar, pages: [tabsPage, windowPage])

    // MARK: Tabs

    private lazy var countPopUp = popUp(
        (1...AppPreferenceLimits.openTabsLimit).map { $0 == 1 ? "1 tab" : "\($0) tabs" }, label: "Number of Tabs",
        id: "count"
    ) { [weak self] index in
        self?.change { $0.setTabCount(index + 1) }
    }
    /// A row for every tab the window can have, made once: the ones past the number of tabs are hidden. Each has its
    /// pop-up and Edit…, which opens Tab View Options for a tab kept with settings of its own.
    private lazy var tabRows: [(row: NSView, popup: ClosurePopUp, edit: ClosureButton)] = {
        (0..<AppPreferenceLimits.openTabsLimit).map { index in
            let popup = popUp(label: "Tab \(index + 1)", width: 190, id: "tab\(index + 1)") { [weak self] picked in
                guard let self, tabItems.indices.contains(index), tabItems[index].indices.contains(picked),
                    let choice = tabItems[index][picked]
                else { return }
                change { $0.setTab(index, to: choice) }
            }
            let edit = ClosureButton(title: "Edit\u{2026}") { [weak self] in self?.editTab(at: index) }
            edit.bezelStyle = .push
            edit.setAccessibilityIdentifier("windowViewOptions.edit\(index + 1)")
            edit.setAccessibilityLabel("Edit Tab \(index + 1)")
            edit.toolTip = "Change what this tab keeps"
            return (plainRow("Tab \(index + 1)", pair(popup, edit)), popup, edit)
        }
    }()
    private lazy var tabList = card(tabRows.map(\.row))
    private lazy var tabDocument: SheetDocumentView = {
        let document = SheetDocumentView()
        document.addSubview(tabList)
        return document
    }()
    private lazy var tabScroll: NSScrollView = {
        let scroll = NSScrollView()
        scroll.documentView = tabDocument
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.drawsBackground = false
        scroll.translatesAutoresizingMaskIntoConstraints = false
        tabVisibleArea = VisibleAreaWatch(scroll) { [weak self] in self?.fitTabDocument() }
        return scroll
    }()
    /// Fits the tabs' rows to what their list shows when a scroller of the legacy style comes or goes (more tabs than
    /// show, or the system's setting changed while the sheet is open).
    private var tabVisibleArea: VisibleAreaWatch?

    /// The tabs' rows as wide as their list shows them: the rows' width, less a legacy scroller while one shows.
    private func fitTabDocument() {
        let width = tabScroll.visibleWidth > 0 ? Double(tabScroll.visibleWidth) : rowsWidth
        tabList.setRowsWidth(width)
        tabDocument.frame = NSRect(x: 0, y: 0, width: width, height: tabDocument.frame.height)
        tabList.frame = tabDocument.bounds
    }
    private lazy var tabScrollHeight: NSLayoutConstraint = {
        let height = tabScroll.heightAnchor.constraint(equalToConstant: FolderViewPopover.rowHeight)
        height.isActive = true
        return height
    }()
    private lazy var frontPopUp = popUp(label: "Front Tab", id: "front") { [weak self] index in
        self?.change { $0.front = index }
    }

    // MARK: The window's own

    private lazy var sizePopUp = popUp(label: "Size", id: "size") { [weak self] index in
        guard let self, sizeChoices.indices.contains(index) else { return }
        let choice = sizeChoices[index]
        change {
            $0.sizeChoice = choice
            $0.keepsSize = true
        }
    }
    /// Each kept as it is typed, and shown held to what a window can be once its field is left.
    private lazy var widthField = numberField(
        label: "Width in points", id: "width", width: 56,
        changed: { [weak self] value in self?.change { $0.customSize.width = value } },
        ended: { [weak self] in self?.refresh() })
    private lazy var heightField = numberField(
        label: "Height in points", id: "height", width: 56,
        changed: { [weak self] value in self?.change { $0.customSize.height = value } },
        ended: { [weak self] in self?.refresh() })
    /// The fields and their words, shown with Custom.
    private lazy var customViews: [NSView] = {
        let points = NSTextField(labelWithString: "pt")
        points.textColor = .secondaryLabelColor
        return [widthField, NSTextField(labelWithString: "\u{00D7}"), heightField, points]
    }()
    private lazy var sizeRow: KeepRow = {
        let control = NSStackView(views: [sizePopUp] + customViews)
        control.orientation = .horizontal
        control.spacing = 6
        return keepRow("Size", control) { [weak self] on in self?.change { $0.keepsSize = on } }
    }()
    /// Narrower with a size typed beside it, so the fields and their words fit the row.
    private lazy var sizeWidth = sizePopUp.constraints.first { $0.firstAttribute == .width }
    private lazy var rangeNote = note("")
    private lazy var rangeRow = row(NSView(), rangeNote, height: 26)
    private lazy var treePopUp = popUp(["Shown", "Hidden"], label: "Folder Tree", id: "folderTree") {
        [weak self] index in
        self?.change {
            $0.folderTreeOpen = index == 0
            $0.keepsFolderTree = true
        }
    }
    private lazy var treeRow = keepRow("Folder Tree", treePopUp) { [weak self] on in
        self?.change { $0.keepsFolderTree = on }
    }
    private lazy var infoPopUp = popUp(["Shown", "Hidden"], label: "Info Panel", id: "infoPanel") {
        [weak self] index in
        self?.change {
            $0.propertiesOpen = index == 0
            $0.keepsInfoPanel = true
        }
    }
    private lazy var infoPanelRow = keepRow("Info Panel", infoPopUp) { [weak self] on in
        self?.change { $0.keepsInfoPanel = on }
    }
    private lazy var windowCard = card([sizeRow.view, rangeRow, treeRow.view, infoPanelRow.view])

    // MARK: Made once

    init(
        draft: WindowViewDraft, saved: [WindowView], tabViews: [TabView],
        load: @escaping (WindowView) -> WindowViewDraft
    ) {
        self.draft = draft
        self.saved = saved
        self.tabViews = tabViews
        self.load = load
        super.init(
            identifierPrefix: "windowViewOptions", kind: "window view", names: saved.map(\.name), name: draft.name,
            placeholder: "Window view name")
        addHeaderWithName(symbol: "macwindow", title: "Window View Options", subtitle: subtitle)
        add(body, after: Self.bodyGap)
        addSummary()
        setFooter(manageTitle: "All Window Views\u{2026}")
        refresh()
        applyTheme(theme)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // MARK: State

    var takenBy: WindowView? {
        guard let index = SavedViewNames.index(named: draft.name, in: saved), saved[index].id != draft.editingID
        else { return nil }
        return saved[index]
    }

    override var takenName: String? { takenBy?.name }
    override var canSave: Bool { !SavedViewNames.clean(draft.name).isEmpty }

    override func nameTyped(_ name: String) { change { $0.name = name } }

    /// A saved window view chosen by name: its settings fill the sheet in, if asked to, to change it; else the sheet
    /// keeps what it has, to save in its place.
    override func namePicked(_ index: Int) {
        guard saved.indices.contains(index) else { return }
        let view = saved[index]
        Task { @MainActor [weak self] in
            guard let self, await askToLoad(view.name) else { return }
            draft = load(view)
            refresh()
        }
    }

    override func save() {
        draft.name = SavedViewNames.clean(nameBox.stringValue)
        onSave(draft)
    }

    private func change(_ edit: (inout WindowViewDraft) -> Void) {
        edit(&draft)
        refresh()
    }

    /// Edit… of tab `index`: Tab View Options for the settings it keeps of its own; Done puts them in the draft.
    private func editTab(at index: Int) {
        guard draft.tabs.indices.contains(index), let keeps = draft.tabs[index].ownKeeps else { return }
        editTab(index, keeps) { [weak self] edited in self?.change { $0.setOwnSettings(index, edited) } }
    }

    // MARK: Showing the draft

    /// Every control shows the draft. Nothing is made or taken away; a field being typed in keeps what is typed.
    private func refresh() {
        let count = draft.tabs.count
        Self.set(subtitle, count == 1 ? "1 tab" : "\(count) tabs")
        refreshName(draft.name)
        refreshTabs()
        refreshSize()
        treePopUp.selectItem(at: draft.folderTreeOpen ? 0 : 1)
        treeRow.show(kept: draft.keepsFolderTree)
        infoPopUp.selectItem(at: draft.propertiesOpen ? 0 : 1)
        infoPanelRow.show(kept: draft.keepsInfoPanel)
        sidebar.show(
            [
                .item(id: Part.tabs.rawValue, title: "Tabs", symbol: "square.stack"),
                .item(id: Part.window.rawValue, title: "Window", symbol: "macwindow"),
            ], selected: shownPart.rawValue)
        body.show(page: Part.allCases.firstIndex(of: shownPart) ?? 0)
        let view = draft.windowView(id: draft.editingID ?? "")
        Self.set(summary, SavedViewText.parts(view, tabViews: tabViews).joined(separator: " \u{00B7} "))
        contentChanged()
    }

    private func refreshTabs() {
        let count = draft.tabs.count
        countPopUp.selectItem(at: count - 1)
        let tabViewItems = tabViews.isEmpty ? [] : [nil] + tabViews.map { WindowViewDraft.TabChoice.tabView($0.id) }
        tabItems = (0..<count).map { index in draft.choices(at: index) as [WindowViewDraft.TabChoice?] + tabViewItems }
        for (index, tab) in tabRows.enumerated() where index < count {
            let items = tabItems[index]
            let chosen = draft.choice(at: index)
            Self.show(
                tab.popup, titles: items.map(title),
                selected: items.firstIndex(of: chosen) ?? items.firstIndex(of: .plain) ?? 0
            ) { popup in
                // The tab views go under a separator.
                if let separator = items.firstIndex(of: nil) {
                    popup.menu?.removeItem(at: separator)
                    popup.menu?.insertItem(.separator(), at: separator)
                }
            }
            let editable = draft.tabs[index].ownKeeps != nil
            if tab.edit.isEnabled != editable { tab.edit.isEnabled = editable }
        }
        Self.show(frontPopUp, titles: (1...count).map { "Tab \($0)" }, selected: draft.front)
        guard count != tabsLaidOut else { return }
        tabsLaidOut = count
        for (index, tab) in tabRows.enumerated() { tabList.set(tab.row, shown: index < count) }
        // Rows of one height and the hairlines between them: past `tabsShown`, the list scrolls.
        let rows = Double(count)
        let listHeight = rows * FolderViewPopover.rowHeight + rows - 1
        let shown = Double(min(count, Self.tabsShown))
        tabScrollHeight.constant = shown * FolderViewPopover.rowHeight + shown - 1
        // The height first, so a legacy scroller comes or goes for it; the rows then fit the room it leaves.
        tabDocument.frame = NSRect(x: 0, y: 0, width: rowsWidth, height: listHeight)
        fitTabDocument()
    }

    /// A tab pop-up's item as it reads.
    private func title(_ choice: WindowViewDraft.TabChoice?) -> String {
        switch choice {
        case .asItIsNow?: "As It Is Now"
        case .ownSettings?: "Its Own Settings"
        case .plain?: "None (a plain new tab)"
        case .tabView(let id)?:
            SavedViewNames.index(id: id, in: tabViews).map { MenuName.shortened(tabViews[$0].name) } ?? "New tab"
        case nil: ""
        }
    }

    private func refreshSize() {
        var choices: [(WindowViewDraft.SizeChoice, String)] = [
            (.now, "As Now: \(draft.sizeNow.width) \u{00D7} \(draft.sizeNow.height)")
        ]
        if let size = draft.savedSize, size != draft.sizeNow {
            choices.append((.saved, "Saved: \(size.width) \u{00D7} \(size.height)"))
        }
        choices += [(.custom, "Custom"), (.maximized, "Maximized"), (.fullScreen, "Full Screen")]
        sizeChoices = choices.map(\.0)
        Self.show(sizePopUp, titles: choices.map(\.1), selected: sizeChoices.firstIndex(of: draft.sizeChoice) ?? 0)
        sizeRow.show(kept: draft.keepsSize)
        let custom = draft.sizeChoice == .custom
        let width: CGFloat = custom ? 120 : FolderViewPopover.popUpWidth
        if sizeWidth?.constant != width { sizeWidth?.constant = width }
        for view in customViews { Self.set(view, hidden: !custom) }
        widthField.show("\(draft.customSize.width)")
        heightField.show("\(draft.customSize.height)")
        windowCard.set(rangeRow, shown: draft.sizeChoice != .now && draft.sizeChoice != .saved)
        Self.set(rangeNote, rangeText)
    }

    /// What the Size choice does, under it.
    private var rangeText: String {
        switch draft.sizeChoice {
        case .maximized: return "Fills the screen without covering the menu bar or the Dock."
        case .fullScreen: return "Opens in full screen, in a space of its own."
        case .now, .saved, .custom:
            let low = WindowViewDraft.smallestSize
            var text = "From \(low.width) \u{00D7} \(low.height) pt"
            if let high = draft.largestSize {
                text += " to \(high.width) \u{00D7} \(high.height) pt, the most this screen gives a window"
            }
            return text + "."
        }
    }

    #if DEBUG
        func changeForTesting(_ edit: (inout WindowViewDraft) -> Void) { change(edit) }
        func showPartForTesting(_ part: Part) {
            shownPart = part
            refresh()
        }
        var tabRowsShown: Int { tabRows.filter { !$0.row.isHidden }.count }
        var tabListHeight: Double { tabScrollHeight.constant }
    #endif
}
