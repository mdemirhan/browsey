// What the bar's filters ask of a listed item, worked out from the item and what was read of it
import BrowseyFileSystem
import BrowseyFoundation

extension FilterFacts {
    /// What the bar's filters ask of `entry`, from what the folder read gave: its tags (`changedTags` where a tag key
    /// changed them here, else the listing's), its category, its date (`date`: as far as it is known, for the pane's
    /// date field), its extension, and its exact rating (`rating`). Only the groups in `groups` are worked out, `date`
    /// and `rating` asked only for theirs, as a pass over thousands of items asks only what it reads; the others are
    /// left as `FilterValue.unread`.
    static func of(
        _ entry: DirectoryEntry, groups: Set<FilterGroup>, changedTags: [String]?,
        date: () -> (known: Bool, ms: Int64?), rating: () -> [FilterValue]
    ) -> FilterFacts {
        let isFolder = entry.isDirectoryLike
        let tags = groups.contains(.tags) ? changedTags ?? entry.tagNames ?? (entry.firstTag.map { [$0] } ?? []) : []
        let category: FilterValue =
            groups.contains(.category)
            ? .category(FileCategory.of(kind: entry.kind, fileExtension: entry.fileExtension)) : .unread
        let dateInfo: (known: Bool, ms: Int64?) = groups.contains(.date) ? date() : (false, nil)
        let fileExtension: FilterValue? =
            isFolder ? nil : groups.contains(.fileExtension) ? .fileExtension(entry.fileExtension) : .unread
        return FilterFacts(
            name: entry.name, isFolder: isFolder, tags: tags.map(FilterValue.tag), category: category,
            date: .unread, dateMs: dateInfo.ms, usesDateMs: dateInfo.known,
            fileExtension: fileExtension, rating: groups.contains(.rating) ? rating() : [])
    }
}
