// Browsey's clipboard of files and the system's: what a look at the system's finds, what is written there, when a
// tidy-up writes, the list made of files another app copied, the list's Copy Again for Other Apps row, and their words
import BrowseyFoundation
import Foundation
import Testing

struct SystemClipboardLinkTests {
    @Test func nothingIsKnownBeforeALook() {
        let link = SystemClipboardLink()
        #expect(link.heldAt == nil)
        #expect(link.lookedAt == nil)
        #expect(!link.holdsList(at: 0))
    }

    @Test func browseysOwnWriteIsNothingNew() {
        var link = SystemClipboardLink()
        link.wrote(at: 5)
        #expect(link.holdsList(at: 5))
        #expect(link.look(at: 5, holdsFiles: true, canRead: true) == .nothingNew)
        // Anything copied since takes its place.
        #expect(!link.holdsList(at: 6))
    }

    @Test func filesAnotherAppCopiedAreTakenInAndTextIsNot() {
        var link = SystemClipboardLink()
        link.wrote(at: 1)
        #expect(link.look(at: 2, holdsFiles: true, canRead: true) == .otherFiles)
        link.tookIn(at: 2)
        #expect(link.holdsList(at: 2))
        #expect(link.look(at: 3, holdsFiles: false, canRead: true) == .somethingElse)
        #expect(!link.holdsList(at: 3))
    }

    /// Where macOS would ask before Browsey reads the clipboard, or refuses, files copied elsewhere are left as text
    /// is: Browsey's list stays.
    @Test func filesBrowseyMayNotReadAreSomethingElse() {
        var link = SystemClipboardLink()
        #expect(link.look(at: 4, holdsFiles: true, canRead: false) == .somethingElse)
    }

    /// One copy is looked at once, whatever was found: a list emptied after taking in Finder's files doesn't take
    /// them in again at the next look.
    @Test func aChangeIsLookedAtOnce() {
        var link = SystemClipboardLink()
        #expect(link.look(at: 9, holdsFiles: true, canRead: true) == .otherFiles)
        #expect(link.look(at: 9, holdsFiles: true, canRead: true) == .nothingNew)
        #expect(link.look(at: 10, holdsFiles: false, canRead: true) == .somethingElse)
        #expect(link.look(at: 10, holdsFiles: false, canRead: true) == .nothingNew)
    }
}

struct SystemClipboardItemsTests {
    private func entry(_ kind: EntryKind) -> ClipboardSourceEntry {
        ClipboardSourceEntry(kind: kind, isSymlink: kind == .symlinkFile || kind == .symlinkDirectory)
    }

