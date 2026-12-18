// Every part of a window sets its timers on the window's clock, and a clock put in later reaches them all
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct WindowClockTests {
        private func isWindowClock(_ timers: any TimerScheduling, of tab: MainWindowController) -> Bool {
            (timers as? WindowClock) === tab.clock
        }

        @Test func everyPartSetsItsTimersOnTheWindowsClock() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let right = tab.openSecondPane(at: DiskPath(harness.folder.path))
            #expect(await waitUntil { right.loaded })
            for pane in tab.panes {
                #expect(isWindowClock(pane.timers, of: tab))
                #expect(isWindowClock(pane.content.timers, of: tab))
                #expect(isWindowClock(pane.content.contentShell.pathBarRow.timers, of: tab))
                #expect(isWindowClock(pane.content.contentShell.pathBarRow.editor.timers, of: tab))
                #expect(isWindowClock(pane.content.contentShell.pathBarRow.pathBar.timers, of: tab))
                #expect(isWindowClock(pane.search.session.timers, of: tab))
            }
            #expect(isWindowClock(tab.dragDrop.timers, of: tab))
            #expect(isWindowClock(tab.explorerToolbar.timers, of: tab))
            let info = try #require(tab.infoController)
            #expect(isWindowClock(info.timers, of: tab))
            let viewer = tab.makeViewer(in: tab.activePane)
            #expect(isWindowClock(viewer.timers, of: tab))
            #expect(isWindowClock(viewer.pictures.main.timers, of: tab))
            // Previews, made when the view is chosen, takes the list's clock.
            #expect(tab.driver.run(.viewAsPreviewGrid))
            let previews = try #require(await previewsShown(in: tab))
            #expect(isWindowClock(previews.timers, of: tab))
        }

        private func previewsShown(in tab: MainWindowController) async -> PreviewsViewController? {
            _ = await waitUntil { tab.content.pane is PreviewsViewController }
            return tab.content.pane as? PreviewsViewController
        }

        @Test func thePastesPreparingWaitIsOnTheWindowsClock() async throws {
            let window = try await WritingWindow.open()
            defer { Task { await window.harness.close() } }
            let writes = try #require(window.tab.writeActions)
            #expect(isWindowClock(writes.preparingTimers, of: window.tab))
        }

        // The parts were made before the clock was put in: their timers run on it all the same.
        @Test func aClockPutInLaterIsTheOneThePartsUse() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let pane = tab.activePane
            let timers = TestTimers()
            tab.useClock(timers)
            var fired = false
            _ = pane.timers.schedule(after: 1) { fired = true }
            #expect(timers.pending == 1)
            timers.advance(0.5)
            #expect(!fired)
            timers.advance(0.5)
            #expect(fired)
            #expect(pane.content.timers.now == timers.now)
        }
    }
}
