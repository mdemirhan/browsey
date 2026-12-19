import BrowseyTestSupport
// The rules of the Go To box without its views: mode, rows, selection, keys, label, hint, empty texts, submit, and
// when completions are asked for
import Foundation
import Testing

@testable import BrowseyFoundation

@MainActor
struct GoToBoxStateTests {
    static let home = "/Users/demo"

    static func place(_ path: String, _ name: String, _ score: Double, favorite: Bool = false, visited: Bool = true)
        -> Place
    {
        Place(
            path: DiskPath(path), name: name, displayPath: path.replacingOccurrences(of: home, with: "~"),
            isFavorite: favorite,
            isVisited: visited, score: score)
    }

    static let places: [Place] = [
        place("/Users/demo/src/browsey", "browsey", 9),
        place("/Users/demo/Downloads", "Downloads", 4, favorite: true),
        place("/Users/demo/src/render-farm", "render-farm", 2),
        place("/Users/demo/Desktop", "Desktop", 0, favorite: true, visited: false),
    ]

    private func names(_ state: GoToBoxState) -> [String] { state.rows.map(\.name) }
    private func selected(_ state: GoToBoxState) -> String? { state.selectedRow?.name }

    @Test func opensListingThePlacesInUseWithTheTopOneSelected() {
        let state = GoToBoxState(places: Self.places)
        #expect(state.text.isEmpty)
        #expect(state.label == "Recent and favorite folders")
        #expect(names(state) == ["browsey", "Downloads", "render-farm", "Desktop"])
        #expect(selected(state) == "browsey")
        #expect(state.rows.map(\.detail) == ["~/src", "~", "~/src", "~"])
        #expect(state.submitValue == "/Users/demo/src/browsey")
        #expect(state.hint == "⌘⌫ Remove from List   ⌘↩ New Tab")
    }

    // Go To's hint names ⌘↩ last, whatever else it names; a box choosing a folder for items opens no tab.
    @Test func goToHintsTheNewTabKeyAndAFolderChoiceDoesNot() {
        var choosing = GoToBoxState(places: Self.places, purpose: .chooseFolder)
        #expect(choosing.hint == nil)
        _ = choosing.setText("d")
        #expect(choosing.hint == "⌘⌫ Remove from List")
        _ = choosing.setText("/Users/de")
        choosing.setCompletions([GoToCompletion(path: "/Users/demo", name: "demo")])
        #expect(choosing.hint == "⇥ Complete")
    }

