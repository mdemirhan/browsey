// The folder read again, a folder's size coming in, the window resized, the order of results chosen and a refused name
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct LeadStaysInViewTests {
        private func open(
            _ view: AppCommand, files: Int = 400
        ) async throws -> (ExplorerHarness, MainWindowController, String) {
            let harness = try ExplorerHarness.windowless()
            let path = try harness.makeFolder(named: "Many", files: files).path
            let tab = try await harness.open(path)
            tab.perform(view)
            try #require(await waitUntil { tab.content.entries.count == files && tab.content.pane != nil })
            harness.layout(tab)
            return (harness, tab, path)
        }

        private func scroller(_ tab: MainWindowController) throws -> any RevealScroller {
            try #require(tab.content.pane as? any RevealScroller)
        }

        private func position(of path: String, _ tab: MainWindowController) throws -> Int {
            try #require(tab.content.entries.firstIndex { $0.path == DiskPath(path) })
        }

        private func leadIsInView(_ tab: MainWindowController) throws -> Bool {
            let lead = try #require(tab.content.selection.leadPath)
            return try scroller(tab).isInView(index: position(of: lead.string, tab))
        }

        /// As scrolling by hand does; each view scrolls its own way.
        private func scrollAway(_ view: AppCommand, _ tab: MainWindowController) {
            tab.content.pane?.scrollPosition = view == .viewAsList ? (top: 0, left: 2_000) : (top: 2_000, left: 0)
        }

        private func add(_ names: [String], to folder: String, _ tab: MainWindowController) async throws {
            let count = tab.content.entries.count
            for name in names {
                try "y".write(
                    toFile: (folder as NSString).appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            tab.perform(.refreshOrApplySearchSort)
            try #require(await waitUntil { tab.content.entries.count == count + names.count })
        }

        // Items come before the lead: where the view is scrolled it would be out of view. By the route a refresh
        // takes; each view's is in LeadStaysOnThePaneTests, with the other changes around the lead.
        @Test func keepsTheLeadInViewWhenTheListChangesAroundIt() async throws {
            let (harness, tab, folder) = try await open(.viewAsDetails)
            let lead = tab.content.entries[150].path.string
            tab.content.select(paths: [DiskPath(lead)])
            let before = try scroller(tab).scrollOrigin
            #expect(try leadIsInView(tab))

            try await add((0..<200).map { "a-\($0).txt" }, to: folder, tab)

            #expect(try position(of: lead, tab) == 350)
            #expect(try leadIsInView(tab))
            #expect(try scroller(tab).scrollOrigin != before)
            await harness.close()
        }

        // Hidden Files turned on or off from the other pane: each pane keeps what is selected in it, and its lead
        // stays in view if it was, though the hidden items come before it; a list scrolled away from its lead stays
        // where it was scrolled. A hidden item selected leaves the selection when they are hidden again.
        @Test func hiddenFilesKeepTheSelectionAndTheLeadInViewInBothPanes() async throws {
            let (harness, tab, folder) = try await open(.viewAsDetails)
            for index in 0..<200 {
                try "y".write(
                    toFile: (folder as NSString).appendingPathComponent(".hidden-\(index)"), atomically: true,
                    encoding: .utf8)
            }
            let left = tab.activePane
            let lead = left.content.entries[150].path.string
            let other = left.content.entries[160].path.string
            left.content.select(paths: [DiskPath(lead), DiskPath(other)])
            #expect(left.content.selection.leadPath == DiskPath(other))
            #expect(try leadIsInView(tab))
            let right = tab.openSecondPane(at: DiskPath(folder))
            #expect(await waitUntil { right.loaded && right.hasShownFolder && !right.isNavigating })
            harness.layout(tab)
            right.content.select(paths: [DiskPath(right.content.entries[300].path.string)])
            let scrolled = try #require(right.content.pane as? any RevealScroller)
            tab.focusPane(right)
            func inView(_ pane: BrowserPane) throws -> Bool {
                let lead = try #require(pane.content.selection.leadPath)
                let index = try #require(pane.content.entries.firstIndex { $0.path == DiskPath(lead.string) })
                return try #require(pane.content.pane as? any RevealScroller).isInView(index: index)
            }
            #expect(try inView(left) && inView(right))

            tab.perform(.toggleHiddenFiles)
            #expect(
                await waitUntil {
                    left.content.entries.count == 600 && right.content.entries.count == 600 && !tab.isNavigating
                })
            harness.layout(tab)
            #expect(left.content.selection.paths.sorted() == [DiskPath(lead), DiskPath(other)].sorted())
            #expect(left.content.selection.leadPath == DiskPath(other))
            #expect(right.content.selection.paths.count == 1)
            #expect(left.content.entries.firstIndex { $0.path == DiskPath(other) } == 360)
            #expect(try inView(left) && inView(right))

            // Scrolled away from its lead, the right pane stays where it is; a hidden item selected in the left one
            // goes with the hidden items, and the rest of its selection stays.
            right.content.pane?.scrollPosition = (top: 0, left: 0)
            let away = scrolled.scrollOrigin
            #expect(try !inView(right))
            let hidden = try #require(left.content.entries.first { $0.name.hasPrefix(".hidden") }).path.string
            left.content.select(paths: [DiskPath(hidden), DiskPath(lead)])
            tab.perform(.toggleHiddenFiles)
            #expect(
                await waitUntil {
                    left.content.entries.count == 400 && right.content.entries.count == 400 && !tab.isNavigating
                })
            harness.layout(tab)
            #expect(left.content.selection.paths == [DiskPath(lead)])
            #expect(try inView(left))
            #expect(right.content.selection.paths.count == 1)
            #expect(scrolled.scrollOrigin == away)
            await harness.close()
        }

        // A folder's size comes in and moves it past the lead, in view or not.
        @Test func followsTheLeadAsSizesReSortTheList() async throws {
            let jobs = FakeJobs()
            let timers = TestTimers()
            let sizes = WindowFolderSizes(backend: jobs, owner: 1, homePath: "/", scheduler: timers) { [timers] in
                timers.time
            }
            let content = ContentPaneController(mode: .details, folderSizes: sizes, loaders: .placeholder)
            content.view.frame = NSRect(x: 0, y: 0, width: 800, height: 400)
            content.setView(sortBy: .size, direction: .desc, foldersFirst: false, includeHidden: false)
            let folders = (0..<120).map { ContentModelTests.entry(String(format: "folder-%03d", $0), kind: .directory) }
            content.show(folder: "/f", entries: folders, selecting: nil, keepingScroll: false)
            content.view.layoutSubtreeIfNeeded()
            let scroller = try #require(content.pane as? any RevealScroller)
            func comeIn(_ path: String) {
                jobs.nextStart = FolderSizeStartResponse(jobId: path, status: .ready)
                jobs.finish(path, path, size: 1_000)
                sizes.calculate(DiskPath(path))
                timers.advance(1)
            }

            // In view, on the last row on screen: a size coming in for a folder further down puts it ahead.
            let lead = content.entries[60].path.string
            content.select(paths: [DiskPath(lead)])
            let before = scroller.scrollOrigin
            #expect(before.y > 0)
            comeIn(content.entries[100].path.string)
            let moved = try #require(content.entries.firstIndex { $0.path == DiskPath(lead) })
            #expect(moved == 61)
            #expect(scroller.isInView(index: moved))
            #expect(scroller.scrollOrigin.y > before.y)

            // Out of view: the list stays where it was scrolled.
            content.pane?.scrollPosition = (top: 0, left: 0)
            comeIn(content.entries[110].path.string)
            #expect(content.entries.firstIndex { $0.path == DiskPath(lead) } == 62)
            #expect(scroller.scrollOrigin == .zero)
        }

        /// Ten folders sorted by size, largest first, each size known: `folder-00` to `folder-09` in that order.
        private func sizeSortedFolders(_ view: ExplorerViewMode) -> (
            ContentPaneController, WindowFolderSizes, TestTimers, [DirectoryEntry]
        ) {
            let jobs = FakeJobs()
            let timers = TestTimers()
            let sizes = WindowFolderSizes(backend: jobs, owner: 1, homePath: "/", scheduler: timers) { [timers] in
                timers.time
            }
            let content = ContentPaneController(mode: view, folderSizes: sizes, loaders: .placeholder)
            content.view.frame = NSRect(x: 0, y: 0, width: 800, height: 400)
            content.setView(sortBy: .size, direction: .desc, foldersFirst: false, includeHidden: false)
            let folders = (0..<10).map { ContentModelTests.entry(String(format: "folder-%02d", $0), kind: .directory) }
            content.show(folder: "/f", entries: folders, selecting: nil, keepingScroll: false)
            content.view.layoutSubtreeIfNeeded()
            for (index, folder) in folders.enumerated() {
                jobs.nextStart = FolderSizeStartResponse(jobId: folder.path.string, status: .ready)
                jobs.finish(folder.path.string, folder.path.string, size: Int64(1_000 - index))
                sizes.calculate(folder.path)
                timers.advance(1)
            }
            return (content, sizes, timers, folders)
        }

        // A folder trashed from a size order has its size forgotten before it leaves the list,
        // which puts it at the end; the arrow keys still carry on from where it stood.
        @Test(arguments: [ExplorerViewMode.details, .list, .icons])
        func aFolderTakenFromASizeOrderKeepsItsPlace(_ view: ExplorerViewMode) throws {
            let (content, sizes, timers, folders) = sizeSortedFolders(view)
            #expect(content.entries.map(\.path) == folders.map(\.path))
            let gone = folders[3].path
            content.select(paths: [gone])

            // As a write's end has it: the sizes are forgotten, then the selection lets go of what left.
            content.keepOrderBeforeRemoval()
            sizes.forgetChangedSizes([gone], intoTrash: true)
            timers.advance(1)
            #expect(content.entries.last?.path == gone)
            content.dropFromSelection([gone])
            #expect(content.selection.isEmpty)
            #expect(content.selection.gapIndex == 3)

            content.show(
                folder: "/f", entries: folders.filter { $0.path != gone }, selecting: nil, keepingScroll: true)
            #expect(content.selection.gapIndex == 3)
            #expect(content.entries[3].path == folders[4].path)
        }

        // The same in a tab the write wasn't started from: the folder read again lets go of what left.
        @Test(arguments: [ExplorerViewMode.details, .list, .icons])
        func aFolderTakenFromASizeOrderKeepsItsPlaceInAnotherTab(_ view: ExplorerViewMode) throws {
            let (content, sizes, timers, folders) = sizeSortedFolders(view)
            let gone = folders[3].path
            content.select(paths: [gone])

            content.keepOrderBeforeRemoval()
            sizes.forgetChangedSizes([gone], intoTrash: true)
            timers.advance(1)
            #expect(content.entries.last?.path == gone)
            content.show(
                folder: "/f", entries: folders.filter { $0.path != gone }, selecting: nil, keepingScroll: true)
            #expect(content.selection.isEmpty)
            #expect(content.selection.gapIndex == 3)
        }

        // The list is made smaller, by the window or the filter bar: the lead stays on screen.
        @Test func theListKeepsTheLeadInViewOnAResize() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails)
            tab.content.select(paths: [DiskPath(tab.content.entries[150].path.string)])
            let window = try #require(tab.window)
            window.setContentSize(NSSize(width: window.frame.width, height: window.frame.height - 200))
            harness.layout(tab)
            #expect(try leadIsInView(tab))
            tab.perform(.toggleFilterBar)
            harness.layout(tab)
            #expect(try leadIsInView(tab))
            await harness.close()
        }

        // The first result goes last when the order of the results is turned around.
        @Test func aNewOrderOfResultsBringsTheLeadIntoView() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails)
            let names = tab.content.entries.map(\.name)
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            engine.finds = { _ in (names, false, false) }
            let field = try #require(tab.searchField)
            field.stringValue = "item"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            timers.advance(0.4)
            try #require(await waitUntil { tab.content.search != nil && tab.content.entries.count == names.count })
            harness.layout(tab)
            let lead = tab.content.entries[0].path.string
            tab.content.select(paths: [DiskPath(lead)])
            let before = try scroller(tab).scrollOrigin

            // By name first, which is the order they are in, and then the other way.
            tab.content.search?.requestSort(.name)
            tab.content.search?.requestSort(.name)

            #expect(await waitUntil { tab.content.entries.first?.path.string != lead })
            #expect(tab.content.selection.leadPath == DiskPath(lead))
            #expect(try position(of: lead, tab) == names.count - 1)
            #expect(try leadIsInView(tab))
            #expect(try scroller(tab).scrollOrigin != before)

            // With nothing selected, results put in another order start at the top, also an order that leaves each in
            // its place: by Category, every one a document, they are by name; then by Name, as they are.
            tab.content.select(paths: [])
            tab.content.search?.requestSort(.category)
            #expect(await waitUntil { tab.content.entries.first?.path.string == lead })
            tab.content.pane?.scrollPosition = (top: 4_000, left: 0)
            harness.layout(tab)
            let shown = tab.content.entries.map(\.path)
            tab.content.search?.requestSort(.name)
            #expect(await waitUntil { (try? self.scroller(tab).scrollOrigin.y) == 0 })
            #expect(tab.content.entries.map(\.path) == shown)
            await harness.close()
        }

        // Another order keeps the selection, as Finder does, with no step in the history, and shows the lead in its new
        // place though it was scrolled away; with nothing selected, another order starts at the top, also one that
        // leaves every item in its place (Name to Kind, every file a text file).
        @Test func aNewSortKeepsTheSelectionAndShowsTheLead() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails)
            let other = tab.content.entries[5].path.string
            let lead = tab.content.entries[10].path.string
            tab.content.select(paths: [DiskPath(other), DiskPath(lead)])
            tab.content.pane?.scrollPosition = (top: 6_000, left: 0)
            harness.layout(tab)
            #expect(try !leadIsInView(tab))
            let history = tab.navigationHistory.paths

            tab.setSort(.name, .desc)
            #expect(await waitUntil { tab.content.entries.first?.name == "item-399.txt" && !tab.isNavigating })
            harness.layout(tab)
            #expect(tab.content.selection.paths == [DiskPath(other), DiskPath(lead)])
            #expect(tab.content.selection.leadPath == DiskPath(lead))
            #expect(try leadIsInView(tab))
            #expect(tab.navigationHistory.paths == history)

            tab.content.select(paths: [])
            tab.content.pane?.scrollPosition = (top: 2_000, left: 0)
            harness.layout(tab)
            let shown = tab.content.entries.map(\.path)
            let redraws = tab.content.wholeRedraws
            tab.setSort(.kind, .desc)
            #expect(await waitUntil { tab.content.wholeRedraws > redraws && !tab.isNavigating })
            harness.layout(tab)
            #expect(tab.content.entries.map(\.path) == shown)
            #expect(try scroller(tab).scrollOrigin.y == 0)
            await harness.close()
        }

        // A size step while the new order is read leaves the lead out of view, as a step does with the old rows still
        // on screen: the listing in the new order shows it, from 150 to 249, out of view at either place.
        @Test func aSizeStepWhileANewOrderIsReadStillShowsTheLead() async throws {
            let (harness, tab, _) = try await open(.viewAsIcons)
            let lead = tab.content.entries[150].path.string
            tab.content.select(paths: [DiskPath(lead)])
            tab.content.pane?.scrollPosition = (top: 100_000, left: 0)
            harness.layout(tab)
            #expect(try !leadIsInView(tab))

            tab.setSort(.name, .desc)
            tab.perform(.increaseSize)
            harness.layout(tab)
            try #require(await waitUntil { tab.content.entries.first?.name == "item-399.txt" && !tab.isNavigating })
            harness.layout(tab)
            #expect(try position(of: lead, tab) == 249)
            #expect(try leadIsInView(tab))
            await harness.close()
        }

        // The explanation of a refused name stays under the field when the window changes size.
        @Test(arguments: [AppCommand.viewAsDetails, .viewAsIcons])
        func theRenameErrorBoxFollowsItsFieldWhenTheWindowResizes(_ view: AppCommand) async throws {
            let (harness, tab, _) = try await open(view)
            let taken = tab.content.entries[6].name
            tab.renameItem = { _, name in .refused("An item named \u{201C}\(name)\u{201D} already exists.") }
            #expect(tab.content.beginRename(path: DiskPath(tab.content.entries[5].path.string)))
            tab.content.renameSubmitted(taken)
            #expect(await waitUntil { tab.content.inlineRename?.error != nil })
            let host = try #require(tab.window?.contentView)
            let box = try #require(findViews("rename.error", in: host).first)
            let field = try #require(findViews("rename.field", in: host).first)
            func gap() -> CGFloat {
                let frame = host.convert(field.bounds, from: field)
                return host.isFlipped ? box.frame.minY - frame.maxY : frame.minY - box.frame.maxY
            }
            #expect(abs(gap() - CGFloat(SelectionLayout.Rename.errorGap)) < 1)
            let size = host.frame.size
            tab.window?.setContentSize(NSSize(width: size.width + 120, height: size.height + 120))
            harness.layout(tab)
            #expect(!box.isHidden)
            #expect(abs(gap() - CGFloat(SelectionLayout.Rename.errorGap)) < 1)
            await harness.close()
        }

        // The wheel scrolls the list during a marquee, and the box follows.
        // (A list long enough to scroll has no empty space to start one in; Icons has its margins.)
        @Test func theWheelScrollsDuringAMarquee() async throws {
            let (harness, tab, _) = try await open(.viewAsIcons)
            let window = try #require(tab.window)
            let grid = try #require(tab.content.pane as? ItemGridPane)
            let surface: NSView = grid.collection
            let first = grid.collection.frameForItem(at: 0)
            let start = surface.convert(NSPoint(x: first.midX, y: max(0, first.minY - 1)), to: nil)
            let wheel = try systemWheelEvent(.pixel, -300)
            let end = NSPoint(x: start.x, y: start.y - 20)
            var queue = [
                try #require(MouseEvents.event(.leftMouseDragged, at: end, in: window)),
                wheel,
                try #require(MouseEvents.event(.leftMouseUp, at: end, in: window)),
            ]
            // As the window's queue does: an event of a kind not asked for never arrives.
            PointerTracker.source = { _, mask, _ in
                while !queue.isEmpty {
                    let next = queue.removeFirst()
                    if mask.contains(NSEvent.EventTypeMask(rawValue: 1 << next.type.rawValue)) { return next }
                }
                return nil
            }
            let before = grid.scrollPosition.top
            surface.mouseDown(with: try #require(MouseEvents.event(.leftMouseDown, at: start, in: window)))
            #expect(grid.scrollPosition.top > before)
            await harness.close()
        }

        // What a paste made, far apart, by the route a write ends on (each view's is in
        // LeadStaysOnThePaneTests).
        @Test func aWriteEndingWithItemsFarApartShowsTheLead() async throws {
            let (harness, tab, folder) = try await open(.viewAsDetails)
            let picked = [tab.content.entries[5].path.string, tab.content.entries[300].path.string]
            tab.applyWriteEnd(
                WriteEndRefresh(
                    path: DiskPath(folder), selecting: picked.map(DiskPath.init), treeSelectionPath: nil,
                    treeReloadPaths: []))
            #expect(await waitUntil { tab.content.selection.leadPath == DiskPath(picked[1]) })
            #expect(try leadIsInView(tab))
            await harness.close()
        }

        // Results that arrive ahead of the lead, as a search goes on, leave it in view.
        @Test func resultsArrivingAheadOfTheLeadKeepItInView() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails)
            let names = tab.content.entries.map(\.name)
            let engine = FakeSearchEngine()
            let timers = TestTimers()
            tab.search.session.engine = engine
            tab.search.session.timers = timers
            engine.finds = { _ in (names, true, false) }
            let field = try #require(tab.searchField)
            field.stringValue = "item"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            timers.advance(0.4)
            try #require(await waitUntil { tab.content.search != nil && tab.content.entries.count == names.count })
            harness.layout(tab)
            tab.content.search?.requestSort(.name)
            let lead = tab.content.entries[200].path.string
            tab.content.select(paths: [DiskPath(lead)])
            #expect(try leadIsInView(tab))

            let job = try #require(engine.jobs.keys.first)
            engine.progress(job, add: (0..<60).map { String(format: "!first-%02d", $0) })
            #expect(
                await waitUntil {
                    timers.advance(1)
                    return tab.content.entries.count == names.count + 60
                })
            #expect(try position(of: lead, tab) == 260)
            #expect(try leadIsInView(tab))
            await harness.close()
        }

        // What a write took away leaves the selection before the read comes in, keeping its place.
        @Test func itemsAWriteTookAwayLeaveTheSelectionAtOnce() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails, files: 10)
            let gone = tab.content.entries[3].path.string
            tab.content.select(paths: [DiskPath(gone)])
            try FileManager.default.removeItem(atPath: gone)
            tab.services.directoryService.cache.clear()
            tab.applyWriteEnd(
                WriteEndRefresh(
                    path: tab.folderPath, selecting: nil, treeSelectionPath: nil, treeReloadPaths: [],
                    leftPaths: [gone].map(DiskPath.init)))
            #expect(tab.content.selection.isEmpty)
            #expect(tab.content.selection.gapIndex == 3)
            try #require(await waitUntil { tab.content.entries.count == 9 })
            #expect(tab.content.selection.gapIndex == 3)
            await harness.close()
        }

        // A read begun before a write ended can land first, with the old listing: what the write made is still selected
        // when the read asked for comes in.
        @Test func aReadOlderThanTheWriteLeavesItsSelectionWaiting() async throws {
            let (harness, tab, _) = try await open(.viewAsDetails, files: 10)
            let folder = NodePath.dirname(tab.content.entries[0].path.string)
            let made = folder + "/made.txt"
            var created = false
            // Heard before the write's own observer: the old read has come in, and then the file is made.
            let token = tab.observe { change in
                guard change == .folder, !created else { return }
                created = true
                FileManager.default.createFile(atPath: made, contents: Data())
                tab.services.directoryService.cache.clear()
            }
            defer { withExtendedLifetime(token) {} }
            tab.reload()
            tab.applyWriteEnd(
                WriteEndRefresh(
                    path: tab.folderPath, selecting: [DiskPath(made)], treeSelectionPath: nil, treeReloadPaths: []))
            #expect(await waitUntil { tab.content.selection.leadPath == DiskPath(made) })
            await harness.close()
        }
    }
}

