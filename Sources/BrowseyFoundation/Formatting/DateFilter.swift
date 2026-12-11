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
        case .modified, .created, .dateTaken: "No Date"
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

/// Shared timestamp validity and calendar helpers for the Date filter.
public enum DateFilter {
    /// Earliest plausible millisecond timestamp (0001-01-02 UTC: stays in year >= 1 CE in every time zone, preserving
    /// epoch 0 and all ordinary pre-1970 dates while avoiding BCE era mismatches).
    public static let earliestPlausibleMs: Int64 = -62_135_510_400_000
    /// Upper exclusive bound (9999-12-30 UTC: stays in year <= 9999 in every time zone so every offered bucket parses).
    public static let pastLatestPlausibleMs: Int64 = 253_402_128_000_000

    public static func isPlausible(_ ms: Int64) -> Bool {
        ms >= earliestPlausibleMs && ms < pastLatestPlausibleMs
    }

    public static func plausible(_ ms: Int64?) -> Int64? {
        guard let ms, isPlausible(ms) else { return nil }
        return ms
    }

    /// A concrete Gregorian calendar pinned to a fixed time zone and the Mac's first weekday for one pass.
    public static func calendar(
        timeZone: TimeZone = .current, firstWeekday: Int = Calendar.autoupdatingCurrent.firstWeekday
    ) -> Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = timeZone
        calendar.firstWeekday = firstWeekday
        return calendar
    }

    /// Fixed UTC Gregorian calendar used for pure civil-date arithmetic without DST distortion.
    fileprivate static let utcGregorian: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }()

    /// Whether `locale` formats hours on a 24-hour clock.
    public static func uses24HourClock(_ locale: Locale) -> Bool {
        let pattern = DateFormatter.dateFormat(fromTemplate: "j", options: 0, locale: locale) ?? "h a"
        return pattern.contains("H") || pattern.contains("k")
    }

    /// Cached for `FormatLocale.current`.
    fileprivate static let currentUses24HourClock = uses24HourClock(FormatLocale.current)
    fileprivate static let currentWritesDayFirst = DateGroups.writesDayFirst(FormatLocale.current)

    /// Returns whether `(year, month, day)` is a valid Gregorian CE civil date in `1...9999`.
    fileprivate static func isValidCivilDate(year: Int, month: Int, day: Int) -> Bool {
        guard (1...9999).contains(year), (1...12).contains(month), (1...31).contains(day) else { return false }
        var comps = DateComponents()
        comps.year = year
        comps.month = month
        comps.day = day
        comps.hour = 12
        guard let date = utcGregorian.date(from: comps) else { return false }
        let check = utcGregorian.dateComponents([.year, .month, .day], from: date)
        return check.year == year && check.month == month && check.day == day
    }

    /// Adds `days` civil days to a validated `(year, month, day)` tuple.
    fileprivate static func addingCivilDays(_ days: Int, to date: (year: Int, month: Int, day: Int)) -> (
        year: Int, month: Int, day: Int
    ) {
        var comps = DateComponents()
        comps.year = date.year
        comps.month = date.month
        comps.day = date.day
        comps.hour = 12
        guard let base = utcGregorian.date(from: comps),
            let shifted = utcGregorian.date(byAdding: .day, value: days, to: base)
        else { return date }
        let parts = utcGregorian.dateComponents([.year, .month, .day], from: shifted)
        return (parts.year ?? date.year, parts.month ?? date.month, parts.day ?? date.day)
    }

    /// Inclusive number of civil days between two ordered `(year, month, day)` tuples.
    fileprivate static func inclusiveCivilDays(
        from start: (year: Int, month: Int, day: Int), to end: (year: Int, month: Int, day: Int)
    ) -> Int {
        var a = DateComponents()
        a.year = start.year
        a.month = start.month
        a.day = start.day
        a.hour = 12
        var b = DateComponents()
        b.year = end.year
        b.month = end.month
        b.day = end.day
        b.hour = 12
        guard let da = utcGregorian.date(from: a), let db = utcGregorian.date(from: b),
            let diff = utcGregorian.dateComponents([.day], from: da, to: db).day
        else { return 1 }
        return max(1, diff + 1)
    }

    /// Weekday index (1 = Sunday ... 7 = Saturday) of a Gregorian civil date.
    fileprivate static func weekday(of date: (year: Int, month: Int, day: Int)) -> Int {
        var comps = DateComponents()
        comps.year = date.year
        comps.month = date.month
        comps.day = date.day
        comps.hour = 12
        guard let d = utcGregorian.date(from: comps) else { return 1 }
        return utcGregorian.component(.weekday, from: d)
    }

    /// Start-of-day millisecond timestamp for a civil date in `calendar`, immune to midnight DST transitions.
    fileprivate static func startOfCivilDayMs(
        year: Int, month: Int, day: Int, in calendar: Calendar
    ) -> Int64? {
        var noon = DateComponents()
        noon.year = year
        noon.month = month
        noon.day = day
        noon.hour = 12
        guard let midday = calendar.date(from: noon) else { return nil }
        return calendar.startOfDay(for: midday).epochMilliseconds64
    }
}

