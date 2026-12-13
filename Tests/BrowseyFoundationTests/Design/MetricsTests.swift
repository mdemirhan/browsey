import Foundation
import Testing

@testable import BrowseyFoundation

/// What the design's lengths must keep to whatever their values: limits that hold their defaults, scales in order,
/// parts that fit what holds them, and the same value where two places say it. The values themselves aren't typed out
/// again here, as that would only say them twice.
@Suite struct MetricsTests {
    /// Every stored `Double` of `value` by name, for the checks that hold for all of a layout's lengths.
    static func lengths(_ value: Any) -> [(name: String, value: Double)] {
        Mirror(reflecting: value).children.compactMap { child in
            guard let name = child.label, let length = child.value as? Double else { return nil }
            return (name, length)
        }
    }

    @Test func everyLengthIsMoreThanNothing() {
        let metrics = Metrics()
        // Those that may be nothing or less: Compact List's rows touch; the clipboard badge and the eject button reach
        // past the icon's corner and the row's end.
        let mayBeNothingOrLess: Set<String> = [
            "flowList.rowGap", "iconGrid.clipboardBadgeOffset", "sidebar.ejectMarginRight",
        ]
        let layouts: [(String, Any)] = [
            ("typeScale", metrics.typeScale), ("radii", metrics.radii), ("controlHeights", metrics.controlHeights),
            ("explorer", metrics.explorer), ("iconGrid", metrics.iconGrid), ("details", metrics.details),
            ("flowList", metrics.flowList), ("toolbar", metrics.toolbar), ("sidebar", metrics.sidebar),
        ]
        var checked = 0
        for (label, layout) in layouts {
            for (name, value) in Self.lengths(layout) where !mayBeNothingOrLess.contains("\(label).\(name)") {
                checked += 1
                #expect(value > 0 && value.isFinite, "\(label).\(name) is \(value)")
            }
        }
        #expect(checked > 100, "only \(checked) lengths found: the layouts' members are no longer read")
        for value in [
            metrics.scrollbarWidth, metrics.paneHeaderHeight, metrics.breadcrumbRowHeight, metrics.focusRingWidth,
        ] {
            #expect(value > 0)
        }
    }

