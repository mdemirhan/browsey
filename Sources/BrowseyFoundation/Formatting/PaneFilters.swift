import Foundation

/// A name kept as one of the pane's filters (Add to Filters): its text, how it matches, and whether it keeps the names
/// it matches or the others ("Doesn't match").
public struct NameFilter: Codable, Equatable, Hashable, Sendable {
    public var text: String
    public var mode: NameMatchMode
    /// Keeps the names it doesn't match instead: to hide every "copy", or `._` files.
    public var excludes: Bool

    public init(text: String, mode: NameMatchMode, excludes: Bool = false) {
        self.text = text
        self.mode = mode
        self.excludes = excludes
    }

    /// "Name is “img”", "Name isn’t “copy” (contains)": what the bar's chip and the Names menu say.
    public var title: String {
        let verb = excludes ? "isn’t" : "is"
        let how = mode == .contains ? " (contains)" : ""
        return "Name \(verb) “\(text)”\(how)"
    }
}

/// A group of the filter bar's menus.
/// Saved as a JSON object's keys, so `chosen` reads as `{"tags": [...]}`: Category is saved as "kind", as it was
/// named before Kind came to mean what the system calls an item.
public enum FilterGroup: String, CaseIterable, Codable, CodingKeyRepresentable, Hashable, Sendable {
    case tags
    /// A picture's rating, as its XMP says (the owner, 2026-12-03: "add the filter, no sort or group"), beside Tags,
    /// the other menu culling is done by.
    case rating
    case category = "kind"
    case date, fileExtension

    /// What one value of the group is called in a count: "2 tags".
    var countedWord: String {
        switch self {
        case .tags: "tag"
        case .category: "category"
        case .date: "date"
        case .fileExtension: "extension"
        case .rating: "rating"
        }
    }

    /// The start every id of the group's values has.
    var idPrefix: String {
        switch self {
        case .tags: "tag:"
        case .category: "kind:"
        case .date: "date:"
        case .fileExtension: "ext:"
        case .rating: "rating:"
        }
    }

    /// The menu's title while nothing in it is chosen.
    public var title: String {
        switch self {
        case .tags: "Tags"
        case .category: "Category"
        case .date: "Date"
        case .fileExtension: "Extension"
        case .rating: "Rating"
        }
    }
}

/// One value of a group as an item has it: what is kept when it is chosen (`id`), what the menu says (`title`), and
/// where it goes in the menu (`rank`, smaller first).
public struct FilterValue: Hashable, Sendable {
    public var id: String
    public var title: String
    public var rank: [Double]

    public init(id: String, title: String, rank: [Double]) {
        self.id = id
        self.title = title
        self.rank = rank
    }

    // MARK: The values the app gives each group

    /// A group's value left unread for a pass that doesn't ask it: no menu lists it, and nothing chosen is it.
    public static let unread = FilterValue(id: "", title: "", rank: [])

    /// The value of an item without tags.
    public static let noTags = FilterValue(id: "tag:none", title: "No Tags", rank: [3])
    /// Finder's color tags, in the order of its row of colors.
    public static let colorTagNames = ["Red", "Orange", "Yellow", "Green", "Blue", "Purple", "Gray"]

    /// A tag by its name: one's own tags first, A to Z, then the seven colors in the color row's order, as Tags…
    /// lists them; a tag is its name, case aside.
    public static func tag(_ name: String) -> FilterValue {
        let key = name.lowercased()
        if let color = colorTagNames.firstIndex(where: { $0.lowercased() == key }) {
            return FilterValue(id: FilterGroup.tags.idPrefix + key, title: name, rank: [2, Double(color)])
        }
        return FilterValue(id: FilterGroup.tags.idPrefix + key, title: name, rank: [1])
    }

    /// An item's category (`FileCategory`): Folders first, then the others in their order, Other last.
    public static func category(_ category: FileCategory) -> FilterValue {
        let position = FileCategory.allCases.firstIndex(of: category) ?? FileCategory.allCases.count
        return FilterValue(
            id: FilterGroup.category.idPrefix + category.rawValue, title: category.title,
            rank: category == .folders ? [0] : [1, Double(position)])
    }

