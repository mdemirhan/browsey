// Checks the window views' rules and the names of saved views: what is read back, their tabs' tab views and their own
// settings, how the file keeps those, the sizes kept, and names unique ignoring case and accents
import Foundation
import Testing

@testable import BrowseyFoundation

struct WindowViewsTests {
    static let compare = TabView(id: "t1", name: "Compare", keeps: TabViewKeeps(panes: 2))
    static let newest = TabView(
        id: "t2", name: "Newest", keeps: TabViewKeeps(pane: PaneKeeps(view: FolderViewKeeps(foldersFirst: false))))

    @Test func everyPartIsReadBackAsWritten() throws {
        let view = WindowView(
            id: "w1", name: "Research", tabs: ["t1", .plain, "t2"], frontTab: 2,
            size: WindowView.Size(width: 1440, height: 900), folderTreeOpen: true, propertiesOpen: false)
        #expect(WindowViews.sanitize(try JSONNode.of([view])) == [view])
    }

    @Test func whatMakesNoSenseIsMadeSenseOf() {
        // No tabs is one plain tab; past the tab limit is cut; a front tab past the end is the first.
        #expect(WindowView(id: "w", name: "W", tabs: []).tabs == [.plain])
        let many = WindowView(id: "w", name: "W", tabs: Array(repeating: "t1", count: 30), frontTab: 29)
        #expect(many.tabs.count == AppPreferenceLimits.openTabsLimit)
        #expect(many.frontTab == 0)
        #expect(WindowView(id: "w", name: "W", tabs: [""]).tabs == [.plain])
        // A size is never smaller than a window can be.
        #expect(
            WindowView(id: "w", name: "W", tabs: [.plain], size: .init(width: 10, height: 10)).size
                == WindowView.minimumSize)
    }

    @Test func aDamagedListKeepsWhatMakesSense() throws {
        let json = """
            [
              {"id": "w1", "name": "Research", "tabs": ["t1", null, 7]},
              {"id": "w1", "name": "Same id", "tabs": []},
              {"id": "w2", "name": "RESEARCH", "tabs": []},
              {"id": "w3", "name": " ", "tabs": []},
              {"id": "w4", "tabs": []},
              {"id": "w5", "name": "Review", "frontTab": "first", "size": {"width": "wide"}, "folderTreeOpen": 1}
            ]
            """
        let views = WindowViews.sanitize(try JSONNode.parse(Data(json.utf8)))
        #expect(views.map(\.id) == ["w1", "w5"])
        #expect(views[0].tabs == ["t1", .plain, .plain])
        #expect(views[1].tabs == [.plain])
        #expect(views[1].frontTab == 0 && views[1].size == nil && views[1].folderTreeOpen == nil)
    }

    @Test func aTabsTabViewIsFoundByIdAndOneRemovedIsAPlainTab() {
        let view = WindowView(id: "w", name: "W", tabs: ["t1", .plain, "gone", "t2"])
        #expect(
            view.resolvedTabs(in: [Self.compare, Self.newest]) == [Self.compare.keeps, nil, nil, Self.newest.keeps])
    }

    @Test func removingATabViewNamesTheWindowViewsThatUseItAndLeavesThemPlainTabs() {
        let research = WindowView(id: "w1", name: "Research", tabs: ["t1", "t2"])
        let review = WindowView(id: "w2", name: "Review", tabs: ["t2"])
        #expect(WindowViews.using("t1", in: [research, review]).map(\.id) == ["w1"])
        let left = WindowViews.forgetting("t1", in: [research, review])
        #expect(left.map(\.tabs) == [[.plain, "t2"], ["t2"]])
        // Renaming changes nothing in them: they name it by its id.
        #expect(WindowViews.using("t2", in: left).count == 2)
    }

    // MARK: Tabs kept as they are

    static let pictures = TabViewKeeps(
        panes: 2, includeHidden: false, left: PaneKeeps(folder: "/Users/demo/Pictures"),
        right: PaneKeeps(folder: "/Users/demo/Desktop", view: FolderViewKeeps(view: .details)))

    @Test func aTabsOwnSettingsAreReadBackAsWrittenAndOnesThatKeepNothingAreAPlainTab() throws {
        let view = WindowView(id: "w1", name: "Research", tabs: [.own(Self.pictures), "t1", .plain])
        #expect(WindowViews.sanitize(try JSONNode.of([view])) == [view])
        #expect(WindowView(id: "w", name: "W", tabs: [.own(TabViewKeeps())]).tabs == [.plain])
        let json =
            #"[{"id": "w", "name": "W", "tabs": [{"keeps": {}}, {"keeps": 3}, {"other": 1}, {"keeps": {"panes": 1}}]}]"#
        let read = WindowViews.sanitize(try JSONNode.parse(Data(json.utf8)))
        #expect(read[0].tabs == [.plain, .plain, .plain, .own(TabViewKeeps(panes: 1))])
        // Its own settings are what it opens with; they name no tab view, so removing one leaves them.
        #expect(view.resolvedTabs(in: [Self.compare]) == [Self.pictures, Self.compare.keeps, nil])
        #expect(WindowViews.using("t1", in: [view]).count == 1)
        #expect(WindowViews.forgetting("t1", in: [view])[0].tabs == [.own(Self.pictures), .plain, .plain])
    }

    /// The state file's preferences as written, and the state read back from them.
    static func written(_ views: [WindowView]) throws -> [String: JSONNode] {
        var preferences = AppPreferences.defaults()
        preferences.windowViews = views
        return try #require(try AppState(preferences: preferences).fileNode().object?["preferences"]?.object)
    }

    static func read(_ preferences: [String: JSONNode]) -> AppState {
        AppStateReader.read(.object(["preferences": .object(preferences)]), defaults: .defaults())
    }

    // The file keeps a tab's own settings apart from its window view's tabs, where they are null: a 3.1 or 3.2 release
    // opens them as plain new tabs and writes the apart ones back as it read them, as it does every preference it
    // doesn't know. This one puts them back.
    @Test func theFileKeepsATabsOwnSettingsApartAndReadsThemBack() throws {
        let research = WindowView(id: "w1", name: "Research", tabs: ["t1", .own(Self.pictures), .plain])
        let plain = WindowView(id: "w2", name: "Plain", tabs: ["t1"])
        let file = try Self.written([research, plain])
        let views = try #require(file["windowViews"]?.array)
        #expect(views[0].object?["tabs"] == .array([.string("t1"), .null, .null]))
        #expect(views[1].object?["tabs"] == .array([.string("t1")]))
        let apart = try #require(file[WindowViews.ownTabsKey]?.object)
        #expect(Set(apart.keys) == ["w1"])
        #expect(apart["w1"] == .array([.null, Research.tab(Self.pictures), .null]))
        let state = Self.read(file)
        #expect(state.preferences?.windowViews == [research, plain])
        #expect(state.unknownPreferences[WindowViews.ownTabsKey] == nil)
        // With no tab kept as it is, there is nothing apart.
        #expect(try Self.written([plain])[WindowViews.ownTabsKey] == nil)
    }

    enum Research {
        static func tab(_ keeps: TabViewKeeps) -> JSONNode { WindowView.Tab.own(keeps).node }
    }

    // An earlier release changed the window views in between: what it changed stays as it left it, and what is apart
    // for a tab it set to something else, or a window view it removed, is dropped at the next write.
    @Test func whatAnEarlierReleaseChangedInBetweenStaysAsItLeftIt() throws {
        var file = try Self.written([
            WindowView(id: "w1", name: "Research", tabs: [.own(Self.pictures), .own(Self.pictures)]),
            WindowView(id: "gone", name: "Gone", tabs: [.own(Self.pictures)]),
        ])
        // The earlier release: tab 2 given a tab view, a tab added, "Gone" removed.
        file["windowViews"] = .array([
            .object(["id": .string("w1"), "name": .string("Research"), "tabs": .array([.null, .string("t1"), .null])])
        ])
        let state = Self.read(file)
        let views = try #require(state.preferences?.windowViews)
        #expect(views.map(\.tabs) == [[.own(Self.pictures), "t1", .plain]])
        let again = try #require(try state.fileNode().object?["preferences"]?.object)
        #expect(Set(try #require(again[WindowViews.ownTabsKey]?.object).keys) == ["w1"])
    }

    // As It Is Now keeps every row of Tab View Options: the panes, the divider, hidden files, and in each pane its
    // folder, every setting and line, Follow, Text, search results and filters.
    @Test func asItIsKeepsEveryRow() throws {
        var state = TabViewDraftTests.tab(["/a", "/b"], split: 0.3)
        state.panes[1].viewer = PaneViewer(follows: true, editing: false)
        let keeps = TabViewDraft.asItIs(state, columnWidth: 1009)
        #expect(keeps.panes == 2 && keeps.includeHidden == false && keeps.divider == .share(0.3))
        for (pane, folder) in [(keeps.left, "/a"), (keeps.right, "/b")] {
            let pane = try #require(pane)
            #expect(pane.folder == DiskPath(folder))
            #expect(pane.viewerFollows != nil && pane.viewerEditing != nil && pane.viewerText != nil)
            #expect(pane.searchResults != nil && pane.filters != nil && pane.pictureTools != nil)
            #expect(pane.pointerTool != nil && pane.rawFiles != nil)
            #expect(pane.view.view != nil && pane.view.sort != nil && pane.view.groupBy != nil)
            #expect(pane.view.foldersFirst != nil && pane.view.columns != nil && pane.sizes != nil)
        }
        #expect(keeps.left?.opensViewer == nil && keeps.right?.opensViewer == true)
        // One pane: no divider.
        let one = TabViewDraft.asItIs(TabViewDraftTests.tab(["/a"]), columnWidth: 1009)
        #expect(one.panes == 1 && one.divider == nil && one.pane?.folder == "/a")
    }

    // A tab as it is, applied to another, is that tab again: every pane setting As It Is Now keeps is given, so a
    // window view's tab not shown yet is saved as it will be. From a pane in the Viewer to one in a view of a folder,
    // and back.
    @Test func aTabAsItIsAppliedToAnotherIsThatTabAgain() {
        var shown = TabViewDraftTests.tab(["/a"])
        shown.panes[0].settings.setView(.viewer, closingTo: .icons)
        shown.panes[0].viewerInPlace = true
        var kept = TabViewDraftTests.tab(["/b", "/c"], split: 0.3)
        kept.panes[0].settings.setView(.details)
        kept.panes[0].filters.isShown = true
        kept.panes[0].viewerText.fontSize += 2
        kept.panes[0].pictureTools.histogram = true
        kept.panes[0].pictureTools.pointer = .zoom
        kept.panes[0].rawFiles = RawFilesOptions(savedEdits: true)
        kept.panes[1].searchResults.view = .list
        for (from, to) in [(shown, kept), (kept, shown)] {
            let keeps = TabViewDraft.asItIs(to, columnWidth: 1009)
            let applied = TabViews.applying(keeps, to: from, columnWidth: 1009).tab
            #expect(TabViewDraft.asItIs(applied, columnWidth: 1009) == keeps)
        }
    }

    // A pane in the Viewer as a tab view applied leaves it (its view the one under the Viewer) shows in Tab View Options
    // in the Viewer, closing to that view, where the settings edited keep no view.
    @Test func aPaneLeftInTheViewerShowsInItWhenItsSettingsAreEdited() {
        var state = TabViewDraftTests.tab(["/a"])
        state.panes[0].settings.setView(.list)
        state.panes[0].viewerInPlace = true
        let draft = TabViewDraft(
            tab: state, columnWidth: 1009, editing: TabView(id: "", name: "", keeps: TabViewKeeps(panes: 1)))
        #expect(draft.active.values.view == .viewer && draft.active.values.viewerClosesTo == .list)
    }

    // A saved tab keeps what it waits to take, read back as written; one that keeps nothing, or can't be read, waits for
    // nothing, and a file saved without it reads as before. A new window started from the tab doesn't take it.
    @Test func aSavedTabKeepsWhatItWaitsToTake() throws {
        var preferences = AppPreferences.defaults()
        let tab = OpenTabPreference(
            path: "/Users/demo", treeRootPath: "/Users/demo", favoritePath: nil, viewMode: .icons,
            searchViewMode: .details, sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true,
            favoritesExpanded: true, locationsExpanded: true)
        var waiting = tab
        waiting.keepsWaiting = Self.pictures
        preferences.openTabs = [tab, waiting]
        let file = try AppState(preferences: preferences).fileNode()
        let tabs = try #require(file.object?["preferences"]?.object?["openTabs"]?.array)
        #expect(tabs[0].object?["keepsWaiting"] == nil && tabs[1].object?["keepsWaiting"] != nil)
        let read = try #require(AppStateReader.read(file, defaults: .defaults()).preferences)
        #expect(read.openTabs.map(\.keepsWaiting) == [nil, Self.pictures])
        #expect(
            OpenTabPreference(
                path: nil, treeRootPath: nil, favoritePath: nil, viewMode: .icons, searchViewMode: .details,
                sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true, favoritesExpanded: true,
                locationsExpanded: true, keepsWaiting: TabViewKeeps()
            ).keepsWaiting == nil)
        #expect(read.openTabs[1].activePaneAlone.keepsWaiting == nil)
        // Damaged: the tab is kept, waiting for nothing.
        guard case .object(var top) = file, case .object(var prefs)? = top["preferences"],
            case .array(var saved)? = prefs["openTabs"], case .object(var second) = saved[1]
        else { throw CancellationError() }
        second["keepsWaiting"] = .string("nonsense")
        saved[1] = .object(second)
        prefs["openTabs"] = .array(saved)
        top["preferences"] = .object(prefs)
        let damaged = try #require(AppStateReader.read(.object(top), defaults: .defaults()).preferences)
        #expect(damaged.openTabs.count == 2 && damaged.openTabs[1].keepsWaiting == nil)
    }

    // Each window's own session keeps what its tabs wait to take, as the preferences' tabs do, read back from the file.
    @Test func eachWindowsSessionKeepsWhatItsTabsWaitToTake() throws {
        let tab = OpenTabPreference(
            path: "/Users/demo", treeRootPath: "/Users/demo", favoritePath: nil, viewMode: .icons,
            searchViewMode: .details, sortBy: .name, sortDirection: .asc, includeHidden: false, foldersFirst: true,
            favoritesExpanded: true, locationsExpanded: true)
        var waiting = tab
        waiting.keepsWaiting = Self.pictures
        var session = AppPreferences.defaults().windowSession
        session.openTabs = [tab, waiting]
        let window = StoredExplorerWindow(id: "w", bounds: .default, session: session)
        let file = try AppState(preferences: .defaults(), windows: [window]).fileNode()
        let read = AppStateReader.read(file, defaults: .defaults())
        #expect(read.windows?.first?.session.openTabs.map(\.keepsWaiting) == [nil, Self.pictures])
    }

    // Each tab's pop-up: As It Is Now where the window has that tab, Its Own Settings where it keeps others, and None;
    // each choice is kept while another is chosen.
    @Test func eachTabOffersItAsItIsNowItsOwnSettingsAndNone() {
        let now = TabViewKeeps(panes: 1, pane: PaneKeeps(folder: "/a"))
        let edited = TabViewKeeps(panes: 1)
        var draft = WindowViewDraft(
            tabsNow: [now], front: 0, size: .init(width: 900, height: 600), folderTreeOpen: true,
            propertiesOpen: false)
        #expect(draft.tabs == [.own(now)])
        #expect(draft.choices(at: 0) == [.asItIsNow, .plain] && draft.choice(at: 0) == .asItIsNow)
        draft.setOwnSettings(0, edited)
        #expect(draft.choices(at: 0) == [.asItIsNow, .ownSettings, .plain] && draft.choice(at: 0) == .ownSettings)
        draft.setTab(0, to: .plain)
        #expect(draft.tabs == [.plain] && draft.choices(at: 0) == [.asItIsNow, .ownSettings, .plain])
        draft.setTab(0, to: .ownSettings)
        #expect(draft.tabs == [.own(edited)])
        draft.setTab(0, to: .asItIsNow)
        #expect(draft.tabs == [.own(now)])
        draft.setTab(0, to: .tabView("t1"))
        #expect(draft.tabs == ["t1"] && draft.choice(at: 0) == .tabView("t1"))
        // Settings that keep nothing change nothing.
        draft.setOwnSettings(0, TabViewKeeps())
        #expect(draft.tabs == ["t1"])
        // A tab past the window's: None alone, and new ones are None; a tab taken away takes its settings with it.
        draft.setTabCount(2)
        #expect(draft.choices(at: 1) == [.plain] && draft.tabs[1] == .plain)
        draft.setTab(1, to: .asItIsNow)
        #expect(draft.tabs[1] == .plain)
        draft.setTab(0, to: .ownSettings)
        draft.setTabCount(1)
        draft.setTabCount(2)
        #expect(draft.choices(at: 0).contains(.ownSettings) && draft.tabs[1] == .plain)
    }

    // A window view edited over a window: a tab kept as it is shows its own settings, and As It Is Now is the tab of
    // that window at its place.
    @Test func aWindowViewEditedShowsEachTabsOwnSettings() {
        let saved = WindowView(id: "w", name: "W", tabs: [.own(Self.pictures), .own(Self.pictures), "t1"])
        let now = TabViewKeeps(panes: 1)
        let draft = WindowViewDraft(
            editing: saved, tabsNow: [now], sizeNow: .init(width: 900, height: 600), folderTreeOpen: true,
            propertiesOpen: false)
        #expect(draft.choice(at: 0) == .ownSettings && draft.choices(at: 0) == [.asItIsNow, .ownSettings, .plain])
        #expect(draft.choices(at: 1) == [.ownSettings, .plain])
        #expect(draft.choice(at: 2) == .tabView("t1") && draft.choices(at: 2) == [.plain])
        #expect(draft.windowView(id: "w").tabs == saved.tabs)
    }

    @Test func theListNamesATabKeptAsItIsByItsFolders() {
        let view = WindowView(id: "w", name: "W", tabs: [.own(Self.pictures), .own(TabViewKeeps(panes: 2)), "t1", "x"])
        #expect(
            SavedViewText.parts(view, tabViews: [Self.compare])
                == ["4 tabs", "1: Pictures, Desktop", "2: its own settings", "3: Compare", "4: New tab"])
    }

    @Test(
        arguments: [
            (1440, 900, 1512, 945, 1440, 900),
            (3000, 2000, 1512, 945, 1512, 945),
            (200, 100, 1512, 945, 760, 480),
            (1440, 900, 300, 200, 760, 480),
        ])
    func aSizeIsHeldToTheScreen(
        width: Int, height: Int, roomWidth: Int, roomHeight: Int, heldWidth: Int, heldHeight: Int
    ) {
        let held = WindowView.held(
            .init(width: width, height: height), within: .init(width: roomWidth, height: roomHeight))
        #expect(held == WindowView.Size(width: heldWidth, height: heldHeight))
    }

    // A size typed in Window View Options is held between the smallest an explorer window can be and the screen's
    // room, as it is typed and when it starts.
    @Test func aSizeTypedIsHeldBetweenTheSmallestWindowAndTheScreen() {
        #expect(WindowView.minimumSize == WindowView.Size(width: 760, height: 480))
        var draft = WindowViewDraft(
            tabsNow: [], front: 0, size: .init(width: 2000, height: 1400), folderTreeOpen: true, propertiesOpen: false,
            largestSize: .init(width: 1512, height: 945))
        #expect(draft.customSize == WindowView.Size(width: 1512, height: 945))
        draft.customSize.width = 100
        draft.customSize.height = 99_999
        #expect(draft.customSize == WindowView.Size(width: 760, height: 945))
        draft.customSize = .init(width: 1000, height: 700)
        #expect(draft.customSize == WindowView.Size(width: 1000, height: 700))
        draft.keepsSize = true
        draft.sizeChoice = .custom
        #expect(draft.windowView(id: "w").size == WindowView.Size(width: 1000, height: 700))
        // With no screen known, only the smallest holds.
        var free = WindowViewDraft(
            tabsNow: [], front: 0, size: .init(width: 900, height: 600), folderTreeOpen: true, propertiesOpen: false)
        free.customSize.width = 5000
        #expect(free.customSize.width == 5000)
        // A screen smaller than the smallest window still gives the smallest.
        let tiny = WindowViewDraft(
            tabsNow: [], front: 0, size: .init(width: 900, height: 600), folderTreeOpen: true, propertiesOpen: false,
            largestSize: .init(width: 600, height: 400))
        #expect(tiny.customSize == WindowView.minimumSize)
    }

    // Maximized or full screen is kept in place of a size, read back as written, and said in the list.
    @Test func maximizedAndFullScreenAreKeptInPlaceOfASize() throws {
        let full = WindowView(
            id: "w", name: "W", tabs: [.plain], size: .init(width: 1000, height: 700), sizing: .fullScreen)
        #expect(full.size == nil && full.sizing == .fullScreen)
        let data = try JSONEncoder().encode(full)
        #expect(try JSONDecoder().decode(WindowView.self, from: data) == full)
        let unknown = Data(#"{"id": "w", "name": "W", "tabs": [null], "sizing": "huge"}"#.utf8)
        #expect(try JSONDecoder().decode(WindowView.self, from: unknown).sizing == nil)
        #expect(SavedViewText.parts(full, tabViews: []).contains("Full screen"))

        var draft = WindowViewDraft(
            editing: full, sizeNow: .init(width: 900, height: 600), folderTreeOpen: true,
            propertiesOpen: false)
        #expect(draft.keepsSize && draft.sizeChoice == .fullScreen)
        draft.sizeChoice = .maximized
        #expect(draft.windowView(id: "w").sizing == .maximized && draft.windowView(id: "w").size == nil)
        draft.sizeChoice = .custom
        #expect(draft.windowView(id: "w").sizing == nil && draft.windowView(id: "w").size == draft.customSize)
        draft.keepsSize = false
        #expect(draft.windowView(id: "w").sizing == nil && draft.windowView(id: "w").size == nil)
    }

    // MARK: Names

    @Test func namesAreUniqueIgnoringCaseAndHowAnAccentIsStored() {
        let views = [TabView(id: "t1", name: "Caf\u{E9}", keeps: TabViewKeeps(panes: 1))]
        #expect(SavedViewNames.index(named: "CAFE\u{301}", in: views) == 0)
        #expect(SavedViewNames.index(named: "  caf\u{E9} ", in: views) == 0)
        #expect(
            SavedViewNames.renameRefusal("cafe\u{301}", id: "t2", in: views, kind: "tab view")
                == "There\u{2019}s already a tab view called \u{201C}Caf\u{E9}\u{201D}.")
        // Its own name, in another case, is no refusal.
        #expect(SavedViewNames.renameRefusal("CAF\u{C9}", id: "t1", in: views, kind: "tab view") == nil)
    }

    @Test func aNameIsTrimmedComposedAndCut() {
        #expect(SavedViewNames.clean("  cafe\u{301} ") == "caf\u{E9}")
        #expect(SavedViewNames.clean(String(repeating: "a", count: 100)).utf16.count == SavedViewNames.nameLimit)
    }

    @Test func savingUnderANameReplacesItAndPastTheLimitAddsNothing() {
        let first = TabView(id: "t1", name: "Compare", keeps: TabViewKeeps(panes: 2))
        let again = TabView(id: "t1", name: "compare", keeps: TabViewKeeps(panes: 1))
        #expect(SavedViewNames.saving(again, in: [first]) == [again])
        let full = (0..<SavedViewNames.limit).map {
            TabView(id: "t\($0)", name: "V\($0)", keeps: TabViewKeeps(panes: 1))
        }
        #expect(SavedViewNames.saving(TabView(id: "x", name: "New", keeps: .init(panes: 1)), in: full) == full)
    }

    @Test func aCopyGetsTheFirstNameNoOtherHas() {
        let views = [
            TabView(id: "t1", name: "Compare", keeps: TabViewKeeps(panes: 2)),
            TabView(id: "t2", name: "Compare copy", keeps: TabViewKeeps(panes: 2)),
        ]
        #expect(SavedViewNames.copyName(of: "Compare", in: views) == "Compare copy 2")
        #expect(SavedViewNames.copyName(of: "Other", in: views) == "Other copy")
        // A name at the limit is cut before its suffix, so copies never share a name.
        let long = String(repeating: "x", count: SavedViewNames.nameLimit)
        let first = SavedViewNames.copyName(of: long, in: [TabView]())
        let longViews = [TabView(id: "t", name: first, keeps: .init(panes: 1))]
        let second = SavedViewNames.copyName(of: long, in: longViews)
        #expect(second.hasSuffix(" copy 2") && second.utf16.count == SavedViewNames.nameLimit)
    }

    @Test func theLimitsNoticesSayWhatIsKeptAndHowToGoOn() {
        #expect(SavedViewNames.limitTitle(kind: "tab views") == "Too Many Tab Views")
        #expect(SavedViewNames.limitTitle(kind: "window views") == "Too Many Window Views")
        #expect(
            SavedViewNames.saveLimitMessage(kind: "window views", name: "Work", count: 20)
                == "Browsey keeps up to 20 window views, and you have 20. To save \u{201C}Work\u{201D}, remove one "
                + "you no longer use, or save over one by choosing its name from the list.")
        #expect(
            SavedViewNames.duplicateLimitMessage(kind: "tab views", count: 20, copies: 1)
                == "Browsey keeps up to 20 tab views, and you have 20. Remove one you no longer use to make room "
                + "for the copy.")
        #expect(
            SavedViewNames.duplicateLimitMessage(kind: "tab views", count: 20, copies: 3)
                == "Browsey keeps up to 20 tab views, and you have 20. Remove some you no longer use to make room "
                + "for the copies.")
        #expect(
            SavedViewNames.duplicateLimitMessage(kind: "tab views", count: 18, copies: 3)
                == "Browsey keeps up to 20 tab views. You have 18, so 2 more copies fit, and 3 are selected. "
                + "Remove some you no longer use, or select fewer.")
        #expect(
            SavedViewNames.duplicateLimitMessage(kind: "tab views", count: 19, copies: 2)
                == "Browsey keeps up to 20 tab views. You have 19, so 1 more copy fits, and 2 are selected. "
                + "Remove some you no longer use, or select fewer.")
    }

    @Test func severalAreCopiedEachAfterItsOwnAndNoneWhenTheyDontFit() {
        let views = ["A", "B", "A copy"].map { TabView(id: $0, name: $0, keeps: TabViewKeeps(panes: 1)) }
        var next = 0
        let result = SavedViewNames.duplicating(["A copy", "A"], in: views) {
            next += 1
            return "new\(next)"
        }
        #expect(result.views.map(\.name) == ["A", "A copy 2", "B", "A copy", "A copy copy"])
        #expect(result.copies == ["new1", "new2"])
        let full = (0..<(SavedViewNames.limit - 1)).map {
            TabView(id: "t\($0)", name: "V\($0)", keeps: TabViewKeeps(panes: 1))
        }
        #expect(SavedViewNames.duplicating(["t0", "t1"], in: full) { "x" }.views == full)
        #expect(SavedViewNames.duplicating(["t0"], in: full) { "x" }.views.count == SavedViewNames.limit)
    }

    @Test func rowsMovedTogetherKeepTheirOrder() {
        let list = ["a", "b", "c", "d", "e"]
        #expect(SavedViewNames.moving(list, rows: [1, 3], to: 0) == (["b", "d", "a", "c", "e"], 0))
        #expect(SavedViewNames.moving(list, rows: [0, 2], to: 5) == (["b", "d", "e", "a", "c"], 3))
        #expect(SavedViewNames.moving(list, rows: [0, 4], to: 2) == (["b", "a", "e", "c", "d"], 1))
        #expect(SavedViewNames.moving(list, rows: [1], to: 2).views == list)
        #expect(SavedViewNames.moving(list, rows: [9], to: 0).views == list)
    }
}