/// A self-contained date period stored in `PaneFilters.chosen[.date]`.
///
/// New absolute periods use distinct prefixes (`y-`, `m-`, `w-`, `d-`, `h-`) so they never collide with legacy
/// `DateGroups` IDs (`today`, `yesterday`, `previous-7`, `previous-30`, `future`, `month-N`, `year-YYYY`), whose
/// rolling-precedence semantics are preserved verbatim for saved 3.x state files.
public enum DateFilterPeriod: Hashable, Sendable {
    case none
    case year(Int)
    case month(year: Int, month: Int)
    case week(year: Int, month: Int, day: Int)
    case day(year: Int, month: Int, day: Int)
    case hour(year: Int, month: Int, day: Int, hour: Int)
    /// Legacy 3.x `DateGroups` id suffix (`today`, `yesterday`, `previous-7`, `previous-30`, `future`, `month-N`, `year-YYYY`).
    case legacy(String)

    public var id: String {
        switch self {
        case .none:
            return FilterGroup.date.idPrefix + "date-none"
        case .year(let y):
            return FilterGroup.date.idPrefix + "y-\(Self.padYear(y))"
        case .month(let y, let m):
            return FilterGroup.date.idPrefix + "m-\(Self.padYear(y))-\(Self.pad2(m))"
        case .week(let y, let m, let d):
            return FilterGroup.date.idPrefix + "w-\(Self.padYear(y))-\(Self.pad2(m))-\(Self.pad2(d))"
        case .day(let y, let m, let d):
            return FilterGroup.date.idPrefix + "d-\(Self.padYear(y))-\(Self.pad2(m))-\(Self.pad2(d))"
        case .hour(let y, let m, let d, let h):
            return FilterGroup.date.idPrefix + "h-\(Self.padYear(y))-\(Self.pad2(m))-\(Self.pad2(d))-\(Self.pad2(h))"
        case .legacy(let key):
            return FilterGroup.date.idPrefix + key
        }
    }

    public init?(id: String) {
        guard id.hasPrefix(FilterGroup.date.idPrefix) else { return nil }
        let body = String(id.dropFirst(FilterGroup.date.idPrefix.count))
        if body == "date-none" {
            self = .none
            return
        }
        if body.hasPrefix("y-") {
            guard let y = Self.parseUnsignedInt(body.dropFirst(2)), (1...9999).contains(y) else { return nil }
            self = .year(y)
            return
        }
        if body.hasPrefix("m-") {
            guard let parts = Self.parseYearAndRest(String(body.dropFirst(2)), count: 1),
                DateFilter.isValidCivilDate(year: parts.year, month: parts.rest[0], day: 1)
            else { return nil }
            self = .month(year: parts.year, month: parts.rest[0])
            return
        }
        if body.hasPrefix("w-") {
            guard let parts = Self.parseYearAndRest(String(body.dropFirst(2)), count: 2),
                DateFilter.isValidCivilDate(year: parts.year, month: parts.rest[0], day: parts.rest[1])
            else { return nil }
            self = .week(year: parts.year, month: parts.rest[0], day: parts.rest[1])
            return
        }
        if body.hasPrefix("d-") {
            guard let parts = Self.parseYearAndRest(String(body.dropFirst(2)), count: 2),
                DateFilter.isValidCivilDate(year: parts.year, month: parts.rest[0], day: parts.rest[1])
            else { return nil }
            self = .day(year: parts.year, month: parts.rest[0], day: parts.rest[1])
            return
        }
        if body.hasPrefix("h-") {
            guard let parts = Self.parseYearAndRest(String(body.dropFirst(2)), count: 3),
                DateFilter.isValidCivilDate(year: parts.year, month: parts.rest[0], day: parts.rest[1]),
                (0...23).contains(parts.rest[2])
            else { return nil }
            self = .hour(year: parts.year, month: parts.rest[0], day: parts.rest[1], hour: parts.rest[2])
            return
        }
        // Legacy 3.x IDs from `DateGroups`.
        if body == "today" || body == "yesterday" || body == "previous-7" || body == "previous-30" || body == "future" {
            self = .legacy(body)
            return
        }
        if body.hasPrefix("month-"), let m = Self.parseUnsignedInt(body.dropFirst(6)), (1...12).contains(m) {
            self = .legacy("month-\(m)")
            return
        }
        if body.hasPrefix("year-"), let y = Self.parseUnsignedInt(body.dropFirst(5)), (1...9999).contains(y) {
            self = .legacy("year-\(y)")
            return
        }
        return nil
    }