    /// A date group, as Group By's (Today, Previous 7 Days, a month, a year): the newest first, no date last.
    public static func date(_ key: EntryGroupKey) -> FilterValue {
        let newest: Double
        switch key.rank {
        case .number(let value): newest = -Double(value)
        case .text: newest = 0
        }
        return FilterValue(
            id: FilterGroup.date.idPrefix + key.group.id, title: key.group.title, rank: [key.isLast ? 1 : 0, newest])
    }

    /// A picture without a rating.
    public static let unrated = FilterValue(id: "rating:none", title: "Unrated", rank: [1])
    /// A picture another app rejected.
    public static let rejected = FilterValue(id: "rating:rejected", title: "Rejected", rank: [2])

    /// Exact star rating ("★★★★★" down to "★"): uses `rating:exact-N` so saved 3.x threshold IDs (`rating:N`)
    /// expand cleanly into exact ratings without changing their meaning.
    public static func rating(stars: Int) -> FilterValue {
        let clamped = max(1, min(stars, 5))
        let marks = String(repeating: "\u{2605}", count: clamped)
        return FilterValue(
            id: FilterGroup.rating.idPrefix + "exact-\(clamped)", title: marks, rank: [0, Double(-clamped)])
    }

    /// The Rating menu's choices, listed in display order whatever the pictures' ratings:
    /// ★★★★★ down to ★, Unrated, Rejected.
    public static let ratingChoices: [FilterValue] = (1...5).reversed().map(rating(stars:)) + [unrated, rejected]

    /// A picture's exact rating value: each picture maps to one row so counts partition the eligible pictures cleanly.
    public static func ratings(_ rating: XMPRating?) -> [FilterValue] {
        switch rating {
        case nil: [unrated]
        case .rejected?: [rejected]
        case .stars(let count)?: (1...5).contains(count) ? [FilterValue.rating(stars: count)] : [unrated]
        }
    }

    /// A file's extension, A to Z, files without one last.
    public static func fileExtension(_ name: String) -> FilterValue {
        guard !name.isEmpty else {
            return FilterValue(id: FilterGroup.fileExtension.idPrefix, title: "No Extension", rank: [1])
        }
        let lowered = name.lowercased()
        return FilterValue(id: FilterGroup.fileExtension.idPrefix + lowered, title: lowered, rank: [0])
    }
}

/// What the filters ask of one item: whether it is a folder, and its value in each group. Made by whoever lists the
/// items, from what the folder read gave.
public struct FilterFacts: Sendable {
    public var name: String
    public var isFolder: Bool
    public var tags: [FilterValue]
    public var category: FilterValue
    public var date: FilterValue
    /// The item's effective timestamp for the pane's selected date field, when known (`usesDateMs == true`).
    public var dateMs: Int64?
    /// Whether `dateMs` carries the item's date (including `nil` for a known missing date) rather than a static `date`
    /// bucket value.
    public var usesDateMs: Bool
    public var fileExtension: FilterValue?
    /// A picture's value in the Rating menu (`FilterValue.ratings`); none for a folder or any other file, which a
    /// rating chosen hides.
    public var rating: [FilterValue]

    public init(
        name: String, isFolder: Bool, tags: [FilterValue], category: FilterValue, date: FilterValue = .unread,
        dateMs: Int64? = nil, usesDateMs: Bool = false, fileExtension: FilterValue?, rating: [FilterValue] = []
    ) {
        self.name = name
        self.isFolder = isFolder
        self.tags = tags.isEmpty ? [.noTags] : tags
        self.category = category
        self.date = date
        self.dateMs = dateMs
        self.usesDateMs = usesDateMs
        self.fileExtension = fileExtension
        self.rating = rating
    }

    /// The item's values in `group`: none for a folder's extension.
    public func values(_ group: FilterGroup) -> [FilterValue] {
        switch group {
        case .tags: tags
        case .category: [category]
        case .date: date == .unread ? [] : [date]
        case .fileExtension: fileExtension.map { [$0] } ?? []
        case .rating: rating
        }
    }
}

