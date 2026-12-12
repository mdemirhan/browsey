import Foundation

/// Which date of each item the filter bar's Date menu reads, in Browsey's field order.
public enum DateFilterField: String, CaseIterable, Codable, Hashable, Sendable {
    case modified
    case created
    case lastOpened
    case added
    case dateTaken

    /// The field's full name, as in the Date popover's picker and the List's columns.
    public var title: String {
        switch self {
        case .modified: "Date Modified"
        case .created: "Date Created"
        case .lastOpened: "Date Last Opened"
        case .added: "Date Added"
        case .dateTaken: "Date Taken"
        }
    }

    /// What an item without this date is called in the Date menu.
    public var missingTitle: String {
        switch self {
        case .modified, .created: "No Date"
        case .dateTaken: "No Date Taken"
        case .lastOpened: "Never Opened"
        case .added: "No Date Added"
        }
    }

    /// Whether reading this field requires off-main-thread work beyond what the folder listing already gives.
    public var isSlow: Bool {
        switch self {
        case .modified, .created, .added: false
        case .lastOpened, .dateTaken: true
        }
    }
}

/// The Date filter's shared rules: which times count as dates, and the calendar a pass works in.
public enum DateFilter {
    /// Earliest plausible millisecond timestamp (0001-01-02 UTC: stays in year 1 or later in every time zone).
    public static let earliestPlausibleMs: Int64 = -62_135_510_400_000
    /// Upper exclusive bound (9999-12-30 UTC: stays in year 9999 or earlier in every time zone).
    public static let pastLatestPlausibleMs: Int64 = 253_402_128_000_000

    public static func isPlausible(_ ms: Int64) -> Bool {
        ms >= earliestPlausibleMs && ms < pastLatestPlausibleMs
    }

    public static func plausible(_ ms: Int64?) -> Int64? {
        guard let ms, isPlausible(ms) else { return nil }
        return ms
    }

    /// The Gregorian calendar of a pass, in `timeZone`, as Finder's and the List's date groups use.
    public static func calendar(timeZone: TimeZone = .current) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        return calendar
    }

    /// When `day` starts in `calendar`, found from its noon, so a day whose midnight a clock change skips starts when
    /// it does.
    static func start(of day: CivilDay, in calendar: Calendar) -> Int64? {
        var noon = DateComponents()
        noon.year = day.year
        noon.month = day.month
        noon.day = day.day
        noon.hour = 12
        guard let midday = calendar.date(from: noon) else { return nil }
        return calendar.startOfDay(for: midday).epochMilliseconds64
    }

    /// Whether the Mac's region writes a day before its month, cached for `FormatLocale.current`.
    public static let currentWritesDayFirst = DateGroups.writesDayFirst(FormatLocale.current)
}

/// A day of the calendar: a year, a month and a day of it.
public struct CivilDay: Hashable, Comparable, Sendable {
    public let year: Int
    public let month: Int
    public let day: Int

    public init(year: Int, month: Int, day: Int) {
        self.year = year
        self.month = month
        self.day = day
    }

    /// The day `number` days after 1970-01-01, counted in the Gregorian calendar extended back.
    public init(number: Int) {
        // Howard Hinnant's civil_from_days.
        let z = number + 719_468
        let era = (z >= 0 ? z : z - 146_096) / 146_097
        let doe = z - era * 146_097
        let yoe = (doe - doe / 1_460 + doe / 36_524 - doe / 146_096) / 365
        let doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153
        let d = doy - (153 * mp + 2) / 5 + 1
        let m = mp < 10 ? mp + 3 : mp - 9
        self.init(year: yoe + era * 400 + (m <= 2 ? 1 : 0), month: m, day: d)
    }

    /// How many days after 1970-01-01 it is, counted in the Gregorian calendar extended back.
    public var number: Int {
        // Howard Hinnant's days_from_civil.
        let y = month <= 2 ? year - 1 : year
        let era = (y >= 0 ? y : y - 399) / 400
        let yoe = y - era * 400
        let doy = (153 * (month + (month > 2 ? -3 : 9)) + 2) / 5 + day - 1
        let doe = yoe * 365 + yoe / 4 - yoe / 100 + doy
        return era * 146_097 + doe - 719_468
    }

    public func adding(days: Int) -> CivilDay { CivilDay(number: number + days) }

