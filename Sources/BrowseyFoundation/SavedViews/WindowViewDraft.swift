import Foundation

/// Window View Options as it is being filled in: the tabs and what each opens with, the tab in front, and the window's
/// own settings, each kept only if checked. `windowView(id:)` is what Save saves.
public struct WindowViewDraft: Equatable, Sendable {
    /// What a tab's pop-up offers, but for the tab views themselves, which follow.
    public enum TabChoice: Equatable, Sendable {
        /// The window's tab at that place as it is now, all of it.
        case asItIsNow
        /// The settings the tab keeps of its own: as the window view being edited keeps them, or as Edit… left them.
        case ownSettings
        /// A plain new tab.
        case plain
        case tabView(String)
    }

    /// The Size row's choices.
    public enum SizeChoice: Equatable, Sendable {
        /// The window's size now.
        case now
        /// What the window view being edited keeps.
        case saved
        /// A width and height typed in.
        case custom
        /// Zoomed to the screen's room.
        case maximized
        /// In full screen.
        case fullScreen
    }

    public var name: String
    /// The window view being edited; nil for a new one.
    public var editingID: String?
    /// What each tab opens with.
    public private(set) var tabs: [WindowView.Tab]
    /// The window's tabs as they are now, all of each, in order: what As It Is Now keeps.
    public let tabsNow: [TabViewKeeps]
    /// The settings each tab last kept of its own, by place, where they aren't the tab as it is now: the window view's
    /// being edited, or Edit…'s. Kept while the tab's pop-up is set to something else, so they can be chosen again.
    public private(set) var ownSettings: [Int: TabViewKeeps]
    public var front: Int {
        didSet { front = min(max(0, front), tabs.count - 1) }
    }
    public var keepsSize: Bool
    public var sizeChoice: SizeChoice
    public let sizeNow: WindowView.Size
    public let savedSize: WindowView.Size?
    /// A width and height typed in, held between the smallest a window can be and `largestSize`.
    public var customSize: WindowView.Size {
        didSet { customSize = held(customSize) }
    }
    /// The room the screen gives a window: the largest size that can be typed in. Nil: no limit known.
    public let largestSize: WindowView.Size?
    public var keepsFolderTree: Bool
    public var folderTreeOpen: Bool
    public var keepsInfoPanel: Bool
    public var propertiesOpen: Bool

    /// A new window view, from a window: its tabs, each as it is now (`tabsNow`), the one in front, its size and panels
    /// as they are. Nothing of the window's own is kept to begin with: what isn't checked comes from the window it is
    /// opened from.
    public init(
        tabsNow: [TabViewKeeps], front: Int, size: WindowView.Size, folderTreeOpen: Bool, propertiesOpen: Bool,
        largestSize: WindowView.Size? = nil
    ) {
        name = ""
        editingID = nil
        self.tabsNow = Array(tabsNow.prefix(AppPreferenceLimits.openTabsLimit))
        ownSettings = [:]
        let tabs = self.tabsNow.map { WindowView.Tab(.own($0)) }
        self.tabs = tabs.isEmpty ? [.plain] : tabs
        self.front = min(max(0, front), self.tabs.count - 1)
        keepsSize = false
        sizeChoice = .now
        sizeNow = size
        savedSize = nil
        self.largestSize = largestSize
        customSize = WindowView.held(size, within: largestSize)
        keepsFolderTree = false
        self.folderTreeOpen = folderTreeOpen
        keepsInfoPanel = false
        self.propertiesOpen = propertiesOpen
    }

    /// A window view being edited: what it keeps, over the window it is edited from, whose tabs are `tabsNow`.
    public init(
        editing view: WindowView, tabsNow: [TabViewKeeps] = [], sizeNow: WindowView.Size, folderTreeOpen: Bool,
        propertiesOpen: Bool, largestSize: WindowView.Size? = nil
    ) {
        name = view.name
        editingID = view.id
        tabs = view.tabs
        self.tabsNow = Array(tabsNow.prefix(AppPreferenceLimits.openTabsLimit))
        var own: [Int: TabViewKeeps] = [:]
        for (index, tab) in view.tabs.enumerated() { own[index] = tab.ownKeeps }
        ownSettings = own
        front = view.frontTab
        keepsSize = view.size != nil || view.sizing != nil
        switch view.sizing {
        case .maximized?: sizeChoice = .maximized
        case .fullScreen?: sizeChoice = .fullScreen
        case nil: sizeChoice = view.size == nil ? .now : .saved
        }
        self.sizeNow = sizeNow
        savedSize = view.size
        self.largestSize = largestSize
        customSize = WindowView.held(view.size ?? sizeNow, within: largestSize)
        keepsFolderTree = view.folderTreeOpen != nil
        self.folderTreeOpen = view.folderTreeOpen ?? folderTreeOpen
        keepsInfoPanel = view.propertiesOpen != nil
        self.propertiesOpen = view.propertiesOpen ?? propertiesOpen
    }

    /// The smallest size a window can be.
    public static var smallestSize: WindowView.Size { WindowView.minimumSize }

    /// `size` held between `smallestSize` and `largestSize`.
    public func held(_ size: WindowView.Size) -> WindowView.Size { WindowView.held(size, within: largestSize) }

