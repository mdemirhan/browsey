// The menu bar while one of its menus is open: macOS makes the open menu's own window the key window, and the menu
// goes on acting on the window it was opened from
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct OpenMenuFocusTests {
        /// The key and main windows AppKit reports, as the test sets them: a test process can't be the active app with
        /// a key window, so `KeyboardFocus` reads these, and the menu bar's own lookups run as they do in the app.
        @MainActor
        private final class Focus {
            var key: NSWindow?
            var main: NSWindow?

            init() { KeyboardFocus.windows = { [unowned self] in (key, main) } }

            /// Puts AppKit's back; every test that makes one calls it as it ends.
            func end() { KeyboardFocus.windows = KeyboardFocus.appKitWindows }

            /// `window` takes the keyboard, as AppKit says it and the notification tells.
            func makeKey(_ window: NSWindow, main: NSWindow? = nil) {
                key = window
                if let main { self.main = main }
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            }
        }

        /// Lets the main queue run what the notifications queued (the menu's refresh once a window has lost the
        /// keyboard), before what follows reads the menu.
        private func drainMainQueue() async {
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        }

        /// A window as an open menu's is: at the menus' level.
        private static func menuWindow() -> NSWindow {
            let window = makeOffscreenWindow()
            window.level = .popUpMenu
            return window
        }

        /// A panel on screen, as Quick Look's or the Info panel's own window, which can be key but not main.
        private final class ShownPanel: NSPanel {
            override var isVisible: Bool { true }
            override var canBecomeMain: Bool { false }
        }

        /// A window minimized into the app's icon, which AppKit still counts as visible.
        private final class InTheAppsIcon: NSWindow {
            override var isVisible: Bool { true }
            override var isMiniaturized: Bool { true }
        }

        /// What the window shows as the menu is opened.
        enum Shown: String, CaseIterable, CustomTestStringConvertible {
            case nothingSelected, fileSelected, folderSelected, twoPanes, viewer, textFieldEditing
            var testDescription: String { rawValue }
        }

        private struct Opened {
            let harness: ExplorerHarness
            let tab: MainWindowController
            let window: NSWindow
            let menu: MainMenu
        }

        /// The application menu as the app builds it, with its own lookup of the window with the keyboard, over the
        /// harness's tab, which has the keyboard.
        private func open(_ focus: Focus) async throws -> Opened {
            let harness = try ExplorerHarness.windowless()
            try harness.keepWriteOperations()
            let (tab, _) = try await harness.openList()
            // The Trash the window reads is its own, so Empty Trash doesn't change with this Mac's Trash while the
            // menus are compared. A read of the real one still on its way is dropped as older.
            tab.trashIsEmptyReader = { false }
            tab.refreshTrashState()
            #expect(await waitUntil { tab.trashIsEmpty == false })
            let window = try #require(tab.window)
            focus.makeKey(window, main: window)
            let menu = MainMenu(windows: harness.windows)
            menu.build()
            menu.router.currentEvent = { nil }
            menu.observeFocus()
            harness.windows.onMenuState = { [weak menu] id, state in menu?.sync.setWindowState(windowID: id, state) }
            return Opened(harness: harness, tab: tab, window: window, menu: menu)
        }

        private func select(_ names: [String], _ tab: MainWindowController) throws {
            let paths = try names.map { name in try #require(tab.content.listed.first { $0.name == name }?.path) }
            tab.content.select(paths: paths)
            tab.content.focusList()
        }

        private func show(_ shown: Shown, _ opened: Opened) async throws {
            let tab = opened.tab
            switch shown {
            case .nothingSelected:
                tab.content.select(paths: [])
                tab.content.focusList()
            case .fileSelected:
                try select(["note.txt"], tab)
            case .folderSelected:
                try select(["Alpha"], tab)
            case .twoPanes:
                tab.perform(.toggleTwoPanes)
                #expect(await waitUntil { tab.showsTwoPanes })
                try select(["note.txt"], tab)
            case .viewer:
                try select(["note.txt"], tab)
                tab.perform(.viewAsViewer)
                // Once the file's text is shown: the size commands are then the text's.
                #expect(await waitUntil { tab.menuState.viewMode == .viewer && tab.menuState.fileShowsText })
            case .textFieldEditing:
                try select(["note.txt"], tab)
                tab.perform(.renameSelection)
                #expect(await waitUntil { tab.isTextFieldEditing })
            }
            opened.menu.sync.setWindowState(windowID: tab.windowID, tab.menuState)
        }

        /// Every item of every menu with an id: whether it is on, as AppKit asks as the menu opens and as the menu last
        /// set it, and its title.
        private func itemStates(_ menu: MainMenu) throws -> [String: String] {
            let built = try #require(menu.built)
            var states: [String: String] = [:]
            for (id, item) in built.itemsByID {
                states[id] = "\(menu.router.validateMenuItem(item)) \(item.isEnabled) \(item.title)"
            }
            return states
        }

        private func expectSame(_ before: [String: String], _ after: [String: String], _ what: String) {
            for (id, state) in before where after[id] != state {
                Issue.record("\(id) was “\(state)” and is “\(after[id] ?? "gone")” \(what)")
            }
        }

        /// What a file selected in the list turns on across the menus, and what stays on whatever is selected.
        private static let onForASelectedFile: [AppCommand] = [
            .openSelection, .renameSelection, .duplicateSelection, .makeAlias, .trashSelection, .editCopy, .editCut,
            .copyPath, .shareSelection, .editTags, .newFolder, .newTab, .duplicateTab, .newWindow, .editSelectAll,
            .viewAsIcons, .viewAsList, .goDesktop, .toggleTwoPanes, .toggleInfoPanel, .toggleFolderTree,
        ]

        // The bug this guards: with the File menu open, every command of the window was dimmed in it, New Tab and
        // Duplicate among them, as though Settings had the keyboard. Whatever the window shows, the open menu's
        // window becoming the key one (and the notification saying so) changes no item of any menu, nor anything the
        // window reports while the menu stays open.
        @Test(arguments: Shown.allCases)
        func everyItemOfEveryMenuStaysAsItWasWhileAMenusWindowIsTheKeyWindow(_ shown: Shown) async throws {
            let focus = Focus()
            defer { focus.end() }
            let opened = try await open(focus)
            defer { NSApp.mainMenu = nil }
            try await show(shown, opened)
            opened.menu.sync.readWindowState()
            let before = try itemStates(opened.menu)
            if shown == .fileSelected {
                for command in Self.onForASelectedFile {
                    #expect(
                        before[command.rawValue]?.hasPrefix("true true") == true,
                        "\(command.rawValue) is on with a file selected")
                }
            }

            focus.makeKey(Self.menuWindow())
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: opened.window)
            await drainMainQueue()
            expectSame(before, try itemStates(opened.menu), "with the menu open")

            opened.menu.sync.sync()
            opened.menu.sync.setWindowState(windowID: opened.tab.windowID, opened.tab.menuState)
            expectSame(before, try itemStates(opened.menu), "with the menu open, once the window has reported")
            await opened.harness.close()
        }

        // Settings with the keyboard is another window, menu open or not: the explorer's commands dim, New Window and
        // the edit commands stay.
        @Test func aMenuOpenedOverSettingsActsForSettings() async throws {
            let focus = Focus()
            defer { focus.end() }
            let opened = try await open(focus)
            defer { NSApp.mainMenu = nil }
            try select(["note.txt"], opened.tab)
            let settings = makeOffscreenWindow()
            focus.makeKey(settings, main: settings)
            opened.menu.sync.readWindowState()
            let withSettings = try itemStates(opened.menu)
            #expect(withSettings[AppCommand.trashSelection.rawValue]?.hasPrefix("false false") == true)
            #expect(withSettings[AppCommand.newWindow.rawValue]?.hasPrefix("true true") == true)
            #expect(withSettings[AppCommand.editCopy.rawValue]?.hasPrefix("true true") == true)

            focus.makeKey(Self.menuWindow())
            await drainMainQueue()
            opened.menu.sync.readWindowState()
            expectSame(withSettings, try itemStates(opened.menu), "with a menu opened over Settings")
            await opened.harness.close()
        }

        // A panel that has the keyboard (Quick Look's) can't be the main window: a menu opened over it acts for it, as
        // the keys do, not for the explorer window behind it.
        @Test func aMenuOpenedOverAPanelActsForThePanel() async throws {
            let focus = Focus()
            defer { focus.end() }
            let opened = try await open(focus)
            defer { NSApp.mainMenu = nil }
            try select(["note.txt"], opened.tab)
            let panel = ShownPanel(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
                defer: true)
            focus.makeKey(panel)
            opened.menu.sync.readWindowState()
            let withPanel = try itemStates(opened.menu)
            #expect(withPanel[AppCommand.trashSelection.rawValue]?.hasPrefix("false false") == true)

            focus.makeKey(Self.menuWindow())
            await drainMainQueue()
            opened.menu.sync.readWindowState()
            expectSame(withPanel, try itemStates(opened.menu), "with a menu opened over a panel")
            #expect(NSApp.windowWithKeyboard === panel)
            await opened.harness.close()
        }

        // An item chosen while the menu's window is still the key one goes to the window the menu was opened from: New
        // Tab opens a tab there and Close Tab closes it, rather than closing the menu's window.
        @Test func anItemChosenWhileTheMenusWindowIsKeyActsOnTheWindowBehindIt() async throws {
            let focus = Focus()
            defer { focus.end() }
            let opened = try await open(focus)
            defer { NSApp.mainMenu = nil }
            let group = try #require(opened.tab.group)
            let menuWindow = Self.menuWindow()
            focus.makeKey(menuWindow)

            opened.menu.router.choose(itemID: AppCommand.newTab.rawValue)
            #expect(await waitUntil { group.tabs.count == 2 })
            let new = try #require(group.selected)
            focus.makeKey(try #require(new.window), main: new.window)
            focus.makeKey(menuWindow)
            opened.menu.router.choose(itemID: AppCommand.closeTab.rawValue)
            #expect(await waitUntil { group.tabs.count == 1 })
            await opened.harness.close()
        }

        // File ▸ Open With and the row of tag colors read the window with the keyboard as the File menu opens, which
        // is then the menu's own: they find the tab it was opened from.
        @Test func openWithAndTheTagColorsFindTheTabWhileTheMenusWindowIsKey() async throws {
            let focus = Focus()
            defer { focus.end() }
            let opened = try await open(focus)
            defer { NSApp.mainMenu = nil }
            try select(["note.txt"], opened.tab)
            focus.makeKey(Self.menuWindow())

            #expect(MenuBarTagColors().tab === opened.tab)
            let openWith = MenuBarOpenWith()
            let list = openWith.makeMenu()
            openWith.menuNeedsUpdate(list)
            #expect(!list.items.isEmpty)
            #expect(!list.items.map(\.title).contains("No Items Selected"))
            await opened.harness.close()
        }

        @Test func theLookupLooksPastOnlyAMenusWindow() {
            let explorer = makeOffscreenWindow()
            let settings = makeOffscreenWindow()
            let panel = ShownPanel(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
                defer: true)
            let opened = Self.menuWindow()
            let submenu = makeOffscreenWindow()
            submenu.level = NSWindow.Level(rawValue: NSWindow.Level.popUpMenu.rawValue + 1)
            #expect(submenu.isMenuWindow)
            #expect(!explorer.isMenuWindow)
            #expect(KeyboardFocus.window(key: submenu, lastKey: nil, main: explorer) === explorer)
            #expect(KeyboardFocus.window(key: explorer, lastKey: settings, main: explorer) === explorer)
            #expect(KeyboardFocus.window(key: settings, lastKey: explorer, main: explorer) === settings)
            // The window the menu was opened from: the panel while it is on screen, else the main window.
            #expect(KeyboardFocus.window(key: opened, lastKey: panel, main: explorer) === panel)
            #expect(KeyboardFocus.window(key: opened, lastKey: settings, main: explorer) === explorer)
            #expect(KeyboardFocus.window(key: opened, lastKey: nil, main: explorer) === explorer)
            #expect(KeyboardFocus.window(key: opened, lastKey: nil, main: nil) == nil)
            #expect(KeyboardFocus.window(key: nil, lastKey: panel, main: explorer) == nil)
            // Never a window minimized into the app's icon, though AppKit counts it as visible: a command would act
            // unseen on its selection.
            let minimized = InTheAppsIcon(
                contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [.titled], backing: .buffered,
                defer: true)
            #expect(KeyboardFocus.window(key: opened, lastKey: minimized, main: nil) == nil)
            #expect(KeyboardFocus.window(key: opened, lastKey: minimized, main: explorer) === explorer)
        }
    }
}
