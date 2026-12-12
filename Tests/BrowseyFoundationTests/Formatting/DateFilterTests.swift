// The Date filter's model: the days of items' dates in any zone, the Recent spans, the calendar periods as a tree
// whose top level follows how many periods hold items, choices as rules with exceptions, 3.x's saved choices, and the
// pane's date field kept and read back.
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyFoundation

struct DateFilterTests {
    private static func utcCalendar() -> Calendar { DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 0)!) }

    private static func zoned(_ id: String) -> Calendar { DateFilter.calendar(timeZone: TimeZone(identifier: id)!) }

    private static func ms(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0,
        calendar: Calendar = utcCalendar()
    ) -> Int64 {
        let date = calendar.date(
            from: DateComponents(year: year, month: month, day: day, hour: hour, minute: minute, second: second))!
        return Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    private static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, calendar: Calendar = utcCalendar()
    )
        -> Date
    {
        Date(timeIntervalSince1970: Double(ms(year, month, day, hour, calendar: calendar)) / 1000.0)
    }

    private static func fact(_ name: String, ms: Int64?, category: FileCategory = .pictures) -> FilterFacts {
        FilterFacts(
            name: name, isFolder: false, tags: [], category: .category(category), dateMs: ms, usesDateMs: true,
            fileExtension: .fileExtension("jpg"))
    }

    private static func tree(_ timestamps: [Int64?], now: Date, calendar: Calendar = utcCalendar()) -> DateFilterTree {
        DateFilterTree(
            timestamps: timestamps, now: now, finder: CivilDayFinder(calendar: calendar, now: now),
            locale: Locale(identifier: "en_US"))
    }

    private static func day(_ year: Int, _ month: Int, _ day: Int) -> CivilDay {
        CivilDay(year: year, month: month, day: day)
    }

    private static let now = date(2026, 12, 12)

    // MARK: Days

    // A day's number counts the days from 1970-01-01, both ways, across leap years and centuries.
    @Test func aDaysNumberGoesBothWays() {
        #expect(Self.day(1970, 1, 1).number == 0)
        #expect(Self.day(1969, 12, 31).number == -1)
        #expect(Self.day(2000, 3, 1).number - Self.day(2000, 2, 28).number == 2)
        #expect(Self.day(1900, 3, 1).number - Self.day(1900, 2, 28).number == 1)
        var number = Self.day(1600, 1, 1).number
        let last = Self.day(2400, 12, 31).number
        while number <= last {
            let day = CivilDay(number: number)
            #expect(day.number == number)
            #expect(day.isValid)
            number += 37
        }
        #expect(!Self.day(2026, 2, 29).isValid && Self.day(2024, 2, 29).isValid && !Self.day(0, 1, 1).isValid)
    }

    // The day of a time is the calendar's, in every zone, on days whose midnight a clock change moves or skips and
    // at a day's first and last millisecond; before 1582, where the calendar isn't the extended Gregorian one, too.
    @Test func theDayOfATimeIsTheCalendars() {
        let zones = [
            "UTC", "America/New_York", "America/Havana", "Australia/Lord_Howe", "Asia/Kathmandu", "Pacific/Kiritimati",
            "Pacific/Pago_Pago", "Europe/London",
        ]
        var generator = SeededGenerator(seed: 7)
        for zone in zones {
            let calendar = Self.zoned(zone)
            let finder = CivilDayFinder(calendar: calendar, now: Self.now)
            func check(_ ms: Int64) {
                let parts = calendar.dateComponents(
                    [.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1000))
                #expect(finder.day(of: ms) == Self.day(parts.year!, parts.month!, parts.day!), "\(zone) \(ms)")
            }
            for _ in 0..<400 { check(Int64.random(in: Self.ms(1500, 1, 1)...Self.ms(2100, 1, 1), using: &generator)) }
            // Every day's first and last millisecond, across two years of clock changes.
            var day = Self.day(2025, 1, 1)
            while day < Self.day(2027, 1, 1) {
                if let start = finder.start(of: day) {
                    check(start)
                    check(start - 1)
                }
                day = day.adding(days: 1)
            }
        }
    }

    // Finding the days of a large folder's items costs a few calendar calls for each month they fall in, not one for
    // each item.
    @Test func findingTheDaysOfManyItemsIsQuick() {
        let finder = CivilDayFinder(calendar: Self.zoned("America/New_York"), now: Self.now)
        var generator = SeededGenerator(seed: 11)
        let times = (0..<100_000).map { _ in
            Int64.random(in: Self.ms(2016, 1, 1)...Self.ms(2026, 1, 1), using: &generator)
        }
        let measured = CPUTime.measureThread { times.reduce(0) { $0 &+ finder.day(of: $1).day } }
        #expect(measured.value > 0)
        #expect(measured.seconds < 0.5, "\(measured.seconds) s for 100,000 items")
    }

    // The Date menu of a large folder spanning years, its tree and every row with its count, is worked out quickly.
    @Test func theMenuOfALargeFolderIsQuick() {
        var generator = SeededGenerator(seed: 13)
        let facts = (0..<50_000).map { index in
            Self.fact(
                "\(index).jpg", ms: Int64.random(in: Self.ms(2016, 1, 1)...Self.ms(2026, 12, 1), using: &generator))
        }
        let filters = PaneFilters(isShown: true, chosen: [.date: ["date:y-2020", "date:not-m-2020-06", "date:today"]])
        let measured = CPUTime.measureThread {
            filters.menu(
                .date, items: facts, now: Self.now, calendar: Self.utcCalendar(), locale: Locale(identifier: "en_US"))
        }
        #expect(measured.value.filter { $0.depth == 0 && $0.value.id.hasPrefix("date:y-") }.count == 11)
        #expect(measured.seconds < 1.0, "\(measured.seconds) s for 50,000 items")
    }

    // MARK: The Recent spans

    // Today, Yesterday, the six days before that, the 23 before those, as Finder's and 3.x's groups count them.
    @Test func theRecentSpansAreFindersGroups() {
        #expect(RecentPeriod.of(daysAgo: -1) == nil)
        #expect(RecentPeriod.of(daysAgo: 0) == .today)
        #expect(RecentPeriod.of(daysAgo: 1) == .yesterday)
        #expect(RecentPeriod.of(daysAgo: 2) == .previous7 && RecentPeriod.of(daysAgo: 7) == .previous7)
        #expect(RecentPeriod.of(daysAgo: 8) == .previous30 && RecentPeriod.of(daysAgo: 30) == .previous30)
        #expect(RecentPeriod.of(daysAgo: 31) == nil)
        // Every hour of 40 days back, in a zone with a clock change among them, matches as 3.x's groups say.
        let calendar = Self.zoned("America/New_York")
        let now = calendar.date(from: DateComponents(year: 2026, month: 11, day: 20, hour: 15))!
        let groups = DateGroups(now: now, calendar: calendar)
        for span in RecentPeriod.allCases {
            let selection = DateSelection(
                ids: [DateChoice.recent(span).id], now: now, finder: CivilDayFinder(calendar: calendar, now: now))
            var ms = now.epochMilliseconds64 + 3_600_000 * 30
            while ms > now.epochMilliseconds64 - 86_400_000 * 40 {
                #expect(selection.matches(ms) == (groups.key(milliseconds: ms, missing: "").group.id == span.rawValue))
                ms -= 3_600_000
            }
        }
    }

    // MARK: The tree

    // The top level is Days when the dates fall on 14 days or fewer, however far apart; Months when in 18 months or
    // fewer; else Years. One far-off date doesn't turn a folder's days into years.
    @Test func theTopLevelFollowsHowManyPeriodsHoldItems() {
        #expect(Self.tree([], now: Self.now).level == nil)
        let allMissing = Self.tree([nil, nil], now: Self.now)
        #expect(allMissing.level == nil && allMissing.hasMissing && allMissing.roots.isEmpty)
        // 69 photos over three days of a shoot in 2022, and one folder made in 2026.
        var shoot = (0..<69).map { Self.ms(2022, 1, 28 + $0 % 3, 9 + $0 % 8) }
        shoot.append(Self.ms(2026, 12, 1))
        let days = Self.tree(shoot, now: Self.now)
        #expect(days.level == .days)
        #expect(
            days.roots == [
                .day(Self.day(2026, 12, 1)), .day(Self.day(2022, 1, 30)), .day(Self.day(2022, 1, 29)),
                .day(Self.day(2022, 1, 28)),
            ])
        // 14 days, years apart: Days; 15: Months.
        let fourteen = (0..<14).map { Self.ms(2000 + $0, 6, 1) }
        #expect(Self.tree(fourteen, now: Self.now).level == .days)
        let fifteen = (0..<14).map { Self.ms(2026, 1, 1 + $0) } + [Self.ms(2026, 2, 1)]
        let months = Self.tree(fifteen, now: Self.now)
        #expect(months.level == .months)
        #expect(months.roots == [.month(year: 2026, month: 2), .month(year: 2026, month: 1)])
        // 18 months: Months; 19: Years.
        let eighteen =
            (0..<18).map { Self.ms(2016 + $0 / 12, $0 % 12 + 1, 1) } + (0..<15).map { Self.ms(2016, 1, 2 + $0) }
        #expect(Self.tree(eighteen, now: Self.now).level == .months)
        let nineteen = (0..<19).map { Self.ms(2016 + $0 / 12, $0 % 12 + 1, 1) }
        let years = Self.tree(nineteen, now: Self.now)
        #expect(years.level == .years && years.roots == [.year(2017), .year(2016)])
        // A date outside years 1 to 9999 is no date.
        let outside = Self.tree([253_402_257_600_000, -62_167_219_200_000, Self.ms(2026, 1, 1)], now: Self.now)
        #expect(outside.itemDays.map { $0 == nil } == [true, true, false] && outside.hasMissing)
    }

    // A year opens to its months, a month to its days; a level of one row is passed through, and one day opens to
    // nothing.
    @Test func aRowOpensToTheLevelThatSplits() {
        var times = [Self.ms(2022, 1, 29), Self.ms(2022, 1, 30), Self.ms(2022, 1, 31)]
        times += [Self.ms(2021, 3, 1), Self.ms(2021, 7, 1), Self.ms(2021, 7, 9)]
        times += [Self.ms(2020, 5, 5), Self.ms(2020, 5, 5, 18)]
        times += (0..<20).map { Self.ms(2018 + $0 / 12, 1 + $0 % 12, 1) }
        let tree = Self.tree(times, now: Self.now)
        #expect(tree.level == .years)
        #expect(
            tree.children(of: .year(2022)) == [
                .day(Self.day(2022, 1, 31)), .day(Self.day(2022, 1, 30)), .day(Self.day(2022, 1, 29)),
            ])
        #expect(tree.children(of: .year(2021)) == [.month(year: 2021, month: 7), .month(year: 2021, month: 3)])
        #expect(
            tree.children(of: .month(year: 2021, month: 7)) == [.day(Self.day(2021, 7, 9)), .day(Self.day(2021, 7, 1))])
        #expect(tree.children(of: .month(year: 2021, month: 3)).isEmpty)
        #expect(tree.children(of: .year(2020)).isEmpty)
        #expect(tree.days(in: .year(2021)).count == 3)
    }

    // A row's words, US and day-first: the year where it isn't this year's, months with their year when the top
    // level's aren't all this year's, a day under its month or year without it.
    @Test func rowsAndChoicesSayTheirPeriods() {
        let tree = Self.tree([Self.ms(2026, 12, 1), Self.ms(2022, 1, 29)], now: Self.now)
        #expect(tree.rowTitle(.day(Self.day(2026, 12, 1)), atTop: true) == "Tue, Dec 1")
        #expect(tree.rowTitle(.day(Self.day(2022, 1, 29)), atTop: true) == "Sat, Jan 29, 2022")
        #expect(tree.rowTitle(.day(Self.day(2022, 1, 29)), atTop: false) == "Sat, Jan 29")
        let gb = DateFilterTree(
            timestamps: [Self.ms(2022, 1, 29)], now: Self.now,
            finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now), locale: Locale(identifier: "en_GB"))
        #expect(gb.rowTitle(.day(Self.day(2022, 1, 29)), atTop: true) == "Sat 29 Jan 2022")
        let thisYear = Self.tree((0..<15).map { Self.ms(2026, 1 + $0 % 3, 1 + $0) }, now: Self.now)
        #expect(thisYear.rowTitle(.month(year: 2026, month: 3), atTop: true) == "March")
        let acrossYears = Self.tree((0..<15).map { Self.ms(2025, 12, 1 + $0) } + [Self.ms(2026, 1, 1)], now: Self.now)
        #expect(acrossYears.rowTitle(.month(year: 2026, month: 1), atTop: true) == "January 2026")
        #expect(acrossYears.rowTitle(.month(year: 2026, month: 1), atTop: false) == "January")
        let utc = Self.utcCalendar()
        #expect(DateFilterTree.title(.month(year: 2022, month: 6), now: Self.now, calendar: utc) == "June 2022")
        #expect(DateFilterTree.title(.month(year: 2026, month: 6), now: Self.now, calendar: utc) == "June")
        #expect(DateFilterTree.title(.day(Self.day(2024, 2, 29)), now: Self.now, calendar: utc) == "Thu, Feb 29, 2024")
        #expect(DateFilterTree.title(.month(year: 2022, month: 6), under: .year(2022)) == "June")
    }

    // MARK: Choices

    // A choice's id says what it is, and only as written: one written otherwise, or not a day, isn't understood.
    @Test func choiceIdsAreUnderstoodOnlyAsWritten() {
        let ids = [
            "date:date-none", "date:today", "date:previous-30", "date:future", "date:month-3", "date:year-2025",
            "date:y-2022", "date:m-2022-06", "date:d-2024-02-29", "date:not-m-2022-06", "date:not-d-2022-06-15",
        ]
        for id in ids { #expect(DateChoice(id: id)?.id == id, "\(id)") }
        #expect(DateChoice(id: "date:not-m-2022-06") == .period(.month(year: 2022, month: 6), included: false))
        let unknown = [
            "date:d-2026-02-29", "date:m-2026-13", "date:m-2026-6", "date:y-0000", "date:y-10000", "date:month-03",
            "date:q-2026-Q1", "date:w-2026-01-05", "date:h-2026-01-05-10", "date:not-today", "tag:red",
        ]
        for id in unknown { #expect(DateChoice(id: id) == nil, "\(id)") }
    }

    // The deepest rule over a day decides: 2022 in, June out, June 15 in again.
    @Test func theDeepestRuleDecides() {
        let selection = DateSelection(
            ids: ["date:y-2022", "date:not-m-2022-06", "date:d-2022-06-15"], now: Self.now,
            finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
        #expect(selection.matches(Self.ms(2022, 3, 1)))
        #expect(!selection.matches(Self.ms(2022, 6, 14)))
        #expect(selection.matches(Self.ms(2022, 6, 15)))
        #expect(!selection.matches(Self.ms(2023, 1, 1)))
        #expect(!selection.matches(nil))
        // Only exceptions, or only values not understood: nothing is chosen, and nothing is filtered.
        for ids in [["date:not-y-2022"], ["date:q-2026-Q1"]] {
            let none = DateSelection(
                ids: ids, now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
            #expect(!none.choosesAny && none.matches(Self.ms(2022, 1, 1)) && none.matches(nil))
        }
    }

    // 3.x's year groups leave out what its Recent spans took: year-2025 on Jan 5, 2026 doesn't hold Dec 28, 2025.
    @Test func threeXGroupsKeepTheirMeaning() {
        let now = Self.date(2026, 1, 5)
        let finder = CivilDayFinder(calendar: Self.utcCalendar(), now: now)
        let legacy = DateSelection(ids: ["date:year-2025"], now: now, finder: finder)
        #expect(!legacy.matches(Self.ms(2025, 12, 28)) && legacy.matches(Self.ms(2025, 11, 15)))
        let year = DateSelection(ids: ["date:y-2025"], now: now, finder: finder)
        #expect(year.matches(Self.ms(2025, 12, 28)) && year.matches(Self.ms(2025, 11, 15)))
    }

    // Checking and unchecking rows writes rules: a year in; a month of it out; the month in again; a mixed year
    // checked whole; a checked year unchecked with everything under it.
    @Test func checkingAndUncheckingWritesRulesWithExceptions() {
        let times =
            [Self.ms(2022, 1, 10), Self.ms(2022, 6, 10), Self.ms(2022, 11, 10)]
            + (0..<16).map {
                Self.ms(2021, 1 + $0 % 12, 1 + $0 / 12)
            }
        let tree = Self.tree(times, now: Self.now)
        var filters = PaneFilters(isShown: true)
        func toggle(_ period: CalendarPeriod) {
            let selection = filters.dateSelection(
                now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
            let done = filters.toggleDate(
                DateChoice.period(period, included: true).id, tree: tree, selection: selection)
            #expect(done)
        }
        toggle(.year(2022))
        #expect(filters.chosenIDs(.date) == ["date:y-2022"])
        toggle(.month(year: 2022, month: 6))
        #expect(filters.chosenIDs(.date) == ["date:y-2022", "date:not-m-2022-06"])
        #expect(filters.dateTitles(now: Self.now, calendar: Self.utcCalendar()) == ["2022 except June"])
        toggle(.month(year: 2022, month: 6))
        #expect(filters.chosenIDs(.date) == ["date:y-2022"])
        toggle(.month(year: 2022, month: 1))
        toggle(.month(year: 2022, month: 11))
        #expect(filters.dateTitles(now: Self.now, calendar: Self.utcCalendar()) == ["2022 except January, November"])
        // The year is mixed: checked, it is whole again.
        toggle(.year(2022))
        #expect(filters.chosenIDs(.date) == ["date:y-2022"])
        toggle(.year(2022))
        #expect(filters.chosenIDs(.date).isEmpty)
        // A month of another year, then that year: the month's rule goes into the year's.
        toggle(.month(year: 2021, month: 3))
        toggle(.year(2021))
        #expect(filters.chosenIDs(.date) == ["date:y-2021"])
        // A day under a year of one month, the month passed through: out under the year.
        let shoot = Self.tree([Self.ms(2020, 5, 5), Self.ms(2020, 5, 6)] + times, now: Self.now)
        var single = PaneFilters(isShown: true, chosen: [.date: ["date:y-2020"]])
        let selection = single.dateSelection(
            now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
        let toggled = single.toggleDate("date:d-2020-05-06", tree: shoot, selection: selection)
        #expect(toggled)
        #expect(single.chosenIDs(.date) == ["date:y-2020", "date:not-d-2020-05-06"])
        // A period chosen elsewhere, with no item here, comes off.
        var elsewhere = PaneFilters(isShown: true, chosen: [.date: ["date:m-2018-02"]])
        let none = elsewhere.dateSelection(
            now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
        let removed = elsewhere.toggleDate("date:m-2018-02", tree: tree, selection: none)
        #expect(removed)
        #expect(elsewhere.chosenIDs(.date).isEmpty)
    }

    // Unchecking the last of a period's checked rows here unchecks the period, as a tree's checkboxes do: nothing is
    // left chosen that shows no mark. A period chosen elsewhere none of whose days here is in shows mixed, not blank.
    @Test func uncheckingTheLastCheckedRowUnchecksItsPeriod() {
        let times =
            [Self.ms(2022, 6, 10), Self.ms(2022, 7, 10)] + (0..<16).map { Self.ms(2021, 1 + $0 % 12, 1 + $0 / 12) }
        let tree = Self.tree(times, now: Self.now)
        var filters = PaneFilters(isShown: true)
        func toggle(_ period: CalendarPeriod) {
            let selection = filters.dateSelection(
                now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
            let done = filters.toggleDate(
                DateChoice.period(period, included: true).id, tree: tree, selection: selection)
            #expect(done)
        }
        toggle(.year(2022))
        toggle(.month(year: 2022, month: 6))
        #expect(filters.chosenIDs(.date) == ["date:y-2022", "date:not-m-2022-06"])
        toggle(.month(year: 2022, month: 7))
        #expect(filters.chosenIDs(.date).isEmpty)
        // Inside a year put in by a rule above none: unchecking every day of a month takes the month out, then the year.
        let shoot = Self.tree([Self.ms(2020, 5, 5), Self.ms(2020, 5, 6)] + times, now: Self.now)
        var days = PaneFilters(isShown: true, chosen: [.date: ["date:y-2020"]])
        for day in ["date:d-2020-05-05", "date:d-2020-05-06"] {
            let selection = days.dateSelection(
                now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
            let done = days.toggleDate(day, tree: shoot, selection: selection)
            #expect(done)
        }
        #expect(days.chosenIDs(.date).isEmpty)
        // "2022 except June" in a folder whose 2022 is only June: Selected shows 2022 mixed, as it filters here.
        let june = [Self.fact("a", ms: Self.ms(2022, 6, 10)), Self.fact("b", ms: Self.ms(2022, 6, 11))]
        let excepted = PaneFilters(isShown: true, chosen: [.date: ["date:y-2022", "date:not-m-2022-06"]])
        let rows = excepted.menu(.date, items: june, now: Self.now, calendar: Self.utcCalendar())
        let selected = rows.filter { $0.section == .selected }
        #expect(selected.map(\.value.title) == ["2022"] && selected[0].isMixed && !selected[0].isChosen)
    }

    // The cascade goes up through a period that is out: "2022 except June" with June 10 put back in, July then taken
    // out, and June 10 taken out leaves nothing of 2022 here in, so 2022 goes; a month whose every day here is out
    // becomes an exception of its own in place of its days', while another month keeps the year in.
    @Test func theCascadeGoesUpThroughAPeriodThatIsOut() {
        let times =
            [Self.ms(2022, 6, 10), Self.ms(2022, 6, 11), Self.ms(2022, 7, 10)]
            + (0..<16).map { Self.ms(2021, 1 + $0 % 12, 1 + $0 / 12) }
        let tree = Self.tree(times, now: Self.now)
        func toggled(_ ids: [String], _ id: String) -> [String] {
            var filters = PaneFilters(isShown: true, chosen: ids.isEmpty ? [:] : [.date: ids])
            let selection = filters.dateSelection(
                now: Self.now, finder: CivilDayFinder(calendar: Self.utcCalendar(), now: Self.now))
            let done = filters.toggleDate(id, tree: tree, selection: selection)
            #expect(done)
            return filters.chosenIDs(.date)
        }
        var ids = toggled([], "date:y-2022")
        ids = toggled(ids, "date:m-2022-06")
        #expect(ids == ["date:y-2022", "date:not-m-2022-06"])
        ids = toggled(ids, "date:d-2022-06-10")
        ids = toggled(ids, "date:m-2022-07")
        #expect(Set(ids) == ["date:y-2022", "date:not-m-2022-06", "date:d-2022-06-10", "date:not-m-2022-07"])
        ids = toggled(ids, "date:d-2022-06-10")
        #expect(ids.isEmpty)
        // A month emptied day by day becomes its own exception; July keeps 2022 in.
        ids = toggled(["date:y-2022"], "date:d-2022-06-10")
        #expect(ids == ["date:y-2022", "date:not-d-2022-06-10"])
        ids = toggled(ids, "date:d-2022-06-11")
        #expect(ids == ["date:y-2022", "date:not-m-2022-06"])
        // A day chosen in another folder, under a month no rule puts in, stays when one here is checked and unchecked.
        ids = toggled(["date:d-2022-06-03"], "date:d-2022-06-10")
        ids = toggled(ids, "date:d-2022-06-10")
        #expect(ids == ["date:d-2022-06-03"])
        // So does one put back in another folder inside a month already out, while July keeps 2022 in.
        let chosen = ["date:y-2022", "date:not-m-2022-06", "date:d-2022-06-03"]
        ids = toggled(chosen, "date:d-2022-06-10")
        ids = toggled(ids, "date:d-2022-06-10")
        #expect(ids == chosen)
    }

    // A period chosen by a rule of its own none of whose days here is in shows mixed where it is a row of the tree, as
    // it shows under Selected: it still filters.
    @Test func aPeriodChosenWithNothingHereInShowsMixed() {
        let items =
            [Self.fact("a", ms: Self.ms(2022, 6, 10)), Self.fact("b", ms: Self.ms(2022, 6, 11))]
            + (0..<20).map { Self.fact("old\($0)", ms: Self.ms(2000 + $0, 3, 1)) }
        let filters = PaneFilters(isShown: true, chosen: [.date: ["date:y-2022", "date:not-m-2022-06"]])
        let rows = filters.menu(.date, items: items, now: Self.now, calendar: Self.utcCalendar())
        let year = rows.first { $0.value.id == "date:y-2022" && $0.section == .offered }
        #expect(year?.isMixed == true && year?.isChosen == false)
        #expect(rows.first { $0.value.id == "date:y-2005" }?.isMixed == false)
        // A month chosen inside a year shown whole, none of its days here in: the year shows mixed.
        let month = PaneFilters(
            isShown: true, chosen: [.date: ["date:m-2022-06", "date:not-d-2022-06-10", "date:not-d-2022-06-11"]])
        let monthRows = month.menu(.date, items: items, now: Self.now, calendar: Self.utcCalendar())
        #expect(monthRows.first { $0.value.id == "date:y-2022" && $0.section == .offered }?.isMixed == true)
    }

    // Only choices a later build understands, in a large folder: one selection is made for the pass, and every item
    // stays, quickly.
    @Test func choicesNotUnderstoodFilterNothingQuickly() {
        let facts = (0..<50_000).map { Self.fact("\($0).jpg", ms: Self.ms(2020, 1, 1) + Int64($0) * 60_000) }
        let filters = PaneFilters(isShown: true, chosen: [.date: ["date:hour-2020-01-01T10"]])
        let measured = CPUTime.measureThread { filters.filter(facts, facts: { $0 }) }
        #expect(measured.value.count == facts.count)
        #expect(measured.seconds < 0.5, "\(measured.seconds) s for 50,000 items")
    }

    // Before 1583 the calendar is the Julian one, as the system's is there: a Julian 29 February is a day of its own,
    // with its weekday, and a row of it is understood when chosen.
    @Test func daysBeforeFifteenEightyThreeAreTheCalendars() {
        let calendar = Self.utcCalendar()
        let finder = CivilDayFinder(calendar: calendar, now: Self.now)
        let leap = Self.ms(1500, 2, 29, calendar: calendar)
        #expect(finder.day(of: leap) == Self.day(1500, 2, 29))
        #expect(Self.day(1500, 2, 29).isValid && !Self.day(1700, 2, 29).isValid)
        #expect(!Self.day(1582, 10, 10).isValid && Self.day(1582, 10, 4).isValid && Self.day(1582, 10, 15).isValid)
        #expect(DateChoice(id: "date:d-1500-02-29") == .period(.day(Self.day(1500, 2, 29)), included: true))
        #expect(
            DateFilterTree.title(.day(Self.day(1582, 10, 4)), now: Self.now, calendar: calendar) == "Thu, Oct 4, 1582")
        #expect(
            DateFilterTree.title(.day(Self.day(1582, 10, 15)), now: Self.now, calendar: calendar) == "Fri, Oct 15, 1582"
        )
        #expect(
            DateFilterTree.title(.day(Self.day(1066, 10, 14)), now: Self.now, calendar: calendar) == "Sat, Oct 14, 1066"
        )
    }

    // While the dates are read, the menu lists what is chosen with unknown counts, an exception within its period
    // rather than a row of its own.
    @Test func theMenuWhileReadingLeavesExceptionsOut() {
        let filters = PaneFilters(isShown: true, chosen: [.date: ["date:y-2022", "date:not-m-2022-06"]])
        let rows = filters.menu(.date, items: [], now: Self.now, calendar: Self.utcCalendar())
        #expect(rows.map(\.value.id) == ["date:y-2022"])
    }

    // A menu holds at most as many values as are read back: one more is refused, not cut at the next launch.
    @Test func aChoiceBeyondWhatIsKeptIsRefused() {
        var filters = PaneFilters(isShown: true, chosen: [.tags: (0..<100).map { "tag:t\($0)" }])
        let refused = filters.toggle("tag:one-more", in: .tags)
        #expect(!refused)
        #expect(filters.chosenIDs(.tags).count == 100)
        let takenOff = filters.toggle("tag:t5", in: .tags)
        let added = filters.toggle("tag:one-more", in: .tags)
        #expect(takenOff && added)
    }

    // MARK: The menu

    // The Date menu: the Recent spans holding items, a line, the calendar's rows with their depth, parent and marks,
    // the items without a date last; a coarser period chosen under Selected, values no item has under Not in This
    // Folder; counts after the other menus and the name typed.
    @Test func theMenuListsRecentTheTreeAndWhatIsChosenElsewhere() {
        let now = Self.date(2026, 12, 12)
        let facts =
            [
                Self.fact("today.jpg", ms: Self.ms(2026, 12, 12, 9)),
                Self.fact("week.jpg", ms: Self.ms(2026, 12, 8)),
                Self.fact("june.jpg", ms: Self.ms(2022, 6, 10)),
                Self.fact("june2.jpg", ms: Self.ms(2022, 6, 11)),
                Self.fact("jan.jpg", ms: Self.ms(2022, 1, 10)),
                Self.fact("notes.txt", ms: nil, category: .documents),
            ] + (0..<20).map { Self.fact("old\($0).jpg", ms: Self.ms(2018 + $0 / 12, 1 + $0 % 12, 1)) }
        let filters = PaneFilters(
            isShown: true,
            chosen: [.date: ["date:y-2022", "date:not-m-2022-01", "date:d-2026-12-08", "date:m-2017-02", "date:q-1"]])
        let rows = filters.menu(
            .date, items: facts, now: now, calendar: Self.utcCalendar(), locale: Locale(identifier: "en_US"))
        let offered = rows.filter { $0.section == .offered }
        #expect(offered.prefix(2).map(\.value.title) == ["Today", "Previous 7 Days"])
        #expect(offered.map(\.value.id).contains("date:y-2026"))
        let year2022 = offered.first { $0.value.id == "date:y-2022" }!
        #expect(year2022.isMixed && !year2022.isChosen && year2022.hasChildren && year2022.depth == 0)
        #expect(year2022.separatedAbove == false)
        #expect(offered.first { $0.depth == 0 && $0.value.id.hasPrefix("date:y-") }?.separatedAbove == true)
        let june = offered.first { $0.value.id == "date:m-2022-06" }!
        #expect(
            june.isChosen && june.depth == 1 && june.parentID == "date:y-2022" && june.hasChildren && june.count == 2)
        let january = offered.first { $0.value.id == "date:m-2022-01" }!
        #expect(!january.isChosen && !january.isMixed && !january.hasChildren)
        let missing = offered.last!
        #expect(missing.value.title == "No Date" && missing.separatedAbove && missing.count == 1)
        let elsewhere = rows.filter { $0.section == .missing }.map(\.value.title)
        #expect(elsewhere == ["February 2017", "Q-1"])
        // Typing a name counts only what it leaves; the rows stay.
        let typed = filters.menu(
            .date, items: facts, counted: facts.map { $0.name.hasPrefix("june") }, now: now,
            calendar: Self.utcCalendar(), locale: Locale(identifier: "en_US"))
        #expect(typed.count == rows.count)
        #expect(typed.first { $0.value.id == "date:y-2022" }?.count == 2)
        // A month chosen where the top level is days shows under Selected, mixed when some of its days aren't in.
        let shootFacts = [Self.fact("a", ms: Self.ms(2022, 6, 10)), Self.fact("b", ms: Self.ms(2022, 6, 11))]
        let monthChosen = PaneFilters(isShown: true, chosen: [.date: ["date:m-2022-06", "date:not-d-2022-06-11"]])
        let shootRows = monthChosen.menu(.date, items: shootFacts, now: now, calendar: Self.utcCalendar())
        let selected = shootRows.filter { $0.section == .selected }
        // Its count is what choosing it whole would leave: both days.
        #expect(selected.map(\.value.title) == ["June 2022"] && selected[0].isMixed && selected[0].count == 2)
        #expect(shootRows.filter { $0.section == .offered }.map(\.isChosen) == [false, true])
    }

    // MARK: PaneFilters dateField persistence, summary, and rating migration

    @Test func dateFieldPersistenceSummaryAndUnknownFieldHandling() throws {
        // Default .modified is omitted on write.
        let defaultFilters = PaneFilters(isShown: true)
        let defaultJSON = String(decoding: try JSONEncoder().encode(defaultFilters), as: UTF8.self)
        #expect(!defaultJSON.contains("dateField"))

        // Hidden field-only record is kept, not filtering, and named in summary.
        let takenOnly = PaneFilters(isShown: false, dateField: .dateTaken)
        #expect(takenOnly.isKept)
        #expect(!takenOnly.hasChoices)
        #expect(!takenOnly.isFiltering)
        #expect(takenOnly.summary == "hidden, Date Taken")
        let encoded = try JSONEncoder().encode(takenOnly)
        let decoded = try JSONDecoder().decode(PaneFilters.self, from: encoded)
        #expect(decoded == takenOnly)
        let sanitized = PaneFilters.sanitize(try JSONDecoder().decode(JSONNode.self, from: encoded))
        #expect(sanitized == takenOnly)

        // Clear keeps dateField.
        var active = PaneFilters(isShown: true, chosen: [.date: ["date:y-2016"]], dateField: .lastOpened)
        active.clear()
        #expect(!active.hasChoices)
        #expect(active.dateField == .lastOpened)

        // Tab View empty object resets dateField to .modified.
        let emptyReset = PaneFilters.keeps(try JSONDecoder().decode(JSONNode.self, from: Data("{}".utf8)))
        #expect(emptyReset == PaneFilters())
        #expect(emptyReset?.dateField == .modified)

        // Unknown future dateField string is preserved on round-trip and suspends date matching without dropping other groups.
        let futureJSON =
            #"{"isShown":true,"chosen":{"date":["date:y-2016"],"tags":["tag:green"]},"dateField":"exifImported"}"#
        let futureNode = try JSONDecoder().decode(JSONNode.self, from: Data(futureJSON.utf8))
        let future = try #require(PaneFilters.sanitize(futureNode))
        #expect(future.unknownDateField == "exifImported")
        #expect(future.chosenIDs(.tags) == ["tag:green"])
        #expect(future.chosenIDs(.date) == ["date:y-2016"])
        let reEncoded = String(decoding: try JSONEncoder().encode(future), as: UTF8.self)
        #expect(reEncoded.contains(#""dateField":"exifImported""#))
        // Date matching is suspended for unknownDateField, while tags still filter.
        let item2020 = FilterFacts(
            name: "a.jpg", isFolder: false, tags: [.tag("Green")], category: .category(.pictures),
            dateMs: Self.ms(2020, 5, 1, calendar: Self.utcCalendar()), usesDateMs: true,
            fileExtension: .fileExtension("jpg"))
        #expect(future.keeps(item2020, matchers: []))
    }

    @Test func legacyRatingThresholdsExpandOnceAndEveryOtherTokenIsKeptAsRead() throws {
        let legacyJSON =
            #"{"isShown":true,"names":[],"chosen":{"rating":["rating:3","rating:4","rating:0","rating:+3","rating:03","rating:exact-6","rating:rejected","rating:pick"]}}"#
        let decoded = try JSONDecoder().decode(PaneFilters.self, from: Data(legacyJSON.utf8))
        #expect(
            decoded.chosenIDs(.rating) == [
                "rating:exact-5", "rating:exact-4", "rating:exact-3", "rating:0", "rating:+3", "rating:03",
                "rating:exact-6", "rating:rejected", "rating:pick",
            ])
        // Re-encoding and decoding again is idempotent, and sanitize matches Codable.
        let roundTrip = try JSONDecoder().decode(PaneFilters.self, from: try JSONEncoder().encode(decoded))
        #expect(roundTrip.chosenIDs(.rating) == decoded.chosenIDs(.rating))
        let sanitized = try #require(
            PaneFilters.sanitize(try JSONDecoder().decode(JSONNode.self, from: Data(legacyJSON.utf8))))
        #expect(sanitized.chosenIDs(.rating) == decoded.chosenIDs(.rating))

        // Unfamiliar-only future rating token suspends rating matching rather than hiding every item.
        let futureOnly = try JSONDecoder().decode(
            PaneFilters.self, from: Data(#"{"isShown":true,"chosen":{"rating":["rating:pick"]}}"#.utf8))
        #expect(futureOnly.chosenIDs(.rating) == ["rating:pick"])
        let unratedPhoto = FilterFacts(
            name: "a.jpg", isFolder: false, tags: [], category: .category(.pictures),
            fileExtension: .fileExtension("jpg"), rating: [.unrated])
        #expect(futureOnly.keeps(unratedPhoto, matchers: []))
    }
}
