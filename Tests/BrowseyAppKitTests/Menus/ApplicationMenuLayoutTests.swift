import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct ApplicationMenuLayoutTests {
    private func build(_ options: ApplicationMenuOptions = .init()) -> (BuiltApplicationMenu, MenuCommandRouter) {
        _ = NSApplication.shared
        let router = MenuCommandRouter()
        return (ApplicationMenuBuilder.build(target: router, options: options), router)
    }

    // (Zoom In, Zoom Out and Actual Size are left out; macOS adds its own Enter Full Screen)
    @Test func laysTheMenusOutTheWayAMacAppDoes() {
        let (built, _) = build()
        let main = built.menu

        #expect(
            main.items.map(\.title) == ["Browsey", "File", "Edit", "View", "Layout", "Go", "Window", "Help"])
        #expect(
            titles(submenu(main, "Browsey")) == [
                "About Browsey", "-", "Settings…", "-", "Empty Trash…", "-", "Services", "-", "Hide Browsey",
                "Hide Others", "Show All", "-", "Quit Browsey",
            ])
        #expect(
            titles(submenu(main, "File")) == [
                "New Window", "New Tab", "Duplicate Tab", "New Folder", "New Folder with Selection", "New File", "-",
                "Open", "Open With", "Open In",
                "Edit in Text Editor", "Quick Look", "Calculate Size", "Reveal in Folder", "Show Original", "-",
                "Rename", "Duplicate", "Aliases and Symbolic Links", "Move To…", "-",
                "Compress", "Extract", "Extract To…", "Convert Images…", "-",
                // The row of tag colors, a view of its own, and Tags… under it.
                "Tag Colors", "Tags…", "Remove All Tags", "-",
                "Share…", "Add to Favorites", "Open in Terminal", "Show in Finder", "-",
                // Delete Immediately…, the item ⌥ shows in Move to Trash's place.
                "Move to Trash", "Delete Immediately…", "Eject", "-",
                "Reopen Closed Tab",
                // Close Pane until synced, then Close Tab, the item ⌥ shows in its place.
                "Close Tab", "Close Tab", "Close Window",
            ])
        #expect(
            titles(submenu(main, "Edit")) == [
                "Undo", "Redo", "-", "Cut", "Copy", "Paste", "Move Items Here", "Select All", "Deselect All",
                "Invert Selection", "-", "Copy Path", "Copy Contents", "Paste as File", "-", "Copy to Other Pane",
                "Move to Other Pane", "-", "Add to Copied Items", "Add to Cut Items", "Remove from Clipboard",
                "Show Clipboard", "Clear Clipboard", "-", "Find Files…", "Show Last Search Results",
                "Advanced Search…", "Clear Search Conditions",
            ])
        #expect(
            titles(submenu(main, "View")) == [
                "as Icons", "as List", "as Compact List", "as Preview Grid", "as Preview Rows", "as Viewer", "Captions",
                "Background Behind Pictures", "Compare", "-", "Make Bigger",
                "Make Smaller",
                "Default Size", "Zoom to Fit", "-", "Group By", "Sort By", "Folders First", "Hidden Files",
                "Sidecar Files", "Columns", "-",
                "Show Filters", "Add Name to Filters", "Clear Filters", "Refresh",
                "-", "Hide Folder Tree", "Folder Tree", "Info Panel", "-", "Two Panes", "Panes", "-",
                "Customize Toolbar…", "Command Palette…",
            ])
        // Where in Browsey the items open, and what is done with the two panes, each a submenu so the File and View
        // menus fit a laptop's screen; Save as Template beside the Templates folder it adds to.
        #expect(
            titles(item(submenu(main, "File"), "Open In").submenu!) == [
                "Viewer", "New Tab", "New Window", "Other Pane",
            ])
        #expect(
            titles(item(submenu(main, "File"), "New File").submenu!) == [
                "Text File", "-", "Save as Template", "Open Templates Folder",
            ])
        #expect(
            titles(item(submenu(main, "View"), "Panes").submenu!) == [
                "Duplicate Pane", "Swap Panes", "Close Other Pane", "Make Panes Equal Width",
            ])
        #expect(
            titles(item(submenu(main, "View"), "Group By").submenu!) == [
                "None", "-", "Name", "Date Modified", "Date Created", "Date Last Opened", "Date Added", "Date Taken",
                "Size", "Kind", "Category",
                "Tags", "Folder", "-", "Reverse Group Order",
            ])
        // Each kind under a heading of its own; the tab views and window views come between Save and Manage.
        #expect(
            titles(submenu(main, "Layout")) == [
                "Folder View", "Remember View for This Folder", "Update Folder View", "Revert to Saved View",
                "Folder View Options…", "Reset Folder View", "Manage Folder Views…", "-",
                "Tab Views", "Save Tab View…", "Manage Tab Views…", "-",
                "Window Views", "Save Window View…", "Manage Window Views…",
            ])
        let headings = submenu(main, "Layout").items.filter(\.isSectionHeader).map(\.title)
        #expect(headings == ["Folder View", "Tab Views", "Window Views"])
        #expect(
            titles(submenu(main, "Go")) == [
                "Back", "Forward", "Enclosing Folder", "-", "Documents", "Desktop",
                "Downloads", "Home", "Library",
                "Macintosh HD", "Applications", "Trash", "-", "Go To…", "Go to Page…", "-",
                "Show This Folder in Other Pane",
                "Go to Other Pane’s Folder", "-", "Use as Tree Root",
            ])
        #expect(
            titles(submenu(main, "Window")) == [
                "Minimize", "Zoom", "-", "Show Previous Tab", "Show Next Tab", "Move Tab to New Window",
                "Merge All Windows", "-", "Switch to Other Pane", "-", "Bring All to Front",
            ])
        #expect(titles(submenu(main, "Help")) == ["Browsey Help", "Quick Reference"])
        // The system's own menus are the ones AppKit adds the services, the windows and the search field to.
        #expect(built.windowsMenu === submenu(main, "Window"))
        #expect(built.helpMenu === submenu(main, "Help"))
        #expect(built.servicesMenu === item(submenu(main, "Browsey"), "Services").submenu)
    }

    // The first five tab views, the ones that can have keys, are in the menu; the rest in More Tab Views.
    @Test func listsTheTabViewsTheFirstFiveWithTheirKeysAndTheRestInMore() {
        let entries = (1...7).map { SavedViewMenuEntry(id: "t\($0)", name: "Compare \($0)") }
        let (built, router) = build(.init(tabViews: entries))
        let menu = submenu(built.menu, "Layout")
        let shown = titles(menu)
        let start = shown.firstIndex(of: "Save Tab View…") ?? 0
        let expected: [String] =
            ["Save Tab View…"] + entries.prefix(5).map(\.name) + ["More Tab Views", "Manage Tab Views…"]
        #expect(Array(shown[start...(start + 7)]) == expected)
        let more = submenu(menu, "More Tab Views")
        #expect(titles(more) == ["Compare 6", "Compare 7"])
        #expect(item(more, "Compare 6").keyEquivalent == "")
        // Chosen there as in the menu: by the same item ids.
        #expect(item(more, "Compare 7").identifier?.rawValue == ApplicationMenu.tabViewItemID("t7"))
        #expect(item(more, "Compare 7").action == #selector(MenuCommandRouter.chooseMenuItem(_:)))
        // A tab isn't linked to the tab view it came from: none is checked.
        #expect(menu.items.allSatisfy { $0.state == .off })
        let first = item(menu, "Compare 1")
        #expect(first.keyEquivalent == "1")
        #expect(first.keyEquivalentModifierMask == [.option, .command])
        #expect(item(menu, "Compare 5").keyEquivalent == "5")
        var managed: [ViewsWindowPane] = []
        router.onManageViews = { managed.append($0) }
        router.choose(itemID: ApplicationMenu.manageTabViewsItemID)
        router.choose(itemID: ApplicationMenu.manageWindowViewsItemID)
        #expect(managed == [.tabViews, .windowViews])
    }

    // Two submenus list every window view, one opening it in a new window and one in place of this window: no ⌥
    // alternates and no More submenu.
    @Test func listsEveryWindowViewInTwoSubmenus() {
        let entries = (1...7).map { SavedViewMenuEntry(id: "w\($0)", name: "Work \($0)") }
        let (built, router) = build(.init(windowViews: entries))
        let menu = submenu(built.menu, "Layout")
        let shown = titles(menu)
        let start = shown.firstIndex(of: "Save Window View…") ?? 0
        let expected = [
            "Save Window View…", "Open Window View", "Open Window View in This Window", "Manage Window Views…",
        ]
        #expect(Array(shown[start...]) == expected)
        let open = submenu(menu, "Open Window View")
        let here = submenu(menu, "Open Window View in This Window")
        #expect(titles(open) == entries.map(\.name))
        #expect(titles(here) == entries.map(\.name))
        for item in open.items + here.items {
            #expect(!item.isAlternate)
            #expect(item.keyEquivalent == "")
            #expect(item.action == #selector(MenuCommandRouter.chooseMenuItem(_:)))
        }
        #expect(item(open, "Work 7").identifier?.rawValue == ApplicationMenu.windowViewItemID("w7"))
        #expect(item(here, "Work 7").identifier?.rawValue == ApplicationMenu.windowViewItemID("w7", inThisWindow: true))

        var opened: [String] = []
        router.onOpenWindowView = { id, _ in opened.append(id) }
        router.choose(itemID: ApplicationMenu.windowViewItemID("w2"))
        #expect(opened == ["w2"])
    }

    // With no window view saved, Layout has only Save Window View… and Manage Window Views….
    @Test func noWindowViewsNoSubmenus() {
        let shown = titles(submenu(build(.init()).0.menu, "Layout"))
        let start = shown.firstIndex(of: "Save Window View…") ?? 0
        #expect(Array(shown[start...]) == ["Save Window View…", "Manage Window Views…"])
    }

    // Five or fewer: no More submenu.
    @Test func fiveSavedViewsNeedNoMore() {
        let entries = (1...5).map { SavedViewMenuEntry(id: "v\($0)", name: "View \($0)") }
        let (built, _) = build(.init(tabViews: entries, windowViews: entries))
        let shown = titles(submenu(built.menu, "Layout"))
        #expect(!shown.contains("More Tab Views"))
    }

    // Each item has its own key or none: a key given to a window view and not to its "in This Window" leaves the
    // latter with none, and the reverse.
    @Test func eachWindowViewItemHasItsOwnKey() {
        let bindings = ShortcutCommands.resolve([
            "openWindowView1": ["Cmd+Shift+1"],
            "openWindowView2InThisWindow": ["Ctrl+Cmd+Option+2"],
            "openWindowView3": ["Ctrl+Cmd+3"], "openWindowView3InThisWindow": ["Ctrl+Cmd+Option+3"],
        ]).bindings
        let entries = (1...6).map { SavedViewMenuEntry(id: "w\($0)", name: "Work \($0)") }
        let (built, _) = build(.init(shortcuts: bindings, windowViews: entries))
        let layout = submenu(built.menu, "Layout")
        let open = submenu(layout, "Open Window View")
        let here = submenu(layout, "Open Window View in This Window")
        #expect(item(open, "Work 1").keyEquivalent == "1")
        #expect(item(open, "Work 1").keyEquivalentModifierMask == [.shift, .command])
        #expect(item(here, "Work 1").keyEquivalent == "")
        #expect(item(open, "Work 2").keyEquivalent == "")
        #expect(item(here, "Work 2").keyEquivalent == "2")
        #expect(item(here, "Work 2").keyEquivalentModifierMask == [.control, .option, .command])
        #expect(item(open, "Work 3").keyEquivalentModifierMask == [.control, .command])
        #expect(item(here, "Work 3").keyEquivalentModifierMask == [.control, .option, .command])
        #expect((open.items + here.items).allSatisfy { !$0.isAlternate })
        // Past the first five, no key.
        #expect(item(open, "Work 6").keyEquivalent == "")
        #expect(item(here, "Work 6").keyEquivalent == "")
    }

    // Rename leaves off Return while Return renames (as in Finder, so pressing Return in an open File menu confirms
    // the highlighted item instead of renaming) and shows F2 while Return shows the file in the viewer. The menu bar
    // never takes a key without ⌘ or ⌃: the window does, so a text field or a dialog keeps it.
    @Test func showsTheWindowsOwnKeysAndNeverTakesThem() throws {
        let file = { (action: ReturnKeyAction) in submenu(self.build(.init(returnKeyAction: action)).0.menu, "File") }
        #expect(accelerator(item(file(.rename), "Rename")) == nil)
        #expect(accelerator(item(file(.viewer), "Rename")) == "F2")
        let (built, _) = build(.init(shortcuts: ShortcutCommands.resolve(["copyToOtherPane": ["F5"]]).bindings))
        #expect(accelerator(item(submenu(built.menu, "Edit"), "Copy to Other Pane")) == "F5")
        for (key, code) in [("\r", UInt16(36)), (String(UnicodeScalar(UInt16(NSF5FunctionKey))!), UInt16(96))] {
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                    characters: key, charactersIgnoringModifiers: key, isARepeat: false, keyCode: code))
            #expect(!built.menu.performKeyEquivalent(with: event))
        }
        // No item anywhere in the menu bar carries a bare open-menu tracking key (Return, Space, Esc, Tab, arrows).
        func checkNoTrackingKeys(_ menu: NSMenu) {
            for entry in menu.items {
                if !entry.keyEquivalent.isEmpty {
                    let eq = MenuKeyEquivalent(key: entry.keyEquivalent, modifiers: entry.keyEquivalentModifierMask)
                    #expect(!eq.conflictsWithOpenMenuTracking, "item \(entry.title) conflicts with open-menu tracking")
                }
                if let sub = entry.submenu { checkNoTrackingKeys(sub) }
            }
        }
        checkNoTrackingKeys(built.menu)
    }

    // Delete Immediately is the item ⌥ shows in Move to Trash's place, as in Finder.
    @Test func deleteImmediatelyIsTheItemOptionShowsInMoveToTrashsPlace() {
        let file = submenu(build().0.menu, "File")
        let trash = item(file, "Move to Trash")
        let delete = item(file, "Delete Immediately…")
        #expect(!trash.isAlternate && delete.isAlternate)
        #expect(file.index(of: delete) == file.index(of: trash) + 1)
        #expect(accelerator(delete) == "Command+Alt+Backspace")
    }

    // File ▸ Aliases and Symbolic Links holds the six, each an item of its own whatever keys they are given: none is the one ⌥
    // shows in another's place, with no key on any or with keys that differ by ⌥ alone.
    @Test func theLinksAreOneSubmenuEachAnItemOfItsOwn() {
        var noKeys = ShortcutCommands.defaultBindings
        noKeys[.makeAlias] = []
        var optionApart = ShortcutCommands.defaultBindings
        optionApart[.makeSymbolicLink] = ["Ctrl+Cmd+Option+A"]
        optionApart[.makeAliasIn] = ["Ctrl+Cmd+Option+Shift+A"]
        for bindings in [ShortcutCommands.defaultBindings, noKeys, optionApart] {
            let links = submenu(
                submenu(build(ApplicationMenuOptions(shortcuts: bindings)).0.menu, "File"), "Aliases and Symbolic Links"
            )
            #expect(
                titles(links) == [
                    "Make Alias", "Make Alias In…", "-", "Make Symbolic Link", "Make Relative Symbolic Link",
                    "Make Symbolic Link In…", "Make Relative Symbolic Link In…",
                ])
            #expect(links.items.allSatisfy { !$0.isAlternate })
        }
        let links = submenu(submenu(build().0.menu, "File"), "Aliases and Symbolic Links")
        #expect(accelerator(item(links, "Make Alias")) == "Control+Command+A")
        #expect(accelerator(item(links, "Make Symbolic Link")) == nil)
        #expect(accelerator(item(submenu(build().0.menu, "File"), "Remove All Tags")) == "Control+0")
    }

    @Test func closeTabIsTheItemOptionShowsInClosePanesPlace() {
        let (built, _) = build()
        let file = submenu(built.menu, "File")
        let pane = flatten(file).first { $0.identifier?.rawValue == "closePane" }
        let tab = flatten(file).first { $0.identifier?.rawValue == "closeTab" }
        #expect(pane?.keyEquivalent == "w")
        #expect(pane?.keyEquivalentModifierMask == [.command])
        #expect(pane?.isAlternate == false)
        #expect(tab?.isAlternate == true)
        #expect(tab?.keyEquivalent == "w")
        #expect(tab?.keyEquivalentModifierMask == [.option, .command])
        // The alternate comes right after the item it stands in for.
        if let pane, let tab { #expect(file.index(of: tab) == file.index(of: pane) + 1) }
    }

    @Test func duplicatePaneIsAnItemOfItsOwnInThePanesSubmenuAfterTwoPanes() {
        let (built, _) = build()
        let view = submenu(built.menu, "View")
        let panes = flatten(view).first { $0.identifier?.rawValue == "toggleTwoPanes" }
        let duplicate = flatten(view).first { $0.identifier?.rawValue == "duplicatePane" }
        #expect(panes?.keyEquivalent == "\\")
        #expect(panes?.keyEquivalentModifierMask == [.command])
        // No key to begin with: an item of its own, never the one ⌥ shows in Two Panes' place.
        #expect(duplicate?.isAlternate == false)
        #expect(duplicate?.keyEquivalent == "")
        // The Panes submenu follows Two Panes, Duplicate Pane first in it.
        let panesItem = item(view, "Panes")
        if let panes { #expect(view.index(of: panesItem) == view.index(of: panes) + 1) }
        #expect(panesItem.submenu?.items.first === duplicate)
    }

    @Test func closeTabGivenAnotherKeyShowsAsAnItemOfItsOwn() {
        let bindings = ShortcutCommands.resolve(["closeTab": ["Cmd+Shift+J"]]).bindings
        let (built, _) = build(.init(shortcuts: bindings))
        let tab = flatten(submenu(built.menu, "File")).first { $0.identifier?.rawValue == "closeTab" }
        #expect(tab?.isAlternate == false)
        #expect(tab?.keyEquivalent == "j")
    }

    @Test func namesTheChosenTextEditorInFile() {
        let file = { (name: String?) in titles(submenu(self.build(.init(textEditorName: name)).0.menu, "File")) }
        #expect(file("Zed").contains("Edit in Zed"))
        #expect(file(nil).contains("Edit in Text Editor"))
    }

    @Test func namesTheStartupDiskInGoByItsName() {
        let go = { (name: String) in titles(submenu(self.build(.init(startupDiskName: name)).0.menu, "Go")) }
        #expect(go("Data").contains("Data"))
        #expect(!go("Data").contains("Macintosh HD"))
        #expect(titles(submenu(build().0.menu, "Go")).contains("Macintosh HD"))
    }

    @Test func namesTheAppItselfRatherThanItsPackage() {
        let (built, _) = build()
        let appMenu = submenu(built.menu, "Browsey")

        #expect(item(appMenu, "About Browsey").title == "About Browsey")
        #expect(item(appMenu, "Hide Browsey").action == #selector(NSApplication.hide(_:)))
        #expect(item(appMenu, "Hide Others").action == #selector(NSApplication.hideOtherApplications(_:)))
        #expect(item(appMenu, "Show All").action == #selector(NSApplication.unhideAllApplications(_:)))
        #expect(item(appMenu, "Quit Browsey").action == #selector(NSApplication.terminate(_:)))
        #expect(accelerator(item(appMenu, "Hide Browsey")) == "Command+H")
        #expect(accelerator(item(appMenu, "Hide Others")) == "Command+Alt+H")
        #expect(accelerator(item(appMenu, "Quit Browsey")) == "Command+Q")
        #expect(accelerator(item(appMenu, "Settings…")) == "Command+,")
        #expect(accelerator(item(appMenu, "Empty Trash…")) == "Command+Shift+Backspace")
    }

    // (the keys; the commands sent are checked in MenuCommandRouterTests)
    @Test func showsEachItemOnItsShortcut() {
        let (built, _) = build()
        let expected: [(String, String, String?, AppCommand)] = [
            ("File", "New Window", "Command+N", .newWindow),
            ("File", "New Tab", "Command+T", .newTab),
            ("File", "Duplicate Tab", nil, .duplicateTab),
            ("File", "New Folder", "Command+Shift+N", .newFolder),
            ("File", "New Folder with Selection", "Control+Command+N", .newFolderWithSelection),
            ("File", "Open", "Command+O", .openSelection),
            // Bare Space is left off NSMenuItem.keyEquivalent so pressing Space in an open menu confirms the
            // highlighted item instead of firing Open in Viewer.
            ("File > Open In", "Viewer", nil, .viewFile),
            ("File > Open In", "New Tab", "Control+Command+Down", .openSelectionInNewTab),
            ("File > Open In", "New Window", nil, .openSelectionInNewWindow),
            ("File > Open In", "Other Pane", "Command+Alt+Down", .openSelectionInOtherPane),
            ("File > New File", "Save as Template", nil, .saveAsTemplate),
            ("File", "Quick Look", "Command+Y", .quickLookSelection),
            ("File", "Reveal in Folder", "Command+Shift+R", .revealInFolder),
            ("File", "Show Original", "Command+Alt+R", .showOriginal),
            ("File", "Calculate Size", nil, .calculateSize),
            // Bare Return is left off Rename while Return renames so Return confirms whichever item is highlighted in
            // an open menu; F2 shows when Return opens the viewer.
            ("File", "Rename", nil, .renameSelection),
            ("File", "Edit in Text Editor", "Command+Shift+E", .editSelection),
            ("File", "Duplicate", "Command+D", .duplicateSelection),
            ("File > Aliases and Symbolic Links", "Make Alias", "Control+Command+A", .makeAlias),
            ("File > Aliases and Symbolic Links", "Make Alias In…", nil, .makeAliasIn),
            ("File > Aliases and Symbolic Links", "Make Symbolic Link", nil, .makeSymbolicLink),
            ("File > Aliases and Symbolic Links", "Make Relative Symbolic Link", nil, .makeRelativeSymbolicLink),
            ("File > Aliases and Symbolic Links", "Make Symbolic Link In…", nil, .makeSymbolicLinkIn),
            ("File > Aliases and Symbolic Links", "Make Relative Symbolic Link In…", nil, .makeRelativeSymbolicLinkIn),
            ("File", "Move To…", "Command+Shift+M", .moveSelection),
            ("File", "Add to Favorites", "Control+Command+T", .toggleFavorite),
            ("File", "Open in Terminal", "Command+Alt+T", .openInTerminal),
            ("File", "Show in Finder", nil, .showInFinder),
            ("File", "Move to Trash", "Command+Backspace", .trashSelection),
            ("File", "Delete Immediately…", "Command+Alt+Backspace", .deleteImmediately),
            ("File", "Eject", "Command+E", .ejectVolume),
            ("File", "Reopen Closed Tab", "Command+Shift+T", .reopenClosedTab),
            // Close Pane, named Close Tab until the menu is synced with a tab of two panes.
            ("File", "Close Tab", "Command+W", .closePane),
            ("File", "Close Window", "Command+Shift+W", .closeTab),
            ("Edit", "Cut", "Command+X", .editCut),
            ("Edit", "Copy", "Command+C", .editCopy),
            ("Edit", "Paste", "Command+V", .editPaste),
            ("Edit", "Paste as File", "Command+Shift+V", .pasteAsFile),
            ("Edit", "Copy to Other Pane", "Control+Alt+C", .copyToOtherPane),
            ("Edit", "Move to Other Pane", "Control+Alt+M", .moveToOtherPane),
            ("Edit", "Copy Path", "Command+Alt+C", .copyPath),
            ("Edit", "Copy Contents", "Command+Shift+C", .copyContents),
            ("Edit", "Select All", "Command+A", .editSelectAll),
            ("Edit", "Deselect All", "Command+Alt+A", .deselectAll),
            ("Edit", "Invert Selection", nil, .invertSelection),
            ("Edit", "Find Files…", "Command+F", .focusFileSearch),
            ("Edit", "Show Last Search Results", nil, .showLastSearchResults),
            ("View", "as Icons", "Command+1", .viewAsIcons),
            ("View", "as List", "Command+2", .viewAsDetails),
            ("View", "as Compact List", "Command+3", .viewAsList),
            // ⌘+ (⌘=, its other key, is the window's).
            ("View", "Make Bigger", "Command++", .increaseSize),
            ("View", "Make Smaller", "Command+-", .decreaseSize),
            ("View", "Default Size", "Command+0", .resetSize),
            ("View", "Zoom to Fit", "Command+9", .zoomToFit),
            ("View", "Folders First", nil, .toggleFoldersFirst),
            ("View", "Hidden Files", "Command+Shift+.", .toggleHiddenFiles),
            ("View", "Show Filters", "Command+Shift+F", .toggleFilterBar),
            ("View", "Add Name to Filters", nil, .togglePinFilter),
            ("View", "Clear Filters", nil, .clearFilters),
            ("View", "Info Panel", "Command+I", .toggleInfoPanel),
            ("View", "Two Panes", "Command+\\", .toggleTwoPanes),
            ("View > Panes", "Duplicate Pane", nil, .duplicatePane),
            ("View > Panes", "Swap Panes", "Command+U", .swapPanes),
            ("View > Panes", "Close Other Pane", nil, .closeOtherPane),
            ("View > Panes", "Make Panes Equal Width", nil, .equalizePanes),
            ("View", "Refresh", "Command+R", .refreshOrApplySearchSort),
            ("Go", "Back", "Command+[", .goBack),
            ("Go", "Forward", "Command+]", .goForward),
            ("Go", "Enclosing Folder", "Command+Up", .goEnclosingFolder),
            ("Go", "Documents", "Command+Shift+O", .goDocuments),
            ("Go", "Desktop", "Command+Shift+D", .goDesktop),
            ("Go", "Downloads", "Command+Alt+L", .goDownloads),
            ("Go", "Home", "Command+Shift+H", .goHomeRootTree),
            ("Go", "Library", nil, .goLibrary),
            ("Go", "Macintosh HD", nil, .goMacintoshHD),
            ("Go", "Applications", "Command+Shift+A", .goApplications),
            ("Go", "Trash", nil, .goTrash),
            ("Go", "Go To…", "Command+K", .openLocationSheet),
            ("Go", "Go to Page…", "Command+Alt+G", .goToPage),
            ("Go", "Use as Tree Root", nil, .rootTreeAtSelection),
            ("Window", "Show Previous Tab", "Control+Shift+Tab", .selectPreviousTab),
            ("Window", "Show Next Tab", "Control+Tab", .selectNextTab),
            ("Window", "Move Tab to New Window", nil, .moveTabToNewWindow),
            ("Window", "Merge All Windows", nil, .mergeAllWindows),
            ("Help", "Browsey Help", nil, .openHelp),
            ("Help", "Quick Reference", nil, .openKeyboardShortcuts),
        ]
        for (path, title, key, command) in expected {
            // "File > Open In": a menu of the menu bar, then a submenu of it.
            let names = path.components(separatedBy: " > ")
            let menu = names.dropFirst().reduce(submenu(built.menu, names[0])) { item($0, $1).submenu! }
            let found = item(menu, title)
            #expect(accelerator(found) == key, "\(title)")
            if title != "Close Window" {
                #expect(found.identifier?.rawValue == command.rawValue, "\(title)")
            }
        }
    }

    @Test func sortsFromTheSortBySubmenu() {
        let (built, _) = build()
        guard let sortMenu = item(submenu(built.menu, "View"), "Sort By").submenu else {
            Issue.record("Sort By has no submenu")
            return
        }
        let expected: [(String, AppCommand)] = [
            ("Name", .sortByName), ("Folder", .sortByFolder), ("Date Modified", .sortByModified),
            ("Date Created", .sortByCreated),
            ("Date Last Opened", .sortByLastOpened),
            ("Date Added", .sortByAdded), ("Date Taken", .sortByDateTaken), ("Size", .sortBySize),
            ("Kind", .sortByKind), ("Category", .sortByCategory), ("Tags", .sortByTags),
        ]
        #expect(titles(sortMenu) == expected.map(\.0))
        for (title, command) in expected {
            let found = item(sortMenu, title)
            #expect(found.identifier?.rawValue == command.rawValue)
            #expect(accelerator(found) == nil)
        }
    }

    // The preview views' captions, and what is behind pictures, each a submenu of View under the five views, with no keys
    // until one is chosen; the Viewer's filmstrip's captions under a Filmstrip heading of the Captions submenu.
    @Test func choosesThePreviewsCaptionsAndBackgroundFromTheirSubmenus() {
        let (built, _) = build()
        let view = submenu(built.menu, "View")
        let submenus: [(String, [(String, AppCommand?)])] = [
            (
                "Captions",
                [
                    ("Preview Grid", nil), ("None", .previewCaptionNone), ("Name", .previewCaptionName),
                    ("Details", .previewCaptionDetails),
                    ("Below", .previewCaptionsUnder), ("On Top", .previewCaptionsOver),
                    ("Filmstrip", nil), ("None", .filmstripCaptionNone), ("One Line", .filmstripCaptionsOneLine),
                    ("Two Lines", .filmstripCaptionsTwoLines),
                ]
            ),
            (
                "Background Behind Pictures",
                [
                    ("Window", .pictureBackgroundWindow), ("Neutral Gray", .pictureBackgroundNeutralGrey),
                    ("Black", .pictureBackgroundBlack),
                ]
            ),
            ("Sidecar Files", [("Show as Files", .sidecarsAsFiles), ("Fold into Pictures", .sidecarsFolded)]),
        ]
        for (name, expected) in submenus {
            guard let menu = item(view, name).submenu else {
                Issue.record("\(name) has no submenu")
                continue
            }
            #expect(titles(menu).filter { $0 != "-" && !$0.isEmpty } == expected.map(\.0))
            // By place, as the filmstrip's choices have the captions' titles; a heading sends nothing, the first named
            // by the menu's state for the view on screen.
            let items = menu.items.filter { !$0.isSeparatorItem && !$0.title.isEmpty }
            for (found, (title, command)) in zip(items, expected) {
                let id = title == "Preview Grid" ? PreviewOptionGroup.captionsHeadingID : command?.rawValue
                #expect(found.title == title)
                #expect(found.identifier?.rawValue == id, "\(title)")
                #expect(accelerator(found) == nil)
            }
        }
        // Right under the six views.
        let viewTitles = titles(view)
        let rows = viewTitles.firstIndex(of: "as Viewer") ?? 0
        #expect(
            Array(viewTitles[(rows + 1)...].prefix(4)) == [
                "Captions", "Background Behind Pictures", "Compare", "-",
            ])
        #expect(item(view, "Compare").identifier?.rawValue == AppCommand.compare.rawValue)
        #expect(accelerator(item(view, "Compare")) == "Control+Command+Y")
        #expect(item(view, "as Preview Grid").identifier?.rawValue == AppCommand.viewAsPreviewGrid.rawValue)
        #expect(!viewTitles.contains("Switch Preview Grid and Rows"))
    }

    @Test func givesEveryItemThatSendsACommandAnIDOfItsOwn() {
        let (built, _) = build()
        let items = flatten(built.menu)
        let ids = items.compactMap { $0.identifier?.rawValue }

        #expect(Set(ids).count == ids.count)
        for found in items where found.action == #selector(MenuCommandRouter.chooseMenuItem(_:)) {
            #expect(found.identifier != nil, "\(found.title)")
        }
    }

    @Test func hasAStateForEveryItemOfTheMenuThatSendsACommand() {
        let (built, _) = build()
        let states = ApplicationMenu.itemStates(.initial, window: .init(explorerFocused: true))
        let stateIDs = Set(states.map(\.id))
        for found in flatten(built.menu) where found.action == #selector(MenuCommandRouter.chooseMenuItem(_:)) {
            guard let id = found.identifier?.rawValue, id != "about", id != "settings",
                id != ApplicationMenu.manageTabViewsItemID, id != ApplicationMenu.manageWindowViewsItemID,
                id != ApplicationMenuBuilder.commandPaletteItemID, ApplicationMenu.windowViewItem(id) == nil,
                ApplicationMenu.tabViewItem(id) == nil
            else { continue }
            #expect(stateIDs.contains(id), "\(found.title)")
        }
    }

    @Test func showsTheKeysChosenInSettingsAndLeavesAKeyWithoutCommandOrControlToTheWindow() {
        let bindings = ShortcutCommands.resolve([
            "newTab": ["Cmd+Option+N"], "duplicateSelection": [], "quickLookSelection": ["Space", "Cmd+Y"],
            "showInFinder": ["F5", "Ctrl+Shift+R"],
        ]).bindings
        let (built, _) = build(.init(shortcuts: bindings))
        let file = submenu(built.menu, "File")

        #expect(accelerator(item(file, "New Tab")) == "Command+Alt+N")
        #expect(accelerator(item(file, "Duplicate")) == nil)
        // The menu takes the first key it can listen for; Space and F5 stay with the window.
        #expect(accelerator(item(file, "Quick Look")) == "Command+Y")
        #expect(accelerator(item(file, "Show in Finder")) == "Control+Shift+R")
        // Commands that were left alone keep their keys, and Copy is never changed.
        #expect(accelerator(item(file, "New Folder")) == "Command+Shift+N")
        #expect(accelerator(item(submenu(built.menu, "Edit"), "Copy")) == "Command+C")
    }

    // Undo and Redo, Favorites and the folder tree are one item each, whose title the sync sets; none is hidden.
    @Test func hasOneItemForEachCommandThatSaysTwoThings() {
        let bindings = ShortcutCommands.resolve(["toggleFavorite": ["Cmd+Shift+B"]]).bindings
        let (built, _) = build(.init(shortcuts: bindings))
        let items = flatten(built.menu)
        for (id, title, key) in [
            ("undo", "Undo", "Command+Z"), ("redo", "Redo", "Command+Shift+Z"),
            ("toggleFavorite", "Add to Favorites", "Command+Shift+B"),
            ("toggleFolderTree", "Hide Folder Tree", "Control+Command+S"),
        ] {
            let found = items.filter { $0.identifier?.rawValue.hasPrefix(id) == true }
            #expect(found.count == 1, "\(id)")
            #expect(found.first?.title == title)
            #expect(found.first.flatMap(accelerator) == key, "\(id)")
        }
        #expect(!items.contains { $0.isHidden })
    }

    private final class ChosenItems: NSObject {
        var ids: [String] = []
        @objc func choose(_ sender: NSMenuItem) { ids.append(sender.identifier?.rawValue ?? "") }
    }

    // ⌘+ is typed as ⇧⌘= on a US keyboard: the menu takes it, ⌘- and ⌘0, and leaves ⌘=, Make Bigger's other key, to
    // the window. The menu reads the press by the Mac's own layout, so this runs where it types = and - where the U.S.
    // layout does.
    @Test(
        .enabled("the Mac's keyboard layout puts the menu's keys elsewhere") {
            await MainActor.run { macTypesUSMenuKeys }
        })
    func theSizeItemsTakeTheirKeysAndLeaveCommandEqualsToTheWindow() throws {
        let (built, _) = build()
        let chosen = ChosenItems()
        for id in ["increaseSize", "decreaseSize", "resetSize"] {
            let item = try #require(built.itemsByID[id])
            item.target = chosen
            item.action = #selector(ChosenItems.choose(_:))
        }
        func press(_ code: UInt16, _ flags: CGEventFlags) throws -> Bool {
            built.menu.performKeyEquivalent(with: try systemKeyEvent(code, flags))
        }
        // The keys of =, - and 0.
        #expect(try press(24, [.maskCommand, .maskShift]))
        #expect(try press(27, [.maskCommand]))
        #expect(try press(29, [.maskCommand]))
        #expect(chosen.ids == ["increaseSize", "decreaseSize", "resetSize"])
        #expect(try !press(24, [.maskCommand]))
        #expect(chosen.ids.count == 3)
    }

    @Test func keysOnlyComeFromTheShortcutTable() {
        #expect(MenuKeyEquivalent.parse("Cmd+Shift+G") == MenuKeyEquivalent(key: "g", modifiers: [.command, .shift]))
        #expect(MenuKeyEquivalent.parse("Ctrl+Tab") == MenuKeyEquivalent(key: "\t", modifiers: [.control]))
        #expect(MenuKeyEquivalent.parse("Cmd+Plus") == MenuKeyEquivalent(key: "+", modifiers: [.command]))
        #expect(MenuKeyEquivalent.parse("Cmd+Backspace")?.key == "\u{8}")
        #expect(MenuKeyEquivalent.parse("Cmd+F5")?.key == String(Character(UnicodeScalar(UInt32(NSF5FunctionKey))!)))
        #expect(MenuKeyEquivalent.parse("?") == nil)
    }
}
