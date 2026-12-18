import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import ObjectiveC
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    /// What keeps the Icons view and the Compact List cheap to scroll, and their names whole.
    @MainActor
    @Suite struct GridScrollingTests {
        // A scroll view that overrides the wheel scrolls only as fast as the main thread draws; the Icons view leaves the
        // wheel to AppKit, which scrolls on its own thread. The Compact List turns the wheel sideways, so it can't.
        @Test func theIconsViewKeepsResponsiveScrolling() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsIcons, files: 40)
            let icons = try #require(probe.pane?.scroll)
            #expect(type(of: icons).isCompatibleWithResponsiveScrolling)
            #expect(!icons.wheelScrollsSideways)
            tab.perform(.viewAsList)
            #expect(await waitUntil { probe.compact != nil })
            #expect(probe.compact?.scroll is SidewaysScrollView)
            await harness.close()
        }

        // AppKit visits every view that draws itself, hidden or not, on each frame of a scroll: in the items only the
        // names do, with the badge and the clipboard glyph while they show. The rest draw through their layers.
        @Test func itemsDrawOnlyTheirNamesThemselves() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsIcons, files: 6)
            let first = tab.content.entries[0]
            let second = tab.content.entries[1]
            defer { try? FinderTags.write([], to: first.path.string) }
            let tags = [FinderTag(name: "Red", color: .red), FinderTag(name: "Blue", color: .blue)]
            try FinderTags.write(tags, to: first.path.string)
            tab.content.tagsChanged([first.path])
            tab.content.clipboardMarksChanged(
                ClipboardMarks(
                    ClipboardRules.set(.cut, [DiskPath(second.path.string)], capturedAt: "t"), enabled: true),
                flash: false)
            tab.content.selectionChanged(ContentSelection.of([DiskPath(first.path.string)]))
            #expect(await waitUntil { probe.iconItems[first.name]?.label.tagDots.isHidden == false })
            for item in probe.iconItems.values { Self.expectDrawsOnlyWhatShows(item.view) }
            #expect(probe.iconItems[second.name]?.badge.superview != nil)
            #expect(probe.iconItems[first.name]?.badge.superview == nil)

            tab.perform(.viewAsList)
            #expect(await waitUntil { probe.compactItems[first.name]?.tagDots.isHidden == false })
            probe.layout()
            for item in probe.compactItems.values { Self.expectDrawsOnlyWhatShows(item.view) }
            #expect(probe.compactItems[second.name]?.markGlyph.isHidden == false)
            await harness.close()
        }

        // A name is drawn as its stem and its extension, each rounded up to whole points, which can come to a point more
        // than the name measured whole: the Compact List's items take that room, so no name is cut short.
        @Test func compactListNamesGetTheRoomTheyDrawIn() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, probe) = try await harness.openGrid(.viewAsList, files: 30)
            let tagged = tab.content.entries[3]
            defer { try? FinderTags.write([], to: tagged.path.string) }
            try FinderTags.write([FinderTag(name: "Gray", color: .gray)], to: tagged.path.string)
            tab.content.tagsChanged([tagged.path])
            #expect(await waitUntil { probe.compactItems[tagged.name]?.tagDots.isHidden == false })
            probe.layout()
            let items = probe.compactItems.values
            #expect(!items.isEmpty)
            for item in items {
                #expect(item.label.frame.width + 0.01 >= item.label.textWidth, "\(item.label.stringValue)")
            }
            await harness.close()
        }

        @Test func aNameFitsInItsMeasuredWidthWithoutTruncation() {
            let font = NSFont.systemFont(ofSize: 13)
            for number in 1...99 {
                for ext in ["txt", "kt", "toml"] {
                    let name = "File\(number).\(ext)"
                    let width = MarkedName.nameWidth(name, marks: [], font: font)
                    #expect(TextShortening.shorten(name, maxWidth: Double(width), font: font) == name)
                }
            }
        }

        // Continuous trackpad-cadence scrolling (10ms between frames) streams metadata and tags during the scroll
        // instead of starving until momentum ends, catches the final resting viewport, and navigating from a scrolled
        // long folder into a short folder does not spuriously mark the pane as actively scrolling.
        @Test func continuousScrollStreamsMetadataAndReloadIntoShortFolderDoesNotScroll() async throws {
            let harness = try ExplorerHarness.windowless()
            let longDir = try harness.makeFolder(named: "LongDetails", files: 300)
            let shortDir = try harness.makeFolder(named: "ShortDetails", files: 3)
            let tab = try await harness.open(longDir.path)
            tab.perform(.viewAsDetails)
            try #require(await waitUntil { tab.content.entries.count == 300 && tab.content.pane is ListViewController })
            harness.layout(tab)
            let list = try #require(tab.content.pane as? ListViewController)

            // Wait for initial viewport metadata so mid-scroll arrivals clearly come from scroll requests.
            #expect(await waitUntil { tab.content.metadata(for: tab.content.entries[0].path) != nil })
            // What was asked for during the scroll, by row, to say why a row went without its details.
            let rowOf = Dictionary(uniqueKeysWithValues: tab.content.entries.enumerated().map { ($1.path, $0) })
            var asked: [String] = []
            // A row the scroll passes over. Its read is held until the scroll has come to rest, as a slow disk or a busy
            // Mac can hold it, so the pane may stop it as the row leaves the screen: then the row is asked for again
            // once it's back.
            let passed = 120
            var passedAsked = false
            let (letGo, release) = AsyncStream.makeStream(of: Void.self)
            let real = tab.content.loaders.metadata
            tab.content.loaders.metadata = { folder, paths, listedAdded, listedKinds in
                let rows = paths.compactMap { rowOf[$0] }
                let span = "\(rows.min() ?? -1)...\(rows.max() ?? -1)"
                asked.append(span)
                if !passedAsked, rows.contains(passed) {
                    passedAsked = true
                    // Until let go, or until the read is stopped.
                    for await _ in letGo {}
                }
                let answer = await real(folder, paths, listedAdded, listedKinds)
                asked.append("answered \(span): \(answer.count)")
                return answer
            }

            // Simulate a continuous 120ms live trackpad scroll (10ms frame cadence — would starve a 65ms debounce).
            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: list.scroll)
            #expect(tab.content.isActivelyScrolling)
            let rowPitch = list.layoutMetrics.rowHeight
            for step in 1...12 {
                let targetY = Double(step) * 14.0 * rowPitch
                list.scroll.contentView.scroll(to: NSPoint(x: 0, y: targetY))
                list.scroll.reflectScrolledClipView(list.scroll.contentView)
                try? await Task.sleep(for: .milliseconds(10))
            }
            // The rows were asked for as the scroll passed them, not once it ended.
            #expect(passedAsked, "asked \(asked)")
            // While live scroll is STILL active, the rows it rests on have their details without waiting for
            // didEndLiveScrollNotification.
            let near = try #require(list.entriesNearScreen)
            let restingEntry = tab.content.entries[near.upperBound - 1]
            #expect(await waitUntil { tab.content.metadata(for: restingEntry.path) != nil }, "asked \(asked)")
            release.finish()
            // The row passed over has its details once it's back on screen, whether its read came back or was stopped.
            let passedEntry = tab.content.entries[passed]
            list.scroll.contentView.scroll(to: NSPoint(x: 0, y: Double(passed) * rowPitch))
            list.scroll.reflectScrolledClipView(list.scroll.contentView)
            #expect(
                await waitUntil { tab.content.metadata(for: passedEntry.path) != nil },
                """
                reading \(tab.content.readingMetadata.contains(passedEntry.path.string)), \
                stale \(tab.content.staleMetadata.contains(passedEntry.path.string)), \
                unanswered \(tab.content.unansweredMetadata.contains(passedEntry.path.string)), \
                near screen \(list.entriesNearScreen.map(String.init(describing:)) ?? "none"), asked \(asked)
                """)
            #expect(tab.content.isActivelyScrolling)

            // One final step, then end live scroll: the final resting viewport must load.
            let finalY = Double(tab.content.entries.count - 5) * rowPitch
            list.scroll.contentView.scroll(to: NSPoint(x: 0, y: finalY))
            list.scroll.reflectScrolledClipView(list.scroll.contentView)
            NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: list.scroll)
            let tailEntry = tab.content.entries[tab.content.entries.count - 1]
            #expect(await waitUntil { tab.content.metadata(for: tailEntry.path) != nil })
            #expect(await waitUntil { !tab.content.isActivelyScrolling })

            // Navigating from the scrolled 300-item folder into a 3-item folder shrinks the table and clamps the clip
            // origin during reloadData(); suppression must prevent a spurious active-scrolling transition.
            await tab.navigate(to: DiskPath(shortDir.path))
            try #require(await waitUntil { tab.content.entries.count == 3 })
            harness.layout(tab)
            #expect(!tab.content.isActivelyScrolling)
            #expect(await waitUntil { tab.content.metadata(for: tab.content.entries[0].path) != nil })

            // Verify Compact List (ItemGridPane) also streams tags during continuous scroll and stays idle on reload.
            await tab.navigate(to: DiskPath(longDir.path))
            tab.perform(.viewAsList)
            try #require(
                await waitUntil { tab.content.entries.count == 300 && tab.content.pane is CompactListViewController })
            harness.layout(tab)
            let compact = try #require(tab.content.pane as? CompactListViewController)
            let taggedMid = tab.content.entries[150]
            defer { try? FinderTags.write([], to: taggedMid.path.string) }
            try FinderTags.write([FinderTag(name: "Green", color: .green)], to: taggedMid.path.string)

            NotificationCenter.default.post(name: NSScrollView.willStartLiveScrollNotification, object: compact.scroll)
            let maxX = max(0, Double(compact.collection.frame.width - compact.scroll.contentView.bounds.width))
            for step in 1...12 {
                let targetX = maxX * (Double(step) / 14.0)
                compact.scroll.contentView.scroll(to: NSPoint(x: targetX, y: 0))
                compact.scroll.reflectScrolledClipView(compact.scroll.contentView)
                try? await Task.sleep(for: .milliseconds(10))
            }
            // Scroll directly to the tagged item while live scroll is still active and verify its tag loads live.
            compact.reveal(index: 150)
            #expect(await waitUntil { tab.content.tags(for: taggedMid)?.first?.name == "Green" })
            #expect(tab.content.isActivelyScrolling)
            NotificationCenter.default.post(name: NSScrollView.didEndLiveScrollNotification, object: compact.scroll)
            #expect(await waitUntil { !tab.content.isActivelyScrolling })

            await tab.navigate(to: DiskPath(shortDir.path))
            #expect(await waitUntil { tab.content.entries.count == 3 })
            harness.layout(tab)
            #expect(!tab.content.isActivelyScrolling)
            await harness.close()
        }

        /// Under `view`, the app's own views that draw themselves are names, badges and glyphs, and none is hidden.
        private static func expectDrawsOnlyWhatShows(_ view: NSView) {
            let draw = #selector(NSView.draw(_:))
            let drawsItself =
                class_getMethodImplementation(type(of: view), draw) != class_getMethodImplementation(NSView.self, draw)
            if NSStringFromClass(type(of: view)).hasPrefix("BrowseyAppKit."), drawsItself, !view.wantsUpdateLayer {
                let allowed: [AnyClass] = [
                    IconNameLabel.self, CompactNameLabel.self, ClipboardBadgeView.self, SymbolIconView.self,
                ]
                #expect(allowed.contains { type(of: view) == $0 }, "\(type(of: view))")
                #expect(!view.isHiddenOrHasHiddenAncestor, "\(type(of: view))")
            }
            for child in view.subviews { expectDrawsOnlyWhatShows(child) }
        }
    }
}
