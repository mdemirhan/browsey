import Foundation

/// What is known of one folder's size (the folder size cache's entry).
public enum FolderSizeEntry: Equatable, Sendable {
    case idle
    /// Being measured, or `waiting` for another measurement to end first.
    case calculating(jobID: String, waiting: Bool = false)
    case ready(sizeBytes: Int64, diskBytes: Int64, fileCount: Int, folderCount: Int)
    case error(message: String)

    /// What a folder's size says while it is measured again: the last measurement (`measuredBefore`, `.ready`) in
    /// place of the measurement under way, until the new one comes; otherwise the entry as it is.
    public static func shown(_ entry: FolderSizeEntry?, measuredBefore: FolderSizeEntry?) -> FolderSizeEntry? {
        guard case .calculating? = entry, case .ready? = measuredBefore else { return entry }
        return measuredBefore
    }
}

/// The last measurement of the folder a view shows, kept from one showing to the next, for the size it says while the
/// folder is measured again: the one source the Info panel's subtitle, Contains, Size and its Copy take it from.
public struct FolderMeasurementKept: Sendable {
    private var last: (path: DiskPath, entry: FolderSizeEntry)?

    public init() {}

    /// The folder `path`'s last measurement while `entry` measures it again; nil otherwise. A measurement that comes
    /// is kept; another folder, nothing measured, a failure or a stop lets it go.
    public mutating func measuredBefore(_ entry: FolderSizeEntry?, of path: DiskPath?) -> FolderSizeEntry? {
        guard let path, let entry else {
            last = nil
            return nil
        }
        let key = path
        switch entry {
        case .ready:
            last = (key, entry)
            return nil
        case .calculating where last?.path == key:
            return last?.entry
        case .calculating, .idle, .error:
            last = nil
            return nil
        }
    }

    /// The view shows nothing measurable now: the next folder starts afresh.
    public mutating func forget() {
        last = nil
    }
}

/// A selected item, as far as its size is concerned.
public struct SelectionItem: Equatable, Sendable {
    public var path: DiskPath
    /// A directory or a bundle: its size is calculated. A link to a folder is not, it counts as
    /// the link itself.
    public var isFolderSizeEligible: Bool

    public init(path: DiskPath, isFolderSizeEligible: Bool) {
        self.path = path
        self.isFolderSizeEligible = isFolderSizeEligible
    }
}

/// The size of several selected items, for the status bar and the Info panel: known only once the size
/// of every one of them is, files from the list and folders from the folder size cache.
public struct SelectionSize: Equatable, Sendable {
    /// The total, when the size of every item is known.
    public var totalBytes: Int64?
    /// The selected folders and packages, whose sizes are calculated.
    public var folderPaths: [DiskPath]
    /// The selection's folder sizes as one, for the same controls as one folder's: calculating while
    /// any is, Calculate while any is not known, and the totals once all are. Nil when nothing is
    /// selected that is calculated, or while a file's size is still unknown.
    public var folderSizeEntry: FolderSizeEntry?

    public init(totalBytes: Int64?, folderPaths: [DiskPath], folderSizeEntry: FolderSizeEntry?) {
        self.totalBytes = totalBytes
        self.folderPaths = folderPaths
        self.folderSizeEntry = folderSizeEntry
    }
}

public enum SelectionSizing {
    public static func summarize(
        _ items: [SelectionItem],
        fileSize: (DiskPath) -> Int64?,
        folderSize: (DiskPath) -> FolderSizeEntry
    ) -> SelectionSize {
        summarize(items, fileSizeAt: { _, item in fileSize(item.path) }, folderSize: folderSize)
    }

    public static func summarize(
        _ items: [SelectionItem],
        fileSizeAt: (Int, SelectionItem) -> Int64?,
        folderSize: (DiskPath) -> FolderSizeEntry
    ) -> SelectionSize {
        var folderPaths: [DiskPath] = []
        var folderEntries: [FolderSizeEntry] = []
        var fileBytes: Int64 = 0
        var filesKnown = true
        var fileCount = 0
        for (index, item) in items.enumerated() {
            if item.isFolderSizeEligible {
                folderPaths.append(item.path)
                folderEntries.append(folderSize(item.path))
                continue
            }
            fileCount += 1
            if let size = fileSizeAt(index, item) {
                fileBytes += size
            } else {
                filesKnown = false
            }
        }

        var sizeBytes = fileBytes
        // Files have no size on disk in the list: it is shown only for folders alone.
        var diskBytes: Int64? = fileCount == 0 ? 0 : nil
        var innerFileCount = 0
        var innerFolderCount = 0
        var foldersKnown = true
        var anyCalculating = false
        var anyRunning = false
        for folder in folderEntries {
            if case .calculating(_, let waiting) = folder {
                anyCalculating = true
                if !waiting { anyRunning = true }
            }
            guard case .ready(let size, let disk, let files, let folders) = folder else {
                foldersKnown = false
                continue
            }
            sizeBytes += size
            if let current = diskBytes {
                diskBytes = current + disk
            }
            innerFileCount += files
            innerFolderCount += folders
        }

        let totalBytes: Int64? = filesKnown && foldersKnown ? sizeBytes : nil
        var folderSizeEntry: FolderSizeEntry?
        if !folderPaths.isEmpty {
            if anyCalculating {
                // Waiting only while none of them is being measured.
                folderSizeEntry = .calculating(jobID: "", waiting: !anyRunning)
            } else if !foldersKnown {
                folderSizeEntry = .idle
            } else if let totalBytes {
                // Everything selected and everything inside it, as Finder counts a selection.
                folderSizeEntry = .ready(
                    sizeBytes: totalBytes,
                    diskBytes: diskBytes ?? totalBytes,
                    fileCount: fileCount + innerFileCount,
                    folderCount: folderPaths.count + innerFolderCount)
            }
        }
        return SelectionSize(totalBytes: totalBytes, folderPaths: folderPaths, folderSizeEntry: folderSizeEntry)
    }
}
