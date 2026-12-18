// Listing refreshes, lazy entry indices, pane index reuse, and search status-only updates
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ListingRefreshAndLookupTests {
        private func png(red: CGFloat, blue: CGFloat) throws -> Data {
            let rep = try #require(
                NSBitmapImageRep(
                    bitmapDataPlanes: nil, pixelsWide: 64, pixelsHigh: 64, bitsPerSample: 8, samplesPerPixel: 3,
                    hasAlpha: false, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
            let color = NSColor(deviceRed: red, green: 0, blue: blue, alpha: 1)
            for x in 0..<64 {
                for y in 0..<64 { rep.setColor(color, atX: x, y: y) }
            }
            return try #require(rep.representation(using: .png, properties: [:]))
        }

        private func isBlue(_ image: NSImage?) -> Bool {
            guard let image, let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                return false
            }
            let rep = NSBitmapImageRep(cgImage: cgImage)
            guard let color = rep.colorAt(x: rep.pixelsWide / 2, y: rep.pixelsHigh / 2)?.usingColorSpace(.deviceRGB)
            else { return false }
            return color.blueComponent > 0.5 && color.redComponent < 0.5
        }

        private func sharesBuffer(_ left: [DirectoryEntry], _ right: [DirectoryEntry]) -> Bool {
            left.count == right.count
                && left.withUnsafeBufferPointer { first in
                    right.withUnsafeBufferPointer { second in
                        first.baseAddress == second.baseAddress
                    }
                }
        }

        // Opening Info with nothing selected resolves the folder on screen without building the listed-entry index.
        @Test func infoPanelForCurrentFolderDoesNotBuildListedIndex() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Many", files: 20)
            let tab = try await harness.open(folder.path)
            #expect(await waitUntil { tab.content.entries.count == 20 })
            #expect(tab.content.selection.isEmpty)
            #expect(!tab.content.hasListedIndexCacheForTests)

            tab.perform(.toggleInfoPanel)
            let resolved = try #require(tab.infoController?.resolved)
            #expect(DiskPath(resolved.item.path) == DiskPath(folder.path))
            #expect(!tab.content.hasListedIndexCacheForTests)
            await harness.close()
        }

        // A search rooted above the open folder can return that folder itself: Info still resolves its listed entry.
        @Test func infoPanelResolvesOpenFolderWhenSelectedInAncestorSearch() async throws {
            let harness = try ExplorerHarness.windowless()
            let child = try harness.makeFolder(named: ".SubFolder", files: 1)
            let tab = try await harness.open(child.path)
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            let parent = child.deletingLastPathComponent().path
            engine.finds = { request in
                request.rootPath == DiskPath(parent) ? ([".SubFolder"], false, false) : ([], false, false)
            }

            tab.search.session.submit(".SubFolder")
            tab.search.session.changeRoot(DiskPath(parent))
            #expect(tab.content.searchDisplay != nil)
            #expect(tab.content.entries.count == 1)
            let resultPath = tab.content.entries[0].path.string
            #expect(DiskPath(resultPath) == DiskPath(child.path))
            tab.content.select(paths: [DiskPath(resultPath)])

            tab.perform(.toggleInfoPanel)
            let resolved = try #require(tab.infoController?.resolved)
            #expect(DiskPath(resolved.item.path) == DiskPath(child.path))
            #expect(resolved.item.name == ".SubFolder")
            // A synthesized folderEntry sets isHidden = false; the listed search entry preserves isHidden = true.
            #expect(resolved.item.isHidden)
            await harness.close()
        }

        // A quiet unchanged relist with empty selection keeps lookup indices unbuilt and adopts the fresh array buffer.
        @Test(arguments: [AppCommand.viewAsDetails, .viewAsIcons, .viewAsList])
        func quietUnchangedRelistAdoptsFreshBufferWithoutBuildingIndices(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Quiet", files: 12)
            let tab = try await harness.open(folder.path)
            tab.perform(view)
            #expect(await waitUntil { tab.content.entries.count == 12 })
            let previous = tab.content.listed
            let versionBefore = tab.content.keysVersion
            let listingBefore = (tab.content.pane as? ItemGridPane)?.listing

            // Make a distinct array buffer with equal entries.
            var fresh = previous
            fresh.reserveCapacity(fresh.count + 4)
            #expect(!sharesBuffer(previous, fresh))

            tab.content.show(
                folder: tab.folderPath, entries: fresh, selecting: nil, keepingScroll: true, changedPaths: [])

            #expect(tab.content.keysVersion == versionBefore)
            #expect(!tab.content.hasListedIndexCacheForTests)
            #expect(!tab.content.hasPositionsCacheForTests)
            #expect(sharesBuffer(tab.content.listed, fresh))
            #expect(sharesBuffer(tab.content.entries, fresh))
            if let list = tab.content.pane as? ListViewController {
                #expect(!list.hasRowCacheForTests)
                #expect(sharesBuffer(list.entries, fresh))
            } else if let grid = tab.content.pane as? ItemGridPane {
                #expect(!grid.hasIndexCache)
                #expect(grid.listing === listingBefore)
                #expect(sharesBuffer(grid.entries, fresh))
            } else {
                Issue.record("Unexpected pane type")
            }
            await harness.close()
        }

        // Switching grouping to None after showing grouped headers must clear the groups even when the raw listing is
        // unchanged.
        @Test func groupedToUngroupedWithIdenticalListingClearsGroupHeaders() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Grouped", files: 6)
            let tab = try await harness.open(folder.path)
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.entries.count == 6 })
            let list = try #require(tab.content.pane as? ListViewController)

            let identical = tab.content.listedWhole
            tab.content.setView(
                sortBy: tab.content.sortBy, direction: tab.content.sortDirection,
                foldersFirst: tab.content.foldersFirst, includeHidden: tab.content.includeHidden, groupBy: .name)
            tab.content.show(
                folder: tab.folderPath, entries: identical, selecting: nil, keepingScroll: true, changedPaths: [])
            #expect(!tab.content.groups.isEmpty)
            #expect(!list.groups.isEmpty)

            // `setView` updates groupBy before the incoming folder read arrives.
            tab.content.setView(
                sortBy: tab.content.sortBy, direction: tab.content.sortDirection,
                foldersFirst: tab.content.foldersFirst, includeHidden: tab.content.includeHidden, groupBy: .none)
            tab.content.show(
                folder: tab.folderPath, entries: identical, selecting: nil, keepingScroll: true, changedPaths: [])

            #expect(tab.content.groups.isEmpty)
            #expect(list.groups.isEmpty)
            #expect(list.rows.isEmpty)
            await harness.close()
        }

        // With a relative date filter (Yesterday) active across midnight, an identical raw listing changes the filtered
        // entries: the pane must reload so its keys match the controller's.
        @Test func unchangedRawListingAcrossMidnightDateFilterReloadsPaneKeys() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Dated", files: 2)
            let tab = try await harness.open(folder.path)
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.entries.count == 2 })
            let list = try #require(tab.content.pane as? ListViewController)

            let calendar = Calendar.current
            let day1 = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 10, hour: 12)))
            let day2 = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 11, hour: 12)))
            let day3 = try #require(calendar.date(from: DateComponents(year: 2026, month: 6, day: 12, hour: 12)))
            var currentNow = day2
            tab.content.now = { currentNow }

            var snapshot = tab.content.listedWhole
            snapshot[0].modifiedMs = Int64(day1.timeIntervalSince1970 * 1000)
            snapshot[1].modifiedMs = Int64(day2.timeIntervalSince1970 * 1000)
            tab.content.show(
                folder: tab.folderPath, entries: snapshot, selecting: nil, keepingScroll: true, changedPaths: [])
            tab.perform(.toggleFilterBar)
            // Dynamic day buckets show concrete dates ("Yesterday · Jun 10") while legacy saved "date:yesterday" rolls
            // forward across midnight when the exact same snapshot is delivered again.
            let dayRows = tab.content.filterMenuRows(.date)
            #expect(dayRows.contains { $0.value.title.hasPrefix("Yesterday") })
            tab.content.toggleFilterValue(DateChoice.recent(.yesterday).id, in: .date)
            #expect(tab.content.entryKeys == [DiskPath(snapshot[0].path.string)])
            #expect(list.keys == tab.content.entryKeys)

            // Cross midnight and deliver the exact same raw snapshot: Yesterday now matches snapshot[1] instead.
            currentNow = day3
            tab.content.show(
                folder: tab.folderPath, entries: snapshot, selecting: nil, keepingScroll: true, changedPaths: [])
            #expect(tab.content.entryKeys == [DiskPath(snapshot[1].path.string)])
            #expect(list.keys == tab.content.entryKeys)
            await harness.close()
        }

        // Repainting a grouped List row updates the rendered cell past a group header without building rowByPath, and
        // reloading a single changed row in place keeps rowByPath cold too.
        @Test func groupedListRepaintUpdatesCellAndSingleRowReloadAvoidsFullDictionary() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Rows", files: 10)
            let opened = try await harness.openList(folder.path)
            let tab = opened.tab
            let list = try #require(tab.content.pane as? ListViewController)

            // Group by Name so a header row sits at table row 0 before the first item row (row 1).
            let raw = tab.content.listedWhole
            tab.content.setView(
                sortBy: tab.content.sortBy, direction: tab.content.sortDirection,
                foldersFirst: tab.content.foldersFirst, includeHidden: tab.content.includeHidden, groupBy: .name)
            tab.content.show(
                folder: tab.folderPath, entries: raw, selecting: nil, keepingScroll: true, changedPaths: [])
            harness.layout(tab)
            list.table.layoutSubtreeIfNeeded()
            #expect(!list.rows.isEmpty)
            #expect(!list.hasRowCacheForTests)

            let versionBefore = tab.content.keysVersion
            let targetIndex = 0
            let targetKey = tab.content.entryKeys[targetIndex]
            let targetPath = tab.content.entries[targetIndex].path.string
            let targetRow = 1
            let barBefore = try #require(list.bar(atRow: targetRow))
            let updatedSize: Int64 = 123_456
            let expectedSizeText = SizeText.size(updatedSize)
            #expect(barBefore.sizeCell.label.stringValue != expectedSizeText)

            // Reload a single changed row in place while `rowsCache` is cold.
            var updated = tab.content.listed
            updated[targetIndex].sizeBytes = updatedSize
            tab.content.show(
                folder: tab.folderPath, entries: updated, selecting: nil, keepingScroll: true,
                changedPaths: [targetPath].map(DiskPath.init))
            #expect(tab.content.keysVersion == versionBefore)
            #expect(!list.hasRowCacheForTests)
            #expect(list.entries[targetIndex].sizeBytes == updatedSize)

            // Now change the file's real size on disk and trigger the metadata repaint path on the cold grouped table.
            let diskSize = 8_192
            try Data(repeating: 7, count: diskSize).write(to: URL(fileURLWithPath: targetPath))
            tab.services.directoryService.cache.clear()
            tab.content.show(
                folder: tab.folderPath, entries: updated, selecting: nil, keepingScroll: true,
                changedPaths: [targetPath].map(DiskPath.init))
            tab.content.requestMetadata(for: [targetPath].map(DiskPath.init))
            let expectedDiskSize = SizeText.size(Int64(diskSize))
            #expect(await waitUntil { list.bar(atRow: targetRow)?.sizeCell.label.stringValue == expectedDiskSize })
            #expect(!list.hasRowCacheForTests)
            list.repaint(paths: [targetKey])
            #expect(!list.hasRowCacheForTests)
            #expect(list.bar(atRow: targetRow)?.sizeCell.label.stringValue == expectedDiskSize)
            await harness.close()
        }

        // An unchanged-order folder-size arrival keeps `keysVersion` aligned with the pane so a subsequent one-file
        // edit still takes the in-place path and preserves the grid's listing token.
        @Test func unchangedFolderSizeOrderKeepsListingTokenOnNextSingleRowReload() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Sized", files: 2)
            let sub = try harness.makeFolder(named: "Sized/Inner", files: 1)
            let tab = try await harness.open(folder.path)
            tab.perform(.viewAsIcons)
            #expect(await waitUntil { tab.content.entries.count == 3 })
            let grid = try #require(tab.content.pane as? IconViewController)

            // Sort by size with Folders First so Inner stays at index 0 before and after its size arrives.
            let raw = tab.content.listedWhole
            tab.content.setView(
                sortBy: .size, direction: .desc, foldersFirst: true, includeHidden: tab.content.includeHidden)
            tab.content.show(
                folder: tab.folderPath, entries: raw, selecting: nil, keepingScroll: true, changedPaths: [])
            let versionBefore = tab.content.keysVersion
            let listingBefore = grid.listing

            // Deliver a folder size for Inner without changing the order.
            tab.content.folderSizes.ask(.calculate, of: [sub.path])
            #expect(await waitUntil { tab.content.folderSizes.readySize(sub.path) != nil })
            #expect(tab.content.keysVersion == versionBefore)

            // Edit one file's modification time in place (same size-sort order): keysVersion must still match the
            // grid's loadedKeysVersion, preserving `listing`.
            var updated = tab.content.listedWhole
            let fileIndex = try #require(updated.firstIndex { !$0.isDirectoryLike })
            updated[fileIndex].modifiedMs = (updated[fileIndex].modifiedMs ?? 0) + 1_000
            tab.content.show(
                folder: tab.folderPath, entries: updated, selecting: nil, keepingScroll: true,
                changedPaths: [updated[fileIndex].path])
            #expect(tab.content.keysVersion == versionBefore)
            #expect(grid.listing === listingBefore)
            await harness.close()
        }

        // Editing one photo in place preserves the grid's listing token for unrelated items while still invalidating
        // and refreshing the changed photo's thumbnail.
        @Test(arguments: [AppCommand.viewAsIcons, .viewAsPreviewGrid])
        func samePathPictureEditPreservesListingTokenAndUpdatesThumbnail(_ view: AppCommand) async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "Photos", files: 0)
            let first = folder.appendingPathComponent("alpha.png")
            let second = folder.appendingPathComponent("beta.png")
            try png(red: 1, blue: 0).write(to: first)
            try png(red: 1, blue: 0).write(to: second)
            let tab = try await harness.open(folder.path)
            tab.perform(view)
            let probe = GridProbe(tab: tab)
            #expect(await waitUntil { tab.content.entries.count == 2 && probe.pane != nil })
            harness.layout(tab)
            probe.layout()
            let grid = try #require(probe.pane)
            func picture(named name: String) -> NSImage? {
                view == .viewAsPreviewGrid
                    ? probe.previewItems[name]?.picture.image : probe.iconItems[name]?.thumbnail.image
            }
            #expect(await waitUntil { picture(named: "alpha.png") != nil && picture(named: "beta.png") != nil })
            let listingBefore = grid.listing
            let alphaBefore = picture(named: "alpha.png")
            #expect(!isBlue(alphaBefore))

            try png(red: 0, blue: 1).write(to: first)
            tab.services.directoryService.cache.clear()
            let alphaPath = try #require(tab.content.entries.first { $0.name == "alpha.png" }?.path.string)
            harness.windows.folderChanged(
                windowID: tab.windowID,
                FolderChange(path: DiskPath(tab.folderPath), changedPaths: [alphaPath].map(DiskPath.init)))

            #expect(await waitUntil { isBlue(picture(named: "alpha.png")) })
            #expect(picture(named: "alpha.png") !== alphaBefore)
            #expect(grid.listing === listingBefore)
            await harness.close()
        }

        // An offscreen RAW in Previews skipped by prefetch while awaiting sidecar turn facts is prefetched once those
        // facts settle with an unchanged turn, without requiring a scroll.
        @Test func offscreenRawDeferredForTurnPrefetchesWhenFactsSettle() async throws {
            let harness = try ExplorerHarness.windowless()
            let folder = try harness.makeFolder(named: "RawFolder", files: 0)
            // Place enough visible JPEGs/PNGs ahead of the RAW so the RAW sits in the offscreen prefetch page.
            let sample = try png(red: 1, blue: 0)
            for index in 0..<24 {
                let name = String(format: "img-%02d.png", index)
                try sample.write(to: folder.appendingPathComponent(name))
            }
            let rawURL = folder.appendingPathComponent("z-photo.dng")
            let xmpURL = folder.appendingPathComponent("z-photo.xmp")
            try sample.write(to: rawURL)
            try "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"></x:xmpmeta>".write(
                to: xmpURL, atomically: true, encoding: .utf8)

            let tab = try await harness.open(folder.path)
            tab.perform(.viewAsPreviewGrid)
            let probe = GridProbe(tab: tab)
            // The XMP folds into its RAW, as Preview Grid folds sidecars at first.
            #expect(await waitUntil { tab.content.entries.count == 25 && probe.pane is PreviewsViewController })
            harness.layout(tab)
            probe.layout()
            let previews = try #require(probe.pane as? PreviewsViewController)
            let rawEntry = try #require(tab.content.entries.first { $0.name == "z-photo.dng" })
            let rawKey = DiskPath(rawEntry.path.string)
            let sidecars = tab.content.sidecarFiles(for: rawKey)
            #expect(!sidecars.isEmpty)

            // Wait for initial facts & prefetch so the offscreen RAW is prefetched.
            previews.prefetchNextPages()
            #expect(
                await waitUntil {
                    !previews.previewWaitsForTurn(rawEntry, key: rawKey)
                        && previews.prefetchedPaths.contains(rawEntry.path.string)
                })

            // Pause facts reading, then modify the RAW's sidecar to a new byte size (new stamp, same unchanged turn).
            previews.factsReader.pause()
            let updatedXMP = "<x:xmpmeta xmlns:x=\"adobe:ns:meta/\"><!-- updated sidecar --></x:xmpmeta>"
            let updatedXMPSize = Int64(updatedXMP.utf8.count)
            try updatedXMP.write(to: xmpURL, atomically: true, encoding: .utf8)
            tab.services.directoryService.cache.clear()
            harness.windows.folderChanged(
                windowID: tab.windowID,
                FolderChange(path: DiskPath(tab.folderPath), changedPaths: [xmpURL.path].map(DiskPath.init)))

            // Wait until the pane sees the new sidecar stamp and its deferred prefetch pass runs while facts are
            // paused: the RAW must be waiting for its turn and absent from `prefetchedPaths`.
            #expect(
                await waitUntil {
                    tab.content.sidecarFiles(for: rawKey).first?.sizeBytes == updatedXMPSize
                        && !previews.prefetchedPaths.contains(rawEntry.path.string)
                })
            let updatedRaw = try #require(tab.content.entries.first { $0.name == "z-photo.dng" })
            #expect(previews.previewWaitsForTurn(updatedRaw, key: rawKey))
            // Run the prefetch pass while facts are paused: the RAW is skipped and recorded in
            // `prefetchesWaitingForTurn`, and its outdated handle is cancelled.
            previews.prefetchNextPages()
            #expect(!previews.prefetchedPaths.contains(rawEntry.path.string))

            // Resume facts reading without scrolling or manually calling prefetch: once the unchanged-turn facts
            // settle, `takeTurns` must schedule the coalesced prefetch renewal on its own.
            previews.factsReader.resume()
            #expect(
                await waitUntil {
                    !previews.previewWaitsForTurn(updatedRaw, key: rawKey)
                        && previews.prefetchedPaths.contains(rawEntry.path.string)
                })
            await harness.close()
        }

        // Multi-poll searches reuse the display context for the same highlight matcher, and status-only completion
        // updates status, preserves an active results filter and listed buffer, and applies Return's final selection.
        @Test func searchReusesContextAcrossPollsAndHandlesStatusOnlyCompletion() async throws {
            let harness = try ExplorerHarness.windowless()
            let opened = try await harness.openList()
            let tab = opened.tab
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            engine.finds = { _ in (["alpha.txt", "beta.txt"], true, false) }

            // Drive Return through the search field handler so `selectFirstResultWhenDone` is armed.
            let field = try #require(tab.searchField)
            field.stringValue = "txt"
            _ = tab.search.control(field, textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:)))
            let jobID = try #require(engine.jobs.keys.first)
            let contextBefore = try #require(tab.content.search)
            #expect(tab.content.searchDisplay?.isRunning == true)
            #expect(tab.search.session.selectFirstResultWhenDone)
            #expect(tab.content.entries.count == 2)

            // Batch 2 arrives for the same query: display context (and its label/highlight caches) is reused.
            engine.progress(jobID, add: ["gamma.txt"], finish: false)
            timers.advance(SearchTiming.pollInterval)
            #expect(tab.content.entries.count == 3)
            #expect(tab.content.search === contextBefore)

            // Apply a results filter, then explicitly clear selection before completion so we prove Return's final
            // selection fires on completion and that `listed` is not remapped by a status-only update.
            tab.content.setSearchFilter("beta")
            #expect(tab.content.entries.map(\.name) == ["beta.txt"])
            tab.content.deselectAllEntries()
            #expect(tab.content.selection.isEmpty)
            let listedBefore = tab.content.listed
            let versionBeforeFinish = tab.content.keysVersion

            engine.progress(jobID, add: [], finish: true)
            timers.advance(SearchTiming.pollInterval)

            #expect(tab.content.searchDisplay?.isRunning == false)
            #expect(tab.content.search === contextBefore)
            #expect(tab.content.keysVersion == versionBeforeFinish)
            #expect(sharesBuffer(listedBefore, tab.content.listed))
            #expect(tab.content.entries.map(\.name) == ["beta.txt"])
            #expect(tab.content.selection.leadPath?.string.hasSuffix("/beta.txt") == true)
            await harness.close()
        }
    }
}
