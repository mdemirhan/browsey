import Foundation

/// A window saved by name: how many tabs it opens, what each one opens with (a tab view, the settings it keeps of its
/// own, or nothing), which is in front, and the window's own settings, each kept only if checked.
public struct WindowView: Codable, Equatable, Sendable, NamedSavedView {
    /// What one of its tabs opens with.
    public enum Tab: Equatable, Sendable, ExpressibleByStringLiteral {
        /// A plain new tab, as New Tab opens it.
        case plain
        /// The tab view with this id; a plain new tab once it is removed.
        case tabView(String)
        /// Settings of its own, kept as a tab view keeps them, in the window view alone: a tab saved as it was.
        case own(TabViewKeeps)

        /// An id that is empty is no tab view, and settings that keep nothing are none.
        public init(_ tab: Tab) {
            switch tab {
            case .tabView(let id) where id.isEmpty: self = .plain
            case .own(let keeps) where keeps.isEmpty: self = .plain
            default: self = tab
            }
        }

        public init(stringLiteral id: String) { self = .tabView(id) }

        /// The tab view's id, for a tab opened with one.
        public var tabViewID: String? {
            if case .tabView(let id) = self { id } else { nil }
        }

        /// The settings of its own, for a tab that keeps them.
        public var ownKeeps: TabViewKeeps? {
            if case .own(let keeps) = self { keeps } else { nil }
        }

        /// As a window view's `tabs` holds it: `null`, a tab view's id, or `{"keeps": {…}}`.
        public var node: JSONNode {
            switch self {
            case .plain: .null
            case .tabView(let id): .string(id)
            case .own(let keeps): .object(["keeps": (try? JSONNode.of(keeps)) ?? .null])
            }
        }

        /// One of `tabs` read as `node` writes it; anything else is a plain new tab.
        public init(node: JSONNode) {
            if let id = node.string {
                self.init(.tabView(id))
            } else if let keeps = try? node.object?["keeps"]?.decode(TabViewKeeps.self) {
                self.init(.own(keeps))
            } else {
                self = .plain
            }
        }
    }

    /// A window's size: never its place on screen.
    public struct Size: Codable, Equatable, Sendable {
        public var width: Int
        public var height: Int

        public init(width: Int, height: Int) {
            self.width = width
            self.height = height
        }
    }

    /// A window that fills the screen, in place of a size.
    public enum Sizing: String, Codable, Sendable {
        /// Zoomed to the screen's room, as the window's green button with ⌥ does: the menu bar and the Dock stay.
        case maximized
        /// In full screen, a space of its own, as View ▸ Enter Full Screen puts it.
        case fullScreen
    }

    public var id: String
    public var name: String
    /// What each tab opens with, in order.
    public var tabs: [Tab]
    public var frontTab: Int
    /// Nil: a new window's size, as a new window has.
    public var size: Size?
    /// Maximized or full screen, in place of `size`; nil: neither.
    public var sizing: Sizing?
    /// Nil: as in the window it is opened from.
    public var folderTreeOpen: Bool?
    public var propertiesOpen: Bool?

    /// What makes sense is kept: at least one tab and at most the tab limit, the front tab one of them, a size of a
    /// window at least `minimumSize`, and no size with `sizing`.
    public init(
        id: String, name: String, tabs: [Tab], frontTab: Int = 0, size: Size? = nil, sizing: Sizing? = nil,
        folderTreeOpen: Bool? = nil, propertiesOpen: Bool? = nil
    ) {
        self.id = id
        self.name = name
        var tabs = Array(tabs.prefix(AppPreferenceLimits.openTabsLimit)).map(Tab.init)
        if tabs.isEmpty { tabs = [.plain] }
        self.tabs = tabs
        self.frontTab = tabs.indices.contains(frontTab) ? frontTab : 0
        self.sizing = sizing
        self.size =
            sizing != nil
            ? nil
            : size.map {
                Size(width: max($0.width, Self.minimumSize.width), height: max($0.height, Self.minimumSize.height))
            }
        self.folderTreeOpen = folderTreeOpen
        self.propertiesOpen = propertiesOpen
    }

