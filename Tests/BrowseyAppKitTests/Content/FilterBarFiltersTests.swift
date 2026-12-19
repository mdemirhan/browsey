// The filter bar's filters in a pane: a name added stays in every folder, typing opens the bar and its end closes it,
// hiding keeps the choices, the menus list the whole folder and count what choosing would leave
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct FilterBarFiltersTests {
        /// Desk: two screenshots, a note and Projects (a screenshot, a plan and Archive).
        private func desk(_ harness: ExplorerHarness) throws -> String {
            let desk = harness.folder.url.appendingPathComponent("Desk")
            let projects = desk.appendingPathComponent("Projects")
            try FileManager.default.createDirectory(
                at: projects.appendingPathComponent("Archive"), withIntermediateDirectories: true)
            for (folder, name) in [
                (desk, "Screenshot 09.12.png"), (desk, "Screenshot 10.02.png"), (desk, "notes.md"),
                (projects, "Screenshot 11.31.png"), (projects, "plan.md"),
            ] {
                try "x".write(to: folder.appendingPathComponent(name), atomically: true, encoding: .utf8)
            }
            let path = desk.path
            guard let resolved = realpath(path, nil) else { return path }
            defer { free(resolved) }
            return String(cString: resolved)
        }

        private func names(_ tab: MainWindowController) -> [String] { tab.content.entries.map(\.name) }

        private func type(_ text: String, _ content: ContentPaneController) {
            for letter in text { content.applyFilterKey(.type(String(letter))) }
        }

        private func arrived(_ pane: BrowserPane) async {
            #expect(await waitUntil { pane.loaded && pane.hasShownFolder && !pane.isNavigating })
            await settle()
        }

        private func rows(_ tab: MainWindowController, _ group: FilterGroup) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: tab.content.filterMenuRows(group).map { ($0.value.title, $0.count) })
        }

        @Test func addingTheNameTypedKeepsWhatIsOnScreenAndTheBar() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            #expect(!tab.canPerform(.togglePinFilter))
            #expect(!tab.content.container.filterBar.isShowingFilter)

            type("scr", tab.content)
            #expect(names(tab) == ["Screenshot 09.12.png", "Screenshot 10.02.png"])
            #expect(tab.canPerform(.togglePinFilter))
            #expect(tab.content.container.filterBar.isShowingFilter)

            tab.perform(.togglePinFilter)
            #expect(tab.content.paneFilters.names == [NameFilter(text: "scr", mode: .fuzzy)])
            #expect(tab.content.filter.isEmpty)
            // The name matches folders as it did while typed: nothing on screen changes.
            #expect(names(tab) == ["Screenshot 09.12.png", "Screenshot 10.02.png"])
            #expect(tab.menuState.filterBarShown)
            #expect(tab.content.container.filterBar.isShowingFilter)
            // Esc has no name to clear and leaves the bar's filters.
            tab.content.applyFilterKey(.clear)
            #expect(names(tab).count == 2)
        }

        @Test func typingOpensTheBarAndItsEndClosesItUnlessSomethingIsChosen() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            let bar = tab.content.container.filterBar

            type("n", tab.content)
            #expect(bar.isShowingFilter)
            tab.content.applyFilterKey(.clear)
            #expect(!bar.isShowingFilter)
            type("n", tab.content)
            tab.content.applyFilterKey(.erase)
            #expect(!bar.isShowingFilter)

            // Text chosen in Kind, then the bar hidden: nothing filters, and the choice is kept.
            tab.perform(.toggleFilterBar)
            #expect(bar.isShowingFilter)
            tab.content.toggleFilterValue(FilterValue.category(.text).id, in: .category)
            #expect(names(tab) == ["notes.md"])
            tab.perform(.toggleFilterBar)
            #expect(!bar.isShowingFilter)
            #expect(names(tab).count == 4)
            #expect(tab.content.paneFilters.hasChoices)

            // Typing brings the bar back with its choice on, and it stays when the name ends.
            type("n", tab.content)
            #expect(bar.isShowingFilter)
            #expect(names(tab) == ["notes.md"])
            tab.content.applyFilterKey(.clear)
            #expect(bar.isShowingFilter)
            #expect(names(tab) == ["notes.md"])
        }

        @Test func aNameAddedFollowsThePaneAndATypedOneEndsWithItsFolder() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            type("scr", tab.content)
            tab.perform(.togglePinFilter)

            await tab.activePane.navigate(to: DiskPath(path + "/Projects"), cause: .command)
            #expect(tab.content.paneFilters.names.first?.text == "scr")
            // Archive's name doesn't match: a name filters folders too.
            #expect(names(tab) == ["Screenshot 11.31.png"])

            tab.perform(.goBack)
            await arrived(tab.activePane)
            #expect(tab.shownFolderPath == DiskPath(path))
            #expect(names(tab) == ["Screenshot 09.12.png", "Screenshot 10.02.png"])

            // A name typed and not added ends with its folder, and the bar typing opened goes with it.
            tab.perform(.clearFilters)
            tab.perform(.toggleFilterBar)
            #expect(!tab.content.container.filterBar.isShowingFilter)
            type("scr", tab.content)
            await tab.activePane.navigate(to: DiskPath(path + "/Projects"), cause: .command)
            #expect(tab.content.filter.isEmpty)
            #expect(!tab.content.container.filterBar.isShowingFilter)
            #expect(names(tab).count == 3)
        }

        @Test func eachPaneHasItsOwnBar() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            let left = tab.activePane
            type("scr", left.content)
            tab.perform(.togglePinFilter)

            let right = tab.openSecondPane(at: DiskPath(path + "/Projects"))
            await arrived(right)
            harness.layout(tab)
            #expect(right.content.paneFilters == PaneFilters())
            #expect(right.content.entries.count == 3)

            tab.perform(.swapPanes)
            #expect(tab.panes.first === right)
            #expect(left.content.paneFilters.names.first?.text == "scr")
            tab.focusPane(right)
            #expect(!tab.menuState.filterBarShown)
            #expect(!tab.canPerform(.togglePinFilter))
            #expect(!tab.canPerform(.clearFilters))
            tab.focusPane(left)
            #expect(tab.menuState.filterBarShown)
            #expect(tab.canPerform(.clearFilters))

            // A pane opened on the active pane's own folder is a copy of it, its bar included, as Duplicate Tab copies.
            tab.activate(right)
            tab.closePane()
            let copy = tab.openSecondPane(at: DiskPath(path))
            await arrived(copy)
            #expect(copy.content.paneFilters == left.content.paneFilters)
        }

        // An item the bar hides that is to be shown (selected here) hides the bar's filters, kept; shown again, they
        // hide it, and it leaves the selection.
        @Test func showingAnItemTheBarHidesHidesTheBarAndShowingItAgainLetsGoOfIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            type("scr", tab.content)
            tab.perform(.togglePinFilter)

            tab.content.select(paths: [path + "/notes.md"].map(DiskPath.init))
            #expect(!tab.content.paneFilters.isShown)
            #expect(tab.content.paneFilters.hasChoices)
            #expect(tab.content.selection.paths == [DiskPath(path + "/notes.md")])
            #expect(names(tab).count == 4)

            tab.perform(.toggleFilterBar)
            #expect(names(tab).count == 2)
            #expect(tab.content.selection.paths.isEmpty)

            tab.perform(.clearFilters)
            #expect(!tab.content.paneFilters.hasChoices)
            #expect(tab.content.container.filterBar.isShowingFilter)
            #expect(names(tab).count == 4)
        }

        @Test func theMenusListTheWholeFolderAndCountWhatChoosingWouldLeave() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            tab.perform(.toggleFilterBar)
            #expect(rows(tab, .category) == ["Folders": 1, "Pictures": 2, "Text": 1])
            #expect(tab.content.filterMenuRows(.fileExtension).map(\.value.title) == ["md", "png"])
            // The folder is counted as every item is.
            let dateRows = tab.content.filterMenuRows(.date)
            // Today, and below a line the day itself, each holding every item.
            #expect(dateRows.count == 2 && dateRows[0].value.title == "Today" && dateRows[1].separatedAbove)
            #expect(dateRows.allSatisfy { $0.count == 4 })

            // A name typed changes the counts, not which values are listed.
            type("scr", tab.content)
            #expect(rows(tab, .category) == ["Folders": 0, "Pictures": 2, "Text": 0])

            // A value chosen in a folder that has none is listed, with no items.
            tab.content.applyFilterKey(.clear)
            tab.content.toggleFilterValue(FilterValue.fileExtension("pdf").id, in: .fileExtension)
            let missing = tab.content.filterMenuRows(.fileExtension).last
            #expect(missing?.isMissing == true && missing?.isChosen == true && missing?.count == 0)
            // A folder has no extension: it goes too.
            #expect(names(tab).isEmpty)
        }

        @Test func theFolderReadsItsTagsOnlyWhenTagsMenuOpensOrATagFilterIsActive() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(path + "/notes.md"))
            try FinderTags.write([FinderTag(name: "Work", color: nil)], to: DiskPath(path + "/Screenshot 09.12.png"))
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            #expect(tab.content.listed.allSatisfy { $0.tagNames == nil })

            // Showing the bar alone does not read every item's xattrs, and unread tags do not fabricate "No Tags".
            tab.perform(.toggleFilterBar)
            #expect(!tab.content.wantsTagNames)
            #expect(tab.content.tagsUnread)
            #expect(tab.content.filterMenuRows(.tags).isEmpty)

            // Opening the Tags menu reads them once and populates the real tag counts.
            tab.content.tagsMenuOpening()
            #expect(tab.content.wantsTagNames)
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            #expect(!tab.content.tagsUnread)
            #expect(rows(tab, .tags) == ["Work": 1, "Red": 1, "No Tags": 2])

            // Closing the menu without choosing a tag ends transient demand while keeping the loaded tags in place.
            tab.content.tagsMenuClosed()
            #expect(!tab.content.wantsTagNames)
            #expect(rows(tab, .tags) == ["Work": 1, "Red": 1, "No Tags": 2])

            // Choosing a tag filter keeps tag-name demand active even with the menu closed.
            tab.content.toggleFilterValue(FilterValue.tag("Red").id, in: .tags)
            #expect(tab.content.wantsTagNames)
            // Projects, untagged, goes as a file without Red does.
            #expect(names(tab) == ["notes.md"])
        }

        // Opening Tags enriches the listing without redrawing or reloading any row, closing Tags and refreshing with
        // one genuinely changed file reloads only that one row (not every `names -> nil` entry), demand stays scoped
        // to the folder, and active chosen tags show with unknown counts while unread.
        @Test func openingClosingTagsAndRefreshingReloadsOnlyVisuallyChangedRow() async throws {
            final class SpyPane: NSViewController, FolderPane {
                weak var host: (any ContentPaneHost)?
                var focusView: NSView { view }
                var scrollPosition: (top: Double, left: Double) = (0, 0)
                var dragView: NSView { view }
                var itemsBackground: PictureBackground { .window }
                var reloadRowsLog: [Set<DiskPath>] = []
                var filesChangedLog: [Set<DiskPath>?] = []
                var refreshLog: [Set<DiskPath>?] = []
                var adoptCount = 0
                var fullReloadCount = 0
                override func loadView() { view = NSView(frame: NSRect(x: 0, y: 0, width: 200, height: 200)) }
                func reload(scrollToTop: Bool) { fullReloadCount += 1 }
                func adoptEntries() { adoptCount += 1 }
                func reloadRows(paths: Set<DiskPath>) { reloadRowsLog.append(paths) }
                func filesChanged(paths: Set<DiskPath>?) { filesChangedLog.append(paths) }
                func refresh(paths: Set<DiskPath>?) { refreshLog.append(paths) }
                func syncRename() {}
                func showNothingMatches(_ shown: Bool) {}
                func showPaneState(_ shown: Bool) {}
                func clipboardMarksChanged() {}
                func flashClipboardMarks() {}
                func dragPlacements(for paths: [String]) -> [DiskPath: FileDragPlacement] { [:] }
            }

            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            try #require(await waitUntil { tab.content.entries.count == 4 })
            let spy = SpyPane()
            tab.content.setPaneForTests(spy)

            tab.perform(.toggleFilterBar)
            spy.reloadRowsLog.removeAll()
            spy.filesChangedLog.removeAll()
            spy.refreshLog.removeAll()
            spy.adoptCount = 0
            spy.fullReloadCount = 0

            // Open Tags (`nil -> names`): adopts entries with zero row reloads, zero refreshes, and zero invalidations.
            tab.content.tagsMenuOpening()
            #expect(tab.content.wantsTagNames(forFolder: DiskPath(path)))
            #expect(!tab.content.wantsTagNames(forFolder: DiskPath(path + "/Projects")))
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            #expect(spy.fullReloadCount == 0)
            #expect(spy.reloadRowsLog.isEmpty)
            #expect(spy.refreshLog.isEmpty)
            #expect(spy.filesChangedLog.isEmpty)
            #expect(spy.adoptCount >= 1)

            // Close Tags and deliver an ordinary relist (`names -> nil`) where only `notes.md` actually changed.
            tab.content.tagsMenuClosed()
            spy.reloadRowsLog.removeAll()
            spy.filesChangedLog.removeAll()
            let notesPath = try #require(tab.content.listed.first { $0.name == "notes.md" }?.path.string)
            var refreshed = tab.content.listed
            for index in refreshed.indices {
                refreshed[index].tagNames = nil
                if refreshed[index].path == DiskPath(notesPath) {
                    refreshed[index].modifiedMs = (refreshed[index].modifiedMs ?? 0) + 1_000
                }
            }
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: refreshed, selecting: nil, keepingScroll: true,
                changedPaths: [DiskPath(notesPath)])
            #expect(spy.fullReloadCount == 0)
            #expect(spy.reloadRowsLog == [[DiskPath(notesPath)]])
            #expect(spy.filesChangedLog.isEmpty)

            // Navigating to another folder with a restored tag filter does not fabricate "No Tags" while unread.
            tab.content.toggleFilterValue(FilterValue.tag("Red").id, in: .tags)
            var unreadEntry = try #require(tab.content.listed.first)
            unreadEntry.path = DiskPath(path + "/Projects/item.txt")
            unreadEntry.name = "item.txt"
            unreadEntry.tagNames = nil
            tab.content.show(
                folder: DiskPath(path + "/Projects"), entries: [unreadEntry], selecting: nil, keepingScroll: false)
            #expect(tab.content.tagsUnread)
            let unreadRows = tab.content.filterMenuRows(.tags)
            try #require(unreadRows.count == 1)
            #expect(unreadRows[0].isChosen && !unreadRows[0].countKnown && !unreadRows[0].isMissing)
        }

        // Choosing No Tags, hiding the bar so the folder relists without tag names, selecting a tagged file, and
        // showing the bar again defers the Tags filter until names arrive and then drops the newly hidden selection
        // so file commands (such as Duplicate) cannot target the hidden file.
        @Test func resolvedTagFilterDropsNewlyHiddenSelectionAndCommandTargets() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let notesPath = path + "/notes.md"
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(notesPath))
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })

            tab.perform(.toggleFilterBar)
            tab.content.tagsMenuOpening()
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            tab.content.toggleFilterValue(FilterValue.noTags.id, in: .tags)
            tab.content.tagsMenuClosed()
            #expect(!names(tab).contains("notes.md"))

            // Hide the bar and relist without tag names.
            tab.perform(.toggleFilterBar)
            tab.services.directoryService.cache.clear()
            tab.activePane.reload(changedPaths: [])
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames == nil } })

            // Select the tagged file while the bar is hidden, then show the bar again.
            let actualNotes = try #require(tab.content.listed.first { $0.name == "notes.md" }?.path.string)
            tab.content.select(paths: [DiskPath(actualNotes)])
            #expect(tab.content.selection.paths == [DiskPath(actualNotes)])
            #expect(tab.selectedPaths == [DiskPath(actualNotes)])
            #expect(tab.canPerform(.duplicateSelection))

            tab.perform(.toggleFilterBar)
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            #expect(!names(tab).contains("notes.md"))
            #expect(tab.content.selection.paths.isEmpty)
            #expect(tab.selectedPaths.isEmpty)
            #expect(!tab.canPerform(.duplicateSelection))
        }

        // Mixed selection when a deferred Tags filter resolves: a path deliberately selected outside another filter
        // beforehand survives as the lead and command target, while a path that was visible until tags arrived drops.
        @Test func resolvedTagFilterReconcilesMixedSelectionPerPath() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(path + "/notes.md"))
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })

            // Activate Extension = md and Tags = No Tags, then deliver an unread listing of the same folder so the
            // Extension filter hides the PNG while the Tags filter is deferred waiting for tag names.
            tab.perform(.toggleFilterBar)
            tab.content.toggleFilterValue(FilterValue.fileExtension("md").id, in: .fileExtension)
            tab.content.toggleFilterValue(FilterValue.noTags.id, in: .tags)
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })

            let actualNotes = try #require(tab.content.listed.first { $0.name == "notes.md" }?.path.string)
            let actualShot = try #require(tab.content.listed.first { $0.name == "Screenshot 09.12.png" }?.path.string)
            var unreadEntries = tab.content.listed
            for index in unreadEntries.indices { unreadEntries[index].tagNames = nil }
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: unreadEntries,
                selecting: [DiskPath(actualShot), DiskPath(actualNotes)],
                keepingScroll: true, changedPaths: [])
            // `actualNotes` is visible (Tags deferred); `actualShot` is deliberately selected outside Extension = md.
            #expect(tab.content.entries.map(\.path.string) == [actualNotes])
            #expect(tab.content.selection.paths == [DiskPath(actualShot), DiskPath(actualNotes)])

            // Enriched listing arrives: `actualNotes` is newly hidden by No Tags and drops; `actualShot` survives.
            var enriched = unreadEntries
            for index in enriched.indices {
                enriched[index].tagNames = enriched[index].path == DiskPath(actualNotes) ? ["Red"] : []
            }
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: enriched, selecting: nil, keepingScroll: true,
                changedPaths: [])
            #expect(tab.content.entries.isEmpty)
            #expect(tab.content.selection.paths == [DiskPath(actualShot)])
            #expect(tab.content.selection.leadPath == DiskPath(actualShot))
            #expect(tab.selectedPaths == [DiskPath(actualShot)])
            #expect(tab.canPerform(.duplicateSelection))
        }

        // A folder-watch refresh while search results are showing updates the kept folder without tag names; closing
        // search requests tag names again so an active Tags filter re-applies automatically.
        @Test func closingSearchAfterBackgroundRefreshRestoresActiveTagFilter() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(path + "/notes.md"))
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })

            tab.perform(.toggleFilterBar)
            tab.content.tagsMenuOpening()
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            tab.content.toggleFilterValue(FilterValue.tag("Red").id, in: .tags)
            tab.content.tagsMenuClosed()
            #expect(names(tab) == ["notes.md"])
            var unreadUnderlying = tab.content.listed
            for index in unreadUnderlying.indices { unreadUnderlying[index].tagNames = nil }

            // Enter search mode, then deliver a folder refresh underneath search (which reads without tag names).
            let engine = FakeSearchEngine()
            engine.finds = { _ in (["notes.md", "Screenshot 09.12.png"], false, false) }
            let pane = tab.activePane
            pane.search.session.engine = engine
            pane.search.session.submit("s")
            #expect(await waitUntil { pane.search.session.isSearchMode && tab.content.entries.count == 2 })

            tab.services.directoryService.cache.clear()
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: unreadUnderlying, selecting: nil,
                keepingScroll: true,
                changedPaths: [])

            // Close search: tag names are requested automatically and the Red filter re-applies.
            pane.search.session.clearCommittedSearch()
            #expect(await waitUntil { !pane.search.session.isSearchMode })
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            #expect(names(tab) == ["notes.md"])
        }

        // Clicking an open filter-group button a second time closes the popover, notifies close cleanup, and catches
        // up bar titles deferred while the popover was open.
        @Test func secondClickOnOpenFilterGroupCatchesUpBarTitlesAndClosesDemand() async throws {
            let window = NSWindow(
                contentRect: NSRect(x: -10_000, y: -10_000, width: 700, height: 120),
                styleMask: [.borderless], backing: .buffered, defer: false)
            window.orderBack(nil)
            defer { window.orderOut(nil) }

            let bar = ListFilterBarView(frame: NSRect(x: 0, y: 0, width: 700, height: ListFilterBarView.height))
            window.contentView?.addSubview(bar)
            var state = FilterBarState()
            state.filters = PaneFilters(isShown: true)
            let redID = FilterValue.tag("Red").id
            state.title = { $0 == redID ? "Red" : nil }
            bar.menuRows = { _ in
                [
                    FilterMenuRow(
                        value: .tag("Red"), count: 1, isChosen: state.filters.isChosen(redID, in: .tags),
                        isMissing: false)
                ]
            }
            var closedGroups: [FilterGroup] = []
            bar.onCloseGroup = { closedGroups.append($0) }
            bar.onToggleValue = { group, id in
                let done = state.filters.toggle(id, in: group)
                bar.show(true, state: state, theme: AppearanceModel.shared.theme)
                return done
            }
            bar.show(true, state: state, theme: AppearanceModel.shared.theme)
            bar.layoutSubtreeIfNeeded()

            let tagsButton = try #require(bar.groupButtons[.tags])
            bar.open(.tags, from: tagsButton)
            #expect(bar.choices?.isShown == true)
            // Choose "Red" while the popover stays open (button title is deferred while open).
            #expect(bar.choices?.choose(title: "Red") == true)
            #expect(tagsButton.title == "Tags")

            // Clicking the same button again closes the popover and catches up the deferred title.
            bar.open(.tags, from: tagsButton)
            bar.layoutSubtreeIfNeeded()
            #expect(bar.choices == nil)
            #expect(closedGroups == [.tags])
            #expect(tagsButton.title == "Red")
        }

        @Test func duplicateTabKeepsTheBarAndANewTabStartsWithout() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            type("scr", tab.content)
            tab.perform(.togglePinFilter)

            #expect(tab.activePane.liveView?.paneFilters?.names.first?.text == "scr")
            let snapshot = tab.snapshot
            #expect(ExplorerTabs.newTab(from: snapshot).view?.paneFilters == nil)
        }

        // The bar is saved with its pane at quit, each pane's its own, and comes back as it was, before the folder is
        // read (the file read back: `PaneFiltersTests`); a new window from the tab starts without one.
        @Test func theBarIsKeptAtQuitWithEachPane() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            let right = tab.openSecondPane(at: DiskPath(path + "/Projects"))
            await arrived(right)
            tab.activate(tab.panes[0])
            type("scr", tab.content)
            tab.perform(.togglePinFilter)
            tab.panes[0].content.toggleFilterValue(FilterValue.category(.pictures).id, in: .category)
            right.content.setFilterBarShown(true)

            let saved = tab.openTab
            #expect(saved.filters?.names.map(\.text) == ["scr"])
            #expect(saved.filters?.chosenIDs(.category) == [FilterValue.category(.pictures).id])
            #expect(saved.secondPane?.filters == PaneFilters(isShown: true))

            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let relaunched = MainWindowController(
                tab: StartupTabs.startupTab(saved, homePath: DiskPath(home)), frame: nil)
            #expect(relaunched.panes[0].content.paneFilters == tab.panes[0].content.paneFilters)
            #expect(relaunched.panes[1].content.paneFilters == PaneFilters(isShown: true))
            #expect(tab.activePaneTab.filters == nil)
        }

        // Each change to the bar is kept as it is made, as quit writes only what the tab last kept: a value chosen, a
        // name added, Clear. A bar only a typed name opened isn't kept as shown.
        @Test func eachChangeToTheBarIsKeptAtOnce() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            let record = try #require(tab.group?.recordID)
            func kept() -> PaneFilters? { harness.store.windowPreferences(record).openTabs.first?.filters }

            type("s", tab.content)
            #expect(tab.content.paneFilters.isShown)
            #expect(tab.content.keptFilters == PaneFilters())
            #expect(tab.openTab.filters == nil)
            tab.content.applyFilterKey(.clear)

            // Temporarily opening and closing the bar by typing does not change persisted `keptFilters`, so it fires
            // no redundant `onFiltersChanged` notifications.
            let originalHandler = tab.content.onFiltersChanged
            var notifications = 0
            tab.content.onFiltersChanged = {
                notifications += 1
                originalHandler?()
            }
            type("s", tab.content)
            #expect(notifications == 0)
            tab.content.applyFilterKey(.clear)
            #expect(notifications == 0)
            tab.content.onFiltersChanged = originalHandler

            tab.perform(.toggleFilterBar)
            #expect(await waitUntil { kept() == PaneFilters(isShown: true) }, "\(String(describing: kept()))")
            tab.content.toggleFilterValue(FilterValue.category(.pictures).id, in: .category)
            #expect(await waitUntil { kept()?.chosenIDs(.category) == [FilterValue.category(.pictures).id] })
            type("scr", tab.content)
            tab.perform(.togglePinFilter)
            #expect(await waitUntil { kept()?.names.map(\.text) == ["scr"] })
            tab.perform(.clearFilters)
            #expect(await waitUntil { kept() == PaneFilters(isShown: true) }, "\(String(describing: kept()))")
        }

        // Over search results the bar is hidden: Clear Filters clears the results' typed name only, and the folder's
        // choices wait for the folder.
        @Test func clearFiltersOverSearchResultsLeavesTheFoldersBar() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            tab.perform(.toggleFilterBar)
            tab.content.toggleFilterValue(FilterValue.category(.pictures).id, in: .category)
            let chosen = tab.content.paneFilters

            let engine = FakeSearchEngine()
            engine.finds = { _ in (["notes.md", "Screenshot 09.12.png"], false, false) }
            let pane = tab.activePane
            pane.search.session.engine = engine
            pane.search.session.submit("s")
            #expect(await waitUntil { pane.search.session.isSearchMode && tab.content.entries.count == 2 })
            #expect(!tab.canPerform(.clearFilters))
            type("no", tab.content)
            #expect(tab.canPerform(.clearFilters))
            tab.perform(.clearFilters)
            #expect(tab.content.filter.isEmpty)
            #expect(tab.content.paneFilters == chosen)
        }

        // Show Filters' key over search results (the item is dimmed there; a dimmed item's key still runs) leaves the
        // folder's bar as it was and the results' typed name with it.
        @Test func showFiltersOverSearchResultsChangesNothing() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            tab.perform(.toggleFilterBar)
            let shown = tab.content.paneFilters
            #expect(shown.isShown)

            let engine = FakeSearchEngine()
            engine.finds = { _ in (["notes.md", "Screenshot 09.12.png"], false, false) }
            let pane = tab.activePane
            pane.search.session.engine = engine
            pane.search.session.submit("s")
            #expect(await waitUntil { pane.search.session.isSearchMode && tab.content.entries.count == 2 })
            type("no", tab.content)
            #expect(!tab.canPerform(.toggleFilterBar))
            tab.content.toggleFilterBar()
            #expect(tab.content.paneFilters == shown)
            #expect(!tab.content.filter.isEmpty)
        }

        // A tab view keeps the bar whole: applied, it gives the pane its filters, or takes them off where it kept an
        // empty, hidden bar. Tab View Options starts from the pane's bar.
        @Test func aTabViewGivesThePaneItsBar() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tab = try await harness.open(try desk(harness))
            #expect(await waitUntil { tab.content.entries.count == 4 })
            var pictures = PaneFilters(isShown: true)
            pictures.toggle(FilterValue.category(.pictures).id, in: .category)
            tab.updatePreferences {
                $0.tabViews = [
                    TabView(id: "pictures", name: "Pictures", keeps: TabViewKeeps(pane: PaneKeeps(filters: pictures))),
                    TabView(id: "none", name: "None", keeps: TabViewKeeps(pane: PaneKeeps(filters: PaneFilters()))),
                ]
            }
            tab.applyTabView(id: "pictures")
            #expect(tab.content.paneFilters == pictures)
            #expect(await waitUntil { names(tab) == ["Screenshot 09.12.png", "Screenshot 10.02.png"] })
            #expect(tab.activePane.tabViewState.filters == pictures)

            tab.applyTabView(id: "none")
            #expect(tab.content.paneFilters == PaneFilters())
            #expect(await waitUntil { tab.content.entries.count == 4 })
            #expect(!tab.content.container.filterBar.isShowingFilter)
        }

        // Dropping `tagNames` on an ordinary relist after closing the Tags menu must still trigger the List view's
        // viewport metadata refresh when external disk changes occurred with unchanged entry fields (e.g. a colorless
        // Finder tag added or removed without changing `modifiedMs` or `sizeBytes`).
        @Test func droppingTagNamesOnExternalChangeStillRefreshesListViewportMetadata() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let notesPath = path + "/notes.md"
            try FinderTags.write([FinderTag(name: "Before", color: .none)], to: DiskPath(notesPath))

            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            var columns = tab.content.columnState
            if !columns.columns.contains(.tags) {
                columns.columns.append(.tags)
                tab.content.setColumns(columns)
            }
            harness.layout(tab)
            let notesEntry = try #require(tab.content.listed.first { $0.name == "notes.md" })
            #expect(await waitUntil { tab.content.tags(for: notesEntry)?.map(\.name) == ["Before"] })

            // Open Tags menu so `tagNames` populate on `listed`, then close it without selecting a filter.
            tab.perform(.toggleFilterBar)
            tab.content.tagsMenuOpening()
            #expect(await waitUntil { tab.content.listed.allSatisfy { $0.tagNames != nil } })
            tab.content.tagsMenuClosed()

            // Externally change only a colorless tag on `notes.md`, then deliver a relist where `tagNames` drops to
            // nil while every other DirectoryEntry field stays identical.
            try FinderTags.write([FinderTag(name: "After", color: .none)], to: DiskPath(notesPath))
            var refreshed = tab.content.listed
            for index in refreshed.indices { refreshed[index].tagNames = nil }
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: refreshed, selecting: nil, keepingScroll: true,
                changedPaths: [DiskPath(notesPath)])

            // Without scrolling or reloading, the stationary List viewport re-reads and shows the new colorless tag.
            let updatedEntry = try #require(tab.content.listed.first { $0.name == "notes.md" })
            #expect(await waitUntil { tab.content.tags(for: updatedEntry)?.map(\.name) == ["After"] })
        }

        // Duplicating a tab whose filter bar was opened temporarily by typing restores the temporary bar state so
        // opening the Tags menu still requests tag names (instead of hanging in "Reading tags…") and clearing the
        // typed query hides the bar again.
        @Test func duplicatedTabWithUnpinnedTypedFilterStillRequestsTagNamesAndHidesOnClear() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let notesPath = path + "/notes.md"
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(notesPath))

            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })
            #expect(!tab.content.filterBarShows)

            // Type a filter while the bar is hidden: bar opens temporarily (`keptFilters.isShown == false`).
            type("notes", tab.content)
            #expect(tab.content.filterBarShows)
            #expect(tab.content.paneFilters.isShown)
            #expect(!tab.content.keptFilters.isShown)

            let group = try #require(tab.group)
            group.duplicateTab(tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            let copy = try #require(group.tabs.first { $0 !== tab })
            copy.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { copy.activePane.firstReadFinished && copy.content.filter == "notes" })

            #expect(copy.content.filterBarShows)
            #expect(copy.content.paneFilters.isShown)
            #expect(!copy.content.keptFilters.isShown)

            // Opening the Tags menu in the duplicated tab demands and loads tag names instead of stalling unread.
            copy.content.tagsMenuOpening()
            #expect(copy.content.wantsTagNames)
            #expect(await waitUntil { !copy.content.tagsUnread })
            let tagRows = copy.content.filterMenuRows(.tags)
            #expect(tagRows.contains { $0.value == .tag("Red") && $0.count == 1 })
            copy.content.tagsMenuClosed()

            // Clearing the typed query still hides the temporary bar cleanly.
            copy.content.clearFilter()
            #expect(!copy.content.filterBarShows)
            #expect(!copy.content.paneFilters.isShown)
        }

        // When `showHidden` hid the bar's filters to show an item (e.g. paste/Reveal) while keeping a matching typed
        // query (`paneFilters.isShown == false`, `barOpenedByTyping == false`), duplicating the tab must NOT turn the
        // hidden filters back on or leave a hidden item selected — yet opening Tags from the visible bar still loads.
        @Test func duplicatedTabPreservesHiddenFiltersAfterShowHiddenAndKeepsItemVisible() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let path = try desk(harness)
            let shotPath = path + "/Screenshot 09.12.png"
            try FinderTags.write([FinderTag(name: "Red", color: .red)], to: DiskPath(shotPath))

            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 4 })

            // Enable `Tag = Red`, type "n" (matches `notes.md` by name, hidden by `Tag = Red`), then reveal `notes.md`.
            tab.perform(.toggleFilterBar)
            tab.content.tagsMenuOpening()
            #expect(await waitUntil { !tab.content.tagsUnread })
            tab.content.toggleFilterValue(FilterValue.tag("Red").id, in: .tags)
            tab.content.tagsMenuClosed()
            type("notes", tab.content)
            #expect(tab.content.entries.isEmpty)

            // Selecting `notes.md` triggers `showHidden`, hiding `Tag = Red` while keeping the typed query `"notes"`.
            let realNotes = try #require(tab.content.listed.first { $0.name == "notes.md" }?.path.string)
            tab.content.select(paths: [DiskPath(realNotes)])
            #expect(!tab.content.paneFilters.isShown)
            #expect(!tab.content.isFilterBarOpenedByTyping)
            #expect(tab.content.filter == "notes")
            #expect(tab.content.entries.map(\.name) == ["notes.md"])
            #expect(tab.content.selection.paths == [DiskPath(realNotes)])

            // Duplicate the tab: hidden `Tag = Red` MUST stay hidden so `notes.md` stays visible and selected!
            let group = try #require(tab.group)
            group.duplicateTab(tab)
            #expect(await waitUntil { group.tabs.count == 2 })
            let copy = try #require(group.tabs.first { $0 !== tab })
            copy.servicesOverride = tab.servicesOverride
            #expect(await waitUntil { copy.activePane.firstReadFinished && copy.content.filter == "notes" })

            #expect(!copy.content.paneFilters.isShown)
            #expect(copy.content.filterBarShows)
            #expect(copy.content.entries.map(\.name) == ["notes.md"])
            #expect(copy.content.selection.paths == [DiskPath(realNotes)])

            // Opening the Tags menu from the visible bar still requests and loads tag names.
            copy.content.tagsMenuOpening()
            #expect(copy.content.wantsTagNames)
            #expect(await waitUntil { !copy.content.tagsUnread })
            copy.content.tagsMenuClosed()
        }
    }
}
