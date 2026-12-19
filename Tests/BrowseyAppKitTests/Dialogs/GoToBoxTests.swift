import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// Keys and text sent to a window that is never shown.
@MainActor
enum DialogKeys {
    /// A key pressed in `window`; with `repeating`, the key coming again while it is held down.
    static func press(
        _ code: UInt16, _ characters: String = "", modifiers: NSEvent.ModifierFlags = [], repeating: Bool = false,
        in window: NSWindow?
    ) {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: characters,
                charactersIgnoringModifiers: characters, isARepeat: repeating, keyCode: code)
        else { return }
        window.sendEvent(event)
    }

    /// A left press where the window sends one: to the view its hit test finds at `point` of `scrim`, whose own
    /// `mouseDown` passes it up the responder chain if it takes none. A window never shown delivers no press itself.
    static func pressMouse(at point: NSPoint, in scrim: DialogScrim) {
        guard let window = scrim.window, let frameView = window.contentView?.superview else { return }
        let location = scrim.convert(point, to: nil)
        guard
            let event = NSEvent.mouseEvent(
                with: .leftMouseDown, location: location, modifierFlags: [],
                timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: window.windowNumber, context: nil,
                eventNumber: 1, clickCount: 1, pressure: 1)
        else { return }
        frameView.hitTest(location)?.mouseDown(with: event)
    }

    /// The modifier keys held in `window` become `modifiers` (`flagsChanged`).
    static func hold(_ modifiers: NSEvent.ModifierFlags, in window: NSWindow?) {
        guard let window,
            let event = NSEvent.keyEvent(
                with: .flagsChanged, location: .zero, modifierFlags: modifiers, timestamp: 0,
                windowNumber: window.windowNumber, context: nil, characters: "", charactersIgnoringModifiers: "",
                isARepeat: false, keyCode: 55)
        else { return }
        window.sendEvent(event)
    }

    static func type(_ text: String, into box: GoToFolderBox) {
        box.field.stringValue = text
        box.textChanged(text)
    }

    /// Text an input method is composing in `field` (Japanese, Chinese, Korean input): `text` is all the field
    /// holds, marked, not yet the field's own. The field takes the keyboard first when it doesn't have it.
    @discardableResult
    static func compose(_ text: String, in field: NSTextField) throws -> NSTextView {
        let window = try #require(field.window)
        if field.currentEditor() == nil { window.makeFirstResponder(field) }
        let editor = try #require(field.currentEditor() as? NSTextView)
        #expect(window.firstResponder === editor)
        editor.setMarkedText(
            text, selectedRange: NSRange(location: (text as NSString).length, length: 0),
            replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        editor.didChangeText()
        #expect(editor.hasMarkedText())
        return editor
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct GoToBoxTests {
        /// A windowless tab whose opened folders are the harness's, and whose completions wait for timers moved by
        /// hand.
        private func open() async throws -> (ExplorerHarness, MainWindowController, TestTimers) {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            // No favorites but the ones a test sets.
            tab.updatePreferences { $0.favorites = [] }
            let store = harness.store
            MainWindowController.visitStore = { store }
            let timers = TestTimers()
            MainWindowController.dialogTimers = timers
            return (harness, tab, timers)
        }

        private func close(_ harness: ExplorerHarness) async {
            await harness.close()
        }

        private func path(_ harness: ExplorerHarness, _ name: String) -> String {
            harness.folder.appending(name).path
        }

        private func names(_ box: GoToFolderBox) -> [String] { box.rowViews.map(\.row.name) }
        private func selected(_ box: GoToFolderBox) -> String? { box.rowViews.first(where: \.isSelected)?.row.name }

        private func openBox(_ tab: MainWindowController) throws -> GoToFolderBox {
            tab.perform(.openLocationSheet)
            let box = try #require(tab.goToBox)
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            return box
        }

        @Test func opensEmptyListsTheFoldersInUseAndReturnGoesToTheTopOne() async throws {
            let (harness, tab, _) = try await open()
            harness.store.recordFolderVisit(DiskPath(path(harness, "Beta")), kind: .stay)
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .goTo)
            let box = try openBox(tab)
            #expect(box.titleLabel == nil)
            #expect(box.field.stringValue.isEmpty)
            #expect(box.field.placeholderString == "Folder name, or a path: /, ~ or ./")
            #expect(box.field.accessibilityLabel() == "Folder name or path")
            #expect(box.shell.holdsKeyboard)
            #expect(tab.focusedPane == nil)
            #expect(box.listLabel.stringValue == "Recent and favorite folders")
            #expect(names(box) == ["Alpha", "Beta"])
            #expect(selected(box) == "Alpha")
            #expect(box.rowViews.first?.toolTip == path(harness, "Alpha"))
            #expect(box.submitButton.title == "Open" && box.submitButton.isEnabled && box.submitButton.isDefault)
            #expect(box.browseButton == nil)
            // The scrim covers the window, the box 560 wide and 60 below its top.
            let scrim = try #require(tab.dialogs.first)
            #expect(scrim.frame == tab.window?.contentView?.bounds)
            #expect(box.frame.width == 560 && box.frame.minY == 60)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Alpha" })
            #expect(await waitUntil { tab.goToBox == nil })
            // The visit counts as a Go To.
            #expect(harness.store.folders().first?.visits.first?.kind == .goTo)
            await close(harness)
        }

        // More folders in use than the list shows, with each of the system's scroll bars, changed while the box is
        // open: the rows are as wide as what the list shows, less a legacy scroller beside them.
        @Test func theRowsFitBesideEitherScroller() async throws {
            let (harness, tab, _) = try await open()
            for number in 0..<20 {
                let folder = path(harness, "Folder \(number)")
                try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
                harness.store.recordFolderVisit(DiskPath(folder), kind: .goTo)
            }
            let box = try openBox(tab)
            #expect(box.rowViews.count == 20)
            ScrollerStyles.check(box) { _ in
                let shown = box.scroll.contentView.bounds.width
                #expect(box.rowViews.allSatisfy { $0.frame.minX == 0 && $0.frame.width == shown })
            }
            box.onClose()
            await close(harness)
        }

        // A folder of the folder on screen that was never opened is found by its name, from the list already read,
        // and Return goes into it.
        @Test func aFolderOfTheFolderOnScreenIsFoundByName() async throws {
            let (harness, tab, _) = try await open()
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(path(harness, "Gamma"))) != nil })
            let box = try openBox(tab)
            DialogKeys.type("gam", into: box)
            #expect(names(box) == ["Gamma"])
            #expect(box.rowViews.first?.row.detail == GoToBoxState.inThisFolder)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Gamma" })
            await close(harness)
        }

        // A filter of the list narrows what shows, not where to go: a folder it hides is still found.
        @Test func aFolderTheFilterHidesIsStillFound() async throws {
            let (harness, tab, _) = try await open()
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(path(harness, "Gamma"))) != nil })
            tab.content.setFilter("alpha")
            #expect(await waitUntil { tab.content.entries.allSatisfy { $0.name != "Gamma" } })
            let box = try openBox(tab)
            DialogKeys.type("gam", into: box)
            #expect(names(box) == ["Gamma"])
            box.onClose()
            await close(harness)
        }

        // Tab goes round the box and stays in it, the rows included, and Return on a row opens that folder. In the
        // field, with a place selected, Tab completes it instead (see `tabInTheFieldCompletesThePlace`).
        @Test func tabGoesRoundTheBoxAndReturnOnARowOpensIt() async throws {
            let (harness, tab, _) = try await open()
            for name in ["Alpha", "Beta"] {
                harness.store.recordFolderVisit(DiskPath(path(harness, name)), kind: .stay)
            }
            let box = try openBox(tab)
            DialogKeys.type("a", into: box)
            // The opened folders, then the folders of the folder on screen that match.
            #expect(Array(names(box).prefix(2)) == ["Alpha", "Beta"])
            let window = try #require(tab.window)
            let scrim = try #require(tab.dialogs.first)
            func hasKeyboard(_ view: NSView) -> Bool {
                if let editor = window.firstResponder as? NSTextView, editor.isFieldEditor {
                    return editor.delegate as? NSView === view
                }
                return window.firstResponder === view
            }
            #expect(hasKeyboard(box.field))

            // Backward from the field, the first of the box: round to the last, the default button.
            DialogKeys.press(48, "\t", modifiers: .shift, in: window)
            #expect(hasKeyboard(box.submitButton))
            // Forward from the last: back to the field; from the × beside it on to the first row.
            DialogKeys.press(48, "\t", in: window)
            #expect(hasKeyboard(box.field))
            window.makeFirstResponder(box.shell.clearButton)
            DialogKeys.press(48, "\t", in: window)
            #expect(hasKeyboard(box.rowViews[0]))
            #expect(scrim.holdsKeyboard(window))
            // And back from the first row to the ×.
            DialogKeys.press(48, "\t", modifiers: .shift, in: window)
            #expect(window.firstResponder === box.shell.clearButton)
            DialogKeys.press(48, "\t", in: window)
            #expect(hasKeyboard(box.rowViews[0]))
            // All the way round, backward past the field, it never leaves.
            for _ in DialogPanelView.focusable(in: scrim.panel) {
                DialogKeys.press(48, "\t", modifiers: .shift, in: window)
                #expect(scrim.holdsKeyboard(window))
            }
            #expect(hasKeyboard(box.rowViews[0]))

            DialogKeys.press(48, "\t", in: window)
            #expect(hasKeyboard(box.rowViews[1]))
            DialogKeys.press(36, "\r", in: window)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Beta" })
            #expect(await waitUntil { tab.goToBox == nil })
            await close(harness)
        }

        // Tab in the field puts the selected place in it, ending in "/", and the list moves on to the folders inside
        // it; ↓ shows a folder in the field, typing goes on from it, and Escape gives back what was typed.
        @Test func tabInTheFieldCompletesThePlace() async throws {
            let (harness, tab, timers) = try await open()
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let box = try openBox(tab)
            DialogKeys.type("alp", into: box)
            let shown = Places.abbreviate(
                DiskPath(path(harness, "Alpha")),
                homePath: DiskPath(FileManager.default.homeDirectoryForCurrentUser.path))
            DialogKeys.press(125, in: tab.window)
            #expect(box.field.stringValue == shown + "/")
            DialogKeys.press(53, "\u{1b}", in: tab.window)
            #expect(box.field.stringValue == "alp")
            #expect(tab.goToBox === box)
            DialogKeys.press(48, "\t", in: tab.window)
            #expect(box.field.stringValue == shown + "/")
            #expect(box.shell.holdsKeyboard)
            timers.advance(0.35)
            #expect(await waitUntil { names(box) == ["Inner"] })
            await close(harness)
        }

        // While an input method composes in the field (Japanese, Chinese, Korean input) the keys are its own: the
        // arrows choose among what it offers, Return converts what was typed and Escape cancels it. None of them
        // puts a folder of the list in the field, goes to one or closes the box. Once the text is the field's own
        // they are the box's again.
        @Test func theKeysAreTheInputMethodsWhileItComposes() async throws {
            let (harness, tab, _) = try await open()
            for name in ["Alpha", "Beta"] {
                harness.store.recordFolderVisit(DiskPath(path(harness, name)), kind: .stay)
            }
            let before = tab.folderPath.string
            let box = try openBox(tab)
            try DialogKeys.compose("a", in: box.field)
            // The opened folders, then the folders of the folder on screen that match.
            #expect(Array(names(box).prefix(2)) == ["Alpha", "Beta"])
            #expect(selected(box) == "Alpha")
            DialogKeys.press(KeyCode.down, in: tab.window)
            #expect(selected(box) == "Alpha")
            #expect(box.field.stringValue == "a")
            try DialogKeys.compose("a", in: box.field)
            DialogKeys.press(KeyCode.returnKey, "\r", in: tab.window)
            for _ in 0..<5 { await Task.yield() }
            #expect(tab.goToBox === box)
            #expect(tab.folderPath == DiskPath(before))
            try DialogKeys.compose("a", in: box.field)
            DialogKeys.press(KeyCode.escape, "\u{1b}", in: tab.window)
            #expect(tab.goToBox === box)
            try DialogKeys.compose("a", in: box.field).unmarkText()
            DialogKeys.press(KeyCode.returnKey, "\r", in: tab.window)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Alpha" })
            #expect(await waitUntil { tab.goToBox == nil })
            await close(harness)
        }

        // The × is a button of the box like the others: with the keyboard on it, Return or Space empties the
        // field, and the keyboard goes back there. With nothing typed it isn't there, so Tab no longer stops on it.
        @Test func returnOrSpaceOnTheClearButtonEmptiesTheField() async throws {
            let (harness, tab, _) = try await open()
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let box = try openBox(tab)
            let window = try #require(tab.window)
            for (key, characters) in [(UInt16(36), "\r"), (UInt16(49), " ")] {
                DialogKeys.type("zz", into: box)
                DialogKeys.press(48, "\t", in: window)
                #expect(window.firstResponder === box.shell.clearButton)

                DialogKeys.press(key, characters, in: window)
                #expect(box.field.stringValue == "")
                #expect(box.shell.clearButton.isHidden)
                #expect(box.shell.holdsKeyboard)
                // The box is still up: the key went to the ×, not to Open.
                #expect(tab.goToBox === box)
                #expect(!DialogPanelView.focusable(in: box).contains { $0 === box.shell.clearButton })
            }
            await close(harness)
        }

        @Test func findsAFolderFromAFewLettersMarksThemAndOpensTheOneClicked() async throws {
            let (harness, tab, _) = try await open()
            for name in ["Alpha", "Beta", "Gamma"] {
                harness.store.recordFolderVisit(DiskPath(path(harness, name)), kind: .stay)
            }
            let box = try openBox(tab)
            DialogKeys.type("a", into: box)
            #expect(names(box) == ["Alpha", "Gamma", "Beta"])
            #expect(box.listLabel.stringValue == "3 matches")
            #expect(selected(box) == "Alpha")
            // The letters typed are bold.
            let name = box.rowViews[0].nameLabel.attributedStringValue
            let font = name.attribute(.font, at: 0, effectiveRange: nil) as? NSFont
            #expect(font?.fontDescriptor.symbolicTraits.contains(.bold) == true)
            DialogKeys.press(125, in: tab.window)
            DialogKeys.press(125, in: tab.window)
            DialogKeys.press(125, in: tab.window)
            #expect(selected(box) == "Beta")
            DialogKeys.press(126, in: tab.window)
            #expect(selected(box) == "Gamma")
            box.rowClicked(1)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Gamma" })
            #expect(await waitUntil { tab.goToBox == nil })
            await close(harness)
        }

        @Test func forgetsTheSelectedFolderWithCommandDeleteButNotAFavoriteNeverOpened() async throws {
            let (harness, tab, _) = try await open()
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let gamma = path(harness, "Gamma")
            tab.updatePreferences { $0.favorites = [FavoritePreference(path: DiskPath(gamma), icon: .folder)] }
            let box = try openBox(tab)
            #expect(names(box) == ["Alpha", "Gamma"])
            #expect(box.hintLabel.stringValue == "⌘⌫ Remove from List   ⌘↩ New Tab")
            DialogKeys.press(51, "\u{7f}", modifiers: .command, in: tab.window)
            #expect(harness.store.folders().isEmpty)
            #expect(names(box) == ["Gamma"])
            #expect(box.rowViews.first?.glyph.isFavorite == true)
            #expect(box.hintLabel.stringValue == "⌘↩ New Tab")
            DialogKeys.press(51, "\u{7f}", modifiers: .command, in: tab.window)
            #expect(names(box) == ["Gamma"])
            await close(harness)
        }

        // An opened folder chosen from the list that turns out gone leaves the list of the box, still up with the
        // error, at once.
        @Test func aGoneFolderLeavesTheListOfTheBoxStillUp() async throws {
            let (harness, tab, _) = try await open()
            let gone = harness.folder.appending("Gone")
            try FileManager.default.createDirectory(at: gone, withIntermediateDirectories: true)
            harness.store.recordFolderVisit(DiskPath(gone.path), kind: .stay)
            try FileManager.default.removeItem(at: gone)
            let box = try openBox(tab)
            DialogKeys.type("Gone", into: box)
            #expect(names(box) == ["Gone"])
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            #expect(await waitUntil { harness.store.folders().allSatisfy { $0.path != DiskPath(gone.path) } })
            #expect(names(box).isEmpty)
            #expect(box.state.places.allSatisfy { $0.path != DiskPath(gone.path) })
            #expect(tab.goToBox === box)
            await close(harness)
        }

        // A Go To that fails leaves the folder on screen with "Couldn’t open this folder" and the read's message over
        // it, until the next folder opens.
        @Test func aFailedGoToShowsTheErrorOverTheFolderOnScreen() async throws {
            let (harness, tab, _) = try await open()
            let before = tab.folderPath.string
            let shown = tab.content.entries.map(\.path)
            #expect(!shown.isEmpty)
            let box = try openBox(tab)
            DialogKeys.type(path(harness, "Nowhere"), into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            let message = box.errorLabel.stringValue
            DialogKeys.press(53, "\u{1b}", in: tab.window)
            #expect(tab.folderPath == DiskPath(before))
            #expect(tab.content.entries.map(\.path) == shown)
            #expect(tab.content.container.stateView.kind == .error(message: message))
            // The next folder that opens puts it away.
            _ = await tab.navigate(to: DiskPath(before))
            #expect(tab.content.container.stateView.kind == .none)
            await close(harness)
        }

        @Test func completesAPathFolderByFolderAndOpensIt() async throws {
            let (harness, tab, timers) = try await open()
            let box = try openBox(tab)
            let base = tab.folderPath.string
            DialogKeys.type(base + "/A", into: box)
            #expect(box.rowViews.isEmpty)
            #expect(box.emptyLabel.stringValue == "No items match this path")
            timers.advance(0.35)
            #expect(await waitUntil { names(box) == ["Alpha"] })
            #expect(box.hintLabel.stringValue == "⇥ Complete   ⌘↩ New Tab")
            // All of the hint fits inside the cell's insets, and the row's label stops short of it.
            box.layoutSubtreeIfNeeded()
            let hintRoom = box.hintLabel.frame.width - 2 * GoToRowView.cellInset
            #expect(hintRoom >= box.hintLabel.attributedStringValue.size().width)
            #expect(box.listLabel.frame.maxX <= box.hintLabel.frame.minX)
            #expect(box.listLabel.stringValue == "1 match")
            #expect(selected(box) == nil)
            DialogKeys.press(48, "\t", in: tab.window)
            #expect(box.field.stringValue.hasSuffix("/Alpha/"))
            timers.advance(0.35)
            #expect(await waitUntil { names(box) == ["Inner"] })
            DialogKeys.press(125, in: tab.window)
            #expect(selected(box) == "Inner")
            #expect(box.field.stringValue.hasSuffix("/Alpha/Inner/"))
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { NodePath.basename(tab.folderPath.string) == "Inner" })
            #expect(await waitUntil { tab.goToBox == nil })
            await close(harness)
        }

        // What is submitted is trimmed, and ~ is the home folder.
        @Test func expandsTheHomeFolderWhenSubmitting() async throws {
            let (harness, tab, _) = try await open()
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            #expect(PathText2.expandHome(GoToBoxState.trim(" ~/Documents "), homePath: home) == home + "/Documents")
            let box = try openBox(tab)
            DialogKeys.type(" ~ ", into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.folderPath == DiskPath(home) })
            await close(harness)
        }

        @Test func showsTheReadErrorClosesOnEscapeAndOpensEmptyAgain() async throws {
            let (harness, tab, _) = try await open()
            let before = tab.folderPath.string
            let box = try openBox(tab)
            #expect(box.emptyLabel.stringValue.hasPrefix("Folders you open and your favorites are listed here."))
            DialogKeys.type(path(harness, "Nowhere"), into: box)
            #expect(!box.shell.clearButton.isHidden)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            #expect(!box.errorLabel.stringValue.isEmpty)
            #expect(tab.goToBox === box)
            #expect(tab.folderPath == DiskPath(before))
            // The ✕ empties the field.
            box.shell.clearButton.perform()
            #expect(box.field.stringValue.isEmpty)
            #expect(box.shell.clearButton.isHidden)
            DialogKeys.type("down", into: box)
            DialogKeys.press(53, "\u{1b}", in: tab.window)
            #expect(tab.goToBox == nil)
            let again = try openBox(tab)
            #expect(again.field.stringValue.isEmpty)
            #expect(again.errorLabel.isHidden)
            #expect(again.shell.holdsKeyboard)
            // ⌘. closes it too, and so does a press on the scrim.
            DialogKeys.press(47, ".", modifiers: .command, in: tab.window)
            #expect(tab.goToBox == nil)
            _ = try openBox(tab)
            let scrim = try #require(tab.dialogs.first)
            DialogKeys.pressMouse(at: NSPoint(x: scrim.panel.frame.minX - 2, y: scrim.panel.frame.midY), in: scrim)
            #expect(tab.goToBox == nil)
            await close(harness)
        }

        // A press on the box itself goes to the box: only the backdrop closes it, and what was typed stays. Move To is the
        // same box under another title, which is the box's too.
        @Test func aPressOnTheBoxOrTheMoveToBoxsTitleKeepsItOpen() async throws {
            let (harness, tab, _) = try await open()
            harness.layout(tab)
            let box = try openBox(tab)
            DialogKeys.type("down", into: box)
            let scrim = try #require(tab.dialogs.first)
            let plainViews: [NSView] = [box, box.shell, box.footer]
            for view in plainViews {
                // Just inside its corner: its own padding, no control of it.
                DialogKeys.pressMouse(at: view.convert(NSPoint(x: 3, y: 3), to: scrim), in: scrim)
                #expect(tab.goToBox === box, "\(type(of: view))")
            }
            #expect(box.field.stringValue == "down")
            DialogKeys.pressMouse(at: NSPoint(x: scrim.panel.frame.minX - 2, y: scrim.panel.frame.midY), in: scrim)
            #expect(tab.goToBox == nil)

            let window = try #require(tab.window)
            let moveTo = tab.presentGoToBox(
                .moveTo(
                    [harness.folder.path + "/a"].map(DiskPath.init), currentPath: DiskPath(harness.folder.path),
                    browse: { _ in nil }),
                in: window)
            window.contentView?.layoutSubtreeIfNeeded()
            let moveScrim = try #require(tab.dialogs.first)
            let title = try #require(moveTo.titleLabel)
            DialogKeys.pressMouse(at: title.convert(NSPoint(x: 3, y: 3), to: moveScrim), in: moveScrim)
            #expect(tab.dialogs.first === moveScrim)
            DialogKeys.pressMouse(
                at: NSPoint(x: moveScrim.panel.frame.minX - 2, y: moveScrim.panel.frame.midY), in: moveScrim)
            #expect(tab.dialogs.isEmpty)
            await close(harness)
        }

        // The keyboard comes back to the field when it falls out of the box.
        @Test func theKeyboardComesBackToTheField() async throws {
            let (harness, tab, _) = try await open()
            let box = try openBox(tab)
            tab.content.focusList()
            #expect(!box.shell.holdsKeyboard)
            DialogKeys.press(0, "a", in: tab.window)
            #expect(box.shell.holdsKeyboard)
            DialogKeys.press(53, "\u{1b}", in: tab.window)
            await close(harness)
        }

        // While the box is up the tab's commands wait.
        @Test func theTabsCommandsWaitWhileTheBoxIsUp() async throws {
            let (harness, tab, _) = try await open()
            harness.layout(tab)
            tab.content.focusList()
            _ = try openBox(tab)
            #expect(!tab.canPerform(.goEnclosingFolder))
            #expect(!tab.canPerform(.newTab))
            let before = tab.folderPath.string
            tab.perform(.goEnclosingFolder)
            tab.perform(.newTab)
            #expect(tab.folderPath == DiskPath(before))
            #expect(tab.group?.tabs.count == 1)
            // ⌘K again does not open a second box.
            tab.perform(.openLocationSheet)
            #expect(tab.dialogs.count == 1)
            DialogKeys.press(53, "\u{1b}", in: tab.window)
            #expect(tab.canPerform(.goEnclosingFolder))
            await close(harness)
        }

        // The pointer moving within the row it chose leaves the box as it is; moving onto another row chooses that row
        // and shows the box again.
        @Test func thePointerMovingWithinTheRowItChoseChangesNothingOnScreen() throws {
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled], backing: .buffered,
                defer: true)
            window.isReleasedWhenClosed = false
            let places = ["/a/One", "/a/Two", "/a/Three"].map { path in
                Place(
                    path: DiskPath(path), name: NodePath.basename(path), displayPath: path, isFavorite: true,
                    isVisited: true,
                    score: 1)
            }
            let box = GoToFolderBox(
                places: places, options: .goTo(currentPath: nil), timers: TestTimers(), requestCompletions: { _ in [] }
            )
            box.frame = NSRect(x: 0, y: 0, width: 400, height: 300)
            box.opened(in: window)
            defer { box.closed() }
            #expect(box.rowViews.count == 3)
            box.pointerMoved(over: 1, at: CGPoint(x: 10, y: 10))
            box.pointerMoved(over: 1, at: CGPoint(x: 12, y: 11))
            #expect(box.state.selectedIndex == 1)
            box.layoutSubtreeIfNeeded()
            #expect(!box.needsLayout)
            box.pointerMoved(over: 1, at: CGPoint(x: 14, y: 12))
            #expect(!box.needsLayout)
            #expect(box.rowViews.map(\.isSelected) == [false, true, false])
            box.pointerMoved(over: 2, at: CGPoint(x: 14, y: 30))
            #expect(box.state.selectedIndex == 2)
            #expect(box.needsLayout)
            #expect(box.rowViews.map(\.isSelected) == [false, false, true])
        }

        // Where the pointer was over a box's list is kept for its window only while the window is there.
        @Test func thePointerOfAWindowThatWentIsNotKept() throws {
            let before = GoToFolderBox.rememberedPointerCount
            weak var gone: NSWindow?
            autoreleasepool {
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: [.titled],
                    backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                let box = GoToFolderBox(
                    places: [], options: .goTo(currentPath: nil), timers: TestTimers(), requestCompletions: { _ in [] }
                )
                box.opened(in: window)
                box.pointerMoved(over: 0, at: CGPoint(x: 10, y: 10))
                #expect(GoToFolderBox.rememberedPointerCount == before + 1)
                box.closed()
                gone = window
            }
            try #require(gone == nil)
            #expect(GoToFolderBox.rememberedPointerCount == before)
        }

        // Typing a file path in another folder opens its containing folder, selects the file, scrolls to it, focuses
        // the list and records the containing folder as a Go To visit.
        @Test func typingAFilePathOpensItsFolderScrollsAndSelectsIt() async throws {
            let (harness, tab, _) = try await open()
            tab.perform(.viewAsDetails)
            harness.layout(tab)
            let alpha = path(harness, "Alpha")
            for index in 1...80 {
                let name = String(format: "file-%03d.txt", index)
                FileManager.default.createFile(atPath: alpha + "/" + name, contents: Data("x".utf8))
            }
            let target = alpha + "/file-075.txt"
            let box = try openBox(tab)
            DialogKeys.type(target, into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.content.selection.paths == [DiskPath(target)])
            #expect(tab.focusedPane == .content)
            #expect(harness.store.folders().first?.path == DiskPath(alpha))
            #expect(harness.store.folders().first?.visits.first?.kind == .goTo)
            // The list scrolled so the selected row is in view.
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            let list = try #require(tab.content.pane as? ListViewController)
            let rowIndex = try #require(tab.content.position(of: DiskPath(target)))
            #expect(list.isInView(index: rowIndex))
            await close(harness)
        }

        // Typing a file path in the folder already on screen stays there without pushing duplicate history, and scrolls
        // back to the file even if it was already selected and scrolled out of view.
        @Test func typingAFileInTheCurrentFolderScrollsToItWithoutPushingHistory() async throws {
            let (harness, tab, _) = try await open()
            tab.perform(.viewAsDetails)
            harness.layout(tab)
            let alpha = path(harness, "Alpha")
            for index in 1...80 {
                let name = String(format: "item-%03d.txt", index)
                FileManager.default.createFile(atPath: alpha + "/" + name, contents: Data("x".utf8))
            }
            _ = await tab.navigate(to: DiskPath(alpha))
            let target = alpha + "/item-075.txt"
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(target)) != nil })
            let historyBefore = tab.activePane.navigationHistory.paths
            tab.content.select(paths: [DiskPath(target)])
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            let list = try #require(tab.content.pane as? ListViewController)
            let rowIndex = try #require(tab.content.position(of: DiskPath(target)))
            // Scroll away to the top so the selected file is out of view.
            list.scrollPosition = (0, 0)
            #expect(!list.isInView(index: rowIndex))
            let box = try openBox(tab)
            DialogKeys.type("./item-075.txt", into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil })
            #expect(tab.activePane.navigationHistory.paths == historyBefore)
            #expect(tab.content.selection.paths == [DiskPath(target)])
            #expect(list.isInView(index: rowIndex))
            #expect(tab.focusedPane == .content)
            await close(harness)
        }

        // A symlink to a file opens the symlink's own folder and selects the symlink; a symlink to a folder still opens
        // the folder it points to.
        @Test func symlinkToFileSelectsTheLinkWhileSymlinkToFolderOpensTheFolder() async throws {
            let (harness, tab, _) = try await open()
            let alpha = path(harness, "Alpha")
            let beta = path(harness, "Beta")
            let realFile = beta + "/real.txt"
            FileManager.default.createFile(atPath: realFile, contents: Data("hi".utf8))
            let fileLink = alpha + "/alias.txt"
            try FileManager.default.createSymbolicLink(atPath: fileLink, withDestinationPath: realFile)
            let dirLink = alpha + "/to-beta"
            try FileManager.default.createSymbolicLink(atPath: dirLink, withDestinationPath: beta)

            let box1 = try openBox(tab)
            DialogKeys.type(fileLink, into: box1)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.content.selection.paths == [DiskPath(fileLink)])

            let box2 = try openBox(tab)
            DialogKeys.type(dirLink, into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, beta) })
            await close(harness)
        }

        // A package (.app) typed without a trailing slash selects the package in its parent folder; with a trailing
        // slash it opens inside the package. A regular file with a trailing slash stays in the box with an error.
        @Test func packagesSelectInParentUnlessTrailingSlashAndFileWithTrailingSlashFails() async throws {
            let (harness, tab, _) = try await open()
            let alpha = path(harness, "Alpha")
            let bundle = alpha + "/Sample.app"
            try FileManager.default.createDirectory(atPath: bundle + "/Contents", withIntermediateDirectories: true)
            let plainFile = alpha + "/plain.txt"
            FileManager.default.createFile(atPath: plainFile, contents: Data("x".utf8))

            let box1 = try openBox(tab)
            DialogKeys.type(bundle, into: box1)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.content.selection.paths == [DiskPath(bundle)])

            let box2 = try openBox(tab)
            DialogKeys.type(bundle + "/", into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, bundle) })

            let box3 = try openBox(tab)
            DialogKeys.type(plainFile + "/", into: box3)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box3.errorLabel.isHidden })
            #expect(tab.goToBox === box3)
            box3.onClose()
            await close(harness)
        }

        // A hidden file when Hidden Files is off opens its containing folder and shows a toast explaining why it isn't
        // shown; a file hidden by an active list filter clears the filter and selects it.
        @Test func hiddenFileShowsToastAndFilteredFileClearsFilter() async throws {
            let (harness, tab, _) = try await open()
            let alpha = path(harness, "Alpha")
            let hidden = alpha + "/.secret"
            let visible = alpha + "/report.txt"
            FileManager.default.createFile(atPath: hidden, contents: Data("s".utf8))
            FileManager.default.createFile(atPath: visible, contents: Data("r".utf8))

            let box1 = try openBox(tab)
            DialogKeys.type(hidden, into: box1)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.notifications?.toasts.entries.last?.title == "\u{201C}.secret\u{201D} is hidden")
            // The hint names Hidden Files' key and what it does.
            #expect(tab.notifications?.toasts.entries.last?.message?.hasSuffix(" shows hidden files") == true)

            tab.content.setFilter("zzz")
            #expect(await waitUntil { tab.content.entries.isEmpty })
            let box2 = try openBox(tab)
            DialogKeys.type(visible, into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && tab.content.selection.paths == [DiskPath(visible)] })
            #expect(tab.content.filter.isEmpty)
            await close(harness)
        }

        // Go To suggests files alongside folders in path mode (Tab completes a file without a trailing slash, and
        // Return reveals it), while Move To stays folders-only.
        @Test func pathCompletionsIncludeFilesInGoToButNotInMoveTo() async throws {
            let (harness, tab, timers) = try await open()
            let alpha = path(harness, "Alpha")
            let doc = alpha + "/report.txt"
            let reportsDir = alpha + "/Reports"
            FileManager.default.createFile(atPath: doc, contents: Data("r".utf8))
            try FileManager.default.createDirectory(atPath: reportsDir, withIntermediateDirectories: true)

            let box = try openBox(tab)
            DialogKeys.type(alpha + "/rep", into: box)
            timers.advance(0.35)
            #expect(await waitUntil { names(box) == ["Reports", "report.txt"] })
            #expect(box.rowViews.map(\.row.isDirectory) == [true, false])
            #expect(box.rowViews.map(\.glyph.isDirectory) == [true, false])
            // Tab completes a partial file path without a trailing slash and leaves focus in the field so Return
            // reveals it.
            DialogKeys.type(alpha + "/report.", into: box)
            timers.advance(0.35)
            #expect(await waitUntil { names(box) == ["report.txt"] })
            DialogKeys.press(48, "\t", in: tab.window)
            #expect(box.field.stringValue == doc)
            #expect(box.shell.holdsKeyboard)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.content.selection.paths == [DiskPath(doc)])

            let window = try #require(tab.window)
            let moveTo = tab.presentGoToBox(
                .moveTo([doc].map(DiskPath.init), currentPath: DiskPath(alpha), browse: { _ in nil }), in: window)
            DialogKeys.type(alpha + "/rep", into: moveTo)
            timers.advance(0.35)
            #expect(await waitUntil { names(moveTo) == ["Reports"] })
            #expect(moveTo.rowViews.map(\.row.name) == ["Reports"])
            moveTo.onClose()
            await close(harness)
        }

        // Reopening a package from Recents or Favorites opens its contents as a folder, not its parent.
        @Test func recentOrFavoritePackageReopensAsFolder() async throws {
            let (harness, tab, _) = try await open()
            let alpha = path(harness, "Alpha")
            let bundle = alpha + "/Sample.app"
            try FileManager.default.createDirectory(atPath: bundle + "/Contents", withIntermediateDirectories: true)
            harness.store.recordFolderVisit(DiskPath(bundle), kind: .goTo)

            let box = try openBox(tab)
            #expect(names(box) == ["Sample.app"])
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, bundle) })
            await close(harness)
        }

        // Clicking a file completion whose name ends in a literal space selects that exact file, not a trimmed sibling.
        @Test func fileCompletionWithTrailingSpaceSelectsExactSibling() async throws {
            let (harness, tab, timers) = try await open()
            let alpha = path(harness, "Alpha")
            let plain = alpha + "/report"
            let spaced = alpha + "/report "
            FileManager.default.createFile(atPath: plain, contents: Data("a".utf8))
            FileManager.default.createFile(atPath: spaced, contents: Data("b".utf8))

            let box = try openBox(tab)
            DialogKeys.type(alpha + "/report", into: box)
            timers.advance(0.35)
            #expect(await waitUntil { Set(names(box)) == ["report", "report "] })
            let spacedIndex = try #require(box.rowViews.firstIndex { $0.row.name == "report " })
            box.rowClicked(spacedIndex)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, alpha) })
            #expect(tab.content.selection.paths == [DiskPath(spaced)])
            await close(harness)
        }

        // Correcting a failed Go To to a file in the current folder clears the read error card, and a freshly created
        // visible file in the current folder is refreshed and selected rather than reported as hidden.
        @Test func correctingFailedGoToClearsErrorAndFreshVisibleFileRefreshesInsteadOfHiddenToast() async throws {
            let (harness, tab, _) = try await open()
            let alpha = path(harness, "Alpha")
            let existing = alpha + "/existing.txt"
            FileManager.default.createFile(atPath: existing, contents: Data("1".utf8))
            _ = await tab.navigate(to: DiskPath(alpha))
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(existing)) != nil })

            let box = try openBox(tab)
            DialogKeys.type(alpha + "/Nowhere", into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.errorLabel.isHidden })
            if case .error = tab.content.container.stateView.kind {
            } else {
                Issue.record("expected read error over the folder")
            }
            DialogKeys.type(existing, into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && tab.content.selection.paths == [DiskPath(existing)] })
            #expect(tab.content.container.stateView.kind == .none)

            // Create a brand-new visible file after the listing settled; Go To refreshes and selects it.
            let fresh = alpha + "/fresh-arrival.txt"
            FileManager.default.createFile(atPath: fresh, contents: Data("2".utf8))
            let box2 = try openBox(tab)
            DialogKeys.type(fresh, into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && tab.content.selection.paths == [DiskPath(fresh)] })
            #expect(tab.notifications?.toasts.entries.allSatisfy { !$0.title.contains("fresh-arrival.txt") } != false)
            await close(harness)
        }

        // ".." after a directory symlink follows the symlink on disk rather than collapsing lexically.
        @Test func dotDotAfterDirectorySymlinkResolvesOnDisk() async throws {
            let (harness, tab, _) = try await open()
            let work = path(harness, "Alpha")
            let shared = path(harness, "Beta")
            let subdir = shared + "/Sub"
            try FileManager.default.createDirectory(atPath: subdir, withIntermediateDirectories: true)
            let workNotes = work + "/notes.txt"
            let sharedNotes = shared + "/notes.txt"
            FileManager.default.createFile(atPath: workNotes, contents: Data("w".utf8))
            FileManager.default.createFile(atPath: sharedNotes, contents: Data("s".utf8))
            try FileManager.default.createSymbolicLink(atPath: work + "/link", withDestinationPath: subdir)

            let box = try openBox(tab)
            DialogKeys.type(work + "/link/../notes.txt", into: box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, shared) })
            #expect(tab.content.selection.paths == [DiskPath(sharedNotes)])
            await close(harness)
        }

        // Single- and double-quoted folder and file paths (including shell-escaped apostrophes and inner trailing
        // spaces) work in Go To, for both completions and submission.
        @Test func quotedFolderAndFilePathsOpenAndRevealItems() async throws {
            let (harness, tab, timers) = try await open()
            let folder = path(harness, "Alpha") + "/Bob's 2500-files"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            let trickyFile = folder + "/#1 game-of-life (final) copy 3.js"
            let plain = folder + "/report"
            let spaced = folder + "/report "
            FileManager.default.createFile(atPath: trickyFile, contents: Data("js".utf8))
            FileManager.default.createFile(atPath: plain, contents: Data("p".utf8))
            FileManager.default.createFile(atPath: spaced, contents: Data("s".utf8))

            // Single-quoted folder path with shell-escaped apostrophe opens the folder.
            let shellFolder = "'" + folder.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let box1 = try openBox(tab)
            DialogKeys.type(shellFolder, into: box1)
            #expect(box1.state.isPathMode)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, folder) })

            // Single-quoted file path with #, spaces, parentheses and apostrophe reveals the file and shows matches.
            _ = await tab.navigate(to: DiskPath(path(harness, "Beta")))
            let shellFile = "'" + trickyFile.replacingOccurrences(of: "'", with: "'\\''") + "'"
            let box2 = try openBox(tab)
            DialogKeys.type(shellFile, into: box2)
            timers.advance(0.35)
            #expect(await waitUntil { names(box2) == ["#1 game-of-life (final) copy 3.js"] })
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, folder) })
            #expect(tab.content.selection.paths == [DiskPath(trickyFile)])

            // Double-quoted file path with a literal trailing space preserves the space and selects the exact sibling.
            let box3 = try openBox(tab)
            DialogKeys.type("  \"\(spaced)\"  ", into: box3)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && tab.content.selection.paths == [DiskPath(spaced)] })
            await close(harness)
        }

        // Unquoted shell backslash-escaped paths (as dragged into Terminal) resolve when the literal path does not
        // exist, while a real filename containing a literal backslash still wins.
        @Test func unquotedBackslashEscapedPathFallsBackWithoutShadowingLiteralBackslash() async throws {
            let (harness, tab, timers) = try await open()
            let folder = path(harness, "Alpha") + "/My Folder"
            try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
            let escapedTarget = folder + "/#1 game-of-life (final) copy 3.js"
            let literalBackslash = folder + "/a\\ b.txt"
            let spaceTwin = folder + "/a b.txt"
            FileManager.default.createFile(atPath: escapedTarget, contents: Data("js".utf8))
            FileManager.default.createFile(atPath: literalBackslash, contents: Data("lit".utf8))
            FileManager.default.createFile(atPath: spaceTwin, contents: Data("sp".utf8))

            let shellEscaped =
                path(harness, "Alpha") + "/My\\ Folder/\\#1\\ game-of-life\\ \\(final\\)\\ copy\\ 3.js"
            let box1 = try openBox(tab)
            DialogKeys.type(shellEscaped, into: box1)
            timers.advance(0.35)
            #expect(await waitUntil { names(box1) == ["#1 game-of-life (final) copy 3.js"] })
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, folder) })
            #expect(tab.content.selection.paths == [DiskPath(escapedTarget)])

            // Literal backslash on disk takes precedence over unescaping.
            let box2 = try openBox(tab)
            DialogKeys.type(literalBackslash, into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(
                await waitUntil { tab.goToBox == nil && tab.content.selection.paths == [DiskPath(literalBackslash)] })

            // Escaped trailing space picks the spaced sibling rather than trimming to the unspaced twin.
            let plainReport = folder + "/report"
            let spacedReport = folder + "/report "
            try FileManager.default.createDirectory(atPath: plainReport, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: spacedReport, withIntermediateDirectories: true)
            let box3 = try openBox(tab)
            DialogKeys.type(folder.replacingOccurrences(of: " ", with: "\\ ") + "/report\\ ", into: box3)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { tab.goToBox == nil && samePath(tab.folderPath, spacedReport) })

            // An empty literal backslash folder never leaks completions from its unescaped twin.
            let literalEmpty = path(harness, "Alpha") + "/A\\ B"
            let spacedNonEmpty = path(harness, "Alpha") + "/A B"
            try FileManager.default.createDirectory(atPath: literalEmpty, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                atPath: spacedNonEmpty + "/child", withIntermediateDirectories: true)
            let box4 = try openBox(tab)
            DialogKeys.type(literalEmpty + "/", into: box4)
            timers.advance(0.35)
            #expect(await waitUntil { box4.emptyLabel.stringValue == "No items in this folder" })
            #expect(names(box4).isEmpty)
            box4.onClose()

            // A permission error on the literal path (EACCES) never silently falls back to an accessible twin.
            let locked = path(harness, "Alpha") + "/Locked\\ Dir"
            let unlockedTwin = path(harness, "Alpha") + "/Locked Dir"
            try FileManager.default.createDirectory(atPath: locked, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: unlockedTwin + "/file", withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
            #expect(!MainWindowController.literalIsAbsent(locked + "/file"))
            let eaccesTarget = await MainWindowController.typedGoToTarget(
                .typed(locked + "/file"), homePath: DiskPath.home.string, currentPath: tab.folderPath.string)
            #expect(eaccesTarget == .folder(DiskPath(locked + "/file")))
            await close(harness)
        }

        // Pasting a long path into an empty Go To box never shrinks the field when the clear button appears, and keeps
        // the text system's real insertion point visible on paste, Backspace, arrow-key navigation, mixed-direction
        // RTL text, and composed emoji.
        @Test func pastingALongPathKeepsTheCaretVisible() async throws {
            let (harness, tab, _) = try await open()
            let box = try openBox(tab)
            let window = try #require(tab.window)
            let emptyFieldFrame = box.field.frame
            let longPath =
                "'/Users/tcmudemirhan/zz-test-templates/2500-files/nested/folder/#1 game-of-life (final) copy 3.js'"
            let editor = try #require(box.field.currentEditor() as? NSTextView)
            editor.insertText(longPath, replacementRange: NSRange(location: 0, length: 0))
            window.contentView?.layoutSubtreeIfNeeded()
            #expect(!box.shell.clearButton.isHidden)
            #expect(box.field.frame == emptyFieldFrame)

            func caretRectInEditor() -> NSRect {
                let screenRect = editor.firstRect(
                    forCharacterRange: NSRange(location: editor.selectedRange.location, length: 0), actualRange: nil)
                return editor.convert(window.convertFromScreen(screenRect), from: nil)
            }

            let pasted = caretRectInEditor()
            #expect(pasted.maxX + 2 <= editor.visibleRect.maxX)
            #expect(pasted.minX >= editor.visibleRect.minX)

            // Hitting Backspace repeatedly on an overflowing path keeps the caret visibly inside the clip rect.
            for _ in 0..<3 {
                editor.deleteBackward(nil)
                let afterDelete = caretRectInEditor()
                #expect(afterDelete.maxX + 2 <= editor.visibleRect.maxX)
                #expect(afterDelete.minX >= editor.visibleRect.minX)
            }

            // Arrow-key movement without changing text fires the selection observer and keeps the caret visible with
            // margin at both ends of an overflowing path.
            editor.moveToBeginningOfLine(nil)
            let atStart = caretRectInEditor()
            #expect(atStart.minX >= editor.visibleRect.minX)
            #expect(atStart.maxX <= editor.visibleRect.maxX)
            editor.moveToEndOfLine(nil)
            let atEnd = caretRectInEditor()
            #expect(atEnd.maxX + 2 <= editor.visibleRect.maxX)
            #expect(atEnd.minX >= editor.visibleRect.minX)

            // Mixed-direction RTL text and composed emoji keep the text system's real caret rect inside visibleRect.
            let mixedPath =
                "/Users/tcmudemirhan/zz-test-templates/2500-files/nested/folder/שלום-עולם-مرحبا-\u{1F468}\u{200D}\u{1F469}\u{200D}\u{1F467}\u{200D}\u{1F466}"
            editor.selectedRange = NSRange(location: 0, length: (editor.string as NSString).length)
            editor.insertText(mixedPath, replacementRange: editor.selectedRange)
            let mixedEnd = caretRectInEditor()
            #expect(mixedEnd.minX >= editor.visibleRect.minX)
            #expect(mixedEnd.maxX + 2 <= editor.visibleRect.maxX)
            editor.moveLeft(nil)
            let mixedLeft = caretRectInEditor()
            #expect(mixedLeft.minX >= editor.visibleRect.minX)
            #expect(mixedLeft.maxX <= editor.visibleRect.maxX)
            box.onClose()
            await close(harness)
        }

        // Go To completions and Return both resolve ".." after a directory symlink on disk, and a missing path after
        // a symlink reports an error instead of silently opening an existing lexical sibling folder.
        @Test func goToCompletionsAndFailedSubmissionResolveSymlinkDotDotOnDisk() async throws {
            let (harness, tab, timers) = try await open()
            let root = path(harness, "Alpha")
            let work = root + "/work"
            let archiveSubdir = root + "/archive/2025"
            let lexicalMissing = work + "/Missing"
            try FileManager.default.createDirectory(atPath: work, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: archiveSubdir, withIntermediateDirectories: true)
            try FileManager.default.createDirectory(atPath: lexicalMissing, withIntermediateDirectories: true)
            FileManager.default.createFile(atPath: work + "/report.txt", contents: Data("work".utf8))
            let archiveReport = root + "/archive/report.txt"
            FileManager.default.createFile(atPath: archiveReport, contents: Data("archive".utf8))
            try FileManager.default.createSymbolicLink(atPath: work + "/current", withDestinationPath: archiveSubdir)

            // Completion suggests archive/report.txt (not work/report.txt).
            let box1 = try openBox(tab)
            DialogKeys.type(work + "/current/../rep", into: box1)
            timers.advance(0.35)
            #expect(await waitUntil { box1.state.rows.map(\.path) == [DiskPath(archiveReport)] })
            box1.onClose()

            // A missing folder under archive must fail rather than opening work/Missing.
            let box2 = try openBox(tab)
            DialogKeys.type(work + "/current/../Missing", into: box2)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box2.state.submitting && box2.state.error != nil })
            #expect(!samePath(tab.folderPath, lexicalMissing))
            box2.onClose()
            await close(harness)
        }

        // MARK: A new tab

        // ⌘↩ opens the folder chosen in a new tab after this one, in front, and closes the box; this tab stays where
        // it was.
        @Test func commandReturnOpensTheFolderInANewTabAndLeavesThisOneAlone() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let (before, history) = (tab.folderPath, tab.navigationHistory.paths)
            let box = try openBox(tab)
            #expect(box.hintLabel.stringValue == "⌘⌫ Remove from List   ⌘↩ New Tab")
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { group.tabs.count == 2 })
            let new = try #require(group.tabs.last)
            #expect(new !== tab && group.selected === new)
            #expect(await waitUntil { samePath(new.folderPath, path(harness, "Alpha")) })
            #expect(tab.goToBox == nil)
            #expect(tab.folderPath == before && tab.navigationHistory.paths == history)
            // The visit counts as a Go To, at once, as Return's does.
            #expect(await waitUntil { harness.store.folders().first?.visits.first?.kind == .goTo })
            #expect(samePath(harness.store.folders().first?.path ?? "", path(harness, "Alpha")))
            await close(harness)
        }

        // A click on a row with ⌘ held opens it in a new tab; ⌘ with another key held goes there in this tab.
        @Test func aCommandClickOnARowOpensItInANewTab() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            for name in ["Alpha", "Beta", "Gamma"] {
                harness.store.recordFolderVisit(DiskPath(path(harness, name)), kind: .stay)
            }
            let before = tab.folderPath.string
            let box = try openBox(tab)
            DialogKeys.type("a", into: box)
            #expect(names(box) == ["Alpha", "Gamma", "Beta"])
            box.rowClicked(1, modifiers: .command)
            #expect(await waitUntil { group.tabs.count == 2 })
            #expect(await waitUntil { samePath(group.tabs.last?.folderPath ?? "", path(harness, "Gamma")) })
            #expect(tab.goToBox == nil && tab.folderPath == DiskPath(before))
            let again = try openBox(tab)
            again.rowClicked(0, modifiers: [.command, .shift])
            #expect(await waitUntil { tab.goToBox == nil })
            #expect(group.tabs.count == 2)
            #expect(NodePath.basename(tab.folderPath.string) == "Gamma")
            await close(harness)
        }

        // A file's path opens its folder in the new tab, the file selected there and the list with the keyboard.
        @Test func commandReturnOnAFileOpensItsFolderInANewTabWithTheFileSelected() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            let alpha = path(harness, "Alpha")
            let file = alpha + "/report.txt"
            FileManager.default.createFile(atPath: file, contents: Data("x".utf8))
            let box = try openBox(tab)
            DialogKeys.type(file, into: box)
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { group.tabs.count == 2 })
            let new = try #require(group.tabs.last)
            #expect(await waitUntil { new.content.selection.paths == [DiskPath(file)] })
            #expect(samePath(new.folderPath, alpha))
            #expect(new.focusedPane == .content)
            #expect(tab.goToBox == nil)
            #expect(harness.store.folders().first?.path == DiskPath(alpha))
            #expect(harness.store.folders().first?.visits.first?.kind == .goTo)
            await close(harness)
        }

        // A path to nothing stays in the box with Go To's own error, and no tab opens.
        @Test func commandReturnOnAMissingPathShowsTheErrorAndOpensNoTab() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            let box = try openBox(tab)
            DialogKeys.type(path(harness, "Nowhere"), into: box)
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { !box.state.submitting && !box.errorLabel.isHidden })
            let inNewTab = box.errorLabel.stringValue
            #expect(group.tabs.count == 1 && tab.goToBox === box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.state.submitting && !box.errorLabel.isHidden })
            #expect(box.errorLabel.stringValue == inNewTab)
            await close(harness)
        }

        // A folder that is there but can't be read stays in the box with Go To's own error, as Return's does, rather
        // than a tab opening on the folder above it.
        @Test func commandReturnOnAnUnreadableFolderShowsTheErrorAndOpensNoTab() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            let locked = path(harness, "Locked")
            try FileManager.default.createDirectory(atPath: locked, withIntermediateDirectories: true)
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked) }
            let box = try openBox(tab)
            DialogKeys.type(locked + "/", into: box)
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { !box.state.submitting && !box.errorLabel.isHidden })
            let inNewTab = box.errorLabel.stringValue
            #expect(group.tabs.count == 1 && tab.goToBox === box)
            DialogKeys.press(36, "\r", in: tab.window)
            #expect(await waitUntil { !box.state.submitting && !box.errorLabel.isHidden })
            #expect(box.errorLabel.stringValue == inNewTab)
            box.onClose()
            await close(harness)
        }

        // A hidden file, with Hidden Files off, opens its folder in the new tab with nothing selected, and the toast
        // says why, as Return does; a file another app made since the folder was read is selected.
        @Test func commandReturnOnAHiddenFileSaysItIsHiddenInTheNewTab() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            let alpha = path(harness, "Alpha")
            let hidden = alpha + "/.secret"
            FileManager.default.createFile(atPath: hidden, contents: Data("s".utf8))
            let box = try openBox(tab)
            DialogKeys.type(hidden, into: box)
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { group.tabs.count == 2 })
            let new = try #require(group.tabs.last)
            #expect(
                await waitUntil { new.notifications?.toasts.entries.last?.title == "\u{201C}.secret\u{201D} is hidden" }
            )
            #expect(new.content.selection.paths.isEmpty)
            #expect(samePath(new.folderPath, alpha))

            // Alpha's listing is in the cache now; a file made since is still found.
            let fresh = alpha + "/fresh.txt"
            FileManager.default.createFile(atPath: fresh, contents: Data("f".utf8))
            let again = try openBox(new)
            DialogKeys.type(fresh, into: again)
            DialogKeys.press(36, "\r", modifiers: .command, in: new.window)
            #expect(await waitUntil { group.tabs.count == 3 })
            let third = try #require(group.tabs.first { $0 !== tab && $0 !== new })
            #expect(await waitUntil { third.content.selection.paths == [DiskPath(fresh)] })
            await close(harness)
        }

        // ⌘↩ by the menu keys' way while an input method composes is the input method's: no tab, the box stays.
        @Test func commandReturnWhileAnInputMethodComposesOpensNoTab() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let box = try openBox(tab)
            try DialogKeys.compose("a", in: box.field)
            let window = try #require(tab.window)
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: "\r",
                    charactersIgnoringModifiers: "\r",
                    isARepeat: false, keyCode: 36))
            _ = window.performKeyEquivalent(with: event)
            for _ in 0..<5 { await Task.yield() }
            #expect(tab.goToBox === box && !box.state.submitting && group.tabs.count == 1)
            box.onClose()
            await close(harness)
        }

        // At the tab limit the box closes and the notice says why no tab opened.
        @Test func commandReturnAtTheTabLimitTellsTheLimit() async throws {
            let (harness, tab, _) = try await open()
            let group = try #require(tab.group)
            group.tabLimit = group.tabs.count
            var told: [WindowNotice] = []
            harness.windows.showNotice = { notice, _ in told.append(notice) }
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let box = try openBox(tab)
            DialogKeys.press(36, "\r", modifiers: .command, in: tab.window)
            #expect(await waitUntil { told == [.tabLimit] })
            #expect(group.tabs.count == 1 && tab.goToBox == nil && !box.state.submitting)
            await close(harness)
        }

        // Open says Open in New Tab while ⌘ alone is held, wider to fit with Cancel beside it, and goes back when ⌘
        // is let go of, another modifier joins it, or the window stops being the key one. ⌘K's ⌘ is down as the box
        // opens: it says Open.
        @Test func openSaysNewTabWhileCommandIsHeld() async throws {
            let (harness, tab, _) = try await open()
            harness.store.recordFolderVisit(DiskPath(path(harness, "Alpha")), kind: .stay)
            let box = try openBox(tab)
            #expect(box.submitButton.title == "Open")
            let (open, gap) = (box.submitButton.frame, box.submitButton.frame.minX - box.cancelButton.frame.maxX)
            DialogKeys.hold(.command, in: tab.window)
            #expect(box.submitButton.title == "Open in New Tab")
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(box.submitButton.frame.width > open.width && box.submitButton.frame.maxX == open.maxX)
            #expect(box.submitButton.frame.width == box.submitButton.preferredWidth)
            #expect(box.submitButton.frame.minX - box.cancelButton.frame.maxX == gap)
            DialogKeys.hold([.command, .shift], in: tab.window)
            #expect(box.submitButton.title == "Open")
            DialogKeys.hold(.command, in: tab.window)
            #expect(box.submitButton.title == "Open in New Tab")
            DialogKeys.hold([], in: tab.window)
            #expect(box.submitButton.title == "Open")
            tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(box.submitButton.frame == open)
            DialogKeys.hold(.command, in: tab.window)
            NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: tab.window)
            #expect(box.submitButton.title == "Open")
            box.onClose()
            await close(harness)
        }
    }
}
