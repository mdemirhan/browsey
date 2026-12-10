import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

/// The columns of a CSV file's table: as wide as what their first rows hold, made at a cost a table of a thousand
/// columns doesn't feel.
@MainActor
struct ViewerTablePreviewTests {
    /// A table of `columns` columns and `rows` rows under the titles, each field `row`'s number spelled out a little
    /// differently in each column, so no two columns measure alike.
    private func table(columns: Int, rows: Int) -> DelimitedText {
        let titles = (0..<columns).map { "Column \($0)" }
        let body = (0..<rows).map { row in
            (0..<columns).map { column in String(repeating: "x", count: (row * 7 + column) % 23) + " \(row)" }
        }
        let text = ([titles] + body).map { $0.joined(separator: ",") }.joined(separator: "\n")
        return DelimitedText.parse(text)!
    }

    /// `table` shown in a window of `size`, as on screen, laid out.
    private func shown(_ table: DelimitedText, size: NSSize = NSSize(width: 1400, height: 900))
        -> (ViewerTablePreview, NSWindow)
    {
        let window = NSWindow(
            contentRect: NSRect(origin: .zero, size: size), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let view = ViewerTablePreview(frame: NSRect(origin: .zero, size: size))
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 13)
        window.contentView = view
        view.show(table, keepingPlace: false)
        view.layoutSubtreeIfNeeded()
        return (view, window)
    }

    /// The columns of `row` that have a cell made.
    private func columnsWithCells(_ view: ViewerTablePreview, row: Int) -> IndexSet {
        IndexSet(
            (0..<view.tableView.numberOfColumns).filter {
                view.tableView.view(atColumn: $0, row: row, makeIfNecessary: false) != nil
            })
    }

    // A wide table makes the cells of the columns in view, not of every column, and makes those that come into view as
    // it scrolls sideways: scrolling a page of a table 150 columns wide took 441 ms in a debug build, a cell made for
    // every column and a line placed for each, and takes 11.
    @Test func aWideTableMakesTheCellsOfTheColumnsInViewAndScrollsAtTheirCost() throws {
        let (view, window) = shown(table(columns: 150, rows: 400))
        defer { window.close() }
        let tableView = view.tableView
        let firstRow = tableView.rows(in: tableView.visibleRect).location
        let inView = tableView.columnIndexes(in: tableView.visibleRect)
        #expect(inView.count < 30)
        #expect(columnsWithCells(view, row: firstRow) == inView)
        let (_, seconds) = CPUTime.measureThread {
            for _ in 0..<10 {
                view.page(1)
                tableView.layoutSubtreeIfNeeded()
                view.displayIfNeeded()
            }
        }
        #expect(seconds < 1, "\(seconds) s for 10 pages")
        // Sideways, the columns that come into view have their cells in the rows shown.
        for _ in 0..<20 { tableView.scrollColumn(forward: true) }
        tableView.layoutSubtreeIfNeeded()
        let row = tableView.rows(in: tableView.visibleRect).location
        let now = tableView.columnIndexes(in: tableView.visibleRect)
        #expect(view.scrollView.contentView.bounds.minX == tableView.rect(ofColumn: 20).minX)
        #expect(now.isSubset(of: columnsWithCells(view, row: row)))
        let cell = try #require(tableView.view(atColumn: now.first!, row: row, makeIfNecessary: false) as? PreviewCell)
        #expect(cell.text.string == ViewerTablePreview.oneLine(view.table!.rows[row + 1][now.first! - 1]))
    }

