// The filter bar's menus work by the keys of Tags…: ↓ and ↑ move a highlight over the values (never a heading),
// Return chooses or takes off the one highlighted and nothing with none, typing highlights the first left, Esc empties
// the field; a short list without a field has the same keys itself. The names button's menu ends with Remove All
// Names, which takes the names off and nothing else.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct FilterChoicesTests {
        /// A menu's values, kept as the pane keeps them: a toggle chooses or takes off, and a value chosen that no
        /// item has is listed under "Not in This Folder" only while it is chosen.
        final class Menu {
            var titles: [String]
            var chosen: Set<String> = []
            var missing: [String] = []
            var toggled: [String] = []

            init(_ titles: [String], missingChosen: [String] = []) {
                self.titles = titles
                missing = missingChosen
                chosen = Set(missingChosen.map { "ext:" + $0 })
            }

            var rows: [FilterMenuRow] {
                titles.enumerated().map { index, title in
                    FilterMenuRow(
                        value: FilterValue(id: "ext:" + title, title: title, rank: [0, Double(index)]),
                        count: index + 1, isChosen: chosen.contains("ext:" + title), isMissing: false)
                }
                    + missing.filter { chosen.contains("ext:" + $0) }.map { title in
                        FilterMenuRow(
                            value: FilterValue(id: "ext:" + title, title: title, rank: [0]), count: 0, isChosen: true,
                            isMissing: true)
                    }
            }

            func toggle(_ id: String) -> Bool {
                toggled.append(id)
                if chosen.contains(id) { chosen.remove(id) } else { chosen.insert(id) }
                return true
            }
        }

        func popover(_ menu: Menu) -> FilterChoicesPopover {
            let popover = FilterChoicesPopover(
                group: .fileExtension, rows: { menu.rows }, onToggle: { menu.toggle($0) },
                onClearGroup: { menu.chosen = [] })
            popover.refresh(keeping: nil)
            return popover
        }

        /// A key pressed in the field, as its editor passes it on.
        @discardableResult
        func press(_ selector: Selector, _ popover: FilterChoicesPopover) -> Bool {
            popover.view.control(popover.view.filter, textView: NSTextView(), doCommandBy: selector)
        }

        let down = #selector(NSResponder.moveDown(_:))
        let up = #selector(NSResponder.moveUp(_:))
        let enter = #selector(NSResponder.insertNewline(_:))
        let escape = #selector(NSResponder.cancelOperation(_:))

        var many: [String] { (1...10).map { "e\($0)" } }

        // More values than the menu shows, with each of the system's scroll bars, changed while it is open: the list
        // is as wide as what it shows, less a legacy scroller beside it, so no count is under the scroller.
        @Test func theValuesFitBesideEitherScroller() throws {
            try ScrollerStyles.eachOpening { _ in
                let popover = popover(Menu((1...40).map { "e\($0)" }))
                let view = popover.view
                let window = NSWindow(
                    contentRect: NSRect(origin: .zero, size: view.frame.size), styleMask: [], backing: .buffered,
                    defer: true)
                window.isReleasedWhenClosed = false
                defer { window.close() }
                window.contentView = view
                view.layoutSubtreeIfNeeded()
                let scroll = try #require(view.table.enclosingScrollView)
                ScrollerStyles.check(view) { _ in
                    let shown = scroll.contentView.bounds.width
                    #expect(view.table.frame.width == shown)
                    #expect(view.table.tableColumns.first?.width == shown)
                }
            }
        }

        @Test func theArrowsMoveTheHighlightAndReturnChoosesIt() {
            let menu = Menu(many)
            let popover = popover(menu)
            #expect(popover.view.hasFilter)
            // Nothing is highlighted as it opens, and Return then chooses nothing, as in Tags….
            #expect(popover.view.highlighted == nil)
            #expect(press(enter, popover))
            #expect(menu.toggled.isEmpty)

            press(down, popover)
            #expect(popover.view.highlighted?.value.title == "e1")
            press(down, popover)
            press(down, popover)
            press(up, popover)
            #expect(popover.view.highlighted?.value.title == "e2")
            press(enter, popover)
            #expect(menu.toggled == ["ext:e2"])
            // The value chosen stays highlighted, its ✓ shown: Return again takes it off.
            #expect(popover.view.highlighted?.value.title == "e2")
            #expect(popover.view.highlighted?.isChosen == true)
            press(enter, popover)
            #expect(menu.toggled == ["ext:e2", "ext:e2"])
            #expect(menu.chosen.isEmpty)

            // ↑ from nothing highlighted is the last; at either end the highlight stays.
            let fresh = self.popover(Menu(many))
            press(up, fresh)
            #expect(fresh.view.highlighted?.value.title == "e10")
            press(down, fresh)
            #expect(fresh.view.highlighted?.value.title == "e10")
        }

        @Test func typingHighlightsTheFirstLeftForReturnAndEscEmptiesTheField() {
            let menu = Menu(many)
            let popover = popover(menu)
            popover.view.filter.stringValue = "e1"
            popover.filterChanged()
            #expect(popover.view.items.compactMap(\.row).map(\.value.title) == ["e1", "e10"])
            #expect(popover.view.highlighted?.value.title == "e1")
            press(down, popover)
            press(enter, popover)
            #expect(menu.toggled == ["ext:e10"])

            #expect(press(escape, popover))
            #expect(popover.view.filter.stringValue.isEmpty)
            #expect(popover.view.items.count == 10)
            // The field emptied, nothing is highlighted, as in Tags….
            #expect(popover.view.highlighted == nil)

            // A key the list has no use for is the field's.
            #expect(!press(#selector(NSResponder.deleteBackward(_:)), popover))
        }

        // The heading of the values chosen elsewhere is passed over; one of them taken off leaves the list, and the
        // highlight goes to the value now in its place.
        @Test func theHighlightPassesOverTheHeadingAndStaysWhereAValueLeft() throws {
            let menu = Menu(many, missingChosen: ["gone", "lost"])
            let popover = popover(menu)
            try #require(popover.view.items.count == 13)
            if case .heading(let text) = popover.view.items[10] {
                #expect(text == "Not in This Folder")
            } else {
                Issue.record("no heading")
            }
            press(up, popover)
            #expect(popover.view.highlighted?.value.title == "lost")
            press(up, popover)
            #expect(popover.view.highlighted?.value.title == "gone")
            press(up, popover)
            #expect(popover.view.highlighted?.value.title == "e10")
            press(down, popover)
            #expect(popover.view.highlighted?.value.title == "gone")
            press(enter, popover)
            #expect(menu.toggled == ["ext:gone"])
            #expect(popover.view.items.count == 12)
            #expect(popover.view.highlighted?.value.title == "lost")
            press(enter, popover)
            // No value chosen elsewhere is left, nor the heading: the last value is highlighted.
            #expect(popover.view.items.count == 10)
            #expect(popover.view.highlighted?.value.title == "e10")
        }

        // A list too short for a field has the keyboard itself, with the same keys.
        @Test func aShortListWithoutAFieldHasTheSameKeys() {
            let menu = Menu(["jpg", "png", "raw"])
            let popover = popover(menu)
            #expect(!popover.view.hasFilter)
            #expect(popover.view.filter.isHidden)
            #expect(popover.view.acceptsFirstResponder)
            popover.view.doCommand(by: down)
            popover.view.doCommand(by: down)
            #expect(popover.view.highlighted?.value.title == "png")
            popover.view.doCommand(by: enter)
            #expect(menu.toggled == ["ext:png"])
            #expect(popover.view.highlighted?.value.title == "png")
            // With a field, the field has the keyboard.
            #expect(!self.popover(Menu(many)).view.acceptsFirstResponder)
        }

        // The rows are drawn as Tags… draws its own: highlighted in the accent, a line between one's own tags, the
        // colors and No Tags.
        @Test func theRowsAreDrawnAsTagsDrawsThem() {
            let rows = [FilterValue.tag("Work"), .tag("Green"), .tag("Red"), .noTags].map {
                FilterMenuRow(value: $0, count: 1, isChosen: false, isMissing: false)
            }
            let popover = FilterChoicesPopover(group: .tags, rows: { rows }, onToggle: { _ in true }, onClearGroup: {})
            popover.refresh(keeping: nil)
            let view = popover.view
            #expect(view.table.selectionHighlightStyle == NSTableView.SelectionHighlightStyle.regular)
            let lines = (0..<rows.count).map {
                (view.tableView(view.table, rowViewForRow: $0) as? TagChecklistRowView)?.lineAbove
            }
            #expect(lines == [false, true, false, true])
        }

        // In the Date menu a heading has a line above it, and the row under it none, so no two lines meet.
        @Test func aDateHeadingHasALineAboveAndTheRowUnderItNone() {
            func row(_ title: String, section: FilterMenuRow.Section, line: Bool = false) -> FilterMenuRow {
                var made = FilterMenuRow(
                    value: FilterValue(id: "date:\(title)", title: title, rank: []), count: 1, isChosen: true,
                    section: section)
                made.separatedAbove = line
                return made
            }
            let rows = [
                row("Today", section: .offered), row("No Date", section: .offered, line: true),
                row("2019", section: .missing, line: true), row("2018", section: .missing),
            ]
            let popover = FilterChoicesPopover(group: .date, rows: { rows }, onToggle: { _ in true }, onClearGroup: {})
            popover.refresh(keeping: nil)
            let view = popover.view
            if case .heading(let text) = view.items[2] { #expect(text == "Not in This Folder") } else { Issue.record() }
            let lines = (0..<view.items.count).map {
                (view.tableView(view.table, rowViewForRow: $0) as? TagChecklistRowView)?.lineAbove
            }
            #expect(lines == [false, true, true, false, false])
        }

        // MARK: Remove All Names

        @Test func removeAllNamesTakesOffTheNamesAndNothingElse() async throws {
            let harness = try ExplorerHarness.windowless()
            let path = try harness.makeFolder(named: "Many", files: 30).path
            let tab = try await harness.open(path)
            #expect(await waitUntil { tab.content.entries.count == 30 })
            let content = tab.content
            content.setPaneFilters(
                PaneFilters(
                    isShown: true,
                    names: [NameFilter(text: "0", mode: .contains), NameFilter(text: "1", mode: .fuzzy)],
                    chosen: [.fileExtension: [FilterValue.fileExtension("txt").id]]))
            content.applyFilterKey(.type("2"))
            let bar = content.container.filterBar
            let menu = bar.namesMenu()
            #expect(menu.items.last?.title == "Remove All Names")
            #expect(menu.items.dropLast().last?.isSeparatorItem == true)
            menu.performActionForItem(at: menu.items.count - 1)
            #expect(content.paneFilters.names.isEmpty)
            #expect(content.paneFilters.chosen == [.fileExtension: [FilterValue.fileExtension("txt").id]])
            #expect(content.filter == "2")
            #expect(content.paneFilters.isShown)
            // With no names, the menu has nothing to remove.
            #expect(!bar.namesMenu().items.contains { $0.title == "Remove All Names" })
            await harness.close()
        }
    }
}
