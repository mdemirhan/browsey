// The Date filter's dates that the folder's listing doesn't give (Date Last Opened, Date Taken, a link's dates): read
// when wanted, kept while they still hold, read again when they may not, and never stuck waiting.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct DateFilterReadsTests {
        /// A folder of `names` in the harness's folder: a JPEG for `.jpg`, a small text file otherwise.
        private func folder(_ harness: ExplorerHarness, _ name: String, _ names: [String]) throws -> URL {
            let dir = harness.folder.url.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for fileName in names {
                let url = dir.appendingPathComponent(fileName)
                if fileName.hasSuffix(".jpg") {
                    try TestPictures.writeJPEG(width: 20, height: 20, color: .blue, to: url)
                } else {
                    try Data("hello".utf8).write(to: url)
                }
            }
            return dir
        }

        private static let opened: Int64 = 1_700_000_000_000
        private static let neverOpened = PaneFilters(
            isShown: true, chosen: [.date: [DateChoice.missing.id]], dateField: .lastOpened)

        private func names(_ tab: MainWindowController) -> Set<String> { Set(tab.content.entries.map(\.name)) }

        /// The paths each read asked for, and the answer each gives: `answer(path)` for every path.
        private final class Reads {
            var asked: [[String]] = []
            var answer: (String) -> Int64? = { _ in nil }
        }

        private func recording(_ tab: MainWindowController) -> Reads {
            let reads = Reads()
            tab.content.loaders.filterDates = { paths, _, _, _ in
                reads.asked.append(paths.map(\.string))
                return paths.map { reads.answer($0.string) }
            }
            return reads
        }

        // A Date Last Opened read under way when the Mac's time zone changes still answers: Last Opened is an instant,
        // whatever the zone, so its answer is kept and applied, never left "Reading dates…".
        @Test func aLastOpenedReadUnderWayWhenTheTimeZoneChangesStillApplies() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "ZoneDuringRead", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            var zone = TimeZone(secondsFromGMT: 0)!
            tab.content.currentTimeZone = { zone }
            var started = 0
            var resume: (([Int64?]?) -> Void)?
            tab.content.loaders.filterDates = { _, _, _, _ in
                started += 1
                return await withCheckedContinuation { continuation in
                    resume = { continuation.resume(returning: $0) }
                }
            }
            tab.content.setPaneFilters(Self.neverOpened)
            #expect(await waitUntil { started == 1 && resume != nil })
            #expect(tab.content.readingDates)

            zone = TimeZone(secondsFromGMT: 2 * 3600)!
            tab.content.timeZoneChanged()
            resume?([nil, nil])
            #expect(await waitUntil { !tab.content.readingDates })
            #expect(names(tab) == ["a.txt", "b.txt"])
            #expect(started == 1)
        }

        // After a time zone change, a read of the one item that changed keeps what was read of the others: the
        // others' Last Opened dates don't depend on the zone.
        @Test func anItemReadAgainAfterAZoneChangeKeepsTheOthersDates() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "ZoneThenChange", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            var zone = TimeZone(secondsFromGMT: 0)!
            tab.content.currentTimeZone = { zone }
            let reads = recording(tab)
            tab.content.setPaneFilters(Self.neverOpened)
            #expect(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })
            #expect(names(tab) == ["a.txt", "b.txt"])

            zone = TimeZone(secondsFromGMT: 2 * 3600)!
            tab.content.timeZoneChanged()
            let a = dir.appendingPathComponent("a.txt").path
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
                changedPaths: [a].map(DiskPath.init))
            #expect(await waitUntil { reads.asked.count == 2 && !tab.content.readingDates })
            #expect(reads.asked.last.map { $0.map(DiskPath.init) } == [DiskPath(a)])
            #expect(names(tab) == ["a.txt", "b.txt"])
        }

        // A full refresh (a change that doesn't say which items) reads every Date Taken again, a link's too: a link's
        // own time and size can't tell that it leads to another picture now.
        @Test func aFullRefreshReadsEveryDateTakenAgainALinksToo() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "LinkTaken", ["p.jpg"])
            let link = dir.appendingPathComponent("l.jpg")
            try FileManager.default.createSymbolicLink(
                at: link, withDestinationURL: dir.appendingPathComponent("p.jpg"))
            let tab = try await harness.open(dir.path)
            let reads = recording(tab)
            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: [DateChoice.missing.id]], dateField: .dateTaken))
            try #require(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })
            #expect(reads.asked[0].contains { DiskPath($0) == DiskPath(link.path) })

            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
                changedPaths: nil)
            try #require(await waitUntil { reads.asked.count == 2 && !tab.content.readingDates })
            #expect(reads.asked[1].contains { DiskPath($0) == DiskPath(link.path) })
        }

        // A tab that comes back from the background reads Date Last Opened again: no watch kept it current, and an
        // item opened meanwhile changes no field of the listing.
        @Test func aTabComingBackReadsLastOpenedAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Background", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            let reads = recording(tab)
            tab.content.setPaneFilters(Self.neverOpened)
            #expect(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })
            #expect(names(tab) == ["a.txt", "b.txt"])

            // a.txt is opened in another app while the tab is in the background.
            reads.answer = { $0.hasSuffix("/a.txt") ? Self.opened : nil }
            tab.activePane.cameBack(refreshingTree: false)
            #expect(await waitUntil { reads.asked.count == 2 && names(tab) == ["b.txt"] })
        }

        // A file grown while its tab was in the background shows its new size when the tab comes back: the read that
        // names nothing finds what changed, and those rows' details are read again; the others' aren't.
        @Test func aFileChangedWhileUnwatchedShowsItsNewDetailsOnComingBack() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Grown", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            let a = dir.appendingPathComponent("a.txt").path
            let b = dir.appendingPathComponent("b.txt").path
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tab.content.metadata(for: DiskPath(a))?.sizeBytes == 5
                        && tab.content.metadata(for: DiskPath(b)) != nil
                })
            // What is read of the details from here on.
            var asked: [String] = []
            let real = tab.content.loaders.metadata
            tab.content.loaders.metadata = { folder, paths, listedAdded, listedKinds in
                asked += paths.map(\.string)
                return await real(folder, paths, listedAdded, listedKinds)
            }
            try Data("hello, a longer file".utf8).write(to: URL(fileURLWithPath: a))
            tab.activePane.cameBack(refreshingTree: false)
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tab.content.metadata(for: DiskPath(a))?.sizeBytes == 20
                })
            #expect(!asked.contains(b) && tab.content.staleMetadata.isEmpty)
        }

        // The same, with search results over the folder: the folder read again under them finds what changed, and it
        // shows its new details once they close.
        @Test func aFileChangedUnderSearchResultsShowsItsNewDetailsWhenTheyClose() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Under", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            let a = dir.appendingPathComponent("a.txt").path
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tab.content.metadata(for: DiskPath(a))?.sizeBytes == 5
                })
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            engine.finds = { _ in (["b.txt"], false, false) }
            let field = try #require(tab.searchField)
            field.stringValue = "b.txt"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            timers.advance(0.4)
            #expect(await waitUntil { tab.content.entries.map(\.name) == ["b.txt"] })
            try Data("hello, a longer file".utf8).write(to: URL(fileURLWithPath: a))
            tab.activePane.cameBack(refreshingTree: false)
            // The folder read again under the results, before they close.
            #expect(
                await waitUntil {
                    tab.content.keptFolderListing?.first { $0.name == "a.txt" }?.sizeBytes == 20
                })
            tab.content.endSearch()
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tab.content.metadata(for: DiskPath(a))?.sizeBytes == 20
                })
        }

        // A selected file edited while its tab was in the background, so a filter no longer shows it, is no longer
        // selected when the tab comes back: a command can't act on what went out of sight.
        @Test func aSelectedFileFilteredOutWhileUnwatchedIsNoLongerSelected() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Selected", ["a.txt", "b.txt"])
            var calendar = Calendar(identifier: .gregorian)
            calendar.timeZone = .current
            let noon = try #require(calendar.date(from: DateComponents(year: 2020, month: 1, day: 5, hour: 12)))
            for name in ["a.txt", "b.txt"] {
                try FileManager.default.setAttributes(
                    [.modificationDate: noon], ofItemAtPath: dir.appendingPathComponent(name).path)
            }
            let tab = try await harness.open(dir.path)
            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:d-2020-01-05"]], dateField: .modified))
            #expect(await waitUntil { names(tab) == ["a.txt", "b.txt"] })
            let a = dir.appendingPathComponent("a.txt").path
            tab.content.select(paths: [DiskPath(a)])
            #expect(tab.content.selection.paths == [DiskPath(a)])
            try Data("edited".utf8).write(to: URL(fileURLWithPath: a))
            tab.activePane.cameBack(refreshingTree: false)
            #expect(await waitUntil { names(tab) == ["b.txt"] })
            #expect(tab.content.selection.paths.isEmpty)
        }

        // A listing read for Date Taken in another zone than this Mac's is read again once, not over and over; one read
        // with no Date Taken ends that, so the next change of zone is read again too. Asked for while a folder opens
        // through a link, the read waits for the folder to be open rather than going.
        @Test func aListingReadInAnotherZoneIsReadAgainOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Zoned", ["a.jpg", "b.jpg"])
            let other = try folder(harness, "ZonedOther", ["c.jpg"])
            let link = dir.deletingLastPathComponent().appendingPathComponent("ZonedLink")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: dir)
            let tab = try await harness.open(dir.path)
            let pane = tab.activePane
            tab.perform(.sortByDateTaken)
            #expect(await waitUntil { tab.content.listingReads.dateTakenTimeZoneID != nil && !tab.isNavigating })
            let real = try #require(tab.content.onListingReadInAnotherZone)
            var asked = 0
            tab.content.onListingReadInAnotherZone = {
                asked += 1
                real($0)
            }
            let zone = try #require(
                ["Pacific/Auckland", "America/Los_Angeles"].lazy.compactMap(TimeZone.init(identifier:)).first {
                    $0.identifier != TimeZone.current.identifier
                })
            tab.content.currentTimeZone = { zone }
            var begun = pane.readsBegun
            pane.reload(changedPaths: [])
            // The read, and the one more it asks for: then nothing, as every read comes in the Mac's own zone.
            #expect(
                await waitUntil {
                    asked == 1 && pane.readsBegun >= begun + 2 && !pane.hasPendingFolderChangeRead
                        && !tab.content.hasPendingBackgroundReads
                })
            await drainMainQueue()
            #expect(asked == 1)
            // A listing with no Date Taken, then one with it again: read again once more.
            tab.perform(.sortByName)
            #expect(await waitUntil { tab.content.listingReads.dateTakenTimeZoneID == nil && !tab.isNavigating })
            tab.perform(.sortByDateTaken)
            #expect(await waitUntil { asked == 2 })
            // Through another folder to this one by a link: the read it asks for as it opens is begun once it is open.
            await tab.navigate(to: DiskPath(other.path))
            // Every read asked for so far done, none waiting to be tried again: what follows is the link's alone.
            #expect(await waitUntil { asked == 3 && !tab.isNavigating && pane.folderChangeGateIsIdle })
            begun = pane.readsBegun
            await tab.navigate(to: DiskPath(link.path))
            #expect(await waitUntil { asked == 4 && pane.readsBegun >= begun + 2 && !tab.isNavigating })
        }

        // A read asked for by a listing in another zone, while the pane is sent elsewhere, reads that folder only if the
        // pane ends in it: not the folder it went on to, and not under the message of one it couldn't open, which a
        // change of time zone leaves too.
        @Test func aZoneReadWaitingForNavigationReadsOnlyItsOwnFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let first = try folder(harness, "ZoneFirst", ["a.jpg"])
            let next = try folder(harness, "ZoneNext", ["b.jpg"])
            let locked = try folder(harness, "ZoneLocked", ["c.jpg"])
            try FileManager.default.setAttributes([.posixPermissions: 0o000], ofItemAtPath: locked.path)
            defer { try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: locked.path) }
            let tab = try await harness.open(first.path)
            let pane = tab.activePane
            tab.perform(.sortByDateTaken)
            #expect(await waitUntil { tab.content.listingReads.dateTakenTimeZoneID != nil && !tab.isNavigating })
            let zone = try #require(
                ["Pacific/Auckland", "America/Los_Angeles"].lazy.compactMap(TimeZone.init(identifier:)).first {
                    $0.identifier != TimeZone.current.identifier
                })
            tab.content.currentTimeZone = { zone }
            // Only the first folder's listing asks, so what is counted is its read alone.
            let real = try #require(tab.content.onListingReadInAnotherZone)
            tab.content.onListingReadInAnotherZone = { folder in
                if folder == DiskPath(first.path) { real(folder) }
            }
            // In `folder`, nothing being opened or read: then long enough for a read asked for to have begun.
            func settle(in folder: URL) async throws {
                #expect(
                    await waitUntil {
                        pane.folderPath == DiskPath(folder.path) && !pane.hasPendingFolderChangeRead
                            && pane.folderChangeGateIsIdle && !tab.content.hasPendingBackgroundReads
                    })
                await drainMainQueue()
                #expect(pane.folderChangeGateIsIdle)
            }
            // On to another folder: the first's read waits, and goes, as the pane doesn't end there.
            // `go` counts the folder asked for at once, so the read asked for next waits for it.
            var begun = pane.readsBegun
            pane.go(to: DiskPath(next.path), cause: .command)
            pane.readAgainInThisZone(DiskPath(first.path))
            try await settle(in: next)
            #expect(pane.folderPath == DiskPath(next.path))
            #expect(pane.readsBegun == begun + 1)
            // Back, then to a folder that can't be read: the message stays, and nothing is read for the zone.
            await tab.navigate(to: DiskPath(first.path))
            try await settle(in: first)
            begun = pane.readsBegun
            pane.go(to: DiskPath(locked.path), cause: .command)
            pane.readAgainInThisZone(DiskPath(first.path))
            #expect(await waitUntil { tab.content.readError != nil })
            try await settle(in: first)
            #expect(tab.content.readError != nil)
            #expect(pane.readsBegun == begun + 1)
            // The time zone changing under that message leaves it, and reads nothing.
            tab.content.timeZoneChanged()
            try await settle(in: first)
            #expect(tab.content.readError != nil)
            #expect(pane.readsBegun == begun + 1)
        }

        // The rows' tags are read again as a tab comes back: one renamed in another app keeps its color, and changes
        // nothing a read of the folder compares.
        @Test func aTabComingBackReadsItsTagsAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Tagged", ["a.txt", "b.txt"])
            let a = dir.appendingPathComponent("a.txt").path
            try FinderTags.write([FinderTag(name: "Draft", color: .red)], to: DiskPath(a))
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            tab.perform(.showTagsColumn)
            func tagNames() -> [String]? {
                tab.content.listedEntry(at: DiskPath(a)).flatMap { tab.content.tags(for: $0) }?.map(\.name)
            }
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tagNames() == ["Draft"]
                })
            try FinderTags.write([FinderTag(name: "Final", color: .red)], to: DiskPath(a))
            tab.activePane.cameBack(refreshingTree: false)
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return tagNames() == ["Final"]
                })
        }

        // A new order, or groups, reads values for them with the folder: no item changed, so no row's details are read
        // again.
        @Test func aNewOrderOrGroupsLeavesTheDetailsBe() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Orders", ["a.jpg", "b.jpg", "notes.txt"])
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            let paths = ["a.jpg", "b.jpg", "notes.txt"].map { dir.appendingPathComponent($0).path }
            #expect(
                await waitUntil {
                    harness.layout(tab)
                    return paths.allSatisfy { tab.content.metadata(for: DiskPath($0)) != nil }
                })
            var asked: [String] = []
            let real = tab.content.loaders.metadata
            tab.content.loaders.metadata = { folder, paths, listedAdded, listedKinds in
                asked += paths.map(\.string)
                return await real(folder, paths, listedAdded, listedKinds)
            }
            let steps: [(AppCommand, (MainWindowController) -> Bool)] = [
                (.sortByDateTaken, { $0.content.listingReads.dateTakenTimeZoneID != nil }),
                (
                    .sortBySize,
                    { $0.activePane.shownSortBy == .size && $0.content.listingReads.dateTakenTimeZoneID == nil }
                ),
                (.groupByKind, { $0.content.listingReads.groupRead == .kind }),
                (.groupByDateTaken, { $0.content.listingReads.groupRead == .dateTaken }),
                (.groupByNone, { $0.content.listingReads.groupRead == nil }),
            ]
            for (command, listed) in steps {
                tab.perform(command)
                #expect(await waitUntil { listed(tab) && !tab.activePane.hasPendingFolderChangeRead }, "\(command)")
                harness.layout(tab)
                #expect(await waitUntil { !tab.content.hasPendingBackgroundReads })
                await drainMainQueue()
                #expect(tab.content.staleMetadata.isEmpty && asked.isEmpty, "\(command): \(asked)")
            }
        }

        // What a read found changed is told apart from what was read with it: a size given where none was is no change,
        // a new size is; an item listed again with details read before (a hidden file shown again) is read again, one
        // listed for the first time has none to be out of date.
        @Test func aReadFindsWhatChangedOnDisk() throws {
            func entry(_ name: String, _ fields: [String: Any] = [:]) throws -> DirectoryEntry {
                var all: [String: Any] = [
                    "path": "/f/\(name)", "name": name, "fileExtension": "txt", "kind": "file", "isHidden": false,
                    "isSymlink": false, "modifiedMs": 1,
                ]
                all.merge(fields) { $1 }
                return try JSONDecoder().decode(DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: all))
            }
            let a = try entry("a.txt")
            let aSized = try entry("a.txt", ["sizeBytes": 5, "dateTakenMs": 7, "kindLabel": "Text"])
            let aGrown = try entry("a.txt", ["sizeBytes": 20, "modifiedMs": 2])
            #expect(ContentPaneController.sameItem(a, aSized))
            #expect(!ContentPaneController.sameItem(aSized, aGrown))
            // Put back with another Date Added, or its tags renamed where both listings read them: changed.
            #expect(
                !ContentPaneController.sameItem(try entry("a.txt", ["addedMs": 1]), try entry("a.txt", ["addedMs": 2])))
            #expect(
                !ContentPaneController.sameItem(
                    try entry("a.txt", ["tagNames": ["Work"]]), try entry("a.txt", ["tagNames": ["Home"]])))
            #expect(ContentPaneController.sameItem(a, try entry("a.txt", ["tagNames": ["Work"], "addedMs": 2])))
            // A group's date or first tag counts only between listings grouped alike: opened since, or retagged.
            let opened = try entry("a.txt", ["groupTimeMs": 5, "firstTag": "Draft"])
            let openedAgain = try entry("a.txt", ["groupTimeMs": 9, "firstTag": "Draft"])
            let retagged = try entry("a.txt", ["groupTimeMs": 5, "firstTag": "Ready"])
            #expect(!ContentPaneController.sameItem(opened, openedAgain, sameGroups: true))
            #expect(!ContentPaneController.sameItem(opened, retagged, sameGroups: true))
            #expect(ContentPaneController.sameItem(opened, openedAgain))
            #expect(ContentPaneController.sameItem(opened, retagged))
            // Grouped by Date Taken in another time zone, the camera's clock is another instant: not grouped alike.
            let takenHere = ListingReads(dateTakenTimeZoneID: "Europe/Istanbul", groupRead: .dateTaken)
            let takenThere = ListingReads(dateTakenTimeZoneID: "America/New_York", groupRead: .dateTaken)
            #expect(ContentPaneController.groupedAlike(takenHere, takenHere))
            #expect(!ContentPaneController.groupedAlike(takenHere, takenThere))
            #expect(!ContentPaneController.groupedAlike(takenHere, ListingReads(groupRead: .modified)))
            // Sorted by Date Taken in another zone, groups by Last Opened are read alike.
            #expect(
                ContentPaneController.groupedAlike(
                    ListingReads(dateTakenTimeZoneID: "Europe/Istanbul", groupRead: .lastOpened),
                    ListingReads(dateTakenTimeZoneID: "America/New_York", groupRead: .lastOpened)))
            var known = PathReadCache<EntryMetadata>()
            _ = known.begin(["/f/.hidden.txt"])
            let hidden = try entry(".hidden.txt")
            let fresh = try entry("new.txt")
            let diff = DirectoryListingDiff.keepUnchanged(
                shown: [aSized], next: [aGrown, hidden, fresh], path: \.path,
                sameItem: { ContentPaneController.sameItem($0, $1) })
            #expect(ContentPaneController.foundChanged(diff, known: known) == ["/f/a.txt", "/f/.hidden.txt"])
        }

        // A movie's date through a link is what it leads to's: a link led to another movie while its tab was in the
        // background shows that movie's date.
        @Test func aMovieThroughALinkLedElsewhereLosesItsDate() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Linked", ["notes.txt"])
            let clip = dir.appendingPathComponent("clip.mov")
            try MovieFixtures.clip.write(to: clip)
            let link = dir.appendingPathComponent("link.mov")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: clip)
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            // In size order, which gives the link its movie's size and no time of its own.
            tab.perform(.sortBySize)
            #expect(
                await waitUntil {
                    let link = tab.content.listed.first { $0.name == "link.mov" }
                    return tab.activePane.shownSortBy == .size && link?.sizeBytes != nil && link?.modifiedMs == nil
                })
            let taken = Date(timeIntervalSince1970: 1_580_702_706)
            let linked = try #require(tab.content.listed.first { $0.name == "link.mov" })
            _ = tab.content.dateTaken(of: linked)
            #expect(await waitUntil { tab.content.dateTaken(of: linked) == taken })
            // Another movie of the same size, made a year later.
            let later = Date(timeIntervalSince1970: 1_612_325_106)
            let other = dir.appendingPathComponent("other.mov")
            try MovieFixtures.clip(madeAt: later).write(to: other)
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            tab.activePane.cameBack(refreshingTree: false)
            #expect(
                await waitUntil {
                    guard let again = tab.content.listed.first(where: { $0.name == "link.mov" }) else { return false }
                    return tab.content.dateTaken(of: again) == later
                })
        }

        // A movie's date through a link, which a search's walk gives no time of its own, is read again by each new walk
        // of a search, another query's too, for the column and for the groups; the same walk's results again keep it.
        @Test func aNewSearchReadsAgainAMovieThroughALink() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "SearchedMovies", ["notes.txt"])
            let clip = dir.appendingPathComponent("clip.mov")
            try MovieFixtures.clip.write(to: clip)
            let link = dir.appendingPathComponent("link.mov")
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: clip)
            let tab = try await harness.open(dir.path)
            func results(_ key: String, run: Int, found: Bool = true) -> ContentSearchDisplay {
                ContentSearchDisplay(
                    rootPath: DiskPath(dir.path), viewKey: key, run: run,
                    results: found ? [SearchResults.item(rootPath: DiskPath(dir.path), outputPath: link.path)] : [],
                    sortBy: .name,
                    sortDirection: .asc, highlight: nil, isRunning: !found, error: nil, errorIsQuiet: false)
            }
            func linkDate() -> Date? {
                tab.content.listed.first { $0.name == "link.mov" }.flatMap { tab.content.dateTaken(of: $0) }
            }
            // Grouped by Date Taken, which reads it for every result.
            func groupValue() -> Int64? { tab.content.searchValues.value(.dateTaken, of: DiskPath(link.path))?.number }
            tab.content.setSearchGroupBy(.dateTaken)
            tab.content.showSearch(results("search:clip", run: 1))
            let taken = Date(timeIntervalSince1970: 1_580_702_706)
            #expect(await waitUntil { linkDate() == taken && groupValue() != nil })
            let groupedFirst = groupValue()
            let later = Date(timeIntervalSince1970: 1_612_325_106)
            let other = dir.appendingPathComponent("other.mov")
            try MovieFixtures.clip(madeAt: later).write(to: other)
            try FileManager.default.removeItem(at: link)
            try FileManager.default.createSymbolicLink(at: link, withDestinationURL: other)
            // The same walk's results again: the date read stays.
            tab.content.showSearch(results("search:clip", run: 1))
            #expect(await waitUntil { !tab.content.hasPendingBackgroundReads })
            await drainMainQueue()
            #expect(linkDate() == taken && groupValue() == groupedFirst)
            // A new walk shows nothing at first, and finds the link in a later update.
            tab.content.showSearch(results("search:mov", run: 2, found: false))
            tab.content.showSearch(results("search:mov", run: 2))
            #expect(await waitUntil { linkDate() == later })
            #expect(await waitUntil { groupValue().map { $0 != groupedFirst } == true })
            // The walk's next update keeps what was read.
            let groupedAgain = groupValue()
            tab.content.showSearch(results("search:mov", run: 2))
            #expect(await waitUntil { !tab.content.hasPendingBackgroundReads })
            await drainMainQueue()
            #expect(groupValue() == groupedAgain)
        }

        // A sidecar edited while no watch looked is found by its time and size on the read that names nothing, and its
        // picture drawn again; one with no time and size (a link) is taken as changed only when a change may be it.
        @Test func aSidecarEditedUnwatchedIsFoundByItsStamp() {
            func entry(_ name: String, _ modified: Int64?, _ size: Int64?) -> DirectoryEntry {
                var fields: [String: Any] = [
                    "path": "/f/\(name)", "name": name, "fileExtension": String(name.split(separator: ".").last!),
                    "kind": "file", "isHidden": false, "isSymlink": false,
                ]
                fields["modifiedMs"] = modified
                fields["sizeBytes"] = size
                // The listing's own entries are made by its read; a test spells one as it is kept.
                return try! JSONDecoder().decode(
                    DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: fields))
            }
            let picture = entry("a.jpg", 1, 100)
            let stayed: Set<DiskPath> = [DiskPath("/f/a.jpg")]
            let before = ListingSidecars([picture, entry("a.xmp", 1, 10)], caseSensitive: false)
            let edited = ListingSidecars([picture, entry("a.xmp", 2, 12)], caseSensitive: false)
            #expect(
                ContentPaneController.picturesTouched(by: [], before: before, now: edited, stayed: stayed) == stayed)
            #expect(ContentPaneController.picturesTouched(by: [], before: before, now: before, stayed: stayed).isEmpty)
            let link = ListingSidecars([picture, entry("a.xmp", nil, nil)], caseSensitive: false)
            #expect(ContentPaneController.picturesTouched(by: [], before: link, now: link, stayed: stayed).isEmpty)
            #expect(ContentPaneController.picturesTouched(by: nil, before: link, now: link, stayed: stayed) == stayed)
        }

        // The sidecars hidden by their flag, which the listing left out, are paired for what is read of their pictures
        // (`byName`) and nothing else: not folded, not marked, not carried with their pictures by a write.
        @Test func hiddenSidecarsArePairedOnlyForWhatIsRead() {
            let (a, b) = (sidecarEntry("a.jpg", 1, 100), sidecarEntry("b.jpg", 1, 100))
            let (hidden, shown) = (sidecarEntry("a.xmp", 1, 10), sidecarEntry("b.xmp", 1, 10))
            let sidecars = ListingSidecars([a, b, shown], hidden: [hidden], caseSensitive: false)
            #expect(sidecars.byName[DiskPath("/f/a.jpg")] == [hidden])
            #expect(sidecars.byName[DiskPath("/f/b.jpg")] == [shown])
            #expect(sidecars.byPicture[DiskPath("/f/a.jpg")] == nil && sidecars.byPicture.count == 1)
            #expect(Array(sidecars.picturesOf.keys) == [DiskPath("/f/b.xmp")])
            #expect(sidecars.folded == [a, b])
            #expect(sidecars.carried(with: ["/f/a.jpg"], onlyWhenAllGo: false).isEmpty)
            // Only hidden ones: no picture has a sidecar folded, and what is read has them all the same.
            let onlyHidden = ListingSidecars([a, b], hidden: [hidden], caseSensitive: false)
            #expect(onlyHidden.isEmpty && onlyHidden.folded == [a, b])
            #expect(onlyHidden.byName[DiskPath("/f/a.jpg")] == [hidden])
        }

        // A folder read again finds the pictures whose sidecars hidden by their flag were written, changed or removed;
        // and a sidecar changed with no change naming it (written after the change the read answers, whose own change
        // then finds it as it was read) is found by its time and size all the same.
        @Test func aHiddenSidecarChangedOrOneNotNamedTouchesItsPicture() {
            let (a, b) = (sidecarEntry("a.jpg", 1, 100), sidecarEntry("b.jpg", 1, 100))
            let stayed: Set<DiskPath> = [DiskPath("/f/a.jpg"), DiskPath("/f/b.jpg")]
            let touchesA: Set<DiskPath> = [DiskPath("/f/a.jpg")]
            func listing(_ hidden: [DirectoryEntry], _ shown: [DirectoryEntry] = []) -> ListingSidecars {
                ListingSidecars([a, b] + shown, hidden: hidden, caseSensitive: false)
            }
            let none = listing([])
            let one = listing([sidecarEntry("a.xmp", 1, 10)])
            let edited = listing([sidecarEntry("a.xmp", 2, 12)])
            let named: [DiskPath] = ["/f/a.xmp"]
            #expect(
                ContentPaneController.picturesTouched(by: named, before: none, now: one, stayed: stayed) == touchesA)
            #expect(
                ContentPaneController.picturesTouched(by: named, before: one, now: edited, stayed: stayed) == touchesA)
            #expect(
                ContentPaneController.picturesTouched(by: named, before: one, now: none, stayed: stayed) == touchesA)
            #expect(ContentPaneController.picturesTouched(by: named, before: one, now: one, stayed: stayed).isEmpty)
            // The change named b's sidecar; a's changed too.
            let both = listing([], [sidecarEntry("a.xmp", 1, 10), sidecarEntry("b.xmp", 1, 10)])
            let aEdited = listing([], [sidecarEntry("a.xmp", 2, 12), sidecarEntry("b.xmp", 1, 10)])
            #expect(
                ContentPaneController.picturesTouched(by: ["/f/b.xmp"], before: both, now: aEdited, stayed: stayed)
                    == touchesA)
        }

        /// An entry of the folder `/f` as its listing keeps it, with its time and size.
        private func sidecarEntry(_ name: String, _ modified: Int64?, _ size: Int64?) -> DirectoryEntry {
            var fields: [String: Any] = [
                "path": "/f/\(name)", "name": name, "fileExtension": String(name.split(separator: ".").last!),
                "kind": "file", "isHidden": false, "isSymlink": false,
            ]
            fields["modifiedMs"] = modified
            fields["sizeBytes"] = size
            return try! JSONDecoder().decode(DirectoryEntry.self, from: JSONSerialization.data(withJSONObject: fields))
        }

        // Search results' Date Taken column reads each result's own date, though the folder was listed for Date Taken.
        @Test func searchResultsReadTheirOwnDateTaken() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Searched", ["notes.txt"])
            try MovieFixtures.clip.write(to: dir.appendingPathComponent("clip.mov"))
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsDetails)
            tab.perform(.sortByDateTaken)
            // The folder's own listing read for Date Taken, which the results mustn't take theirs from.
            #expect(
                await waitUntil {
                    tab.activePane.shownSortBy == .dateTaken && tab.content.entries.count == 2
                        && tab.content.listingReads.dateTakenTimeZoneID != nil
                })
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            engine.finds = { _ in (["clip.mov"], false, false) }
            let field = try #require(tab.searchField)
            field.stringValue = "clip"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            timers.advance(0.4)
            #expect(await waitUntil { tab.content.entries.map(\.name) == ["clip.mov"] })
            let clip = try #require(tab.content.entries.first)
            _ = tab.content.dateTaken(of: clip)
            #expect(await waitUntil { tab.content.dateTaken(of: clip) == Date(timeIntervalSince1970: 1_580_702_706) })
        }

        // A window coming back, its watch resumed, reads Date Last Opened again as a tab coming back does.
        @Test func aWindowComingBackReadsLastOpenedAgain() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "WindowBack", ["a.txt", "b.txt"])
            let tab = try await harness.open(dir.path)
            let reads = recording(tab)
            tab.content.setPaneFilters(Self.neverOpened)
            #expect(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })

            reads.answer = { $0.hasSuffix("/a.txt") ? Self.opened : nil }
            tab.activePane.noteWatchReconciliationDispatched(for: DiskPath(dir.path))
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
                changedPaths: [])
            #expect(await waitUntil { reads.asked.count == 2 && names(tab) == ["b.txt"] })
        }

        // Sidecars shown again by a view that doesn't fold them have their dates read, rather than counting as read
        // with none: a Never Opened sidecar stays listed.
        @Test func sidecarsShownAgainHaveTheirDatesRead() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Sidecars", ["a.jpg", "b.jpg"])
            try Data(
                #"<x:xmpmeta xmlns:x="adobe:ns:meta/"><rdf:RDF xmlns:rdf="http://www.w3.org/1999/02/22-rdf-syntax-ns#"><rdf:Description rdf:about="" xmlns:xmp="http://ns.adobe.com/xap/1.0/" xmp:Rating="3"/></rdf:RDF></x:xmpmeta>"#
                    .utf8
            ).write(to: dir.appendingPathComponent("a.xmp"))
            let tab = try await harness.open(dir.path)
            tab.perform(.viewAsPreviewGrid)
            #expect(await waitUntil { tab.content.mode == .previewGrid })
            if !tab.content.foldsSidecars { tab.perform(.sidecarsFolded) }
            #expect(await waitUntil { tab.content.foldsSidecars && !names(tab).contains("a.xmp") })
            let reads = recording(tab)
            tab.content.setPaneFilters(Self.neverOpened)
            try #require(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })
            #expect(!reads.asked[0].contains { $0.hasSuffix("a.xmp") })

            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.mode == .details })
            #expect(await waitUntil { reads.asked.contains { $0.contains { $0.hasSuffix("a.xmp") } } })
            #expect(await waitUntil { !tab.content.readingDates && names(tab).contains("a.xmp") })
        }

        // Choices only a later build understands filter nothing and read nothing.
        @Test func choicesOnlyALaterBuildUnderstandsReadNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "Unfamiliar", ["a.txt", "b.jpg"])
            let tab = try await harness.open(dir.path)
            let reads = recording(tab)
            tab.content.setPaneFilters(
                PaneFilters(
                    isShown: true, chosen: [.date: ["date:q-2026-Q1"], .rating: ["rating:pick"]],
                    dateField: .lastOpened))
            await settle()
            #expect(reads.asked.isEmpty)
            #expect(!tab.content.readingDates)
            #expect(names(tab) == ["a.txt", "b.jpg"])
        }

        // Date Last Opened is taken from the listing only when the listing was read grouped by it: grouped by it but
        // shown before that read lands, the items' dates are read rather than taken from what the listing had.
        @Test func lastOpenedIsTakenFromTheListingOnlyWhenItWasReadForIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let dir = try folder(harness, "GroupedLater", ["a.txt"])
            let tab = try await harness.open(dir.path)
            let reads = recording(tab)
            reads.answer = { _ in Self.opened }
            // Grouped by Date Last Opened, the listing not yet read for it: its entries have no group date.
            tab.content.setView(
                sortBy: tab.content.sortBy, direction: tab.content.sortDirection,
                foldersFirst: tab.content.foldersFirst,
                includeHidden: tab.content.includeHidden, groupBy: .lastOpened)
            tab.content.setPaneFilters(Self.neverOpened)
            #expect(await waitUntil { reads.asked.count == 1 && !tab.content.readingDates })
            #expect(names(tab).isEmpty)

            // The listing read for it says a.txt was never opened: that is taken, and nothing read.
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
                changedPaths: [], reads: ListingReads(groupRead: .lastOpened))
            #expect(await waitUntil { names(tab) == ["a.txt"] })
            #expect(reads.asked.count == 1)
        }

        // A pane opened on another folder takes the pane's date field, with nothing chosen and the bar hidden.
        @Test func aPaneOpenedOnAnotherFolderTakesTheDateField() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let first = try folder(harness, "First", ["a.txt"])
            let second = try folder(harness, "Second", ["b.txt"])
            let tab = try await harness.open(first.path)
            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: [DateChoice.missing.id]], dateField: .dateTaken))
            let pane = tab.openSecondPane(at: DiskPath(second.path))
            #expect(await waitUntil { pane.shownFolderPath == DiskPath(second.path) })
            #expect(pane.content.keptFilters == PaneFilters(dateField: .dateTaken))
        }
    }
}
