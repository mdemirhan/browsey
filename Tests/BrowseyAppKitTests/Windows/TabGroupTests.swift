import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct TabGroupTests {
        // AppKit's tab bar has no public type: its parts go by their class names.
        @Test func theTabBarsPartsGoByTheirNames() {
            final class NSTabBarStandIn: NSView {}
            final class NSTabButtonStandIn: NSButton {}
            #expect(ExplorerTabGroup.isTabBarView(NSTabBarStandIn()))
            #expect(ExplorerTabGroup.isTabBarView(NSTabButtonStandIn()))
            #expect(!ExplorerTabGroup.isTabBarView(NSView()))
            #expect(!ExplorerTabGroup.isTabBarView(NSButton()))
        }

        @Test func savesTheTabsInTheOrderOfTheTabBar() async throws {
            let harness = try ExplorerHarness.windowless()
            let first = try await harness.open()
            let group = try #require(first.group)
            let folder = harness.folder
            group.openTab(path: DiskPath(folder.appending("Alpha").path), from: first)
            #expect(await waitUntil { group.tabs.count == 2 })

            // The system tab bar has the tabs in another order (a tab dragged along it).
            group.replaceTabs(group.tabs.reversed())
            #expect(
                harness.store.windowPreferences(group.recordID).openTabs.map(\.path?.string) == [
                    folder.appending("Alpha").path, folder.path,
                ])
            await harness.close()
        }

        // A tab closed before another tab came to the front hands the front back to the tab it opened over, not to the
        // tab on its right; once another tab has been in front, or that tab is gone, the row decides.
        @Test func aTabClosedRightAfterOpeningGoesBackToTheTabItOpenedOver() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let first = try await harness.open()
            let group = try #require(first.group)
            let alpha = DiskPath(harness.folder.appending("Alpha").path)
            group.openTab(path: alpha, from: first)
            try #require(await waitUntil { group.tabs.count == 2 })
            let last = group.tabs[1]
            group.select(first)

            // New Tab, Duplicate Tab, Open in New Tab and Reopen Closed Tab open after the tab in front, `last` on their
            // right.
            let opens: [() -> Void] = [
                { group.openNewTab(from: first) },
                { group.duplicateTab(first) },
                { group.openTab(path: alpha, from: first) },
                { group.reopenClosedTab(from: first) },
            ]
            for open in opens {
                open()
                try #require(await waitUntil { group.tabs.count == 3 })
                let opened = group.tabs[1]
                #expect(group.selected === opened)
                group.closeTab(opened)
                try #require(await waitUntil { group.tabs.count == 2 })
                #expect(group.selected === first)
            }

            // Dragged to the end of the row, where the tab on its left would take over.
            group.openNewTab(from: first)
            try #require(await waitUntil { group.tabs.count == 3 })
            var opened = group.tabs[1]
            group.replaceTabs([first, last, opened])
            group.closeTab(opened)
            try #require(await waitUntil { group.tabs.count == 2 })
            #expect(group.selected === first)

            // Dragged out of the window and back.
            group.openNewTab(from: first)
            try #require(await waitUntil { group.tabs.count == 3 })
            opened = group.tabs[1]
            group.replaceTabs([first, last])
            group.replaceTabs([first, opened, last])
            group.select(opened)
            group.closeTab(opened)
            try #require(await waitUntil { group.tabs.count == 2 })
            #expect(group.selected === last)

            // Another tab in front in between.
            group.openNewTab(from: first)
            try #require(await waitUntil { group.tabs.count == 3 })
            opened = group.tabs[1]
            group.select(last)
            group.select(opened)
            group.closeTab(opened)
            try #require(await waitUntil { group.tabs.count == 2 })
            #expect(group.selected === last)

            // The tab it opened over closed meanwhile, from behind.
            group.select(first)
            group.openNewTab(from: first)
            try #require(await waitUntil { group.tabs.count == 3 })
            opened = group.tabs[1]
            group.closeTab(first)
            try #require(await waitUntil { group.tabs.count == 2 })
            #expect(group.selected === opened)
            group.closeTab(opened)
            try #require(await waitUntil { group.tabs.count == 1 })
            #expect(group.selected === last)
        }
    }
}