    // Find draws its marks again in the columns in view only, yet a match in a column far to the side is marked once
    // the step to it brings it into view, and the one left behind loses its mark of the match shown.
    @Test func aMatchInAColumnOutOfViewIsMarkedOnceItComesIntoView() async throws {
        let columns = 150
        let body = (0..<40).map { row in
            (0..<columns).map { column in (row, column) == (1, 2) || (row, column) == (3, 120) ? "needle" : "x" }
        }
        let text = ([(0..<columns).map { "Column \($0)" }] + body).map { $0.joined(separator: ",") }
            .joined(separator: "\n")
        let (view, window) = shown(try #require(DelimitedText.parse(text)))
        defer { window.close() }
        let tableView = view.tableView
        func mark(row: Int, field: Int) -> NSColor? {
            (tableView.view(atColumn: field + 1, row: row, makeIfNecessary: false) as? PreviewCell)?.mark
        }
        #expect(!tableView.columnIndexes(in: tableView.visibleRect).contains(121))

        view.find.find("needle")
        #expect(await waitUntil { view.find.shown == ViewerTablePreview.Cell(row: 1, column: 2) })
        view.layoutSubtreeIfNeeded()
        #expect(mark(row: 1, field: 2) == FindColors.shown)

        view.find.stepMatch(forward: true)
        view.layoutSubtreeIfNeeded()
        #expect(tableView.columnIndexes(in: tableView.visibleRect).contains(121))
        #expect(mark(row: 3, field: 120) == FindColors.shown)
        if let left = mark(row: 1, field: 2) { #expect(left == FindColors.all) }
    }

    // A smaller text size fits more columns: those that come into view have their cells, not only those in view
    // before. Shown again with fewer rows while scrolled right and down (the source edited), it reads only rows there
    // are: the columns, taken out and made again, moved the table's place, which once asked for the rows before.
    @Test func columnsMadeAgainKeepTheirCellsAndAskForNoRowGone() throws {
        let (view, window) = shown(table(columns: 150, rows: 400))
        defer { window.close() }
        let tableView = view.tableView
        func cellsMatchColumnsInView() -> Bool {
            let row = tableView.rows(in: tableView.visibleRect).location
            return tableView.columnIndexes(in: tableView.visibleRect).isSubset(of: columnsWithCells(view, row: row))
        }
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 9)
        view.layoutSubtreeIfNeeded()
        #expect(cellsMatchColumnsInView())

        for _ in 0..<40 { tableView.scrollColumn(forward: true) }
        view.page(5)
        view.layoutSubtreeIfNeeded()
        #expect(view.scrollView.contentView.bounds.minX > 0)
        view.show(table(columns: 120, rows: 30), keepingPlace: true)
        view.layoutSubtreeIfNeeded()
        view.displayIfNeeded()
        #expect(tableView.numberOfRows == 30)
        #expect(cellsMatchColumnsInView())
    }

    // Copy Selected Rows leads the right-click over rows selected, sent to the table or the tree itself: the find bar's
    // field, with the keyboard, would copy its own text.
    @Test func copySelectedRowsIsTheTablesAndTheTrees() throws {
        let (view, window) = shown(table(columns: 3, rows: 10))
        defer { window.close() }
        func rightClick(_ table: NSTableView, row: Int) throws -> NSEvent {
            let rect = table.rect(ofRow: row)
            let point = table.convert(NSPoint(x: rect.midX, y: rect.midY), to: nil)
            let event = NSEvent.mouseEvent(
                with: .rightMouseDown, location: point, modifierFlags: [], timestamp: 0,
                windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)
            return try #require(event)
        }
        // A row not selected is selected by the right-click, as in a list.
        #expect(view.tableView.selectedRowIndexes.isEmpty)
        let rows = try #require(view.tableView.menu(for: try rightClick(view.tableView, row: 2)))
        #expect(view.tableView.selectedRowIndexes == IndexSet(integer: 2))
        #expect(rows.items.first?.title == SelectionMenu.copyRows && rows.items.first?.target === view.tableView)

        let tree = ViewerTreePreview(frame: NSRect(x: 0, y: 0, width: 600, height: 400))
        window.contentView = tree
        guard case .success(let root) = try #require(JSONOutline.parse(#"{"a": 1, "b": [true, null]}"#)) else {
            Issue.record("the JSON wasn't read")
            return
        }
        tree.show(root, keepingPlace: false)
        tree.layoutSubtreeIfNeeded()
        let nodes = try #require(tree.outlineView.menu(for: try rightClick(tree.outlineView, row: 0)))
        #expect(nodes.items.first?.title == SelectionMenu.copyRows && nodes.items.first?.target === tree.outlineView)
    }

