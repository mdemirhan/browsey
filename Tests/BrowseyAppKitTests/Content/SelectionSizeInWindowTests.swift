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

        // A folder changed by another app (a file written inside it) while several items are selected, the Info panel
        // open: the panel's dates are the folder's as it is now, though what was read of it before the change is kept.
        @Test func theInfoPanelSaysTheDatesOfAFolderChangedElsewhere() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Parent")
            let changed = folder.appendingPathComponent("A")
            for name in ["A", "B"] {
                try FileManager.default.createDirectory(
                    at: folder.appendingPathComponent(name), withIntermediateDirectories: true)
            }
            let before = Date(timeIntervalSince1970: 1_600_000_000)
            try FileManager.default.setAttributes([.modificationDate: before], ofItemAtPath: changed.path)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let info = try #require(tab.infoController)
            // Their details read, as the List's rows on screen read them.
            tab.content.requestMetadata(for: [changed.path, folder.appendingPathComponent("B").path])
            #expect(await waitUntil { !tab.content.isReadingDetails })
            #expect(tab.content.metadata(for: changed.path)?.modifiedAt == before)
            // The Icons view, whose items on screen read no details.
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.mode == .icons })
            // A file written inside it: the change names the file, not the folder, whose date changes with it.
            let written = changed.appendingPathComponent("new.txt")
            try "new".write(to: written, atomically: true, encoding: .utf8)
            let after = Date(timeIntervalSince1970: 1_700_000_000)
            try FileManager.default.setAttributes([.modificationDate: after], ofItemAtPath: changed.path)
            tab.services.directoryService.cache.clear()
            window.harness.windows.folderChanged(
                windowID: tab.windowID, FolderChange(path: tab.folderPath, changedPaths: [written.path]))
            #expect(await waitUntil { tab.content.listedEntry(at: changed.path)?.listedModifiedAt == after })
            window.select(["A", "B"])
            let facts = try #require(info.selectionFactsShown)
            #expect(facts.modified.contains(after) && !facts.modified.contains(before), "\(facts.modified)")
            await window.close()
        }

        // Several files selected in the Icons view, the Info panel open, one of them rewritten by another app: the
        // panel's total is of the files as they are now, as the status bar's is.
        @Test func theInfoPanelSaysTheTotalOfFilesRewrittenElsewhere() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Two")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let a = folder.appendingPathComponent("a.txt")
            let b = folder.appendingPathComponent("b.txt")
            try String(repeating: "a", count: 26).write(to: a, atomically: true, encoding: .utf8)
            try String(repeating: "b", count: 10).write(to: b, atomically: true, encoding: .utf8)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let info = try #require(tab.infoController)
            tab.content.requestMetadata(for: [a.path, b.path])
            #expect(await waitUntil { !tab.content.isReadingDetails })
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.mode == .icons })
            try String(repeating: "c", count: 58).write(to: a, atomically: true, encoding: .utf8)
            tab.services.directoryService.cache.clear()
            window.harness.windows.folderChanged(
                windowID: tab.windowID, FolderChange(path: tab.folderPath, changedPaths: [a.path]))
            #expect(await waitUntil { tab.content.listedEntry(at: a.path)?.sizeBytes == 58 })
            window.select(["a.txt", "b.txt"])
            #expect(info.selectionSizeShown?.totalBytes == 68, "\(String(describing: info.selectionSizeShown))")
            await window.close()
        }

        // A file gone since the folder was read, read again and found gone: the Info panel's total of several items
        // doesn't count the size the listing had for it, as the List's Size column shows none.
        @Test func theInfoPanelCountsNoSizeForAFileReadAsGone() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Gone")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let a = folder.appendingPathComponent("a.txt")
            let b = folder.appendingPathComponent("b.txt")
            try String(repeating: "a", count: 100).write(to: a, atomically: true, encoding: .utf8)
            try String(repeating: "b", count: 50).write(to: b, atomically: true, encoding: .utf8)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let info = try #require(tab.infoController)
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.mode == .icons })
            // Gone with no word of it to the pane, as before its folder is read again.
            try FileManager.default.removeItem(at: a)
            tab.services.directoryService.cache.clear()
            tab.content.requestMetadata(for: [a.path, b.path])
            #expect(await waitUntil { !tab.content.isReadingDetails })
            window.select(["a.txt", "b.txt"])
            #expect(info.selectionSizeShown?.totalBytes != 150, "\(String(describing: info.selectionSizeShown))")
            await window.close()
        }

        // The same search run again (Search Again) after another app rewrote a result: the status bar says its size as
        // it is now, and its details, read before, are read again as it is now.
        @Test func searchAgainSaysTheSizeOfAResultRewrittenElsewhere() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Found")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let note = folder.appendingPathComponent("notes.txt")
            try String(repeating: "a", count: 26).write(to: note, atomically: true, encoding: .utf8)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let bar = tab.content.contentShell.pathBarRow
            let field = try #require(tab.searchField)
            field.stringValue = "notes"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            #expect(await waitUntil(timeout: .seconds(30)) { tab.content.searchDisplay?.isRunning == false })
            #expect(await waitUntil { tab.content.entries.contains { $0.name == "notes.txt" } })
            tab.content.select(paths: [note.path])
            tab.content.requestMetadata(for: [note.path])
            #expect(await waitUntil { !tab.content.isReadingDetails })
            #expect(await waitUntil { bar.statusLine.size == .size(sizeBytes: 26, canRefresh: false) })
            try String(repeating: "b", count: 58).write(to: note, atomically: true, encoding: .utf8)
            let run = tab.content.searchDisplay?.run
            tab.search.session.rerun()
            #expect(
                await waitUntil(timeout: .seconds(30)) {
                    tab.content.searchDisplay?.run != run && tab.content.searchDisplay?.isRunning == false
                })
            // A search run again starts with nothing selected.
            tab.content.select(paths: [note.path])
            #expect(
                await waitUntil { bar.statusLine.size == .size(sizeBytes: 58, canRefresh: false) },
                "\(String(describing: bar.statusLine.size))")
            tab.content.requestMetadata(for: [note.path])
            #expect(await waitUntil { tab.content.metadata(for: note.path)?.sizeBytes == 58 })
            await window.close()
        }
    }
}