/// The same rules on the content pane alone, in each view: what they ask of it needs no tab or window.
@MainActor
struct LeadStaysOnThePaneTests {
    private nonisolated static let views: [ExplorerViewMode] = [.details, .list, .icons]

    private func pane(_ view: ExplorerViewMode) throws -> (ContentPaneController, any RevealScroller) {
        _ = NSApplication.shared
        let content = ContentPaneController(
            mode: view, folderSizes: FolderSizeService.shared.sizes(for: 9_002), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        let entries = (0..<400).map { ContentModelTests.entry(String(format: "item-%03d.txt", $0)) }
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: false)
        content.view.layoutSubtreeIfNeeded()
        return (content, try #require(content.pane as? any RevealScroller))
    }

    /// As scrolling by hand does; each view scrolls its own way.
    private func scrollAway(_ view: ExplorerViewMode, _ content: ContentPaneController, by distance: Double = 2_000) {
        content.pane?.scrollPosition = view == .list ? (top: 0, left: distance) : (top: distance, left: 0)
        // It did move, so what the tests say of it staying can tell.
        #expect(content.pane.map { $0.scrollPosition.top > 0 || $0.scrollPosition.left > 0 } == true)
    }

    /// The List counts its groups' titles among its rows; the other views count the items.
    private func leadIsInView(_ content: ContentPaneController, _ scroller: any RevealScroller) throws -> Bool {
        let lead = try #require(content.selection.leadPath)
        if let list = content.pane as? ListViewController {
            return scroller.isInView(index: try #require(list.row(of: DiskPath(lead.string))))
        }
        return scroller.isInView(index: try #require(content.entries.firstIndex { $0.path == DiskPath(lead.string) }))
    }

    /// The folder read again in place with `added` in it, in name order, as a refresh shows it.
    private func readAgain(_ content: ContentPaneController, adding added: [String]) {
        let entries = (content.entries + added.map { ContentModelTests.entry($0) }).sorted { $0.name < $1.name }
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: true)
        content.view.layoutSubtreeIfNeeded()
    }

    private func position(of path: String, _ content: ContentPaneController) throws -> Int {
        try #require(content.entries.firstIndex { $0.path == DiskPath(path) })
    }

    /// 200 files `a-…` then 200 `z-…`, grouped by name: the A group, then the Z group.
    private func lettersGrouped(_ view: ExplorerViewMode) throws -> (ContentPaneController, any RevealScroller) {
        _ = NSApplication.shared
        let content = ContentPaneController(
            mode: view, folderSizes: FolderSizeService.shared.sizes(for: 9_002), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        content.setView(sortBy: .name, direction: .asc, foldersFirst: true, includeHidden: false, groupBy: .name)
        let entries = ["a", "z"].flatMap { letter in
            (0..<200).map { ContentModelTests.entry(String(format: "\(letter)-%03d.txt", $0)) }
        }
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: false)
        content.view.layoutSubtreeIfNeeded()
        #expect(content.groups.count == 2)
        return (content, try #require(content.pane as? any RevealScroller))
    }

    private func reverseGroups(_ content: ContentPaneController, _ reversed: Bool) {
        content.setView(
            sortBy: .name, direction: .asc, foldersFirst: true, includeHidden: false, groupBy: .name,
            groupReversed: reversed)
        content.view.layoutSubtreeIfNeeded()
    }

    // The groups reversed are another order: the lead is shown in its new place though it was scrolled away; with
    // nothing selected the list starts at its top.
    @Test(arguments: [ExplorerViewMode.details, .icons])
    func reversedGroupsShowTheLeadOrStartAtTheTop(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try lettersGrouped(view)
        let lead = content.entries[30].path.string
        content.select(paths: [DiskPath(lead)])
        content.pane?.scrollPosition = (top: 100_000, left: 0)
        content.view.layoutSubtreeIfNeeded()
        #expect(try !leadIsInView(content, scroller))
        reverseGroups(content, true)
        #expect(try position(of: lead, content) == 230)
        #expect(content.selection.paths == [DiskPath(lead)])
        #expect(try leadIsInView(content, scroller))

        content.select(paths: [])
        content.pane?.scrollPosition = (top: 3_000, left: 0)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin.y > 0)
        reverseGroups(content, false)
        #expect(scroller.scrollOrigin.y == 0)
    }

    // Midnight regroups the dates in the same order: the list stays where it is scrolled, nothing selected.
    @Test func midnightLeavesTheListWhereItIs() throws {
        let (content, scroller) = try pane(.details)
        content.setView(sortBy: .name, direction: .asc, foldersFirst: true, includeHidden: false, groupBy: .modified)
        let anHourAgo = Int64((Date().timeIntervalSince1970 - 3_600) * 1_000)
        let entries = content.listed.map { entry in
            var dated = entry
            dated.modifiedMs = anHourAgo
            return dated
        }
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: true)
        content.view.layoutSubtreeIfNeeded()
        content.pane?.scrollPosition = (top: 3_000, left: 0)
        content.view.layoutSubtreeIfNeeded()
        let scrolled = scroller.scrollOrigin
        let redraws = content.wholeRedraws
        #expect(scrolled.y > 0)

        content.now = { Date().addingTimeInterval(86_400) }
        content.dayChanged()
        content.view.layoutSubtreeIfNeeded()
        // Regrouped: every row drawn again.
        #expect(content.wholeRedraws > redraws)
        #expect(scroller.scrollOrigin == scrolled)
    }

    // Where a selected item that left stood is forgotten by another order, so the arrow keys start from the top.
    @Test func anotherOrderForgetsWhereTheItemsThatLeftStood() throws {
        let (content, _) = try pane(.details)
        let gone = content.entries[200].path.string
        content.select(paths: [DiskPath(gone)])
        content.dropFromSelection([DiskPath(gone)])
        #expect(content.selection.gapIndex == 200)
        let rest = content.listed.filter { $0.path != DiskPath(gone) }.reversed()
        content.setView(sortBy: .name, direction: .desc, foldersFirst: true, includeHidden: false)
        content.show(folder: "/f", entries: Array(rest), selecting: nil, keepingScroll: true, reordered: true)
        #expect(content.selection == .empty)
    }

    // Items come before the lead: where the view is scrolled it would be out of view.
    @Test(arguments: views)
    func keepsTheLeadInViewWhenTheListChangesAroundIt(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        let lead = content.entries[150].path.string
        content.select(paths: [DiskPath(lead)])
        let before = scroller.scrollOrigin
        #expect(try leadIsInView(content, scroller))

        readAgain(content, adding: (0..<200).map { "a-\($0).txt" })

        #expect(try position(of: lead, content) == 350)
        #expect(try leadIsInView(content, scroller))
        #expect(scroller.scrollOrigin != before)
    }

    // A lead the view was scrolled away from doesn't bring the view back.
    @Test(arguments: views)
    func staysWhereItWasScrolledWhenAnItemIsAddedAboveALeadOutOfView(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.select(paths: [DiskPath(content.entries[5].path.string)])
        scrollAway(view, content)
        let before = scroller.scrollOrigin
        #expect(try !leadIsInView(content, scroller))

        readAgain(content, adding: ["a-new.txt"])

        #expect(content.entries.first?.name == "a-new.txt")
        #expect(scroller.scrollOrigin == before)
    }

    // A new item is selected before the folder is read again with it.
    @Test(arguments: views)
    func bringsANewItemIntoViewOnceTheListHasIt(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        let made = "/f/zz-new.txt"
        content.applySelection(.single(DiskPath(made)))
        let before = scroller.scrollOrigin

        readAgain(content, adding: ["zz-new.txt"])

        #expect(content.selection.leadPath == DiskPath(made))
        #expect(try leadIsInView(content, scroller))
        #expect(scroller.scrollOrigin != before)
    }

    // The item being renamed, and a refused name, come into view in the List and the Icons view; the Compact List
    // follows only the lead.
    @Test(arguments: views)
    func theItemBeingRenamedIsBroughtIntoViewButNotInTheCompactList(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.select(paths: [DiskPath(content.entries[5].path.string)])
        let renamed = content.entries[150].path.string
        let index = try position(of: renamed, content)

        #expect(content.beginRename(path: DiskPath(renamed)))
        #expect(scroller.isInView(index: index) == (view != .list))

        // The name is taken, as the file operations would say.
        content.pane?.scrollPosition = (top: 0, left: 0)
        content.refuseRename("An item named \u{201C}item-006.txt\u{201D} already exists.")
        #expect(content.inlineRename?.error != nil)
        #expect(scroller.isInView(index: index) == (view != .list))
    }

    // Scrolled away since: the view stays where it was scrolled.
    @Test(arguments: views)
    func staysWhereItWasScrolledWhenThePaneIsResized(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.select(paths: [DiskPath(content.entries[5].path.string)])
        scrollAway(view, content)
        let before = scroller.scrollOrigin
        content.view.setFrameSize(NSSize(width: 1_000, height: 600))
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == before)
    }

