// Checks that the sidebar's content keeps one width from tiling to tiling, whatever the style of its scroller
import AppKit
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

@MainActor
@Suite struct SidebarScrollGutterTests {
    private func scrollView(_ style: NSScroller.Style, contentHeight: Double) -> SidebarScrollView {
        let scroll = SidebarScrollView(frame: NSRect(x: 0, y: 0, width: 280, height: 300))
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.borderType = .noBorder
        scroll.scrollerStyle = style
        scroll.documentView = NSView(frame: NSRect(x: 0, y: 0, width: 272, height: contentHeight))
        return scroll
    }

    // With scroll bars shown always, or a mouse connected, the scroller takes its width from the content as it tiles.
    // The content was then widened back to the 8 pt gutter's width, narrowed again at the next tiling, and so on:
    // the window drew again at each pass until AppKit gave up and the app was ended.
    @Test func aLegacyScrollerShowingKeepsItsOwnWidthAtEveryTiling() throws {
        let scroll = scrollView(.legacy, contentHeight: 900)
        scroll.tile()
        let width = scroll.contentView.frame.width
        let scroller = try #require(scroll.verticalScroller)
        let scrollerWidth = NSScroller.scrollerWidth(for: scroller.controlSize, scrollerStyle: .legacy)
        #expect(width == 280 - scrollerWidth)
        #expect(scroll.gutter == Double(scrollerWidth))
        scroll.tile()
        #expect(scroll.contentView.frame.width == width)
    }

    @Test func aLegacyScrollerHiddenAndAnOverlayOneLeaveTheGutter() {
        for (style, height) in [(NSScroller.Style.legacy, 100.0), (.overlay, 900)] {
            let scroll = scrollView(style, contentHeight: height)
            scroll.tile()
            #expect(scroll.gutter == 8)
            #expect(scroll.contentView.frame.width == 272)
            scroll.tile()
            #expect(scroll.contentView.frame.width == 272)
        }
    }

    @Test func aListWithNoGutterStillLeavesALegacyScrollerItsWidth() throws {
        let scroll = scrollView(.legacy, contentHeight: 900)
        scroll.gutter = 0
        scroll.tile()
        let scroller = try #require(scroll.verticalScroller)
        #expect(scroll.contentView.frame.width == 280 - scroller.frame.width)
        let hidden = scrollView(.legacy, contentHeight: 100)
        hidden.gutter = 0
        hidden.tile()
        #expect(hidden.contentView.frame.width == 280)
    }

    // The scroller's style changing while the sidebar shows (a mouse plugged in or out, System Settings) lays the list
    // out again, so its column follows the gutter.
    @Test func aChangeOfStyleLaysTheListOutAgain() {
        let holder = NSView(frame: NSRect(x: 0, y: 0, width: 280, height: 300))
        let scroll = scrollView(.overlay, contentHeight: 900)
        holder.addSubview(scroll)
        scroll.tile()
        holder.layoutSubtreeIfNeeded()
        #expect(!holder.needsLayout)
        scroll.scrollerStyle = .legacy
        scroll.tile()
        #expect(holder.needsLayout)
        #expect(scroll.gutter > 8)
        holder.layoutSubtreeIfNeeded()
        scroll.scrollerStyle = .overlay
        scroll.tile()
        #expect(holder.needsLayout)
        #expect(scroll.gutter == 8)
    }

    // A list of the sidebar with more rows than show, its scroll bars changed while it shows: its column is what the
    // gutter leaves each time (the gutter a legacy scroller's width while it shows, 8 otherwise), and the rows' views
    // end inside what the list shows.
    @Test func aListOfRowsFollowsTheScrollBarsChangedWhileItShows() throws {
        try ScrollerStyles.eachOpening { _ in
            let window = NSWindow(
                contentRect: NSRect(x: 0, y: 0, width: 260, height: 300), styleMask: [], backing: .buffered, defer: true
            )
            window.isReleasedWhenClosed = false
            defer { window.close() }
            let list = SidebarListView(subview: .tree)
            window.contentView = list
            list.frame = NSRect(x: 0, y: 0, width: 260, height: 300)
            let rows = (0..<40).map { number in
                let item = TreePresentationItem(
                    id: .filesystem("/Folder \(number)"), kind: .filesystem, label: "Folder \(number)", depth: 0,
                    path: "/Folder \(number)", parentID: nil, expanded: false, canExpand: false)
                return SidebarListRow.item(
                    SidebarRowState(
                        item: item, subview: .tree, selection: .none, menuTarget: false, drop: nil, ejecting: false,
                        dragging: false, dropLine: nil, showsLoading: false, hasDisclosure: true))
            }
            list.apply(rows)
            list.layoutSubtreeIfNeeded()
            let scroll = list.scroll
            let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            ScrollerStyles.check(list) { style in
                let gutter = style == .legacy ? Double(scroller) : 8
                #expect(scroll.gutter == gutter)
                #expect(scroll.contentView.frame.width == 260 - CGFloat(gutter))
                #expect(list.outline.tableColumns.first?.width == 260 - CGFloat(gutter))
                #expect(ScrollerStyles.overhangs(in: scroll).isEmpty, "\(ScrollerStyles.overhangs(in: scroll))")
            }
        }
    }
}
