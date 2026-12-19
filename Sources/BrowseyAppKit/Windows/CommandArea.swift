// Which part of the window carries out each command
import BrowseyFoundation

/// The part of the window that carries out a command once `perform` has let it through: each has a handler of its own
/// in `MainWindowController.performCommand`.
enum CommandArea: CaseIterable, Sendable {
    case viewAndLook
    case panesAndPanels
    case navigation
    case tabsAndWindows
    case items
    case selectionAndEdit
    case search
    case app
    case viewerAndClipboard
    /// What `performWriteCommand` takes first: reached here only while the toolbar is being customized.
    case writes

    /// The area of `command`. No `default`: a command added to `AppCommand` doesn't build until it has an area.
    static func of(_ command: AppCommand) -> CommandArea {
        switch command {
        case .viewAsIcons, .viewAsDetails, .viewAsList, .viewAsPreviewGrid, .viewAsPreviewRows, .viewAsViewer,
            .filmstripCaptionNone, .filmstripCaptionsOneLine, .filmstripCaptionsTwoLines, .filmstripAtBottom,
            .filmstripOnRight, .previewCaptionNone, .previewCaptionName, .previewCaptionDetails, .previewCaptionsUnder,
            .previewCaptionsOver, .pictureBackgroundWindow, .pictureBackgroundNeutralGrey, .pictureBackgroundBlack,
            .sidecarsAsFiles, .sidecarsFolded, .increaseSize, .decreaseSize, .resetSize, .zoomToFit, .groupByNone,
            .groupByName, .groupByModified, .groupByCreated, .groupByLastOpened, .groupByAdded, .groupByDateTaken,
            .groupBySize, .groupByKind, .groupByCategory, .groupByTags, .groupByFolder, .reverseGroupOrder,
            .sortByName, .sortByFolder, .sortByKind, .sortByCategory, .sortByModified, .sortByCreated, .sortByAdded,
            .sortByLastOpened, .sortByDateTaken, .sortBySize, .sortByTags, .toggleFoldersFirst, .togglePinFilter,
            .toggleFilterBar, .clearFilters, .showFolderColumn, .showModifiedColumn, .showSizeColumn, .showKindColumn,
            .showCategoryColumn, .showCreatedColumn, .showAddedColumn, .showLastOpenedColumn, .showDateTakenColumn,
            .showPermissionsColumn, .showTagsColumn, .rememberFolderView, .updateFolderView, .revertFolderView,
            .folderViewOptions, .resetFolderView, .manageFolderViews, .toggleHiddenFiles:
            .viewAndLook
        case .toggleTwoPanes, .duplicatePane, .switchToOtherPane, .openSelectionInOtherPane, .copyToOtherPane,
            .moveToOtherPane, .swapPanes, .closeOtherPane, .showFolderInOtherPane, .goToOtherPaneFolder,
            .equalizePanes, .toggleFolderTree, .toggleInfoPanel, .toggleTreeFolding, .toggleTreeShortening,
            .toggleTreePinnedParents, .toggleTreeBackButton, .toggleTreeSingleClickExpand, .toggleTreeFavoritesApart,
            .focusTreePane, .focusContentPane:
            .panesAndPanels
        case .openLocationSheet, .goToPage, .goBack, .goForward, .goEnclosingFolder, .openSelection, .goDocuments,
            .goDesktop, .goDownloads, .goLibrary, .goMacintoshHD, .goApplications, .goTrash, .goHomeRootTree,
            .rootTreeAtSelection, .toggleFavorite, .ejectVolume, .revealInFolder:
            .navigation
        case .newTab, .closePane, .closeTab, .reopenClosedTab, .duplicateTab, .selectNextTab, .selectPreviousTab,
            .openSelectionInNewTab, .newWindow, .openSelectionInNewWindow, .moveTabToNewWindow, .mergeAllWindows,
            .saveTabView, .saveWindowView:
            .tabsAndWindows
        case .quickLookSelection, .calculateSize, .showOriginal, .openInTerminal, .showInFinder, .copyPath,
            .copyContents, .convertImages, .shareSelection, .openTemplatesFolder:
            .items
        case .editSelectAll, .deselectAll, .invertSelection, .renameSelection, .editSelection, .editTags,
            .removeAllTags:
            .selectionAndEdit
        case .focusFileSearch, .refreshOrApplySearchSort, .showLastSearchResults, .advancedSearch,
            .clearSearchConditions:
            .search
        case .customizeToolbar, .openSettings, .openHelp, .openKeyboardShortcuts:
            .app
        case .viewFile, .compare, .showClipboard, .clearClipboard:
            .viewerAndClipboard
        case .undo, .redo, .editCut, .editCopy, .editPaste, .moveSelection, .duplicateSelection, .makeAlias,
            .makeAliasIn, .makeSymbolicLink, .makeRelativeSymbolicLink, .makeSymbolicLinkIn,
            .makeRelativeSymbolicLinkIn,
            .newFolder, .newFolderWithSelection, .newTextFile, .saveAsTemplate, .pasteAsFile,
            .trashSelection, .deleteImmediately, .emptyTrash, .copySelection, .cutSelection, .pasteSelection,
            .addToCopied, .addToCut, .moveItemsHere, .removeFromClipboard, .compressSelection, .extractSelection,
            .extractSelectionTo:
            .writes
        }
    }
}
