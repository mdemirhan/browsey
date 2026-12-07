// The lines in place of the items (empty, nothing matching, the filters hiding everything) wrap in a narrow pane and
// stay whole and centered, each in the pane's width
import AppKit
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct ContentStateLayoutTests {
    /// The narrowest pane (`PaneSplit`'s minimum) and a wide one.
    static let narrow: CGFloat = 280
    static let wide: CGFloat = 900

    func shown(_ kind: ContentStateKind, width: CGFloat, searchButton: Bool = false) -> ContentStateView {
        let state = ContentStateView(frame: NSRect(x: 0, y: 0, width: width, height: 500))
        if searchButton { state.onSearchSubfolders = {} }
        state.show(kind, theme: AppearanceModel.shared.theme)
        state.layoutSubtreeIfNeeded()
        return state
    }

    func texts(in state: ContentStateView) -> [ThemedText] {
        ["emptyState.title", "content.state.empty"].flatMap { identified($0, in: state) }.compactMap {
            $0 as? ThemedText
        }
    }

    /// The height of one line of the field's text.
    func lineHeight(_ field: ThemedText) -> CGFloat {
        let one = NSAttributedString(
            string: "X", attributes: field.attributedStringValue.attributes(at: 0, effectiveRange: nil))
        return one.boundingRect(with: NSSize(width: 1000, height: 1000), options: [.usesLineFragmentOrigin]).height
    }

    nonisolated static let kinds: [ContentStateKind] = [
        .filtersMatchNothing(folder: "Documents of a project with a long name", hidden: 3, hideKey: "⇧⌘F"),
        .filtersMatchNothing(folder: "Documents", hidden: 12_345, hideKey: nil),
        .noMatches(query: "a filter typed long enough to be wider than the pane"),
        .empty(text: ContentStateText.empty(path: "/Users/a", hiddenItemCount: 12_345)),
        .search(.noMatches),
    ]

    // In the narrowest pane each line wraps: it lies inside the pane's margins, is laid out tall enough for every line
    // the text takes, and each line is centered; the parts don't overlap.
    @Test(arguments: kinds) func aNarrowPaneWrapsTheLinesInsideIt(kind: ContentStateKind) throws {
        let state = shown(kind, width: Self.narrow)
        let fields = texts(in: state)
        #expect(!fields.isEmpty)
        let margin = CGFloat(ContentStateLayout.standard.emptyPaddingHorizontal)
        for field in fields {
            #expect(!field.usesSingleLineMode)
            #expect(field.lineBreakMode == .byWordWrapping)
            #expect(field.frame.minX >= margin - 0.5)
            #expect(field.frame.maxX <= Self.narrow - margin + 0.5)
            // Laid out for all its lines: the text measured at the frame's width fits the frame.
            #expect(field.frame.height + 0.5 >= field.height(forWidth: field.frame.width))
            #expect(abs(field.frame.midX - Self.narrow / 2) <= 0.5)
            let paragraph = field.attributedStringValue.attribute(.paragraphStyle, at: 0, effectiveRange: nil)
            #expect((paragraph as? NSParagraphStyle)?.alignment == .center)
        }
        let sorted = fields.sorted { $0.frame.minY < $1.frame.minY }
        for (upper, lower) in zip(sorted, sorted.dropFirst()) { #expect(upper.frame.maxY <= lower.frame.minY) }
    }

    // The filters' line, wider than the narrow pane, takes more than one line there, and one line in a wide pane.
    @Test func theFiltersLineTakesTwoLinesInANarrowPaneAndOneInAWideOne() throws {
        let kind = ContentStateKind.filtersMatchNothing(folder: "Documents", hidden: 3, hideKey: "⇧⌘F")
        func line(_ width: CGFloat) throws -> ThemedText {
            try #require(identified("content.state.empty", in: shown(kind, width: width)).first as? ThemedText)
        }
        let narrowLine = try line(Self.narrow)
        #expect(narrowLine.frame.height >= 2 * lineHeight(narrowLine) - 0.5)
        let wideLine = try line(Self.wide)
        #expect(wideLine.frame.height < 2 * lineHeight(wideLine))
        #expect(wideLine.frame.width == wideLine.naturalWidth)
    }

    // Search Subfolders stays under the wrapped lines, centered, in a narrow pane.
    @Test func searchSubfoldersStaysUnderTheWrappedLines() throws {
        let state = shown(
            .noMatches(query: "a filter typed long enough to wrap"), width: Self.narrow, searchButton: true)
        let button = try #require(identified("content.state.button", in: state).first)
        let lowest = try #require(texts(in: state).map(\.frame.maxY).max())
        #expect(button.frame.minY > lowest)
        #expect(abs(button.frame.midX - Self.narrow / 2) <= 1)
    }
}
