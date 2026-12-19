// Keys, commands and presses that reach the window as a person's do
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Carbon
import Foundation
import Testing

@testable import BrowseyAppKit

/// A key press as the system makes it, characters and all, typed on the U.S. layout whatever layout the Mac has: the
/// tests name keys by what they type there (the key left of right Shift types "?" with ⇧, where the Turkish layout types
/// ":"). ⌥ without ⌘ or ⌃ keeps the Mac's own characters. Where the Mac's layout types what the U.S. one does, the
/// press is left as the system made it: written over, a menu would no longer take it for its key.
@MainActor
func systemKeyEvent(_ code: UInt16, _ flags: CGEventFlags = []) throws -> NSEvent {
    let source = CGEventSource(stateID: .privateState)
    let event = try #require(CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: true))
    event.flags = flags
    let typesOption = flags.contains(.maskAlternate) && flags.intersection([.maskCommand, .maskControl]).isEmpty
    let shift = flags.contains(.maskShift)
    if !typesOption, let typed = USKeyboard.characters(code, shift: shift),
        typed != USKeyboard.macCharacters(code, shift: shift)
    {
        let units = Array(typed.utf16)
        event.keyboardSetUnicodeString(stringLength: units.count, unicodeString: units)
    }
    return try #require(NSEvent(cgEvent: event))
}

/// Whether the Mac's own keyboard layout types = and - on the keys the U.S. layout does. A menu reads a key press by
/// the Mac's layout, not by the characters the event carries, and moves its keys to suit it (on the Turkish layout ⌘-
/// is the key of = on the U.S. one), so a test that presses a menu's keys by their U.S. place runs only then.
@MainActor let macTypesUSMenuKeys: Bool = {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
        let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return false }
    let layout = Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
    return USKeyboard.characters(24, shift: false, on: layout) == "="
        && USKeyboard.characters(27, shift: false, on: layout) == "-"
}()

/// What a key types on the U.S. layout.
enum USKeyboard {
    @MainActor private static let layout: CFData? = {
        let wanted = [kTISPropertyInputSourceID: "com.apple.keylayout.US"] as CFDictionary
        guard let list = TISCreateInputSourceList(wanted, true)?.takeRetainedValue() as? [TISInputSource],
            let source = list.first, let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        return Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue()
    }()

    @MainActor static func characters(_ code: UInt16, shift: Bool) -> String? {
        layout.flatMap { characters(code, shift: shift, on: $0) }
    }

    /// What a key types on the Mac's own layout.
    @MainActor static func macCharacters(_ code: UInt16, shift: Bool) -> String? {
        guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
            let data = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
        else { return nil }
        return characters(code, shift: shift, on: Unmanaged<CFData>.fromOpaque(data).takeUnretainedValue())
    }

    /// What a key types on a layout.
    static func characters(_ code: UInt16, shift: Bool, on layout: CFData) -> String? {
        guard let bytes = CFDataGetBytePtr(layout) else { return nil }
        var dead: UInt32 = 0
        var length = 0
        var units = [UniChar](repeating: 0, count: 4)
        let modifiers = shift ? UInt32(shiftKey >> 8) : 0
        let status = bytes.withMemoryRebound(to: UCKeyboardLayout.self, capacity: 1) {
            UCKeyTranslate(
                $0, code, UInt16(kUCKeyActionDown), modifiers, UInt32(LMGetKbdType()),
                OptionBits(kUCKeyTranslateNoDeadKeysBit), &dead, units.count, &length, &units)
        }
        guard status == noErr, length > 0 else { return nil }
        return String(utf16CodeUnits: units, count: length)
    }
}

/// A wheel event as the system makes it, from a source of its own: one made without a source carries the keys someone
/// at the Mac holds as it is made, and with Shift a line-based notch comes sideways (`scrollingDeltaY` 0,
/// `scrollingDeltaX` the notch), with Control the Compact List leaves the wheel to AppKit.
@MainActor
func systemWheelEvent(_ units: CGScrollEventUnit, wheelCount: UInt32 = 1, _ wheel1: Int32) throws -> NSEvent {
    try #require(NSEvent(cgEvent: try systemWheelCGEvent(units, wheelCount: wheelCount, wheel1)))
}