    /// Whether `id` uses one of the known date-period formats (valid or malformed).
    public static func isKnownFormat(_ id: String) -> Bool {
        guard id.hasPrefix(FilterGroup.date.idPrefix) else { return false }
        let body = id.dropFirst(FilterGroup.date.idPrefix.count)
        return body == "date-none" || body == "today" || body == "yesterday" || body == "previous-7"
            || body == "previous-30" || body == "future"
            || body.hasPrefix("y-") || body.hasPrefix("m-") || body.hasPrefix("w-") || body.hasPrefix("d-")
            || body.hasPrefix("h-") || body.hasPrefix("month-") || body.hasPrefix("year-")
    }

    /// Canonicalizes valid known date IDs, drops malformed known-format IDs (such as `date:d-2026-02-29`), and
    /// preserves unfamiliar future `date:` representations on round-trip.
    public static func sanitizeIDs(_ ids: [String]) -> [String] {
        var out: [String] = []
        func appendUnique(_ id: String) {
            if !out.contains(id) { out.append(id) }
        }
        for id in ids where id.hasPrefix(FilterGroup.date.idPrefix) {
            if let period = DateFilterPeriod(id: id) {
                appendUnique(period.id)
            } else if !isKnownFormat(id) {
                appendUnique(id)
            }
        }
        return out
    }

