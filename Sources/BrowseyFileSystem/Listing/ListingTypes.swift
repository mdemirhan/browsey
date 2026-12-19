import BrowseyFoundation
import Foundation

/// What an entry of a folder is, as the listing classifies it.
public enum EntryKind: String, Sendable, Hashable, Codable, CaseIterable {
    case directory
    case file
    case symlinkDirectory = "symlink_directory"
    case symlinkFile = "symlink_file"
    /// A Finder alias: a file holding where its original is. Of a file, or of an original that couldn't be found.
    case alias
    /// A Finder alias of a folder: still a file, listed with the folders as Finder lists it.
    case aliasDirectory = "alias_directory"
    case bundle
    case other

    /// Folders, links and aliases of folders: what "folders first" puts ahead. A bundle counts as a file.
    public var isDirectoryKind: Bool { self == .directory || self == .symlinkDirectory || self == .aliasDirectory }

    /// A Finder alias, of a folder or not.
    public var isAlias: Bool { self == .alias || self == .aliasDirectory }
}

public enum DirectorySortKey: String, Sendable, Hashable, Codable, CaseIterable {
    case name
    case modified
    /// The kind the system calls each item, as the Kind column shows it.
    case kind
    /// The app's own category of each item (`FileCategory`), from its extension.
    case category
    case size
    /// When each item was put in the folder (Date Added), as the folder read gives it.
    case added
    /// When each item was last opened (Date Last Opened), read for each item.
    case lastOpened
    /// When each item was made (Date Created), as the folder read gives it.
    case created
    /// When each picture or movie was taken, read for each item (`DatesTaken`); none for anything else, which goes last.
    case dateTaken
    /// The names of each item's tags, read for each item.
    case tags
}

/// What a listing reads besides what its order needs, for the groups the items are shown in: a date of each item, its
/// size, its first tag or its kind. Groups by name or category need nothing more.
public enum DirectoryGroupRead: String, Sendable, Hashable, Codable, CaseIterable {
    case none
    case modified
    case created
    case added
    case lastOpened
    case dateTaken
    case size
    case tags
    /// The kind the system calls each item (`DirectoryEntry.kindLabel`).
    case kind
}

public enum SortDirection: String, Sendable, Hashable, Codable, CaseIterable {
    case ascending = "asc"
    case descending = "desc"
}

public enum SizeStatus: String, Sendable, Hashable, Codable {
    case ready
    case deferred
    case unavailable
}

public struct TreeChild: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var name: String
    public var kind: EntryKind
    public var isHidden: Bool
    public var isSymlink: Bool
}

public struct TreeChildren: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var children: [TreeChild]
}

public struct DirectoryEntry: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var name: String
    public var fileExtension: String
    public var kind: EntryKind
    public var isHidden: Bool
    public var isSymlink: Bool
    /// Only for a file without an extension: whether it can be run. macOS draws such files with one of
    /// two icons, and this says which.
    public var isExecutable: Bool?
    /// A file's size, as the folder read gave it, or as it was asked for when listed sorted or grouped by size (a
    /// link's is its target's). Nil for a folder, and where neither gave it.
    public var sizeBytes: Int64?
    /// When the item was last modified and created, in milliseconds since 1970, and its permission bits, as the folder
    /// read gave them: shown until the item's own details are read. Nil for a link, whose are its target's, and where
    /// the read didn't give them.
    public var modifiedMs: Int64?
    public var createdMs: Int64?
    public var permissionMode: Int?
    /// Only for a folder Finder has given its own icon (Customize Folder, or a pasted picture).
    public var hasCustomIcon: Bool?
    /// Only for a folder with a colored tag: the color Finder draws it in, its last tag's.
    public var tagColor: FinderTagColor?
    /// Only for a folder known to hold nothing when listed; Finder draws one without the sheet of paper.
    public var isEmptyFolder: Bool?
    /// Only for an item with a Finder label, which macOS gives every item with a colored tag: the colors of its
    /// tags, read with the folder so they show with it.
    public var tagColors: [FinderTagColor]?
    /// When the item was put in its folder (Date Added), in milliseconds since 1970, as the folder read gave it: the
    /// date a listing sorted by Date Added is ordered by. Nil on a disk that doesn't keep it, and for an entry no
    /// folder read gave (a search result).
    public var addedMs: Int64?
    /// Only when listed for groups of a date: that date of the item, in milliseconds since 1970; nil for an item
    /// without it (never opened, a disk that doesn't keep when items were added).
    public var groupTimeMs: Int64?
    /// Only when listed for groups of tags: the name of the item's first tag; nil for one without tags.
    public var firstTag: String?
    /// Only when listed sorted or grouped by Date Taken: when the picture or movie was taken, in milliseconds since
    /// 1970 (`DatesTaken`); nil for anything else and for a file without the date.
    public var dateTakenMs: Int64?
    /// Only when listed with its tags' names (the filter bar shows, or the order or groups are by tags): the names,
    /// A to Z; empty for an item without tags. Nil when not read.
    public var tagNames: [String]?
    /// Only when listed for an order or groups by kind: the kind the system calls it, as the Kind column shows it.
    public var kindLabel: String?
    /// Only for an item whose name the disk holds in bytes that aren't UTF-8, or a search result in a folder so named
    /// (`DiskNames.read`): shown repaired, its path reaches no item, or another one, so nothing acts on it.
    public var nameIsUnreadable: Bool?
}

