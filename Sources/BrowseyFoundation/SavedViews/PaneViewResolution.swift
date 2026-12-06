import Foundation

/// What a pane shows of the settings a folder's view can keep, and where each comes from. The one place that
/// decides it: the pane's own settings, the folder's view (its own or one from above), and what is changed of that
/// view on screen and not saved.
public enum PaneViewResolution {
    /// Where a setting a pane shows comes from.
    public enum Source: String, Codable, Sendable {
        /// What the pane carries from folder to folder (which a tab view sets, once, when applied).
        case pane
        /// The folder's view as saved: its own, or the nearest one above that covers the folders inside.
        case folderView
        /// A change of the folder's view on screen, not saved yet.
        case changeOnScreen
    }

    /// Where `setting` comes from: the folder's view, with what is changed of it on screen, for what it keeps
    /// (`onScreen`, nil where the folder uses none); the pane for the rest.
    public static func source(of setting: FolderViewSetting, onScreen: FolderViewOnScreen?) -> Source {
        guard let onScreen, onScreen.shown.keeps(setting) else { return .pane }
        return onScreen.unsaved.contains(setting) ? .changeOnScreen : .folderView
    }

    /// Whether the folder's view (with what is changed of it on screen) decides `setting`.
    public static func folderViewDecides(_ setting: FolderViewSetting, onScreen: FolderViewOnScreen?) -> Bool {
        // As `source` says, without working out what is unsaved: called for every setting a view shows.
        onScreen?.shown.keeps(setting) == true
    }

    /// The view a folder shows: the pane's Viewer view, chosen in the folder over whatever its view keeps (the pane
    /// leaves it on going into a folder that keeps another view: `BrowserPane.attemptNavigation`); else the view the
    /// folder's view keeps (`folder`, nil where it keeps none), its own
    /// Viewer closed for now (`viewerClosed`) showing the view it closes to; else the pane's view.
    public static func shownView(
        pane: ExplorerViewMode, folder: FolderViewKeeps?, viewerClosed: Bool
    ) -> ExplorerViewMode {
        if pane == .viewer { return .viewer }
        guard let view = folder?.view else { return pane }
        guard view == .viewer, viewerClosed else { return view }
        return closesTo(folder)
    }

    /// The view a folder shows once its Viewer view is left (Esc's last step, the bar's ✕, Close Viewer): the view the
    /// folder's view keeps, or the one it closes to where that is the Viewer; else the view the pane goes back to,
    /// `paneBefore`, the last other than the Viewer it showed folders in; else Icons, as a new window starts.
    public static func viewAfterViewer(paneBefore: ExplorerViewMode?, folder: FolderViewKeeps?) -> ExplorerViewMode {
        if let view = folder?.view { return view == .viewer ? closesTo(folder) : view }
        return paneViewAfterViewer(paneBefore)
    }

    /// The view the pane takes back as its Viewer view is left: the one it was in before, never the Viewer; else
    /// Icons, as a new window starts.
    public static func paneViewAfterViewer(_ before: ExplorerViewMode?) -> ExplorerViewMode {
        guard let before, before != .viewer else { return FolderViewKeeps.viewerClosesToFirst }
        return before
    }

    private static func closesTo(_ folder: FolderViewKeeps?) -> ExplorerViewMode {
        guard let closesTo = folder?.viewerClosesTo, closesTo != .viewer else {
            return FolderViewKeeps.viewerClosesToFirst
        }
        return closesTo
    }
}