    /// Formats a human-readable title for this period using `FormatLocale` conventions (English month/weekday names,
    /// region day order and 12/24-hour clock).
    ///
    /// - `includeYear`: forces the year on months/weeks/days even when in `thisYear` (e.g., when a folder crosses a
    ///   year boundary or when displaying a restored choice outside its originating folder).
    /// - `includeDateOnHour`: includes the calendar date before the hour (true for bar buttons, Selected, Missing, and
    ///   restored titles; false inside a single-day folder's own hour list).
    public func title(
        now: Date, calendar: Calendar, locale: Locale = FormatLocale.current, missingTitle: String = "No Date",
        includeYear: Bool = false, includeDateOnHour: Bool = true
    ) -> String {
        let dayFirst =
            locale == FormatLocale.current ? DateFilter.currentWritesDayFirst : DateGroups.writesDayFirst(locale)
        let clock24 =
            locale == FormatLocale.current ? DateFilter.currentUses24HourClock : DateFilter.uses24HourClock(locale)
        let todayParts = calendar.dateComponents([.year, .month, .day], from: now)
        let thisYear = todayParts.year ?? 2000
        let todayTuple = (thisYear, todayParts.month ?? 1, todayParts.day ?? 1)
        let yesterdayTuple = DateFilter.addingCivilDays(-1, to: todayTuple)

        switch self {
        case .none:
            return missingTitle
        case .year(let y):
            return String(y)
        case .month(let y, let m):
            let name = DateGroups.monthNames[max(1, min(12, m)) - 1]
            return (y != thisYear || includeYear) ? "\(name) \(y)" : name
        case .week(let y, let m, let d):
            let start = (y, m, d)
            let end = DateFilter.addingCivilDays(6, to: start)
            return Self.weekTitle(
                start: start, end: end, thisYear: thisYear, includeYear: includeYear, dayFirst: dayFirst)
        case .day(let y, let m, let d):
            let dayTuple = (y, m, d)
            let monthName = DateGroups.shortMonthNames[max(1, min(12, m)) - 1]
            let shortDate = dayFirst ? "\(d) \(monthName)" : "\(monthName) \(d)"
            if dayTuple == todayTuple { return "Today · \(shortDate)" }
            if dayTuple == yesterdayTuple { return "Yesterday · \(shortDate)" }
            let weekday = DayGroups.shortWeekdayNames[max(1, min(7, DateFilter.weekday(of: dayTuple))) - 1]
            var label = dayFirst ? "\(weekday) \(d) \(monthName)" : "\(weekday), \(monthName) \(d)"
            if y != thisYear || includeYear { label += dayFirst ? " \(y)" : ", \(y)" }
            return label
        case .hour(let y, let m, let d, let h):
            let hourText = Self.hourTitle(h, clock24: clock24)
            guard includeDateOnHour else { return hourText }
            let monthName = DateGroups.shortMonthNames[max(1, min(12, m)) - 1]
            let showYear = y != thisYear || includeYear
            let datePart: String
            if dayFirst {
                datePart = showYear ? "\(d) \(monthName) \(y)" : "\(d) \(monthName)"
            } else {
                datePart = showYear ? "\(monthName) \(d), \(y)" : "\(monthName) \(d)"
            }
            return "\(datePart), \(hourText)"
        case .legacy(let key):
            switch key {
            case "today": return "Today"
            case "yesterday": return "Yesterday"
            case "previous-7": return "Previous 7 Days"
            case "previous-30": return "Previous 30 Days"
            case "future": return "Future"
            default:
                if key.hasPrefix("month-"), let m = Int(key.dropFirst(6)), (1...12).contains(m) {
                    return DateGroups.monthNames[m - 1]
                }
                if key.hasPrefix("year-") { return String(key.dropFirst(5)) }
                return key
            }
        }
    }

    private static func hourTitle(_ hour: Int, clock24: Bool) -> String {
        if clock24 { return "\(pad2(hour)):00" }
        switch hour {
        case 0: return "12 AM"
        case 1...11: return "\(hour) AM"
        case 12: return "12 PM"
        default: return "\(hour - 12) PM"
        }
    }

    private static func weekTitle(
        start: (year: Int, month: Int, day: Int), end: (year: Int, month: Int, day: Int),
        thisYear: Int, includeYear: Bool, dayFirst: Bool
    ) -> String {
        let startMonth = DateGroups.shortMonthNames[max(1, min(12, start.month)) - 1]
        let endMonth = DateGroups.shortMonthNames[max(1, min(12, end.month)) - 1]
        if start.year != end.year {
            if dayFirst {
                return "\(start.day) \(startMonth) \(start.year) – \(end.day) \(endMonth) \(end.year)"
            }
            return "\(startMonth) \(start.day), \(start.year) – \(endMonth) \(end.day), \(end.year)"
        }
        let showYear = start.year != thisYear || includeYear
        let base: String
        if start.month == end.month {
            base = dayFirst ? "\(start.day)–\(end.day) \(startMonth)" : "\(startMonth) \(start.day)–\(end.day)"
        } else {
            base =
                dayFirst
                ? "\(start.day) \(startMonth) – \(end.day) \(endMonth)"
                : "\(startMonth) \(start.day) – \(endMonth) \(end.day)"
        }
        guard showYear else { return base }
        return dayFirst ? "\(base) \(start.year)" : "\(base), \(start.year)"
    }

    private static func pad2(_ value: Int) -> String {
        value < 10 && value >= 0 ? "0\(value)" : "\(value)"
    }

    private static func padYear(_ value: Int) -> String {
        if value < 0 { return "-\(padYear(-value))" }
        return String(format: "%04d", value)
    }

    /// Parses strictly ASCII unsigned digits (rejecting `+`, `-`, spaces).
    private static func parseUnsignedInt<S: StringProtocol>(_ text: S) -> Int? {
        guard !text.isEmpty, text.utf8.allSatisfy({ $0 >= 48 && $0 <= 57 }) else { return nil }
        return Int(text)
    }