    // The item to show stays the same when the lead's name starts being edited: a lead scrolled away stays away.
    @Test(arguments: views)
    func renamingALeadScrolledAwayLeavesTheViewWhereItIs(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        let lead = content.entries[5].path.string
        content.select(paths: [DiskPath(lead)])
        scrollAway(view, content)
        let away = scroller.scrollOrigin
        #expect(content.beginRename(path: DiskPath(lead)))
        #expect(content.inlineRename != nil)
        #expect(scroller.scrollOrigin == away)
        content.renameCancelled()
        #expect(scroller.scrollOrigin == away)
    }

    // What a paste made is selected with its last item as the lead, and that is what ends up in
    // view, however far from the first item it is.
    @Test(arguments: views)
    func aSelectionOfItemsFarApartShowsTheLead(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        let picked = [content.entries[5].path.string, content.entries[300].path.string]
        content.show(folder: "/f", entries: content.entries, selecting: picked.map(DiskPath.init), keepingScroll: true)
        #expect(content.selection.leadPath == DiskPath(picked[1]))
        #expect(try leadIsInView(content, scroller))
    }

    // The same lead selected again asks for nothing: a lead scrolled away stays away.
    @Test(arguments: views)
    func selectingTheLeadAgainLeavesTheViewWhereItWasScrolled(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        let lead = content.entries[5].path.string
        content.select(paths: [DiskPath(lead)])
        scrollAway(view, content)
        let before = scroller.scrollOrigin
        content.select(paths: [DiskPath(lead)])
        content.applySelection(.single(DiskPath(lead)))
        #expect(scroller.scrollOrigin == before)
    }

