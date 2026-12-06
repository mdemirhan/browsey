import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct TabGroupTests {
        @Test func savesTheTabsInTheOrderOfTheTabBar() async throws {
            let harness = try ExplorerHarness.windowless()
            let first = try await harness.open()
            let group = try #require(first.group)
            let folder = harness.folder
            group.openTab(path: folder.appending("Alpha").path, from: first)
            #expect(await waitUntil { group.tabs.count == 2 })

            // The system tab bar has the tabs in another order (a tab dragged along it).
            group.replaceTabs(group.tabs.reversed())
            #expect(
                harness.store.windowPreferences(group.recordID).openTabs.map(\.path) == [
                    folder.appending("Alpha").path, folder.path,
                ])
            await harness.close()
        }
    }
}
