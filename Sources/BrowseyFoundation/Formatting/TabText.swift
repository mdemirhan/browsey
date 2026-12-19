import Foundation

public struct TabDescription: Equatable, Sendable {
    public enum Kind: String, Sendable {
        case folder
        case search
    }

    public var label: String
    public var tooltip: String
    public var kind: Kind
    public var searching: Bool
}

public enum TabText {
    /// A folder's name as the tab strip and the toolbar say it: the startup disk's name for the root, and "Trash" for
    /// a Trash folder (the home folder's ".Trash", a disk's ".Trashes" and each user's Trash in that), as the path bar
    /// and the sidebar call it.
    public static func folderDisplayName(
        _ path: DiskPath, homePath: DiskPath?, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> String {
        if path.isRoot { return startupDiskName }
        if path.string.isEmpty { return "" }
        return Paths.isTrashFolder(path, homePath: homePath) ? "Trash" : PathText.leafName(path)
    }

    /// What a tab is called in the strip: its folder (nil for none), or its search while results are showing.
    public static func describe(
        currentPath: DiskPath?, searchVisible: Bool, searchQuery: String, searchRootPath: DiskPath?,
        searchRunning: Bool, homePath: DiskPath?, startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> TabDescription {
        // An empty path is no folder, as a tab saved by an earlier version may hold one.
        let currentPath = currentPath.flatMap { $0.string.isEmpty ? nil : $0 }
        let searchRootPath = searchRootPath.flatMap { $0.string.isEmpty ? nil : $0 }
        func name(_ path: DiskPath) -> String {
            folderDisplayName(path, homePath: homePath, startupDiskName: startupDiskName)
        }
        if searchVisible, !JSString.trimmed(searchQuery).isEmpty {
            let root = searchRootPath ?? currentPath
            return TabDescription(
                label: "“\(searchQuery)” in \(root.map(name) ?? "")",
                tooltip: "Searching \(root?.string ?? "")",
                kind: .search,
                searching: searchRunning)
        }
        return TabDescription(
            label: currentPath.map(name) ?? "Favorites",
            tooltip: currentPath?.string ?? "",
            kind: .folder,
            searching: false)
    }
}
