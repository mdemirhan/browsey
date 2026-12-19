// The rows listed under a name the disk's bytes don't spell: shown, and never acted on
import AppKit
import BrowseyFileSystem
import BrowseyFoundation

extension MainWindowController {
    /// The commands that act on the selected items by their paths: each is refused for a row whose name can't be read
    /// (`refusesUnreadableNames`). Commands on the folder on screen, the view or the clipboard as it is aren't.
    static let unreadableNameRefused: Set<AppCommand> = [
        .openSelection, .editSelection, .openInTerminal, .moveSelection, .compressSelection, .extractSelection,
        .extractSelectionTo, .renameSelection, .duplicateSelection, .makeAlias, .makeAliasIn, .makeSymbolicLink,
        .makeRelativeSymbolicLink, .makeSymbolicLinkIn, .makeRelativeSymbolicLinkIn, .showOriginal,
        .convertImages, .newFolderWithSelection, .saveAsTemplate, .trashSelection, .deleteImmediately,
        .copySelection, .cutSelection, .editCopy, .editCut, .copyPath, .copyContents, .shareSelection, .editTags,
        .removeAllTags, .addToCopied, .addToCut, .rootTreeAtSelection, .openSelectionInNewTab,
        .openSelectionInNewWindow, .openSelectionInOtherPane, .copyToOtherPane, .moveToOtherPane, .quickLookSelection,
        .viewFile, .calculateSize, .revealInFolder, .toggleFavorite, .showInFinder, .compare,
    ]

    /// Whether `command` would act on a selected row whose name can't be read: it is refused, and said. Only the list's
    /// selection is looked at: with the tree's keyboard, the commands act on its folder.
    func refusesUnreadableNames(for command: AppCommand) -> Bool {
        guard Self.unreadableNameRefused.contains(command), focusedPane != .tree || takesTheListsSelection(command)
        else { return false }
        return refusesUnreadableNames(selectedPaths)
    }

    /// Whether `command` takes the list's selection while the tree has the keyboard: Compare; Open in Other Pane, Show
    /// in Finder and Copy Path where no folder is chosen in the tree and they take the list's items.
    private func takesTheListsSelection(_ command: AppCommand) -> Bool {
        switch command {
        case .compare: true
        case .openSelectionInOtherPane, .showInFinder, .copyPath: selectedFolder == nil
        default: false
        }
    }

    /// Whether one of `paths` is a row of a pane listed under a name the disk's bytes don't spell
    /// (`DirectoryEntry.nameIsUnreadable`): the action is refused, and said. Its path reaches no item, or another one
    /// that has the repaired name, which also shares its row's path and is refused with it.
    func refusesUnreadableNames(_ paths: [DiskPath]) -> Bool {
        guard !paths.isEmpty, panes.contains(where: { $0.content.listsUnreadableName(among: paths) }) else {
            return false
        }
        if !NotificationOverlay.push(
            .info, title: Self.unreadableNameTitle, message: Self.unreadableNameMessage, in: window)
        {
            NSSound.beep()
        }
        return true
    }

    static let unreadableNameTitle = "Browsey can’t act on this item"
    static let unreadableNameMessage = "Its name can’t be read on this Mac. Rename it on the server it comes from."
}

extension ContentPaneController {
    /// Whether one of `paths` is listed here under a name the disk's bytes don't spell.
    func listsUnreadableName(among paths: [DiskPath]) -> Bool {
        let unreadable = unreadableNamePaths
        return !unreadable.isEmpty && paths.contains(where: unreadable.contains)
    }
}
