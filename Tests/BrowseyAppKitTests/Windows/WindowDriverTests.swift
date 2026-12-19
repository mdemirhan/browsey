// The window driver does what a test asks of it, as the window's own paths would
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct WindowDriverTests {
        @Test func selectsByNameRunsCommandsAndOpensFolders() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let driver = tab.driver
            #expect(driver.run(.viewAsDetails))
            #expect(driver.names.contains("Alpha"))
            driver.select(["Alpha"])
            #expect(driver.selectedNames == ["Alpha"])
            let alpha = try #require(driver.entries.first { $0.name == "Alpha" }).path.string
            #expect(await driver.open(alpha))
            #expect(NodePath.basename(driver.folder) == "Alpha")
            await driver.settled()
            #expect(tab.hasNothingUnderWay)
        }

        @Test func choosesPanesBySide() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let driver = tab.driver
            #expect(driver.pane(.other) == nil)
            #expect(driver.pane(.right) == nil)
            let right = tab.openSecondPane(at: DiskPath(harness.folder.path))
            #expect(await waitUntil { right.loaded })
            #expect(driver.pane(.other)?.pane === right)
            #expect(driver.pane(.right)?.pane === right)
            #expect(driver.pane(.left)?.pane === tab.panes.first)
        }

        // A key goes to what has the keyboard, as macOS hands it to the window: ↓ in the list moves the selection on.
        @Test func aKeyGoesToWhatHasTheKeyboard() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open()
            let driver = tab.driver
            #expect(driver.run(.viewAsDetails))
            harness.layout(tab)
            let names = driver.names
            try #require(names.count >= 2)
            driver.select([names[0]])
            driver.focusList()
            driver.press(125)
            #expect(await driver.until { driver.selectedNames == [names[1]] })
        }
    }
}
