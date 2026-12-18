// The Info panel in a window of its own, and how the panel keeps an item while the next one's answers come, on
// windows that are never shown
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct InfoPopOutTests {
        func texts(_ id: String, in tab: MainWindowController) -> [String] {
            guard let root = tab.window?.contentView?.superview else { return [] }
            return findViews(id, in: root).map(fieldText)
        }

        // While the Info window or a popover of a tab has the keyboard, the menus act on that tab.
        @Test func theMenusActOnTheTabTheInfoWindowDescribes() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let popOut = InfoPopOut.shared
            let before = popOut.owner
            defer { popOut.owner = before }
            let info = InfoPopOutWindow(
                contentRect: NSRect(x: 0, y: 0, width: 300, height: 300), styleMask: [.titled], backing: .buffered,
                defer: true)
            info.isReleasedWhenClosed = false
            popOut.owner = tab
            #expect(harness.windows.handle(for: info) === tab)
            // File ▸ the row of tag colors too, for the tab's selected item.
            let colors = MenuBarTagColors()
            colors.focusedWindow = { info }
            #expect(colors.tab == nil)
            let note = try #require(tab.content.listed.first { $0.name == "note.txt" }?.path)
            tab.content.applySelection(ContentSelection(paths: [note], anchorPath: note, leadPath: note))
            #expect(colors.tab === tab)
            popOut.owner = nil
            #expect(colors.tab == nil)
            #expect(harness.windows.handle(for: info) == nil)
            // A popover's window is a child of the window it hangs from.
            let window = try #require(tab.window)
            let child = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.borderless],
                backing: .buffered, defer: true)
            child.isReleasedWhenClosed = false
            window.addChildWindow(child, ordered: .above)
            defer { window.removeChildWindow(child) }
            #expect(harness.windows.handle(for: child) === tab)
            await harness.close()
        }

        // The app came to the front: the Info window comes up with the window it describes, and only then; not from
        // the Dock, not while hidden with a tab that went, not over Settings, a sheet or an alert with the keyboard.
        @Test func theInfoWindowComesUpWithTheAppOnlyOverTheWindowItDescribes() {
            func window() -> NSWindow {
                let window = NSWindow(
                    contentRect: NSRect(x: 0, y: 0, width: 100, height: 100), styleMask: [.titled],
                    backing: .buffered, defer: true)
                window.isReleasedWhenClosed = false
                return window
            }
            let info = window()
            let described = window()
            let settings = window()
            func comes(visible: Bool = true, docked: Bool = false, key: NSWindow?, described: NSWindow?) -> Bool {
                InfoPopOut.comesForwardOnActivation(
                    isVisible: visible, isMiniaturized: docked, key: key, described: described, popOut: info)
            }
            #expect(comes(key: described, described: described))
            #expect(!comes(visible: false, key: described, described: described))
            #expect(!comes(docked: true, key: described, described: described))
            #expect(!comes(key: settings, described: described))
            #expect(!comes(key: info, described: described))
            #expect(!comes(key: nil, described: described))
            #expect(!comes(key: described, described: nil))
        }

        // The window describing a tab that closed lets go of it, and hides until another tab takes it; another
        // tab's going changes nothing.
        @Test func theInfoWindowLetsGoOfATabThatClosed() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let other = try await harness.open()
            let popOut = InfoPopOut.shared
            let before = popOut.owner
            defer { popOut.owner = before }
            popOut.owner = tab
            popOut.ownerGone(other)
            #expect(popOut.owner === tab)
            popOut.ownerGone(tab)
            #expect(popOut.owner == nil)
            #expect(!(popOut.window?.isVisible ?? false))
            await harness.close()
        }

        // An item changed, and the Info panel hidden before its details were read again: they are read when it shows
        // again, where the mark that they were stale went at the ask and the read never ran.
        @Test func detailsStaleWhenThePanelWasHiddenAreReadWhenItShows() async throws {
            final class Reads: @unchecked Sendable {
                private let lock = NSLock()
                private var count = 0
                func add() { lock.withLock { count += 1 } }
                var value: Int { lock.withLock { count } }
            }
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let info = try #require(tab.infoController)
            let timers = TestTimers()
            info.setTimers(timers)
            let reads = Reads()
            info.detailsReader = { path, sidecars, cancel in
                reads.add()
                return InfoDetailsReader.read(path.string, sidecars: sidecars, cancel: cancel)
            }
            tab.perform(.toggleInfoPanel)
            tab.content.select(paths: [harness.folder.appending("note.txt").path].map(DiskPath.init))
            await timers.advanceAndDrain(InfoMetrics.fetchDelay + 0.05)
            #expect(await waitUntil { reads.value == 1 && !info.isAsking })
            await timers.advanceAndDrain(0.1)
            #expect(reads.value == 1)
            info.itemsChanged()
            tab.perform(.toggleInfoPanel)
            await timers.advanceAndDrain(InfoMetrics.fetchDelay + 0.2)
            #expect(reads.value == 1)
            tab.perform(.toggleInfoPanel)
            await timers.advanceAndDrain(InfoMetrics.fetchDelay + 0.05)
            #expect(await waitUntil { reads.value == 2 && !info.isAsking })
            // And once: the answer cleared the mark.
            await timers.advanceAndDrain(InfoMetrics.fetchDelay + 0.2)
            #expect(reads.value == 2)
            await harness.close()
        }

        // Moving on before the answers come shows an item once the wait from the first change has run out: a key
        // held down doesn't keep the panel on the item it started from.
        @Test func theWaitRunsFromTheFirstChange() async throws {
            let harness = try ExplorerHarness.windowless()
            for name in ["a.txt", "b.txt", "c.txt"] {
                try "x".write(to: harness.folder.appending(name), atomically: true, encoding: .utf8)
            }
            let tab = try await harness.open()
            tab.perform(.toggleInfoPanel)
            harness.layout(tab)
            let info = try #require(tab.infoController)
            let timers = TestTimers()
            info.setTimers(timers)
            let folderName = harness.folder.path.split(separator: "/").last.map(String.init) ?? ""
            await timers.advanceAndDrain(InfoMetrics.fetchDelay + InfoMetrics.frameInterval + 0.05)
            #expect(await waitUntil { texts("infoPanel.name", in: tab) == [folderName] })
            // The details never come in time: only the wait shows another item.
            info.detailsReader = { _, _, cancel in
                for _ in 0..<100 where !cancel.isCancelled { usleep(10_000) }
                return nil
            }
            info.holdGrace = 0.3
            // 0.12s after a.txt and b.txt (0.24s total < 0.3s) stays on the previous item; another 0.12s after c.txt
            // (0.36s >= 0.3s from the first change, even though only 0.12s after c.txt) fires the hold deadline.
            tab.content.select(paths: [harness.folder.appending("a.txt").path].map(DiskPath.init))
            await timers.advanceAndDrain(0.12)
            #expect(texts("infoPanel.name", in: tab) == [folderName])
            tab.content.select(paths: [harness.folder.appending("b.txt").path].map(DiskPath.init))
            await timers.advanceAndDrain(0.12)
            #expect(texts("infoPanel.name", in: tab) == [folderName])
            tab.content.select(paths: [harness.folder.appending("c.txt").path].map(DiskPath.init))
            await timers.advanceAndDrain(0.12)
            #expect(texts("infoPanel.name", in: tab) != [folderName])
            await harness.close()
        }
    }
}