    /// Parses `<year>-<part1>-...` with strictly unsigned ASCII digit components.
    private static func parseYearAndRest(_ text: String, count: Int) -> (year: Int, rest: [Int])? {
        let pieces = text.split(separator: "-", omittingEmptySubsequences: false)
        guard pieces.count == count + 1, let year = parseUnsignedInt(pieces[0]) else { return nil }
        var rest: [Int] = []
        rest.reserveCapacity(count)
        for piece in pieces.dropFirst() {
            guard let n = parseUnsignedInt(piece) else { return nil }
            rest.append(n)
        }
        return (year, rest)
    }
}

/// Compiled predicates for chosen date filter IDs in one `(now, calendar, locale)` pass.
///
/// Matches by actual half-open local calendar interval `[startMs, endMs)` (and civil clock hour for `.hour`, covering
/// both occurrences of a DST fall-back repeated hour without dropping items), so a period chosen in one folder
/// continues to filter accurately in folders with different granularity.
public struct DateFilterMatcher: Sendable {
    private enum Compiled: Sendable {
        case none
        case interval(start: Int64, end: Int64)
        case hour(dayStart: Int64, dayEnd: Int64, hour: Int)
        case legacy(String)
        case never
    }

    private let calendar: Calendar
    private let legacyGroups: DateGroups?
    private let compiledByID: [String: Compiled]
    private let allCompiled: [Compiled]

    public init(
        ids: [String], now: Date, calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) {
        self.calendar = calendar
        var needsLegacy = false
        var map: [String: Compiled] = [:]
        var list: [Compiled] = []
        list.reserveCapacity(ids.count)
        for id in ids {
            let compiled = Self.compile(id: id, calendar: calendar, needsLegacy: &needsLegacy)
            map[id] = compiled
            if case .never = compiled { continue }
            list.append(compiled)
        }
        self.legacyGroups = needsLegacy ? DateGroups(now: now, calendar: calendar, locale: locale) : nil
        self.compiledByID = map
        self.allCompiled = list
    }

    public var isEmpty: Bool { allCompiled.isEmpty }

    /// Whether `ms` matches ANY compiled date filter ID (OR semantics). If every stored ID is an unrecognized future
    /// representation (`allCompiled` has no active known predicates), returns true so unfamiliar future state does not
    /// hide every item in the folder.
    public func matches(_ ms: Int64?) -> Bool {
        guard !allCompiled.isEmpty else { return true }
        let valid = DateFilter.plausible(ms)
        return allCompiled.contains { evaluate($0, validMs: valid) }
    }

    /// Whether `ms` matches a specific date filter ID.
    public func matches(id: String, ms: Int64?) -> Bool {
        guard let compiled = compiledByID[id] else { return false }
        return evaluate(compiled, validMs: DateFilter.plausible(ms))
    }

    private func evaluate(_ compiled: Compiled, validMs: Int64?) -> Bool {
        switch compiled {
        case .none:
            return validMs == nil
        case .interval(let start, let end):
            guard let ms = validMs else { return false }
            return ms >= start && ms < end
        case .hour(let dayStart, let dayEnd, let hour):
            guard let ms = validMs, ms >= dayStart, ms < dayEnd else { return false }
            let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
            return calendar.component(.hour, from: date) == hour
        case .legacy(let key):
            guard let legacyGroups else { return false }
            return legacyGroups.key(milliseconds: validMs, missing: "").group.id == key
        case .never:
            return false
        }
    }

