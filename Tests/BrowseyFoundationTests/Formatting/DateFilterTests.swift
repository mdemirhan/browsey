// Dynamic span-aware Date filter buckets, calendar interval matching (including DST, time zones, week starts and
// locales), legacy 3.x date/rating compatibility, and pane-scoped dateField persistence.
import Foundation
import Testing

@testable import BrowseyFoundation

struct DateFilterTests {
    private static func utcCalendar(firstWeekday: Int = 1) -> Calendar {
        DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 0)!, firstWeekday: firstWeekday)
    }

    private static func ms(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, _ minute: Int = 0, _ second: Int = 0,
        calendar: Calendar
    ) -> Int64 {
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        let date = calendar.date(from: comps)!
        return Int64((date.timeIntervalSince1970 * 1000).rounded(.down))
    }

    private static func date(
        _ year: Int, _ month: Int, _ day: Int, _ hour: Int = 12, calendar: Calendar
    ) -> Date {
        Date(timeIntervalSince1970: Double(ms(year, month, day, hour, calendar: calendar)) / 1000.0)
    }

    private static func fact(_ name: String, ms: Int64?, category: FileCategory = .pictures) -> FilterFacts {
        FilterFacts(
            name: name, isFolder: false, tags: [], category: .category(category),
            date: .unread, dateMs: ms, usesDateMs: true, fileExtension: .fileExtension("jpg"))
    }

    // MARK: Span-aware granularity ladder

    @Test func emptyAndAllMissingFoldersProduceExpectedBuckets() {
        let cal = Self.utcCalendar()
        let now = Self.date(2026, 12, 12, calendar: cal)

        let empty = DateFilterBuckets(timestamps: [], now: now, calendar: cal)
        #expect(empty.granularity == .none)
        #expect(empty.offered.isEmpty)

        let allMissing = DateFilterBuckets(
            timestamps: [nil, DateFilter.pastLatestPlausibleMs, DateFilter.earliestPlausibleMs - 1],
            now: now, calendar: cal, missingTitle: "Never Opened")
        #expect(allMissing.granularity == .none)
        #expect(allMissing.offered.map(\.id) == ["date:date-none"])
        #expect(allMissing.offered.map(\.title) == ["Never Opened"])
    }

    @Test func singleDayDrillsDownToHoursOnlyWhenMultipleHoursExist() {
        let cal = Self.utcCalendar()
        let now = Self.date(2026, 12, 12, calendar: cal)
        let us = Locale(identifier: "en_US")
        let gb = Locale(identifier: "en_GB")

        // Single hour on one day -> stays at Days (one day row).
        let singleHour = DateFilterBuckets(
            timestamps: [
                Self.ms(2016, 1, 10, 14, 5, calendar: cal),
                Self.ms(2016, 1, 10, 14, 55, calendar: cal),
            ],
            now: now, calendar: cal, locale: us)
        #expect(singleHour.granularity == .days)
        #expect(singleHour.offered.map(\.id) == ["date:d-2016-01-10"])
        #expect(singleHour.offered.map(\.title) == ["Sun, Jan 10, 2016"])

        // Multiple hours on one day -> Hours, newest first, locale 12h vs 24h.
        let multiHourUS = DateFilterBuckets(
            timestamps: [
                Self.ms(2016, 1, 10, 0, 15, calendar: cal),
                Self.ms(2016, 1, 10, 14, 30, calendar: cal),
                Self.ms(2016, 1, 10, 9, 0, calendar: cal),
            ],
            now: now, calendar: cal, locale: us)
        #expect(multiHourUS.granularity == .hours)
        #expect(
            multiHourUS.offered.map(\.id) == ["date:h-2016-01-10-14", "date:h-2016-01-10-09", "date:h-2016-01-10-00"])
        #expect(multiHourUS.offered.map(\.title) == ["2 PM", "9 AM", "12 AM"])

        let multiHourGB = DateFilterBuckets(
            timestamps: [
                Self.ms(2016, 1, 10, 0, 15, calendar: cal),
                Self.ms(2016, 1, 10, 14, 30, calendar: cal),
            ],
            now: now, calendar: cal, locale: gb)
        #expect(multiHourGB.granularity == .hours)
        #expect(multiHourGB.offered.map(\.title) == ["14:00", "00:00"])

        // Contextual hour title includes date when carried outside a single-day folder.
        let period = DateFilterPeriod(id: "date:h-2016-01-10-14")
        #expect(period?.title(now: now, calendar: cal, locale: us, includeDateOnHour: true) == "Jan 10, 2016, 2 PM")
        #expect(period?.title(now: now, calendar: cal, locale: gb, includeDateOnHour: true) == "10 Jan 2016, 14:00")
    }

    @Test func spanThresholdsCoverDaysWeeksMonthsAndYears() {
        let cal = Self.utcCalendar(firstWeekday: 1)
        let now = Self.date(2026, 12, 12, calendar: cal)
        let us = Locale(identifier: "en_US")

        // 14 inclusive days crossing New Year (Dec 29, 2016 -> Jan 11, 2017) -> Days.
        let fourteenDays = DateFilterBuckets(
            timestamps: [Self.ms(2016, 12, 29, calendar: cal), Self.ms(2017, 1, 11, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(fourteenDays.granularity == .days)
        #expect(fourteenDays.offered.map(\.id) == ["date:d-2017-01-11", "date:d-2016-12-29"])

        // 15 inclusive days -> Weeks.
        let fifteenDays = DateFilterBuckets(
            timestamps: [Self.ms(2016, 1, 1, calendar: cal), Self.ms(2016, 1, 15, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(fifteenDays.granularity == .weeks)

        // 62 inclusive days (Jan 1 -> Mar 2, 2016 is leap year: 31 + 29 + 2 = 62) -> Weeks.
        let sixtyTwoDays = DateFilterBuckets(
            timestamps: [Self.ms(2016, 1, 1, calendar: cal), Self.ms(2016, 3, 2, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(sixtyTwoDays.granularity == .weeks)

        // 63 inclusive days -> Months.
        let sixtyThreeDays = DateFilterBuckets(
            timestamps: [Self.ms(2016, 1, 1, calendar: cal), Self.ms(2016, 3, 3, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(sixtyThreeDays.granularity == .months)
        #expect(sixtyThreeDays.offered.map(\.id) == ["date:m-2016-03", "date:m-2016-01"])
        #expect(sixtyThreeDays.offered.map(\.title) == ["March 2016", "January 2016"])

        // 18 inclusive calendar months (Jan 2016 -> Jun 2017) -> Months.
        let eighteenMonths = DateFilterBuckets(
            timestamps: [Self.ms(2016, 1, 10, calendar: cal), Self.ms(2017, 6, 20, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(eighteenMonths.granularity == .months)

        // 19 inclusive calendar months (Jan 2016 -> Jul 2017) alone -> Years.
        let exactNineteenMonths = DateFilterBuckets(
            timestamps: [Self.ms(2016, 1, 10, calendar: cal), Self.ms(2017, 7, 20, calendar: cal)],
            now: now, calendar: cal, locale: us)
        #expect(exactNineteenMonths.granularity == .years)
        #expect(exactNineteenMonths.offered.map(\.id) == ["date:y-2017", "date:y-2016"])

        // Multi-year span -> Years (uniform, no empty intervening years).
        let multiYear = DateFilterBuckets(
            timestamps: [
                Self.ms(2016, 1, 10, calendar: cal), Self.ms(2017, 7, 20, calendar: cal),
                Self.ms(2026, 12, 12, calendar: cal),
            ],
            now: now, calendar: cal, locale: us)
        #expect(multiYear.granularity == .years)
        #expect(multiYear.offered.map(\.id) == ["date:y-2026", "date:y-2017", "date:y-2016"])
        #expect(multiYear.offered.map(\.title) == ["2026", "2017", "2016"])
    }

    @Test func pre1970EpochZeroAndLeapDayArePreserved() {
        let cal = Self.utcCalendar()
        let now = Self.date(2026, 12, 12, calendar: cal)

        let buckets = DateFilterBuckets(
            timestamps: [0, Self.ms(1965, 6, 15, calendar: cal), Self.ms(2024, 2, 29, calendar: cal)],
            now: now, calendar: cal)
        #expect(buckets.granularity == .years)
        #expect(buckets.offered.map(\.id) == ["date:y-2024", "date:y-1970", "date:y-1965"])

        let leapDayMatcher = DateFilterMatcher(ids: ["date:d-2024-02-29"], now: now, calendar: cal)
        let start = Self.ms(2024, 2, 29, 0, 0, 0, calendar: cal)
        let end = Self.ms(2024, 3, 1, 0, 0, 0, calendar: cal)
        #expect(!leapDayMatcher.matches(start - 1))
        #expect(leapDayMatcher.matches(start))
        #expect(leapDayMatcher.matches(end - 1))
        #expect(!leapDayMatcher.matches(end))
    }

    // MARK: DST, time zones, week starts, and regional formats

    @Test func dstSpringForwardFallBackAndHalfHourTransitions() {
        let ny = DateFilter.calendar(timeZone: TimeZone(identifier: "America/New_York")!, firstWeekday: 1)
        let now = Self.date(2026, 11, 5, calendar: ny)

        // Fall-back day: 2026-11-01 in New York has two 1:00–1:59 AM hours (EDT = UTC-4, EST = UTC-5).
        // 2026-11-01 05:30Z = 01:30 EDT; +1h = 01:30 EST; +2.5h = 03:00 EST.
        let first130AM = Int64(Date(timeIntervalSince1970: 1_793_511_000).timeIntervalSince1970 * 1000)
        let second130AM = first130AM + 3_600_000
        let threeAM = second130AM + 5_400_000

        let fallBackBuckets = DateFilterBuckets(
            timestamps: [first130AM, second130AM, threeAM], now: now, calendar: ny, locale: Locale(identifier: "en_US"))
        #expect(fallBackBuckets.granularity == .hours)
        // Both occurrences of 1 AM share one row.
        #expect(fallBackBuckets.offered.map(\.id) == ["date:h-2026-11-01-03", "date:h-2026-11-01-01"])
        let hourMatcher = DateFilterMatcher(ids: ["date:h-2026-11-01-01"], now: now, calendar: ny)
        #expect(hourMatcher.matches(first130AM))
        #expect(hourMatcher.matches(second130AM))
        #expect(!hourMatcher.matches(threeAM))

        // Spring-forward day: 2026-03-08 in New York skips 2:00–2:59 AM (23-hour day).
        let springStart = Self.ms(2026, 3, 8, 0, 0, 0, calendar: ny)
        let springEnd = Self.ms(2026, 3, 9, 0, 0, 0, calendar: ny)
        #expect(springEnd - springStart == 23 * 3_600_000)
        let springDayMatcher = DateFilterMatcher(ids: ["date:d-2026-03-08"], now: now, calendar: ny)
        #expect(springDayMatcher.matches(springStart))
        #expect(springDayMatcher.matches(springEnd - 1))
        #expect(!springDayMatcher.matches(springEnd))

        // Half-hour DST (Australia/Lord_Howe): clocks jump +30m on 2026-10-04.
        let lordHowe = DateFilter.calendar(timeZone: TimeZone(identifier: "Australia/Lord_Howe")!, firstWeekday: 1)
        let lhStart = Self.ms(2026, 10, 4, 0, 0, 0, calendar: lordHowe)
        let lhEnd = Self.ms(2026, 10, 5, 0, 0, 0, calendar: lordHowe)
        #expect(lhEnd - lhStart == 23 * 3_600_000 + 1_800_000)
        let lhMatcher = DateFilterMatcher(ids: ["date:d-2026-10-04"], now: now, calendar: lordHowe)
        #expect(lhMatcher.matches(lhStart))
        #expect(lhMatcher.matches(lhEnd - 1))
        #expect(!lhMatcher.matches(lhEnd))

        // Midnight DST jump (America/Havana, 2026-03-08 jumps 00:00 -> 01:00): verify exact half-open boundaries.
        let havana = DateFilter.calendar(timeZone: TimeZone(identifier: "America/Havana")!, firstWeekday: 1)
        let havanaDayMatcher = DateFilterMatcher(ids: ["date:d-2026-03-08"], now: now, calendar: havana)
        let havanaStart = Int64(
            (havana.startOfDay(for: Self.date(2026, 3, 8, 12, calendar: havana)).timeIntervalSince1970 * 1000).rounded(
                .down))
        let havanaEnd = Int64(
            (havana.startOfDay(for: Self.date(2026, 3, 9, 12, calendar: havana)).timeIntervalSince1970 * 1000).rounded(
                .down))
        #expect(havanaEnd - havanaStart == 23 * 3_600_000)
        #expect(!havanaDayMatcher.matches(havanaStart - 1))
        #expect(havanaDayMatcher.matches(havanaStart))
        #expect(havanaDayMatcher.matches(havanaEnd - 1))
        #expect(!havanaDayMatcher.matches(havanaEnd))
    }

    @Test func weekStartRespectsLocaleAndRestoredWeekKeepsItsEncodedStart() {
        let now = Self.date(2026, 12, 12, calendar: Self.utcCalendar())
        let sunCal = Self.utcCalendar(firstWeekday: 1)
        let monCal = Self.utcCalendar(firstWeekday: 2)
        // 2016-01-01 is Friday; span to 2016-01-20 is 20 days -> Weeks.
        let ts = [Self.ms(2016, 1, 1, calendar: sunCal), Self.ms(2016, 1, 20, calendar: sunCal)]

        let sunWeeks = DateFilterBuckets(
            timestamps: ts, now: now, calendar: sunCal, locale: Locale(identifier: "en_US"))
        #expect(sunWeeks.granularity == .weeks)
        // Week containing Friday 2016-01-01 starting Sunday is Dec 27, 2015 – Jan 2, 2016.
        #expect(sunWeeks.offered.last?.id == "date:w-2015-12-27")
        #expect(sunWeeks.offered.last?.title == "Dec 27, 2015 – Jan 2, 2016")

        let monWeeks = DateFilterBuckets(
            timestamps: ts, now: now, calendar: monCal, locale: Locale(identifier: "en_GB"))
        #expect(monWeeks.granularity == .weeks)
        // Starting Monday is Dec 28, 2015 – Jan 3, 2016, day-first.
        #expect(monWeeks.offered.last?.id == "date:w-2015-12-28")
        #expect(monWeeks.offered.last?.title == "28 Dec 2015 – 3 Jan 2016")

        // A saved Sunday-anchored week still matches Dec 27..Jan 2 even when evaluated under a Monday-first calendar.
        let restored = DateFilterMatcher(ids: ["date:w-2015-12-27"], now: now, calendar: monCal)
        #expect(restored.matches(Self.ms(2015, 12, 27, 0, 0, 0, calendar: monCal)))
        #expect(restored.matches(Self.ms(2016, 1, 2, 23, 59, 59, calendar: monCal)))
        #expect(!restored.matches(Self.ms(2016, 1, 3, 0, 0, 0, calendar: monCal)))
    }

    @Test func todayAndYesterdayLabelsKeepConcreteCivilDate() {
        let cal = Self.utcCalendar()
        let dec12 = Self.date(2026, 12, 12, calendar: cal)
        let dec13 = Self.date(2026, 12, 13, calendar: cal)
        let ts = [Self.ms(2026, 12, 12, calendar: cal), Self.ms(2026, 12, 11, calendar: cal)]

        let onDec12 = DateFilterBuckets(timestamps: ts, now: dec12, calendar: cal, locale: Locale(identifier: "en_US"))
        #expect(onDec12.offered.map(\.title) == ["Today · Dec 12", "Yesterday · Dec 11"])
        #expect(onDec12.offered.map(\.id) == ["date:d-2026-12-12", "date:d-2026-12-11"])

        // The next day, the saved ID date:d-2026-12-12 still refers to Dec 12 (now labeled Yesterday · Dec 12).
        let period = DateFilterPeriod(id: "date:d-2026-12-12")
        #expect(period?.title(now: dec13, calendar: cal, locale: Locale(identifier: "en_US")) == "Yesterday · Dec 12")
    }

    // MARK: Legacy date compatibility, cross-folder Selected vs Missing, and overlaps

    @Test func legacyDateIDsPreserveEarlyJanuaryPrecedence() {
        let cal = Self.utcCalendar()
        let jan5 = Self.date(2026, 1, 5, calendar: cal)
        let dec28 = Self.ms(2025, 12, 28, calendar: cal)  // Within Previous 30 Days on Jan 5, 2026
        let nov15 = Self.ms(2025, 11, 15, calendar: cal)  // Outside Previous 30 Days -> legacy year-2025

        // Legacy year-2025 excludes Dec 28 (which belongs to previous-30), while new y-2025 covers all of 2025.
        let legacyYear = DateFilterMatcher(ids: ["date:year-2025"], now: jan5, calendar: cal)
        #expect(!legacyYear.matches(dec28))
        #expect(legacyYear.matches(nov15))

        let fullYear = DateFilterMatcher(ids: ["date:y-2025"], now: jan5, calendar: cal)
        #expect(fullYear.matches(dec28))
        #expect(fullYear.matches(nov15))

        // Legacy today stays rolling relative to `now`.
        let legacyToday = DateFilterMatcher(ids: ["date:today"], now: jan5, calendar: cal)
        #expect(legacyToday.matches(Self.ms(2026, 1, 5, 9, calendar: cal)))
        #expect(!legacyToday.matches(Self.ms(2026, 1, 4, 23, calendar: cal)))
    }

    @Test func crossFolderDateSelectionUsesSelectedAndMissingSectionsAccurately() {
        let cal = Self.utcCalendar()
        let now = Self.date(2026, 12, 12, calendar: cal)
        // Multi-year folder (2015, 2016, 2020) -> offered buckets are Years.
        let items = [
            Self.fact("jan_a.jpg", ms: Self.ms(2016, 1, 10, calendar: cal)),
            Self.fact("jan_b.jpg", ms: Self.ms(2016, 1, 20, calendar: cal)),
            Self.fact("jul.jpg", ms: Self.ms(2016, 7, 1, calendar: cal)),
            Self.fact("old.jpg", ms: Self.ms(2015, 5, 1, calendar: cal)),
            Self.fact("new.jpg", ms: Self.ms(2020, 3, 1, calendar: cal)),
        ]
        // Choose January 2016 (matches 2 items here) and February 2018 (matches 0 items here).
        let filters = PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01", "date:m-2018-02"]])
        let rows = filters.menu(.date, items: items, now: now, calendar: cal, locale: Locale(identifier: "en_US"))

        let janRow = rows.first { $0.value.id == "date:m-2016-01" }
        #expect(janRow?.section == .selected)
        #expect(janRow?.count == 2)
        #expect(janRow?.isChosen == true)

        let febRow = rows.first { $0.value.id == "date:m-2018-02" }
        #expect(febRow?.section == .missing)
        #expect(febRow?.count == 0)

        // When a typed name excludes both January 2016 items, January 2016 stays in .selected (it exists in folder!) with count 0.
        let onlyOld = items.map { $0.name == "old.jpg" }
        let narrowed = filters.menu(
            .date, items: items, counted: onlyOld, now: now, calendar: cal, locale: Locale(identifier: "en_US"))
        let narrowedJan = narrowed.first { $0.value.id == "date:m-2016-01" }
        #expect(narrowedJan?.section == .selected)
        #expect(narrowedJan?.count == 0)

        // Overlapping selection (January 2016 + 2016): counts are independent, list keeps each item once.
        let overlapping = PaneFilters(isShown: true, chosen: [.date: ["date:m-2016-01", "date:y-2016"]])
        let kept = overlapping.filter(
            items, facts: { $0 }, dateMatcher: overlapping.dateMatcher(now: now, calendar: cal))
        #expect(kept.map(\.name) == ["jan_a.jpg", "jan_b.jpg", "jul.jpg"])
    }

    @Test func malformedPeriodIDsAreRejectedAndFutureTokensRoundTripWithoutHiding() throws {
        #expect(DateFilterPeriod(id: "date:m-2026-13") == nil)
        #expect(DateFilterPeriod(id: "date:d-2026-02-29") == nil)  // 2026 is not a leap year
        #expect(DateFilterPeriod(id: "date:d-2026-04-31") == nil)
        #expect(DateFilterPeriod(id: "date:h-2026-01-01-24") == nil)
        #expect(DateFilterPeriod(id: "date:y-+2026") == nil)
        #expect(DateFilterPeriod(id: "date:bogus") == nil)
        #expect(DateFilterPeriod(id: "tag:green") == nil)

        // Timestamps outside civil years 1...9999 (including UTC year 9999 spilling into local year 10000 in UTC+14)
        // are treated as missing rather than producing unparseable bucket IDs.
        let plus14 = DateFilter.calendar(timeZone: TimeZone(secondsFromGMT: 14 * 3600)!)
        let dec31Year9999UTC: Int64 = 253_402_257_600_000  // 9999-12-31T12:00:00Z -> 10000-01-01T02:00+14
        let bceMs: Int64 = -62_167_219_200_000  // 0000-01-01 (1 BCE)
        let extremeBuckets = DateFilterBuckets(
            timestamps: [dec31Year9999UTC, bceMs], now: Self.date(2026, 12, 12, calendar: plus14), calendar: plus14)
        #expect(extremeBuckets.granularity == .none)
        #expect(extremeBuckets.offered.map(\.id) == ["date:date-none"])

        // Malformed known date IDs are dropped on decode and sanitize; unfamiliar future date tokens survive and do not
        // hide the folder when chosen alone.
        let json = #"{"isShown":true,"chosen":{"date":["date:d-2026-02-29","date:m-2026-13","date:q-2026-Q1"]}}"#
        let decoded = try JSONDecoder().decode(PaneFilters.self, from: Data(json.utf8))
        #expect(decoded.chosenIDs(.date) == ["date:q-2026-Q1"])
        let sanitized = try #require(
            PaneFilters.sanitize(try JSONDecoder().decode(JSONNode.self, from: Data(json.utf8))))
        #expect(sanitized.chosenIDs(.date) == ["date:q-2026-Q1"])
        let cal = Self.utcCalendar()
        let item = Self.fact("a.jpg", ms: Self.ms(2020, 5, 1, calendar: cal))
        #expect(decoded.keeps(item, matchers: [], dateMatcher: decoded.dateMatcher(now: Date(), calendar: cal)))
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
