import Foundation

public enum ContentStateText {
    /// "Loading…" in the list, and "Loading folder…" under a row of the sidebar's tree, show only once a read has
    /// lasted this long: a folder that lists quickly never flashes them.
    public static let loadingDelayMilliseconds = 400.0

    public static let loading = "Loading…"
    public static let errorTitle = "Couldn’t open this folder"
    public static let noFolder = "Select a folder to see what’s in it."

    public static let fullDiskAccessTitle = "Browsey needs Full Disk Access to show the Trash"
    public static let fullDiskAccessMessage =
        "macOS lets only apps with Full Disk Access see what is in the Trash. Turn on Browsey in Privacy & Security → Full Disk Access (add it with + if it is not in the list), then quit and reopen Browsey."
    public static let openPrivacySettings = "Open Privacy Settings"

    /// "Empty folder", with the hidden items a folder that lists nothing has when hidden files are off.
    public static func empty(path: String, hiddenItemCount: Int) -> String {
        if path.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return noFolder }
        if hiddenItemCount > 0 {
            let count = FormatLocale.count(hiddenItemCount)
            return "Empty folder · \(count) hidden \(hiddenItemCount == 1 ? "item" : "items")"
        }
        return "Empty folder"
    }

    public static func noMatches(query: String) -> String { "No items match “\(query)”" }
    public static let noMatchesMessage = "Nothing in this folder has that in its name."
    /// The filter bar's filters leave nothing of a folder.
    public static func filtersMatchNothing(folder: String) -> String { "Nothing in “\(folder)” matches the filters" }
    /// `hideKey`: Hide Filters' key as Settings → Shortcuts has it ("⇧⌘F"), nil with none.
    /// Hiding the bar shows every item and keeps its filters for when it is shown again.
    public static func filtersHide(_ hidden: Int, hideKey: String?) -> String {
        let (counted, them) = hidden == 1 ? ("item is hidden", "it") : ("items are hidden", "them")
        let hide = hideKey.map { "press \($0)" } ?? "choose View ▸ Hide Filters"
        return "\(FormatLocale.count(hidden)) \(counted). Click Clear Filters to show \(them), or \(hide) to hide the "
            + "filter bar, which shows \(them) and keeps the filters for later."
    }
    public static let searchSubfolders = "Search Subfolders"
}

/// The cards of the empty, loading and error states.
public struct ContentStateLayout: Equatable, Sendable {
    public var paddingVertical: Double
    public var paddingHorizontal: Double
    public var gap: Double
    public var cardMarginHorizontal: Double
    public var cardMarginBottom: Double
    public var emptyPaddingVertical: Double
    public var emptyPaddingHorizontal: Double
    /// The empty state is at least the pane's height less this.
    public var emptyHeightReduction: Double
    public var actionsTopMargin: Double

    public static let standard = ContentStateLayout(
        paddingVertical: 16, paddingHorizontal: 18, gap: 8, cardMarginHorizontal: 6, cardMarginBottom: 12,
        emptyPaddingVertical: 48, emptyPaddingHorizontal: 24, emptyHeightReduction: 24, actionsTopMargin: 4)
}
