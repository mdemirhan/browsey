// The review as it opens on a window that is never shown
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyOperations
import Foundation
import Testing

@testable import BrowseyAppKit

private func node(_ name: String, conflict: Bool, blocked: String? = nil) -> CopyPasteAnalysisNode {
    let exists = NodeFingerprint(exists: true, kind: .file, size: 1)
    return CopyPasteAnalysisNode(
        id: name, sourcePath: "/src/\(name)", destinationPath: "/dest/\(name)", sourceKind: .file,
        destinationKind: conflict ? .file : .missing, conflictClass: conflict ? .fileConflict : nil,
        sourceFingerprint: exists,
        destinationFingerprint: conflict ? exists : NodeFingerprint(exists: false, kind: .missing),
        children: [], totalNodeCount: 1, conflictNodeCount: conflict ? 1 : 0,
        keepBothDestinationPath: conflict ? "/dest/\(name) copy" : nil, replaceBlockedReason: blocked)
}

private func folder(_ name: String, _ children: [CopyPasteAnalysisNode]) -> CopyPasteAnalysisNode {
    let directory = NodeFingerprint(exists: true, kind: .directory)
    return CopyPasteAnalysisNode(
        id: name, sourcePath: "/src/\(name)", destinationPath: "/dest/\(name)", sourceKind: .directory,
        destinationKind: .directory, conflictClass: .directoryConflict, sourceFingerprint: directory,
        destinationFingerprint: directory, children: children, totalNodeCount: 1 + children.count,
        conflictNodeCount: 1 + children.count, keepBothDestinationPath: "/dest/\(name) copy", replaceBlockedReason: nil)
}

private func report(_ nodes: [CopyPasteAnalysisNode]) -> CopyPasteAnalysisReport {
    CopyPasteAnalysisReport(
        analysisId: "analysis-1", mode: .copy, sourcePaths: nodes.map(\.sourcePath),
        destinationDirectoryPath: "/dest", nodes: nodes, issues: [],
        summary: CopyPasteAnalysisSummary(
            topLevelItemCount: nodes.count, totalNodeCount: nodes.count, totalBytes: Int64(nodes.count),
            fileConflictCount: nodes.filter { $0.conflictClass != nil }.count, directoryConflictCount: 0,
            mismatchConflictCount: 0))
}

/// The review's limit on the rows it draws, on its model: drawing hundreds of real rows takes a second.
@MainActor
@Suite struct ReviewSheetRowLimitTests {
    private func model(_ count: Int, conflict: Bool) -> ReviewSheetModel {
        let nodes = (0..<count).map { node("f\($0).txt", conflict: conflict) }
        return ReviewSheetModel(
            report: report(nodes), action: .paste, policy: WindowWriteActions.safePolicy, now: 0)
    }

    // 300 rows, then all of them once asked for.
    @Test(arguments: [(301, 1), (1_400, 1_100)])
    func aLongListOfConflictsDrawsItsFirstRows(_ count: Int, _ hidden: Int) {
        let model = model(count, conflict: true)
        #expect(model.visibleRows.count == 300)
        #expect(model.hiddenRowCount == hidden)
        model.showAllRows = true
        #expect(model.visibleRows.count == count)
        #expect(model.hiddenRowCount == 0)
    }

    @Test func theLinkCountsInThousands() {
        #expect(ReviewSheetText.showAll(1_400) == "Show all 1,400")
    }

    // A list of exactly the limit has nothing to show.
    @Test func aListOfThreeHundredHidesNothing() {
        let model = model(300, conflict: true)
        #expect(model.visibleRows.count == 300)
        #expect(model.hiddenRowCount == 0)
    }

    // The list of a large operation without conflicts has the same limit.
    @Test func aLargeOperationWithoutConflictsHasTheSameLimit() {
        let model = model(500, conflict: false)
        #expect(!model.hasConflicts)
        #expect(model.visibleRows.count == 300)
        #expect(model.hiddenRowCount == 200)
    }
}

/// What of a report the review reads.
@Suite struct ReviewReportTests {
    private func item(
        _ path: String, _ conflictClass: ConflictClass? = nil, folder: Bool = false,
        _ children: [CopyPasteAnalysisNode] = []
    ) -> CopyPasteAnalysisNode {
        let kind: CopyPasteNodeKind = folder ? .directory : .file
        let there = conflictClass != nil
        return CopyPasteAnalysisNode(
            id: path, sourcePath: "/src/\(path)", destinationPath: "/dest/\(path)", sourceKind: kind,
            destinationKind: there ? kind : .missing, conflictClass: conflictClass,
            sourceFingerprint: NodeFingerprint(exists: true, kind: kind),
            destinationFingerprint: there
                ? NodeFingerprint(exists: true, kind: kind) : NodeFingerprint(exists: false, kind: .missing),
            children: children, totalNodeCount: 1 + children.reduce(0) { $0 + $1.totalNodeCount },
            conflictNodeCount: there ? 1 : 0)
    }