/// A row of a filter menu: a value the folder's items have, or one chosen in another folder (either matching items here
/// at a different granularity under "Selected", or matching none under "Not in This Folder"), with how many items
/// choosing it would leave.
public struct FilterMenuRow: Equatable, Sendable {
    public enum Section: Equatable, Sendable {
        /// A bucket/value generated for this folder.
        case offered
        /// Chosen elsewhere at another granularity (e.g., January 2016 in a years folder) that still matches items here.
        case selected
        /// None of the items in this folder matches it: listed under "Not in This Folder" so it can be taken off.
        case missing
    }

    public var value: FilterValue
    public var count: Int
    public var isChosen: Bool
    public var section: Section
    /// The count is every item's: false while some items' values aren't read yet (Rating, Tags, or slow Date fields),
    /// when no count is shown.
    public var countKnown: Bool

    /// None of the items here has it: a value chosen in another folder, listed so it can be taken off.
    public var isMissing: Bool {
        get { section == .missing }
        set { section = newValue ? .missing : .offered }
    }

    public init(
        value: FilterValue, count: Int, isChosen: Bool, section: Section, countKnown: Bool = true
    ) {
        self.value = value
        self.count = count
        self.isChosen = isChosen
        self.section = section
        self.countKnown = countKnown
    }

    public init(value: FilterValue, count: Int, isChosen: Bool, isMissing: Bool, countKnown: Bool = true) {
        self.init(
            value: value, count: count, isChosen: isChosen, section: isMissing ? .missing : .offered,
            countKnown: countKnown)
    }
}

/// The filters of a pane's bar: the names added to it, the values chosen in its menus, and which date field the Date
/// menu reads. Shown, they apply in every folder the pane goes to; hidden, nothing filters and they are kept for when
/// it is shown again. Values in one menu are OR, the menus and the names AND.
///
/// Folders: a name applies to them as to any item. The other menus filter them by their values (Tags, Category, Date);
/// folders have no extension and no rating, so Extension or Rating chosen hides them.
public struct PaneFilters: Codable, Equatable, Sendable {
    public var isShown: Bool
    public var names: [NameFilter]
    /// The ids chosen in each menu (`FilterValue.id`), in the order they were chosen.
    public var chosen: [FilterGroup: [String]]
    /// Which date field the Date menu reads (pane-scoped, defaults to `.modified`).
    public var dateField: DateFilterField
    /// An unfamiliar `dateField` string read from a newer version's file: preserved on write, and suspends `.date`
    /// matching until replaced by a known field so the wrong files aren't hidden against Modified.
    public var unknownDateField: String?

    public init(
        isShown: Bool = false, names: [NameFilter] = [], chosen: [FilterGroup: [String]] = [:],
        dateField: DateFilterField = .modified, unknownDateField: String? = nil
    ) {
        self.isShown = isShown
        self.names = names
        self.chosen = chosen.filter { !$0.value.isEmpty }
        self.dateField = dateField
        self.unknownDateField = unknownDateField
    }

