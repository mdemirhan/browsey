// A folder of a disk that holds a name in bytes that aren't UTF-8, as a share of another system can: its row is shown
// with U+FFFD in their place, and nothing acts on it, as its path reaches no item, or the one really so named.
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import BrowseyTestSupport
import Foundation
import Testing

@testable import BrowseyAppKit
@testable import BrowseyOperations

/// "x", a byte no UTF-8 has, ".txt": read as "x\u{FFFD}.txt", the name of a real file beside it.
private let collidingBytes: [UInt8] = [UInt8(ascii: "x"), 0xFF] + Array(".txt".utf8)
/// "z", the same byte, ".txt": read as a name no item has.
private let lonelyBytes: [UInt8] = [UInt8(ascii: "z"), 0xFF] + Array(".txt".utf8)
/// "d" and the same byte, a folder: read as the name of a real folder beside it.
private let folderBytes: [UInt8] = [UInt8(ascii: "d"), 0xFF]
/// "q", the same byte, ".jpg": a picture read as a name no item has.
private let pictureBytes: [UInt8] = [UInt8(ascii: "q"), 0xFF] + Array(".jpg".utf8)
private let badPicture = "q\u{FFFD}.jpg"
private let collided = "x\u{FFFD}.txt"
private let collidedFolder = "d\u{FFFD}"
private let lonely = "z\u{FFFD}.txt"
/// A file really named with U+FFFD, which no bad name is read as.
private let realName = "y\u{FFFD}.txt"
private let accented = "caf\u{E9}.txt"

/// A disk that lists two names of bad bytes in `folder`, read as the native read reads them (`DiskNames.read`): this
/// Mac's own disk refuses to make one. Whatever else is asked, by any path, the real disk answers.
private struct BadBytesDisk: ExplorerFileSystem {
    let folder: DiskPath
    /// A picture of bad bytes too, "q" and the byte ".jpg", between the real "p.jpg" and "r.jpg".
    let pictures: Bool
    private let real = NativeFileSystem()

    init(folder: DiskPath, pictures: Bool) {
        self.folder = folder
        self.pictures = pictures
    }

    func readDirectory(_ path: DiskPath) throws -> [DirectoryRecord] {
        let records = try real.readDirectory(path)
        guard path == folder else { return records }
        return records
            + ([(collidingBytes, FileType.file), (lonelyBytes, .file), (folderBytes, .directory)]
            + (pictures ? [(pictureBytes, .file)] : [])).map { bytes, type in
                let name = DiskNames.read(bytes)
                return DirectoryRecord(name: name.text, type: type, nameIsUnreadable: name.isUnreadable)
            }
    }

    func stat(_ path: DiskPath) throws -> FileStats { try real.stat(path) }
    func lstat(_ path: DiskPath) throws -> FileStats { try real.lstat(path) }
    func realpath(_ path: DiskPath) throws -> DiskPath { try real.realpath(path) }
}

/// A tab with the app's file operations on a folder that lists the two bad names beside the real "y\u{FFFD}.txt",
/// "x\u{FFFD}.txt" and "café.txt".
@MainActor
private struct BadBytesWindow {
    let harness: ExplorerHarness
    let tab: MainWindowController
    let operations: AppWriteOperations
    let folder: DiskPath
    let opened: OpenSpy
    let questions: Box<[String]>
    let quickLooked: Box<[DiskPath]>

    final class Box<Value> {
        var value: Value
        init(_ value: Value) { self.value = value }
    }

