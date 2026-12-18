// With the tree focused, Open opens the folder; only Return and ⌘↓ fold it
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct OpenFromTheTreeTests {
        /// A tab on its folder with the tree focused and the row of `Alpha` selected, not opened.
        private func openedOnARow(_ harness: ExplorerHarness) async throws -> (MainWindowController, String) {
            let tab = try await harness.open()
            let alpha = harness.folder.appending("Alpha").path
            let model = tab.sidebarController.model
            #expect(await waitUntil { model.nodes[DiskPath(alpha)] != nil })
            tab.perform(.focusTreePane)
            model.restoreSelected(.filesystem(DiskPath(alpha)))
            #expect(tab.focusedPane == .tree)
            return (tab, alpha)
        }

        // File > Open and ⌘O
        @Test func openOpensTheSelectedFolderAndLeavesItsBranchAlone() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, alpha) = try await openedOnARow(harness)
            let model = tab.sidebarController.model
            let expanded = model.nodes[DiskPath(alpha)]?.expanded

            tab.perform(.openSelection)
            #expect(await waitUntil { tab.shownFolderPath == DiskPath(alpha) })
            #expect(model.selected == .filesystem(DiskPath(alpha)))
            #expect(tab.canGoBack)
            #expect(model.nodes[DiskPath(alpha)]?.expanded == expanded)
            await harness.close()
        }

        // The toolbar's Open is the same command.
        @Test func theToolbarsOpenOpensTheSelectedFolderToo() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, alpha) = try await openedOnARow(harness)
            tab.updatePreferences { $0.topToolbarItems = [.openSelection] }
            harness.layout(tab)
            let open = try #require(tab.explorerToolbar.button(.openSelection))
            open.onClick?()
            #expect(await waitUntil { tab.shownFolderPath == DiskPath(alpha) })
            await harness.close()
        }

        // Return and ⌘↓ still open the tree's node: they read and unfold the folder, and what is on screen stays.
        @Test func openingTheNodeStillFoldsTheBranch() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, alpha) = try await openedOnARow(harness)
            let model = tab.sidebarController.model
            let shown = tab.shownFolderPath
            #expect(tab.sidebarController.openSelection())
            #expect(await waitUntil { model.nodes[DiskPath(alpha)]?.loaded == true })
            #expect(tab.shownFolderPath == shown)
            await harness.close()
        }
    }
}
