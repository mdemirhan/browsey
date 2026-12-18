// Size All Columns to Fit measures every row's values off the main thread, to the same widths as measuring each on it
import AppKit
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ColumnFitTests {
        // The widest text, measured through Core Text in pieces, is the one `NSString.size(withAttributes:)` gives,
        // to the last bit: accents both ways, other scripts, emoji, a name of spaces, and none.
        @Test func theWidestTextIsTheOneTheCellsFontMeasures() {
            let font = ListFonts.row(DesignTokens.details)
            let words = [
                "Report", "Résumé", "Re\u{301}sume\u{301}", "日本語のファイル", "😀 party", "عربي", "WWWWWWWWWW",
                "iiiiiiiiiiiiiiiiiiiiii", "Final draft (copy 2).txt", "   ", "",
            ]
            var texts: [String] = []
            for index in 0..<2000 { texts.append("\(words[index % words.count]) \(index)") }
            texts += words
            func measured(_ text: String) -> Double {
                Double((text as NSString).size(withAttributes: [.font: font]).width)
            }
            for text in words { #expect(WidestText.width(text, font: font) == measured(text), "\(text)") }
            #expect(WidestText(texts, font: font).widest() == texts.map(measured).max())
            #expect(WidestText(["only"], font: font).widest() == measured("only"))
            #expect(WidestText([String](), font: font).widest() == 0)
            // A text that comes back is measured once.
            #expect(WidestText(["a", "a", "b"], font: font).texts.count == 2)
        }

        // A cell's text alone is the text of what the cell shows, in every column, for folders and files, before and
        // after their details are read.
        @Test func aCellsTextIsTheTextItShows() async throws {
            let harness = try ExplorerHarness.windowless()
            let (tab, _) = try await harness.openList()
            let content = tab.content
            let now = RelativeClock.shared.relativeNow
            func check() {
                for entry in content.entries {
                    for column in DetailColumn.allCases where column != .tags && column != .folder {
                        let shown = ListCellText.content(
                            column: column, entry: entry, metadata: content.metadata(for: entry.path),
                            folderSize: content.folderSizeEntry(entry.path.string), now: now,
                            dateTaken: column == .dateTaken ? content.dateTaken(of: entry) : nil
                        ).text
                        let text = ListCellText.text(
                            column: column, entry: entry, metadata: { content.metadata(for: entry.path) },
                            folderSize: { content.folderSizeEntry($0) }, now: now,
                            dateTaken: { content.dateTaken(of: entry) })
                        #expect(text == shown, "\(column) of \(entry.name)")
                    }
                }
            }
            check()
            content.requestMetadata(for: content.entries)
            #expect(await waitUntil { content.entries.allSatisfy { content.metadata(for: $0.path) != nil } })
            check()
            await harness.close()
        }

        // Size All Columns to Fit sets the Name column to its widest name, a long one, as measuring each name in the
        // row's font gives it; and the main thread only reads the texts, a few thousand rows in milliseconds, where
        // measuring them there took a second for ten thousand.
        @Test func sizeAllColumnsToFitMeasuresOffTheMainThreadToTheSameWidths() async throws {
            let harness = try ExplorerHarness.windowless()
            let path = try harness.makeFolder(named: "Many", files: 3000).path
            let long = "A name long enough to be the widest of them all, wider than the column.txt"
            try "x".write(toFile: path + "/" + long, atomically: true, encoding: .utf8)
            let tab = try await harness.open(path)
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.entries.count == 3001 && tab.content.pane is ListViewController })
            harness.layout(tab)
            let content = tab.content
            content.columnWidthsChanged([.name: 200])
            #expect(content.columnState.widths[.name] == 200)

            let layout = DesignTokens.details
            let font = ListFonts.row(layout)
            let widest =
                content.entries.map {
                    Double(($0.name as NSString).size(withAttributes: [.font: font]).width)
                }.max() ?? 0
            let expected = DetailsColumns.clamp(
                (widest + layout.iconSize + layout.nameIconGap).rounded(.up) + layout.fitSlack, column: .name,
                search: false)
            #expect(expected > 200)

            let (_, seconds) = CPUTime.measureThread { content.fitAllColumns() }
            #expect(seconds < 0.15, "\(seconds) s on the main thread")
            #expect(await waitUntil { content.columnState.widths[.name] == expected })
            #expect(Set(content.columnState.widths.keys).isSuperset(of: content.columnState.columns))
            await harness.close()
        }
    }
}
