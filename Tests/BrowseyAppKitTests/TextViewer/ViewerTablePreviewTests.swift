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
}