    /// A day of a year from 1 to 9999 that the calendar has.
    /// Whether it is a day of the calendar: not one of the ten the change to the Gregorian calendar skipped, 5 to 14
    /// October 1582, as the system's calendar skips them.
    public var isValid: Bool {
        (1...9999).contains(year) && (1...12).contains(month) && day >= 1
            && day <= Self.days(inYear: year, month: month)
            && !(year == 1582 && month == 10 && (5...14).contains(day))
    }

    /// The days of a month as the calendar of the Date filter counts them: by the Julian rule before 1583, as the
    /// system's Gregorian calendar does there.
    public static func days(inYear year: Int, month: Int) -> Int {
        switch month {
        case 2:
            let leap = year < 1583 ? year % 4 == 0 : (year % 4 == 0 && year % 100 != 0) || year % 400 == 0
            return leap ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    /// Its weekday, 0 for Sunday to 6 for Saturday: in the Julian calendar before 15 October 1582, as the system's
    /// calendar has it.
    public var weekday: Int {
        if (year, month, day) < (1582, 10, 15) {
            // The Julian day number, by the Julian calendar's formula; integer division truncates, as it requires.
            let julianDay =
                367 * year - (7 * (year + 5001 + (month - 9) / 7)) / 4 + (275 * month) / 9 + day + 1_729_777
            return (julianDay + 1) % 7
        }
        // 1970-01-01 was a Thursday.
        return ((number % 7) + 7 + 4) % 7
    }

    public static func < (left: CivilDay, right: CivilDay) -> Bool {
        (left.year, left.month, left.day) < (right.year, right.month, right.day)
    }
}

/// Finds the day of a time in one calendar quickly: each month's day starts are asked of the calendar once, and a time's
/// day found among them, so a pass over a large folder makes no calendar call for each of its items. Used by one pass,
/// on one thread.
public final class CivilDayFinder {
    public let calendar: Calendar
    /// The zone's offset now: a time's day is guessed with it, then checked against the day's real start and end.
    private let guessOffsetMs: Int64
    /// The start of each day of each month asked about, by `year * 12 + month - 1`.
    private var monthStarts: [Int: [Int64?]] = [:]

    public init(calendar: Calendar, now: Date = Date()) {
        self.calendar = calendar
        guessOffsetMs = Int64(calendar.timeZone.secondsFromGMT(for: now)) * 1_000
    }

    /// The day `date` falls on.
    public func day(of date: Date) -> CivilDay { day(of: date.epochMilliseconds64) }

    /// From here on (1583, two days in, so in every zone) the calendar is the extended Gregorian one the fast way counts
    /// in; before it, the calendar is asked.
    private static let fastFromMs = Int64(CivilDay(year: 1583, month: 1, day: 3).number) * 86_400_000

    /// The day `ms` falls on.
    public func day(of ms: Int64) -> CivilDay {
        guard ms >= Self.fastFromMs else { return calendarDay(ms) }
        let (quotient, remainder) = (ms + guessOffsetMs).quotientAndRemainder(dividingBy: 86_400_000)
        var guess = CivilDay(number: Int(remainder < 0 ? quotient - 1 : quotient))
        // A zone's offset changes by hours at most, so the guess is a day or two out at worst; a calendar that isn't
        // the extended Gregorian one so far back (before 1582) is asked directly.
        for _ in 0..<4 {
            guard guess.isValid, let dayStart = start(of: guess) else { break }
            if ms < dayStart {
                guess = guess.adding(days: -1)
                continue
            }
            let next = guess.adding(days: 1)
            guard let end = next.isValid ? start(of: next) : DateFilter.pastLatestPlausibleMs else { break }
            if ms >= end {
                guess = next
                continue
            }
            return guess
        }
        return calendarDay(ms)
    }

    private func calendarDay(_ ms: Int64) -> CivilDay {
        let parts = calendar.dateComponents(
            [.year, .month, .day], from: Date(timeIntervalSince1970: Double(ms) / 1_000))
        return CivilDay(year: parts.year ?? 1970, month: parts.month ?? 1, day: parts.day ?? 1)
    }

    /// When `day` starts, from its month's starts, asked of the calendar the first time.
    public func start(of day: CivilDay) -> Int64? {
        let key = day.year * 12 + day.month - 1
        if let starts = monthStarts[key] { return starts[day.day - 1] }
        let count = CivilDay.days(inYear: day.year, month: day.month)
        let starts = (1...count).map {
            DateFilter.start(of: CivilDay(year: day.year, month: day.month, day: $0), in: calendar)
        }
        monthStarts[key] = starts
        return starts[day.day - 1]
    }
}

/// A period of the calendar the Date menu offers: a year, a month of it, or a day of that.
public enum CalendarPeriod: Hashable, Sendable {
    case year(Int)
    case month(year: Int, month: Int)
    case day(CivilDay)

    public var year: Int {
        switch self {
        case .year(let year), .month(let year, _): year
        case .day(let day): day.year
        }
    }

    /// The period it is part of: a month's year, a day's month; nil for a year.
    public var parent: CalendarPeriod? {
        switch self {
        case .year: nil
        case .month(let year, _): .year(year)
        case .day(let day): .month(year: day.year, month: day.month)
        }
    }

    /// Whether `day` is in it.
    public func contains(_ day: CivilDay) -> Bool {
        switch self {
        case .year(let year): day.year == year
        case .month(let year, let month): day.year == year && day.month == month
        case .day(let own): own == day
        }
    }

    /// Whether `other` is it or part of it.
    public func contains(_ other: CalendarPeriod) -> Bool {
        var period: CalendarPeriod? = other
        while let current = period {
            if current == self { return true }
            period = current.parent
        }
        return false
    }

    /// Coarser than `other`'s kind of period: a year than a month or a day, a month than a day.
    public func isCoarser(than other: CalendarPeriod) -> Bool { depth < other.depth }

    var depth: Int {
        switch self {
        case .year: 0
        case .month: 1
        case .day: 2
        }
    }

    /// Its part of a stored id: `y-2022`, `m-2022-06`, `d-2022-06-15`.
    var idBody: String {
        switch self {
        case .year(let year): "y-\(Self.padYear(year))"
        case .month(let year, let month): "m-\(Self.padYear(year))-\(Self.pad2(month))"
        case .day(let day): "d-\(Self.padYear(day.year))-\(Self.pad2(day.month))-\(Self.pad2(day.day))"
        }
    }

    /// The period an id's part names, only as `idBody` writes it, so an id read back is written back unchanged.
    init?(idBody body: Substring) {
        let parts = body.split(separator: "-", omittingEmptySubsequences: false)
        guard let kind = parts.first, parts.count >= 2 else { return nil }
        var values: [Int] = []
        for part in parts.dropFirst() {
            guard let value = Self.unsigned(part) else { return nil }
            values.append(value)
        }
        let period: CalendarPeriod
        switch (kind, values.count) {
        case ("y", 1): period = .year(values[0])
        case ("m", 2): period = .month(year: values[0], month: values[1])
        case ("d", 3): period = .day(CivilDay(year: values[0], month: values[1], day: values[2]))
        default: return nil
        }
        let valid =
            switch period {
            case .year(let year): (1...9999).contains(year)
            case .month(let year, let month): (1...9999).contains(year) && (1...12).contains(month)
            case .day(let day): day.isValid
            }
        guard valid, period.idBody == body else { return nil }
        self = period
    }

    private static func unsigned(_ text: Substring) -> Int? {
        guard !text.isEmpty, text.count <= 4, text.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        return Int(text)
    }

    private static func pad2(_ value: Int) -> String { value < 10 ? "0\(value)" : "\(value)" }

    private static func padYear(_ value: Int) -> String {
        let text = String(value)
        return String(repeating: "0", count: max(0, 4 - text.count)) + text
    }
}

/// The rolling spans of Finder's date groups, counted in days back from today: Today, Yesterday, the six days before
/// that, and the 23 before those.
public enum RecentPeriod: String, CaseIterable, Hashable, Sendable {
    case today
    case yesterday
    case previous7 = "previous-7"
    case previous30 = "previous-30"

    public var title: String {
        switch self {
        case .today: "Today"
        case .yesterday: "Yesterday"
        case .previous7: "Previous 7 Days"
        case .previous30: "Previous 30 Days"
        }
    }

    /// The span a day `daysAgo` days before today is in; nil for a day before them, or after today.
    public static func of(daysAgo: Int) -> RecentPeriod? {
        switch daysAgo {
        case 0: .today
        case 1: .yesterday
        case 2...7: .previous7
        case 8...30: .previous30
        default: nil
        }
    }
}

/// What a value stored in the pane's chosen dates (`PaneFilters.chosen[.date]`) means.
///
/// A calendar period is a rule: in, or out (an exception, `date:not-m-2022-06`). An item's day falls in a year, a month
/// of it and a day; the deepest rule among those three decides, and none means out. So "2022 except June" is two rules
/// and means the same in every folder. The Recent spans, the items without the date and 3.x's other groups are choices
/// of their own beside the rules.
public enum DateChoice: Hashable, Sendable {
    /// The items without the date.
    case missing
    case recent(RecentPeriod)
    /// A 3.x group other than the Recent spans (`future`, `month-3` for this year's March, `year-2021`), matched as 3.x
    /// grouped it.
    case legacy(String)
    case period(CalendarPeriod, included: Bool)

    private static let prefix = FilterGroup.date.idPrefix

    public init?(id: String) {
        guard id.hasPrefix(Self.prefix) else { return nil }
        let body = id.dropFirst(Self.prefix.count)
        if body == "date-none" {
            self = .missing
        } else if let recent = RecentPeriod(rawValue: String(body)) {
            self = .recent(recent)
        } else if body == "future" || Self.isLegacyMonth(body) || Self.isLegacyYear(body) {
            self = .legacy(String(body))
        } else if body.hasPrefix("not-"), let period = CalendarPeriod(idBody: body.dropFirst(4)) {
            self = .period(period, included: false)
        } else if let period = CalendarPeriod(idBody: body) {
            self = .period(period, included: true)
        } else {
            return nil
        }
    }

    public var id: String {
        switch self {
        case .missing: Self.prefix + "date-none"
        case .recent(let recent): Self.prefix + recent.rawValue
        case .legacy(let key): Self.prefix + key
        case .period(let period, let included): Self.prefix + (included ? "" : "not-") + period.idBody
        }
    }

    /// 3.x's `month-N`, N from 1 to 12 as 3.x wrote it.
    private static func isLegacyMonth(_ body: Substring) -> Bool {
        guard body.hasPrefix("month-"), let month = Int(body.dropFirst(6)) else { return false }
        return (1...12).contains(month) && body == "month-\(month)"
    }

    /// 3.x's `year-YYYY`.
    private static func isLegacyYear(_ body: Substring) -> Bool {
        guard body.hasPrefix("year-"), let year = Int(body.dropFirst(5)) else { return false }
        return (1...9999).contains(year) && body == "year-\(year)"
    }
}

/// The chosen dates, made ready for a pass over a folder's items: whether an item's date is chosen. A choice that isn't
/// understood matches nothing; with only such choices, nothing is filtered by date (`choosesAny` is false).
public final class DateSelection {
    public let finder: CivilDayFinder
    public let today: CivilDay
    private let missing: Bool
    private let recent: Set<RecentPeriod>
    private let legacyKeys: Set<String>
    private let legacyGroups: DateGroups?
    /// The calendar rules: in (true) or out (false).
    public let rules: [CalendarPeriod: Bool]
    /// A choice this build understands is made.
    public let choosesAny: Bool

    public init(ids: [String], now: Date, finder: CivilDayFinder) {
        self.finder = finder
        today = finder.day(of: now.epochMilliseconds64)
        var missing = false
        var recent = Set<RecentPeriod>()
        var legacy = Set<String>()
        var rules: [CalendarPeriod: Bool] = [:]
        for id in ids {
            switch DateChoice(id: id) {
            case .missing?: missing = true
            case .recent(let span)?: recent.insert(span)
            case .legacy(let key)?: legacy.insert(key)
            case .period(let period, let included)?: rules[period] = included
            case nil: continue
            }
        }
        self.missing = missing
        self.recent = recent
        legacyKeys = legacy
        legacyGroups = legacy.isEmpty ? nil : DateGroups(now: now, calendar: finder.calendar)
        self.rules = rules
        choosesAny = missing || !recent.isEmpty || !legacy.isEmpty || rules.values.contains(true)
    }

    /// Whether an item dated `ms` is chosen; with no choice understood, every item is.
    public func matches(_ ms: Int64?) -> Bool {
        guard choosesAny else { return true }
        guard let ms = DateFilter.plausible(ms) else { return missing }
        if let legacyGroups, legacyKeys.contains(legacyGroups.key(milliseconds: ms, missing: "").group.id) {
            return true
        }
        let day = finder.day(of: ms)
        if !recent.isEmpty, let span = RecentPeriod.of(daysAgo: today.number - day.number), recent.contains(span) {
            return true
        }
        return isIncluded(day)
    }

    /// Whether the calendar rules put `day` in: the deepest rule over it decides.
    public func isIncluded(_ day: CivilDay) -> Bool { Self.isIncluded(day, rules: rules) }

    /// Whether the rules of the periods `period` is part of (not its own) put it in.
    public func inheritsIncluded(_ period: CalendarPeriod) -> Bool { Self.inheritsIncluded(period, rules: rules) }

    /// Whether `rules` put `day` in: the deepest rule over it decides, and none means out.
    public static func isIncluded(_ day: CivilDay, rules: [CalendarPeriod: Bool]) -> Bool {
        guard !rules.isEmpty else { return false }
        if let rule = rules[.day(day)] { return rule }
        if let rule = rules[.month(year: day.year, month: day.month)] { return rule }
        return rules[.year(day.year)] ?? false
    }

    /// Whether the rules of the periods `period` is part of (not its own) put it in.
    public static func inheritsIncluded(_ period: CalendarPeriod, rules: [CalendarPeriod: Bool]) -> Bool {
        var above = period.parent
        while let current = above {
            if let rule = rules[current] { return rule }
            above = current.parent
        }
        return false
    }

    /// The nearest period above `period` whose rule puts it in; nil when an exception comes first, or none.
    public static func includingPeriod(above period: CalendarPeriod, rules: [CalendarPeriod: Bool]) -> CalendarPeriod? {
        var above = period.parent
        while let current = above {
            if let rule = rules[current] { return rule ? current : nil }
            above = current.parent
        }
        return nil
    }

    /// The 3.x group an item dated `ms` falls in, when such groups are chosen.
    public func legacyKey(_ ms: Int64?) -> String? {
        guard let legacyGroups, let ms = DateFilter.plausible(ms) else { return nil }
        return legacyGroups.key(milliseconds: ms, missing: "").group.id
    }
}

/// The Date menu of one folder: the days its items' dates fall on, the Recent spans that hold items, the calendar's
/// periods as a tree whose top level is picked from how many periods hold items, and the words of each.
public struct DateFilterTree {
    public enum Level: Sendable, Equatable {
        case days
        case months
        case years
    }

    /// The top level: Days when the items' dates fall on 14 days or fewer, else Months when in 18 months or fewer, else
    /// Years; nil when no item has the date.
    public let level: Level?
    /// The day of each item, in the items' order; nil for an item without the date.
    public let itemDays: [CivilDay?]
    public let today: CivilDay
    /// The rows of the top level, newest first.
    public let roots: [CalendarPeriod]
    /// The Recent spans that hold items, in their order.
    public let recent: [RecentPeriod]
    /// Some item has no date.
    public let hasMissing: Bool
    /// The days items fall on, newest first, by month; the months, newest first, by year.
    private let daysByMonth: [Int: [CivilDay]]
    private let monthsByYear: [Int: [Int]]
    private let thisYear: Int
    private let dayFirst: Bool
    /// Whether the top level's months are named with their year: when they aren't all this year's.
    private let monthsWithYear: Bool

    public static let daysAtMost = 14
    public static let monthsAtMost = 18

    public init(timestamps: [Int64?], now: Date, finder: CivilDayFinder, locale: Locale = FormatLocale.current) {
        let today = finder.day(of: now.epochMilliseconds64)
        self.today = today
        thisYear = today.year
        dayFirst = locale == FormatLocale.current ? DateFilter.currentWritesDayFirst : DateGroups.writesDayFirst(locale)
        var itemDays: [CivilDay?] = []
        itemDays.reserveCapacity(timestamps.count)
        var days = Set<CivilDay>()
        var recent = Set<RecentPeriod>()
        var hasMissing = false
        for ms in timestamps {
            guard let ms = DateFilter.plausible(ms) else {
                itemDays.append(nil)
                hasMissing = true
                continue
            }
            let day = finder.day(of: ms)
            itemDays.append(day)
            if days.insert(day).inserted, let span = RecentPeriod.of(daysAgo: today.number - day.number) {
                recent.insert(span)
            }
        }
        self.itemDays = itemDays
        self.hasMissing = hasMissing
        self.recent = RecentPeriod.allCases.filter { recent.contains($0) }
        var daysByMonth: [Int: [CivilDay]] = [:]
        for day in days { daysByMonth[Self.monthKey(day.year, day.month), default: []].append(day) }
        for key in daysByMonth.keys { daysByMonth[key]?.sort(by: >) }
        var monthsByYear: [Int: [Int]] = [:]
        for key in daysByMonth.keys { monthsByYear[key / 12, default: []].append(key % 12 + 1) }
        for year in monthsByYear.keys { monthsByYear[year]?.sort(by: >) }
        self.daysByMonth = daysByMonth
        self.monthsByYear = monthsByYear
        let level: Level?
        if days.isEmpty {
            level = nil
        } else if days.count <= Self.daysAtMost {
            level = .days
        } else if daysByMonth.count <= Self.monthsAtMost {
            level = .months
        } else {
            level = .years
        }
        self.level = level
        switch level {
        case .days?: roots = days.sorted(by: >).map { .day($0) }
        case .months?:
            roots = daysByMonth.keys.sorted(by: >).map { .month(year: $0 / 12, month: $0 % 12 + 1) }
        case .years?: roots = monthsByYear.keys.sorted(by: >).map { .year($0) }
        case nil: roots = []
        }
        monthsWithYear = level == .months && roots.contains { $0.year != today.year }
    }

    private static func monthKey(_ year: Int, _ month: Int) -> Int { year * 12 + month - 1 }

    /// The rows `period` opens to: a year's months, a month's days; a level of one row is passed through (a year of one
    /// month opens to that month's days), and a period of one day opens to nothing.
    public func children(of period: CalendarPeriod) -> [CalendarPeriod] {
        switch period {
        case .year(let year):
            let months = monthsByYear[year] ?? []
            if months.count >= 2 { return months.map { .month(year: year, month: $0) } }
            guard let only = months.first else { return [] }
            return children(of: .month(year: year, month: only))
        case .month(let year, let month):
            let days = daysByMonth[Self.monthKey(year, month)] ?? []
            return days.count >= 2 ? days.map { .day($0) } : []
        case .day:
            return []
        }
    }

    /// The days items fall on in `period`, newest first.
    public func days(in period: CalendarPeriod) -> [CivilDay] {
        switch period {
        case .year(let year):
            return (monthsByYear[year] ?? []).flatMap { daysByMonth[Self.monthKey(year, $0)] ?? [] }
        case .month(let year, let month):
            return daysByMonth[Self.monthKey(year, month)] ?? []
        case .day(let day):
            return daysByMonth[Self.monthKey(day.year, day.month)]?.contains(day) == true ? [day] : []
        }
    }

    /// The Recent span `day` is in.
    public func recentPeriod(of day: CivilDay) -> RecentPeriod? { RecentPeriod.of(daysAgo: today.number - day.number) }

    /// A row's words: a year "2022"; a month "January", with its year at the top level when not every month there is
    /// this year's; a day "Sat, Jan 29", with its year at the top level when it isn't this year.
    public func rowTitle(_ period: CalendarPeriod, atTop: Bool) -> String {
        switch period {
        case .year(let year): return String(year)
        case .month(let year, let month):
            let name = DateGroups.monthNames[month - 1]
            return atTop && monthsWithYear ? "\(name) \(year)" : name
        case .day(let day):
            return Self.dayTitle(day, withYear: atTop && day.year != thisYear, dayFirst: dayFirst)
        }
    }

    /// A period's words on their own (Selected, Not in This Folder, the bar's button): with its year when it isn't
    /// this year.
    public static func title(
        _ period: CalendarPeriod, now: Date, calendar: Calendar, locale: Locale = FormatLocale.current
    ) -> String {
        let thisYear = calendar.component(.year, from: now)
        let dayFirst =
            locale == FormatLocale.current ? DateFilter.currentWritesDayFirst : DateGroups.writesDayFirst(locale)
        switch period {
        case .year(let year): return String(year)
        case .month(let year, let month):
            let name = DateGroups.monthNames[month - 1]
            return year == thisYear ? name : "\(name) \(year)"
        case .day(let day): return dayTitle(day, withYear: day.year != thisYear, dayFirst: dayFirst)
        }
    }

    /// An exception's words under the period it is taken out of: what that period's words don't already say.
    public static func title(
        _ period: CalendarPeriod, under parent: CalendarPeriod, dayFirst: Bool = DateFilter.currentWritesDayFirst
    ) -> String {
        switch period {
        case .year(let year): return String(year)
        case .month(_, let month): return DateGroups.monthNames[month - 1]
        case .day(let day): return dayTitle(day, withYear: false, dayFirst: dayFirst)
        }
    }

    static func dayTitle(_ day: CivilDay, withYear: Bool, dayFirst: Bool) -> String {
        let month = DateGroups.shortMonthNames[day.month - 1]
        let weekday = DayGroups.shortWeekdayNames[day.weekday]
        let title = dayFirst ? "\(weekday) \(day.day) \(month)" : "\(weekday), \(month) \(day.day)"
        guard withYear else { return title }
        return dayFirst ? "\(title) \(day.year)" : "\(title), \(day.year)"
    }
}
