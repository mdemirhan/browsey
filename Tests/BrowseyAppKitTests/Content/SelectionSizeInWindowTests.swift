// The size of what is selected in the status bar, as it is now on disk, in views with no rows on screen to read it
// again
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor @Suite(.restoresWindowSeams) struct SelectionSizeInWindowTests {
        // A file rewritten by another app while the Viewer view shows another, then stepped to: the status bar says its
        // size as it is now, though no row on screen read its details again after the change.
        @Test func theViewerSaysTheSizeOfAFileRewrittenElsewhere() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Notes")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let note = folder.appendingPathComponent("notes.txt")
            try String(repeating: "a", count: 26).write(to: note, atomically: true, encoding: .utf8)
            try "other".write(to: folder.appendingPathComponent("other.txt"), atomically: true, encoding: .utf8)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let bar = tab.content.contentShell.pathBarRow
            window.select(["notes.txt"])
            #expect(await waitUntil { bar.statusLine.size == .size(sizeBytes: 26, canRefresh: false) })
            // Its details read, as the List's row on screen reads them.
            tab.content.requestMetadata(for: [note.path])
            #expect(await waitUntil { !tab.content.isReadingDetails })
            window.select(["other.txt"])
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.content.mode == .viewer })
            try String(repeating: "b", count: 58).write(to: note, atomically: true, encoding: .utf8)
            tab.services.directoryService.cache.clear()
            window.harness.windows.folderChanged(
                windowID: tab.windowID, FolderChange(path: tab.folderPath, changedPaths: [note.path]))
            #expect(await waitUntil { tab.content.entries.first { $0.name == "notes.txt" }?.sizeBytes == 58 })
            window.select(["notes.txt"])
            #expect(
                await waitUntil { bar.statusLine.size == .size(sizeBytes: 58, canRefresh: false) },
                "\(String(describing: bar.statusLine.size))")
            await window.close()
        }
    }
}
