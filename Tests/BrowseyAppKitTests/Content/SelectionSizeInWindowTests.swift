// The size of what is selected in the status bar, as it is now on disk, in views with no rows on screen to read it
// again
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing
import os

@testable import BrowseyAppKit
@testable import BrowseyFileSystem

extension ExplorerWindowlessTests {
    @MainActor @Suite struct SelectionSizeInWindowTests {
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
            tab.content.requestMetadata(for: [note.path].map(DiskPath.init))
            #expect(await waitUntil { !tab.content.isReadingDetails })
            window.select(["other.txt"])
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.content.mode == .viewer })
            try String(repeating: "b", count: 58).write(to: note, atomically: true, encoding: .utf8)
            tab.services.directoryService.cache.clear()
            window.harness.windows.folderChanged(
                windowID: tab.windowID,
                FolderChange(path: DiskPath(tab.folderPath), changedPaths: [note.path].map(DiskPath.init)))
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
            tab.content.requestMetadata(
                for: [changed.path, folder.appendingPathComponent("B").path].map(DiskPath.init))
            #expect(await waitUntil { !tab.content.isReadingDetails })
            #expect(tab.content.metadata(for: DiskPath(changed.path))?.modifiedAt == before)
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
                windowID: tab.windowID,
                FolderChange(path: DiskPath(tab.folderPath), changedPaths: [written.path].map(DiskPath.init)))
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(changed.path))?.listedModifiedAt == after })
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
            tab.content.requestMetadata(for: [a.path, b.path].map(DiskPath.init))
            #expect(await waitUntil { !tab.content.isReadingDetails })
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.mode == .icons })
            try String(repeating: "c", count: 58).write(to: a, atomically: true, encoding: .utf8)
            tab.services.directoryService.cache.clear()
            window.harness.windows.folderChanged(
                windowID: tab.windowID,
                FolderChange(path: DiskPath(tab.folderPath), changedPaths: [a.path].map(DiskPath.init)))
            #expect(await waitUntil { tab.content.listedEntry(at: DiskPath(a.path))?.sizeBytes == 58 })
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
            tab.content.requestMetadata(for: [a.path, b.path].map(DiskPath.init))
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
            tab.content.select(paths: [DiskPath(note.path)])
            tab.content.requestMetadata(for: [note.path].map(DiskPath.init))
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
            tab.content.select(paths: [DiskPath(note.path)])
            #expect(
                await waitUntil { bar.statusLine.size == .size(sizeBytes: 58, canRefresh: false) },
                "\(String(describing: bar.statusLine.size))")
            tab.content.requestMetadata(for: [note.path].map(DiskPath.init))
            #expect(await waitUntil { tab.content.metadata(for: DiskPath(note.path))?.sizeBytes == 58 })
            await window.close()
        }

        // More results of the same run coming in (another poll) is not the search run again: what was read of the
        // results' details stays as read, not marked changed, so the rows on screen don't read it again at every poll.
        @Test func anotherPollOfTheSameRunKeepsTheDetailsRead() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("Polled")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let first = folder.appendingPathComponent("first.txt")
            let second = folder.appendingPathComponent("second.txt")
            for file in [first, second] { try "x".write(to: file, atomically: true, encoding: .utf8) }
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            let reads = OSAllocatedUnfairLock(initialState: 0)
            let read = tab.content.loaders.metadata
            tab.content.loaders.metadata = { folder, paths, added, kinds in
                if paths.contains(where: { $0 == DiskPath(first.path) }) { reads.withLock { $0 += 1 } }
                return await read(folder, paths, added, kinds)
            }
            let engine = ScriptedEngine()
            engine.items = [first.path]
            tab.search.session.engine = engine
            let field = try #require(tab.searchField)
            field.stringValue = "txt"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            #expect(await waitUntil { tab.content.entries.count == 1 })
            tab.content.requestMetadata(for: [first.path].map(DiskPath.init))
            #expect(await waitUntil { !tab.content.isReadingDetails })
            #expect(tab.content.metadata(for: DiskPath(first.path)) != nil)
            let readsBefore = reads.withLock { $0 }
            let run = tab.content.searchDisplay?.run
            engine.items.append(second.path)
            #expect(await waitUntil { tab.content.entries.count == 2 })
            #expect(tab.content.searchDisplay?.run == run)
            #expect(!tab.content.detailsNow(at: DiskPath(first.path)).changed)
            // Nothing read again for it, now or a moment later as the rows ask.
            #expect(await waitUntil { !tab.content.hasPendingBackgroundReads })
            await drainMainQueue()
            #expect(reads.withLock { $0 } == readsBefore, "\(reads.withLock { $0 }) reads, \(readsBefore) before")
            engine.done = true
            await window.close()
        }

        // A read of a result's details still under way as the same search runs again answers with what it found before
        // another app rewrote the file: that answer keeps nothing, and the file is read again as it is now.
        @Test func aReadUnderWayAsSearchRunsAgainIsReadAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = harness.folder.appending("InFlight")
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let note = folder.appendingPathComponent("notes.txt")
            try String(repeating: "a", count: 26).write(to: note, atomically: true, encoding: .utf8)
            let window = try await WritingWindow.open(folder.path, in: harness)
            let tab = window.tab
            // Each read of it finds what is on disk then, and is held until let go, as a read on a slow disk would be.
            let held = OSAllocatedUnfairLock(initialState: true)
            let read = tab.content.loaders.metadata
            tab.content.loaders.metadata = { folder, paths, added, kinds in
                let found = await read(folder, paths, added, kinds)
                if paths.contains(where: { $0 == DiskPath(note.path) }) {
                    while held.withLock({ $0 }) { try? await Task.sleep(for: .milliseconds(10)) }
                }
                return found
            }
            let field = try #require(tab.searchField)
            field.stringValue = "notes"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            #expect(await waitUntil(timeout: .seconds(30)) { tab.content.searchDisplay?.isRunning == false })
            #expect(await waitUntil { tab.content.entries.contains { $0.name == "notes.txt" } })
            tab.content.requestMetadata(for: [note.path].map(DiskPath.init))
            // Under way, and nothing read of it yet.
            #expect(await waitUntil { tab.content.isReadingDetails })
            #expect(tab.content.metadata(for: DiskPath(note.path)) == nil)
            try String(repeating: "b", count: 58).write(to: note, atomically: true, encoding: .utf8)
            let run = tab.content.searchDisplay?.run
            tab.search.session.rerun()
            #expect(
                await waitUntil(timeout: .seconds(30)) {
                    tab.content.searchDisplay?.run != run && tab.content.searchDisplay?.isRunning == false
                })
            held.withLock { $0 = false }
            #expect(
                await waitUntil {
                    tab.content.metadata(for: DiskPath(note.path))?.sizeBytes == 58
                        && !tab.content.detailsNow(at: DiskPath(note.path)).changed
                }, "\(String(describing: tab.content.metadata(for: DiskPath(note.path))?.sizeBytes))")
            await window.close()
        }

        // Moving only the lead across a large selection reuses the cached selection entries, status summary, and
        // command entries instead of rescanning thousands of items on every step.
        @Test func steppingLeadAcrossLargeSelectionStaysConstantWork() async throws {
            let harness = try ExplorerHarness.windowless()
            let tab = try await harness.open()
            let folder = harness.folder.path
            let entries: [DirectoryEntry] = (0..<5_000).map { i in
                let name = String(format: "IMG_%04d.JPG", i)
                return DirectoryEntry(
                    path: "\(folder)/\(name)", name: name, fileExtension: "JPG", kind: .file,
                    isHidden: false, isSymlink: false, sizeBytes: 4_000_000 + Int64(i),
                    modifiedMs: 1_700_000_000_000, createdMs: 1_700_000_000_000)
            }
            tab.content.show(folder: folder, entries: entries, selecting: nil, keepingScroll: false)
            let paths = entries.map(\.path)
            tab.content.select(paths: paths, leadingWithFirstListed: true)
            _ = tab.menuState
            await drainMainQueue()
            let versionBefore = tab.content.selectionItemsVersion

            let (_, stepSeconds) = CPUTime.measureThread {
                for i in 1...20 {
                    var next = tab.content.selection
                    next.leadPath = paths[i]
                    tab.content.selectionChanged(next)
                    _ = tab.menuState
                }
            }
            #expect(tab.content.selectionItemsVersion == versionBefore)
            // 20 lead steps + menu builds over 5,000 selected items took ~400 ms unoptimized before caching.
            #expect(stepSeconds < 0.2, "20 lead steps over 5,000 selected items took \(stepSeconds)s")

            // Dropping one item updates the selection version and status summary immediately.
            tab.content.select(paths: Array(paths.prefix(2)), leadingWithFirstListed: true)
            #expect(tab.content.selectionItemsVersion != versionBefore)
            #expect(
                tab.content.contentShell.pathBarRow.statusLine.size
                    == .size(sizeBytes: 8_000_001, canRefresh: false))
            await harness.close()
        }
    }
}
