// The Icons view, Previews in Grid and in Rows, and the Compact List with each of the system's scroll bars, and as
// they change while the folder shows
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct GridScrollerStylesTests {
        /// A window on a folder of 60 files of three kinds, grouped by kind, in `mode`, at `size`.
        private func open(_ mode: AppCommand, size: NSSize) async throws -> (
            ExplorerHarness, MainWindowController, ItemGridPane
        ) {
            let harness = try ExplorerHarness.windowless()
            let url = harness.folder.appending("Kinds")
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            for index in 0..<60 {
                let ext = ["txt", "md", "json"][index % 3]
                try "x".write(
                    to: url.appendingPathComponent(String(format: "item-%03d.\(ext)", index)), atomically: true,
                    encoding: .utf8)
            }
            let tab = try await harness.open(url.path)
            tab.perform(mode)
            let probe = GridProbe(tab: tab)
            try #require(await waitUntil { tab.content.entries.count == 60 && probe.pane != nil })
            let kinds = tab.kindGroupTitles(tab.content.entries.map(\.name))
            #expect(kinds.count == 3)
            await tab.group(by: .groupByKind, expecting: kinds)
            tab.window?.setContentSize(size)
            harness.layout(tab)
            probe.layout()
            return (harness, tab, try #require(probe.pane))
        }

        /// The group headers on screen span what the pane shows, and every item on screen is inside it.
        private func expectFitsTheClip(_ pane: ItemGridPane, sourceLocation: SourceLocation = #_sourceLocation) {
            let width = pane.scroll.contentView.bounds.width
            let headers = pane.collection.subviews.compactMap { $0 as? GroupHeaderView }
            #expect(!headers.isEmpty, sourceLocation: sourceLocation)
            for header in headers {
                #expect(header.frame.minX == 0 && header.frame.width == width, sourceLocation: sourceLocation)
            }
            let items = pane.collection.indexPathsForVisibleItems().compactMap { pane.collection.item(at: $0)?.view }
            #expect(!items.isEmpty, sourceLocation: sourceLocation)
            for item in items {
                #expect(item.frame.maxX <= width + 0.5, "\(item.frame) in \(width)", sourceLocation: sourceLocation)
            }
        }

        // The Icons view and Previews in Grid and in Rows scroll up and down: their content is as wide as what the
        // pane shows, less a legacy scroller while it shows, and follows the setting changed while they show.
        @Test(arguments: [AppCommand.viewAsIcons, .viewAsPreviewGrid, .viewAsPreviewRows])
        func theGridsFitWhatThePaneShowsWithEitherScroller(_ mode: AppCommand) async throws {
            let (harness, _, pane) = try await open(mode, size: NSSize(width: 900, height: 420))
            let scroll = pane.scroll
            let whole = scroll.bounds.width
            ScrollerStyles.check(pane.root) { style in
                let clip = scroll.contentView.bounds
                #expect(clip.width == whole - scroll.legacyScrollerWidth)
                #expect(pane.collection.frame.width == clip.width)
                #expect(ScrollerStyles.overhangs(in: scroll).isEmpty, "\(ScrollerStyles.overhangs(in: scroll))")
                expectFitsTheClip(pane)
            }
            await harness.close()
        }

        // The Compact List scrolls sideways: its content is as tall as what the pane shows, less a legacy scroller
        // under it while it shows.
        @Test func theCompactListFitsWhatThePaneShowsWithEitherScroller() async throws {
            let (harness, _, pane) = try await open(.viewAsList, size: NSSize(width: 520, height: 300))
            let compact = try #require(pane as? CompactListViewController)
            let scroll = compact.scroll
            let whole = scroll.bounds.height
            try ScrollerStyles.check(compact.root, scrolls: false) { style in
                let clip = scroll.contentView.bounds
                let scroller = try #require(scroll.horizontalScroller)
                if style == .legacy {
                    #expect(!scroller.isHidden)
                    #expect(clip.height == whole - NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy))
                } else {
                    #expect(clip.height == whole)
                }
                #expect(scroll.verticalScroller?.isHidden != false)
                #expect(pane.collection.frame.height == clip.height)
                #expect(pane.collection.frame.width > clip.width)
                // Each column holds what fits over the scroller: no item is cut under it.
                let items = compact.collection.indexPathsForVisibleItems().compactMap {
                    compact.collection.item(at: $0)?.view
                }
                #expect(!items.isEmpty)
                for item in items { #expect(item.frame.maxY <= clip.height, "\(item.frame) in \(clip.height)") }
            }
            await harness.close()
        }

        // Previews in Rows are shorter at a narrower width: with content that outgrows the pane at its whole width and
        // fits in what a legacy scroller leaves, the scroller would go, the room widen and the scroller come back at
        // every tiling. The content is held a point taller than the room, so the scroller stays, tiling after tiling.
        @Test func previewRowsKeepALegacyScrollerThatTheirNarrowerRowsWouldLose() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsPreviewRows, files: 12)
            let previews = try #require(probe.pane as? PreviewsViewController)
            let window = try #require(tab.window)
            let scroll = previews.scroll
            let scroller = NSScroller.scrollerWidth(for: .regular, scrollerStyle: .legacy)
            ScrollerStyles.switchTo(.overlay, in: previews.root)
            // A width at which the rows are shorter by a few points with a legacy scroller beside them, and short
            // enough for a window that fits the screen.
            var found: (narrow: CGFloat, whole: CGFloat)?
            for width in stride(from: 800.0, through: 1600, by: 7) where found == nil {
                window.setContentSize(NSSize(width: width, height: 500))
                harness.layout(tab)
                probe.layout()
                let room = scroll.contentView.bounds
                let whole = previews.contentSize(viewport: room.size).height
                let narrow = previews.contentSize(viewport: NSSize(width: room.width - scroller, height: room.height))
                    .height
                if whole <= 700, whole - narrow.rounded(.up) >= 4 { found = (narrow.rounded(.up), whole) }
            }
            let (narrow, whole) = try #require(found, "no width makes the rows shorter beside a legacy scroller")
            // The pane as tall as the rows at the narrower width, and shorter than at the whole one.
            let target = narrow + 1
            let content = try #require(window.contentView).frame.size
            window.setContentSize(
                NSSize(width: content.width, height: content.height + target - scroll.contentView.bounds.height))
            harness.layout(tab)
            probe.layout()
            #expect(scroll.contentView.bounds.height == target)
            #expect(previews.contentSize(viewport: scroll.contentView.bounds.size).height == whole)

            for style in [NSScroller.Style.legacy, .overlay, .legacy] {
                ScrollerStyles.switchTo(style, in: previews.root)
                #expect(ScrollerStyles.stillNeedingLayout(in: previews.root).isEmpty)
                let room = scroll.contentView.bounds
                #expect(
                    ScrollerStyles.misfits(in: previews.root).isEmpty, "\(ScrollerStyles.misfits(in: previews.root))")
                guard style == .legacy else {
                    #expect(room.width == scroll.bounds.width)
                    #expect(previews.collection.frame.height == whole)
                    continue
                }
                // The rows fit what the scroller leaves, and are held a point taller, so the scroller stays.
                #expect(ScrollerStyles.showsLegacyScroller(scroll))
                #expect(room.width == scroll.bounds.width - scroller)
                #expect(previews.contentSize(viewport: room.size).height <= room.height)
                #expect(previews.collection.frame.height == room.height + 1)
                var hidden: [Bool] = []
                for _ in 0..<6 {
                    scroll.tile()
                    previews.root.needsLayout = true
                    previews.root.layoutSubtreeIfNeeded()
                    hidden.append(scroll.verticalScroller?.isHidden ?? true)
                }
                #expect(hidden == Array(repeating: false, count: 6))
                #expect(scroll.contentView.bounds.width == room.width)
            }
            await harness.close()
        }
    }
}