    /// The smallest size kept: the smallest an explorer window can be made with one pane, which the window's own
    /// smallest size (`MainWindowController.minimumSize`) is made from. Two panes need more room; the window holds
    /// that itself.
    public static let minimumSize = Size(width: 760, height: 480)

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let tabs = (try? container.decode([JSONNode].self, forKey: .tabs))?.map(Tab.init(node:)) ?? []
        self.init(
            id: try container.decode(String.self, forKey: .id),
            name: try container.decode(String.self, forKey: .name),
            tabs: tabs,
            frontTab: (try? container.decode(Int.self, forKey: .frontTab)) ?? 0,
            size: try? container.decode(Size.self, forKey: .size),
            sizing: try? container.decode(Sizing.self, forKey: .sizing),
            folderTreeOpen: try? container.decode(Bool.self, forKey: .folderTreeOpen),
            propertiesOpen: try? container.decode(Bool.self, forKey: .propertiesOpen))
    }

    private enum CodingKeys: String, CodingKey {
        case id, name, tabs, frontTab, size, sizing, folderTreeOpen, propertiesOpen
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(name, forKey: .name)
        try container.encode(tabs.map(\.node), forKey: .tabs)
        try container.encode(frontTab, forKey: .frontTab)
        try container.encodeIfPresent(size, forKey: .size)
        try container.encodeIfPresent(sizing, forKey: .sizing)
        try container.encodeIfPresent(folderTreeOpen, forKey: .folderTreeOpen)
        try container.encodeIfPresent(propertiesOpen, forKey: .propertiesOpen)
    }

    /// What each tab opens with, as a tab view keeps it: its tab view's (nil for one that names no tab view in
    /// `tabViews`), its own, or nil for a plain new tab.
    public func resolvedTabs(in tabViews: [TabView]) -> [TabViewKeeps?] {
        tabs.map { tab in
            switch tab {
            case .plain: nil
            case .tabView(let id): SavedViewNames.index(id: id, in: tabViews).map { tabViews[$0].keeps }
            case .own(let keeps): keeps
            }
        }
    }

    /// A size held between `minimumSize` and `visible`, the room the screen gives a window (no upper limit when
    /// nil). A screen smaller than `minimumSize` still gives `minimumSize`, as a window can't be made smaller.
    public static func held(_ size: Size, within visible: Size?) -> Size {
        let high = visible ?? Size(width: Int.max, height: Int.max)
        return Size(
            width: min(max(size.width, minimumSize.width), max(minimumSize.width, high.width)),
            height: min(max(size.height, minimumSize.height), max(minimumSize.height, high.height)))
    }
}

/// The rules of the window views: their references to tab views, and reading them.
public enum WindowViews {
    /// The commands that open the first window views in the list (Window View 1 to 5), in order.
    public static let slotCommands: [ShortcutCommandID] = [
        .openWindowView1, .openWindowView2, .openWindowView3, .openWindowView4, .openWindowView5,
    ]

    /// The commands that open the same five in place of the window the menu acts on, in order.
    public static let inThisWindowSlotCommands: [ShortcutCommandID] = [
        .openWindowView1InThisWindow, .openWindowView2InThisWindow, .openWindowView3InThisWindow,
        .openWindowView4InThisWindow, .openWindowView5InThisWindow,
    ]

    /// Which window view in the list a command opens in a new window, from 0; nil for any other command.
    public static func slot(of command: ShortcutCommandID) -> Int? {
        slotCommands.firstIndex(of: command)
    }

    /// Which window view in the list a command opens in place of the window, from 0; nil for any other command.
    public static func inThisWindowSlot(of command: ShortcutCommandID) -> Int? {
        inThisWindowSlotCommands.firstIndex(of: command)
    }