    @Test func findsByLettersMarksThemAndMovesTheSelectionWithinTheEnds() {
        var state = GoToBoxState(places: Self.places)
        #expect(state.setText("d") == .none)
        #expect(names(state) == ["Downloads", "Desktop", "render-farm"])
        #expect(selected(state) == "Downloads")
        #expect(state.label == "3 matches")
        #expect(state.rows.map(\.nameRanges) == [[0..<1], [0..<1], [3..<4]])
        state.moveSelection(1)
        #expect(selected(state) == "Desktop")
        state.moveSelection(1)
        state.moveSelection(1)
        #expect(selected(state) == "render-farm")
        state.moveSelection(-1)
        state.moveSelection(-1)
        #expect(selected(state) == "Downloads")
        // ↑ from the first row gives the field what was typed back.
        state.moveSelection(-1)
        #expect(state.text == "d")
        #expect(selected(state) == "Downloads")
        #expect(state.click(1) == .submit(.row(path: "/Users/demo/Desktop", isDirectory: true)))
        _ = state.setText("zzz")
        #expect(state.rows.isEmpty)
        #expect(
            state.emptyText
                == "Nothing recent, favorite or in this folder has that name. Start with /, ~ or ./ to type a path.")
        #expect(!state.canSubmit)
        #expect(state.pressReturn() == .none)
        _ = state.setText("downloads")
        #expect(state.label == "1 match")
    }

    // The folders in the folder on screen are found by name after the places, each once, said to be in this folder,
    // and can't be forgotten; none is listed before something is typed, and the folder they are in matches none.
    @Test func findsTheFoldersOfTheFolderOnScreenAfterThePlaces() {
        let here = "/Users/demo/src/browsey"
        var state = GoToBoxState(
            places: Self.places,
            subfolders: [
                GoToCompletion(path: "\(here)/Docs", name: "Docs"),
                GoToCompletion(path: "\(here)/Sources", name: "Sources"),
                GoToCompletion(path: "/Users/demo/Downloads", name: "Downloads"),
            ])
        #expect(names(state) == ["browsey", "Downloads", "render-farm", "Desktop"])
        _ = state.setText("do")
        #expect(names(state) == ["Downloads", "Desktop", "Docs"])
        #expect(state.rows.last?.detail == GoToBoxState.inThisFolder)
        #expect(state.rows.last?.nameRanges == [0..<2])
        #expect(state.rows.last?.canForget == false)
        state.moveSelection(1)
        state.moveSelection(1)
        #expect(state.submitValue == "\(here)/Docs")
        _ = state.setText("browsey")
        #expect(names(state) == ["browsey"])
    }

    // ⌘⌫ forgets an opened folder, never a favorite that was never opened.
    @Test func forgetsTheSelectedOpenedFolderOnly() {
        var state = GoToBoxState(places: Self.places)
        #expect(state.forgetKey() == .forget("/Users/demo/src/browsey"))
        state.forgetPlace("/Users/demo/src/browsey")
        #expect(names(state) == ["Downloads", "render-farm", "Desktop"])
        #expect(selected(state) == "Downloads")
        _ = state.setText("desk")
        #expect(selected(state) == "Desktop")
        #expect(state.forgetKey() == nil)
        #expect(state.hint == "⌘↩ New Tab")
        let noForget = GoToBoxState(places: Self.places, canForgetPlaces: false)
        #expect(noForget.forgetKey() == nil)
        #expect(noForget.hint == "⌘↩ New Tab")
    }

    @Test func completesAPathFolderByFolder() {
        var state = GoToBoxState(places: Self.places)
        #expect(state.setText("de") == .none)
        #expect(state.setText("/Users/de") == .requestCompletions("/Users/de"))
        // The opened folders are not offered for a path.
        #expect(state.rows.isEmpty)
        #expect(state.emptyText == "No items match this path")
        state.setCompletions([
            GoToCompletion(path: "/Users/demo", name: "demo"), GoToCompletion(path: "/Users/desktop", name: "desktop"),
        ])
        #expect(names(state) == ["demo", "desktop"])
        #expect(state.label == "2 matches")
        #expect(state.hint == "⇥ Complete   ⌘↩ New Tab")
        #expect(state.selectedRow == nil)
        #expect(state.submitValue == "/Users/de")
        // Tab completes with the first folder and moves on to what is inside it.
        #expect(state.tab() == .requestCompletions("/Users/demo/"))
        #expect(state.text == "/Users/demo/")
        #expect(state.rows.isEmpty)
        state.setCompletions([GoToCompletion(path: "/Users/demo/src", name: "src")])
        state.moveSelection(1)
        #expect(selected(state) == "src")
        // ↓ shows the folder in the field, as typed from "/"; Return opens it at once.
        #expect(state.text == "/Users/demo/src/")
        #expect(state.pressReturn() == .submit(.row(path: "/Users/demo/src", isDirectory: true)))
        // Tab with nothing listed moves the focus.
        _ = state.setText("/nowhere")
        #expect(state.tab() == nil)
    }

    // A typed path opens as typed, trimmed.
    @Test func opensATypedPathWithoutChoosingACompletion() {
        var state = GoToBoxState(places: Self.places)
        _ = state.setText(" ~/Documents ")
        #expect(state.isPathMode)
        #expect(state.pressReturn() == .submit(.typed("~/Documents")))
        state.submitting = true
        #expect(!state.canSubmit)
    }

    // While a folder is being gone to or moved into, a click or Return asks for nothing more: a double click on a
    // place in Move To starts one move, not two.
    @Test func doesNothingMoreWhileSubmitting() {
        var state = GoToBoxState(places: Self.places)
        #expect(state.click(0) == .submit(.row(path: "/Users/demo/src/browsey", isDirectory: true)))
        state.submitting = true
        #expect(state.click(0) == .none)
        #expect(state.pressReturn() == .none)
        _ = state.setText("/Users/")
        state.setCompletions([GoToCompletion(path: "/Users/demo", name: "demo")])
        state.moveSelection(1)
        #expect(state.click(0) == .none)
        #expect(state.pressReturn() == .none)
        #expect(state.text == "/Users/demo/")
        state.submitting = false
        #expect(state.click(0) == .submit(.row(path: "/Users/demo", isDirectory: true)))
    }

    // In Go To a click on a completion goes there; choosing a folder, it shows the folder in the field, and a double
    // click sends the items there.
    @Test func aClickGoesInGoToAndChoosesWhenChoosingAFolder() {
        var state = GoToBoxState(places: [])
        _ = state.setText("/Users/")
        state.setCompletions([GoToCompletion(path: "/Users/demo", name: "demo")])
        #expect(state.click(0) == .submit(.row(path: "/Users/demo", isDirectory: true)))
        var choosing = GoToBoxState(places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home))
        #expect(choosing.click(1) == .none)
        #expect(choosing.text == "~/Downloads/")
        #expect(selected(choosing) == "Downloads")
        #expect(choosing.submitValue == "/Users/demo/Downloads")
        // The pointer doesn't move the choice while it is in the field.
        choosing.pointerMoved(over: 2, at: CGPoint(x: 1, y: 1))
        choosing.pointerMoved(over: 2, at: CGPoint(x: 2, y: 1))
        #expect(selected(choosing) == "Downloads")
        #expect(choosing.doubleClick(2) == .submit(.row(path: "/Users/demo/src/render-farm", isDirectory: true)))
    }

    // Where a folder is chosen for items, the pointer over a row chooses nothing: Return sends them where the field
    // says, a folder still to be made too.
    @Test func thePointerOverARowDoesntChooseWhereItemsGo() {
        var choosing = GoToBoxState(places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home))
        _ = choosing.setText("~/src/new")
        choosing.setCompletions([GoToCompletion(path: "/Users/demo/src/news-archive", name: "news-archive")])
        choosing.pointerMoved(over: 0, at: CGPoint(x: 1, y: 1))
        choosing.pointerMoved(over: 0, at: CGPoint(x: 2, y: 1))
        #expect(choosing.selectedRow == nil)
        #expect(choosing.submitValue == "~/src/new")
        choosing.offerToCreate(notice: "It will be made.", for: "~/src/new", path: "/Users/demo/src/new")
        choosing.pointerMoved(over: 0, at: CGPoint(x: 3, y: 1))
        #expect(choosing.createsFolder)
        #expect(choosing.pressReturn() == .submit(.typed("~/src/new")))
        // In Go To the pointer still selects, as a click there goes at once.
        var going = GoToBoxState(places: Self.places)
        going.pointerMoved(over: 2, at: CGPoint(x: 1, y: 1))
        going.pointerMoved(over: 2, at: CGPoint(x: 2, y: 1))
        #expect(selected(going) == "render-farm")
    }

    // A folder shown in the field that is forgotten (it was gone when Return went to it) gives the field back what
    // was typed: the next Return goes where the field and the selection say, not to whichever row took its place.
    @Test func aRowShownInTheFieldThatLeavesTheListGivesBackWhatWasTyped() {
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        state.moveSelection(1)
        state.moveSelection(1)
        #expect(state.text == "~/src/render-farm/")
        // Another place going leaves the row shown where it is.
        state.setPlaces(Self.places.filter { $0.name != "browsey" })
        #expect(state.isShowingRow)
        #expect(selected(state) == "render-farm")
        #expect(state.submitValue == "/Users/demo/src/render-farm")
        // Its own going lets go of it.
        state.setPlaces(Self.places.filter { $0.name != "browsey" && $0.name != "render-farm" })
        #expect(!state.isShowingRow)
        #expect(state.text.isEmpty)
        #expect(selected(state) == "Downloads")
        #expect(state.submitValue == "/Users/demo/Downloads")
    }

    @Test func saysHowToTypeAPathWhenThereIsNothingToList() {
        var state = GoToBoxState(places: [])
        #expect(
            state.emptyText
                == "Folders you open and your favorites are listed here. Start with /, ~ or ./ to type a path.")
        #expect(!state.showsClear)
        _ = state.setText("/nowhere")
        #expect(state.showsClear)
        state.clear()
        #expect(state.text.isEmpty)
        #expect(
            state.emptyText
                == "Folders you open and your favorites are listed here. Start with /, ~ or ./ to type a path.")
    }

    // Choosing a folder selects nothing until something is typed or ↓ is pressed.
    @Test func moveToSelectsNothingUntilTyped() {
        var state = GoToBoxState(places: Self.places, purpose: .chooseFolder)
        #expect(names(state) == ["browsey", "Downloads", "render-farm", "Desktop"])
        #expect(state.selectedRow == nil)
        #expect(!state.canSubmit)
        #expect(state.pressReturn() == .none)
        _ = state.setText("down")
        #expect(selected(state) == "Downloads")
        #expect(state.pressReturn() == .submit(.row(path: "/Users/demo/Downloads", isDirectory: true)))
        _ = state.setText("")
        #expect(state.selectedRow == nil)
        state.moveSelection(-1)
        #expect(selected(state) == "Desktop")
    }

    // A row chosen with ↓ is in the field, and typing goes on from it: a place's path from "~", ending in "/".
    @Test func typingGoesOnFromTheRowInTheField() {
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        _ = state.setText("src")
        #expect(names(state) == ["browsey", "render-farm"])
        state.moveSelection(1)
        #expect(selected(state) == "render-farm")
        #expect(state.text == "~/src/render-farm/")
        #expect(state.isShowingRow)
        // The list stays as typed while the field shows the row.
        #expect(names(state) == ["browsey", "render-farm"])
        #expect(state.setText("~/src/render-farm/sh") == .requestCompletions("~/src/render-farm/sh"))
        #expect(state.isPathMode)
        #expect(!state.isShowingRow)
        // A completion of a path from "~" is shown from "~" too.
        state.setCompletions([GoToCompletion(path: "/Users/demo/src/render-farm/shaders", name: "shaders")])
        state.moveSelection(1)
        #expect(state.text == "~/src/render-farm/shaders/")
    }

    // Escape lets go of the row in the field first; only then does it close the box.
    @Test func escapeGivesBackWhatWasTyped() {
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        _ = state.setText("down")
        let first = state.escape()
        #expect(!first)
        state.moveSelection(1)
        #expect(state.text == "~/Downloads/")
        let second = state.escape()
        #expect(second)
        #expect(state.text == "down")
        #expect(selected(state) == "Downloads")
        let third = state.escape()
        #expect(!third)
    }

    // Tab puts the selected place in the field, and the list moves on to the folders inside it.
    @Test func tabTakesAPlaceIntoTheField() {
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        _ = state.setText("render")
        #expect(state.tab() == .requestCompletions("~/src/render-farm/"))
        #expect(state.text == "~/src/render-farm/")
        #expect(state.isPathMode)
        var choosing = GoToBoxState(places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home))
        // Nothing is chosen for the user: Tab moves the focus.
        #expect(choosing.tab() == nil)
    }

    // A path that matches no folder says how it can be made once told it can, for the text it was told of only, and
    // not once the text changes or ends in "/".
    @Test func aFolderThatCanBeMadeSaysHow() {
        var state = GoToBoxState(places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home))
        _ = state.setText("~/src/new")
        state.setCompletions([])
        #expect(state.emptyText == "No folders match this path")
        let hint = "No folders match this path. Press Return twice to create the folder \u{201C}new\u{201D}."
        state.showMakeHint(hint, revision: state.editRevision - 1)
        #expect(state.emptyText == "No folders match this path")
        state.showMakeHint(hint, revision: state.editRevision)
        #expect(state.emptyText == hint)
        _ = state.setText("~/src/newer")
        state.setCompletions([])
        #expect(state.emptyText == "No folders match this path")
        _ = state.setText("~/src/")
        state.showMakeHint(hint, revision: state.editRevision)
        #expect(state.emptyText == "No folders in this folder")
    }

    // A box choosing a folder can open on the folder shown: a path, so Return sends the items there.
    @Test func opensOnAPath() {
        var state = GoToBoxState(
            places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home), text: "~/src/")
        #expect(state.isPathMode)
        #expect(state.rows.isEmpty)
        #expect(state.emptyText == "No folders in this folder")
        #expect(state.pressReturn() == .submit(.typed("~/src/")))
        // What is said about the text goes once it is changed.
        state.error = "\u{201C}a\u{201D} is already in this folder."
        // Typing a name replaces it and finds the places again.
        _ = state.setText("down")
        #expect(state.error == nil)
        #expect(selected(state) == "Downloads")
    }

    // A folder that doesn't exist is made on the next submit of the same text, and only that text.
    @Test func offersToCreateForTheTextAsked() {
        var state = GoToBoxState(places: [], purpose: .chooseFolder, homePath: DiskPath(Self.home))
        _ = state.setText("~/New")
        #expect(!state.createsFolder)
        state.error = "Destination must be an existing folder."
        state.offerToCreate(notice: "There’s no folder “New”.", for: "~/New", path: "/Users/demo/New")
        #expect(state.createsFolder)
        #expect(state.error == nil)
        _ = state.setText("~/Newer")
        #expect(!state.createsFolder)
        // The disk answers for "~/Newer" once the field says something else: that text, never looked for, is not
        // made, and typing starts over.
        _ = state.setText("~/Other")
        state.offerToCreate(notice: "There’s no folder “Newer”.", for: "~/Newer", path: "/Users/demo/Newer")
        #expect(!state.createsFolder)
        _ = state.setText("~/Newer")
        #expect(!state.createsFolder)

        // A delayed offer from an earlier revision is ignored even if the field was edited to a canonically equivalent
        // Unicode spelling (NFC vs NFD) while the check was in flight.
        let nfc = "/share/caf\u{00E9}"
        let nfd = "/share/cafe\u{0301}"
        _ = state.setText(nfc)
        let revBeforeEdit = state.editRevision
        _ = state.setText(nfd)
        state.offerToCreate(notice: "Create NFC", for: nfc, path: DiskPath(nfc), revision: revBeforeEdit)
        #expect(!state.createsFolder)
        // Even without a revision, byte-for-byte comparison refuses NFC vs NFD mismatch.
        state.offerToCreate(notice: "Create NFC", for: nfc, path: DiskPath(nfc))
        #expect(!state.createsFolder)
        // Even if the field is edited away and back to the exact same bytes (A -> B -> A), an offer from the earlier
        // revision is still rejected by the revision guard.
        let revA = state.editRevision
        _ = state.setText("/share/other")
        _ = state.setText(nfd)
        state.offerToCreate(notice: "Stale A", for: nfd, path: DiskPath(nfd), revision: revA)
        #expect(!state.createsFolder)
        // Exact same bytes and revision accept the offer.
        state.offerToCreate(notice: "Create NFD", for: nfd, path: DiskPath(nfd), revision: state.editRevision)
        #expect(state.createsFolder)

        // Pressing Down when already clamped to the last shown row is a no-op and leaves editRevision intact.
        var listState = GoToBoxState(places: Self.places, purpose: .chooseFolder, homePath: DiskPath(Self.home))
        for _ in 0..<listState.rows.count { listState.moveSelection(1) }
        let revAtLastRow = listState.editRevision
        listState.moveSelection(1)
        #expect(listState.editRevision == revAtLastRow)
    }

    // A folder chosen from the system picker preserves trailing spaces until the field is edited.
    @Test func pickedFolderPreservesTrailingSpaceUntilEdited() {
        var state = GoToBoxState(places: [], purpose: .chooseFolder, homePath: DiskPath(Self.home))
        _ = state.setPickedFolder("/tmp/Exports ")
        #expect(state.submission == .row(path: "/tmp/Exports ", isDirectory: true))
        _ = state.setText("/tmp/Exports ")
        #expect(state.submission == .typed("/tmp/Exports"))
    }

    // ⌘⌫ on a row further down leaves the row that takes its place selected: pressed again, it forgets the next one.
    @Test func forgettingAFolderKeepsTheSelectionWhereItWas() throws {
        var state = GoToBoxState(places: Self.places)
        let before = state.rows
        let at = try #require(before.indices.dropFirst().first { before[$0].canForget })
        for _ in 0..<at { state.moveSelection(1) }
        #expect(state.forgetKey() == .forget(before[at].path))
        state.forgetPlace(before[at].path)
        #expect(state.selectedIndex == min(at, before.count - 2))
        #expect(state.selectedRow?.path == before[min(at + 1, before.count - 1)].path || at == before.count - 1)
        // The last row forgotten: the one before it is selected.
        var last = GoToBoxState(places: Self.places)
        for _ in 0..<(before.count - 1) { last.moveSelection(1) }
        last.forgetPlace(before[before.count - 1].path)
        #expect(last.selectedIndex == before.count - 2)
    }

    // Two folders whose names differ only in how an accent is spelled are two folders to the disk, and to the box:
    // the subfolder spelled the other way is still listed, and forgetting one place forgets only that spelling.
    @Test func placesSpelledApartByAnAccentAreApart() {
        let composed = "/Users/demo/caf\u{E9}"
        let decomposed = "/Users/demo/cafe\u{301}"
        var state = GoToBoxState(
            places: [Self.place(composed, "caf\u{E9}", 5)],
            subfolders: [GoToCompletion(path: DiskPath(decomposed), name: "cafe\u{301}")])
        _ = state.setText("caf")
        #expect(state.rows.map { Array($0.path.string.utf8) } == [Array(composed.utf8), Array(decomposed.utf8)])
        var both = GoToBoxState(places: [
            Self.place(composed, "caf\u{E9}", 5), Self.place(decomposed, "cafe\u{301}", 4),
        ])
        both.forgetPlace(DiskPath(decomposed))
        #expect(both.rows.map { Array($0.path.string.utf8) } == [Array(composed.utf8)])
    }

    // A name that starts with a combining mark makes one Character with the slash before it: the slash still splits
    // the path, so the ".." before it is followed.
    @Test func resolvesAPathWhoseNameStartsWithACombiningMark() {
        let resolved = GoToBoxState.resolve("../\u{301}b", homePath: Self.home, currentPath: "/Users/demo/src/browsey")
        #expect(Array(resolved.utf8) == Array("/Users/demo/src/\u{301}b".utf8))
        let kept = GoToBoxState.resolve("/a/\u{301}b/", homePath: Self.home, currentPath: "/")
        #expect(Array(kept.utf8) == Array("/a/\u{301}b/".utf8))
    }

    // ".", "..", "./…" and "../…" are paths from the folder on screen; "~" and "." and ".." are followed.
    @Test func resolvesPathsFromTheFolderOnScreen() {
        let home = Self.home
        let here = "/Users/demo/src/browsey"
        #expect(GoToBoxState.resolve("../", homePath: home, currentPath: here) == "/Users/demo/src/")
        #expect(
            GoToBoxState.resolve("./Sources", homePath: home, currentPath: here) == "/Users/demo/src/browsey/Sources")
        #expect(GoToBoxState.resolve(" .. ", homePath: home, currentPath: here) == "/Users/demo/src")
        #expect(GoToBoxState.resolve("~/a/../b/", homePath: home, currentPath: here) == "/Users/demo/b/")
        #expect(GoToBoxState.resolve("/../..", homePath: home, currentPath: here) == "/")
        #expect(GoToBoxState.resolve(".config", homePath: home, currentPath: here) == ".config")
        #expect(GoToBoxState.folderPath("~/src/", homePath: home, currentPath: here) == "/Users/demo/src")
        #expect(GoToBoxState.folderPath("/", homePath: home, currentPath: here) == "/")
    }

    // Only a pointer that really moved selects a row.
    @Test func aPointerSelectsOnlyOnceItMoved() {
        var state = GoToBoxState(places: Self.places)
        state.pointerMoved(over: 2, at: CGPoint(x: 10, y: 10))
        #expect(selected(state) == "browsey")
        state.pointerMoved(over: 2, at: CGPoint(x: 10, y: 10))
        #expect(selected(state) == "browsey")
        state.pointerMoved(over: 2, at: CGPoint(x: 11, y: 10))
        #expect(selected(state) == "render-farm")
    }

    // A file suggested in Go To's path mode keeps no trailing "/" in the field, and Tab once it is already in the field
    // moves the focus rather than repeating the same completion.
    @Test func fileCompletionsHaveNoTrailingSlashAndStopTabOnceComplete() {
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        _ = state.setText("~/src/")
        #expect(state.emptyText == "No items in this folder")
        state.setCompletions([
            GoToCompletion(path: "/Users/demo/src/browsey", name: "browsey", isDirectory: true),
            GoToCompletion(path: "/Users/demo/src/notes.txt", name: "notes.txt", isDirectory: false),
        ])
        state.moveSelection(1)
        #expect(state.text == "~/src/browsey/")
        state.moveSelection(1)
        #expect(selected(state) == "notes.txt")
        #expect(state.text == "~/src/notes.txt")
        #expect(state.pressReturn() == .submit(.row(path: "/Users/demo/src/notes.txt", isDirectory: false)))
        // Tab completes a partial file path without a trailing slash; pressing Tab again leaves Tab to move focus.
        _ = state.setText("~/src/no")
        state.setCompletions([GoToCompletion(path: "/Users/demo/src/notes.txt", name: "notes.txt", isDirectory: false)])
        #expect(state.tab() == .requestCompletions("~/src/notes.txt"))
        #expect(state.text == "~/src/notes.txt")
        #expect(state.pressReturn() == .submit(.row(path: "/Users/demo/src/notes.txt", isDirectory: false)))
        state.setCompletions([GoToCompletion(path: "/Users/demo/src/notes.txt", name: "notes.txt", isDirectory: false)])
        #expect(state.tab() == nil)
        // A file completion with a trailing space keeps its untrimmed exact path on Tab + Return, and Tab compares
        // byte-for-byte so composed text still completes to a decomposed disk spelling.
        _ = state.setText("~/src/rep")
        state.setCompletions([GoToCompletion(path: "/Users/demo/src/report ", name: "report ", isDirectory: false)])
        #expect(state.tab() == .requestCompletions("~/src/report "))
        #expect(state.pressReturn() == .submit(.row(path: "/Users/demo/src/report ", isDirectory: false)))
        let composed = "~/src/caf\u{E9}"
        let decomposed = "/Users/demo/src/cafe\u{301}"
        _ = state.setText(composed)
        state.setCompletions([GoToCompletion(path: DiskPath(decomposed), name: "cafe\u{301}", isDirectory: false)])
        #expect(state.tab() == .requestCompletions("~/src/cafe\u{301}"))
        #expect(Array(state.text.utf8) == Array("~/src/cafe\u{301}".utf8))
    }

    // Quoted paths (single or double, with shell escapes and preserved inner spaces) enter path mode and resolve;
    // bare names in quotes, unclosed quotes and multiple separate quoted strings do not.
    @Test func unwrapsQuotedPathsAndHandlesShellEscapes() {
        #expect(
            PathText2.unwrapQuotedPath("'/Users/demo/2500-files/#1 game-of-life (final) copy 3.js'")
                == "/Users/demo/2500-files/#1 game-of-life (final) copy 3.js")
        #expect(PathText2.unwrapQuotedPath("  \"/Users/demo/My Folder/\"  ") == "/Users/demo/My Folder/")
        #expect(PathText2.unwrapQuotedPath("  '/Users/demo/report '  ") == "/Users/demo/report ")
        #expect(PathText2.unwrapQuotedPath("'/Users/demo/Bob'\\''s Files/a.txt'") == "/Users/demo/Bob's Files/a.txt")
        #expect(PathText2.unwrapQuotedPath("'/Users/demo/end'\\'") == "/Users/demo/end'")
        #expect(PathText2.unwrapQuotedPath("'/Users/demo/end'\\'''") == "/Users/demo/end'")
        #expect(PathText2.unwrapQuotedPath("'/Users/demo/Bob'\"'\"'s/a.txt'") == "/Users/demo/Bob's/a.txt")
        #expect(PathText2.unwrapQuotedPath("\"/Users/demo/Say \\\"Hi\\\"/a\\\\b\"") == "/Users/demo/Say \"Hi\"/a\\b")
        #expect(PathText2.unwrapQuotedPath("'~/Documents/My Notes'") == "~/Documents/My Notes")
        #expect(PathText2.unwrapQuotedPath("'./a b'") == "./a b")
        #expect(PathText2.unwrapQuotedPath("'../a b'") == "../a b")
        // Combining marks inside quotes stay byte-for-byte intact.
        let decomposedQuoted = "'~/\u{301}x'"
        #expect(Array((PathText2.unwrapQuotedPath(decomposedQuoted) ?? "").utf8) == Array("~/\u{301}x".utf8))
        // Bare names in quotes (including `'~draft'`), leading space inside quotes, unclosed quotes and multiple paths
        // are rejected.
        #expect(PathText2.unwrapQuotedPath("'drafts'") == nil)
        #expect(PathText2.unwrapQuotedPath("'~draft'") == nil)
        #expect(!Places.isPathQuery("'~draft'"))
        #expect(PathText2.unwrapQuotedPath("'~'") == "~")
        #expect(PathText2.unwrapQuotedPath("'  /Users/demo'") == nil)
        #expect(PathText2.unwrapQuotedPath("''") == nil)
        #expect(PathText2.unwrapQuotedPath("'/Users/demo") == nil)
        #expect(PathText2.unwrapQuotedPath("\"/Users/demo\\\"") == nil)
        #expect(PathText2.unwrapQuotedPath("'/a' '/b'") == nil)
        #expect(PathText2.unwrapQuotedPath("\"/a\" \"/b\"") == nil)
        // Unquoted shell backslash escapes and Unicode whitespace trimming.
        #expect(
            PathText2.unescapeShellPath("/Users/demo/\\#1\\ game\\ \\(final\\).js")
                == "/Users/demo/#1 game (final).js")
        #expect(PathText2.unescapeShellPath("/Users/demo/plain.txt") == nil)
        #expect(PathText2.trimTypedPath("  /Users/demo/report\\   ") == "/Users/demo/report\\ ")
        #expect(PathText2.trimTypedPath("  /Users/demo/report\\\\  ") == "/Users/demo/report\\\\")
        #expect(PathText2.trimTypedPath("/tmp/Archive\u{00A0}") == "/tmp/Archive")
        #expect(PathText2.trimTypedPath("\u{00A0} /tmp/Archive \u{00A0} ") == "/tmp/Archive")
        #expect(PathText2.trimTypedPath("/tmp/report\\ \u{00A0}") == "/tmp/report\\ ")
        // Exact helpers preserve trailing spaces from unescaped or quoted paths without re-trimming.
        let parsedSpaced = PathText2.parseTypedPath("/tmp/report\\ ")
        #expect(parsedSpaced.literal == "/tmp/report\\ ")
        #expect(parsedSpaced.unescapedFallback == "/tmp/report ")
        #expect(
            GoToBoxState.anchorExact(parsedSpaced.unescapedFallback ?? "", homePath: Self.home, currentPath: "/tmp")
                == "/tmp/report ")
        #expect(
            GoToBoxState.folderPathExact(parsedSpaced.unescapedFallback ?? "", homePath: Self.home, currentPath: "/tmp")
                == "/tmp/report ")

        // PathSuggestionState keeps typed prefix unselected for quoted previews and preserves row provenance.
        var pathState = PathSuggestionState(draft: "'/tmp/Arc'")
        pathState.receive([PathSuggestionRow(path: "/tmp/Archive ", name: "Archive ")])
        pathState.previewSuggestion(0)
        #expect(pathState.previewSelection == NSRange(location: "/tmp/Arc".utf16.count, length: "hive /".utf16.count))
        #expect(pathState.submittedTarget == .row("/tmp/Archive "))
        pathState.clear()
        #expect(pathState.displayed == "'/tmp/Arc'")

        // GoToBoxState enters path mode for quoted paths and keeps bare quoted names in name mode.
        var state = GoToBoxState(places: Self.places, homePath: DiskPath(Self.home))
        #expect(state.setText("'/Users/demo/My Folder/'") == .requestCompletions("'/Users/demo/My Folder/'"))
        #expect(state.isPathMode)
        #expect(state.emptyText == "No items in this folder")
        #expect(state.submission == .typed("'/Users/demo/My Folder/'"))
        #expect(
            GoToBoxState.resolve("'/Users/demo/My Folder/'", homePath: Self.home, currentPath: "/tmp")
                == "/Users/demo/My Folder/")
        #expect(
            GoToBoxState.anchor("'./a b'", homePath: Self.home, currentPath: "/Users/demo/src")
                == "/Users/demo/src/./a b")
        #expect(state.setText("'browsey'") == .none)
        #expect(!state.isPathMode)
    }
}