    // It looks inside a folder only when the folder exists on both sides: nothing inside a new folder, the items of
    // a clashing folder, and nothing inside a new folder within it. The counts stay those of the whole report.
    @Test func readsInsideOnlyTheFoldersOnBothSides() {
        let album = item(
            "album", folder: true,
            [item("album/one.jpg"), item("album/raw", folder: true, [item("album/raw/one.dng")])])
        let shared = item(
            "shared", .directoryConflict, folder: true,
            [
                item("shared/clash.txt", .fileConflict), item("shared/deep", folder: true, [item("shared/deep/a.txt")]),
                item("shared/new.txt"),
            ])
        var whole = report([album, shared])
        whole.summary.totalNodeCount = album.totalNodeCount + shared.totalNodeCount

        let review = ReviewReport(whole)

        #expect(review.nodes.map(\.id) == ["album", "shared"])
        #expect(review.nodes[0].children.isEmpty)
        #expect(review.nodes[0].totalNodeCount == 4)
        #expect(review.nodes[1].children.map(\.id) == ["shared/clash.txt", "shared/deep", "shared/new.txt"])
        #expect(review.nodes[1].children[1].children.isEmpty)
        #expect(review.nodes[1].children[1].totalNodeCount == 2)
        #expect(review.summary.totalNodeCount == 9)
    }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ReviewSheetRowsMatrixTests {
        private var reviews: CopyPasteReviewPresenter { CopyPasteReviewPresenter.shared }

        private func open(_ nodes: [CopyPasteAnalysisNode], on window: WritingWindow) throws {
            reviews.review(
                report(nodes), action: .paste, policy: WindowWriteActions.safePolicy, clearsCutClipboard: nil,
                actions: try #require(window.tab.writeActions))
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
        }

        private func showAll(in sheet: CopyPasteReviewSheet) -> SheetLink? {
            findViews("reviewSheet.showAll", in: sheet).first as? SheetLink
        }

        // The link after the first rows lists the rest, once. Views are made for the rows on screen only: scrolling
        // to the end shows the last, and Tab from one row's choice goes on to the next, off screen or not.
        @Test func theLinkListsTheRestOfALongListAndOnlyTheRowsOnScreenHaveViews() async throws {
            let window = try await WritingWindow.open()
            try open((0..<301).map { node("f\($0).txt", conflict: true) }, on: window)
            let sheet = try #require(reviews.sheet)
            #expect(sheet.model.visibleRows.count == 300)
            #expect(sheet.rowViewsShown.count < 60)
            #expect(sheet.rowViewsShown.first?.row?.name == "f0.txt")
            let link = try #require(showAll(in: sheet))
            #expect(link.title == "Show all 301")
            link.sendAction(link.action, to: link.target)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(sheet.model.visibleRows.count == 301)
            #expect(showAll(in: sheet) == nil)
            #expect(sheet.rowViewsShown.count < 60)
            // The end of the list.
            sheet.list.scroll(NSPoint(x: 0, y: sheet.list.bounds.height))
            #expect(sheet.rowViewsShown.contains { $0.row?.name == "f300.txt" })
            #expect(!sheet.rowViewsShown.contains { $0.row?.name == "f0.txt" })
            // Back at the top, Tab goes down the rows' choices past what was on screen.
            sheet.list.scroll(.zero)
            let first = try #require(sheet.rowViewsShown.first { $0.row?.name == "f0.txt" })
            window.tab.window?.makeFirstResponder(first.popUp)
            for _ in 0..<80 { sheet.cycleFocus(backward: false) }
            let focused = try #require(window.tab.window?.firstResponder as? NSView)
            let row = sheet.rowViewsShown.first { focused.isDescendant(of: $0) }
            #expect(row?.row?.name == "f80.txt")
            sheet.cycleFocus(backward: true)
            let back = try #require(window.tab.window?.firstResponder as? NSView)
            #expect(sheet.rowViewsShown.first { back.isDescendant(of: $0) }?.row?.name == "f79.txt")
            sheet.onClose()
            await window.close()
        }

        /// The row whose view holds the keyboard, and whether that view is on screen.
        private func focusedRow(_ sheet: CopyPasteReviewSheet) -> (name: String?, shown: Bool)? {
            guard let focused = sheet.window?.firstResponder as? NSView else { return nil }
            let row = sheet.rowViewsShown.first { focused.isDescendant(of: $0) }
            return (row?.row?.name, !focused.isHiddenOrHasHiddenAncestor)
        }

        // A list that gets shorter under the keyboard (a merged folder set back to Skip) doesn't keep a row that is
        // no longer there: the keyboard goes back to the start button.
        @Test func aListThatShrinksUnderTheKeyboardGivesItBack() async throws {
            let window = try await WritingWindow.open()
            try open(
                [folder("Shared", [node("Shared/a.txt", conflict: true), node("Shared/b.txt", conflict: true)])],
                on: window)
            let sheet = try #require(reviews.sheet)
            let shared = try #require(sheet.model.review.nodes.first)
            sheet.model.choose(.merge, for: shared)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(sheet.rowViewsShown.map { $0.row?.name } == ["Shared", "a.txt", "b.txt"])
            window.tab.window?.makeFirstResponder(sheet.rowViewsShown[2].popUp)
            sheet.model.choose(.skip, for: shared)
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(sheet.rowViewsShown.map { $0.row?.name } == ["Shared"])
            #expect(
                sheet.window?.firstResponder === sheet.primaryButton,
                "\(String(describing: sheet.window?.firstResponder)) primary enabled \(sheet.primaryButton.isEnabled)")
            sheet.onClose()
            await window.close()
        }

        // Rows coming in above the one with the keyboard (new items shown) leave the keyboard with that row.
        @Test func theKeyboardStaysWithItsRowAsRowsComeInAbove() async throws {
            let window = try await WritingWindow.open()
            try open(
                [node("new.txt", conflict: false), node("a.txt", conflict: true), node("b.txt", conflict: true)],
                on: window)
            let sheet = try #require(reviews.sheet)
            let a = try #require(sheet.rowViewsShown.first { $0.row?.name == "a.txt" })
            window.tab.window?.makeFirstResponder(a.popUp)
            sheet.model.showNewItems = true
            window.tab.window?.contentView?.layoutSubtreeIfNeeded()
            #expect(sheet.rowViewsShown.map { $0.row?.name } == ["new.txt", "a.txt", "b.txt"])
            let focused = try #require(focusedRow(sheet))
            #expect(focused.name == "a.txt" && focused.shown)
            sheet.onClose()
            await window.close()
        }

        // Tab into the list from the bar lands on the first row's choice, Shift-Tab from the buttons on the last's,
        // wherever the list is scrolled.
        @Test func tabEntersTheListAtItsEnds() async throws {
            let window = try await WritingWindow.open()
            try open((0..<100).map { node("f\($0).txt", conflict: true) }, on: window)
            let sheet = try #require(reviews.sheet)
            window.tab.window?.makeFirstResponder(sheet.cancelButton)
            sheet.cycleFocus(backward: true)
            #expect(focusedRow(sheet)?.name == "f99.txt")
            #expect(focusedRow(sheet)?.shown == true)
            sheet.cycleFocus(backward: false)
            #expect(sheet.window?.firstResponder === sheet.cancelButton)
            sheet.list.scroll(NSPoint(x: 0, y: sheet.list.bounds.height))
            window.tab.window?.makeFirstResponder(sheet.bar?.control)
            sheet.cycleFocus(backward: false)
            #expect(focusedRow(sheet)?.name == "f0.txt")
            sheet.cycleFocus(backward: true)
            #expect(sheet.window?.firstResponder === sheet.bar?.control)
            sheet.onClose()
            await window.close()
        }

        // A window made taller shows the rows the list now has room for, without a scroll.
        @Test func aTallerWindowShowsTheRowsItHasRoomFor() async throws {
            let window = try await WritingWindow.open()
            try open((0..<60).map { node("f\($0).txt", conflict: true) }, on: window)
            let sheet = try #require(reviews.sheet)
            let tabWindow = try #require(window.tab.window)
            tabWindow.setContentSize(NSSize(width: 1100, height: 2400))
            tabWindow.contentView?.layoutSubtreeIfNeeded()
            let bottom = sheet.scroll.contentView.bounds.maxY
            #expect(bottom > 1000)
            #expect((sheet.rowViewsShown.last?.frame.maxY ?? 0) >= bottom)
            sheet.onClose()
            await window.close()
        }

        // Return on "Show all" lists the rest, and the keyboard goes back to the start button: the link is gone.
        @Test func returnOnShowAllGivesTheKeyboardBack() async throws {
            let window = try await WritingWindow.open()
            try open((0..<301).map { node("f\($0).txt", conflict: true) }, on: window)
            let sheet = try #require(reviews.sheet)
            let link = try #require(showAll(in: sheet))
            window.tab.window?.makeFirstResponder(link)
            DialogKeys.press(36, "\r", in: window.tab.window)
            #expect(sheet.model.visibleRows.count == 301)
            #expect(sheet.window?.firstResponder === sheet.primaryButton)
            sheet.onClose()
            await window.close()
        }

        // An operation without conflicts has no "For all", and its rows say "Adding".
        @Test func anOperationWithoutConflictsListsWhatItAdds() async throws {
            let window = try await WritingWindow.open()
            try open((0..<2).map { node("f\($0).txt", conflict: false) }, on: window)
            let sheet = try #require(reviews.sheet)
            #expect(sheet.bar == nil)
            #expect(sheet.rowViewsShown.first?.actionLabel.stringValue == "Adding")
            #expect(showAll(in: sheet) == nil)
            sheet.onClose()
            await window.close()
        }

        // Replace is offered on a row only where it can be done: elsewhere it is there, disabled,
        // saying why.
        @Test func aRowReplaceCantTakeHasItDisabledWithTheReason() async throws {
            let window = try await WritingWindow.open()
            try open(
                [node("inside", conflict: true, blocked: "contains the pasted item"), node("plain", conflict: true)],
                on: window)
            let sheet = try #require(reviews.sheet)
            let rows = sheet.rowViewsShown
            let blocked = try #require(rows.first { $0.row?.name == "inside" }?.popUp)
            let replace = try #require(blocked.itemArray.first { $0.title.hasPrefix("Replace") })
            #expect(replace.title == "Replace (contains the pasted item)")
            #expect(!replace.isEnabled)
            // The closed menu is as wide as what it can show: the reason widens only the open menu, so the columns
            // of every row keep their room.
            #expect(blocked.preferredWidth < 150)
            let plain = try #require(rows.first { $0.row?.name == "plain" }?.popUp)
            let offered = try #require(plain.itemArray.first { $0.title.hasPrefix("Replace") })
            #expect(offered.title == "Replace")
            #expect(offered.isEnabled)
            sheet.onClose()
            await window.close()
        }

        // The one item of a paste being one Replace can't take, the alert offers Keep Both and no Replace, and
        // says nothing of the Trash (with Replace possible: CopyPasteDialogsTests).
        @Test func aSingleConflictReplaceCantTakeOffersNoReplace() async throws {
            let window = try await WritingWindow.open()
            try open([node("inside", conflict: true, blocked: "contains the pasted item")], on: window)
            let alert = try #require(reviews.alert)
            let titles = alert.buttons.map(\.title)
            #expect(titles.contains("Keep Both"))
            #expect(!titles.contains { $0.hasPrefix("Replace") })
            await window.close()
        }

    }
}

