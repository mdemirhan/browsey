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

        // MARK: The menu's levels and tree in real folders, and choices carried across folders

        // A folder whose dates fall in two months of more than 14 days offers months, each opening to its days; a
        // month chosen there is inside its year in a folder of years, and under Selected in a folder of days.
        @Test func monthsYearsAndDaysInRealFoldersCarryChoicesAcross() async throws {
            let harness = try ExplorerHarness.windowless()
            defer { Task { await harness.close() } }
            let tz = TimeZone(secondsFromGMT: 0)!
            var files: [(String, Int, Int, Int, Int)] = (1...10).map { ("jan\($0).jpg", 2016, 1, $0, 9) }
            files += (1...6).map { ("jul\($0).jpg", 2016, 7, $0, 11) }
            let months = try makeFolder(harness, named: "Months2016", files: files)
            let tab = try await harness.open(months)
            tab.content.currentTimeZone = { tz }
            tab.content.now = { Date(timeIntervalSince1970: Double(self.msUTC(2026, 12, 12)) / 1000.0) }
            tab.perform(.toggleFilterBar)

            let rows = tab.content.filterMenuRows(.date)
            #expect(rows.filter { $0.depth == 0 }.map(\.value.id) == ["date:m-2016-07", "date:m-2016-01"])
            #expect(rows.filter { $0.depth == 0 }.map(\.value.title) == ["July 2016", "January 2016"])
            #expect(rows.filter { $0.parentID == "date:m-2016-01" }.count == 10)
            #expect(rows.first { $0.value.id == "date:m-2016-01" }?.count == 10)

            // Choose January 2016, then take its 3rd out: "January 2016 except Sun, Jan 3".
            #expect(tab.content.toggleFilterValue("date:m-2016-01", in: .date))
            #expect(Set(tab.content.entries.map(\.name)) == Set((1...10).map { "jan\($0).jpg" }))
            #expect(tab.content.toggleFilterValue("date:d-2016-01-03", in: .date))
            #expect(tab.content.entries.count == 9 && !tab.content.entries.contains { $0.name == "jan3.jpg" })
            #expect(tab.content.paneFilters.chosenIDs(.date) == ["date:m-2016-01", "date:not-d-2016-01-03"])
            let january = tab.content.filterMenuRows(.date).first { $0.value.id == "date:m-2016-01" }
            #expect(january?.isMixed == true && january?.isChosen == false)

            // A folder of years: January 2016 is inside 2016, which shows it mixed; nothing under Selected.
            var yearFiles: [(String, Int, Int, Int, Int)] = (0..<19).map {
                ("m\($0).jpg", 2015 + $0 / 12, 1 + $0 % 12, 5, 10)
            }
            yearFiles.append(("jan3.jpg", 2016, 1, 3, 10))
            let years = try makeFolder(harness, named: "Years", files: yearFiles)
            await tab.activePane.navigate(to: DiskPath(years), cause: .command)
            #expect(await waitUntil { tab.content.folderPath == DiskPath(years) })
            #expect(tab.content.entries.map(\.name) == ["m12.jpg"])
            let yearRows = tab.content.filterMenuRows(.date)
            #expect(yearRows.filter { $0.depth == 0 }.map(\.value.id) == ["date:y-2016", "date:y-2015"])
            #expect(yearRows.first { $0.value.id == "date:y-2016" }?.isMixed == true)
            #expect(!yearRows.contains { $0.section == .selected })

            // A folder of two days in January 2016: the month is coarser than its rows, so it shows under Selected.
            let days = try makeFolder(
                harness, named: "Days", files: [("a.jpg", 2016, 1, 3, 9), ("b.jpg", 2016, 1, 4, 14)])
            await tab.activePane.navigate(to: DiskPath(days), cause: .command)
            #expect(await waitUntil { tab.content.folderPath == DiskPath(days) })
            #expect(tab.content.entries.map(\.name) == ["b.jpg"])
            let dayRows = tab.content.filterMenuRows(.date)
            let selected = dayRows.filter { $0.section == .selected }
            #expect(selected.map(\.value.title) == ["January 2016"] && selected[0].isMixed)
            #expect(dayRows.filter { $0.section == .offered }.map(\.isChosen) == [true, false])
            #expect(
                tab.content.paneFilters.dateTitles(now: tab.content.now(), calendar: DateFilter.calendar(timeZone: tz))
                    == ["January 2016 except Sun, Jan 3"])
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
            await tab.activePane.navigate(to: DiskPath(folderB), cause: .command)
            #expect(await waitUntil { tab.content.folderPath == DiskPath(folderB) })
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

            // Open again -> reads cleanly and offers the two days of 2016 from Date Taken.
            resumeRead = nil
            tab.content.dateMenuOpening()
            #expect(await waitUntil { readCount == 2 && resumeRead != nil })
            resumeRead?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            #expect(await waitUntil { !tab.content.datesUnread })
            let rows = tab.content.filterMenuRows(.date)
            #expect(rows.map(\.value.id) == ["date:d-2016-07-10", "date:d-2016-01-10"])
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
            tab.content.select(paths: [DiskPath(bPath)])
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
            #expect(!tab.content.selection.paths.contains(DiskPath(bPath)))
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
            tab.content.toggleFilterValue(DateChoice.missing.id, in: .date)
            #expect(tab.content.entries.isEmpty)

            // Switch field to Last Opened (all items never opened) -> checked "No Date" stays checked, updates to
            // "Never Opened", and now matches both files!
            tab.content.setFilterDateField(.lastOpened)
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.count == 2 })
            #expect(tab.content.paneFilters.chosenIDs(.date) == [DateChoice.missing.id])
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
            try #require(await waitUntil { pending.count == 2 })
            #expect(pending[0].cancel.isCancelled)
            tab.content.setFilterDateField(.dateTaken)
            try #require(await waitUntil { pending.count == 3 })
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
            await tab.activePane.navigate(to: DiskPath(folderB), cause: .command)
            #expect(await waitUntil { tab.content.folderPath == DiskPath(folderB) && pending.count == 4 })
            await tab.activePane.navigate(to: DiskPath(folderA), cause: .command)
            try #require(await waitUntil { tab.content.folderPath == DiskPath(folderA) && pending.count == 5 })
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
                group: .date, rows: { rows }, isLoading: { loading }, onToggle: { _ in true }, onClearGroup: {},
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

        // The Date menu's tree in the popover: rows under a closed row are hidden; the triangle and → open a row, ←
        // closes it or goes to its parent, → on an open row goes into it; a row partly chosen is open when the menu
        // opens, so a choice inside is in sight; a line sets the Recent spans apart; a name typed looks through the top
        // rows alone; a choice refused says why.
        @Test func thePopoversTreeOpensClosesAndShowsWhatIsPartlyChosen() throws {
            let utc = DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 0)!)
            let now = Date(timeIntervalSince1970: Double(msUTC(2026, 12, 12)) / 1000.0)
            var times =
                [msUTC(2026, 12, 12, 9)] + (1...6).map { msUTC(2025, 3, $0) } + (1...6).map { msUTC(2025, 7, $0) }
            times += (0..<20).map { msUTC(2018 + $0 / 12, 1 + $0 % 12, 1) }
            let facts = times.map {
                FilterFacts(
                    name: "x", isFolder: false, tags: [], category: .category(.pictures), dateMs: $0, usesDateMs: true,
                    fileExtension: .fileExtension("jpg"))
            }
            var filters = PaneFilters(isShown: true, chosen: [.date: ["date:m-2025-07"]])
            var refused = false
            let popover = FilterChoicesPopover(
                group: .date,
                rows: {
                    filters.menu(.date, items: facts, now: now, calendar: utc, locale: Locale(identifier: "en_US"))
                },
                onToggle: { id in
                    if refused { return false }
                    filters.toggle(id, in: .date)
                    return true
                }, onClearGroup: {}, dateField: { .modified }, onChooseDateField: { _ in })
            popover.refresh(keeping: nil)
            func titles() -> [String] { popover.view.items.compactMap { $0.row?.value.title } }
            // 2025, partly chosen, is open; its months show; 2018's don't.
            #expect(titles().prefix(5) == ["Today", "2026", "2025", "July", "March"])
            #expect(!titles().contains("January 2018") && !titles().contains("Sun, Jul 6"))
            #expect(popover.view.items.first { $0.row?.value.title == "2025" }?.row?.isMixed == true)
            // The line between the Recent spans and the calendar.
            #expect(popover.view.items.first { $0.row?.value.title == "2026" }?.row?.separatedAbove == true)

            // → on the highlighted July opens it; → again goes into its first day; ← goes back up to July, ← closes it.
            let index = try #require(popover.view.items.firstIndex { $0.row?.value.title == "July" })
            popover.view.select(index)
            #expect(popover.view.command(#selector(NSResponder.moveRight(_:))))
            #expect(titles().contains("Sun, Jul 6"))
            #expect(popover.view.command(#selector(NSResponder.moveRight(_:))))
            #expect(popover.view.highlighted?.value.title == "Sun, Jul 6")
            #expect(popover.view.command(#selector(NSResponder.moveLeft(_:))))
            #expect(popover.view.highlighted?.value.title == "July")
            #expect(popover.view.command(#selector(NSResponder.moveLeft(_:))))
            #expect(!titles().contains("Sun, Jul 6"))
            // The chevron does as → and ←; what is chosen doesn't change.
            popover.setExpanded("date:y-2019", true)
            #expect(titles().contains("August"))
            popover.setExpanded("date:y-2019", false)
            #expect(!titles().contains("August"))
            #expect(filters.chosenIDs(.date) == ["date:m-2025-07"])

            // A name typed looks through the top rows alone, flat.
            popover.view.filter.stringValue = "20"
            popover.filterChanged()
            #expect(titles() == ["2026", "2025", "2019", "2018"])
            #expect(!popover.view.disclosures)
            popover.view.filter.stringValue = ""
            popover.filterChanged()

            // With nothing highlighted, ← and → in a short list are taken quietly.
            popover.view.table.deselectAll(nil)
            if !popover.view.hasFilter { #expect(popover.view.command(#selector(NSResponder.moveRight(_:)))) }

            // A choice refused, the menu full, says why where the keys' hint is.
            refused = true
            let today = try #require(popover.view.items.first { $0.row?.value.title == "Today" }?.row)
            popover.choose(today)
            #expect(filters.chosenIDs(.date) == ["date:m-2025-07"])
        }

        // Clear follows what is chosen, though no row shows a mark: an exception that leaves nothing in here.
        @Test func clearFollowsWhatIsChosenThoughNoRowShowsIt() {
            let rows = [
                FilterMenuRow(
                    value: FilterValue(id: "date:d-2022-06-10", title: "Fri, Jun 10", rank: []), count: 1,
                    isChosen: false, section: .offered)
            ]
            let popover = FilterChoicesPopover(
                group: .date, rows: { rows }, hasChoices: { true }, onToggle: { _ in true }, onClearGroup: {},
                dateField: { .modified }, onChooseDateField: { _ in })
            popover.refresh(keeping: nil)
            #expect(popover.view.clear.isEnabled)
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
            func titles() -> [String] { tab.content.filterMenuRows(.date).map(\.value.title) }
            #expect(titles() == ["Today", "Yesterday", "Sat, Dec 12", "Fri, Dec 11"])

            // Midnight passes -> the Recent spans move on a day even with Group By off; the days stay themselves.
            clock = Date(timeIntervalSince1970: Double(msUTC(2026, 12, 13, 1)) / 1000.0)
            tab.content.dayChanged()
            #expect(titles() == ["Yesterday", "Previous 7 Days", "Sat, Dec 12", "Fri, Dec 11"])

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
            let relaunched = MainWindowController(
                tab: StartupTabs.startupTab(saved, homePath: DiskPath(home)), frame: nil)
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

            // Applying a Tab View (setPaneFilters) to a populated pane drops a newly hidden selection.
            let julPath = URL(fileURLWithPath: folder).appendingPathComponent("jul.jpg").path
            tab.content.select(paths: [DiskPath(julPath)])
            #expect(tab.content.selection.paths == [DiskPath(julPath)])
            tab.content.setPaneFilters(PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]]))
            #expect(tab.content.entries.map(\.name) == ["jan.jpg"])
            #expect(!tab.content.selection.paths.contains(DiskPath(julPath)))

            // Deferred Date Taken filter resolved by a replacement listing carrying dateTakenMs drops newly
            // hidden selections while respecting dateTakenTimeZoneID provenance.
            tab.content.clearFilters()
            tab.content.select(paths: [DiskPath(julPath)])
            var held: [CheckedContinuation<[Int64?]?, Never>] = []
            defer { for cont in held { cont.resume(returning: nil) } }
            tab.content.loaders.filterDates = { _, _, _, _ in
                await withCheckedContinuation { held.append($0) }
            }
            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]], dateField: .dateTaken))
            #expect(tab.content.readingDates)
            #expect(tab.content.selection.paths == [DiskPath(julPath)])

            var withTaken = tab.content.listedWhole
            for index in withTaken.indices {
                withTaken[index].dateTakenMs =
                    withTaken[index].name == "jan.jpg" ? msUTC(2016, 1, 10) : msUTC(2016, 7, 10)
            }
            // Mismatched provenance timezone does NOT reuse entry.dateTakenMs.
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: withTaken, selecting: nil, keepingScroll: true,
                changedPaths: [], reads: ListingReads(dateTakenTimeZoneID: "Asia/Tokyo"))
            #expect(tab.content.readingDates)

            // Matching provenance timezone resolves immediately and drops jul.jpg from selection.
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: withTaken, selecting: nil, keepingScroll: true,
                changedPaths: [], reads: ListingReads(dateTakenTimeZoneID: tz.identifier))
            #expect(!tab.content.readingDates)
            #expect(tab.content.entries.map(\.name) == ["jan.jpg"])
            #expect(!tab.content.selection.paths.contains(DiskPath(julPath)))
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

            // Explicit Refresh invalidates cached Last Opened even if the listing entries look unchanged.
            tab.content.invalidateSlowFilterDatesForRefresh()
            tab.content.show(
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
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
            try #require(
                await waitUntil { tab.content.listed.count == 2 && reads.count == 1 && !tab.content.datesUnread })
            #expect(reads[0].0 == .created && reads[0].1 == 1)
            let rows = tab.content.filterMenuRows(.date)
            #expect(!rows.contains { $0.value.id == DateChoice.missing.id })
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
                onToggle: { _ in true },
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
                folder: try #require(tab.content.folderPath), entries: tab.content.listedWhole, selecting: nil,
                keepingScroll: true,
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

            // While Date is deferred, filtersHide must NOT falsely say alpha.jpg is hidden by the unread Date filter.
            let alphaPath = URL(fileURLWithPath: folder).appendingPathComponent("alpha.jpg").path
            let betaPath = URL(fileURLWithPath: folder).appendingPathComponent("beta.jpg").path
            #expect(!tab.content.filtersHide(DiskPath(alphaPath), withTags: ["Green"]))

            // Typing a name hides beta.jpg; revealing beta.jpg clears ONLY the typed name and leaves the filter bar shown!
            tab.content.setFilter("alpha")
            #expect(tab.content.entries.map(\.name) == ["alpha.jpg"])
            tab.content.select(paths: [DiskPath(betaPath)], revealing: true)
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
            tab.content.select(paths: [DiskPath(julPath)])
            tab.perform(.viewAsViewer)
            #expect(tab.content.mode == .viewer)

            tab.content.setPaneFilters(
                PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01"]], dateField: .dateTaken))
            #expect(await waitUntil { resume != nil })
            resume?([msUTC(2016, 1, 10), msUTC(2016, 7, 10)])
            #expect(await waitUntil { !tab.content.readingDates && tab.content.entries.map(\.name) == ["jan.jpg"] })
            // The Viewer view takes the next file once the change that hid the one it showed is over
            // (`selectFileSoon`), a turn of the main queue after the filter.
            #expect(await waitUntil { tab.content.selection.leadPath == DiskPath(janPath) })

            // Failed folder refresh clears Date menu demand without leaving stale reading state.
            tab.content.showError(
                folder: try #require(tab.content.folderPath),
                error: FolderReadError(message: "Operation not permitted", errnum: EPERM))
            #expect(!tab.content.readingDates)
            #expect(tab.content.entries.isEmpty)
        }
    }
}