@MainActor
struct PathCompletionRequestsTests {
    // One request 350 ms after the last change; an answer for older text is dropped.
    @Test func asksAfterThePauseAndDropsStaleAnswers() async {
        let timers = TestTimers()
        var asked: [String] = []
        var heard: [[GoToCompletion]] = []
        let requests = PathCompletionRequests(timers: timers) { input in
            asked.append(input)
            return [GoToCompletion(path: DiskPath(input), name: "x")]
        }
        requests.onAnswer = { heard.append($0) }
        requests.setOpen(true)
        requests.setValue("/Us", requests: true)
        timers.advance(0.25)
        requests.setValue("/Use", requests: true)
        timers.advance(0.25)
        #expect(asked.isEmpty)
        timers.advance(1)
        #expect(await settle { asked == ["/Use"] && heard.count == 1 })
        // A name asks nothing; the field no longer holding the text drops the answer.
        requests.setValue("/Users", requests: true)
        timers.advance(0.35)
        requests.setValue("docs", requests: false)
        // The answer is looked at in the turn it comes in: by now it was dropped.
        #expect(await settle { asked.count == 2 })
        await drainMainQueue()
        #expect(heard.count == 1)
        // A closed box hears nothing.
        requests.setValue("/a", requests: true)
        timers.advance(0.35)
        requests.setOpen(false)
        #expect(await settle { asked.count == 3 })
        await drainMainQueue()
        #expect(heard.count == 1)

        // Editing to a byte-distinct NFC/NFD spelling before the next debounce fires drops any in-flight answer for the
        // old spelling instead of letting canonical string equality deliver the wrong directory's completions.
        let nfc = "/share/caf\u{00E9}/"
        let nfd = "/share/cafe\u{0301}/"
        var releaseFirst: CheckedContinuation<Void, Never>?
        let requests2 = PathCompletionRequests(timers: timers) { input in
            await withCheckedContinuation { cont in
                if ExactBytes.equal(input, nfc) {
                    releaseFirst = cont
                } else {
                    cont.resume()
                }
            }
            return [GoToCompletion(path: DiskPath(input + "item"), name: "item")]
        }
        var heard2: [[GoToCompletion]] = []
        requests2.onAnswer = { heard2.append($0) }
        requests2.setOpen(true)
        requests2.setValue(nfc, requests: true)
        timers.advance(0.35)
        #expect(await settle { releaseFirst != nil })
        // User edits to NFD before the debounce fires for NFD; the in-flight NFC answer now arrives.
        requests2.setValue(nfd, requests: true)
        releaseFirst?.resume()
        await drainMainQueue()
        #expect(heard2.isEmpty)
        // Once NFD's debounce fires, NFD's own completions are delivered.
        timers.advance(0.35)
        #expect(await settle { heard2.count == 1 })
        #expect(heard2.first?.first.map { ExactBytes.equal($0.path.string, nfd + "item") } == true)

        // Switching to a non-requesting edit before the debounce fires cancels the pending timer.
        requests2.setValue("/pending", requests: true)
        #expect(requests2.isScheduled)
        requests2.setValue("", requests: false)
        #expect(!requests2.isScheduled)
        timers.advance(1)
        await drainMainQueue()
        #expect(heard2.count == 1)
    }

