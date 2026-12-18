// Closing the Viewer puts the view it was opened from back where it was scrolled, in every view: the lead in view
// stays where it was on screen, and a lead the Viewer went to out of that view is brought into view from there.
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ViewerKeepsThePlaceTests {
        nonisolated static let views: [AppCommand] = [
            .viewAsIcons, .viewAsList, .viewAsDetails, .viewAsPreviewGrid, .viewAsPreviewRows,
        ]

        private func scroller(_ tab: MainWindowController) throws -> any RevealScroller {
            try #require(tab.content.pane as? any RevealScroller)
        }

        private func leadIsInView(_ tab: MainWindowController) throws -> Bool {
            let lead = try #require(tab.content.selection.leadPath)
            let index = try #require(tab.content.entries.firstIndex { $0.path == DiskPath(lead.string) })
            return try scroller(tab).isInView(index: index)
        }

        @Test(arguments: Self.views)
        func closingTheViewerKeepsWhereTheViewWasScrolled(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try harness.makeFolder(named: "Many", files: 400).path
            let tab = try await harness.open(path)
            tab.perform(view)
            try #require(await waitUntil { tab.content.entries.count == 400 && tab.content.pane != nil })
            harness.layout(tab)
            let mode = tab.content.mode

            // Scrolled into the middle, an item in view selected near the top of what shows: the view coming back
            // scrolled to it from the top would show it at the bottom edge.
            tab.content.pane?.scrollPosition =
                view == .viewAsList ? (top: 0, left: 2_000) : (top: 2_000, left: 0)
            let shown = try (0..<400).filter { try scroller(tab).isInView(index: $0) }
            let chosen = try #require(shown.first)
            tab.content.select(paths: [DiskPath(tab.content.entries[chosen].path.string)])
            let place = try #require(tab.content.pane?.scrollPosition)
            #expect(place.top > 0 || place.left > 0, "scrolled away from the start")

            #expect(tab.viewFile())
            #expect(tab.content.mode == .viewer)
            #expect(await tab.closeViewer(in: tab.activePane))
            harness.layout(tab)
            #expect(tab.content.mode == mode)
            let back = try #require(tab.content.pane?.scrollPosition)
            #expect(back.top == place.top && back.left == place.left, "back where it was, \(back) for \(place)")
            #expect(try leadIsInView(tab))

            // The Viewer steps to a file out of that view: the view comes back there, then shows it.
            #expect(tab.viewFile())
            tab.content.select(paths: [DiskPath(tab.content.entries[399].path.string)])
            #expect(await tab.closeViewer(in: tab.activePane))
            harness.layout(tab)
            #expect(try leadIsInView(tab))
        }
    }
}
