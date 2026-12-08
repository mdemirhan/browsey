// Finding in the viewer's Markdown Preview and in Quick Look's text: every match counted, those near the view marked,
// as the view is scrolled too, at a cost that doesn't grow with the text
import AppKit
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit

@MainActor
struct TextViewFindTests {
    /// A Preview-like text view (TextKit 1) of `lines` lines in a window, and a finder over it.
    private func preview(lines: Int) -> (NSTextView, TextViewFind, NSWindow) {
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 700, height: 500), styleMask: [.titled], backing: .buffered,
            defer: true)
        window.isReleasedWhenClosed = false
        let scroll = NSScrollView(frame: NSRect(x: 0, y: 0, width: 700, height: 500))
        let view = NSTextView(usingTextLayoutManager: false)
        view.frame = scroll.bounds
        view.isVerticallyResizable = true
        view.autoresizingMask = [.width]
        view.textContainer?.widthTracksTextView = true
        view.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude)
        scroll.documentView = view
        scroll.hasVerticalScroller = true
        window.contentView = scroll
        view.string = (0..<lines).map { "Line \($0): the keeper of the lighthouse sees the sea." }.joined(
            separator: "\n")
        let find = TextViewFind { view }
        return (view, find, window)
    }

    private enum Mark { case none, all, shown }

    /// How the character at `location` is marked: as one of every match (the find color, lightly), as the one shown
    /// (fully), or not.
    private func mark(_ view: NSTextView, at location: Int) -> Mark {
        guard
            let color = view.layoutManager?.temporaryAttribute(
                .backgroundColor, atCharacterIndex: location, effectiveRange: nil) as? NSColor
        else { return .none }
        return color.alphaComponent > 0.9 ? .shown : .all
    }

    /// How many runs of the text are marked.
    private func markedRuns(_ view: NSTextView) -> Int { markedRanges(view).count }

    /// The runs of the text that are marked, in order.
    private func markedRanges(_ view: NSTextView) -> [NSRange] {
        guard let layout = view.layoutManager else { return [] }
        let length = (view.string as NSString).length
        var runs: [NSRange] = []
        var location = 0
        while location < length {
            var range = NSRange()
            let value = layout.temporaryAttribute(
                .backgroundColor, atCharacterIndex: location, longestEffectiveRange: &range,
                in: NSRange(location: 0, length: length))
            if value != nil { runs.append(range) }
            location = max(NSMaxRange(range), location + 1)
        }
        return runs
    }

    private func matches(of word: String, in view: NSTextView) -> [NSRange] {
        let string = view.string as NSString
        var found: [NSRange] = []
        var rest = NSRange(location: 0, length: string.length)
        while true {
            let range = string.range(of: word, options: [.caseInsensitive, .diacriticInsensitive], range: rest)
            guard range.location != NSNotFound else { return found }
            found.append(range)
            rest = NSRange(location: NSMaxRange(range), length: string.length - NSMaxRange(range))
        }
    }

    // Every match is counted, the first shown; those in and near the view are marked, those far below aren't.
    @Test func everyMatchIsCountedAndThoseNearTheViewMarked() throws {
        let (view, find, window) = preview(lines: 5_000)
        defer { window.close() }
        let all = matches(of: "lighthouse", in: view)
        find.find("lighthouse")
        #expect(find.matchCount == 5_000 && all.count == 5_000)
        #expect(find.matchIndex == 0)
        #expect(mark(view, at: all[0].location) == .shown)
        #expect(mark(view, at: all[1].location) == .all)
        #expect(mark(view, at: all[4_999].location) == .none, "far below the view")
        let marked = all.filter { mark(view, at: $0.location) != .none }.count
        #expect(marked > 10 && marked < 500, "\(marked) marked")
        #expect(mark(view, at: all[0].location - 1) == .none, "only the match itself")
    }

    // Scrolled to the end, the matches there are marked and those at the top let go but the one shown; Done takes every
    // mark away.
    @Test func scrollingMarksTheMatchesThatComeIntoView() throws {
        let (view, find, window) = preview(lines: 5_000)
        defer { window.close() }
        let all = matches(of: "keeper", in: view)
        find.find("keeper")
        view.scrollToEndOfDocument(nil)
        #expect(mark(view, at: all[4_999].location) == .all)
        #expect(mark(view, at: all[0].location) == .shown, "the one shown stays marked, far above now")
        #expect(mark(view, at: all[1].location) == .none)
        view.scrollToBeginningOfDocument(nil)
        #expect(mark(view, at: all[0].location) == .shown)
        #expect(mark(view, at: all[4_999].location) == .none)
        #expect(markedRuns(view) < 500)
        find.stopFinding()
        #expect(markedRuns(view) == 0)
        #expect(find.matchCount == 0 && find.matchIndex == nil)
        // Scrolled after Done, nothing is marked again.
        view.scrollToEndOfDocument(nil)
        #expect(markedRuns(view) == 0)
    }

    // A step marks the match before as one of all, and the next as the one shown; from the first, back goes round to
    // the last, at the end of the text, where it is marked.
    @Test func aStepMarksTheMatchShownAndGoesRound() throws {
        let (view, find, window) = preview(lines: 5_000)
        defer { window.close() }
        let all = matches(of: "sea", in: view)
        find.find("sea")
        find.stepMatch(forward: true)
        #expect(find.matchIndex == 1)
        #expect(mark(view, at: all[0].location) == .all)
        #expect(mark(view, at: all[1].location) == .shown)
        find.stepMatch(forward: false)
        find.stepMatch(forward: false)
        #expect(find.matchIndex == 4_999)
        #expect(mark(view, at: all[4_999].location) == .shown)
        #expect(mark(view, at: all[4_998].location) == .all)
        #expect(mark(view, at: all[0].location) == .none)
        find.stepMatch(forward: true)
        #expect(find.matchIndex == 0 && mark(view, at: all[0].location) == .shown)
        #expect(mark(view, at: all[4_999].location) == .none)
    }

    // The text set again (the Preview drawn again once its pictures are read, a picture taking the place of its
    // description): the matches are found again in it and marked where they now are, nothing else marked, the one
    // shown kept by its number, or the last when there are fewer now.
    @Test func textSetAgainIsSearchedAgainAndMarkedWhereItsMatchesAre() throws {
        let (view, find, window) = preview(lines: 0)
        defer { window.close() }
        view.string = "# Notes\n\nA lighthouse.\n\nThe lighthouse and the Lighthouse, one more lighthouse.\n"
        find.find("lighthouse")
        #expect(find.matchCount == 4)
        find.stepMatch(forward: false)
        #expect(find.matchIndex == 3)
        // The first match was a picture's description: the picture now stands in its place, one character long.
        view.string = "# Notes\n\n\u{FFFC}\n\nThe lighthouse and the Lighthouse, one more lighthouse.\n"
        find.textChanged()
        let now = matches(of: "lighthouse", in: view)
        #expect(find.matchCount == 3 && now.count == 3)
        #expect(find.matchIndex == 2, "the last, as the one shown was")
        #expect(markedRanges(view) == now)
        #expect(mark(view, at: now[2].location) == .shown)
        #expect(mark(view, at: now[0].location) == .all)
        // Drawn again in another size, the same text: the same matches, the one shown kept.
        find.stepMatch(forward: true)
        view.string = view.string
        find.textChanged()
        #expect(find.matchIndex == 0 && markedRanges(view) == now)
        #expect(mark(view, at: now[0].location) == .shown)
        // With no find going on, a text set again is left alone.
        find.stopFinding()
        view.string = "The lighthouse."
        find.textChanged()
        #expect(find.matchCount == 0 && markedRuns(view) == 0)
    }

    // Text set in place of what was searched, shorter, leaves the matches past its end out, and a step or Done
    // doesn't reach past it.
    @Test func textSetAgainShorterIsNeverMarkedPastItsEnd() throws {
        let (view, find, window) = preview(lines: 400)
        defer { window.close() }
        find.find("lighthouse")
        #expect(find.matchCount == 400)
        view.string = "the lighthouse"
        find.stepMatch(forward: false)
        find.stepMatch(forward: false)
        find.stopFinding()
        #expect(markedRuns(view) == 0)
    }

    /// The middle match of a text of dashes, 60 to a line, shown by a find (stepped to from a match at the top when
    /// `fromTheTop`), so the view is scrolled to it; then "sea" put in place of the dashes over each edge of the
    /// characters marked around the view, the text keeping its lines and the view its place, and the text searched
    /// again. `starting` runs over the span's start, `ending` over its end, each with one character outside it.
    private func matchesOverTheEdges(fromTheTop: Bool) throws -> (
        view: NSTextView, find: TextViewFind, window: NSWindow, span: NSRange, starting: NSRange, ending: NSRange
    ) {
        let (view, find, window) = preview(lines: 0)
        let line = String(repeating: "-", count: 60)
        view.string = Array(repeating: line, count: 1_000).joined(separator: "\n")
        let storage = try #require(view.textStorage)
        func put(_ text: String, at location: Int) {
            storage.replaceCharacters(in: NSRange(location: location, length: (text as NSString).length), with: text)
        }
        let top = 10
        let middle = 500 * 61 + 10
        put("sea", at: middle)
        if fromTheTop { put("sea", at: top) }
        find.find("sea")
        if fromTheTop { find.stepMatch(forward: true) }
        let span = try #require(find.markedSpan)
        let starting = NSRange(location: span.location - 1, length: 3)
        let ending = NSRange(location: NSMaxRange(span) - 2, length: 3)
        let string = view.string as NSString
        // Within a line of dashes, past the match at the top.
        try #require(starting.location > top + 3 && NSMaxRange(ending) < string.length)
        try #require(string.substring(with: starting) == "---" && string.substring(with: ending) == "---")
        if fromTheTop { put("---", at: top) }
        put("sea", at: starting.location)
        put("sea", at: ending.location)
        find.textChanged()
        try #require(find.markedSpan == span, "marked around the same characters in view")
        return (view, find, window, span, starting, ending)
    }

    // A match running over the start or the end of the characters marked around the view is marked only within them,
    // so Done takes every mark away.
    @Test func matchesOverTheEdgesOfWhatIsMarkedLeaveNoMarkAfterDone() throws {
        let (view, find, window, _, starting, ending) = try matchesOverTheEdges(fromTheTop: true)
        defer { window.close() }
        #expect(find.matchIndex == 1, "the middle one shown")
        #expect(mark(view, at: starting.location) == .none, "before the span")
        #expect(mark(view, at: starting.location + 1) == .all)
        #expect(mark(view, at: ending.location + 1) == .all)
        #expect(mark(view, at: ending.location + 2) == .none, "past the span")
        find.stopFinding()
        #expect(markedRuns(view) == 0)
    }

    // A match shown over the start of what is marked, marked whole, is left by a step to one in view as one of all
    // within what is marked only, so Done takes every mark away.
    @Test func aStepFromAMatchShownOverTheEdgeLeavesNoMarkAfterDone() throws {
        let (view, find, window, span, starting, _) = try matchesOverTheEdges(fromTheTop: false)
        defer { window.close() }
        #expect(find.matchIndex == 0)
        #expect(mark(view, at: starting.location) == .shown, "the one shown is marked whole")
        find.stepMatch(forward: true)
        #expect(find.matchIndex == 1 && find.markedSpan == span, "a step within what is marked")
        #expect(mark(view, at: starting.location) == .none, "before the span")
        #expect(mark(view, at: starting.location + 1) == .all)
        find.stopFinding()
        #expect(markedRuns(view) == 0)
    }

    // A find over a megabyte and a half whose 250,000 matches are one letter's, typed first into the find bar, costs
    // about what looking through the text costs, and a step costs next to nothing. Marking every match took 0.40 s
    // where the search alone took 0.16, and 100 steps 26 s; now 0.17 s and 1 ms.
    @Test func findingALetterInALongTextCostsAboutItsSearch() throws {
        let (view, find, window) = preview(lines: 28_000)
        defer { window.close() }
        let string = view.string as NSString
        let (all, search) = CPUTime.measureThread { matches(of: "e", in: view) }
        #expect(all.count > 250_000)
        // Laid out once, as the view on screen is before anything is found in it.
        view.layoutManager?.ensureLayout(for: try #require(view.textContainer))
        let (_, found) = CPUTime.measureThread { find.find("e") }
        #expect(find.matchCount == all.count)
        #expect(found < search * 2 + 0.03, "find \(found) s, the search alone \(search) s, \(string.length) characters")
        let (_, steps) = CPUTime.measureThread {
            for _ in 0..<100 { find.stepMatch(forward: true) }
        }
        #expect(steps < 0.1, "100 steps \(steps) s")
        #expect(find.matchIndex == 100)
    }
}