    /// Every item, cut and copied alike, in its order; a folder or a package with the slash its address ends with. A
    /// link is written as the link, as Finder writes it, and an item put on from a bare path as a file.
    @Test func everyItemIsWrittenInOrderAndFoldersAreSaidSo() {
        let entries: [DiskPath: ClipboardSourceEntry] = [
            DiskPath("/a/Folder"): entry(.directory), DiskPath("/a/App.app"): entry(.bundle),
            DiskPath("/a/link"): entry(.symlinkDirectory), DiskPath("/a/file.txt"): entry(.file),
        ]
        let copied = ClipboardRules.set(
            .copy, ["/a/Folder", "/a/App.app", "/a/link", "/a/file.txt", "/a/bare"], capturedAt: "t1",
            entries: entries)
        let mixed = ClipboardRules.applyAdd(ClipboardRules.planAdd(copied, .cut, ["/b/moved"]), to: copied, stamp: "t2")
            .clipboard
        #expect(
            ClipboardRules.systemItems(mixed) == [
                SystemClipboardItem(path: "/a/Folder", isDirectory: true),
                SystemClipboardItem(path: "/a/App.app", isDirectory: true),
                SystemClipboardItem(path: "/a/link", isDirectory: false),
                SystemClipboardItem(path: "/a/file.txt", isDirectory: false),
                SystemClipboardItem(path: "/a/bare", isDirectory: false),
                SystemClipboardItem(path: "/b/moved", isDirectory: false),
            ])
        #expect(ClipboardRules.systemItems(.empty).isEmpty)
    }

    @Test func theTextBesideThemIsTheirNamesOneALine() {
        let items = [
            SystemClipboardItem(path: "/a/Folder", isDirectory: true),
            SystemClipboardItem(path: "/b/caf\u{E9}.txt", isDirectory: false),
        ]
        #expect(ClipboardRules.systemNamesText(items) == "Folder\ncaf\u{E9}.txt")
    }

    /// A tidy-up writes only when the files change: an item taken off or followed somewhere else, the list emptied.
    /// A switch between copy and cut, or a name kept, leaves the same files.
    @Test func aTidyUpWritesOnlyWhenTheFilesChange() {
        let list = ClipboardRules.set(.copy, ["/a/x", "/a/y"], capturedAt: "t1")
        let switched = ClipboardRules.setMode(list, ["/a/x"], to: .cut, at: "t2")
        #expect(!ClipboardRules.changesSystemItems(from: list, to: switched))
        #expect(ClipboardRules.changesSystemItems(from: list, to: ClipboardRules.removeItem(list, "/a/x")))
        #expect(
            ClipboardRules.changesSystemItems(
                from: list, to: ClipboardRules.remapPaths(list, [(from: "/a/x", to: "/b/x")])))
        #expect(ClipboardRules.changesSystemItems(from: list, to: .empty))
        #expect(!ClipboardRules.changesSystemItems(from: list, to: list))
    }

    /// Paths are compared by their bytes: a name whose accent is stored the other way is another item.
    @Test func aRespelledNameIsAnotherItem() {
        let composed = ClipboardRules.set(.copy, ["/a/caf\u{E9}"], capturedAt: "t1")
        let decomposed = ClipboardRules.set(.copy, ["/a/cafe\u{301}"], capturedAt: "t1")
        #expect(ClipboardRules.changesSystemItems(from: composed, to: decomposed))
    }
}

struct TakeInTests {
    /// Files copied in another app are each to be copied, as a copy in Finder is; the list isn't one built with Add,
    /// so a Copy over it keeps nothing to put back.
    @Test func filesCopiedElsewhereAreCopies() {
        let entries = [DiskPath("/a/Folder"): ClipboardSourceEntry(kind: .directory, isSymlink: false)]
        let list = ClipboardRules.takeIn(["/a/Folder", "/b/file.txt"], entries: entries, stamp: "t9")
        #expect(list.sourcePaths == ["/a/Folder", "/b/file.txt"])
        #expect(list.mode == .copy)
        #expect(list.capturedAt == "t9")
        #expect(!list.isGrown)
        #expect(list.pick(at: "/a/Folder")?.entry?.kind == .directory)
        #expect(list.renamedIfSharedPaths.isEmpty)
    }

    /// A folder and an item inside it keep the folder, which takes the item along.
    @Test func aFolderAndAnItemInsideItKeepTheFolder() {
        let list = ClipboardRules.takeIn(["/a/Folder/inner.txt", "/a/Folder"], entries: [:], stamp: "t1")
        #expect(list.sourcePaths == ["/a/Folder"])
    }

    /// Two of one name (from Finder's search results) are both kept, the later pasted under a name of its own, with
    /// nothing asked.
    @Test func twoOfOneNameAreBothKept() {
        let list = ClipboardRules.takeIn(["/a/README.md", "/b/readme.md", "/c/other.md"], entries: [:], stamp: "t1")
        #expect(list.sourcePaths == ["/a/README.md", "/b/readme.md", "/c/other.md"])
        #expect(list.renamedIfSharedPaths == ["/b/readme.md"])
    }

    @Test func nothingTakenInIsAnEmptyList() {
        #expect(ClipboardRules.takeIn([], entries: [:], stamp: "t1") == .empty)
        #expect(ClipboardRules.takeIn([""], entries: [:], stamp: "t1") == .empty)
    }
}

struct ClipboardMenuCopyAgainTests {
    private func items(_ count: Int) -> [ClipboardItem] {
        let list = ClipboardRules.set(.copy, (0..<count).map { "/a/item\($0)" }, capturedAt: "t")
        return ClipboardRules.describe(list)?.items ?? []
    }