    // The request is trimmed with ~ expanded; a failed one is no completions.
    @Test func expandsTheHomeFolderAndTakesAFailureAsNothing() async {
        #expect(PathCompletionRequests.requestPath(" ~/src ", homePath: "/Users/demo") == "/Users/demo/src")
        #expect(PathCompletionRequests.requestPath("~", homePath: "/Users/demo") == "/Users/demo")
        let timers = TestTimers()
        var heard: [[GoToCompletion]] = []
        let requests = PathCompletionRequests(timers: timers) { _ in nil }
        requests.onAnswer = { heard.append($0) }
        requests.setOpen(true)
        requests.setValue("/x", requests: true)
        timers.advance(0.35)
        #expect(await settle { heard == [[]] })
    }

    private func settle(_ condition: () -> Bool) async -> Bool {
        for _ in 0..<100 {
            if condition() { return true }
            try? await Task.sleep(for: .milliseconds(5))
        }
        return condition()
    }
}

struct AlertButtonsTests {
    // The default is on the right; Cancel is the default for what can't be undone or is best answered no.
    @Test func confirmationsPutTheDefaultOnTheRight() {
        let trash = AlertButtons.confirmation("Move to Trash", destructive: true, cancelIsDefault: false)
        #expect(trash.map(\.title) == ["Cancel", "Move to Trash"])
        #expect(trash.map(\.variant) == [.plain, .default])
        let delete = AlertButtons.confirmation("Delete", destructive: true, cancelIsDefault: true)
        #expect(delete.map(\.title) == ["Delete", "Cancel"])
        #expect(delete.map(\.variant) == [.destructive, .default])
        let dotName = AlertButtons.confirmation("Use “.”", destructive: false, cancelIsDefault: true)
        #expect(dotName.map(\.variant) == [.plain, .default])
        #expect(AlertButtons.prompt(submitLabel: "Rename").map(\.title) == ["Cancel", "Rename"])
        #expect(AlertButtons.notice.map(\.title) == ["OK"])
    }

    @Test func threeOrMoreAreStacked() {
        #expect(!AlertButtons.isStacked(count: 2))
        #expect(AlertButtons.isStacked(count: 3))
    }
}