    /// The window views that open a tab with the tab view `id`.
    public static func using(_ id: String, in views: [WindowView]) -> [WindowView] {
        views.filter { view in view.tabs.contains { $0.tabViewID?.utf16.elementsEqual(id.utf16) == true } }
    }

    /// `views` with every tab that opened with the tab view `id` made a plain new tab: what is left once it is
    /// removed.
    public static func forgetting(_ id: String, in views: [WindowView]) -> [WindowView] {
        views.map { view in
            var view = view
            view.tabs = view.tabs.map { tab in tab.tabViewID?.utf16.elementsEqual(id.utf16) == true ? .plain : tab }
            return view
        }
    }

    // MARK: In the file

    /// The preference the file keeps the tabs with settings of their own in, by window view: `{"<id>": [null,
    /// {"keeps": {…}}, …]}`, a place for each tab. They are kept out of the window views' `tabs`, where they are `null`,
    /// so a 3.1 or 3.2 release, which reads a tab only as a tab view's id and writes back what it can't read as `null`,
    /// opens them as plain new tabs and writes this preference back as it was read, as it does every one it doesn't
    /// know: nothing is lost.
    public static let ownTabsKey = "windowViewTabs"

    /// The preferences, as written, with each window view's tabs that keep settings of their own moved out of its
    /// `tabs` into `ownTabsKey`.
    public static func movingOwnTabsOut(of preferences: JSONNode) -> JSONNode {
        guard var record = preferences.object, let views = record[PreferenceKey.windowViews.rawValue]?.array else {
            return preferences
        }
        var own: [String: JSONNode] = [:]
        let written = views.map { view -> JSONNode in
            guard var fields = view.object, let id = fields["id"]?.string, let tabs = fields["tabs"]?.array,
                tabs.contains(where: { $0.object != nil })
            else { return view }
            own[id] = .array(tabs.map { $0.object == nil ? .null : $0 })
            fields["tabs"] = .array(tabs.map { $0.object == nil ? $0 : .null })
            return .object(fields)
        }
        record[PreferenceKey.windowViews.rawValue] = .array(written)
        record[ownTabsKey] = own.isEmpty ? nil : .object(own)
        return .object(record)
    }

    /// The preferences, as read, with the tabs `ownTabsKey` keeps put back in their window views' `tabs`: each only
    /// where that tab is `null` still, as a release that doesn't know them may have changed the window view since.
    public static func movingOwnTabsIn(to preferences: JSONNode) -> JSONNode {
        guard var record = preferences.object, let own = record.removeValue(forKey: ownTabsKey)?.object else {
            return preferences
        }
        guard let views = record[PreferenceKey.windowViews.rawValue]?.array else { return .object(record) }
        record[PreferenceKey.windowViews.rawValue] = .array(
            views.map { view -> JSONNode in
                guard var fields = view.object, let id = fields["id"]?.string, let kept = own[id]?.array,
                    let tabs = fields["tabs"]?.array
                else { return view }
                fields["tabs"] = .array(
                    tabs.enumerated().map { index, tab in
                        tab == .null && kept.indices.contains(index) && kept[index].object != nil ? kept[index] : tab
                    })
                return .object(fields)
            })
        return .object(record)
    }

    /// Window views from a file, kept as far as they make sense: one with no id, an id or a name another has, or no
    /// name is left out, as are those past `SavedViewNames.limit`. What is left of each is as `WindowView`'s reading
    /// keeps it.
    public static func sanitize(_ value: JSONNode?) -> [WindowView] {
        guard let candidates = value?.array else { return [] }
        var views: [WindowView] = []
        for candidate in candidates {
            guard var view = try? candidate.decode(WindowView.self), !view.id.isEmpty,
                SavedViewNames.index(id: view.id, in: views) == nil
            else { continue }
            view.name = SavedViewNames.clean(view.name)
            guard !view.name.isEmpty, SavedViewNames.index(named: view.name, in: views) == nil else { continue }
            views.append(view)
            if views.count == SavedViewNames.limit { break }
        }
        return views
    }
}
