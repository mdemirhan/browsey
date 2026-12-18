// Wrap Lines turned off and on again in the Viewer, on screen: the long lines wrap at the pane's width again
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowGUITests {
    @MainActor
    @Suite struct ViewerWrapLinesGUITests {
        /// The width the text view is, drawn, and the width the pane shows of it beside the line numbers.
        private func widths(_ viewer: ViewerController) -> (text: CGFloat, shown: CGFloat) {
            viewer.view.window?.layoutIfNeeded()
            viewer.view.window?.displayIfNeeded()
            let clip = viewer.scrollView.contentView
            return (viewer.textView.frame.width, clip.bounds.width - clip.contentInsets.left - clip.contentInsets.right)
        }

        // Drawn unwrapped, the text view grows as wide as its longest line; wrapped again, in Read and in Edit, it is
        // back to the pane's width and its lines wrap there, without opening the file again. It stayed as wide as its
        // longest line, and the lines ran past the edge until the file was opened again.
        @Test func wrapLinesTurnedBackOnWrapsAtThePanesWidth() async throws {
            let harness = try ExplorerHarness()
            let file = harness.folder.appending("long.txt")
            try Data(
                (1...40).map { "line \($0) " + String(repeating: "word ", count: 60) }.joined(separator: "\n").utf8
            ).write(to: file)
            let tab = try await harness.open()
            tab.window?.setContentSize(MainWindowController.defaultContentSize)
            harness.layout(tab)
            let pane = tab.activePane
            tab.perform(.refreshOrApplySearchSort)
            #expect(await waitUntil { pane.content.listed.contains { $0.name == "long.txt" } })
            let path = try #require(pane.content.listed.first { $0.name == "long.txt" }?.path.string)
            tab.focusPane(pane)
            pane.content.select(paths: [DiskPath(path)])
            tab.perform(.viewFile)
            #expect(await waitUntil { pane.viewer != nil })
            let viewer = try #require(pane.viewer)
            #expect(await waitUntil { !viewer.textView.string.isEmpty })
            for editing in [false, true] {
                if editing { viewer.setEditing(true) }
                #expect(viewer.isEditing == editing)
                let wrapped = widths(viewer)
                #expect(wrapped.shown > 0 && abs(wrapped.text - wrapped.shown) < 1, "wrapped at first: \(wrapped)")
                #expect(viewer.runBarCommand(.viewerWrapLines))
                #expect(await waitUntil { widths(viewer).text > wrapped.shown + 100 }, "the long lines run on")
                #expect(viewer.runBarCommand(.viewerWrapLines))
                _ = widths(viewer)
                await settle()
                let again = widths(viewer)
                #expect(abs(again.text - again.shown) < 1, "wrapped again at the pane's width: \(again)")
                let lineWidth = again.shown - viewer.textView.textContainerInset.width * 2
                #expect(viewer.textView.textContainer.map { abs($0.size.width - lineWidth) < 1 } == true)
            }
            await harness.close()
        }
    }
}