    // The whole list coming back is a change of the list: a lead scrolled away stays away.
    @Test(arguments: views)
    func clearingTheFilterLeavesALeadScrolledAwayAlone(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.setFilter("1")
        #expect(content.entries.count < 400 && content.entries.count > 50)
        content.view.layoutSubtreeIfNeeded()
        content.select(paths: [DiskPath(content.entries[1].path.string)])
        scrollAway(view, content, by: 1_500)
        let before = scroller.scrollOrigin
        #expect(try !leadIsInView(content, scroller))
        content.applyFilterKey(.clear)
        #expect(content.filter.isEmpty)
        #expect(scroller.scrollOrigin == before)
    }

    // A lead in view moves with the list and stays in view.
    @Test(arguments: views)
    func clearingTheFilterKeepsALeadInViewInView(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.setFilter("1")
        #expect(content.entries.count < 400 && content.entries.count > 50)
        content.view.layoutSubtreeIfNeeded()
        content.select(paths: [DiskPath(content.entries[30].path.string)])
        #expect(try leadIsInView(content, scroller))
        content.applyFilterKey(.clear)
        #expect(content.entries.count == 400)
        #expect(try leadIsInView(content, scroller))
    }

    // Typing a filter whose best match is far down the list reveals it on the first reload, and narrowing to nothing
    // clamps the scroll position cleanly back inside the shrunk content.
    @Test(arguments: views)
    func typingAFilterRevealsAFarMatchAndClampsWhenShrunk(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.applyFilterKey(.type("3"))
        content.applyFilterKey(.type("5"))
        content.applyFilterKey(.type("0"))
        #expect(content.selection.leadPath == "/f/item-350.txt")
        #expect(try leadIsInView(content, scroller))

        // Scroll far down in the full list, then filter to a single match and to no matches: scroll clamps cleanly.
        content.applyFilterKey(.clear)
        content.view.layoutSubtreeIfNeeded()
        scrollAway(view, content, by: 2_000)
        #expect(scroller.scrollOrigin.x > 0 || scroller.scrollOrigin.y > 0)
        content.applyFilterKey(.type("z"))
        content.applyFilterKey(.type("z"))
        content.applyFilterKey(.type("z"))
        #expect(content.entries.isEmpty)
        #expect(scroller.scrollOrigin == .zero)
    }