    /// As many tabs as `count` (1 to the tab limit): the first ones keep what they open with, new ones are plain tabs.
    /// The settings of a tab taken away go with it.
    public mutating func setTabCount(_ count: Int) {
        let count = min(max(1, count), AppPreferenceLimits.openTabsLimit)
        if count < tabs.count {
            tabs.removeLast(tabs.count - count)
            ownSettings = ownSettings.filter { $0.key < count }
        } else {
            tabs += Array(repeating: .plain, count: count - tabs.count)
        }
        front = min(front, count - 1)
    }

    /// What tab `index`'s pop-up offers before the tab views: As It Is Now where the window has that tab, its own
    /// settings where it keeps some that aren't the tab as it is now, and a plain new tab.
    public func choices(at index: Int) -> [TabChoice] {
        var choices: [TabChoice] = []
        if tabsNow.indices.contains(index) { choices.append(.asItIsNow) }
        if let own = ownSettings[index], own != now(index) { choices.append(.ownSettings) }
        return choices + [.plain]
    }

    /// What tab `index`'s pop-up shows chosen.
    public func choice(at index: Int) -> TabChoice {
        guard tabs.indices.contains(index) else { return .plain }
        switch tabs[index] {
        case .plain: return .plain
        case .tabView(let id): return .tabView(id)
        case .own(let keeps): return keeps == now(index) ? .asItIsNow : .ownSettings
        }
    }

    /// Tab `index` opens with what its pop-up offers: the tab as it is now, its own settings, nothing, or a tab view.
    public mutating func setTab(_ index: Int, to choice: TabChoice) {
        guard tabs.indices.contains(index) else { return }
        switch choice {
        case .asItIsNow:
            guard let keeps = now(index) else { return }
            tabs[index] = WindowView.Tab(.own(keeps))
        case .ownSettings:
            guard let keeps = ownSettings[index] else { return }
            tabs[index] = WindowView.Tab(.own(keeps))
        case .plain: tabs[index] = .plain
        case .tabView(let id): tabs[index] = WindowView.Tab(.tabView(id))
        }
    }

    /// Tab `index` opens with `keeps`, as Edit… left them; nothing is changed for settings that keep nothing.
    public mutating func setOwnSettings(_ index: Int, _ keeps: TabViewKeeps) {
        guard tabs.indices.contains(index), !keeps.isEmpty else { return }
        tabs[index] = .own(keeps)
        ownSettings[index] = keeps
    }

    /// The window's tab at `index` as it is now; nil past its tabs.
    private func now(_ index: Int) -> TabViewKeeps? {
        tabsNow.indices.contains(index) ? tabsNow[index] : nil
    }

    /// The size Save keeps; nil while Size isn't checked.
    public var sizeKept: WindowView.Size? {
        guard keepsSize else { return nil }
        switch sizeChoice {
        case .now: return sizeNow
        case .saved: return savedSize ?? sizeNow
        case .custom: return customSize
        case .maximized, .fullScreen: return nil
        }
    }

    /// Maximized or full screen, as Save keeps it; nil while Size isn't checked or is a size.
    public var sizingKept: WindowView.Sizing? {
        guard keepsSize else { return nil }
        switch sizeChoice {
        case .maximized: return .maximized
        case .fullScreen: return .fullScreen
        case .now, .saved, .custom: return nil
        }
    }

    /// What Save saves, under `id`.
    public func windowView(id: String) -> WindowView {
        WindowView(
            id: id, name: SavedViewNames.clean(name), tabs: tabs, frontTab: front, size: sizeKept, sizing: sizingKept,
            folderTreeOpen: keepsFolderTree ? folderTreeOpen : nil,
            propertiesOpen: keepsInfoPanel ? propertiesOpen : nil)
    }
}

extension SavedViewText {
    /// What a window view keeps, a part for each: "3 tabs", "1: Compare", "2: New tab", "3: Pictures, Desktop",
    /// "Size 1440 × 900".
    public static func parts(_ view: WindowView, tabViews: [TabView]) -> [String] {
        var parts = [view.tabs.count == 1 ? "1 tab" : "\(view.tabs.count) tabs"]
        for (index, tab) in view.tabs.enumerated() {
            parts.append("\(index + 1): \(tabName(tab, tabViews: tabViews))")
        }
        if view.frontTab > 0 { parts.append("Tab \(view.frontTab + 1) in front") }
        if let size = view.size { parts.append("Size \(size.width) \u{00D7} \(size.height)") }
        switch view.sizing {
        case .maximized?: parts.append("Maximized")
        case .fullScreen?: parts.append("Full screen")
        case nil: break
        }
        if let tree = view.folderTreeOpen { parts.append(tree ? "Folder tree shown" : "Folder tree hidden") }
        if let info = view.propertiesOpen { parts.append(info ? "Info panel shown" : "Info panel hidden") }
        return parts
    }

    /// A window view's tab, as the list says it: its tab view's name, the folders it keeps of its own ("Pictures,
    /// Desktop"), "its own settings" where it keeps none, or "New tab".
    public static func tabName(_ tab: WindowView.Tab, tabViews: [TabView]) -> String {
        switch tab {
        case .plain: return "New tab"
        case .tabView(let id): return SavedViewNames.index(id: id, in: tabViews).map { tabViews[$0].name } ?? "New tab"
        case .own(let keeps):
            let folders = keeps.folders.map { NodePath.basename($0) }
            return folders.isEmpty ? "its own settings" : folders.joined(separator: ", ")
        }
    }
}
