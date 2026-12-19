// The path editor's suggestions with each of the system's scroll bars, and as they change while the rows show
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct PathSuggestionsScrollerTests {
    private static let home = DiskPath("/Users/someone")

    private static func suggestions(_ count: Int) -> [PathSuggestionRow] {
        (0..<count).map {
            PathSuggestionRow(path: DiskPath("/Users/someone/Projects/Folder \($0)"), name: "Folder \($0)")
        }
    }

    /// The suggestions shown as the editor shows them: as tall as fits `maxHeight`, as wide as they ask at that height.
    private static func shown(_ count: Int, maxHeight: Double) -> PathSuggestionsView {
        let view = PathSuggestionsView()
        view.show(suggestions(count), highlighted: 0, homePath: home)
        let height = view.height(maxHeight: maxHeight)
        view.frame = NSRect(x: 0, y: 0, width: view.fittingWidth(height: height), height: height)
        view.layoutSubtreeIfNeeded()
        return view
    }

    // More rows than show: they end inside what the list shows, with a legacy scroller beside them or an overlay one
    // over them, as the setting changes while they show; and the list asks for the legacy scroller's room.
    @Test func moreRowsThanShowFitBesideEitherScroller() throws {
        try ScrollerStyles.eachOpening { _ in
            let view = Self.shown(20, maxHeight: 200)
            let height = Double(view.frame.height)
            #expect(height < 2 * PathSuggestionsView.padding + 20 * PathSuggestionsView.rowHeight)
            let scroll = try #require(ScrollerStyles.scrollViews(in: view).first)
            let widest = view.rows.map { Double($0.fittingWidth) }.max() ?? 0
            let scroller = Double(NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
            #expect(widest + 2 * PathSuggestionsView.padding + scroller < PathSuggestionsView.maxWidth)
            ScrollerStyles.check(view) { style in
                let shown = scroll.contentView.bounds.width
                for row in view.rows {
                    #expect(
                        abs(row.frame.maxX - (shown - PathSuggestionsView.padding)) < 0.001, "\(row.frame) in \(shown)")
                }
                let room = style == .legacy ? scroller : 0
                #expect(
                    view.fittingWidth(height: height)
                        == min(
                            PathSuggestionsView.maxWidth,
                            max(PathSuggestionsView.minWidth, widest + 2 * PathSuggestionsView.padding + room)))
            }
        }
    }

    // Rows that all fit ask for no scroller's room, whatever showed before: a longer list shown first, or none.
    @Test func rowsThatFitAskForNoScrollersRoom() {
        let view = Self.shown(20, maxHeight: 200)
        ScrollerStyles.switchTo(.legacy, in: view)
        let wanted = { (view: PathSuggestionsView) in
            max(
                PathSuggestionsView.minWidth,
                (view.rows.map { Double($0.fittingWidth) }.max() ?? 0) + 2 * PathSuggestionsView.padding)
        }
        view.show(Self.suggestions(3), highlighted: 0, homePath: Self.home)
        let height = view.height(maxHeight: 200)
        #expect(height == 2 * PathSuggestionsView.padding + 3 * PathSuggestionsView.rowHeight)
        #expect(view.fittingWidth(height: height) == wanted(view))
        let fresh = PathSuggestionsView()
        for scroll in ScrollerStyles.scrollViews(in: fresh) { scroll.scrollerStyle = .legacy }
        fresh.show(Self.suggestions(3), highlighted: 0, homePath: Self.home)
        #expect(fresh.fittingWidth(height: fresh.height(maxHeight: 200)) == wanted(fresh))
    }
}