    /// Copy Again for Other Apps comes after the items, then Clear Clipboard, then Put Back.
    @Test func itComesBeforeClearClipboard() {
        let model = ClipboardMenuModel(items: items(2), putBackCount: 3, offersCopyAgain: true)
        #expect(model.copyAgainIndex == 2)
        #expect(model.clearIndex == 3)
        #expect(model.putBackIndex == 4)
        let without = ClipboardMenuModel(items: items(2), putBackCount: 3)
        #expect(without.copyAgainIndex == nil)
        #expect(without.clearIndex == 2)
        #expect(without.putBackIndex == 3)
    }

    @Test func theKeysReachItAndReturnRunsIt() {
        var model = ClipboardMenuModel(items: items(1), offersCopyAgain: true)
        model.opened()
        #expect(model.key(.down, command: false, control: false, option: false) == .handled)
        #expect(model.activeIndex == 0)
        _ = model.key(.down, command: false, control: false, option: false)
        #expect(model.activeIndex == model.copyAgainIndex)
        #expect(model.key(.enter, command: false, control: false, option: false) == .copyAgain)
        _ = model.key(.down, command: false, control: false, option: false)
        #expect(model.key(.space, command: false, control: false, option: false) == .clear)
        // The end goes to the last row, and no further.
        _ = model.key(.end, command: false, control: false, option: false)
        #expect(model.activeIndex == model.clearIndex)
    }

    /// The row coming or going keeps the keys on the row they were on.
    @Test func theKeysStayOnTheirRowAsItComesOrGoes() {
        var model = ClipboardMenuModel(items: items(2), putBackCount: 1)
        model.activeIndex = model.clearIndex
        model.setItems(items(2), putBackCount: 1, offersCopyAgain: true)
        #expect(model.activeIndex == model.clearIndex)
        model.activeIndex = model.putBackIndex ?? -1
        model.setItems(items(2), putBackCount: 1, offersCopyAgain: false)
        #expect(model.activeIndex == model.putBackIndex)
        model.activeIndex = 1
        model.setItems(items(2), putBackCount: 1, offersCopyAgain: true)
        #expect(model.activeIndex == 1)
    }

    /// Once run, the row goes: the keys are on none, so a second Return does nothing, where it would have cleared
    /// the clipboard from the row that took its place.
    @Test func goneFromUnderTheKeysItLeavesNoRowActive() {
        var model = ClipboardMenuModel(items: items(2), offersCopyAgain: true)
        model.activeIndex = model.copyAgainIndex ?? -1
        model.setItems(items(2), offersCopyAgain: false)
        #expect(model.activeIndex == -1)
        #expect(model.key(.enter, command: false, control: false, option: false) == .handled)
    }
}

struct SystemClipboardTextsTests {
    @Test func takenInMessage() {
        #expect(
            ClipboardTexts.takenInMessage(count: 3, replaced: 7)
                == "3 copied in another app replaced the 7 you added")
        #expect(
            ClipboardTexts.takenInMessage(count: 1, replaced: 1)
                == "1 item copied in another app replaced the item you added")
    }

    @Test func putBackTooltip() {
        #expect(ClipboardTexts.putBackTooltip(7) == "Put back the 7 items you added")
        #expect(ClipboardTexts.putBackTooltip(1) == "Put back the item you added")
    }

    @Test func listWords() {
        #expect(ClipboardTexts.onlyHereNote == "Pastes in Browsey only")
        #expect(
            ClipboardTexts.onlyHereNoteTooltip
                == "Something other than files was copied after these items, so other apps paste that instead.")
        #expect(ClipboardTexts.copyAgainTitle == "Copy Again for Other Apps")
        #expect(ClipboardTexts.copyAgainTooltip == "Finder and other apps will paste these items.")
    }

    @Test func pasteAsFilePointsToPaste() {
        #expect(PasteAsFile.filesTitle(pasteKey: "\u{2318}V") == "Use \u{2318}V to paste copied files")
        #expect(PasteAsFile.filesTitle(pasteKey: nil) == "Use Edit \u{25B8} Paste to paste copied files")
    }

    @Test func pasteWithAnImageOrTextPointsToPasteAsFile() {
        #expect(
            PasteAsFile.pasteHintTitle(.image, pasteAsFileKey: "\u{21E7}\u{2318}V")
                == "Use \u{21E7}\u{2318}V to save the copied image as a file")
        #expect(
            PasteAsFile.pasteHintTitle(.text, pasteAsFileKey: nil)
                == "Use Edit \u{25B8} Paste Text as File to save the copied text as a file")
    }
}