    // `Metrics` is the same set as `DesignTokens`, as one value.
    @Test func metricsAreTheDesignTokens() {
        let metrics = Metrics()
        #expect(metrics.typeScale == DesignTokens.typeScale)
        #expect(metrics.radii == DesignTokens.radii)
        #expect(metrics.controlHeights == DesignTokens.controlHeights)
        #expect(metrics.explorer == DesignTokens.explorer)
        #expect(metrics.iconGrid == DesignTokens.iconGrid)
        #expect(metrics.details == DesignTokens.details)
        #expect(metrics.flowList == DesignTokens.flowList)
        #expect(metrics.sidebar == DesignTokens.sidebar)
        #expect(metrics.toolbar == DesignTokens.toolbar)
        #expect(metrics.scrollbarWidth == DesignTokens.scrollbarWidth)
        #expect(metrics.paneHeaderHeight == DesignTokens.paneHeaderHeight)
        #expect(metrics.breadcrumbRowHeight == DesignTokens.breadcrumbRowHeight)
        #expect(metrics.focusRingWidth == DesignTokens.focusRingWidth)
        for column in DetailColumn.allCases {
            for search in [false, true] {
                #expect(
                    metrics.columnWidths(column, search: search) == DesignTokens.columnWidths(column, search: search))
            }
        }
    }

    @Test func scalesGoUpInOrder() {
        let type = DesignTokens.typeScale
        let sizes = [type.mini, type.small, type.callout, type.body, type.name, type.title3, type.title2, type.title1]
        #expect(sizes == sizes.sorted() && Set(sizes).count == sizes.count, "\(sizes)")
        #expect(type.mono >= type.mini && type.mono <= type.title1)

        let radii = DesignTokens.radii
        let corners = [radii.xs, radii.control, radii.menu, radii.dialog, radii.capsule]
        #expect(corners == corners.sorted() && Set(corners).count == corners.count, "\(corners)")

        let heights = DesignTokens.controlHeights
        let controls = [heights.small, heights.regular, heights.large, heights.toolbar]
        #expect(controls == controls.sorted() && Set(controls).count == controls.count, "\(controls)")
        // The tallest control fits the toolbar, and a capsule rounds the whole end of every control.
        #expect(heights.toolbar <= DesignTokens.toolbar.minHeight)
        #expect(radii.capsule >= heights.toolbar / 2)
        // A row's corners are at most half its height.
        #expect(DesignTokens.details.rowRadius <= DesignTokens.details.rowHeight / 2)
        #expect(DesignTokens.sidebar.rowRadius <= DesignTokens.sidebar.rowHeight / 2)
    }

    // Each List column's default lies between its least and greatest width, in a folder and in search results, and its
    // header's sort chevron fits the least.
    @Test func everyColumnsDefaultIsWithinItsLimits() {
        let details = DesignTokens.details
        let chevron = details.headerButtonGap + details.sortChevronWidth + details.sortChevronTrailingMargin
        for column in DetailColumn.allCases {
            for search in [false, true] {
                let widths = DesignTokens.columnWidths(column, search: search)
                #expect(
                    widths.min > 0 && widths.min <= widths.defaultWidth && widths.defaultWidth <= widths.max,
                    "\(column)\(search ? " in search results" : ""): \(widths)")
                #expect(chevron < widths.min, "\(column)'s chevron needs \(chevron), its least width is \(widths.min)")
            }
        }
        // The Name column's least width holds its icon, the gap and some of the name.
        let name = DesignTokens.columnWidths(.name)
        #expect(details.iconSize + details.nameIconGap + details.rowPaddingInline * 2 < name.min)
    }

    // The side panes' defaults lie between their limits, which are the preferences' own, and the preferences start at
    // those defaults.
    @Test func thePanesDefaultsAreWithinTheirLimits() {
        let explorer = DesignTokens.explorer
        #expect(
            explorer.treeMinWidth <= explorer.defaultTreeWidth && explorer.defaultTreeWidth <= explorer.treeMaxWidth)
        #expect(
            explorer.inspectorMinWidth <= explorer.defaultInspectorWidth
                && explorer.defaultInspectorWidth <= explorer.inspectorMaxWidth)
        #expect(
            explorer.treeMinWidth < explorer.treeMaxWidth && explorer.inspectorMinWidth < explorer.inspectorMaxWidth)
        #expect(explorer.paneResizeStep < explorer.paneResizeStepLarge)

        let trees = AppPreferenceLimits.treeWidthRange
        let inspectors = AppPreferenceLimits.inspectorWidthRange
        #expect(Double(trees.lowerBound) == explorer.treeMinWidth && Double(trees.upperBound) == explorer.treeMaxWidth)
        #expect(
            Double(inspectors.lowerBound) == explorer.inspectorMinWidth
                && Double(inspectors.upperBound) == explorer.inspectorMaxWidth)
        let preferences = AppPreferences.defaults()
        #expect(Double(preferences.treeWidth) == explorer.defaultTreeWidth)
        #expect(Double(preferences.inspectorWidth) == explorer.defaultInspectorWidth)
    }

    // The Icons view: at every icon size the slider gives, the icon fits its tile, the tile and the label fit the
    // column, and the tile with two lines of name fits the row. The default size is one of those.
    @Test func anIconsTileAndLabelFitItsCellAtEverySize() {
        let grid = DesignTokens.iconGrid
        let range = AppPreferenceLimits.iconSizeRange
        let step = AppPreferenceLimits.iconSizeStep
        #expect(grid.iconSize == Double(AppPreferenceLimits.iconSizeDefault))
        #expect(range.contains(Int(grid.iconSize)) && Int(grid.iconSize) % step == 0)
        #expect(grid.labelLineHeight >= grid.labelFontSize)
        #expect(grid.clipboardBadgeSize < grid.iconSize)
        for size in stride(from: range.lowerBound, through: range.upperBound, by: step) {
            let sized = grid.sized(iconSize: Double(size))
            #expect(sized.iconSize <= sized.iconBoxSize && sized.iconBoxSize <= sized.cellMinWidth, "\(size)")
            #expect(sized.labelWidth <= sized.cellMinWidth && sized.labelTextWidth > 0, "\(size)")
            let tileAndName =
                sized.itemPaddingTop + sized.iconBoxSize + sized.labelGap
                + Double(IconLabel.lineCount) * sized.labelLineHeight + sized.labelPaddingVertical * 2
            #expect(tileAndName <= sized.rowHeight, "\(size): \(tileAndName) in a row of \(sized.rowHeight)")
        }
    }

    // The List view: the icon and the text fit a row, the header's text and separator fit the header, and a size bar
    // leaves the row's edges showing.
    @Test func aListRowsPartsFitTheRow() {
        let details = DesignTokens.details
        #expect(details.iconSize <= details.rowHeight && details.cellFontSize < details.rowHeight)
        #expect(details.headerFontSize < details.headerHeight && details.separatorHeight <= details.headerHeight)
        #expect(details.sortChevronHeight < details.headerHeight)
        #expect(details.separatorWidth <= details.separatorHitWidth)
        #expect(details.rowPaddingInline * 2 == details.rowPadding)
        #expect(details.sizeBarInsetVertical * 2 < details.rowHeight)
        #expect(details.sizeBarAlpha < details.sizeBarSelectedAlpha && details.sizeBarSelectedAlpha <= 1)
    }

    // Compact List: the icon and the text fit a row, a column holds the icon and some of the name, and its width is the
    // preference's default, within the preference's range.
    @Test func aCompactListItemFitsItsColumn() {
        let flow = DesignTokens.flowList
        #expect(flow.iconSize <= flow.rowHeight && flow.fontSize < flow.rowHeight)
        #expect(flow.iconSize + flow.iconGap < flow.itemWidth)
        #expect(flow.columnStep == flow.itemWidth + flow.columnGap)
        #expect(flow.itemWidth == Double(AppPreferenceLimits.compactListWidthDefault))
        #expect(AppPreferenceLimits.compactListWidthRange.contains(AppPreferenceLimits.compactListWidthDefault))
    }

    // The toolbar's search field: least, then resting, then while typed in; the title's text fits the bar.
    @Test func theToolbarsWidthsAreInOrder() {
        let toolbar = DesignTokens.toolbar
        #expect(toolbar.searchMinWidth <= toolbar.searchWidth && toolbar.searchWidth < toolbar.searchFocusedWidth)
        #expect(toolbar.titleFontSize < toolbar.minHeight)
    }

    // The sidebar: its parts start under the window's toolbar band, a row's corners are the controls', and what a row
    // holds fits its height.
    @Test func theSidebarsPartsFitItsRows() {
        let sidebar = DesignTokens.sidebar
        #expect(sidebar.titlebarHeight == DesignTokens.toolbar.minHeight)
        #expect(sidebar.rowRadius == DesignTokens.radii.control)
        for (name, part) in [
            ("icon", sidebar.iconSize), ("symbol", sidebar.symbolPointSize), ("chevron box", sidebar.chevronBox),
            ("eject box", sidebar.ejectBox), ("label", sidebar.labelFontSize),
        ] {
            #expect(part < sidebar.rowHeight, "the \(name), \(part), in a row of \(sidebar.rowHeight)")
        }
        #expect(sidebar.ejectIcon <= sidebar.ejectBox)
        #expect(sidebar.sectionsMaxHeightShare > 0 && sidebar.sectionsMaxHeightShare < 1)
        #expect(sidebar.draggedRowOpacity > 0 && sidebar.draggedRowOpacity < 1)
    }
}