public struct DirectorySnapshot: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var parentPath: DiskPath?
    public var entries: [DirectoryEntry]
    /// The folder's modification time, taken before its entries were read (`FolderModifiedTime`): a change made since
    /// shows as another time, however long the listing was kept. Nil when it couldn't be read.
    public var modifiedTime: Double? = nil
    /// The time zone identifier used to convert `DirectoryEntry.dateTakenMs` when this snapshot read Date Taken; nil
    /// when Date Taken was not read for this snapshot.
    public var dateTakenTimeZoneID: String? = nil
    /// The groups the entries were read for, whose date is each entry's `groupTimeMs`; nil when not said.
    public var groupRead: DirectoryGroupRead? = nil
    /// The files with a sidecar's extension left out as hidden by their flag (hidden files not shown), not listed but
    /// kept for their pictures' stars and turn (`ListingSidecars`); nil where the read doesn't say, which is taken as
    /// some left out and not kept.
    public var hiddenSidecars: [DirectoryEntry]? = nil
    /// Whether the entries are of several folders (the unified Trash, each disk's Trash in one list), whose names are
    /// paired as one folder's; nil where the read doesn't say, which is taken as several.
    public var listsSeveralFolders: Bool? = nil

    /// Whether every sidecar of the entries' pictures is among them or `hiddenSidecars`, in their own folder: the read
    /// says which it left out as hidden, and one folder listed, so the pairing made of them can stand for the looks
    /// beside each picture (`ListingSidecars.answersLookups`).
    public var holdsEverySidecar: Bool { hiddenSidecars != nil && listsSeveralFolders == false }

    public init(
        path: DiskPath, parentPath: DiskPath?, entries: [DirectoryEntry], modifiedTime: Double? = nil,
        dateTakenTimeZoneID: String? = nil, groupRead: DirectoryGroupRead? = nil,
        hiddenSidecars: [DirectoryEntry]? = nil,
        listsSeveralFolders: Bool? = nil
    ) {
        self.path = path
        self.parentPath = parentPath
        self.entries = entries
        self.modifiedTime = modifiedTime
        self.dateTakenTimeZoneID = dateTakenTimeZoneID
        self.groupRead = groupRead
        self.hiddenSidecars = hiddenSidecars
        self.listsSeveralFolders = listsSeveralFolders
    }

    /// What was read for the entries beyond the folder read itself.
    public var reads: ListingReads { ListingReads(dateTakenTimeZoneID: dateTakenTimeZoneID, groupRead: groupRead) }
}

/// What a listing read for its entries beyond the folder read: Date Taken (in which time zone) and the date its groups
/// are of, so a value is taken from the entries only when the listing was read for it.
public struct ListingReads: Sendable, Hashable {
    public var dateTakenTimeZoneID: String?
    /// The groups' date read for the entries; nil for none, as for a listing that doesn't say.
    public var groupRead: DirectoryGroupRead?

    public init(dateTakenTimeZoneID: String? = nil, groupRead: DirectoryGroupRead? = nil) {
        self.dateTakenTimeZoneID = dateTakenTimeZoneID
        self.groupRead = groupRead == DirectoryGroupRead.none ? nil : groupRead
    }
}

/// A folder's modification time as its watch compares it: milliseconds, with those of the folders listed along with
/// it added (the Trash of each disk), as a change to any of them changes the total.
public enum FolderModifiedTime {
    public static func read(
        _ path: DiskPath, alsoListing: [DiskPath] = [], _ fileSystem: any ExplorerFileSystem
    ) -> Double? {
        guard let time = (try? fileSystem.stat(path))?.mtimeMs else { return nil }
        return alsoListing.reduce(Double(time)) { total, other in
            total + Double((try? fileSystem.stat(other))?.mtimeMs ?? 0)
        }
    }
}

public struct EntryMetadata: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var kindLabel: String
    public var createdAt: Date?
    public var modifiedAt: Date?
    public var sizeBytes: Int64?
    public var sizeStatus: SizeStatus
    public var permissionMode: Int?
    /// When the item was put in its folder; nil on a disk that doesn't keep it.
    public var addedAt: Date? = nil
    /// When the item was last opened; nil for one never opened.
    public var lastOpenedAt: Date? = nil
}

public struct MetadataBatch: Sendable, Hashable, Codable {
    public var directoryPath: DiskPath
    public var items: [EntryMetadata]
}

