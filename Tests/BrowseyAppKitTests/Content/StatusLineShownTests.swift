// What a pane's status bar says, from what the pane shows
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

struct StatusLineShownTests {
    private func shown(selected: Int = 0, narrowed: Bool = false) -> PathBarRowView.StatusLine.Shown {
        .init(
            search: nil, listedCount: 240, shownCount: narrowed ? 3 : 240, narrowed: narrowed, selectedCount: selected,
            withSidecars: 0, readingRatings: false, readingDates: false, selected: nil, folder: "/f", sizedFolder: "/f")
    }

    @Test func withNothingSelectedTheFoldersSizeIsSaid() {
        var asked: [String] = []
        let line = PathBarRowView.StatusLine.of(shown()) { path in
            asked.append(path.string)
            return .idle
        }
        #expect(asked == ["/f"])
        #expect(line.sizeOf == .folder(DiskPath("/f")))
        #expect(line.calculateTooltip == "Calculate the Size of This Folder")
        #expect(line.text == "240 items")
    }

    @Test func whatIsHiddenIsCounted() {
        let line = PathBarRowView.StatusLine.of(shown(narrowed: true)) { _ in .idle }
        #expect(line.text == "3 of 240 items")
    }

    // Two folders selected, one that couldn't be measured: Calculate size, with why it couldn't, and the tooltip for
    // folders; the selection's size is of the items selected.
    @Test func aSelectionOfFoldersOffersToMeasureThemAndSaysWhyOneCouldnt() {
        var selected = shown(selected: 2)
        let size = SelectionSize(totalBytes: nil, folderPaths: ["/f/a", "/f/b"], folderSizeEntry: .idle)
        selected.selected = (items: [DiskPath("/f/a"), DiskPath("/f/b")], size: size)
        let line = PathBarRowView.StatusLine.of(selected) { path in
            path == "/f/b" ? .error(message: "Couldn\u{2019}t read \u{201C}b\u{201D}.") : .idle
        }
        #expect(line.text == "2 of 240 selected")
        #expect(line.size == .calculate(failure: "Couldn\u{2019}t read \u{201C}b\u{201D}."))
        #expect(line.calculateTooltip == "Calculate the Size of the Selected Folders")
        #expect(line.sizeOf == .items([DiskPath("/f/a"), DiskPath("/f/b")]))
    }

    // A disk's top folder selected is not offered to be measured: that would walk the whole disk.
    @Test func aDisksTopFolderSelectedIsntOfferedToBeMeasured() {
        var selected = shown(selected: 1)
        let size = SelectionSize(totalBytes: nil, folderPaths: ["/"], folderSizeEntry: .idle)
        selected.selected = (items: [DiskPath("/")], size: size)
        let line = PathBarRowView.StatusLine.of(selected) { _ in .idle }
        #expect(line.size == nil)
    }

    // Search results have the place for their selection's size, and never offer to calculate it.
    @Test func searchResultsSayTheirSelectionsSizeOnly() {
        var results = shown()
        results.search = (isRunning: true, itemsRead: 12)
        var asked = false
        let line = PathBarRowView.StatusLine.of(results) { _ in
            asked = true
            return .idle
        }
        #expect(!asked)
        #expect(line.sizeOf == .items([]))
        #expect(line.size == nil)
    }
}
