// The sheet growing with its rows, the rows' heights, the button it opens on, the list behind it, on an explorer window
// that is never shown, with the app's real file operations on a temporary folder
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct CopyPasteSheetLookTests {
        private var reviews: CopyPasteReviewPresenter { CopyPasteReviewPresenter.shared }
        private var results: CopyPasteResultPresenter { CopyPasteResultPresenter.shared }

        private func write(_ window: WritingWindow, _ relative: String, _ text: String = "x") throws {
            try text.write(to: window.folder.appendingPathComponent(relative), atomically: true, encoding: .utf8)
        }

        private func reviewSheet(_ window: WritingWindow) async -> CopyPasteReviewSheet? {
            _ = await waitUntil { reviews.sheet?.window === window.tab.window && reviews.sheet?.window != nil }
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            return reviews.sheet?.window === window.tab.window ? reviews.sheet : nil
        }

        /// Copies `names` and pastes them into `folder` (the tab goes there first).
        private func paste(_ names: [String], into folder: String, _ window: WritingWindow) async {
            let tab = window.tab
            let paths = names.map { window.folder.appendingPathComponent($0).path }
            tab.services.clipboard.set(ClipboardRules.set(.copy, paths, capturedAt: "t"), from: nil)
            tab.clipboardChanged()
            tab.go(to: window.folder.appendingPathComponent(folder).path)
            _ = await waitUntil { NodePath.basename(tab.folderPath) == folder }
            tab.content.focusList()
            tab.perform(.pasteSelection)
        }

        // Add New Only lists the merged folder's conflicts under it: the sheet grows to show them all, its footer below
        // the last row. Each row after the first starts with its 1 pt line. A file's row is its name (15), its two cards
        // side by side (48: a line of 16 for the label and its tags, 4, a line of 16, 6 inside above and below), what
        // happens to it (15), 4 around the cards, 2 between the other lines and 8 above and below: 102. A folder's has
        // its "Inside" line too: 119.
        @Test func theSheetGrowsWithItsRowsWhenAddMissingListsThem() async throws {
            let window = try await WritingWindow.open()
            try FileManager.default.createDirectory(
                at: window.folder.appendingPathComponent("Beta/Shared/icons"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: window.folder.appendingPathComponent("Shared/icons"), withIntermediateDirectories: true)
            try write(window, "Shared/notes.txt", "new")
            try write(window, "Shared/icons/star.svg", "new")
            try write(window, "Beta/Shared/notes.txt", "old")
            try write(window, "Beta/Shared/icons/star.svg", "old")
            await paste(["Shared"], into: "Beta", window)
            let sheet = try #require(await reviewSheet(window))
            let before = sheet.frame.height
            #expect(sheet.rowViewsShown.count == 1)
            sheet.bar?.control.pick(.addMissing)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(sheet.rowViewsShown.count == 4)
            #expect(sheet.frame.height > before)
            // Every row shows: the list's room is the rows' height.
            #expect(sheet.scroll.frame.height >= sheet.list.frame.height)
            let rows = sheet.rowViewsShown
            #expect(rows.map(\.row?.name) == ["Shared", "icons", "star.svg", "notes.txt"])
            #expect(rows.map(\.frame.height) == [119, 119, 102, 102])
            #expect(rows.allSatisfy { $0.factCards.allSatisfy { $0.frame.height == 48 } })
            // The glyph and the choice are centered on the cards, a folder's as a file's, its "Inside" line below.
            for row in rows {
                let cards = row.factCards[0].frame
                #expect(abs(row.glyph.frame.midY - cards.midY) < 0.5)
                #expect(abs(row.popUp.frame.midY - cards.midY) < 0.5)
            }
            for (above, below) in zip(rows, rows.dropFirst()) { #expect(below.frame.minY == above.frame.maxY + 1) }
            #expect(sheet.list.separators.count == 3)
            DialogKeys.press(53, "\u{1b}", in: window.tab.window)
            await window.close()
        }

        // The review follows the window: as wide as it less 48, up to 900. The bar's new items link sits beside the
        // line under the buttons, never over them, and where the label and the five buttons don't fit on one line the
        // label goes above.
        @Test func theReviewFollowsTheWindowAndItsBarNeverOverlaps() async throws {
            let window = try await WritingWindow.open()
            try FileManager.default.createDirectory(
                at: window.folder.appendingPathComponent("Beta/Shared"), withIntermediateDirectories: true)
            try FileManager.default.createDirectory(
                at: window.folder.appendingPathComponent("Shared"), withIntermediateDirectories: true)
            try write(window, "Shared/notes.txt", "new")
            try write(window, "Beta/Shared/notes.txt", "old")
            try write(window, "fresh.txt", "new")
            await paste(["Shared", "fresh.txt"], into: "Beta", window)
            let sheet = try #require(await reviewSheet(window))
            let tabWindow = try #require(window.tab.window)
            let bar = try #require(sheet.bar)
            #expect(bar.control.segments.count == 5)
            #expect(!bar.link.isHidden)
            for width in [1400.0, 1000.0, 700.0, 560.0] {
                tabWindow.setContentSize(NSSize(width: width, height: 700))
                tabWindow.contentView?.layoutSubtreeIfNeeded()
                let sheetWidth = Double(sheet.frame.width)
                #expect(sheetWidth == min(900, width - 48), "\(width): \(String(format: "%.6f", sheetWidth))")
                #expect(!bar.link.frame.intersects(bar.control.frame))
                #expect(!bar.hint.frame.intersects(bar.link.frame))
                #expect(!bar.label.frame.intersects(bar.control.frame))
                #expect(bar.control.frame.maxX <= bar.bounds.maxX)
            }
            // At 560 the label is above the buttons.
            #expect(bar.label.frame.maxY <= bar.control.frame.minY)
            DialogKeys.press(53, "\u{1b}", in: tabWindow)
            await window.close()
        }

        // A conflict's two cards sit side by side with their tags beside their labels ("newer", "larger" on the side
        // they are true of), and one above the other where the row is too narrow for both.
        @Test func theCardsSayWhichSideIsNewerAndStackWhereTheRowIsNarrow() async throws {
            let window = try await WritingWindow.open()
            try write(window, "big.txt", String(repeating: "n", count: 40))
            try write(window, "Alpha/big.txt", "old")
            let older = Date(timeIntervalSinceNow: -86_400)
            try FileManager.default.setAttributes(
                [.modificationDate: older], ofItemAtPath: window.folder.appendingPathComponent("Alpha/big.txt").path)
            try write(window, "other.txt", "x")
            try write(window, "Alpha/other.txt", "y")
            await paste(["big.txt", "other.txt"], into: "Alpha", window)
            let sheet = try #require(await reviewSheet(window))
            let tabWindow = try #require(window.tab.window)
            tabWindow.setContentSize(NSSize(width: 1200, height: 700))
            tabWindow.contentView?.layoutSubtreeIfNeeded()
            let row = try #require(sheet.rowViewsShown.first { $0.row?.name == "big.txt" })
            let pasting = row.factCards[0]
            let there = row.factCards[1]
            #expect(pasting.tags.map(\.text) == ["newer", "larger"])
            #expect(pasting.tags.allSatisfy { $0.good })
            #expect(there.tags.isEmpty)
            #expect(pasting.frame.minY == there.frame.minY)
            #expect(pasting.frame.maxX < there.frame.minX)
            // The values of the two cards line up, tags or not.
            #expect(pasting.value.frame.minY == there.value.frame.minY)
            // The tags follow the label, and stay inside the card.
            let first = try #require(pasting.tags.first)
            #expect(first.frame.minX > pasting.label.frame.maxX)
            #expect(pasting.tags.allSatisfy { $0.frame.maxX <= pasting.bounds.maxX })
            tabWindow.setContentSize(NSSize(width: 560, height: 700))
            tabWindow.contentView?.layoutSubtreeIfNeeded()
            #expect(there.frame.minY > pasting.frame.maxY)
            #expect(pasting.frame.width == there.frame.width)
            DialogKeys.press(53, "\u{1b}", in: tabWindow)
            await window.close()
        }

        // The sheet opens on its start button with no focus ring (it is marked by its fill); the ring comes once Tab
        // is used. The button's focus blurs the list, so its selection is gray under the sheet, and the list has the
        // keyboard again once the sheet closes.
        @Test func theStartButtonOpensWithoutARingAndTheListGoesGrayUnderIt() async throws {
            let window = try await WritingWindow.open()
            try write(window, "a.txt", "new a")
            try write(window, "b.txt", "new b")
            try write(window, "Alpha/a.txt", "old a")
            try write(window, "Alpha/b.txt", "old b")
            await paste(["a.txt", "b.txt"], into: "Alpha", window)
            let sheet = try #require(await reviewSheet(window))
            let tabWindow = try #require(window.tab.window)
            #expect(tabWindow.firstResponder === sheet.primaryButton)
            #expect(sheet.buttons.allSatisfy { $0.suppressesFocusRing })
            let list = try #require(window.tab.content.pane as? ListViewController)
            #expect(!list.hasKeyboard)
            DialogKeys.press(48, "\t", in: tabWindow)
            #expect(sheet.buttons.allSatisfy { !$0.suppressesFocusRing })
            DialogKeys.press(53, "\u{1b}", in: tabWindow)
            #expect(sheet.window == nil)
            #expect(tabWindow.firstResponder === list.focusView)
            #expect(list.hasKeyboard)
            await window.close()
        }

        // A row's choice reads Replace in red; the other choices keep the system's color, and so does a Replace that
        // can't be done.
        @Test func theChoiceReadsReplaceInRed() {
            let palette = AppearanceModel.shared.theme.palette
            let popUp = ReviewChoicePopUp()
            func color(_ item: NSMenuItem?) -> NSColor? {
                item?.attributedTitle?.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
            }
            popUp.set([.skip, .keepBoth, .overwrite], selected: .overwrite, blockedReason: nil, label: "Choice for a")
            #expect(color(popUp.selectedItem) == NSColor(palette.danger))
            #expect(popUp.itemArray.prefix(2).allSatisfy { color($0) == nil })
            popUp.set([.skip, .keepBoth, .overwrite], selected: .skip, blockedReason: "Locked", label: "Choice for a")
            #expect(popUp.itemArray.allSatisfy { color($0) == nil })
        }

        // The result sheet holds the folder's changes from outside, but the operation's own read of the folder goes
        // through under it: what was pasted shows behind the sheet.
        @Test func theFolderBehindTheResultSheetShowsWhatWasPasted() async throws {
            let window = try await WritingWindow.open()
            let tab = window.tab
            let session = try #require(tab.writeActions?.session)
            let ui = try #require(WindowWriteUI.attached(to: session))
            try write(window, "Avatar.jsx", "pasted")
            let started = Date(timeIntervalSince1970: 0)
            let path = window.folder.appendingPathComponent("Avatar.jsx").path
            let items = [
                WriteOperationItem(sourcePath: "/src/Avatar.jsx", destinationPath: path, status: .completed),
                WriteOperationItem(
                    sourcePath: "/src/Other.jsx", destinationPath: nil, status: .failed, error: "No permission."),
            ]
            let result = WriteOperationResult(
                operationId: "op-1", action: .paste, status: .partial, targetPath: window.folder.path,
                startedAt: started, finishedAt: started,
                summary: CopyPasteOperationSummary(
                    topLevelItemCount: 2, totalItemCount: 2, completedItemCount: 1, failedItemCount: 1,
                    skippedItemCount: 0, cancelledItemCount: 0, completedByteCount: 0, totalBytes: nil),
                items: items, error: nil)
            let event = WriteOperationEvent(
                operationId: "op-1", action: .paste, status: .partial, totalItemCount: 2, result: result)
            // As the write's end does: the listings forgotten, the result, then the folder read again.
            tab.services.directoryService.cache.clear()
            ui.handle(.ended(event, inTabOnScreen: true))
            tab.reload()
            let sheet = try #require(results.sheet)
            #expect(tab.folderChangesHeld)
            #expect(await waitUntil { tab.content.entries.contains { $0.name == "Avatar.jsx" } })
            #expect(sheet.window != nil)
            #expect(tab.folderChangesHeld)
            sheet.doneButton.perform()
            #expect(!tab.folderChangesHeld)
            await window.close()
        }
    }
}
