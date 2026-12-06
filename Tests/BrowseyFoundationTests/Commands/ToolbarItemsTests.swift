import Testing

@testable import BrowseyFoundation

struct ToolbarItemsTests {
    static func list(_ names: [String]) -> JSONNode { .array(names.map(JSONNode.string)) }

    static func sanitized(_ names: [String]) -> [String] {
        ToolbarItems.sanitizeTopItems(list(names)).map(\.rawValue)
    }

    static let defaults = ToolbarItems.defaultTopItems

    @Test func keepsATopToolbarsOrderTheFixedItemsWhereverTheyWerePut() {
        let customized = [
            "search", "back", "folderView", "topSeparator", "sort", "title", "topSeparator", "clipboard", "view",
        ]
        #expect(Self.sanitized(customized) == customized)
        #expect(ToolbarItems.sanitizeTopItems(Self.list(Self.defaults.map(\.rawValue))) == Self.defaults)
    }

    @Test func dropsItemsThatAreUnknownOrRepeated() {
        #expect(
            Self.sanitized([
                "back", "title", "title", "back", "leftSeparator", "nonsense", "search", "openSelection", "clipboard",
                "folderView", "search",
            ]) == ["back", "title", "search", "openSelection", "clipboard", "folderView"])
    }

    @Test func putsAFixedItemThatAListIsMissingAtTheEnd() {
        #expect(Self.sanitized(["search", "back", "title"]) == ["search", "back", "title"])
        #expect(Self.sanitized(["back", "view"]) == ["back", "view", "title", "search"])
        #expect(ToolbarItems.sanitizeTopItems(.null).map(\.rawValue) == ["title", "search"])
    }

    // View Options is gone (its items are in the Sort and View Mode menus): a toolbar saved with it loses it, and one
    // saved as the default it was in is today's default.
    @Test func dropsViewOptionsSavedByAnEarlierVersion() {
        #expect(Self.sanitized(["back", "viewOptions", "title", "search"]) == ["back", "title", "search"])
        let withViewOptions = Self.defaults.map(\.rawValue).flatMap { $0 == "twoPanes" ? ["viewOptions", $0] : [$0] }
        #expect(ToolbarItems.sanitizeTopItems(Self.list(withViewOptions)) == Self.defaults)
        let beforeFilters = withViewOptions.filter { $0 != "filters" }
        #expect(ToolbarItems.sanitizeTopItems(Self.list(beforeFilters)) == Self.defaults)
    }

    // The clipboard and Undo History buttons can be taken off, and stay off; a new toolbar has the clipboard's only,
    // and the Undo History button is one to add.
    @Test func letsTheClipboardAndUndoHistoryButtonsBeTakenOff() {
        #expect(
            Self.sanitized(["back", "title", "search", "folderView"]) == ["back", "title", "search", "folderView"])
        #expect(
            Self.sanitized(["title", "undoHistory", "search", "folderView"]) == [
                "title", "undoHistory", "search", "folderView",
            ])
        #expect(Self.defaults.contains(.clipboard))
        #expect(!Self.defaults.contains(.undoHistory))
        let palette = ToolbarItems.paletteItems(excluding: [.title, .search, .folderView])
        for id in [ToolbarItemID.clipboard, .undoHistory, .undo, .redo] {
            #expect(palette.contains(id), "\(id)")
        }
    }

    // While the toolbar is short of room, these stay as long as the items that can't be taken off.
    @Test func keepsTheClipboardAndUndoHistoryButtonsWhileRoomIsShort() {
        let high = ToolbarItems.definitions.filter(\.highPriority).map(\.id)
        #expect(high == [.title, .clipboard, .undoHistory, .search, .compactSearch])
    }

    @Test func preservesRepeatableSeparatorItemsWhileStillDedupingNormalItems() {
        #expect(
            Self.sanitized([
                "topSeparator", "back", "topSeparator", "back", "title", "clipboard", "search", "folderView",
            ]) == ["topSeparator", "back", "topSeparator", "title", "clipboard", "search", "folderView"])
    }

    // A space with nothing to divide isn't drawn: at either end, or right after another.
    @Test func dropsSeparatorsLeftWithNothingToDivide() {
        #expect(
            ToolbarItems.withoutIdleSeparators([
                .topSeparator, .back, .topSeparator, .topSeparator, .title, .view, .topSeparator, .sort, .search,
                .topSeparator,
            ]) == [.back, .topSeparator, .title, .view, .topSeparator, .sort, .search])
        #expect(ToolbarItems.withoutIdleSeparators([.topSeparator]) == [])
    }

    @Test func offersEveryItemThatCanBeTakenOffSoEachCanBePutBack() {
        let palette = ToolbarItems.paletteItems(excluding: [])
        let alwaysThere: Set<ToolbarItemID> = [.title, .search]
        for id in ToolbarItems.ids where !alwaysThere.contains(id) {
            #expect(palette.contains(id), "\(id)")
        }
    }

    @Test func offersEveryItemTheToolbarDoesNotHoldAndTheSpaceAlways() {
        let palette = ToolbarItems.paletteItems(excluding: Self.defaults)
        // The space comes last, where the system puts its own; Search sits beside Compact Search.
        #expect(palette.last == .topSeparator)
        let all = ToolbarItems.paletteItems(excluding: [])
        #expect(all.firstIndex(of: .compactSearch) == all.firstIndex(of: .search).map { $0 + 1 })
        #expect(palette.contains(.refresh))
        for id in Self.defaults where id != .topSeparator {
            #expect(!palette.contains(id), "\(id)")
        }
        #expect(ToolbarItems.paletteItems(excluding: Self.defaults + [.topSeparator]).contains(.topSeparator))
    }

    @Test func offersTheAppsOwnButtonsAndTheNewFileActions() {
        let names = [
            "title", "newTab", "quickLook", "showInFinder", "theme", "settings", "help", "clipboard", "folderView",
            "search",
        ]
        #expect(Self.sanitized(names) == names)
    }

    @Test func givesEveryButtonACommandToRunApartFromTheOnesTheToolbarDrawsItself() {
        let drawnByTheToolbar: Set<ToolbarItemID> = [
            .back, .forward, .up, .view, .viewMenu, .sort, .groupBy, .title, .clipboard, .undoHistory, .search,
            .compactSearch, .foldersFirst, .hidden, .infoPanel, .theme, .topSeparator, .folderTreeOptions,
        ]
        let withoutCommand = ToolbarItems.ids.filter { ToolbarItems.definition($0).commandType == nil }
        #expect(withoutCommand.filter { !drawnByTheToolbar.contains($0) } == [])
    }

    // Compact Search is the search field folded: a toolbar holding it needs no Search, holds one of the two, and the
    // one dragged in beside the other takes its place.
    @Test func compactSearchStandsInForSearch() {
        #expect(
            Self.sanitized(["title", "compactSearch", "folderView"]) == ["title", "compactSearch", "folderView"])
        #expect(
            Self.sanitized(["compactSearch", "title", "search", "folderView"]) == [
                "compactSearch", "title", "folderView",
            ])
        #expect(
            Self.sanitized(["search", "title", "compactSearch", "folderView"]) == ["search", "title", "folderView"])
        #expect(ToolbarItems.paletteItems(excluding: Self.defaults).contains(.compactSearch))
        let both: [ToolbarItemID] = [.title, .search, .compactSearch, .folderView]
        #expect(
            ToolbarItems.replacingTheOtherSearch(both, previous: [.title, .search, .folderView])
                == [.title, .compactSearch, .folderView])
        #expect(
            ToolbarItems.replacingTheOtherSearch(both, previous: [.title, .compactSearch, .folderView])
                == [.title, .search, .folderView])
        #expect(ToolbarItems.replacingTheOtherSearch([.title, .search], previous: []) == [.title, .search])
    }

    @Test func theCatalogNamesEachItemOnce() {
        #expect(Set(ToolbarItems.ids).count == ToolbarItems.ids.count)
        #expect(ToolbarItems.definitions.filter(\.allowDuplicates).map(\.id) == [.topSeparator])
        #expect(ToolbarItems.definitions.filter(\.topRequired).map(\.id) == [.title, .search])
        #expect(ToolbarItems.definition(.undo).shortcutCommand == .undo)
        #expect(ToolbarItems.definition(.redo).commandType == .redo)
        #expect(ToolbarItems.definition(.editSelection).tooltipLabel == "Edit in Text Editor")
        #expect(ToolbarItems.definition(.help).tooltipLabel == "Browsey Help")
        #expect(ToolbarItems.definition(.trashSelection).shortcutCommand == .trashSelection)
        #expect(ToolbarItems.definition(.copySelection).shortcutCommand == .copy)
    }
}
