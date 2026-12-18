import Foundation

public struct HistoryMenuEntry: Equatable, Sendable {
    /// Position in the history list, to jump to.
    public var index: Int
    public var path: DiskPath
    /// The folder's name, as the sidebar would show it.
    public var label: String
    /// The folder that contains it, with the home folder as "~".
    public var detail: String
}

/// The folders offered when Back or Forward is held: where each step in that direction leads, nearest
/// first.
public enum HistoryMenu {
    public static let limit = 12

    public static func backEntries(
        historyPaths: [DiskPath], historyIndex: Int, homePath: DiskPath,
        startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> [HistoryMenuEntry] {
        var entries: [HistoryMenuEntry] = []
        var index = historyIndex - 1
        while index >= 0, entries.count < limit {
            entries.append(
                entry(
                    path: path(in: historyPaths, at: index), index: index, homePath: homePath,
                    startupDiskName: startupDiskName))
            index -= 1
        }
        return entries
    }

    public static func forwardEntries(
        historyPaths: [DiskPath], historyIndex: Int, homePath: DiskPath,
        startupDiskName: String = VolumePaths.defaultStartupDiskName
    ) -> [HistoryMenuEntry] {
        var entries: [HistoryMenuEntry] = []
        var index = max(0, historyIndex + 1)
        while index < historyPaths.count, entries.count < limit {
            entries.append(
                entry(
                    path: path(in: historyPaths, at: index), index: index, homePath: homePath,
                    startupDiskName: startupDiskName))
            index += 1
        }
        return entries
    }

    private static func path(in paths: [DiskPath], at index: Int) -> DiskPath {
        index < paths.count ? paths[index] : ""
    }

    private static func entry(path: DiskPath, index: Int, homePath: DiskPath, startupDiskName: String)
        -> HistoryMenuEntry
    {
        let units = Array(path.string.utf16)
        let parentPath = DiskPath(JSString.string(units[..<min(units.count, max(1, units.lastIndex(of: 0x2F) ?? -1))]))
        return HistoryMenuEntry(
            index: index,
            path: path,
            label: FavoriteLabel.label(for: path, homePath: homePath, startupDiskName: startupDiskName),
            detail: path.isRoot ? "" : Places.abbreviate(parentPath, homePath: homePath))
    }
}