    static func open(pictures: Bool = false) async throws -> BadBytesWindow {
        PreparingSheet.isEnabled = false
        let harness = try ExplorerHarness.windowless()
        let tab = try await harness.open()
        let folder = tab.folderPath.appending("Share")
        #expect(mkdir(folder.string, 0o755) == 0)
        #expect(mkdir(folder.appending(collidedFolder).string, 0o755) == 0)
        // open(2) keeps the name as given; Foundation would decompose the accent.
        for name in [collided, realName, accented] + (pictures ? ["p.jpg", "r.jpg"] : []) {
            let file = Darwin.open(folder.appending(name).string, O_CREAT | O_WRONLY, 0o644)
            #expect(file >= 0)
            Darwin.close(file)
        }
        let operations = AppWriteOperations(
            userData: harness.folder.url, directoryService: harness.services.directoryService, windows: harness.windows,
            trash: .standIn, emptyTrash: { (true, nil) }, log: { _ in })
        let questions = Box<[String]>([])
        operations.dialogs = DialogRecorder().dialogs
        operations.dialogs.confirm = { question, _ in
            questions.value.append(question.confirmLabel)
            return false
        }
        let opened = OpenSpy()
        tab.opener = opened.opener
        tab.contextMenus.opener = opened.opener
        let quickLooked = Box<[DiskPath]>([])
        tab.showQuickLook = { quickLooked.value.append($0) }
        tab.servicesOverride = ExplorerServices(
            directoryService: DirectoryService(fileSystem: BadBytesDisk(folder: folder, pictures: pictures)),
            iconStore: TestServices.icons, clipboard: harness.windows.clipboard, preferences: harness.channel)
        tab.perform(.viewAsDetails)
        tab.go(to: folder)
        try #require(
            await waitUntil {
                !tab.isNavigating && tab.content.entries.count == (pictures ? 10 : 7) && tab.content.pane != nil
            })
        harness.layout(tab)
        return BadBytesWindow(
            harness: harness, tab: tab, operations: operations, folder: folder, opened: opened, questions: questions,
            quickLooked: quickLooked)
    }

    func path(_ name: String) -> DiskPath { folder.appending(name) }

    func select(_ name: String) {
        tab.content.select(paths: [path(name)])
        tab.content.focusList()
    }

    /// The names in the folder, as the disk has them.
    var onDisk: [String] {
        ((try? FileManager.default.contentsOfDirectory(atPath: folder.string)) ?? []).sorted()
    }

    /// Whether `act` was refused for a name that can't be read, and said so.
    func refuses(_ act: () -> Void) -> Bool {
        let before = tab.notifications?.toasts.entries.last?.id
        act()
        let last = tab.notifications?.toasts.entries.last
        return last?.id != before && last?.title == MainWindowController.unreadableNameTitle
    }

    func close() async {
        withExtendedLifetime(operations) {}
        await harness.close()
    }
}

/// Paths recorded from any thread.
private final class Recorded: @unchecked Sendable {
    private let lock = NSLock()
    private var all: [DiskPath] = []