    private enum CodingKeys: String, CodingKey {
        case isShown, names, chosen, dateField
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        let isShown = try container.decodeIfPresent(Bool.self, forKey: .isShown) ?? false
        let names = try container.decodeIfPresent([NameFilter].self, forKey: .names) ?? []
        var chosen = try container.decodeIfPresent([FilterGroup: [String]].self, forKey: .chosen) ?? [:]
        if let ratingIDs = chosen[.rating] {
            let migrated = Self.migrateRatingIDs(ratingIDs)
            chosen[.rating] = migrated.isEmpty ? nil : migrated
        }
        if let dateIDs = chosen[.date] {
            let sanitizedDates = DateFilterPeriod.sanitizeIDs(dateIDs)
            chosen[.date] = sanitizedDates.isEmpty ? nil : sanitizedDates
        }
        var dateField: DateFilterField = .modified
        var unknownDateField: String?
        // An empty field is the default, as `sanitize` reads it.
        if let rawField = try container.decodeIfPresent(String.self, forKey: .dateField), !rawField.isEmpty {
            if let parsed = DateFilterField(rawValue: rawField) {
                dateField = parsed
            } else {
                unknownDateField = rawField
            }
        }
        self.init(
            isShown: isShown, names: names, chosen: chosen, dateField: dateField, unknownDateField: unknownDateField)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isShown, forKey: .isShown)
        try container.encode(names, forKey: .names)
        try container.encode(chosen, forKey: .chosen)
        if let unknownDateField {
            try container.encode(unknownDateField, forKey: .dateField)
        } else if dateField != .modified {
            try container.encode(dateField.rawValue, forKey: .dateField)
        }
    }

    /// Something is chosen or added, shown or not. Selecting a non-default date field without chosen dates is not a
    /// choice that filters.
    public var hasChoices: Bool { !names.isEmpty || !chosen.isEmpty }
    /// The filters are shown and narrow the list.
    public var isFiltering: Bool { isShown && hasChoices }
    /// What a pane opened from this one takes when it starts without filters (a new tab, a pane on another folder):
    /// the date field alone, which is the pane's, with nothing chosen and the bar hidden; nil when that is the default.
    public var takenByNewPane: PaneFilters? {
        guard dateField != .modified || unknownDateField != nil else { return nil }
        return PaneFilters(dateField: dateField, unknownDateField: unknownDateField)
    }
    /// A Date choice this build understands is made: choices only a later build understands filter nothing, so
    /// nothing is read for them.
    public var choosesDates: Bool { chosenIDs(.date).contains { DateFilterPeriod(id: $0) != nil } }
    /// A Rating choice this build understands is made, as for `choosesDates`.
    public var choosesRatings: Bool { chosenIDs(.rating).contains { Self.knownExactRatingIDs.contains($0) } }
    /// Worth saving with the pane: shown, with something chosen to bring back, or with a non-default date field.
    public var isKept: Bool { isShown || hasChoices || dateField != .modified || unknownDateField != nil }

    /// At most this many names, and values in one menu, are read back from a saved file.
    static let savedLimit = 100

    /// What a tab view keeps of a pane's bar: any record read back, an empty hidden bar included, which a tab view
    /// gives a pane to take its filters off (resetting `dateField` to `.modified`).
    static func keeps(_ value: JSONNode?) -> PaneFilters? {
        guard value?.object != nil else { return nil }
        return sanitize(value) ?? PaneFilters()
    }

    /// "shown, 1 name, 2 tags", "hidden, Date Taken": the bar as a tab view's summary and Tab View Options say it.
    public var summary: String {
        var parts: [String] = []
        if !names.isEmpty { parts.append(ReviewCount.pluralize(names.count, "name")) }
        for group in FilterGroup.allCases {
            let count = chosenIDs(group).count
            guard count > 0 else { continue }
            parts.append(ReviewCount.pluralize(count, group.countedWord))
        }
        if dateField != .modified { parts.append(dateField.title) }
        let shown = isShown ? "shown" : "hidden"
        return ([shown] + parts).joined(separator: ", ")
    }

    private static let legacyRatingThresholds: [String: Int] = [
        "rating:1": 1, "rating:2": 2, "rating:3": 3, "rating:4": 4, "rating:5": 5,
    ]
    private static let knownExactRatingIDs: Set<String> = Set(FilterValue.ratingChoices.map(\.id))

    /// Expands the five 3.x choices `rating:1` to `rating:5`, which meant "N stars or more", once into the exact ratings
    /// they covered (`rating:exact-5` down to `rating:exact-N`); every other choice is kept as it was read, one this
    /// build doesn't understand included (the app's own files never lose what they hold), matching nothing.
    public static func migrateRatingIDs(_ ids: [String]) -> [String] {
        var out: [String] = []
        func appendUnique(_ id: String) {
            if !out.contains(id) { out.append(id) }
        }
        for id in ids where id.hasPrefix(FilterGroup.rating.idPrefix) {
            if let threshold = legacyRatingThresholds[id] {
                for stars in (threshold...5).reversed() {
                    appendUnique(FilterValue.rating(stars: stars).id)
                }
            } else {
                appendUnique(id)
            }
        }
        return out
    }

    /// A saved record read back, or nil for none or one not understood. A name without text and a value that isn't
    /// its menu's are left out, the rest kept.
    public static func sanitize(_ value: JSONNode?) -> PaneFilters? {
        guard let record = value?.object else { return nil }
        let names = (record["names"]?.array ?? []).prefix(savedLimit).compactMap { node -> NameFilter? in
            guard let name = node.object, let text = name["text"]?.string, !text.isEmpty else { return nil }
            let mode = name["mode"]?.string.flatMap(NameMatchMode.init(rawValue:)) ?? .fuzzy
            return NameFilter(text: text, mode: mode, excludes: name["excludes"]?.bool ?? false)
        }
        var chosen: [FilterGroup: [String]] = [:]
        for (key, node) in record["chosen"]?.object ?? [:] {
            guard let group = FilterGroup(rawValue: key) else { continue }
            var ids: [String] = []
            for id in (node.array ?? []).compactMap(\.string) where id.hasPrefix(group.idPrefix) && !ids.contains(id) {
                ids.append(id)
                if ids.count == savedLimit { break }
            }
            if group == .rating {
                ids = Array(migrateRatingIDs(ids).prefix(savedLimit))
            } else if group == .date {
                ids = Array(DateFilterPeriod.sanitizeIDs(ids).prefix(savedLimit))
            }
            chosen[group] = ids
        }
        var dateField: DateFilterField = .modified
        var unknownDateField: String?
        if let rawField = record["dateField"]?.string, !rawField.isEmpty {
            if let parsed = DateFilterField(rawValue: rawField) {
                dateField = parsed
            } else {
                unknownDateField = rawField
            }
        }
        let filters = PaneFilters(
            isShown: record["isShown"]?.bool ?? false, names: names, chosen: chosen, dateField: dateField,
            unknownDateField: unknownDateField)
        return filters.isKept ? filters : nil
    }

    public func chosenIDs(_ group: FilterGroup) -> [String] { chosen[group] ?? [] }

    public func isChosen(_ id: String, in group: FilterGroup) -> Bool { chosenIDs(group).contains(id) }

    /// Chooses a value, or takes it off when chosen.
    public mutating func toggle(_ id: String, in group: FilterGroup) {
        var ids = chosenIDs(group)
        if let index = ids.firstIndex(of: id) { ids.remove(at: index) } else { ids.append(id) }
        chosen[group] = ids.isEmpty ? nil : ids
    }

    /// Switches the Date menu's field, clearing any preserved unfamiliar field string.
    public mutating func setDateField(_ field: DateFilterField) {
        dateField = field
        unknownDateField = nil
    }

    /// Clear: every name and every value goes; whether the bar shows and its date field stay.
    public mutating func clear() {
        names = []
        chosen = [:]
    }

    // MARK: Filtering

    /// The names, made into matchers once for a pass over many items; a name that folds to nothing is left out.
    public func nameMatchers() -> [(matcher: NameMatcher, excludes: Bool)] {
        names.compactMap { name in NameMatcher(name.text, mode: name.mode).map { ($0, name.excludes) } }
    }

    /// Compiles the chosen date IDs once for a filtering pass.
    public func dateMatcher(
        now: Date = Date(), calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) -> DateFilterMatcher {
        DateFilterMatcher(ids: chosenIDs(.date), now: now, calendar: calendar, locale: locale)
    }

    /// Whether the filters keep an item, all of them or all but `except` (for a menu's counts). Applies whether shown
    /// or not: the caller asks only while they are shown.
    public func keeps(
        _ facts: FilterFacts, except: FilterGroup? = nil, matchers: [(matcher: NameMatcher, excludes: Bool)],
        dateMatcher: DateFilterMatcher? = nil, cache: FoldedNameCache? = nil
    ) -> Bool {
        for (matcher, excludes) in matchers where matcher.matches(facts.name, cache: cache) == excludes {
            return false
        }
        // A folder is filtered as every item is: by its tags, its kind (Folders), its date; it has no extension, so a
        // value chosen in Extension hides it.
        for group in FilterGroup.allCases where group != except && !holds(facts, group, dateMatcher: dateMatcher) {
            return false
        }
        return true
    }

    private func holds(_ facts: FilterFacts, _ group: FilterGroup, dateMatcher: DateFilterMatcher?) -> Bool {
        let ids = chosenIDs(group)
        guard !ids.isEmpty else { return true }
        if group == .date {
            // An unfamiliar date field from a future version suspends date matching rather than running against Modified;
            // so do choices only a later build understands, which nothing here can match.
            guard unknownDateField == nil, choosesDates else { return true }
            if facts.usesDateMs {
                if let dateMatcher { return dateMatcher.matches(facts.dateMs) }
                return self.dateMatcher().matches(facts.dateMs)
            }
        }
        if group == .rating {
            let known = ids.filter { Self.knownExactRatingIDs.contains($0) }
            // Only unfamiliar future rating tokens: suspend matching so they do not hide every file.
            guard !known.isEmpty else { return true }
            return facts.values(.rating).contains { known.contains($0.id) }
        }
        return facts.values(group).contains { ids.contains($0.id) }
    }

    /// The items the filters keep, in their order.
    public func filter<T>(
        _ items: [T], facts: (T) -> FilterFacts, dateMatcher: DateFilterMatcher? = nil, cache: FoldedNameCache? = nil
    ) -> [T] {
        guard isFiltering else { return items }
        let matchers = nameMatchers()
        let resolvedDates = dateMatcher ?? (chosenIDs(.date).isEmpty ? nil : self.dateMatcher())
        return items.filter { keeps(facts($0), matchers: matchers, dateMatcher: resolvedDates, cache: cache) }
    }

    /// A menu's rows for the items here: every value they have, in its order, with how many items choosing it would
    /// leave (the other menus and the names applied), then any chosen values outside the folder's buckets (under
    /// `.selected` when matching items in this folder at another granularity, or `.missing` when matching none).
    /// The values come from every item, so the menu stays the same while a name is typed; `counted` leaves out of the
    /// counts the items the name typed hides (nil: every item is counted). Folders are counted as every item is.
    /// `listing`: values listed though no item has them (the Rating menu's choices).
    public func menu(
        _ group: FilterGroup, items: [FilterFacts], counted: [Bool]? = nil, titles chosenTitles: [String: String] = [:],
        cache: FoldedNameCache? = nil, listing always: [FilterValue] = [],
        dateBuckets: DateFilterBuckets? = nil, dateMatcher: DateFilterMatcher? = nil,
        now: Date = Date(), calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) -> [FilterMenuRow] {
        let matchers = nameMatchers()
        let activeDateMatcher =
            dateMatcher
            ?? (chosenIDs(.date).isEmpty
                ? nil
                : self.dateMatcher(
                    now: now, calendar: calendar, locale: locale))

        if group == .date, items.contains(where: \.usesDateMs) {
            return dateMenu(
                items: items, counted: counted, matchers: matchers, titles: chosenTitles, cache: cache,
                dateBuckets: dateBuckets, dateMatcher: activeDateMatcher, now: now, calendar: calendar, locale: locale)
        }

        var counts: [String: Int] = [:]
        var values: [String: FilterValue] = [:]
        for (index, facts) in items.enumerated() {
            let itemValues = facts.values(group)
            for value in itemValues where values[value.id] == nil { values[value.id] = value }
            if let counted, index < counted.count, !counted[index] { continue }
            guard keeps(facts, except: group, matchers: matchers, dateMatcher: activeDateMatcher, cache: cache) else {
                continue
            }
            for value in itemValues { counts[value.id, default: 0] += 1 }
        }
        for value in always where values[value.id] == nil { values[value.id] = value }
        let here = values.values.sorted { left, right in
            left.rank != right.rank
                ? left.rank.lexicographicallyPrecedes(right.rank)
                : left.title.localizedStandardCompare(right.title) == .orderedAscending
        }
        let ids = chosenIDs(group)
        var rows = here.map {
            FilterMenuRow(value: $0, count: counts[$0.id] ?? 0, isChosen: ids.contains($0.id), section: .offered)
        }
        for id in ids where values[id] == nil {
            let title =
                chosenTitles[id]
                ?? Self.fallbackTitle(
                    id, dateField: dateField, now: now, calendar: calendar, locale: locale)
            rows.append(
                FilterMenuRow(
                    value: FilterValue(id: id, title: title, rank: []), count: 0, isChosen: true, section: .missing))
        }
        return rows
    }

    /// Date menu built from dynamic span-aware buckets and range-based matching for cross-granularity selections.
    private func dateMenu(
        items: [FilterFacts], counted: [Bool]?, matchers: [(matcher: NameMatcher, excludes: Bool)],
        titles chosenTitles: [String: String], cache: FoldedNameCache?,
        dateBuckets: DateFilterBuckets?, dateMatcher: DateFilterMatcher?,
        now: Date, calendar: Calendar, locale: Locale
    ) -> [FilterMenuRow] {
        let buckets =
            dateBuckets
            ?? DateFilterBuckets(
                timestamps: items.map(\.dateMs), now: now, calendar: calendar, locale: locale,
                missingTitle: dateField.missingTitle)
        let ids = chosenIDs(.date)
        let extraIDs = ids.filter { buckets.offeredByID[$0] == nil }
        let extraMatcher =
            extraIDs.isEmpty
            ? nil
            : DateFilterMatcher(ids: extraIDs, now: now, calendar: calendar, locale: locale)

        var offeredCounts: [String: Int] = [:]
        var extraExistsInFolder = Set<String>()
        var extraCounts: [String: Int] = [:]

        for (index, facts) in items.enumerated() {
            if let extraMatcher {
                for id in extraIDs where extraMatcher.matches(id: id, ms: facts.dateMs) {
                    extraExistsInFolder.insert(id)
                }
            }
            if let counted, index < counted.count, !counted[index] { continue }
            guard keeps(facts, except: .date, matchers: matchers, dateMatcher: dateMatcher, cache: cache) else {
                continue
            }
            if index < buckets.valuesByItem.count {
                offeredCounts[buckets.valuesByItem[index].id, default: 0] += 1
            }
            if let extraMatcher {
                for id in extraIDs where extraMatcher.matches(id: id, ms: facts.dateMs) {
                    extraCounts[id, default: 0] += 1
                }
            }
        }

        var rows = buckets.offered.map {
            FilterMenuRow(value: $0, count: offeredCounts[$0.id] ?? 0, isChosen: ids.contains($0.id), section: .offered)
        }
        var selectedRows: [FilterMenuRow] = []
        var missingRows: [FilterMenuRow] = []
        for id in extraIDs {
            let title =
                DateFilterPeriod(id: id)?.title(
                    now: now, calendar: calendar, locale: locale, missingTitle: dateField.missingTitle,
                    includeYear: false, includeDateOnHour: true)
                ?? chosenTitles[id]
                ?? Self.fallbackTitle(id, dateField: dateField, now: now, calendar: calendar, locale: locale)
            let value = FilterValue(id: id, title: title, rank: [])
            if extraExistsInFolder.contains(id) {
                selectedRows.append(
                    FilterMenuRow(value: value, count: extraCounts[id] ?? 0, isChosen: true, section: .selected))
            } else {
                missingRows.append(FilterMenuRow(value: value, count: 0, isChosen: true, section: .missing))
            }
        }
        rows += selectedRows
        rows += missingRows
        return rows
    }

    /// The words of an id chosen in another folder, when its title wasn't kept: exact rating stars, parsed date period,
    /// or the part after its group's prefix.
    public static func fallbackTitle(
        _ id: String, dateField: DateFilterField = .modified, now: Date = Date(),
        calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) -> String {
        if let choice = FilterValue.ratingChoices.first(where: { $0.id == id }) { return choice.title }
        if let period = DateFilterPeriod(id: id) {
            return period.title(
                now: now, calendar: calendar, locale: locale, missingTitle: dateField.missingTitle,
                includeYear: false, includeDateOnHour: true)
        }
        guard let colon = id.firstIndex(of: ":") else { return id }
        let rest = String(id[id.index(after: colon)...])
        return rest.isEmpty ? id : rest.prefix(1).uppercased() + rest.dropFirst()
    }
}