    // Opening an empty filter bar shrinks the viewport without changing the list or selection: a lead sitting at the
    // bottom edge stays in view, while a lead the user scrolled away from stays untouched.
    @Test(arguments: views)
    func openingAnEmptyFilterBarKeepsAnEdgeLeadInViewAndLeavesAScrolledAwayLeadAlone(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try pane(view)
        content.view.layoutSubtreeIfNeeded()
        // Pick an item near the bottom (or right) edge of the initial viewport by selecting near the end and checking
        // that it lands flush with the trailing edge, then opening an empty filter bar without choosing a filter.
        let edgeLead = content.entries[300].path.string
        content.select(paths: [DiskPath(edgeLead)])
        content.view.layoutSubtreeIfNeeded()
        #expect(try leadIsInView(content, scroller))
        content.setFilterBarShown(true)
        content.view.layoutSubtreeIfNeeded()
        #expect(try leadIsInView(content, scroller))

        // Now hide the bar, scroll far away from the lead, and toggle the bar repeatedly: scroll stays where the user
        // left it on open, close, reopen, and even after an intervening quiet row update.
        content.setFilterBarShown(false)
        content.view.layoutSubtreeIfNeeded()
        content.select(paths: [DiskPath(content.entries[2].path.string)])
        scrollAway(view, content, by: 1_500)
        let away = scroller.scrollOrigin
        #expect(try !leadIsInView(content, scroller))
        content.setFilterBarShown(true)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)
        content.setFilterBarShown(false)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)
        content.setFilterBarShown(true)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)

        // Quiet row update while scrolled away, followed by closing and reopening the bar: still stays at `away`.
        content.setFilterBarShown(false)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)
        readAgain(content, adding: ["zz-after.txt"])
        #expect(scroller.scrollOrigin == away)
        content.setFilterBarShown(true)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)
        content.setFilterBarShown(false)
        content.view.layoutSubtreeIfNeeded()
        #expect(scroller.scrollOrigin == away)
    }

    // MARK: Views whose places move with the list or the width

    /// A folder of items of two shapes before their own are known, as Rows lays them out (squares, and movies 16:9),
    /// Rows placing each by its shape and the shapes before it.
    private func shapes(_ view: ExplorerViewMode, count: Int = 400) throws -> (
        ContentPaneController, any RevealScroller
    ) {
        _ = NSApplication.shared
        let content = ContentPaneController(
            mode: view, folderSizes: FolderSizeService.shared.sizes(for: 9_002), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        content.show(folder: "/f", entries: Self.shaped("item", count: count), selecting: nil, keepingScroll: false)
        content.view.layoutSubtreeIfNeeded()
        return (content, try #require(content.pane as? any RevealScroller))
    }

    private static func shaped(_ prefix: String, count: Int) -> [DirectoryEntry] {
        (0..<count).map { index in
            let name = String(format: "\(prefix)-%03d", index)
            switch index % 3 {
            case 0: return ContentModelTests.entry(name + ".txt")
            case 1: return ContentModelTests.entry(name + ".mov")
            default: return ContentModelTests.entry(name, kind: .directory)
            }
        }
    }

    private nonisolated static let movingViews: [ExplorerViewMode] = [.previewRows, .previewGrid, .icons]

    // Items come before a lead in view, of another shape than most before it: in Rows the lead's old place is in
    // other rows in the list made again, and it is still kept in view, as a filter going back a letter brings items
    // back before it.
    @Test(arguments: movingViews)
    func keepsTheLeadInViewWhenItemsOfOtherShapesComeBeforeIt(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        let lead = content.entries[300].path.string
        content.select(paths: [DiskPath(lead)])
        #expect(try leadIsInView(content, scroller))

        // Movies alone, wider than most of what was before the lead: the rows before it are other rows.
        let added = (0..<200).map { ContentModelTests.entry(String(format: "a-%03d.mov", $0)) }
        let entries = (content.entries + added).sorted { $0.name < $1.name }
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: true)
        content.view.layoutSubtreeIfNeeded()

        #expect(try position(of: lead, content) == 500)
        #expect(try leadIsInView(content, scroller))
    }

    // Near the end of the folder, the lead at the top of the view: the pane made wider holds more a row, so the
    // folder is shorter and the view is pushed back to its new end, past the lead. The lead is still kept in view,
    // that push not being a scroll of the user's.
    @Test(arguments: movingViews)
    func keepsTheLeadInViewWhenAWiderPanePushesTheViewBack(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        let grid = try #require(content.pane as? ItemGridPane)
        content.pane?.scrollPosition = (top: 1_000_000, left: 0)
        content.view.layoutSubtreeIfNeeded()
        let end = scroller.scrollOrigin.y
        let height = grid.viewport.height
        // The last item whose top is a screen and a half above the end: shown at the top of the view.
        let lead = try #require(
            (0..<content.entries.count).reversed().first {
                (grid.revealOffset(for: $0)?.y ?? end) <= end - 1.5 * height
            })
        content.select(paths: [DiskPath(content.entries[lead].path.string)])
        let top = try #require(grid.revealOffset(for: lead))
        content.pane?.scrollPosition = (top: Double(top.y), left: 0)
        content.view.layoutSubtreeIfNeeded()
        #expect(try leadIsInView(content, scroller))

        content.view.frame = NSRect(x: 0, y: 0, width: 1_500, height: 600)
        content.view.layoutSubtreeIfNeeded()

        #expect(scroller.scrollOrigin.y < top.y)
        #expect(try leadIsInView(content, scroller))
    }

    // Scrolled away from the lead by the user, a wider pane still leaves the view where the user put it.
    @Test(arguments: movingViews)
    func aWiderPaneLeavesAViewScrolledAwayFromTheLead(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        content.select(paths: [DiskPath(content.entries[2].path.string)])
        content.pane?.scrollPosition = (top: 3_000, left: 0)
        content.view.layoutSubtreeIfNeeded()
        #expect(try !leadIsInView(content, scroller))

        content.view.frame = NSRect(x: 0, y: 0, width: 1_200, height: 600)
        content.view.layoutSubtreeIfNeeded()

        #expect(try !leadIsInView(content, scroller))
    }

    // MARK: The preview views' own state, taken in for the new list

    /// The places of a Previews pane opened afresh on `entries` in `sortBy`'s order and `groupBy`'s groups.
    private func freshPlaces(
        _ view: ExplorerViewMode, _ entries: [DirectoryEntry], direction: SortDirectionPreference = .asc,
        groupBy: GroupByPreference = .none
    ) throws -> PreviewPlaces {
        let content = ContentPaneController(
            mode: view, folderSizes: FolderSizeService.shared.sizes(for: 9_002), loaders: .placeholder)
        content.view.frame = NSRect(x: 0, y: 0, width: 900, height: 600)
        content.setView(
            sortBy: .name, direction: direction, foldersFirst: true, includeHidden: false, groupBy: groupBy)
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: false)
        content.view.layoutSubtreeIfNeeded()
        return try #require(content.pane as? PreviewsViewController).places
    }

    private func places(_ content: ContentPaneController) throws -> PreviewPlaces {
        try #require(content.pane as? PreviewsViewController).places
    }

    private nonisolated static let previewViews: [ExplorerViewMode] = [.previewRows, .previewGrid]

    // Another order or other groups, an item selected: the items are placed by their own shapes in the new order and
    // under the new groups, as a pane opened on them is, and the lead is shown.
    @Test(arguments: previewViews)
    func anotherOrderOrOtherGroupsWithALeadPlaceTheItemsAfresh(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        let listed = content.listed
        content.select(paths: [DiskPath(content.entries[300].path.string)])
        /// As the tab has it: the view set, then the folder read again in its new order and groups.
        func change(_ direction: SortDirectionPreference, _ groupBy: GroupByPreference) {
            content.setView(
                sortBy: .name, direction: direction, foldersFirst: true, includeHidden: false, groupBy: groupBy)
            content.show(folder: "/f", entries: listed, selecting: nil, keepingScroll: true, reordered: true)
            content.view.layoutSubtreeIfNeeded()
        }

        change(.desc, .none)
        #expect(try places(content) == freshPlaces(view, listed, direction: .desc))
        #expect(try leadIsInView(content, scroller))

        change(.desc, .kind)
        #expect(!content.groups.isEmpty)
        #expect(try places(content) == freshPlaces(view, listed, direction: .desc, groupBy: .kind))
        #expect(try leadIsInView(content, scroller))
    }

    // A file renamed into another shape, the same count of items, an item selected: the items are placed as a pane
    // opened on the new list places them, and the lead stays in view.
    @Test(arguments: previewViews)
    func aFileRenamedIntoAnotherShapeIsPlacedAsAfresh(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        let lead = content.entries[300].path.string
        content.select(paths: [DiskPath(lead)])
        #expect(try leadIsInView(content, scroller))

        // A square, before the lead, becomes a movie, which Rows lays out 16:9.
        var entries = content.listed.filter { $0.name != "item-000.txt" }
        entries.append(ContentModelTests.entry("item-000.mov"))
        content.show(folder: "/f", entries: entries, selecting: nil, keepingScroll: true)
        content.view.layoutSubtreeIfNeeded()

        #expect(try places(content) == freshPlaces(view, entries))
        #expect(try leadIsInView(content, scroller))
    }

    // The lead in view, the view scrolled by the user since it was shown and the lead still in view: a wider pane
    // keeps it in view.
    @Test(arguments: movingViews)
    func aWiderPaneKeepsALeadTheUserScrolledToKeepInView(_ view: ExplorerViewMode) throws {
        let (content, scroller) = try shapes(view)
        let lead = content.entries[300].path.string
        content.select(paths: [DiskPath(lead)])
        #expect(try leadIsInView(content, scroller))
        let shown = scroller.scrollOrigin
        content.pane?.scrollPosition = (top: Double(shown.y) + 150, left: 0)
        content.view.layoutSubtreeIfNeeded()
        #expect(try leadIsInView(content, scroller))

        content.view.frame = NSRect(x: 0, y: 0, width: 1_500, height: 600)
        content.view.layoutSubtreeIfNeeded()

        #expect(try leadIsInView(content, scroller))
    }
}
