import AppKit
import BrowseyFoundation
import BrowseyTestSupport
// Rename's key in the menu bar following what Return does in the view in front, set in place
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct RenameKeyFollowsViewTests {
        // Return renames in the List, so Rename shows no key; in the Viewer view Return is the file's, and Rename shows
        // F2. Going back and forth sets the key on the same item of the same menu bar: nothing is built again.
        @Test func renamesKeyChangesInPlaceAsTheViewChanges() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, _) = try await harness.openList()
            let menu = MainMenu(windows: harness.windows, focusedWindow: { tab.window })
            menu.build()
            defer { NSApp.mainMenu = nil }
            let bar = try #require(NSApp.mainMenu)
            let rename = try #require(menu.built?.itemsByID[AppCommand.renameSelection.rawValue])
            #expect(rename.keyEquivalent.isEmpty)

            menu.follow(.viewer)

            #expect(NSApp.mainMenu === bar)
            #expect(menu.built?.itemsByID[AppCommand.renameSelection.rawValue] === rename)
            #expect(rename.keyEquivalent == MenuKeyEquivalent.parse("F2")?.key)
            #expect(rename.keyEquivalentModifierMask == [])

            menu.follow(.list)

            #expect(NSApp.mainMenu === bar)
            #expect(rename.keyEquivalent.isEmpty)
            await harness.close()
        }
    }
}
