// A tab's clipboard over a stand-in for its tab: the marks it shows, what Copy records, where Paste goes, Clear, and
// Reveal
import AppKit
import BrowseyFileSystem
import BrowseyFoundation
import Testing

@testable import BrowseyAppKit

extension ExplorerWindowlessTests {
    @MainActor
    @Suite struct ClipboardHostTests {
        /// A tab as its clipboard sees it: no window, a clipboard of its own, a list and a selection it is given, and
        /// what it was asked to show, select and open.
        final class StandIn: ClipboardHost {
            let window: NSWindow? = nil
            let windowID = 7
            var preferences = AppPreferences.defaults()
            let sharedClipboard = SharedClipboard()
            let iconStore: FileIconStore? = nil
            let clipboardButton: NSView? = nil
            var shownFolderPath: DiskPath? = "/f"
            var folderPath: DiskPath = "/f"
            var searchRootPath: DiskPath?
            var focusedPane: ExplorerPane? = .content
            var selectedPaths: [DiskPath] = []
            var selectedTreeTargetPath: DiskPath?
            var listedEntries: [DirectoryEntry] = []
            let isWriteLocked = false
            let writeActions: WindowWriteActions? = nil

            var shownMarks: [(marks: ClipboardMarks?, flash: Bool)] = []
            var changes = 0
            var selected: [[DiskPath]] = []
            var opened: [DiskPath] = []
            var observers: [@MainActor (ExplorerWindowChange) -> Void] = []

            func showClipboardMarks(_ marks: ClipboardMarks?, flash: Bool) { shownMarks.append((marks, flash)) }
            func clipboardChanged() { changes += 1 }
            func closeUndoHistoryList() {}
            func selectInList(_ paths: [DiskPath]) { selected.append(paths) }
            func openFolder(_ path: DiskPath) { opened.append(path) }

            func observe(_ handler: @escaping @MainActor (ExplorerWindowChange) -> Void) -> ExplorerWindowObservation {
                observers.append(handler)
                return ExplorerWindowObservation()
            }

            /// The active pane arrived in `path`.
            func arrive(in path: DiskPath) {
                folderPath = path
                shownFolderPath = path
                for observer in observers { observer(.folder) }
            }

            func sidecarsCarried(with paths: [DiskPath], onlyWhenAllGo: Bool) -> [DirectoryEntry] { [] }
            func sidecarsWithPictures(of paths: [DiskPath]) -> [(sidecar: DirectoryEntry, pictures: [DiskPath])] { [] }

            func copy(_ paths: [DiskPath]) {
                sharedClipboard.set(ClipboardRules.set(.copy, paths, capturedAt: "1"), from: nil)
            }
        }

        // A new Copy marks its items and flashes them; marking them again flashes nothing; with the setting off
        // nothing is marked.
        @Test func theRowsMarkWhatIsOnTheClipboardAndFlashANewCopy() {
            let tab = StandIn()
            let clipboard = TabClipboard(tab: tab)
            tab.copy(["/f/a.txt"])
            clipboard.marksChanged()
            clipboard.marksChanged()
            #expect(tab.shownMarks.map(\.flash) == [true, false])
            #expect(tab.shownMarks.last?.marks?.mark(for: "/f/a.txt") == .copy)
            #expect(tab.shownMarks.last?.marks?.mark(for: "/f/b.txt") == nil)

            tab.preferences.markClipboardItems = false
            clipboard.marksChanged()
            #expect(tab.shownMarks.count == 3)
            #expect(tab.shownMarks.last?.marks == nil)
        }

        // From the list, Copy records what each selected item is; from the tree, the folder its row stands for.
        @Test func copyRecordsTheSelectedEntriesOrTheTreesFolder() {
            let tab = StandIn()
            let clipboard = TabClipboard(tab: tab)
            let file = ContentModelTests.entry("a.txt")
            let folder = ContentModelTests.entry("dir", kind: .directory)
            tab.listedEntries = [file, folder, ContentModelTests.entry("b.txt")]
            tab.selectedPaths = [file.path, folder.path]
            #expect(
                clipboard.clipboardSourceEntries == [
                    file.path: ClipboardSourceEntry(kind: .file, isSymlink: false, isExecutable: file.isExecutable),
                    folder.path: ClipboardSourceEntry(
                        kind: .directory, isSymlink: false, isExecutable: folder.isExecutable),
                ])

            tab.focusedPane = .tree
            tab.selectedTreeTargetPath = "/g"
            #expect(
                clipboard.clipboardSourceEntries == ["/g": ClipboardSourceEntry(kind: .directory, isSymlink: false)])
        }

        // Paste from the keyboard goes into the folder on screen, never into search results or the Trash.
        @Test func pasteGoesIntoTheFolderOnScreenNeverSearchResultsOrTheTrash() {
            let tab = StandIn()
            let clipboard = TabClipboard(tab: tab)
            tab.copy(["/g/a.txt"])
            #expect(clipboard.pasteDestinationPath == "/f")
            tab.searchRootPath = "/f"
            #expect(clipboard.pasteDestinationPath == nil)
            tab.searchRootPath = nil
            tab.shownFolderPath = FavoriteLabel.trashPath(homePath: DiskPath.home)
            #expect(clipboard.pasteDestinationPath == nil)
        }

        // Clear empties the app's clipboard, from this window, and tells the tab.
        @Test func clearEmptiesTheClipboardAndTellsTheTab() {
            let tab = StandIn()
            let clipboard = TabClipboard(tab: tab)
            var told: [Int?] = []
            tab.sharedClipboard.sendToOtherWindows = { sender, _ in told.append(sender) }
            tab.copy(["/f/a.txt"])
            clipboard.clearClipboard()
            #expect(!tab.sharedClipboard.contents.hasItems)
            #expect(tab.changes == 1)
            #expect(told == [nil, 7])
        }

        // Reveal selects an item of the folder on screen where it is; one elsewhere once its folder has opened.
        @Test func revealSelectsInPlaceOrOnceTheFolderHasOpened() {
            let tab = StandIn()
            let clipboard = TabClipboard(tab: tab)
            clipboard.revealClipboardItem("/f/a.txt")
            #expect(tab.selected == [["/f/a.txt"]])
            #expect(tab.opened.isEmpty)

            clipboard.revealClipboardItem("/g/b.txt")
            #expect(tab.opened == ["/g"])
            #expect(tab.selected == [["/f/a.txt"]])
            tab.arrive(in: "/g")
            #expect(tab.selected == [["/f/a.txt"], ["/g/b.txt"]])
            // Only once: a later arrival selects nothing more.
            tab.arrive(in: "/g")
            #expect(tab.selected.count == 2)
        }
    }
}
