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
    /// A picture's rating, as its XMP says, beside Tags, the other menu culling is done by.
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
    /// Some, not all, of what the row stands for is chosen: a Date period some of whose days are in.
    public var isMixed = false
    /// How deep in the Date menu's tree the row is: 0 at the top.
    public var depth = 0
    /// The id of the row it is under in the Date menu's tree; nil at the top.
    public var parentID: String?
    /// The row opens to rows under it.
    public var hasChildren = false
    /// A line above it, between kinds of rows (the Date menu's Recent spans and calendar, its items without a date).
    public var separatedAbove = false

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
            let kept = Self.keptDateIDs(dateIDs)
            chosen[.date] = kept.isEmpty ? nil : kept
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
    public var choosesDates: Bool {
        chosenIDs(.date).contains { id in
            switch DateChoice(id: id) {
            case .period(_, let included)?: included
            case nil: false
            default: true
            }
        }
    }
    /// A Rating choice this build understands is made, as for `choosesDates`.
    public var choosesRatings: Bool { chosenIDs(.rating).contains { Self.knownExactRatingIDs.contains($0) } }
    /// Worth saving with the pane: shown, with something chosen to bring back, or with a non-default date field.
    public var isKept: Bool { isShown || hasChoices || dateField != .modified || unknownDateField != nil }

    /// At most this many names, and values in one menu, are read back from a saved file.
    static let savedLimit = 100
    /// How many values a menu can have chosen, as many as are read back.
    public static var savedLimitCount: Int { savedLimit }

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

    /// The Date values read back: each kept as it was read, once, one this build doesn't understand included.
    static func keptDateIDs(_ ids: [String]) -> [String] {
        var out: [String] = []
        for id in ids where id.hasPrefix(FilterGroup.date.idPrefix) && !out.contains(id) { out.append(id) }
        return out
    }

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

    /// The filters as they narrow now: the tags, the ratings or the dates chosen narrow only once read, so an item isn't
    /// hidden for a value not read yet. `waitsFor` is asked only of a group that has a choice, in that order, as finding
    /// out may walk the whole folder.
    public func narrowingNow(waitsFor: (FilterGroup) -> Bool) -> PaneFilters {
        var filters = self
        guard filters.isFiltering else { return filters }
        if !filters.chosenIDs(.tags).isEmpty, waitsFor(.tags) { filters.chosen[.tags] = nil }
        if filters.choosesRatings, waitsFor(.rating) { filters.chosen[.rating] = nil }
        if filters.choosesDates, waitsFor(.date) { filters.chosen[.date] = nil }
        return filters
    }

    public func isChosen(_ id: String, in group: FilterGroup) -> Bool { chosenIDs(group).contains(id) }

    /// Whether `id` can be chosen in `group` now: at most `savedLimit` values a menu, as many as are read back.
    public func canChoose(_ id: String, in group: FilterGroup) -> Bool {
        isChosen(id, in: group) || chosenIDs(group).count < Self.savedLimit
    }

    /// Chooses a value, or takes it off when chosen; false when it can't be chosen, the menu holding as many as are
    /// kept (`canChoose`).
    @discardableResult
    public mutating func toggle(_ id: String, in group: FilterGroup) -> Bool {
        var ids = chosenIDs(group)
        if let index = ids.firstIndex(of: id) {
            ids.remove(at: index)
        } else {
            guard ids.count < Self.savedLimit else { return false }
            ids.append(id)
        }
        chosen[group] = ids.isEmpty ? nil : ids
        return true
    }

    /// The Date menu's row `id` checked or unchecked, as a click does. A calendar period is checked when every day of
    /// it that holds items in `tree` is in (the period's own rule with no `tree`, or none of its days here): checking
    /// one takes off every rule at or under it and puts it in unless what it is part of already does; unchecking one
    /// takes them off and puts it out (an exception) when what it is part of puts it in. Unchecking the last of a
    /// period's days in here unchecks that period too, and so on up, as a tree's checkboxes do: a period a rule at or
    /// above it puts in, none of whose days here is in any longer, is put out whole (its days' exceptions become its
    /// own), so nothing chosen is left that shows no mark. A period no rule puts in is passed through, and what is
    /// chosen under it, maybe in another folder, stays. Any other value is chosen or taken off. False, and nothing
    /// changed, when it can't be: the menu would hold more than are kept.
    @discardableResult
    public mutating func toggleDate(_ id: String, tree: DateFilterTree?, selection: DateSelection) -> Bool {
        guard case .period(let period, _)? = DateChoice(id: id) else { return toggle(id, in: .date) }
        var ids = chosenIDs(.date)
        var rules = selection.rules
        func days(_ period: CalendarPeriod) -> [CivilDay] { tree?.days(in: period) ?? [] }
        func isIn(_ period: CalendarPeriod) -> Bool {
            let here = days(period)
            guard !here.isEmpty else {
                return rules[period] ?? DateSelection.inheritsIncluded(period, rules: rules)
            }
            return here.allSatisfy { DateSelection.isIncluded($0, rules: rules) }
        }
        // In or out as wanted: every rule at or under it goes, and one of its own only where what it is part of says
        // otherwise.
        func set(_ period: CalendarPeriod, in wanted: Bool) {
            ids.removeAll { other in
                guard case .period(let rule, _)? = DateChoice(id: other) else { return false }
                return period.contains(rule)
            }
            rules = rules.filter { !period.contains($0.key) }
            if wanted != DateSelection.inheritsIncluded(period, rules: rules) {
                ids.append(DateChoice.period(period, included: wanted).id)
                rules[period] = wanted
            }
        }
        let wanted = !isIn(period)
        set(period, in: wanted)
        if !wanted {
            var taken = period
            while let above = taken.parent {
                let here = days(above)
                // Something of it here is still in (it shows −), and so is of every period it is part of.
                guard !here.isEmpty, !here.contains(where: { DateSelection.isIncluded($0, rules: rules) }) else {
                    break
                }
                // Put in by its own rule, else by what it is part of; one already out is passed over as it is, so what
                // was chosen inside it elsewhere stays.
                if rules[above] ?? DateSelection.inheritsIncluded(above, rules: rules) {
                    set(above, in: false)
                }
                taken = above
            }
        }
        guard ids.count <= Self.savedLimit else { return false }
        chosen[.date] = ids.isEmpty ? nil : ids
        return true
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

    /// The chosen dates made ready for a pass, in `finder`'s calendar.
    public func dateSelection(now: Date = Date(), finder: CivilDayFinder? = nil) -> DateSelection {
        DateSelection(
            ids: chosenIDs(.date), now: now, finder: finder ?? CivilDayFinder(calendar: DateFilter.calendar(), now: now)
        )
    }

    /// Whether the filters keep an item, all of them or all but `except` (for a menu's counts). Applies whether shown
    /// or not: the caller asks only while they are shown.
    public func keeps(
        _ facts: FilterFacts, except: FilterGroup? = nil, matchers: [(matcher: NameMatcher, excludes: Bool)],
        dates: DateSelection? = nil, cache: FoldedNameCache? = nil
    ) -> Bool {
        for (matcher, excludes) in matchers where matcher.matches(facts.name, cache: cache) == excludes {
            return false
        }
        // A folder is filtered as every item is: by its tags, its kind (Folders), its date; it has no extension, so a
        // value chosen in Extension hides it.
        for group in FilterGroup.allCases where group != except && !holds(facts, group, dates: dates) {
            return false
        }
        return true
    }

    private func holds(_ facts: FilterFacts, _ group: FilterGroup, dates: DateSelection?) -> Bool {
        let ids = chosenIDs(group)
        guard !ids.isEmpty else { return true }
        if group == .date {
            // An unfamiliar date field from a future version suspends date matching rather than running against Modified;
            // so do choices only a later build understands, which nothing here can match. The selection made for the
            // pass says so once, rather than each item reading the choices again.
            guard unknownDateField == nil else { return true }
            let selection = dates ?? dateSelection()
            guard selection.choosesAny else { return true }
            if facts.usesDateMs { return selection.matches(facts.dateMs) }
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
        _ items: [T], facts: (T) -> FilterFacts, dates: DateSelection? = nil, cache: FoldedNameCache? = nil
    ) -> [T] {
        guard isFiltering else { return items }
        let matchers = nameMatchers()
        // Made once whenever a date is chosen, understood or not, so no item makes its own.
        let resolvedDates = dates ?? (chosenIDs(.date).isEmpty ? nil : dateSelection())
        return items.filter { keeps(facts($0), matchers: matchers, dates: resolvedDates, cache: cache) }
    }

    /// A menu's rows for the items here: every value they have, in its order, with how many items choosing it would
    /// leave (the other menus and the names applied), then any chosen values the items here don't have, under "Not in
    /// This Folder". The values come from every item, so the menu stays the same while a name is typed; `counted`
    /// leaves out of the counts the items the name typed hides (nil: every item is counted). Folders are counted as
    /// every item is. `listing`: values listed though no item has them (the Rating menu's choices). The Date menu is
    /// `dateTree`'s (`dateMenu`).
    public func menu(
        _ group: FilterGroup, items: [FilterFacts], counted: [Bool]? = nil, titles chosenTitles: [String: String] = [:],
        cache: FoldedNameCache? = nil, listing always: [FilterValue] = [],
        dateTree: DateFilterTree? = nil, dates: DateSelection? = nil,
        now: Date = Date(), calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) -> [FilterMenuRow] {
        let matchers = nameMatchers()
        let finder = dates?.finder ?? CivilDayFinder(calendar: calendar, now: now)
        let activeDates = dates ?? dateSelection(now: now, finder: finder)

        if group == .date, items.contains(where: \.usesDateMs) {
            let tree =
                dateTree ?? DateFilterTree(timestamps: items.map(\.dateMs), now: now, finder: finder, locale: locale)
            return dateMenu(
                items: items, counted: counted, matchers: matchers, titles: chosenTitles, cache: cache, tree: tree,
                dates: activeDates, now: now, calendar: calendar, locale: locale)
        }

        var counts: [String: Int] = [:]
        var values: [String: FilterValue] = [:]
        for (index, facts) in items.enumerated() {
            let itemValues = facts.values(group)
            for value in itemValues where values[value.id] == nil { values[value.id] = value }
            if let counted, index < counted.count, !counted[index] { continue }
            guard keeps(facts, except: group, matchers: matchers, dates: activeDates, cache: cache) else { continue }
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
            // An exception is part of the period it is taken out of, not a value of its own.
            if group == .date, case .period(_, false)? = DateChoice(id: id) { continue }
            let title =
                chosenTitles[id]
                ?? Self.fallbackTitle(id, dateField: dateField, now: now, calendar: calendar, locale: locale)
            rows.append(
                FilterMenuRow(
                    value: FilterValue(id: id, title: title, rank: []), count: 0, isChosen: true, section: .missing))
        }
        return rows
    }

    /// The Date menu: the Recent spans that hold items, the calendar's periods as `tree` lays them out (every row of
    /// the tree, each with its depth and parent, for the menu to show as far as it is opened), the row of the items
    /// without the date, then chosen periods coarser than the tree's top level under "Selected" and chosen values no
    /// item here has under "Not in This Folder". A period is checked when every day of it holding items is in, mixed
    /// when some are.
    private func dateMenu(
        items: [FilterFacts], counted: [Bool]?, matchers: [(matcher: NameMatcher, excludes: Bool)],
        titles chosenTitles: [String: String], cache: FoldedNameCache?, tree: DateFilterTree, dates: DateSelection,
        now: Date, calendar: Calendar, locale: Locale
    ) -> [FilterMenuRow] {
        let ids = chosenIDs(.date)
        var legacyChosen = Set<String>()
        for id in ids { if case .legacy(let key)? = DateChoice(id: id) { legacyChosen.insert(key) } }

        // How many items each period would leave: the other menus and the names applied.
        var dayCounts: [CivilDay: Int] = [:]
        var monthCounts: [Int: Int] = [:]
        var yearCounts: [Int: Int] = [:]
        var recentCounts: [RecentPeriod: Int] = [:]
        var missingCount = 0
        var legacyHere = Set<String>()
        var legacyCounts: [String: Int] = [:]
        for (index, facts) in items.enumerated() {
            let legacy = legacyChosen.isEmpty ? nil : dates.legacyKey(facts.dateMs)
            if let legacy { legacyHere.insert(legacy) }
            if let counted, index < counted.count, !counted[index] { continue }
            guard keeps(facts, except: .date, matchers: matchers, dates: dates, cache: cache) else { continue }
            if let legacy { legacyCounts[legacy, default: 0] += 1 }
            guard index < tree.itemDays.count, let day = tree.itemDays[index] else {
                missingCount += 1
                continue
            }
            dayCounts[day, default: 0] += 1
            monthCounts[day.year * 12 + day.month - 1, default: 0] += 1
            yearCounts[day.year, default: 0] += 1
            if let span = tree.recentPeriod(of: day) { recentCounts[span, default: 0] += 1 }
        }
        func count(_ period: CalendarPeriod) -> Int {
            switch period {
            case .year(let year): yearCounts[year] ?? 0
            case .month(let year, let month): monthCounts[year * 12 + month - 1] ?? 0
            case .day(let day): dayCounts[day] ?? 0
            }
        }
        // The periods a rule putting in a period that holds items here is at or inside, made once for the menu.
        var chosenInside = Set<CalendarPeriod>()
        for (rule, included) in dates.rules where included && !tree.days(in: rule).isEmpty {
            var period: CalendarPeriod? = rule
            while let current = period {
                chosenInside.insert(current)
                period = current.parent
            }
        }
        func marks(_ period: CalendarPeriod) -> (checked: Bool, mixed: Bool) {
            let days = tree.days(in: period)
            let inside = days.reduce(0) { $0 + (dates.isIncluded($1) ? 1 : 0) }
            return (inside > 0 && inside == days.count, inside > 0 && inside < days.count)
        }

        var rows: [FilterMenuRow] = []
        for span in tree.recent {
            let id = DateChoice.recent(span).id
            rows.append(
                FilterMenuRow(
                    value: FilterValue(id: id, title: span.title, rank: []), count: recentCounts[span] ?? 0,
                    isChosen: ids.contains(id), section: .offered))
        }
        func add(_ period: CalendarPeriod, depth: Int, parent: String?) {
            let id = DateChoice.period(period, included: true).id
            let children = tree.children(of: period)
            let mark = marks(period)
            var row = FilterMenuRow(
                value: FilterValue(id: id, title: tree.rowTitle(period, atTop: depth == 0), rank: []),
                count: count(period), isChosen: mark.checked, section: .offered)
            // Chosen by a rule of its own or of a period inside it that holds items here, though none of its days here
            // is in ("2022 except June" where 2022 is only June; "June except the 10th" in a year shown whole): mixed,
            // never unmarked, as it still filters, and open, so what is chosen shows.
            row.isMixed = mark.mixed || (!mark.checked && chosenInside.contains(period))
            row.depth = depth
            row.parentID = parent
            row.hasChildren = !children.isEmpty
            // A line between the Recent spans and the calendar.
            row.separatedAbove = parent == nil && period == tree.roots.first && !tree.recent.isEmpty
            rows.append(row)
            for child in children { add(child, depth: depth + 1, parent: id) }
        }
        for root in tree.roots { add(root, depth: 0, parent: nil) }
        if tree.hasMissing {
            var row = FilterMenuRow(
                value: FilterValue(id: DateChoice.missing.id, title: dateField.missingTitle, rank: []),
                count: missingCount, isChosen: ids.contains(DateChoice.missing.id), section: .offered)
            row.separatedAbove = !rows.isEmpty
            rows.append(row)
        }

        // Chosen values the rows above don't show.
        for id in ids {
            let section: FilterMenuRow.Section
            var title: String
            var row: FilterMenuRow
            switch DateChoice(id: id) {
            case .period(let period, true)?:
                // One that something it is part of already puts in shows within it.
                guard !dates.inheritsIncluded(period) else { continue }
                title = DateFilterTree.title(period, now: now, calendar: calendar, locale: locale)
                if tree.days(in: period).isEmpty {
                    section = .missing
                } else if Self.isCoarser(period, than: tree.level) {
                    section = .selected
                } else {
                    continue
                }
                let mark = marks(period)
                row = FilterMenuRow(
                    value: FilterValue(id: id, title: title, rank: []), count: section == .missing ? 0 : count(period),
                    isChosen: section == .missing || mark.checked, section: section)
                // Chosen, though not every day of it here is in: mixed, never unmarked.
                row.isMixed = section == .selected && !mark.checked
            case .period(_, false)?:
                continue
            case .recent(let span)?:
                guard !tree.recent.contains(span) else { continue }
                row = FilterMenuRow(
                    value: FilterValue(id: id, title: span.title, rank: []), count: 0, isChosen: true,
                    section: .missing)
            case .missing?:
                guard !tree.hasMissing else { continue }
                row = FilterMenuRow(
                    value: FilterValue(id: id, title: dateField.missingTitle, rank: []), count: 0, isChosen: true,
                    section: .missing)
            case .legacy(let key)?:
                title = Self.fallbackTitle(id, dateField: dateField, now: now, calendar: calendar, locale: locale)
                let here = legacyHere.contains(key)
                row = FilterMenuRow(
                    value: FilterValue(id: id, title: title, rank: []), count: here ? legacyCounts[key] ?? 0 : 0,
                    isChosen: true, section: here ? .selected : .missing)
            case nil:
                title =
                    chosenTitles[id]
                    ?? Self.fallbackTitle(id, dateField: dateField, now: now, calendar: calendar, locale: locale)
                row = FilterMenuRow(
                    value: FilterValue(id: id, title: title, rank: []), count: 0, isChosen: true, section: .missing)
            }
            rows.append(row)
        }
        return rows
    }

    /// Whether `period` is of a kind coarser than the rows `level` offers at the top, so the tree doesn't show it.
    private static func isCoarser(_ period: CalendarPeriod, than level: DateFilterTree.Level?) -> Bool {
        switch (level, period) {
        case (.days?, .year), (.days?, .month), (.months?, .year): true
        default: false
        }
    }

    /// The Date choices as the bar's button and its tip say them: each chosen period with the exceptions taken out of
    /// it ("2022 except June, November"), each other choice by its title, in the order chosen.
    public func dateTitles(
        now: Date = Date(), calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current,
        titles chosenTitles: [String: String] = [:]
    ) -> [String] {
        let ids = chosenIDs(.date)
        var rules: [CalendarPeriod: Bool] = [:]
        for id in ids { if case .period(let period, let included)? = DateChoice(id: id) { rules[period] = included } }
        let dayFirst =
            locale == FormatLocale.current ? DateFilter.currentWritesDayFirst : DateGroups.writesDayFirst(locale)
        // Each exception under the period it is taken out of: the nearest one above it that is in.
        var exceptions: [CalendarPeriod: [CalendarPeriod]] = [:]
        for id in ids {
            guard case .period(let period, false)? = DateChoice(id: id),
                let owner = DateSelection.includingPeriod(above: period, rules: rules)
            else { continue }
            exceptions[owner, default: []].append(period)
        }
        var titles: [String] = []
        for id in ids {
            switch DateChoice(id: id) {
            case .period(let period, true)?:
                var title = DateFilterTree.title(period, now: now, calendar: calendar, locale: locale)
                if let out = exceptions[period], !out.isEmpty {
                    title +=
                        " except "
                        + out.sorted { $0.idBody < $1.idBody }
                        .map { DateFilterTree.title($0, under: period, dayFirst: dayFirst) }.joined(separator: ", ")
                }
                titles.append(title)
            case .period(_, false)?:
                continue
            default:
                titles.append(
                    chosenTitles[id]
                        ?? Self.fallbackTitle(id, dateField: dateField, now: now, calendar: calendar, locale: locale))
            }
        }
        return titles
    }

    /// The words of an id chosen in another folder, when its title wasn't kept: exact rating stars, a date choice's
    /// title, or the part after its group's prefix.
    public static func fallbackTitle(
        _ id: String, dateField: DateFilterField = .modified, now: Date = Date(),
        calendar: Calendar = DateFilter.calendar(), locale: Locale = FormatLocale.current
    ) -> String {
        if let choice = FilterValue.ratingChoices.first(where: { $0.id == id }) { return choice.title }
        switch DateChoice(id: id) {
        case .missing?: return dateField.missingTitle
        case .recent(let span)?: return span.title
        case .legacy(let key)?:
            if key == "future" { return "Future" }
            if key.hasPrefix("month-"), let month = Int(key.dropFirst(6)) { return DateGroups.monthNames[month - 1] }
            return String(key.dropFirst(5))
        case .period(let period, let included)?:
            let title = DateFilterTree.title(period, now: now, calendar: calendar, locale: locale)
            return included ? title : "Not " + title
        case nil:
            break
        }
        guard let colon = id.firstIndex(of: ":") else { return id }
        let rest = String(id[id.index(after: colon)...])
        return rest.isEmpty ? id : rest.prefix(1).uppercased() + rest.dropFirst()
    }
}