public struct ItemProperties: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var name: String
    public var fileExtension: String
    public var kind: EntryKind
    public var kindLabel: String
    public var isHidden: Bool
    public var isSymlink: Bool
    public var createdAt: Date?
    public var modifiedAt: Date?
    public var sizeBytes: Int64?
    public var sizeStatus: SizeStatus
    public var permissionMode: Int?
    /// When the item was put in its folder; nil on a disk that doesn't keep it.
    public var addedAt: Date? = nil
    /// When the item was last opened; nil for one never opened.
    public var lastOpenedAt: Date? = nil
    /// For a symbolic link or an alias, where it leads (`Links.original`); nil when its original can't be found, and
    /// for anything else.
    public var originalPath: DiskPath? = nil

    /// A symbolic link or an alias: what Get Info says the original of.
    public var isLink: Bool { isSymlink || kind.isAlias }
}

public struct PathSuggestion: Sendable, Hashable, Codable {
    public var path: DiskPath
    public var name: String
    public var isDirectory: Bool
}

public struct PathSuggestions: Sendable, Hashable, Codable {
    /// What was typed, as it was typed: text, not a path the disk gave.
    public var inputPath: String
    public var basePath: DiskPath?
    public var suggestions: [PathSuggestion]
}

/// A change made to the folder a window watches.
public struct FolderChange: Sendable, Hashable, Codable {
    public var path: DiskPath
    /// The items in the folder that changed, or nil when that isn't known (too many, or a change noticed
    /// only by the folder's modification time).
    public var changedPaths: [DiskPath]?

    public init(path: DiskPath, changedPaths: [DiskPath]?) {
        self.path = path
        self.changedPaths = changedPaths
    }
}

/// Why a listing could not be made.
public enum ExplorerError: Error, Equatable, CustomStringConvertible, Sendable {
    case notADirectory(String)
    case outsideDirectory(path: String, directory: String)
    /// A system call refused: `call` is the one the message names (`scandir`, `stat`).
    case system(code: Int32, path: String, call: String = "scandir")

    /// What the folder's error card and the folder tree say, naming the folder alone: "You don’t have permission
    /// to open “Desktop”." The code the app branches on is in the case; `description` keeps the system's own text, for
    /// the log.
    public var message: String {
        switch self {
        case .notADirectory(let path): "\(Self.quoted(path)) isn\u{2019}t a folder."
        case .outsideDirectory(let path, let directory):
            "\(Self.quoted(path)) isn\u{2019}t inside \(Self.quoted(directory))."
        case .system(let code, let path, _): Self.message(code, Self.quoted(path))
        }
    }

    private static func message(_ code: Int32, _ name: String) -> String {
        switch code {
        case EACCES: "You don\u{2019}t have permission to open \(name)."
        case EPERM:
            "Browsey isn\u{2019}t allowed to open \(name). Allow it in System Settings \u{2192} Privacy & Security "
                + "\u{2192} Files & Folders or Full Disk Access."
        // Said of a folder gone and of a path mistyped in Go To alike.
        case ENOENT: "\(name) can\u{2019}t be found."
        case ENOTDIR: "\(name) isn\u{2019}t a folder."
        default: "\(name) couldn\u{2019}t be read.\(Errno.namedSentence(of: code))"
        }
    }

    /// The item's name in quotes; the path itself for one without a name ("/").
    private static func quoted(_ path: String) -> String {
        let name = NodePath.basename(path)
        return "\u{201C}\(name.isEmpty ? path : name)\u{201D}"
    }

    /// A system error's text, "EACCES: permission denied, scandir '/x'": what the log keeps.
    public var description: String {
        switch self {
        case .notADirectory(let path): "Path is not a directory: \(path)"
        case .outsideDirectory(let path, let directory): "Path \(path) is outside \(directory)"
        case .system(let code, let path, let call): "\(Self.nodeText(code)), \(call) '\(path)'"
        }
    }

    /// The start of the message, the code first: the system's description in lower case, but for a few codes with
    /// words of their own ("i/o error", "resource busy or locked").
    private static func nodeText(_ code: Int32) -> String {
        guard let name = Errno.name(of: code) else {
            return "Unknown system error -\(code): Unknown system error -\(code)"
        }
        if let words = libuvWords[code] { return "\(name): \(words)" }
        let reason = Errno.description(of: code)
        return "\(name): \(reason.prefix(1).lowercased())\(reason.dropFirst())"
    }

    private static let libuvWords: [Int32: String] = [
        EIO: "i/o error", ELOOP: "too many symbolic links encountered", EBUSY: "resource busy or locked",
        ENOMEM: "not enough memory", ENAMETOOLONG: "name too long", EMFILE: "too many open files",
        ETIMEDOUT: "connection timed out", ENOTSUP: "operation not supported on socket",
    ]
}

extension FileCategory {
    /// An item's category from what its listing or search says of it: a folder, a link to one or an alias of one is a
    /// folder; a package and a file go by their extension. The one way every list, order, group and filter finds it.
    public static func of(kind: EntryKind, fileExtension: String) -> FileCategory {
        of(fileExtension: fileExtension, isFolder: kind.isDirectoryKind)
    }
}