/// The same wheel event before it is an `NSEvent`, for a test that sets where it happens.
@MainActor
func systemWheelCGEvent(_ units: CGScrollEventUnit, wheelCount: UInt32 = 1, _ wheel1: Int32) throws -> CGEvent {
    let source = CGEventSource(stateID: .privateState)
    return try #require(
        CGEvent(
            scrollWheelEvent2Source: source, units: units, wheelCount: wheelCount, wheel1: wheel1, wheel2: 0,
            wheel3: 0))
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct KeysAndPressesTests {
        private func spelled(_ code: UInt16, _ flags: CGEventFlags = []) throws -> String? {
            Shortcuts.fromKeyboardEvent(ContentKeyboard.shortcutEvent(try systemKeyEvent(code, flags)))
        }

        /// Keys are spelled by the key, whatever ⇧ or ⌥ make it type.
        @Test func aKeyIsSpelledByTheKeyPressed() throws {
            #expect(try spelled(30, [.maskCommand, .maskShift]) == "Cmd+Shift+]")
            #expect(try spelled(33, [.maskCommand, .maskShift]) == "Cmd+Shift+[")
            #expect(try spelled(18, [.maskCommand, .maskShift]) == "Cmd+Shift+1")
            #expect(try spelled(18, [.maskCommand, .maskAlternate]) == "Cmd+Option+1")
            #expect(try spelled(43, [.maskCommand, .maskAlternate]) == "Cmd+Option+,")
            #expect(try spelled(47, [.maskCommand, .maskShift]) == "Cmd+Shift+.")
            #expect(try spelled(50, [.maskControl, .maskShift]) == "Ctrl+Shift+`")
            for (code, name) in [
                (UInt16(105), "F13"), (107, "F14"), (113, "F15"), (106, "F16"), (64, "F17"), (79, "F18"), (80, "F19"),
                (90, "F20"),
            ] {
                #expect(try spelled(code) == name)
            }
            // As before.
            #expect(try spelled(30, [.maskCommand]) == "Cmd+]")
            #expect(try spelled(8, [.maskCommand, .maskAlternate]) == "Cmd+Option+C")
            #expect(try spelled(44, [.maskShift]) == "?")
            #expect(try spelled(18) == "1")
        }

        // The alternate keys of Show Next Tab and Show Previous Tab step through tabs.
        @Test func theAlternateTabKeysStepThroughTheTabs() async throws {
            let harness = try ExplorerHarness.windowless()
            let first = try await harness.open()
            let group = try #require(first.group)
            group.openTab(path: DiskPath(harness.folder.appending("Alpha").path), from: first)
            try #require(await waitUntil { group.tabs.count == 2 })
            group.select(first)
            let window = try #require(first.window)
            window.firstResponder?.keyDown(with: try systemKeyEvent(30, [.maskCommand, .maskShift]))
            #expect(group.selected === group.tabs[1])
            let second = try #require(group.selected?.window)
            second.firstResponder?.keyDown(with: try systemKeyEvent(33, [.maskCommand, .maskShift]))
            #expect(group.selected === first)
            await harness.close()
        }

        // File ▸ Open In ▸ New Tab and New Window open the alias's folder.
        @Test func openingASelectedFolderAliasInANewTabOrWindowOpensItsTarget() async throws {
            let harness = try ExplorerHarness.windowless()
            try FileManager.default.createSymbolicLink(
                at: harness.folder.appending("Alias"), withDestinationURL: harness.folder.appending("Beta"))
            let tab = try await harness.open()
            let alias = try #require(tab.content.listed.first { $0.name == "Alias" })
            #expect(alias.kind == .symlinkDirectory)
            let target = try #require(
                (try? NativeFileSystem().realpath(DiskPath(harness.folder.appending("Beta").path)))?.string)
            tab.content.select(paths: [alias.path])
            tab.content.focusList()
            let group = try #require(tab.group)
            tab.perform(.openSelectionInNewTab)
            #expect(await waitUntil { group.tabs.count == 2 })
            #expect(group.tabs.last?.folderPath == DiskPath(target))

            group.select(tab)
            tab.perform(.openSelectionInNewWindow)
            #expect(await waitUntil { harness.windows.allTabs.count == 3 })
            #expect(harness.windows.allTabs.last { $0.group !== group }?.folderPath == DiskPath(target))
            await harness.close()
        }

        // With every window off screen, New Window opens on the front window's folder; the Go menu's places open where
        // the last window closed.
        @Test func newWindowWithNoWindowOnScreenOpensFromTheFrontWindow() {
            let host = FakeWindowHost()
            let menu = MainMenu(windows: host.windows)
            menu.connect(
                openWindowFor: { host.openDefaultWindow(initialCommand: $0) },
                openNewWindowFromFront: { host.openNewWindowFromFront() })
            menu.router.explorerFor = { _ in nil }
            menu.router.send(.newWindow, focusedWindow: nil)
            menu.router.send(.goDocuments, focusedWindow: nil)
            #expect(host.calls == ["newWindowFromFront", "default goDocuments"])
        }

        // ⇧ and a paging key move the tree as the key does without ⇧.
        @Test func aPagingKeyWithShiftMovesTheTree() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            _ = tab.sidebarController.focusTree()
            let window = try #require(tab.window)
            let start = tab.sidebarController.selectedTreeItemID
            window.firstResponder?.keyDown(with: try systemKeyEvent(116, [.maskShift]))
            let moved = tab.sidebarController.selectedTreeItemID
            #expect(moved != start)
            window.firstResponder?.keyDown(with: try systemKeyEvent(121, [.maskShift]))
            #expect(tab.sidebarController.selectedTreeItemID != moved)
            // A command's own keys stay its own.
            tab.updatePreferences { $0.shortcutOverrides = ["toggleInfoPanel": ["Shift+PageUp"]] }
            let before = tab.sidebarController.selectedTreeItemID
            let open = tab.panels.propertiesOpen
            window.firstResponder?.keyDown(with: try systemKeyEvent(116, [.maskShift]))
            #expect(tab.sidebarController.selectedTreeItemID == before)
            #expect(tab.panels.propertiesOpen != open)
            await harness.close()
        }

        // A press anywhere in an empty folder gives the content pane the keyboard.
        @Test func aPressInAnEmptyFolderGivesTheListTheKeyboard() async throws {
            let harness = try ExplorerHarness.windowless()
            let empty = harness.folder.appending("Empty")
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
            let tab = try await harness.open(empty.path)
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.container.stateView.kind != .none })
            let list = ListProbe(tab: tab)
            harness.layout(tab)
            let table = try #require(list.table)
            let container = tab.content.container
            let inside = NSPoint(x: container.bounds.midX, y: container.bounds.midY)
            #expect(container.hitTest(container.convert(inside, to: container.superview)) === table)
            _ = tab.sidebarController.focusTree()
            #expect(!list.hasKeyboard)
            await list.click(at: container.convert(inside, to: nil))
            #expect(list.hasKeyboard)
            await harness.close()
        }

        @Test func aPressInAnEmptyFolderOfIconsGivesTheGridTheKeyboard() async throws {
            let harness = try ExplorerHarness.windowless()
            let empty = harness.folder.appending("Empty")
            try FileManager.default.createDirectory(at: empty, withIntermediateDirectories: false)
            let tab = try await harness.open(empty.path)
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.container.stateView.kind != .none })
            harness.layout(tab)
            let probe = GridProbe(tab: tab)
            let grid = try #require(probe.grid)
            let container = tab.content.container
            let inside = NSPoint(x: container.bounds.midX, y: container.bounds.midY)
            #expect(container.hitTest(container.convert(inside, to: container.superview)) === grid)
            _ = tab.sidebarController.focusTree()
            #expect(probe.pane?.hasKeyboard == false)
            probe.press(at: container.convert(inside, to: nil))
            #expect(probe.pane?.hasKeyboard == true)
            await harness.close()
        }

        // A button of a state is its own.
        @Test func aStatesButtonStillTakesThePress() throws {
            let state = ContentStateView(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
            // A hit test takes its point in the view's superview; the state is flipped, its superview here is not.
            let host = NSView(frame: state.frame)
            host.addSubview(state)
            // Search Subfolders shows when there is somewhere to search.
            state.onSearchSubfolders = {}
            state.show(.noMatches(query: "x"), theme: AppearanceModel.shared.theme)
            state.layoutSubtreeIfNeeded()
            let buttons = descendants(of: state, SystemButton.self)
            #expect(buttons.count == 1)
            for button in buttons {
                let inside = button.convert(NSPoint(x: button.bounds.midX, y: button.bounds.midY), to: host)
                #expect(state.hitTest(inside) === button)
            }
            #expect(state.hitTest(NSPoint(x: 5, y: 5)) == nil)
        }

        // On a column header, or beside its cells, the press gives the list the keyboard, and not on the column
        // resizer.
        @Test func aPressOnTheColumnHeaderGivesTheListTheKeyboard() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, list) = try await harness.openList()
            let content = try #require(tab.window?.contentView)
            let header = try #require(descendants(of: content, DetailsHeaderView.self).first)
            let cell = try #require(header.cell(for: .name))
            let event = try #require(
                MouseEvents.event(.leftMouseDown, at: cell.convert(NSPoint.zero, to: nil), in: list.window))

            _ = tab.sidebarController.focusTree()
            #expect(!list.hasKeyboard)
            cell.mouseDown(with: event)
            #expect(list.hasKeyboard)

            _ = tab.sidebarController.focusTree()
            cell.separator.mouseDown(with: event)
            cell.separator.mouseUp(with: event)
            #expect(!list.hasKeyboard)

            let beside = NSPoint(x: 1, y: 1)
            #expect(header.hitTest(header.convert(beside, to: header.superview)) === header)
            header.mouseDown(with: event)
            #expect(list.hasKeyboard)
            await harness.close()
        }

        // Only the second click of a run opens; a third is a click.
        @Test func aThirdClickOpensNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, list) = try await harness.openList()
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            await list.click(name: "note.txt", count: 3)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        @Test func aThirdClickOnAnIconOpensNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsIcons)
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let item = try #require(probe.iconItems["note.txt"])
            probe.press(at: probe.point(in: item.view), count: 3)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        // A double-click whose second press lands on another item, as the rows moved between the two (a folder's size
        // arriving in a list sorted by size), opens nothing: the second press is a click of its own on that item, and
        // the next press on it, which the system counts as a third, opens it.
        @Test func aSecondPressOnAnotherItemOpensNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, list) = try await harness.openList()
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let row = { (name: String) in list.center(ofRow: list.rowNames.firstIndex(of: name) ?? 0) }
            list.press(at: row("Alpha"))
            list.press(at: row("note.txt"), count: 2, from: 2)
            #expect(list.selectedNames == ["note.txt"])
            #expect(opened.isEmpty)
            list.press(at: row("note.txt"), count: 3, from: 3)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        @Test func aSecondPressOnAnotherIconOpensNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsIcons)
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let alpha = try #require(probe.iconItems["Alpha"])
            let note = try #require(probe.iconItems["note.txt"])
            probe.press(at: probe.point(in: alpha.view))
            probe.press(at: probe.point(in: note.view), count: 2, from: 2)
            #expect(probe.selectedNames == ["note.txt"])
            #expect(opened.isEmpty)
            probe.press(at: probe.point(in: note.view), count: 3, from: 3)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        // A double-click in a window not in front: its first press only brings the window forward
        // (`FirstClickGate`) and never reaches the list, so the list sees the second alone, and it opens the item, as
        // in Finder.
        @Test func aSecondPressAloneOpens() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, list) = try await harness.openList()
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let row = list.center(ofRow: list.rowNames.firstIndex(of: "note.txt") ?? 0)
            list.press(at: row, count: 2, from: 2)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        // A selection of several narrowed to one item by a click long before, then a double-click into the window not
        // in front, whose first press only brought the window forward: the second press alone opens that item, not
        // the selection the old click narrowed.
        @Test func aSecondPressAloneOpensOnlyItsItem() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, list) = try await harness.openList()
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let note = try #require(tab.content.entries.first { $0.name == "note.txt" })
            let alpha = try #require(tab.content.entries.first { $0.name == "Alpha" })
            tab.content.select(paths: [alpha.path, note.path])
            tab.content.narrowSelection(to: note)
            let row = list.center(ofRow: list.rowNames.firstIndex(of: "note.txt") ?? 0)
            list.press(at: row, count: 2, from: 2)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            #expect(list.selectedNames == ["note.txt"])
            await harness.close()
        }

        @Test func aSecondPressAloneOnAnIconOpens() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsIcons)
            var opened: [String] = []
            tab.openFile = { opened.append($0.lastPathComponent) }
            let note = try #require(probe.iconItems["note.txt"])
            probe.press(at: probe.point(in: note.view), count: 2, from: 2)
            #expect(await waitUntil { !opened.isEmpty })
            await Task.yield()
            #expect(opened == ["note.txt"])
            await harness.close()
        }

        // The items a test trashes go to its stand-in, and Undo puts them back from there.
        @Test func aTrashedItemGoesToTheStandIn() async throws {
            let name = "stand-in-\(UUID().uuidString).txt"
            let window = try await WritingWindow.open()
            let tab = window.tab
            try "x".write(to: window.folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            tab.refresh()
            #expect(await waitUntil { tab.content.entries.contains { $0.name == name } })
            window.select([name])
            tab.perform(.trashSelection)
            let inTrash = StandInTrash.folder.appendingPathComponent(name).path
            #expect(await waitUntil { FileManager.default.fileExists(atPath: inTrash) })
            #expect(!window.exists(name))
            let session = window.operations.session(for: try #require(tab.group))
            #expect(await waitUntil { session.card == nil })
            tab.perform(.undo)
            #expect(await waitUntil { window.exists(name) })
            #expect(!FileManager.default.fileExists(atPath: inTrash))
            await window.close()
        }
    }
}
