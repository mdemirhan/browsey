import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// What a cell shows: its text, the tooltip, and whether it is the muted placeholder.
struct ListCellContent: Equatable {
    var text: String
    var tooltip: String? = nil
    var isPlaceholder = false
}

enum ListCellText {
    /// A folder or bundle shows this until its size is calculated.
    static let folderSizePlaceholder = "--"

    /// Folders and bundles show "--", as in Finder, until their size is calculated. A file shows the size its folder
    /// read gave until its details are read; an empty string is kept while neither has it.
    static func detailSize(entry: DirectoryEntry, metadata: EntryMetadata?) -> String {
        if entry.isFolderSizeEligible { return folderSizePlaceholder }
        guard let metadata else { return entry.sizeBytes.map { SizeText.size($0, status: .ready) } ?? "" }
        guard metadata.sizeStatus != .deferred else { return "" }
        return SizeText.size(
            metadata.sizeBytes,
            status: BrowseyFoundation.SizeStatus(rawValue: metadata.sizeStatus.rawValue) ?? .unavailable)
    }

    /// The Size cell: a calculated folder's size, "Calculating…", "Waiting…" behind another, or `detailSize`.
    static func size(entry: DirectoryEntry, metadata: EntryMetadata?, folderSize: FolderSizeEntry) -> ListCellContent {
        var label: String?
        if entry.isFolderSizeEligible {
            switch folderSize {
            case .ready(let bytes, _, _, _): label = SizeText.size(bytes, status: .ready)
            case .calculating(_, let waiting): label = waiting ? "Waiting…" : "Calculating…"
            default: break
            }
        }
        let text = label ?? detailSize(entry: entry, metadata: metadata)
        return ListCellContent(text: text, isPlaceholder: text == folderSizePlaceholder)
    }

    /// A date said relative to now ("24 min ago", "Today, 9:12 AM"), the whole date as the tooltip; empty while the
    /// row's details are still loading.
    static func date(_ date: Date?, now: Date) -> ListCellContent {
        guard let date else { return ListCellContent(text: "") }
        return ListCellContent(text: dateText(date, now: now), tooltip: DateText.shared.exactDateTime(date))
    }

    /// A date's text in a cell, without its tooltip.
    static func dateText(_ date: Date?, now: Date) -> String {
        date.map { DateText.shared.relative($0, now: now) } ?? ""
    }

    /// Whether the date reads in minutes, and so needs the minute clock.
    static func readsInMinutes(_ date: Date?, now: Date) -> Bool {
        guard let date else { return false }
        return DateText.shared.isWithinLastHour(date, now: now)
    }

    /// The octal code, with the letters as the tooltip.
    static func permissions(entry: DirectoryEntry, metadata: EntryMetadata?) -> ListCellContent {
        let mode = metadata.map(\.permissionMode) ?? entry.permissionMode
        guard let parts = PermissionText.split(mode) else { return ListCellContent(text: "") }
        return ListCellContent(text: parts.octal, tooltip: parts.symbolic)
    }

    /// The tags' names with commas, as the Tags cell reads them, and as its tooltip.
    static func tags(_ tags: [FinderTag]?) -> ListCellContent {
        let text = (tags ?? []).map(\.name).joined(separator: ", ")
        return ListCellContent(text: text, tooltip: text.isEmpty ? nil : text)
    }

    /// The item's kind label: the per-file metadata answer once read, otherwise the listing's kind label or any fixed
    /// or already-cached system kind label in memory (so folders, apps, and already-seen file types show immediately on
    /// frame 0 without touching disk or Spotlight).
    static func kindLabel(
        entry: DirectoryEntry, metadata: EntryMetadata?, kinds: KindLabeler = .system
    ) -> String {
        if let label = metadata?.kindLabel { return label }
        if let listed = entry.kindLabel { return listed }
        return kinds.cachedLabel(for: entry.kind, fileExtension: entry.fileExtension) ?? ""
    }

