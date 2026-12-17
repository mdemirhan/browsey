// ⌘V with an image or text on the system's clipboard and no files to paste: a toast names Paste as File's key
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor @Suite struct PasteHintTests {
        private func toasts(_ tab: MainWindowController) -> [String] {
            tab.notifications?.toasts.entries.map(\.title) ?? []
        }

        // An image or text points to Paste as File under its key; Move Items Here, and a clipboard with nothing on
        // it, say nothing (they beep).
        @Test func pasteWithAnImageOrTextPointsToPasteAsFile() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            // The tab's write commands need the app's file operations.
            let operations = AppWriteOperations(
                userData: harness.folder.url, directoryService: harness.services.directoryService,
                windows: harness.windows, trash: .standIn, emptyTrash: { (true, nil) }, log: { _ in })
            let board = harness.pasteboard

            board.clearContents()
            board.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png)
            tab.perform(.editPaste)
            let image = PasteAsFile.pasteHintTitle(.image, pasteAsFileKey: "\u{21E7}\u{2318}V")
            #expect(image == "Use \u{21E7}\u{2318}V to save the copied image as a file")
            #expect(await waitUntil { toasts(tab).contains(image) })

            board.clearContents()
            board.setString("milk\neggs", forType: .string)
            tab.perform(.pasteSelection)
            let text = PasteAsFile.pasteHintTitle(.text, pasteAsFileKey: "\u{21E7}\u{2318}V")
            #expect(await waitUntil { toasts(tab).contains(text) })

            // Nothing is said: the toasts are cleared first, so the same hint shown again would be seen.
            tab.notifications?.toasts.clear()
            tab.perform(.moveItemsHere)
            board.clearContents()
            tab.perform(.editPaste)
            #expect(await waitUntil { !tab.services.clipboard.hasPendingSystemWork })
            await drainMainQueue()
            #expect(toasts(tab).isEmpty)
            withExtendedLifetime(operations) {}
            await harness.close()
        }
    }
}