    private static func compile(id: String, calendar: Calendar, needsLegacy: inout Bool) -> Compiled {
        guard let period = DateFilterPeriod(id: id) else { return .never }
        switch period {
        case .none:
            return .none
        case .year(let y):
            guard let start = DateFilter.startOfCivilDayMs(year: y, month: 1, day: 1, in: calendar),
                let end = DateFilter.startOfCivilDayMs(year: y + 1, month: 1, day: 1, in: calendar)
            else { return .never }
            return .interval(start: start, end: end)
        case .month(let y, let m):
            let next = m == 12 ? (y + 1, 1) : (y, m + 1)
            guard let start = DateFilter.startOfCivilDayMs(year: y, month: m, day: 1, in: calendar),
                let end = DateFilter.startOfCivilDayMs(year: next.0, month: next.1, day: 1, in: calendar)
            else { return .never }
            return .interval(start: start, end: end)
        case .week(let y, let m, let d):
            let endDate = DateFilter.addingCivilDays(7, to: (y, m, d))
            guard let start = DateFilter.startOfCivilDayMs(year: y, month: m, day: d, in: calendar),
                let end = DateFilter.startOfCivilDayMs(
                    year: endDate.year, month: endDate.month, day: endDate.day, in: calendar)
            else { return .never }
            return .interval(start: start, end: end)
        case .day(let y, let m, let d):
            let next = DateFilter.addingCivilDays(1, to: (y, m, d))
            guard let start = DateFilter.startOfCivilDayMs(year: y, month: m, day: d, in: calendar),
                let end = DateFilter.startOfCivilDayMs(year: next.year, month: next.month, day: next.day, in: calendar)
            else { return .never }
            return .interval(start: start, end: end)
        case .hour(let y, let m, let d, let h):
            let next = DateFilter.addingCivilDays(1, to: (y, m, d))
            guard let dayStart = DateFilter.startOfCivilDayMs(year: y, month: m, day: d, in: calendar),
                let dayEnd = DateFilter.startOfCivilDayMs(
                    year: next.year, month: next.month, day: next.day, in: calendar)
            else { return .never }
            return .hour(dayStart: dayStart, dayEnd: dayEnd, hour: h)
        case .legacy(let key):
            needsLegacy = true
            return .legacy(key)
        }
    }
}

/// Span-aware dynamic date buckets for one folder's items.
///
/// Chooses the finest useful granularity from the span of valid dated items in the folder:
/// - Single local day with >= 2 clock hours -> Hours (else that Day)
/// - 2..14 inclusive civil days -> Days
/// - 15..62 inclusive civil days -> Weeks (starting on the calendar's first weekday)
/// - > 62 days and <= 18 inclusive calendar months -> Months
/// - > 18 inclusive calendar months -> Years
///
/// Computes and caches each occupied bucket's `FilterValue` once per folder so typing or re-counting never reformats
/// date strings per item.
public struct DateFilterBuckets: Sendable {
    public enum Granularity: Equatable, Sendable {
        case none
        case hours
        case days
        case weeks
        case months
        case years
    }

    public let granularity: Granularity
    /// One bucket `FilterValue` per input item (same indices as the input timestamps).
    public let valuesByItem: [FilterValue]
    /// Every occupied bucket in the folder, sorted newest first with missing-date last.
    public let offered: [FilterValue]
    /// Fast lookup by bucket ID.
    public let offeredByID: [String: FilterValue]

