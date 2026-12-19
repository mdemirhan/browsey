import Foundation

/// Settings → General ▸ Calculate folder sizes automatically: when the folders the Info panel describes are measured by
/// themselves. With Info Panel at first; Always, with the panel closed too, the selected folders or the
/// folder on screen, whose size and those of the folders in it then show in the status bar and the Size column; Never.
/// The app's, the same in every window. Kept as two keys (`AppPreferences.autoFolderSizeMode`).
public enum AutoFolderSizeMode: String, CaseIterable, Sendable, Hashable {
    case infoPanel, always, never

    /// The name in Settings.
    public var label: String {
        switch self {
        case .infoPanel: "With Info Panel"
        case .always: "Always"
        case .never: "Never"
        }
    }
}

public enum AutoFolderSize {
    /// How long a folder stays selected, or in the Info panel, before it is measured.
    public static let delayMilliseconds = 500.0

    /// The folder the Info panel measures by itself: the item Get Info put in it (`showInfoPath`, once the panel shows
    /// it as `infoItem`), else the one item selected, else, with nothing selected, the folder on screen
    /// (`shownFolder`), however it was opened. It is measured when it is the home folder, a folder in it, or a bundle
    /// anywhere. `measures`: whether the window measures by itself at all (the setting, and the panel open unless it is
    /// Always).
    public static func path(
        measures: Bool, selectedPaths: [DiskPath],
        selected: (path: DiskPath, kind: EntryKind)?, shownFolder: (path: DiskPath, kind: EntryKind)? = nil,
        showInfoPath: DiskPath? = nil, infoItem: (path: DiskPath, kind: EntryKind)? = nil, homePath: DiskPath?
    ) -> DiskPath? {
        guard measures else { return nil }
        let item: (path: DiskPath, kind: EntryKind)?
        if let showInfoPath {
            item = infoItem?.path == showInfoPath ? infoItem : nil
        } else if selectedPaths.isEmpty {
            item = shownFolder
        } else {
            item = selectedPaths.count == 1 && selected?.path == selectedPaths[0] ? selected : nil
        }
        guard let item, isMeasured(item, homePath: homePath) else { return nil }
        return item.path
    }

    /// The folders the Info panel measures by itself, one after another: what `path` names, or,
    /// with several items selected and nothing from Get Info in the panel, those of `selection` (the selected items
    /// shown, in the list's order) measured by the same rules, the home folder, folders in it and bundles anywhere.
    public static func paths(
        measures: Bool, selectedPaths: [DiskPath],
        selected: (path: DiskPath, kind: EntryKind)?, selection: [(path: DiskPath, kind: EntryKind)] = [],
        shownFolder: (path: DiskPath, kind: EntryKind)? = nil, showInfoPath: DiskPath? = nil,
        infoItem: (path: DiskPath, kind: EntryKind)? = nil, homePath: DiskPath?
    ) -> [DiskPath] {
        guard measures else { return [] }
        if selectedPaths.count > 1, showInfoPath == nil {
            return selection.filter { isMeasured($0, homePath: homePath) }.map(\.path)
        }
        let one = path(
            measures: measures, selectedPaths: selectedPaths, selected: selected,
            shownFolder: shownFolder, showInfoPath: showInfoPath, infoItem: infoItem, homePath: homePath)
        return one.map { [$0] } ?? []
    }

    /// Whether the app measures `item` by itself: a bundle anywhere, else a folder that is the home folder or in it.
    private static func isMeasured(_ item: (path: DiskPath, kind: EntryKind), homePath: DiskPath?) -> Bool {
        guard item.kind.isFolderSizeEligible else { return false }
        if item.kind == .bundle { return true }
        guard let homePath else { return false }
        var home = homePath.string
        while home.hasSuffix("/") { home.removeLast() }
        guard !home.isEmpty else { return false }
        // By bytes: a folder spelled otherwise than the home folder is another folder.
        return item.path.isAtOrInside(DiskPath(home))
    }
}
