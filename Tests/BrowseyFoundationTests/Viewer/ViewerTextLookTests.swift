// Checks how the viewer shows text in a pane (its size, Wrap Lines, Line Numbers): each pane's, the app's the one
// chosen last, read back with a saved tab, old or new, and kept by a tab view
import Foundation
import Testing

@testable import BrowseyFoundation

struct ViewerTextLookTests {
    private static let small = ViewerTextLook(fontSize: 11, wrapLines: false, lineNumbers: true)

    // A pane with nothing of its own starts with the app's, the size and the lines as chosen last.
    @Test func aPaneStartsWithTheApps() {
        var preferences = AppPreferences.defaults()
        preferences.textViewerSettings.text = Self.small
        #expect(PaneViewSizes(preferences).viewerText == Self.small)
        #expect(preferences.textViewerSettings.fontSize == 11 && !preferences.textViewerSettings.wrapLines)
    }

    // A change in a pane goes to the app's part by part: a part another pane changed meanwhile stays.
    @Test func aChangeGoesToTheAppsPartByPart() {
        var preferences = AppPreferences.defaults()
        let before = PaneViewSizes(preferences)
        var after = before
        after.viewerText.fontSize = 18
        // Meanwhile another pane turned Wrap Lines off.
        preferences.textViewerSettings.wrapLines = false
        let next = after.changes(from: before, appliedTo: preferences).textViewerSettings
        #expect(next.fontSize == 18 && !next.wrapLines && next.lineNumbers)
        // Nothing changed: nothing written.
        #expect(before.changes(from: before, appliedTo: preferences) == preferences)
    }

    // Each part is read on its own: one missing or wrong is the one given, a size out of range too; no record, none.
    @Test func eachPartIsReadOnItsOwn() {
        let read = ViewerTextLook.sanitize(
            .object(["fontSize": .number(16.4), "wrapLines": .bool(false), "lineNumbers": .string("no")]),
            defaults: Self.small)
        #expect(read == ViewerTextLook(fontSize: 16, wrapLines: false, lineNumbers: true))
        #expect(ViewerTextLook.sanitize(.object(["fontSize": .number(200)]), defaults: Self.small) == Self.small)
        #expect(ViewerTextLook.sanitize(.number(3)) == nil && ViewerTextLook.sanitize(nil) == nil)
        #expect(Self.small.summary == "11 pt, lines not wrapped, line numbers")
    }

    // A saved tab's panes come back with their own; a pane saved before panes had their own, or with a record not
    // understood, takes the app's.
    @Test func aSavedTabsPanesComeBackWithTheirOwnAndOldOnesWithTheApps() throws {
        let state = AppStateReaderTests.read(
            """
            {"preferences": {"textViewerSettings": {"fontSize": 15, "wrapLines": false, "lineNumbers": false}},
             "windows": [{"id": "window-a",
                          "session": {"openTabs": [{"path": "/Users/demo/a",
                                                    "viewSizes": {"viewerText": {"fontSize": 20, "wrapLines": true}},
                                                    "secondPane": {"path": "/Users/demo/b",
                                                                   "viewSizes": {"viewerText": {"lineNumbers": true}}}},
                                                   {"path": "/Users/demo/c", "viewSizes": {"iconSize": 96}},
                                                   {"path": "/Users/demo/d", "viewSizes": {"viewerText": 3}}]}}]}
            """)
        let app = ViewerTextLook(fontSize: 15, wrapLines: false, lineNumbers: false)
        #expect(state.preferences?.textViewerSettings.text == app)
        let tabs = state.windows?.first?.session.openTabs ?? []
        try #require(tabs.count == 3)
        #expect(tabs.first?.viewSizes?.viewerText == ViewerTextLook(fontSize: 20, wrapLines: true, lineNumbers: false))
        #expect(
            tabs.first?.secondPane?.viewSizes?.viewerText
                == ViewerTextLook(fontSize: 15, wrapLines: false, lineNumbers: true))
        #expect(tabs[1].viewSizes?.viewerText == app)
        #expect(tabs[2].viewSizes?.viewerText == app)
    }

    // A pane's own is written with its tab and read back the same.
    @Test func aPanesOwnIsWrittenAndReadBack() throws {
        var sizes = PaneViewSizes(AppPreferences.defaults())
        sizes.viewerText = Self.small
        let node = try JSONNode.of(sizes)
        #expect(node.object?["viewerText"]?.object?["fontSize"]?.number == 11)
        let back = try node.decode(PaneViewSizes.self)
        #expect(back.viewerText == Self.small)
    }

    // A tab view keeps it all or nothing, on a line of its own; one saved before keeps none.
    @Test func aTabViewKeepsItWhole() throws {
        let keeps = PaneKeeps(viewerText: Self.small)
        #expect(!keeps.isEmpty)
        let read = try JSONNode.of(keeps).decode(PaneKeeps.self)
        #expect(read.viewerText == Self.small)
        let earlier = try JSONNode.of(PaneKeeps(viewerFollows: true)).decode(PaneKeeps.self)
        #expect(earlier.viewerText == nil && PaneKeeps().isEmpty)
    }

    // The Text line of Tab View Options: as the pane has it to begin with, not kept; a change keeps it, alone;
    // listed; shown again when the tab view is edited; kept and let go with the Viewer's other lines.
    @Test func theTextLineIsKeptOnItsOwn() {
        var state = TabViewDraftTests.tab(["/a"])
        state.panes[0].viewerText = Self.small
        var draft = TabViewDraft(tab: state, columnWidth: 1009)
        #expect(draft[.onePane].text == Self.small && !draft[.onePane].keepsText)
        #expect(draft.keeps.pane?.viewerText == nil)
        draft[.onePane].changeText { $0.fontSize = 24 }
        let kept = ViewerTextLook(fontSize: 24, wrapLines: false, lineNumbers: true)
        #expect(draft.keeps.pane?.viewerText == kept && draft.keeps.pane?.rawFiles == nil)
        #expect(SavedViewText.parts(draft.keeps).contains("text: 24 pt, lines not wrapped, line numbers"))
        #expect(draft[.onePane].keptLines(of: .viewer).kept == 1)

        let saved = TabView(id: "t", name: "Saved", keeps: draft.keeps)
        let edited = TabViewDraft(tab: TabViewDraftTests.tab(["/a"]), columnWidth: 1009, editing: saved)
        #expect(edited[.activePane].keepsText && edited[.activePane].text == kept)

        draft[.onePane].keep(linesOf: .viewer, false)
        #expect(!draft[.onePane].keepsText && draft.keeps.pane?.viewerText == nil)
        draft[.onePane].keep(linesOf: .viewer, true)
        let all = draft[.onePane].keptLines(of: .viewer)
        #expect(draft[.onePane].keepsText && all.kept == all.of)
        draft.reset()
        #expect(!draft[.onePane].keepsText)
    }

    // A new tab view on a pane in the Viewer keeps its Text line as it is, with the Viewer's other lines.
    @Test func aNewTabViewOnAViewerKeepsItsText() {
        var state = TabViewDraftTests.tab(["/a"])
        state.panes[0].settings.setView(.viewer, closingTo: .icons)
        state.panes[0].viewerInPlace = true
        state.panes[0].viewerText = Self.small
        let draft = TabViewDraft(tab: state, columnWidth: 1009)
        #expect(draft.keeps.pane?.viewerText == Self.small)
        // A pane not in the Viewer keeps none to begin with.
        #expect(TabViewDraft(tab: TabViewDraftTests.tab(["/a"]), columnWidth: 1009).keeps.pane?.viewerText == nil)
    }
}