    func add(_ path: DiskPath) { lock.withLock { all.append(path) } }
    var paths: [DiskPath] { lock.withLock { all } }
}

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct UnreadableNamesInWindowTests {
        // The rows of the bad bytes are marked, with their repaired names; the file really named with U+FFFD and the
        // accented one are not.
        @Test func onlyTheRowsOfBadBytesAreMarked() async throws {
            let window = try await BadBytesWindow.open()
            let entries = window.tab.content.entries
            #expect(
                entries.filter { $0.nameIsUnreadable == true }.map(\.name).sorted()
                    == [collidedFolder, collided, lonely].sorted())
            #expect(
                entries.filter { $0.nameIsUnreadable == nil }.map(\.name).sorted()
                    == [accented, collidedFolder, collided, realName].sorted())
            await window.close()
        }

        // Every command on the selected bad row is refused and said: nothing is written, put on the clipboard, opened
        // or looked at.
        @Test func theCommandsOnABadRowAreRefused() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let before = window.onDisk
            window.select(lonely)
            for command: AppCommand in [
                .copySelection, .cutSelection, .addToCopied, .trashSelection, .deleteImmediately, .duplicateSelection,
                .renameSelection, .makeAlias, .makeSymbolicLink, .compressSelection, .moveSelection,
                .newFolderWithSelection, .openSelection, .quickLookSelection, .copyPath, .openSelectionInNewTab,
            ] {
                #expect(window.refuses { tab.perform(command) }, "\(command)")
            }
            #expect(!tab.services.clipboard.contents.hasItems)
            #expect(window.opened.all.isEmpty)
            #expect(window.quickLooked.value.isEmpty)
            #expect(window.questions.value.isEmpty)
            #expect(tab.content.inlineRename == nil)
            #expect(window.onDisk == before)
            await window.close()
        }

        // The status bar's Calculate size leaves a folder whose name can't be read: its walk would fail, or measure the
        // folder really named so.
        @Test func theStatusBarMeasuresNoFolderWhoseNameCantBeRead() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let bad = try #require(
                tab.content.entries.first { $0.name == collidedFolder && $0.nameIsUnreadable == true })
            tab.content.select(paths: [bad.path])
            tab.content.askStatusSize(.calculate)
            #expect(tab.content.folderSizes.entryNow(bad.path) == .idle)
            await window.close()
        }

        // So are the other ways to act on it: a double-click, Return, a drag out, the menu on its row, the Tags
        // popover, a rename begun in its row.
        @Test func theOtherWaysToActOnABadRowAreRefused() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            window.select(lonely)
            let entry = try #require(tab.content.selectedEntries.first)
            #expect(entry.nameIsUnreadable == true)
            #expect(window.refuses { tab.doubleClicked([entry], on: entry, newTab: false, option: false) })
            #expect(window.refuses { tab.open([entry]) })
            #expect(window.refuses { tab.pressedReturn() })
            let event = try #require(
                NSEvent.mouseEvent(
                    with: .leftMouseDragged, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                    context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
            var taken = false
            #expect(window.refuses { taken = tab.dragDrop.beginDrag([entry], event: event, from: tab.content.view) })
            #expect(taken)
            #expect(TabDragDrop.ownDrag == nil)
            let subject = ContextMenuSubject(
                surface: .content, scope: .selection, paths: [entry.path], targetPath: entry.path,
                entries: [ContextMenuCoordinator.commandEntry(entry)])
            for action: ContextMenuActionID in [.trash, .copy, .rename, .open, .quickLook, .duplicate, .copyPath] {
                #expect(window.refuses { tab.contextMenus.contextMenu(perform: action, subject: subject) }, "\(action)")
            }
            #expect(window.refuses { tab.contextMenus.contextMenu(toggleTag: .red, paths: [entry.path]) })
            #expect(window.refuses { tab.editTags([entry.path]) })
            #expect(!tab.content.beginRename(path: entry.path))
            #expect(!tab.services.clipboard.contents.hasItems)
            #expect(window.opened.all.isEmpty)
            #expect(window.quickLooked.value.isEmpty)
            #expect(tab.content.inlineRename == nil)
            await window.close()
        }

        // The file really named with U+FFFD, which no bad name is read as, and the accented one are acted on as any.
        @Test func theRealItemsAreActedOn() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            for name in [realName, accented] {
                window.select(name)
                #expect(!window.refuses { tab.perform(.copySelection) }, "\(name)")
                #expect(tab.services.clipboard.contents.sourcePaths == [window.path(name)])
                #expect(!window.refuses { tab.perform(.quickLookSelection) })
                #expect(window.quickLooked.value.last == window.path(name))
                #expect(tab.content.beginRename(path: window.path(name)))
                tab.content.renameCancelled()
            }
            await window.close()
        }

        // The Viewer view reads nothing of a bad row, alone or among several, entered on it or stepped onto: it says
        // why and holds no path, so Save, the card's button, Open in Editor and Copy have nothing to act on. A real
        // file shows as any.
        @Test func theViewerReadsNothingOfABadRow() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            window.select(collided)
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.content.mode == .viewer && tab.viewerInView != nil })
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { viewer.nothingSaysNameUnreadable })
            #expect(viewer.path == nil)
            window.select(realName)
            #expect(await waitUntil { viewer.path == window.path(realName) && !viewer.nothingSaysNameUnreadable })
            window.select(lonely)
            #expect(await waitUntil { viewer.nothingSaysNameUnreadable && viewer.path == nil })
            tab.content.select(paths: [window.path(realName), window.path(collided)])
            #expect(await waitUntil { viewer.nothingSaysNameUnreadable && !viewer.showsSeveral })
            // What would write or open it by its path is refused, and said.
            #expect(viewer.refusesPath(window.path(collided)))
            #expect(!viewer.refusesPath(window.path(realName)))
            #expect(window.refuses { tab.runCardAction(.archive, on: window.path(collided)) })
            #expect(window.refuses { tab.openInTextEditor(window.path(collided)) })
            #expect(window.opened.all.isEmpty)
            await window.close()
        }

        // Nothing is dropped onto a bad folder row: it is no target, so it neither springs open nor takes the drop,
        // which would go into the real folder of the repaired name. That folder's own row takes it.
        @Test func aBadFolderRowTakesNoDrop() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            // The window's own drag of one of its files: a drag from another app is noted app-wide while its drop is
            // looked at, which other suites running beside this one count.
            let dragged = try #require(tab.content.entries.first { $0.name == accented })
            let made = window.path(collidedFolder).appending(accented).string
            let entries = tab.content.entries.filter { $0.path == window.path(collidedFolder) }
            let bad = try #require(entries.first { $0.nameIsUnreadable == true })
            let real = try #require(entries.first { $0.nameIsUnreadable == nil })
            let paths = tab.dragDrop.automationDragStarted([dragged])
            #expect(!tab.dragDrop.automationDrop(paths, entry: bad, allowed: .copy))
            #expect(!FileManager.default.fileExists(atPath: made))
            _ = tab.dragDrop.automationDragStarted([dragged])
            #expect(tab.dragDrop.automationDrop(paths, entry: real, allowed: .copy))
            #expect(await waitUntil { FileManager.default.fileExists(atPath: made) && !tab.isWriteLocked })
            await window.close()
        }

        // The Viewer view coming up on a bad row reads nothing ahead of it, though a real file shares its path and is
        // listed first; it reads a real file's as it always does.
        @Test func theViewerComingUpReadsNothingAheadOfABadRow() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let read = Recorded()
            tab.holdsViewerOpening = true
            tab.readViewerFile = { path in
                read.add(path)
                return await ViewerFile.read(path)
            }
            window.select(realName)
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.viewerInView?.path == window.path(realName) })
            #expect(read.paths.contains(window.path(realName)))
            tab.perform(.viewAsDetails)
            #expect(await waitUntil { tab.content.mode == .details })
            window.select(collided)
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.viewerInView?.nothingSaysNameUnreadable == true })
            #expect(!read.paths.contains(window.path(collided)))
            await window.close()
        }

        // The pictures read ahead of the one shown leave out one whose name can't be read.
        @Test func noPictureWhoseNameCantBeReadIsReadAhead() async throws {
            let window = try await BadBytesWindow.open(pictures: true)
            let tab = window.tab
            window.select("p.jpg")
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.viewerInView != nil })
            let viewer = try #require(tab.viewerInView)
            #expect(await waitUntil { viewer.path == window.path("p.jpg") && !viewer.pictures.ahead.isEmpty })
            #expect(viewer.pictures.ahead.contains(window.path("r.jpg")), "\(viewer.pictures.ahead)")
            #expect(!viewer.pictures.ahead.contains(window.path(badPicture)), "\(viewer.pictures.ahead)")
            await window.close()
        }

        // The other pane following this one's Viewer, on a search result inside a folder whose name can't be read:
        // it neither goes into the real folder of the repaired name nor shows its file there, and says why.
        @Test func theOtherPaneFollowsNoResultInAFolderWhoseNameCantBeRead() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let inner = window.path(collidedFolder).appending("inner.txt")
            try "real".write(toFile: inner.string, atomically: false, encoding: .utf8)
            let source = tab.activePane
            let other = tab.openSecondPane()
            #expect(await waitUntil { other.firstReadFinished && !other.isNavigating })
            tab.focusPane(other)
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.viewerOfView(in: other) != nil })
            let follower = try #require(tab.viewerOfView(in: other))
            follower.follows = true
            tab.focusPane(source)
            let engine = UnreadableResultEngine(path: inner)
            tab.search.session.engine = engine
            let field = try #require(tab.searchField)
            field.stringValue = "inner"
            tab.search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            #expect(await waitUntil { tab.content.entries.contains { $0.path == inner } })
            #expect(tab.content.entries.first { $0.path == inner }?.nameIsUnreadable == true)
            tab.content.select(paths: [inner])
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            await drainMainQueue()
            #expect(follower.path == nil)
            #expect(other.shownFolderPath != window.path(collidedFolder))
            await window.close()
        }

        /// The window, its second pane in the Viewer view following the first, on the same folder, with `realName`
        /// shown there.
        private func following(_ window: BadBytesWindow) async throws -> (BrowserPane, ViewerController) {
            let tab = window.tab
            let source = tab.activePane
            let other = tab.openSecondPane()
            #expect(await waitUntil { other.firstReadFinished && !other.isNavigating })
            tab.focusPane(other)
            tab.perform(.viewAsViewer)
            #expect(await waitUntil { tab.viewerOfView(in: other) != nil })
            let follower = try #require(tab.viewerOfView(in: other))
            follower.onFollowChange(true)
            tab.focusPane(source)
            window.select(realName)
            #expect(await waitUntil { follower.path == window.path(realName) && !follower.nothingSaysNameUnreadable })
            return (other, follower)
        }

        // The other pane following goes from an ordinary file to the card of a bad row, and back to the same file,
        // which it selected all along: it shows the file again. So it does when the source selects nothing after.
        @Test func theFollowerLeavesTheCardWhenTheSourceGoesBack() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let (other, follower) = try await following(window)
            window.select(lonely)
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            #expect(other.content.selection.paths == [window.path(realName)])
            window.select(realName)
            #expect(await waitUntil { follower.path == window.path(realName) && !follower.nothingSaysNameUnreadable })
            window.select(lonely)
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            tab.content.select(paths: [])
            #expect(await waitUntil { !follower.nothingSaysNameUnreadable })
            // Nothing selected in the follower already: the bad row, then nothing again, leaves it as it was.
            #expect(await waitUntil { other.content.selection.paths.isEmpty })
            window.select(lonely)
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            tab.content.select(paths: [])
            #expect(await waitUntil { !follower.nothingSaysNameUnreadable })
            await window.close()
        }

        // The source pane closed while the follower shows the card: alone, it shows its own selection.
        @Test func theFollowerLeftAloneShowsItsOwnSelection() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let (other, follower) = try await following(window)
            window.select(lonely)
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            tab.focusPane(other)
            tab.perform(.closeOtherPane)
            #expect(await waitUntil { tab.panes.count == 1 })
            #expect(await waitUntil { follower.path == window.path(realName) && !follower.nothingSaysNameUnreadable })
            await window.close()
        }

        // Follow turned off while the card shows: the pane shows its own selection again.
        @Test func followTurnedOffOverTheCardShowsThePanesOwnSelection() async throws {
            let window = try await BadBytesWindow.open()
            let (_, follower) = try await following(window)
            window.select(lonely)
            #expect(await waitUntil { follower.nothingSaysNameUnreadable })
            follower.onFollowChange(false)
            #expect(await waitUntil { follower.path == window.path(realName) && !follower.nothingSaysNameUnreadable })
            await window.close()
        }

        // "Save changes?" before leaving a file the window refuses to write: its Save writes nothing, as Save doesn't.
        @Test func theQuestionsSaveWritesNothingTheWindowRefuses() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            let file = window.path(realName)
            window.select(realName)
            tab.perform(.viewFile)
            #expect(await waitUntil { tab.activePane.viewer != nil })
            let viewer = try #require(tab.activePane.viewer)
            #expect(await waitUntil { viewer.isText && viewer.path == file })
            viewer.setEditing(true)
            viewer.textView.insertText("edit", replacementRange: NSRange(location: 0, length: 0))
            #expect(viewer.isDirty)
            // As for a file whose path a row of a name that can't be read shares.
            viewer.refusesPath = { $0 == file }
            let leaving = Task { await viewer.confirmLeave() }
            #expect(await waitUntil { tab.frontAlert?.buttons.contains { $0.title == "Save" } == true })
            try #require(tab.frontAlert?.buttons.first { $0.title == "Save" }).performClick(nil)
            // What the question ends with: a save that ran is over once it does.
            let left = await leaving.value
            #expect(!viewer.isSaving)
            #expect(!left)
            #expect(try String(contentsOfFile: file.string, encoding: .utf8) == "")
            await window.close()
        }

        // With the tree's keyboard, Calculate Size and Open in Other Pane act on the tree's folder, not the list's bad
        // row, and aren't refused for it; Compare takes the list's selection and is.
        @Test func theTreesCommandsArentRefusedForTheListsBadRow() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            window.select(collided)
            tab.perform(.focusTreePane)
            #expect(await waitUntil { tab.focusedPane == .tree })
            #expect(tab.selectedFolder != nil)
            #expect(!tab.refusesUnreadableNames(for: .calculateSize))
            #expect(!tab.refusesUnreadableNames(for: .openSelectionInOtherPane))
            #expect(tab.refusesUnreadableNames(for: .compare))
            await window.close()
        }

        // A bad name read as a real file's shares that file's path: a Trash of its row would take the real file. It is
        // refused, the file kept, as a Trash of another one goes ahead.
        @Test func aBadRowSharingARealFilesPathLeavesTheFile() async throws {
            let window = try await BadBytesWindow.open()
            let tab = window.tab
            #expect(tab.content.entries.filter { $0.path == window.path(collided) }.count == 2)
            window.select(collided)
            #expect(window.refuses { tab.perform(.trashSelection) })
            window.select(accented)
            tab.perform(.trashSelection)
            #expect(await waitUntil { !window.onDisk.contains(accented) && !tab.isWriteLocked })
            #expect(window.onDisk.contains(collided))
            await window.close()
        }
    }
}

/// A search that finds one item, inside a folder whose name the disk holds in bytes that aren't UTF-8, as the walk marks
/// it (`SearchResultItem.nameIsUnreadable`).
@MainActor
private final class UnreadableResultEngine: SearchEngine {
    let path: DiskPath

    init(path: DiskPath) { self.path = path }

    func start(_ request: SearchRequest) throws -> String { "unreadable" }

    func update(jobID: String, cursor: Int) throws -> SearchUpdate {
        var item = SearchResults.item(
            rootPath: path.parent.parent, path: path, name: path.name, parentPath: path.parent, isFolder: false,
            isHidden: false)
        item.nameIsUnreadable = true
        return SearchUpdate(
            jobId: jobID, status: .complete, items: cursor == 0 ? [item] : [], nextCursor: 1, done: true,
            truncated: false, error: nil, caseSensitive: false)
    }

    func cancel(jobID: String) {}
}
