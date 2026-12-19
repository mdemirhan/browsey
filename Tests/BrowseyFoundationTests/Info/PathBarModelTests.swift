import Foundation
import Testing

@testable import BrowseyFoundation

@Suite("path bar")
struct PathBarModelTests {
    /// A measure that gives every label 8 per character and 12 of padding.
    static func measure(_ label: String, _ isActive: Bool, _ collapsed: Bool, _ uncapped: Bool) -> Double {
        Double(label.count) * 8 + 12
    }

    @Test func rootIsMacintoshHD() {
        #expect(PathBarModel.segments("/") == [PathbarSegment(label: "Macintosh HD", path: "/")])
        #expect(PathBarModel.segments("").first?.label == "No folder selected")
    }

    @Test func aPathStartsAtItsVolume() {
        let segments = PathBarModel.segments("/Volumes/Photos/2026/Trip")
        #expect(segments.map(\.label) == ["Photos", "2026", "Trip"])
        #expect(segments.map(\.path) == ["/Volumes/Photos", "/Volumes/Photos/2026", "/Volumes/Photos/2026/Trip"])
        let home = PathBarModel.segments("/Users/demo")
        #expect(home.map(\.label) == ["Macintosh HD", "Users", "demo"])
    }

    @Test func aDisksTrashIsOneSegmentCalledTrash() {
        let inside = PathBarModel.segments("/Volumes/Photos/.Trashes/501/album")
        #expect(inside.map(\.label) == ["Trash", "album"])
        #expect(inside.map(\.path) == ["/Volumes/Photos/.Trashes/501", "/Volumes/Photos/.Trashes/501/album"])
        #expect(PathBarModel.segments("/Volumes/Photos/.Trashes").map(\.label) == ["Photos", ".Trashes"])
        #expect(PathBarModel.segments("/Volumes/Photos//.Trashes/501/album").map(\.label) == ["Trash", "album"])
        #expect(PathBarModel.segments("/.Trashes/501").map(\.label) == ["Macintosh HD", ".Trashes", "501"])
    }