/// The review's and the result's lists with each of the system's scroll bars, and as they change while the sheet shows.
@MainActor
@Suite struct CopyPasteSheetScrollerTests {
    /// `sheet` at a fixed size, in a window never shown, laid out.
    private func laidOut(_ sheet: CopyPasteSheetView) -> NSWindow {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 360), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = sheet
        sheet.layoutSubtreeIfNeeded()
        return window
    }

    /// The list's rows are as wide as what it shows, less a legacy scroller beside them, after each change.
    private func expectRowsFit(_ sheet: CopyPasteSheetView, sourceLocation: SourceLocation = #_sourceLocation) {
        ScrollerStyles.check(sheet, sourceLocation: sourceLocation) { _ in
            let shown = sheet.scroll.contentView.bounds.width
            #expect(sheet.list.frame.width == shown, sourceLocation: sourceLocation)
            #expect(
                ScrollerStyles.overhangs(in: sheet.scroll).isEmpty, "\(ScrollerStyles.overhangs(in: sheet.scroll))",
                sourceLocation: sourceLocation)
        }
    }

    @Test func theReviewsRowsFitBesideEitherScroller() {
        let nodes = (0..<40).map { node("f\($0).txt", conflict: true) }
        let sheet = CopyPasteReviewSheet(
            model: ReviewSheetModel(
                report: report(nodes), action: .paste, policy: WindowWriteActions.safePolicy, now: 0))
        let window = laidOut(sheet)
        defer { window.close() }
        expectRowsFit(sheet)
    }

    @Test func theResultsRowsFitBesideEitherScroller() {
        let items = (0..<40).map {
            ResultItem(sourcePath: DiskPath("/src/f\($0).txt"), destinationPath: nil, status: .failed)
        }
        let sheet = CopyPasteResultSheet(
            text: CopyPasteResultText(action: .paste, targetPath: "/dest", error: nil, items: items, canRetry: true))
        let window = laidOut(sheet)
        defer { window.close() }
        expectRowsFit(sheet)
    }
}
