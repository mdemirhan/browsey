// Dynamic Date filtering in ContentPaneController, FilterChoicesPopover, and ListFilterBarView:
// zero-I/O guarantees when slow fields are idle, on-demand loading & cancellation, rapid field/folder races,
// cross-folder Selected vs Not in This Folder sections, midnight/time-zone rollovers, Viewer reconciliation,
// and pane-scoped persistence across Duplicate Tab and Tab Views.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct DateFilterControllerTests {
        private func setModified(_ url: URL, year: Int, month: Int, day: Int, hour: Int = 12, minute: Int = 0) throws {
            var comps = DateComponents()
            comps.year = year
            comps.month = month
            comps.day = day
            comps.hour = hour
            comps.minute = minute
            let cal = DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
            let date = try #require(cal.date(from: comps))
            try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        }

        private func makeFolder(_ harness: ExplorerHarness, named name: String, files: [(String, Int, Int, Int, Int)])
            throws -> String
        {
            let dir = harness.folder.url.appendingPathComponent(name)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            for (fileName, y, m, d, h) in files {
                let url = dir.appendingPathComponent(fileName)
                if fileName.hasSuffix(".jpg") {
                    try TestPictures.writeJPEG(width: 20, height: 20, color: .blue, to: url)
                } else {
                    try Data("hello".utf8).write(to: url)
                }
                try setModified(url, year: y, month: m, day: d, hour: h)
            }
            return dir.path
        }

        private func msUTC(_ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12) -> Int64 {
            let cal = DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
            let date = cal.date(from: DateComponents(year: year, month: month, day: day, hour: hour))!
            return Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
        }

        // MARK: Dynamic span-aware Date buckets in real folders + cross-folder persistence

        @Test func singleYearFolderOffersMonthsAndSingleDayOffersHours() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!

            // Single-year folder (2016) with January and July -> offers Months.
            let year2016 = try makeFolder(
                harness, named: "Year2016",
                files: [
                    ("a.jpg", 2016, 1, 10, 9),
                    ("b.jpg", 2016, 1, 20, 14),
                    ("c.jpg", 2016, 7, 5, 11),
                ])
            let tab = try await harness.open(year2016)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }
            tab.perform(.toggleFilterBar)

            let monthRows = tab.content.filterMenuRows(.date)
            #expect(monthRows.map(\.value.id) == ["date:m-2016-07", "date:m-2016-01"])
            #expect(monthRows.map(\.count) == [1, 2])

            // Choose January 2016 -> filters to a.jpg, b.jpg.
            tab.content.toggleFilterValue("date:m-2016-01", in: .date)
            #expect(tab.content.entries.map(\.name).sorted() == ["a.jpg", "b.jpg"])

            // Navigate to a multi-year folder (2015, 2016, 2020) -> offered buckets are Years,
            // while January 2016 continues matching January 2016 files and shows under Selected!
            let multiYear = try makeFolder(
                harness, named: "MultiYear",
                files: [
                    ("old.jpg", 2015, 4, 1, 10),
                    ("jan16.jpg", 2016, 1, 15, 10),
                    ("aug16.jpg", 2016, 8, 15, 10),
                    ("recent.jpg", 2020, 3, 1, 10),
                ])
            await tab.activePane.navigate(to: multiYear, cause: .command)
            #expect(await waitUntil { DiskPath(tab.content.folderPath) == DiskPath(multiYear) })
            #expect(tab.content.entries.map(\.name) == ["jan16.jpg"])

            let multiRows = tab.content.filterMenuRows(.date)
            #expect(
                multiRows.filter { $0.section == .offered }.map(\.value.id) == [
                    "date:y-2020", "date:y-2016", "date:y-2015",
                ])
            let selectedJan = try #require(multiRows.first { $0.value.id == "date:m-2016-01" })
            #expect(selectedJan.section == .selected)
            #expect(selectedJan.count == 1)

            // Navigate to a single-day folder with multiple hours -> offers Hours.
            tab.content.clearFilters()
            let singleDay = try makeFolder(
                harness, named: "SingleDay",
                files: [
                    ("morning.jpg", 2016, 1, 10, 9),
                    ("afternoon.jpg", 2016, 1, 10, 14),
                ])
            await tab.activePane.navigate(to: singleDay, cause: .command)
            #expect(await waitUntil { DiskPath(tab.content.folderPath) == DiskPath(singleDay) })
            let hourRows = tab.content.filterMenuRows(.date)
            #expect(hourRows.map(\.value.id) == ["date:h-2016-01-10-14", "date:h-2016-01-10-09"])
            tab.content.toggleFilterValue("date:h-2016-01-10-14", in: .date)
            #expect(tab.content.entries.map(\.name) == ["afternoon.jpg"])
        }

        // MARK: Zero-I/O guarantees when slow date field is idle

        @Test func selectingDateTakenDoesZeroBackgroundWorkUnlessDemanded() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let folderA = try makeFolder(
                harness, named: "IdleA", files: [("a.jpg", 2020, 1, 1, 10), ("b.jpg", 2020, 2, 1, 10)])
            let folderB = try makeFolder(
                harness, named: "IdleB", files: [("c.jpg", 2021, 5, 1, 10), ("d.jpg", 2021, 6, 1, 10)])
            let tab = try await harness.open(folderA)

            var readCalls = 0
            tab.content.loaders.filterDates = { paths, _, _, _ in
                readCalls += 1
                return paths.map { _ in nil }
            }

            // Restoring a pane with hidden bar + Date Taken causes zero reads.
            tab.content.setPaneFilters(PaneFilters(isShown: false, dateField: .dateTaken))
            await settle()
            #expect(readCalls == 0)

            // Showing the bar with Date Taken selected and NO date chosen (popover closed) causes zero reads.
            tab.content.setFilterBarShown(true)
            await settle()
            #expect(readCalls == 0)

            // Navigating to another folder with Date Taken selected and popover closed causes zero reads.
            await tab.activePane.navigate(to: folderB, cause: .command)
            #expect(await waitUntil { DiskPath(tab.content.folderPath) == DiskPath(folderB) })
            await settle()
            #expect(readCalls == 0)

            // Querying another menu (Tags / Category / Rating) while Date Taken is selected causes zero date reads.
            _ = tab.content.filterMenuRows(.category)
            _ = tab.content.filterMenuRows(.rating)
            await settle()
            #expect(readCalls == 0)
        }

        // MARK: On-demand loading, cancellation, rapid switches, and status bar

        @Test func openingDatePopoverTriggersSlowReadAndClosingCancelsIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "LazyLoad",
                files: [("a.jpg", 2026, 12, 1, 10), ("b.jpg", 2026, 12, 2, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }
            tab.content.setPaneFilters(PaneFilters(isShown: true, dateField: .dateTaken))

            var activeCancel: ReadCancel?
            var resumeRead: (([Int64?]?) -> Void)?
            var readCount = 0
            tab.content.loaders.filterDates = { items, field, _, cancel in
                readCount += 1
                activeCancel = cancel
                #expect(field == .dateTaken)
                return await withCheckedContinuation { continuation in
                    resumeRead = { continuation.resume(returning: $0) }
                }
            }

            // Open Date popover -> starts read, datesUnread is true, rows empty while loading.
            tab.content.dateMenuOpening()
            #expect(await waitUntil { readCount == 1 && resumeRead != nil })
            #expect(tab.content.datesUnread)
            #expect(tab.content.filterMenuRows(.date).isEmpty)

            // Close Date popover before completion -> cancels ReadCancel immediately and discards late result.
            tab.content.dateMenuClosed()
            #expect(activeCancel?.isCancelled == true)
            resumeRead?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            await settle()
            #expect(tab.content.datesUnread)

            // Open again -> reads cleanly and populates 2016 months from Date Taken!
            resumeRead = nil
            tab.content.dateMenuOpening()
            #expect(await waitUntil { readCount == 2 && resumeRead != nil })
            resumeRead?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            #expect(await waitUntil { !tab.content.datesUnread })
            let rows = tab.content.filterMenuRows(.date)
            #expect(rows.map(\.value.id) == ["date:m-2016-07", "date:m-2016-01"])
            tab.content.dateMenuClosed()
        }

        @Test func activeSlowDateFilterDefersOnlyDateShowsStatusAndReconcilesSelection() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "Deferred",
                files: [("a.jpg", 2026, 12, 1, 10), ("b.jpg", 2026, 12, 2, 10), ("notes.txt", 2026, 12, 3, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var resumeRead: (([Int64?]?) -> Void)?
            tab.content.loaders.filterDates = { _, _, _, _ in
                await withCheckedContinuation { continuation in
                    resumeRead = { continuation.resume(returning: $0) }
                }
            }

            // Select b.jpg before applying Date Taken filter (plus Category = Pictures, which applies immediately!).
            let bPath = URL(fileURLWithPath: folder).appendingPathComponent("b.jpg").path
            tab.content.select(paths: [bPath])
            tab.content.setPaneFilters(
                PaneFilters(
                    isShown: true,
                    chosen: [.category: [FilterValue.category(.pictures).id], .date: ["date:m-2016-01"]],
                    dateField: .dateTaken))
            #expect(await waitUntil { resumeRead != nil })
            // Category already filtered out notes.txt while Date is deferred; status says "Reading dates…".
            #expect(tab.content.readingDates)
            #expect(tab.content.entries.map(\.name).sorted() == ["a.jpg", "b.jpg"])
            #expect(tab.content.contentShell.pathBarRow.statusLine.text.contains("Reading dates"))
            // Checked date row stays visible with unknown count while loading.
            let loadingRows = tab.content.filterMenuRows(.date)
            #expect(loadingRows.count == 1 && loadingRows[0].value.id == "date:m-2016-01" && !loadingRows[0].countKnown)

            // Finish Date Taken read: only a.jpg is Jan 2016 -> b.jpg leaves list AND selection reconciles off b.jpg!
            resumeRead?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.map(\.name) == ["a.jpg"] })
            #expect(!tab.content.selection.paths.contains(bPath))
            #expect(!tab.content.contentShell.pathBarRow.statusLine.text.contains("Reading dates"))
        }

        @Test func switchingFieldKeepsCheckedPeriodsAndUpdatesMissingTitle() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "SwitchField", files: [("a.jpg", 2016, 1, 10, 10), ("b.jpg", 2016, 7, 10, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }
            tab.content.loaders.filterDates = { items, field, _, _ in
                if field == .lastOpened { return items.map { _ in nil } }
                return items.map { _ in self.msUTC(2016, 1, 15) }
            }

            tab.perform(.toggleFilterBar)
            tab.content.toggleFilterValue(DateFilterPeriod.none.id, in: .date)
            #expect(tab.content.entries.isEmpty)

            // Switch field to Last Opened (all items never opened) -> checked "No Date" stays checked, updates to
            // "Never Opened", and now matches both files!
            tab.content.setFilterDateField(.lastOpened)
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.count == 2 })
            #expect(tab.content.paneFilters.chosenIDs(.date) == [DateFilterPeriod.none.id])
            let rows = tab.content.filterMenuRows(.date)
            #expect(rows.first?.value.title == "Never Opened")
            #expect(rows.first?.isChosen == true)
        }

        @Test func rapidFieldSwitchAndNavigationDiscardStaleCompletions() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folderA = try makeFolder(harness, named: "RaceA", files: [("a.jpg", 2026, 12, 1, 10)])
            let folderB = try makeFolder(harness, named: "RaceB", files: [("b.jpg", 2026, 12, 1, 10)])
            let tab = try await harness.open(folderA)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var pending: [(field: DateFilterField, cancel: ReadCancel, resume: ([Int64?]?) -> Void)] = []
            tab.content.loaders.filterDates = { _, field, _, cancel in
                await withCheckedContinuation { continuation in
                    pending.append((field, cancel, { continuation.resume(returning: $0) }))
                }
            }

            tab.content.setPaneFilters(PaneFilters(isShown: true, dateField: .dateTaken))
            tab.content.dateMenuOpening()
            #expect(await waitUntil { pending.count == 1 })

            // Switch Taken -> Last Opened -> Taken before first finishes.
            tab.content.setFilterDateField(.lastOpened)
            #expect(await waitUntil { pending.count == 2 })
            #expect(pending[0].cancel.isCancelled)
            tab.content.setFilterDateField(.dateTaken)
            #expect(await waitUntil { pending.count == 3 })
            #expect(pending[1].cancel.isCancelled)

            // Resolving stale reads #0 and #1 does not populate dates; only #2 does.
            pending[0].resume([msUTC(2015, 1, 1)])
            pending[1].resume([msUTC(2016, 1, 1)])
            await settle()
            #expect(tab.content.datesUnread)

            pending[2].resume([msUTC(2019, 5, 10)])
            #expect(await waitUntil { !tab.content.datesUnread })
            #expect(tab.content.filterMenuRows(.date).map(\.value.id) == ["date:d-2019-05-10"])

            // Navigate A -> B -> A: in-flight read from B cannot poison A.
            tab.content.toggleFilterValue("date:d-2019-05-10", in: .date)
            await tab.activePane.navigate(to: folderB, cause: .command)
            #expect(await waitUntil { DiskPath(tab.content.folderPath) == DiskPath(folderB) && pending.count == 4 })
            await tab.activePane.navigate(to: folderA, cause: .command)
            #expect(await waitUntil { DiskPath(tab.content.folderPath) == DiskPath(folderA) && pending.count == 5 })
            #expect(pending[3].cancel.isCancelled)
            pending[3].resume([msUTC(2018, 1, 1)])
            pending[4].resume([msUTC(2019, 5, 10)])
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.map(\.name) == ["a.jpg"] })
        }

        // MARK: Popover UI, date field picker, loading + checked rows, Selected/Missing headings, and keyboard focus

        @Test func datePopoverShowsFieldPickerLoadingWithCheckedRowsAndSections() throws {
            var currentField: DateFilterField = .dateTaken
            var loading = true
            var rows: [FilterMenuRow] = [
                FilterMenuRow(
                    value: FilterValue(id: "date:m-2016-01", title: "January 2016", rank: []), count: 0,
                    isChosen: true, section: .offered, countKnown: false)
            ]
            let popover = FilterChoicesPopover(
                group: .date, rows: { rows }, isLoading: { loading }, onToggle: { _ in }, onClearGroup: {},
                dateField: { currentField }, onChooseDateField: { currentField = $0 })
            popover.refresh(keeping: nil)

            // Picker has all 5 fields in Browsey's field order and selects Date Taken.
            #expect(!popover.view.dateFieldPicker.isHidden)
            #expect(
                popover.view.dateFieldPicker.itemTitles == [
                    "Date Modified", "Date Created", "Date Last Opened", "Date Added", "Date Taken",
                ])
            #expect(popover.view.dateFieldPicker.titleOfSelectedItem == "Date Taken")
            // While loading with a checked row, loadingLabel is visible alongside the row and Clear is enabled!
            #expect(!popover.view.loadingLabel.isHidden)
            #expect(popover.view.loadingLabel.stringValue == "Reading dates\u{2026}")
            #expect(popover.view.clear.isEnabled)
            #expect(popover.view.items.count == 1)

            // Finish loading with offered, selected, and missing sections: arrows skip both headings.
            loading = false
            rows = [
                FilterMenuRow(
                    value: FilterValue(id: "date:y-2020", title: "2020", rank: [0, -2020]), count: 5, isChosen: false,
                    section: .offered),
                FilterMenuRow(
                    value: FilterValue(id: "date:m-2016-01", title: "January 2016", rank: []), count: 2, isChosen: true,
                    section: .selected),
                FilterMenuRow(
                    value: FilterValue(id: "date:m-2012-03", title: "March 2012", rank: []), count: 0, isChosen: true,
                    section: .missing),
            ]
            popover.refresh(keeping: nil)
            #expect(popover.view.loadingLabel.isHidden)
            #expect(popover.view.items.count == 5)  // 1 offered + heading + 1 selected + heading + 1 missing
            let down = #selector(NSResponder.moveDown(_:))
            popover.view.doCommand(by: down)
            #expect(popover.view.highlighted?.value.id == "date:y-2020")
            popover.view.doCommand(by: down)
            #expect(popover.view.highlighted?.value.id == "date:m-2016-01")
            popover.view.doCommand(by: down)
            #expect(popover.view.highlighted?.value.id == "date:m-2012-03")

            // Switching field clears any typed search text.
            popover.view.filter.stringValue = "2016"
            popover.chooseDateField(.created)
            #expect(currentField == .created)
            #expect(popover.view.filter.stringValue.isEmpty)
        }

        // MARK: Midnight & time zone rollover without Group By + pane persistence

        @Test func midnightAndTimeZoneRolloverRefreshDateFilterWithoutGroupBy() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            var tz = TimeZone(secondsFromGMT: 0)!
            var clock = Date(timeIntervalSince1970: Double(msUTC(2026, 12, 12, 12)) / 1000.0)
            let folder = try makeFolder(
                harness, named: "Rollover",
                files: [("a.jpg", 2026, 12, 12, 23), ("b.jpg", 2026, 12, 11, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { clock }
            tab.perform(.toggleFilterBar)
            tab.content.toggleFilterValue("date:d-2026-12-12", in: .date)
            #expect(tab.content.entries.map(\.name) == ["a.jpg"])
            #expect(tab.content.filterMenuRows(.date).first?.value.title == "Today · Dec 12")

            // Midnight passes -> Today · Dec 12 becomes Yesterday · Dec 12 even with Group By off.
            clock = Date(timeIntervalSince1970: Double(msUTC(2026, 12, 13, 1)) / 1000.0)
            tab.content.dayChanged()
            #expect(tab.content.filterMenuRows(.date).first?.value.title == "Yesterday · Dec 12")

            // Time zone shifts to UTC+2 -> 23:00 UTC on Dec 12 becomes 01:00 on Dec 13, so d-2026-12-12 no longer matches a.jpg!
            tz = TimeZone(secondsFromGMT: 2 * 3600)!
            tab.content.timeZoneChanged()
            #expect(tab.content.entries.isEmpty)
        }

        @Test func paneScopedDateFieldSurvivesDuplicateTabAndQuitAndIsTakenByANewTab() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let folder = try makeFolder(harness, named: "DupPane", files: [("a.jpg", 2020, 1, 1, 10)])
            let tab = try await harness.open(folder)
            tab.content.setFilterDateField(.dateTaken)
            #expect(tab.content.keptFilters.dateField == .dateTaken)

            // Duplicate Tab carries the pane's dateField; a new tab takes it too, with nothing chosen and the bar hidden.
            #expect(tab.activePane.liveView?.paneFilters?.dateField == .dateTaken)
            let snapshot = tab.snapshot
            #expect(ExplorerTabs.newTab(from: snapshot).view?.paneFilters == PaneFilters(dateField: .dateTaken))

            // Saved at quit and relaunched, the pane keeps Date Taken even with the bar hidden.
            let saved = tab.openTab
            #expect(saved.filters == PaneFilters(isShown: false, dateField: .dateTaken))
            let home = FileManager.default.homeDirectoryForCurrentUser.path
            let relaunched = MainWindowController(tab: StartupTabs.startupTab(saved, homePath: home), frame: nil)
            #expect(relaunched.panes[0].content.paneFilters == PaneFilters(isShown: false, dateField: .dateTaken))
        }

        // MARK: Review-hardening regressions (B1, S1, S2, S3, S5, S7, S8, C1, C3, Viewer)

        @Test func applyingFiltersToPopulatedPaneAndResolvingDeferredDateDropHiddenSelection() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "HiddenSelection",
                files: [("jan.jpg", 2016, 1, 10, 10), ("jul.jpg", 2016, 7, 10, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            // B1 part 1: Applying a Tab View (setPaneFilters) to a populated pane drops a newly hidden selection.
            let julPath = URL(fileURLWithPath: folder).appendingPathComponent("jul.jpg").path
            tab.content.select(paths: [julPath])
            #expect(tab.content.selection.paths == [julPath])
            tab.content.setPaneFilters(PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]]))
            #expect(tab.content.entries.map(\.name) == ["jan.jpg"])
            #expect(!tab.content.selection.paths.contains(julPath))

            // B1 part 2: Deferred Date Taken filter resolved by a replacement listing carrying dateTakenMs drops newly
            // hidden selections while respecting dateTakenTimeZoneID provenance (C1).
            tab.content.clearFilters()
            tab.content.select(paths: [julPath])
            var held: [CheckedContinuation<[Int64?]?, Never>] = []
            defer { for cont in held { cont.resume(returning: nil) } }
            tab.content.loaders.filterDates = { _, _, _, _ in
                await withCheckedContinuation { held.append($0) }
            }
            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]], dateField: .dateTaken))
            #expect(tab.content.readingDates)
            #expect(tab.content.selection.paths == [julPath])

            var withTaken = tab.content.listedWhole
            for index in withTaken.indices {
                withTaken[index].dateTakenMs =
                    withTaken[index].name == "jan.jpg" ? msUTC(2016, 1, 10) : msUTC(2016, 7, 10)
            }
            // Mismatched provenance timezone does NOT reuse entry.dateTakenMs.
            tab.content.show(
                folder: tab.content.folderPath, entries: withTaken, selecting: nil, keepingScroll: true,
                changedPaths: [], reads: ListingReads(dateTakenTimeZoneID: "Asia/Tokyo"))
            #expect(tab.content.readingDates)

            // Matching provenance timezone resolves immediately and drops jul.jpg from selection.
            tab.content.show(
                folder: tab.content.folderPath, entries: withTaken, selecting: nil, keepingScroll: true,
                changedPaths: [], reads: ListingReads(dateTakenTimeZoneID: tz.identifier))
            #expect(!tab.content.readingDates)
            #expect(tab.content.entries.map(\.name) == ["jan.jpg"])
            #expect(!tab.content.selection.paths.contains(julPath))
        }

        @Test func manualRefreshReReadsSlowDatesAndFreshListingValuesWin() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(harness, named: "RefreshSlow", files: [("a.jpg", 2020, 1, 1, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var loaderCalls = 0
            let responses = [msUTC(2018, 5, 10), msUTC(2019, 6, 15)]
            tab.content.loaders.filterDates = { _, _, _, _ in
                let response = responses[min(loaderCalls, responses.count - 1)]
                loaderCalls += 1
                return [response]
            }

            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:y-2019"]], dateField: .lastOpened))
            #expect(await waitUntil { loaderCalls == 1 && !tab.content.readingDates })
            #expect(tab.content.entries.isEmpty)

            // S1: Explicit Refresh invalidates cached Last Opened even if the listing entries look unchanged.
            tab.content.invalidateSlowFilterDatesForRefresh()
            tab.content.show(
                folder: tab.content.folderPath, entries: tab.content.listedWhole, selecting: nil, keepingScroll: true,
                changedPaths: [])
            #expect(await waitUntil { loaderCalls == 2 && tab.content.entries.map(\.name) == ["a.jpg"] })
        }

        @Test func symlinksResolveModifiedAndCreatedDatesWithoutReadingRegularFolders() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!

            // Regular folder with no symlinks triggers zero background filterDates calls for Modified or Created.
            let regular = try makeFolder(harness, named: "NoLinks", files: [("a.jpg", 2016, 1, 10, 10)])
            let tab = try await harness.open(regular)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var reads: [(DateFilterField, Int)] = []
            tab.content.loaders.filterDates = { items, field, _, _ in
                reads.append((field, items.count))
                return items.map { _ in self.msUTC(2016, 1, 10) }
            }
            tab.perform(.toggleFilterBar)
            tab.content.dateMenuOpening()
            _ = tab.content.filterMenuRows(.date)
            tab.content.setFilterDateField(.created)
            _ = tab.content.filterMenuRows(.date)
            await settle()
            #expect(reads.isEmpty)

            // Folder containing a real symlink (whose listing leaves modifiedMs/createdMs nil): resolves via filterDates.
            let linkURL = URL(fileURLWithPath: regular).appendingPathComponent("link.jpg")
            let targetURL = URL(fileURLWithPath: regular).appendingPathComponent("a.jpg")
            try FileManager.default.createSymbolicLink(atPath: linkURL.path, withDestinationPath: targetURL.path)
            tab.refresh()
            #expect(await waitUntil { tab.content.listed.count == 2 && reads.count == 1 && !tab.content.datesUnread })
            #expect(reads[0].0 == .created && reads[0].1 == 1)
            let rows = tab.content.filterMenuRows(.date)
            #expect(!rows.contains { $0.value.id == DateFilterPeriod.none.id })
        }

        @Test func unknownSavedDateFieldShowsUnavailableAndChoosingModifiedClearsIt() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let folder = try makeFolder(harness, named: "UnknownField", files: [("a.jpg", 2016, 1, 10, 10)])
            let tab = try await harness.open(folder)

            let futureJSON = #"{"isShown":true,"chosen":{"date":["date:y-2016"]},"dateField":"futureField"}"#
            let future = try JSONDecoder().decode(PaneFilters.self, from: Data(futureJSON.utf8))
            tab.content.setPaneFilters(future)
            #expect(tab.content.paneFilters.unknownDateField == "futureField")

            // While suspended, only saved choices appear (with countKnown == false), no bogus .modified rows.
            let suspendedRows = tab.content.filterMenuRows(.date)
            #expect(
                suspendedRows.count == 1 && suspendedRows[0].value.id == "date:y-2016" && !suspendedRows[0].countKnown)

            // Popover picker shows a disabled "Unavailable" item when dateField returns nil, and choosing Date Modified
            // forwards to the controller to clear unknownDateField.
            let popover = FilterChoicesPopover(
                group: .date,
                rows: { tab.content.filterMenuRows(.date) },
                isLoading: { false },
                onToggle: { _ in },
                onClearGroup: {},
                dateField: {
                    tab.content.paneFilters.unknownDateField == nil ? tab.content.paneFilters.dateField : nil
                },
                onChooseDateField: { tab.content.setFilterDateField($0) })
            popover.refresh(keeping: nil)
            #expect(popover.view.dateFieldPicker.titleOfSelectedItem == "Unavailable")
            #expect(popover.view.dateFieldPicker.selectedItem?.isEnabled == false)

            popover.chooseDateField(.modified)
            #expect(tab.content.paneFilters.unknownDateField == nil)
            #expect(tab.content.paneFilters.dateField == .modified)
            #expect(popover.view.dateFieldPicker.titleOfSelectedItem == "Date Modified")
            #expect(popover.view.dateFieldPicker.numberOfItems == DateFilterField.allCases.count)
        }

        @Test func releasingControllerCancelsInFlightSlowDateReadWithoutRetainCycle() async throws {
            let tz = TimeZone(secondsFromGMT: 0)!
            var observedCancel: ReadCancel?
            var resume: (([Int64?]?) -> Void)?
            weak var weakController: ContentPaneController?

            let entryJSON =
                #"{"path":"/tmp/retain-test/a.jpg","name":"a.jpg","fileExtension":"jpg","kind":"file","isHidden":false,"isSymlink":false}"#
            let photo = try JSONDecoder().decode(DirectoryEntry.self, from: Data(entryJSON.utf8))
            do {
                let sizes = WindowFolderSizes(backend: FakeJobs(), owner: 1)
                let controller = ContentPaneController(mode: .details, folderSizes: sizes, loaders: .placeholder)
                weakController = controller
                controller.currentTimeZone = { tz }
                controller.loaders.filterDates = { _, _, _, cancel in
                    observedCancel = cancel
                    return await withCheckedContinuation { continuation in
                        resume = { continuation.resume(returning: $0) }
                    }
                }
                controller.show(
                    folder: "/tmp/retain-test", entries: [photo], selecting: nil, keepingScroll: false,
                    changedPaths: [])
                controller.setPaneFilters(
                    PaneFilters(isShown: true, chosen: [.date: ["date:y-2016"]], dateField: .dateTaken))
                #expect(await waitUntil { observedCancel != nil && resume != nil })
            }

            // Leaving scope must deallocate the controller immediately and cancel the in-flight ReadCancel.
            #expect(weakController == nil)
            #expect(observedCancel?.isCancelled == true)
            resume?(nil)
        }

        @Test func unchangedSameFolderRefreshReusesInFlightSlowDateRead() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(harness, named: "ReuseInFlight", files: [("a.jpg", 2026, 12, 1, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var started = 0
            var activeCancel: ReadCancel?
            var resume: (([Int64?]?) -> Void)?
            tab.content.loaders.filterDates = { _, _, _, cancel in
                started += 1
                activeCancel = cancel
                return await withCheckedContinuation { continuation in
                    resume = { continuation.resume(returning: $0) }
                }
            }

            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:y-2016"]], dateField: .dateTaken))
            #expect(await waitUntil { started == 1 && resume != nil })

            // Deliver an identical same-folder snapshot (quiet poll): in-flight read must NOT restart or cancel.
            tab.content.show(
                folder: tab.content.folderPath, entries: tab.content.listedWhole, selecting: nil, keepingScroll: true,
                changedPaths: [])
            await settle()
            #expect(started == 1)
            #expect(activeCancel?.isCancelled == false)

            // Delivering the original completion succeeds and applies the filter.
            resume?([msUTC(2016, 1, 10)])
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.map(\.name) == ["a.jpg"] })
        }

        @Test func filtersHideAndRevealAgreeWithDeferredDateFilter() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "DeferredAgree",
                files: [("alpha.jpg", 2026, 12, 1, 10), ("beta.jpg", 2026, 12, 2, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var resume: (([Int64?]?) -> Void)?
            tab.content.loaders.filterDates = { _, _, _, _ in
                await withCheckedContinuation { continuation in
                    resume = { continuation.resume(returning: $0) }
                }
            }

            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:y-2016"]], dateField: .dateTaken))
            #expect(await waitUntil { resume != nil })
            #expect(tab.content.datesUnread)

            // S8: While Date is deferred, filtersHide must NOT falsely say alpha.jpg is hidden by the unread Date filter.
            let alphaPath = URL(fileURLWithPath: folder).appendingPathComponent("alpha.jpg").path
            let betaPath = URL(fileURLWithPath: folder).appendingPathComponent("beta.jpg").path
            #expect(!tab.content.filtersHide(alphaPath, withTags: ["Green"]))

            // Typing a name hides beta.jpg; revealing beta.jpg clears ONLY the typed name and leaves the filter bar shown!
            tab.content.setFilter("alpha")
            #expect(tab.content.entries.map(\.name) == ["alpha.jpg"])
            tab.content.select(paths: [betaPath], revealing: true)
            #expect(tab.content.filter.isEmpty)
            #expect(tab.content.paneFilters.isShown)
            resume?([msUTC(2016, 1, 10), msUTC(2016, 1, 10)])
        }

        @Test func viewerModeReconcilesWhenSlowDateFilterCompletesAndErrorClosesPopover() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            let folder = try makeFolder(
                harness, named: "ViewerSlowDate",
                files: [("jan.jpg", 2026, 12, 1, 10), ("jul.jpg", 2026, 12, 2, 10)])
            let tab = try await harness.open(folder)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }

            var resume: (([Int64?]?) -> Void)?
            tab.content.loaders.filterDates = { _, _, _, _ in
                await withCheckedContinuation { continuation in
                    resume = { continuation.resume(returning: $0) }
                }
            }

            let julPath = URL(fileURLWithPath: folder).appendingPathComponent("jul.jpg").path
            let janPath = URL(fileURLWithPath: folder).appendingPathComponent("jan.jpg").path
            tab.content.select(paths: [julPath])
            tab.perform(.viewAsViewer)
            #expect(tab.content.mode == .viewer)

            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]], dateField: .dateTaken))
            #expect(await waitUntil { resume != nil })
            resume?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.map(\.name) == ["jan.jpg"] })
            #expect(tab.content.selection.leadPath == janPath)

            // C3: Failed folder refresh clears Date menu demand without leaving stale reading state.
            tab.content.showError(
                folder: tab.content.folderPath,
                error: FolderReadError(message: "Operation not permitted", errnum: EPERM))
            #expect(!tab.content.readingDates)
            #expect(tab.content.entries.isEmpty)
        }
    }
}