    @Test func theTrashStartsAtASegmentThatGoesToTheOneTrash() {
        let home = "/Users/demo"
        let onHome = PathBarModel.segments("/Users/demo/.Trash/New Folder/aa", homePath: DiskPath(home))
        #expect(onHome.map(\.label) == ["Trash", "New Folder", "aa"])
        #expect(
            onHome.map(\.path) == [
                "/Users/demo/.Trash", "/Users/demo/.Trash/New Folder", "/Users/demo/.Trash/New Folder/aa",
            ])
        #expect(PathBarModel.segments("/Users/demo/.Trash", homePath: DiskPath(home)).map(\.label) == ["Trash"])
        let onDisk = PathBarModel.segments("/Volumes/Photos/.Trashes/501/album", homePath: DiskPath(home))
        #expect(onDisk.map(\.path) == ["/Users/demo/.Trash", "/Volumes/Photos/.Trashes/501/album"])
        #expect(PathBarModel.segments("/Users/demo/.Trash2", homePath: DiskPath(home)).last?.label == ".Trash2")
    }

    // Home's Trash is the folder home spells by its bytes: the same name spelled otherwise is another folder, a disk
    // can keep both, and its segments are its own.
    @Test func homesTrashIsHomeAsItsBytesSpellIt() {
        let home = DiskPath("/Users/caf\u{E9}")
        let composed = PathBarModel.segments("/Users/caf\u{E9}/.Trash/x", homePath: home)
        #expect(composed.map(\.label) == ["Trash", "x"])
        let decomposed = PathBarModel.segments("/Users/cafe\u{301}/.Trash/x", homePath: home)
        #expect(decomposed.map(\.label).first == "Macintosh HD")
        #expect(
            decomposed.map { Array(($0.path?.string ?? "").utf8) }.last == Array("/Users/cafe\u{301}/.Trash/x".utf8))
        // With no home, a disk's Trash goes to its own.
        let onDisk = PathBarModel.segments("/Volumes/Photos/.Trashes/501/a", homePath: nil)
        #expect(onDisk.map(\.path) == ["/Volumes/Photos/.Trashes/501", "/Volumes/Photos/.Trashes/501/a"])
    }

    // A name that starts with a combining mark joins the slash before it into one Character: the path is still
    // compared and split at its slashes, in the Trash and anywhere else.
    @Test func aNameStartingWithACombiningMarkIsItsOwnSegment() {
        let home = "/Users/demo"
        let inTrash = PathBarModel.segments("/Users/demo/.Trash/\u{301}x/y", homePath: DiskPath(home))
        #expect(inTrash.map(\.label) == ["Trash", "\u{301}x", "y"])
        #expect(
            inTrash.map(\.path) == [
                "/Users/demo/.Trash", "/Users/demo/.Trash/\u{301}x", "/Users/demo/.Trash/\u{301}x/y",
            ])
        let elsewhere = PathBarModel.segments("/Users/\u{301}a/b", homePath: DiskPath(home))
        #expect(elsewhere.map(\.label) == ["Macintosh HD", "Users", "\u{301}a", "b"])
        #expect(elsewhere.map(\.path) == ["/", "/Users", "/Users/\u{301}a", "/Users/\u{301}a/b"])
        let onDisk = PathBarModel.segments("/Volumes/Photos/.Trashes/501/\u{301}a", homePath: DiskPath(home))
        #expect(onDisk.map(\.label) == ["Trash", "\u{301}a"])
        #expect(onDisk.map(\.path) == ["/Users/demo/.Trash", "/Volumes/Photos/.Trashes/501/\u{301}a"])
        let underDisk = PathBarModel.segments("/Volumes/Photos/\u{301}a/b", homePath: DiskPath(home))
        #expect(underDisk.map(\.label) == ["Photos", "\u{301}a", "b"])
        #expect(underDisk.map(\.path) == ["/Volumes/Photos", "/Volumes/Photos/\u{301}a", "/Volumes/Photos/\u{301}a/b"])
        #expect(PathBarModel.parentPath("/Users/\u{301}a") == "/Users")
        #expect(PathBarModel.parentPath("/\u{301}a") == "/")
        #expect(PathText2.expandHome("~/\u{301}x", homePath: home).utf8.elementsEqual("/Users/demo/\u{301}x".utf8))
        #expect(PathText2.expandHome("~/a", homePath: home) == "/Users/demo/a")
        #expect(PathText2.expandHome("~", homePath: home) == home)
        #expect(PathText2.expandHome("~a/b", homePath: home) == "~a/b")
    }

    // No folder is one segment that says so and goes nowhere.
    @Test func noFolderIsASegmentWithNoPath() {
        #expect(PathBarModel.segments(nil).map(\.path) == [nil])
        #expect(PathBarModel.segments("").map(\.path) == [nil])
    }

    @Test func parentAndLabel() {
        #expect(PathBarModel.parentPath("/Users") == "/")
        #expect(PathBarModel.parentPath("/Users/demo") == "/Users")
        #expect(PathBarModel.label("/") == "Macintosh HD")
        #expect(PathBarModel.label("/Users/demo") == "demo")
        // The Info panel's Where row and the separators' "Folders in …" call a Trash folder what its segment does.
        #expect(PathBarModel.label("/Users/demo/.Trash", homePath: "/Users/demo") == "Trash")
        #expect(PathBarModel.label("/Volumes/Photos/.Trashes/501") == "Trash")
    }

    @Test func fourSegmentsOrFewerAlwaysShow() {
        let segments = PathBarModel.segments("/a/b/c")
        let items = PathBarModel.visibleItems(segments, availableWidth: 10, expanded: false, measure: Self.measure)
        #expect(items.count == 4)
    }

    @Test func middleSegmentsCollapseBehindTheEllipsisKeepingTheRootAndTheTail() {
        let segments = PathBarModel.segments("/aaaa/bbbb/cccc/dddd/eeee")
        // Roomy enough for the root, the "…" and a tail of two.
        let items = PathBarModel.visibleItems(segments, availableWidth: 330, expanded: false, measure: Self.measure)
        guard case .segment(let first, false, _) = items.first else {
            Issue.record("no root")
            return
        }
        #expect(first.label == "Macintosh HD")
        #expect(items.contains { if case .collapsed = $0 { true } else { false } })
        guard case .segment(let last, true, _) = items.last else {
            Issue.record("no active")
            return
        }
        #expect(last.label == "eeee")
        // Too narrow for the root: it is dropped, and the "…" comes first.
        let narrow = PathBarModel.visibleItems(segments, availableWidth: 200, expanded: false, measure: Self.measure)
        #expect(narrow.first == .collapsed(hiddenCount: 4))
    }

    @Test func theLastResortIsTheEllipsisAndTheCurrentFolder() {
        let segments = PathBarModel.segments("/aaaa/bbbb/cccc/dddd/eeee")
        let items = PathBarModel.visibleItems(segments, availableWidth: 8, expanded: false, measure: Self.measure)
        #expect(items.count == 2)
        #expect(items.first == .collapsed(hiddenCount: 5))
    }

    @Test func expandedShowsEverything() {
        let segments = PathBarModel.segments("/aaaa/bbbb/cccc/dddd/eeee")
        #expect(
            PathBarModel.visibleItems(segments, availableWidth: 100, expanded: true, measure: Self.measure).count == 6)
    }

    @Test func roomLeftOverGoesBackToCutNames() {
        let measure: PathBarModel.Measure = { label, _, _, uncapped in
            let natural = Double(label.count) * 8 + 12
            return uncapped ? natural : min(natural, 100)
        }
        let segments = [
            PathbarSegment(label: "x", path: "/x"),
            PathbarSegment(label: String(repeating: "n", count: 30), path: "/x/n"),
        ]
        let items = PathBarModel.resolve(segments, availableWidth: 400, expanded: false, measure: measure)
        guard case .segment(_, true, let width?) = items.last else {
            Issue.record("not widened")
            return
        }
        #expect(width > 100 && width <= 252)
    }

    @Test func hiddenFoldersLabel() {
        #expect(PathBarModel.showHiddenLabel(1) == "Show 1 More Folder")
        #expect(PathBarModel.showHiddenLabel(3) == "Show 3 More Folders")
    }

    @Test func statusKeepsAtLeastAShareForThePath() {
        // Room for both.
        let roomy = PathBarModel.rowLayout(contentWidth: 800, statusWidth: 100, pathKeeps: 160)
        #expect(roomy.path == 680 && roomy.status == 100)
        // Too narrow: the path keeps what it was given and the status gives way.
        let tight = PathBarModel.rowLayout(contentWidth: 400, statusWidth: 300, pathKeeps: 180)
        #expect(tight.path == 180)
        #expect(tight.status == 200)
        // What fits beside what the path keeps fits whole.
        let fits = PathBarModel.rowLayout(contentWidth: 500, statusWidth: 290, pathKeeps: 160)
        #expect(fits.path == 190 && fits.status == 290)
        #expect(PathBarModel.rowLayout(contentWidth: 400, statusWidth: nil, pathKeeps: 160).path == 400)
    }

    // MARK: Folder menu

    @Test func menuListsAtMost300FoldersCenteredOnTheTickedOne() {
        let folders = (0..<1000).map { PathbarFolder(path: "/f/\($0)", name: "\($0)") }
        let limited = PathbarFolderMenuModel.limit(folders, activePath: "/f/500")
        #expect(limited.shown.count == 300)
        #expect(limited.shown.first?.path == "/f/350")
        #expect(limited.hiddenBefore == 350 && limited.hiddenAfter == 350)
        let start = PathbarFolderMenuModel.limit(folders, activePath: "/f/3")
        #expect(start.hiddenBefore == 0 && start.hiddenAfter == 700)
        let end = PathbarFolderMenuModel.limit(folders, activePath: "/f/999")
        #expect(end.hiddenBefore == 700 && end.hiddenAfter == 0)
        #expect(PathbarFolderMenuModel.limit(Array(folders.prefix(300)), activePath: "/f/1").hiddenAfter == 0)
        #expect(PathbarFolderMenuModel.hiddenLabel(1) == "1 more folder")
        #expect(PathbarFolderMenuModel.hiddenLabel(5) == "5 more folders")
    }

    // MARK: Path editor

    @Test func arrowsPreviewSuggestionsWithWrap() {
        var state = PathSuggestionState(draft: "/Us")
        state.receive([PathSuggestionRow(path: "/Users", name: "Users"), PathSuggestionRow(path: "/Usr", name: "Usr")])
        #expect(state.nextIndex(down: true) == 0)
        #expect(state.nextIndex(down: false) == 1)
        state.previewSuggestion(0)
        #expect(state.displayed == "/Users/")
        #expect(state.previewSelection == NSRange(location: 3, length: 4))
        #expect(state.nextIndex(down: false) == 1)
        state.previewSuggestion(1)
        #expect(state.nextIndex(down: true) == 0)
    }

    @Test func returnGoesToTheHighlightedSuggestionElseTheTrimmedText() {
        var state = PathSuggestionState(draft: "  /Users/demo  ")
        #expect(state.submission == "/Users/demo")
        state.receive([PathSuggestionRow(path: "/Users/demo/Docs", name: "Docs")])
        state.previewSuggestion(0)
        #expect(state.submission == "/Users/demo/Docs")
        state.setDraft("   ")
        #expect(state.submission == nil)
    }

    @Test func acceptingASuggestionFillsItWithATrailingSlash() {
        var state = PathSuggestionState(draft: "/Us")
        let row = PathSuggestionRow(path: "/Users", name: "Users")
        state.receive([row])
        state.accept(row)
        #expect(state.draft == "/Users/")
        #expect(state.suggestions.isEmpty && state.highlighted == -1 && state.preview == nil)
    }

    @Test func theEditorOpensOnAFolderWithASlashAfterIt() {
        #expect(PathSuggestionState.opening("/Users/demo/Desktop") == "/Users/demo/Desktop/")
        #expect(PathSuggestionState.opening("/") == "/")
        #expect(PathSuggestionState.opening("/Volumes/Disk/") == "/Volumes/Disk/")
        #expect(PathSuggestionState.opening(nil) == "")
    }

    @Test func aSlashTypedAfterAPreviewEndingInOneIsNotDoubled() {
        var state = PathSuggestionState(draft: "/Users/demo/Desktop")
        state.receive([PathSuggestionRow(path: "/Users/demo/Desktop", name: "Desktop")])
        state.previewSuggestion(0)
        #expect(state.displayed == "/Users/demo/Desktop/")
        #expect(state.setTyped("/Users/demo/Desktop//") == "/Users/demo/Desktop/")
        #expect(state.draft == "/Users/demo/Desktop/" && state.preview == nil && state.suggestions.isEmpty)
        // Without a preview a typed slash is the field's own: two stay two.
        #expect(state.setTyped("/Users/demo/Desktop//") == "/Users/demo/Desktop//")
        // Any other key after a preview goes on from it.
        state.receive([PathSuggestionRow(path: "/Users/demo/Desktop/Books", name: "Books")])
        state.previewSuggestion(0)
        #expect(state.setTyped("/Users/demo/Desktop/Books/a") == "/Users/demo/Desktop/Books/a")
    }

    @Test func homeShortcutIsExpanded() {
        #expect(PathText2.expandHome("~", homePath: "/Users/demo") == "/Users/demo")
        #expect(PathText2.expandHome("~/Docs", homePath: "/Users/demo") == "/Users/demo/Docs")
        #expect(PathText2.expandHome("~x", homePath: "/Users/demo") == "~x")
        #expect(PathText2.expandHome("~/Docs", homePath: "") == "~/Docs")
    }
}
