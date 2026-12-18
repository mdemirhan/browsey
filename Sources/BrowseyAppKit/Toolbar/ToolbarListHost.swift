// What a tab's Undo History and Activity lists use of their tab
import AppKit
import BrowseyFoundation
import BrowseyOperations

/// What a tab's Undo History and Activity lists use of the tab: the window they open in, the preferences their keys
/// are shown by, the history the toolbar follows, and the tab's other lists, closed as one opens.
@MainActor
protocol ToolbarListHost: AnyObject {
    var window: NSWindow? { get }
    var preferences: AppPreferences { get }
    /// The history the toolbar's Undo and Redo follow; nil without a write coordinator.
    var toolbarUndoHistory: UndoHistory? { get }
    func closeClipboardList()
    func closeUndoHistoryList()
}

extension MainWindowController: ToolbarListHost {
    var toolbarUndoHistory: UndoHistory? { explorerToolbar.undoHistory() }

    func closeClipboardList() {
        clipboardUI.close()
    }

    func closeUndoHistoryList() {
        undoHistoryUI.close()
    }
}