    // The page and half-page keys move a row selected, as in the file list: where it lands in view the rows stay, else
    // they move as far, so it keeps its place on screen; at the last row it stays. With none selected only the rows
    // move, as text being read. Home and End select the first and the last row; Space still only moves the rows.
    @Test func thePageKeysMoveTheRowSelected() throws {
        let (view, window) = shown(table(columns: 3, rows: 400), size: NSSize(width: 800, height: 400))
        defer { window.close() }
        let tableView = view.tableView
        let top = { view.scrollView.contentView.bounds.minY }
        let fits = Int(tableView.visibleRect.height / (tableView.rowHeight + tableView.intercellSpacing.height))
        let half = max(1, fits / 2)

        view.page(0.5)
        #expect(tableView.selectedRowIndexes.isEmpty)
        #expect(top() > 0)
        PreviewListKeys.toEnd(tableView, top: true)

        tableView.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        view.page(0.5)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: half))
        #expect(top() == 0)
        view.page(1)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: half + fits - 1))
        // The row selected where the one it moved from was on screen.
        #expect(abs(tableView.rect(ofRow: half + fits - 1).minY - top() - tableView.rect(ofRow: half).minY) < 1)
        view.page(-0.5)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: fits - 1))

        // Several selected: one row moves, alone.
        tableView.selectRowIndexes(IndexSet([3, 5]), byExtendingSelection: false)
        view.page(-1)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: 0))

        let last = tableView.numberOfRows - 1
        PreviewListKeys.moveToEnd(tableView, top: false)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: last))
        #expect(tableView.visibleRect.contains(tableView.rect(ofRow: last)))
        view.page(0.5)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: last))
        PreviewListKeys.moveToEnd(tableView, top: true)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: 0))
        #expect(top() == 0)

        let space = try #require(
            NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                context: nil, characters: " ", charactersIgnoringModifiers: " ", isARepeat: false, keyCode: 49))
        tableView.keyDown(with: space)
        #expect(top() > 0)
        #expect(tableView.selectedRowIndexes == IndexSet(integer: 0))

        // The tree's rows the same.
        let tree = ViewerTreePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 400))
        window.contentView = tree
        let json = "[" + (0..<300).map(String.init).joined(separator: ",") + "]"
        guard case .success(let root) = try #require(JSONOutline.parse(json)) else {
            Issue.record("the JSON wasn't read")
            return
        }
        tree.show(root, keepingPlace: false)
        tree.layoutSubtreeIfNeeded()
        let outline = tree.outlineView
        outline.selectRowIndexes(IndexSet(integer: 0), byExtendingSelection: false)
        tree.page(1)
        let treeFits = Int(outline.visibleRect.height / (outline.rowHeight + outline.intercellSpacing.height))
        #expect(outline.selectedRowIndexes == IndexSet(integer: treeFits - 1))
    }

    // ⌥→ brings the next column to the left edge, ⌥← the one before; at the first, ⌥← stays.
    @Test func optionArrowsScrollAColumnSideways() throws {
        let (view, window) = shown(table(columns: 40, rows: 20), size: NSSize(width: 600, height: 400))
        defer { window.close() }
        let tableView = view.tableView
        let clip = view.scrollView.contentView
        func press(_ key: Int) throws {
            let characters = String(UnicodeScalar(UInt16(key)).map(Character.init)!)
            let event = try #require(
                NSEvent.keyEvent(
                    with: .keyDown, location: .zero, modifierFlags: [.option, .function, .numericPad], timestamp: 0,
                    windowNumber: window.windowNumber, context: nil, characters: characters,
                    charactersIgnoringModifiers: characters, isARepeat: false, keyCode: 0))
            tableView.keyDown(with: event)
        }
        #expect(clip.bounds.minX == 0)
        try press(NSRightArrowFunctionKey)
        #expect(clip.bounds.minX == tableView.rect(ofColumn: 1).minX)
        try press(NSRightArrowFunctionKey)
        #expect(clip.bounds.minX == tableView.rect(ofColumn: 2).minX)
        try press(NSLeftArrowFunctionKey)
        #expect(clip.bounds.minX == tableView.rect(ofColumn: 1).minX)
        try press(NSLeftArrowFunctionKey)
        try press(NSLeftArrowFunctionKey)
        #expect(clip.bounds.minX == 0)
    }

    // Text another font draws (Chinese, Japanese, an emoji), its line taller than the cell's own font's, is drawn,
    // not cut away.
    @Test func textInAnotherFontIsDrawn() throws {
        func ink(_ text: String) throws -> Int {
            let cell = PreviewCell(identifier: NSUserInterfaceItemIdentifier("field"))
            cell.frame = NSRect(x: 0, y: 0, width: 200, height: 22)
            cell.set(text, font: ThemeFonts.sans(13), color: .black, alignment: .left, mark: nil)
            let bitmap = try #require(cell.bitmapImageRepForCachingDisplay(in: cell.bounds))
            cell.cacheDisplay(in: cell.bounds, to: bitmap)
            var dark = 0
            for x in 0..<bitmap.pixelsWide {
                for y in 0..<bitmap.pixelsHigh {
                    if let color = bitmap.colorAt(x: x, y: y), color.alphaComponent > 0.5 { dark += 1 }
                }
            }
            return dark
        }
        #expect(try ink("Tokyo") > 20)
        #expect(try ink("東京都") > 20)
        #expect(try ink("😀") > 20)
        #expect(try ink("ممنون") > 20)
    }

    // A selected row's text is drawn in the color for text on the accent while the table has the keyboard, so names,
    // values and numbers read on it; a cell find marked keeps its own color on its mark, and a row selected where the
    // table hasn't the keyboard, on grey, keeps the theme's.
    @Test func aSelectedRowsTextReadsOnTheAccent() {
        let cell = PreviewCell(identifier: NSUserInterfaceItemIdentifier("field"))
        let theme = NSColor(srgbRed: 0.6, green: 0.1, blue: 0.1, alpha: 1)
        func color(_ cell: PreviewCell) -> NSColor? {
            cell.shownText.attribute(.foregroundColor, at: 0, effectiveRange: nil) as? NSColor
        }
        cell.set("\"FR\"", font: ThemeFonts.mono(13), color: theme, alignment: .left, mark: nil)
        #expect(color(cell) == theme)
        cell.backgroundStyle = .emphasized
        #expect(color(cell) == .alternateSelectedControlTextColor)
        cell.backgroundStyle = .normal
        #expect(color(cell) == theme)
        cell.set("\"FR\"", font: ThemeFonts.mono(13), color: theme, alignment: .left, mark: FindColors.shown)
        cell.backgroundStyle = .emphasized
        #expect(color(cell) == theme)
    }

    // A column is as wide as the widest of its first rows, wherever that is among them, and no wider than its limit.
    @Test func aColumnIsAsWideAsItsWidestFirstRow() throws {
        let rows = (0..<200).map { $0 == 150 ? "WWWWWWWWWWWWWWWW,i" : "ii,\(String(repeating: "W", count: 80))" }
        let text = (["short,long"] + rows).joined(separator: "\n")
        let view = ViewerTablePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 13)
        view.show(try #require(DelimitedText.parse(text)), keepingPlace: false)
        let columns = view.tableView.tableColumns
        let font = ThemeFonts.sans(13)
        let widest = ceil(("WWWWWWWWWWWWWWWW" as NSString).size(withAttributes: [.font: font]).width)
        #expect(columns[1].width == max(widest + 16, 44))
        #expect(columns[2].width == 360)
    }

    @Test func theLongestFieldsAreKeptLongestFirst() {
        let fields = ["bb", "a", "dddd", "", "ccc", "eeeee", "dddd"]
        #expect(ViewerTablePreview.longest(fields, count: 3) == ["eeeee", "dddd", "dddd"])
        #expect(ViewerTablePreview.longest(["x"], count: 3) == ["x"])
        #expect(ViewerTablePreview.longest([String](), count: 3) == [])
    }

    // A field is a number read by its bytes just as it is read as text, ASCII or not.
    @Test func aFieldIsANumberByItsBytesAsByItsText() {
        let fields = [
            "1", " 1,234.5 ", "\t-3e2", "$12", "12%", "$7.5%", "1_000", "+4", ".5", "nan", "inf", "0x1p3", "", "  ",
            "$", "%", "$%", "1 2", "abc", "12a", "1.2.3", ",", "€5", "5 €", "¥1,000", "\u{A0}42\u{A0}", "١٢", "e5",
        ]
        for field in fields {
            let trimmed = field.trimmingCharacters(in: .whitespaces)
            let asText = trimmed.isEmpty ? nil : ViewerTablePreview.isNumber(trimmed)
            #expect(ViewerTablePreview.number(field) == asText, "\(field)")
        }
        #expect(ViewerTablePreview.number(" $1,234 ") == true)
        #expect(ViewerTablePreview.number("Oslo") == false)
        #expect(ViewerTablePreview.number(" ") == nil)
    }

    // A column is of numbers where nine in ten of its first values are, the empty ones not counted.
    @Test func aColumnOfNumbersIsToldFromItsFirstRows() throws {
        let rows = (0..<100).map { "\($0),\($0 % 10 == 0 ? "n/a" : "\($0)"),\($0 % 5 == 0 ? "n/a" : "\($0)"),x" }
        let table = try #require(DelimitedText.parse((["a,b,c,d"] + rows + ["1,,,"]).joined(separator: "\n")))
        #expect(ViewerTablePreview.numericColumns(of: table) == [0, 1])
    }

    // A table a thousand columns wide shows in a fraction of a second: each column measures the few longest of its
    // first rows, not all 200, and tells a column of numbers by its fields' bytes. It took 2.3 s, measuring all of
    // them and reading each field as text; now 0.27 s.
    @Test func aThousandColumnsShowAtOnce() throws {
        let table = table(columns: 1000, rows: 200)
        let view = ViewerTablePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 13)
        let (_, seconds) = CPUTime.measureThread { view.show(table, keepingPlace: false) }
        #expect(view.tableView.tableColumns.count == 1001)
        #expect(seconds < 0.5)
    }

    // Making the columns tells whoever watches the table's frame a few times, not once for each column: every notice
    // costs in proportion to all the app's watchers, and a thousand of them took a minute in a process full of views.
    @Test func makingColumnsTellsTheTablesWatchersAFewTimes() throws {
        let table = table(columns: 1000, rows: 200)
        let view = ViewerTablePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 13)
        let notices = Notices()
        let token = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: view.tableView, queue: nil
        ) { _ in notices.count += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        view.show(table, keepingPlace: false)
        #expect(view.tableView.tableColumns.count == 1001)
        #expect(notices.count < 10, "\(notices.count) notices")
        #expect(view.titles.header.frame.width >= view.tableView.frame.width)
    }

    // A new text size makes the columns again with the rows as they were, so only the notice at the end tells the
    // titles the table's new width.
    @Test func aNewTextSizeTellsTheTitlesTheNewWidth() throws {
        let table = table(columns: 1000, rows: 200)
        let view = ViewerTablePreview(frame: NSRect(x: 0, y: 0, width: 800, height: 600))
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 13)
        view.show(table, keepingPlace: false)
        let before = view.tableView.frame.width
        let notices = Notices()
        let token = NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: view.tableView, queue: nil
        ) { _ in notices.count += 1 }
        defer { NotificationCenter.default.removeObserver(token) }
        view.applyLook(theme: TextViewerTheme.light[0], textSize: 18)
        #expect(view.tableView.frame.width > before)
        #expect(notices.count < 10, "\(notices.count) notices")
        #expect(view.titles.header.frame.width >= view.tableView.frame.width)
    }
}

/// The notices a test's observer counted, on the main thread.
private final class Notices: @unchecked Sendable {
    var count = 0
}