    /// A cell's text as the list shows it, for fitting a column to its widest value. `tags` are the item's as a read of
    /// the rows on screen found them, for the Tags cell; `dateTaken` when its photo was taken, for Date Taken's.
    /// Pass `includeTooltips: false` when populating visible rows during scrolling so full date/permission tooltip
    /// strings are computed lazily on hover instead of formatted for every scrolled cell.
    static func content(
        column: DetailColumn, entry: DirectoryEntry, metadata: EntryMetadata?, folderSize: FolderSizeEntry, now: Date,
        tags: [FinderTag]? = nil, dateTaken: Date? = nil, includeTooltips: Bool = true
    ) -> ListCellContent {
        switch column {
        case .name: return ListCellContent(text: entry.name)
        case .folder: return ListCellContent(text: "")
        case .size: return size(entry: entry, metadata: metadata, folderSize: folderSize)
        case .kind: return ListCellContent(text: kindLabel(entry: entry, metadata: metadata))
        case .category:
            return ListCellContent(text: FileCategory.of(kind: entry.kind, fileExtension: entry.fileExtension).title)
        case .permissions:
            if includeTooltips { return permissions(entry: entry, metadata: metadata) }
            let mode = metadata.map(\.permissionMode) ?? entry.permissionMode
            return ListCellContent(text: PermissionText.octal(mode) ?? "")
        case .modified:
            let value = modifiedAt(entry, metadata)
            return includeTooltips ? date(value, now: now) : ListCellContent(text: dateText(value, now: now))
        case .created:
            let value = createdAt(entry, metadata)
            return includeTooltips ? date(value, now: now) : ListCellContent(text: dateText(value, now: now))
        case .added:
            let value = addedAt(entry, metadata)
            return includeTooltips ? date(value, now: now) : ListCellContent(text: dateText(value, now: now))
        case .lastOpened:
            let value = metadata?.lastOpenedAt
            return includeTooltips ? date(value, now: now) : ListCellContent(text: dateText(value, now: now))
        case .dateTaken:
            return includeTooltips ? date(dateTaken, now: now) : ListCellContent(text: dateText(dateTaken, now: now))
        case .tags:
            let full = Self.tags(tags)
            return includeTooltips ? full : ListCellContent(text: full.text)
        }
    }

    /// A cell's text alone, as `content` gives it, for measuring every row's value of a column: a row's details and a
    /// folder's size are asked for only where the column shows them, and a date's tooltip isn't made.
    static func text(
        column: DetailColumn, entry: DirectoryEntry, metadata: () -> EntryMetadata?,
        folderSize: (String) -> FolderSizeEntry, now: Date, dateTaken: () -> Date?
    ) -> String {
        switch column {
        case .name: return entry.name
        case .folder, .tags: return ""
        case .size:
            let folder = entry.isFolderSizeEligible ? folderSize(entry.path.string) : .idle  // path-border
            return size(entry: entry, metadata: metadata(), folderSize: folder).text
        case .kind: return kindLabel(entry: entry, metadata: metadata())
        case .category: return FileCategory.of(kind: entry.kind, fileExtension: entry.fileExtension).title
        case .permissions: return permissions(entry: entry, metadata: metadata()).text
        case .modified: return dateText(modifiedAt(entry, metadata()), now: now)
        case .created: return dateText(createdAt(entry, metadata()), now: now)
        case .added: return dateText(addedAt(entry, metadata()), now: now)
        case .lastOpened: return dateText(metadata()?.lastOpenedAt, now: now)
        case .dateTaken: return dateText(dateTaken(), now: now)
        }
    }

    // The row's details once read, and what its folder read gave until then.
    static func modifiedAt(_ entry: DirectoryEntry, _ metadata: EntryMetadata?) -> Date? {
        metadata.map(\.modifiedAt) ?? entry.listedModifiedAt
    }

    static func createdAt(_ entry: DirectoryEntry, _ metadata: EntryMetadata?) -> Date? {
        metadata.map(\.createdAt) ?? entry.listedCreatedAt
    }

    static func addedAt(_ entry: DirectoryEntry, _ metadata: EntryMetadata?) -> Date? {
        metadata.map(\.addedAt) ?? entry.listedAddedAt
    }
}