    public init(
        timestamps: [Int64?], now: Date, calendar: Calendar = DateFilter.calendar(),
        locale: Locale = FormatLocale.current, missingTitle: String = "No Date"
    ) {
        var minMs: Int64?
        var maxMs: Int64?
        let normalized = timestamps.map { ms -> Int64? in
            guard let valid = DateFilter.plausible(ms) else { return nil }
            if let current = minMs {
                if valid < current { minMs = valid }
            } else {
                minMs = valid
            }
            if let current = maxMs {
                if valid > current { maxMs = valid }
            } else {
                maxMs = valid
            }
            return valid
        }

        let missingValue = FilterValue(id: DateFilterPeriod.none.id, title: missingTitle, rank: [1, 0])

        guard let minMs, let maxMs else {
            self.granularity = .none
            self.valuesByItem = Array(repeating: missingValue, count: timestamps.count)
            if timestamps.isEmpty {
                self.offered = []
                self.offeredByID = [:]
            } else {
                self.offered = [missingValue]
                self.offeredByID = [missingValue.id: missingValue]
            }
            return
        }

        let minDate = Date(timeIntervalSince1970: Double(minMs) / 1000.0)
        let maxDate = Date(timeIntervalSince1970: Double(maxMs) / 1000.0)
        let minComps = calendar.dateComponents([.year, .month, .day, .hour], from: minDate)
        let maxComps = calendar.dateComponents([.year, .month, .day, .hour], from: maxDate)
        let minCivil = (minComps.year ?? 1970, minComps.month ?? 1, minComps.day ?? 1)
        let maxCivil = (maxComps.year ?? 1970, maxComps.month ?? 1, maxComps.day ?? 1)

        let inclusiveDays = DateFilter.inclusiveCivilDays(from: minCivil, to: maxCivil)
        let inclusiveMonths = (maxCivil.0 - minCivil.0) * 12 + (maxCivil.1 - minCivil.1) + 1
        let spansYears = minCivil.0 != maxCivil.0

        let chosenGranularity: Granularity
        if inclusiveDays == 1 {
            // Check whether at least two distinct local clock hours occur on this day.
            var firstHour: Int?
            var hasMultipleHours = false
            for ms in normalized {
                guard let ms else { continue }
                let h = calendar.component(.hour, from: Date(timeIntervalSince1970: Double(ms) / 1000.0))
                if let first = firstHour {
                    if h != first {
                        hasMultipleHours = true
                        break
                    }
                } else {
                    firstHour = h
                }
            }
            chosenGranularity = hasMultipleHours ? .hours : .days
        } else if inclusiveDays <= 14 {
            chosenGranularity = .days
        } else if inclusiveDays <= 62 {
            chosenGranularity = .weeks
        } else if inclusiveMonths <= 18 {
            chosenGranularity = .months
        } else {
            chosenGranularity = .years
        }

        self.granularity = chosenGranularity

        var cache: [DateFilterPeriod: FilterValue] = [:]
        var byItem: [FilterValue] = []
        byItem.reserveCapacity(normalized.count)
        let firstWeekday = calendar.firstWeekday

        for ms in normalized {
            guard let ms else {
                cache[.none] = missingValue
                byItem.append(missingValue)
                continue
            }
            let date = Date(timeIntervalSince1970: Double(ms) / 1000.0)
            let parts = calendar.dateComponents([.year, .month, .day, .hour, .weekday], from: date)
            let y = parts.year ?? 1970
            let m = parts.month ?? 1
            let d = parts.day ?? 1
            let h = parts.hour ?? 0
            let period: DateFilterPeriod
            switch chosenGranularity {
            case .none:
                period = .none
            case .hours:
                period = .hour(year: y, month: m, day: d, hour: h)
            case .days:
                period = .day(year: y, month: m, day: d)
            case .weeks:
                let wd = parts.weekday ?? DateFilter.weekday(of: (y, m, d))
                let offset = (wd - firstWeekday + 7) % 7
                let weekStart = DateFilter.addingCivilDays(-offset, to: (y, m, d))
                period = .week(year: weekStart.year, month: weekStart.month, day: weekStart.day)
            case .months:
                period = .month(year: y, month: m)
            case .years:
                period = .year(y)
            }
            if let existing = cache[period] {
                byItem.append(existing)
            } else {
                let title = period.title(
                    now: now, calendar: calendar, locale: locale, missingTitle: missingTitle,
                    includeYear: spansYears, includeDateOnHour: false)
                let rank = Self.rank(for: period)
                let value = FilterValue(id: period.id, title: title, rank: rank)
                cache[period] = value
                byItem.append(value)
            }
        }

        self.valuesByItem = byItem
        let sorted = cache.values.sorted { left, right in
            left.rank != right.rank
                ? left.rank.lexicographicallyPrecedes(right.rank)
                : left.title.localizedStandardCompare(right.title) == .orderedAscending
        }
        self.offered = sorted
        self.offeredByID = Dictionary(uniqueKeysWithValues: sorted.map { ($0.id, $0) })
    }

    /// Deterministic newest-first sort rank (missing date last).
    private static func rank(for period: DateFilterPeriod) -> [Double] {
        switch period {
        case .none:
            return [1, 0]
        case .year(let y):
            return [0, Double(-y)]
        case .month(let y, let m):
            return [0, Double(-y), Double(-m)]
        case .week(let y, let m, let d), .day(let y, let m, let d):
            return [0, Double(-y), Double(-m), Double(-d)]
        case .hour(let y, let m, let d, let h):
            return [0, Double(-y), Double(-m), Double(-d), Double(-h)]
        case .legacy:
            return [0, 0]
        }
    }
}
