// What a pane's status bar says, worked out from what the pane shows
import BrowseyFileSystem
import BrowseyFoundation

extension PathBarRowView.StatusLine {
    /// What the pane shows, as far as its status bar says it.
    struct Shown {
        /// Search results shown: whether the search runs, and how many items it read.
        var search: (isRunning: Bool, itemsRead: Int)?
        var listedCount: Int
        var shownCount: Int
        /// A typed name or the bar's filters hide some of what is listed.
        var narrowed: Bool
        var selectedCount: Int
        /// Pictures shown with their sidecars folded into them.
        var withSidecars: Int
        var readingRatings: Bool
        var readingDates: Bool
        /// The selection's items and size; nil with nothing selected.
        var selected: (items: Set<DiskPath>, size: SelectionSize)?
        /// The folder on screen; nil with none.
        var folder: DiskPath?
        /// The folder whose size the bar says with nothing selected (`ContentPaneController.statusFolderPath`).
        var sizedFolder: DiskPath?
    }

    /// "240 items", "3 of 240 items" while the typed name or the bar's filters hide some, "2 of 240 selected", then what
    /// stands in the size's place: the size, Calculate size, or Stop while it is measured. Search results have the same
    /// place for their selection's size, with no Calculate size. `folderSize` is what is known of a folder's size now.
    static func of(_ shown: Shown, folderSize: (DiskPath) -> FolderSizeEntry) -> Self {
        let selectedItems = PathBarRowView.StatusSizeOf.items(shown.selected?.items ?? [])
        if let search = shown.search {
            return .init(
                text: StatusSummary.search(
                    isSearching: search.isRunning, shown: shown.shownCount, totalCount: shown.listedCount,
                    selectedCount: shown.selectedCount, itemsRead: search.itemsRead, withSidecars: shown.withSidecars),
                size: shown.selected.flatMap { StatusSummary.selectionSlot($0.size, offersCalculate: false) },
                sizeOf: selectedItems)
        }
        let text = StatusSummary.content(
            itemCount: shown.listedCount, shownCount: shown.narrowed ? shown.shownCount : nil,
            selectedCount: shown.selectedCount, withSidecars: shown.withSidecars,
            readingRatings: shown.readingRatings, readingDates: shown.readingDates)
        if shown.selectedCount == 0 {
            let size = shown.sizedFolder.flatMap {
                StatusSummary.folderSlot(folderSize($0), offersCalculate: !VolumePaths.isVolumeRootPath($0))
            }
            return .init(
                text: text, size: size, calculateTooltip: "Calculate the Size of This Folder",
                sizeOf: shown.folder.map(PathBarRowView.StatusSizeOf.folder))
        }
        guard let summary = shown.selected?.size else { return .init(text: text, size: nil, sizeOf: selectedItems) }
        var size = StatusSummary.selectionSlot(
            summary, offersCalculate: !summary.folderPaths.contains(where: VolumePaths.isVolumeRootPath))
        // Why a selected folder couldn't be measured, which the selection's sum doesn't keep.
        if case .calculate? = size {
            var failure: String?
            for path in summary.folderPaths {
                if case .error(let message) = folderSize(path) {
                    failure = message
                    break
                }
            }
            size = .calculate(failure: failure)
        }
        return .init(
            text: text, size: size,
            calculateTooltip: summary.folderPaths.count == 1
                ? "Calculate the Size of the Selected Folder" : "Calculate the Size of the Selected Folders",
            sizeOf: selectedItems)
    }
}
