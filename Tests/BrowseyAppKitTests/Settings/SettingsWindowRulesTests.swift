import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SettingsWindowRulesTests {
    typealias Kit = SettingsTestKit

    /// Asking for the tab on screen changes nothing: the Shortcuts search stays.
    @Test func askingForTheTabOnScreenKeepsTheShortcutsSearch() throws {
        let (controller, _) = Kit.make(tab: .shortcuts)
        let before = try #require(controller.settingsView.page?.shortcuts)
        before.setQuery("dup")
        controller.show(tab: .shortcuts)
        let after = try #require(controller.settingsView.page?.shortcuts)
        #expect(after === before)
        #expect(after.searchField.text == "dup")
    }

    /// A row dropped in a gap of the table goes to the place the gap shows, the fixed row never counting.
    @Test func aDroppedRowGoesWhereTheGapIs() {
        let target = { (from: Int, row: Int, offset: Int) in
            SettingsListView.dropTarget(from: from, aboveTableRow: row, offset: offset, count: 5)
        }
        // Down: the gap above row 3 is after row 2 once row 0 has left.
        #expect(target(0, 3, 0) == 2)
        // To the end, past the last row.
        #expect(target(0, 5, 0) == 4)
        // Up, to the top; with a fixed row first, the top gap is above table row 1.
        #expect(target(4, 0, 0) == 0)
        #expect(target(4, 1, 1) == 0)
        #expect(target(2, 2, 1) == 1)
        // Next to itself: it stays.
        #expect(target(2, 2, 0) == nil)
        #expect(target(2, 3, 0) == nil)
        #expect(target(2, 4, 1) == nil)
    }

    /// The folder-size choice's description says what each choice does, where, and what to use elsewhere.
    @Test func folderSizeChoiceHasItsDescription() throws {
        let (controller, _) = Kit.make(tab: .general)
        let row = try Kit.row("Calculate folder sizes automatically", in: controller)
        #expect(
            row.descriptionText?.stringValue
                == "Browsey calculates the size of the selected folders, or of the folder you’re in when nothing is "
                + "selected. It does this while the Info panel is open, or always. With Always, the sizes show in the "
                + "status bar and the Size column even when the panel is closed. This works in your home folder and "
                + "for apps anywhere. For other folders, choose File ▸ Calculate Size.")
    }
}
