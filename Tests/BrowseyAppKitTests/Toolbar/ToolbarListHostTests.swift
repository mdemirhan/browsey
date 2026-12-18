// The Undo History and Activity lists over a stand-in for their tab: what they open, and which other lists they close
import AppKit
import BrowseyFoundation
import BrowseyOperations
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ToolbarListHostTests {
        /// A tab as the lists see it: a window never shown, with a button to open them under, and the other lists it
        /// was asked to close.
        final class StandIn: ToolbarListHost {
            let window: NSWindow?
            let button = NSButton(frame: NSRect(x: 20, y: 300, width: 30, height: 30))
            let preferences = AppPreferences.defaults()
            let history = UndoHistory()
            var toolbarUndoHistory: UndoHistory? { history }
            var closed: [String] = []

            init() {
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 800, height: 400), styleMask: [.titled],
                    backing: .buffered, defer: true)
                window.contentView?.addSubview(button)
                self.window = window
            }

            func closeClipboardList() { closed.append("clipboard") }
            func closeUndoHistoryList() { closed.append("undoHistory") }

            /// Escape, as the window's events reach an open list.
            func escape() {
                guard let window,
                    let event = NSEvent.keyEvent(
                        with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                        windowNumber: window.windowNumber, context: nil, characters: "\u{1B}",
                        charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53)
                else { return }
                _ = WindowEventRouting.intercept(event, in: window)
            }
        }

        // With nothing done there is nothing to list, and nothing opens. Opening, it closes the clipboard's list and
        // leaves Activity's; it follows the history while open; Escape closes it.
        @Test func theUndoHistoryListClosesTheClipboardsAsItOpensAndFollowsTheHistory() {
            let tab = StandIn()
            let list = TabUndoHistory(tab: tab)
            list.toggle(from: tab.button)
            #expect(!list.isOpen)
            #expect(tab.closed.isEmpty)

            tab.history.record(UndoToolbarTests.rename("/p/a", "/p/b"))
            list.toggle(from: tab.button)
            #expect(list.isOpen)
            #expect(tab.closed == ["clipboard"])
            #expect(list.view?.content.undo.map(\.title) == ["Rename"])
            tab.history.record(UndoToolbarTests.rename("/p/c", "/p/d"))
            #expect(list.view?.content.undo.map(\.items) == [["c → d"], ["a → b"]])

            tab.escape()
            #expect(!list.isOpen)
            list.toggle(from: tab.button)
            #expect(list.isOpen)
            list.toggle(from: tab.button)
            #expect(!list.isOpen)
        }

        // With nothing running nothing opens. Opening, it closes both the clipboard's list and the Undo History; Escape
        // closes it.
        @Test func theActivityListClosesTheClipboardsAndTheUndoHistoryAsItOpens() {
            let tab = StandIn()
            let center = ActivityCenter()
            center.jobs = { nil }
            center.runs = { [] }
            let list = TabActivity(tab: tab, center: center)
            list.toggle(from: tab.button)
            #expect(!list.isOpen)
            #expect(tab.closed.isEmpty)

            center.diskImageOpening("/Volumes/Share/Backup.dmg", ended: nil)
            list.toggle(from: tab.button)
            #expect(list.isOpen)
            #expect(tab.closed == ["clipboard", "undoHistory"])
            #expect(list.view != nil)

            tab.escape()
            #expect(!list.isOpen)
        }
    }
}
