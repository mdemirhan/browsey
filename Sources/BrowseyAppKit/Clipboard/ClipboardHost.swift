// What a tab's clipboard uses of its tab
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// What a tab's clipboard (`TabClipboard`) uses of its tab: its window, the app's clipboard, the folder on screen and
/// what is selected, the gates and file operations of a write, and the sidecars a picture takes along. What it asks of
/// the panes is values and requests ("show these marks", "the entries listed"), so a test can stand in for the tab
/// without a window's panes.
@MainActor
protocol ClipboardHost: AnyObject {
    var window: NSWindow? { get }
    /// Who changes the clipboard, as the other windows are told.
    var windowID: Int { get }
    var preferences: AppPreferences { get }
    /// The app's clipboard, which every window shares.
    var sharedClipboard: SharedClipboard { get }
    var iconStore: FileIconStore? { get }
    /// The toolbar's clipboard button; nil when it was taken off the toolbar.
    var clipboardButton: NSView? { get }
    /// Every pane's rows and the sidebar's show `marks`, flashing them when `flash` says.
    func showClipboardMarks(_ marks: ClipboardMarks?, flash: Bool)
    /// The clipboard changed here: the window, its commands and the other windows follow.
    func clipboardChanged()
    func closeUndoHistoryList()

    /// The folder on screen; nil once the tab has let go of it.
    var shownFolderPath: DiskPath? { get }
    /// The active pane's folder, once a navigation has arrived.
    var folderPath: DiskPath { get }
    var searchRootPath: DiskPath? { get }
    var focusedPane: ExplorerPane? { get }
    var selectedPaths: [DiskPath] { get }
    /// The folder the tree's selected row stands for.
    var selectedTreeTargetPath: DiskPath? { get }
    /// The entries of the active pane's list.
    var listedEntries: [DirectoryEntry] { get }
    /// Selects `paths` in the active pane's list and gives it the keyboard.
    func selectInList(_ paths: [DiskPath])
    /// Opens the folder at `path` in the active pane.
    func openFolder(_ path: DiskPath)
    func observe(_ handler: @escaping @MainActor (ExplorerWindowChange) -> Void) -> ExplorerWindowObservation

    var isWriteLocked: Bool { get }
    var writeActions: WindowWriteActions? { get }
    func sidecarsCarried(with paths: [DiskPath], onlyWhenAllGo: Bool) -> [DirectoryEntry]
    func sidecarsWithPictures(of paths: [DiskPath]) -> [(sidecar: DirectoryEntry, pictures: [DiskPath])]
}

extension MainWindowController: ClipboardHost {
    var sharedClipboard: SharedClipboard { services.clipboard }
    var iconStore: FileIconStore? { services.iconStore }
    var clipboardButton: NSView? { explorerToolbar.button(.clipboard) }

    func showClipboardMarks(_ marks: ClipboardMarks?, flash: Bool) {
        for pane in panes { pane.content.clipboardMarksChanged(marks, flash: flash) }
        sidebarController.clipboardMarksChanged(marks, flash: flash)
    }

    var selectedTreeTargetPath: DiskPath? { sidebarController.selectedTreeTargetPath }
    var listedEntries: [DirectoryEntry] { content.entries }

    func selectInList(_ paths: [DiskPath]) {
        content.select(paths: paths)
        content.focusList()
    }

    func openFolder(_ path: DiskPath) { go(to: path) }
}
