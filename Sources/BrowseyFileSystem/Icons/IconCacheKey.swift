import BrowseyFoundation
import Foundation

public enum IconEntryKind: Sendable, Equatable {
    case file, directory, symlinkFile, symlinkDirectory, alias, aliasDirectory, bundle, other
}

/// What the icon cache key depends on in a listing entry.
public struct IconEntry: Sendable, Equatable {
    public var path: DiskPath
    public var name: String
    public var `extension`: String
    public var kind: IconEntryKind
    /// Known for listing entries; nil for a search result, whose extension-less files are then asked for by path.
    public var isExecutable: Bool?
    /// A folder with its own icon, which it can't share with the others.
    public var hasCustomIcon: Bool
    /// A folder's tag color, which it is drawn in.
    public var tagColor: FinderTagColor?
    /// A folder known to hold nothing. One not known to is drawn as holding something.
    public var isEmptyFolder: Bool
    /// A symbolic link, whatever it leads to: a link to an app or another package is listed as a bundle.
    public var isSymlink: Bool

    public init(
        path: DiskPath, name: String = "", extension: String = "", kind: IconEntryKind = .file,
        isExecutable: Bool? = nil, hasCustomIcon: Bool = false, tagColor: FinderTagColor? = nil,
        isEmptyFolder: Bool = false, isSymlink: Bool = false
    ) {
        self.isSymlink = isSymlink
        self.path = path
        self.name = name
        self.extension = `extension`
        self.kind = kind
        self.isExecutable = isExecutable
        self.hasCustomIcon = hasCustomIcon
        self.tagColor = tagColor
        self.isEmptyFolder = isEmptyFolder
    }
}

/// The plain icons shared by a whole kind of item, drawn from a sample item of that kind.
public enum GenericIconKind: String, Sendable, CaseIterable {
    case folder, emptyFolder, file, executable

    public var cacheKey: String {
        switch self {
        case .folder: "kind:directory"
        case .emptyFolder: "kind:directory:empty"
        case .file: "kind:file"
        case .executable: "kind:executable"
        }
    }
}

/// An icon to be fetched: where it is cached, and the item (or kind) it is drawn from.
public struct IconRequest: Sendable, Equatable {
    public var cacheKey: String
    public var path: DiskPath
    public var generic: GenericIconKind?
    /// Drawn as the plain folder of this tag color, which all such folders share.
    public var tint: FinderTagColor?
    /// A folder that holds nothing: which sample of a tag color it is drawn from.
    public var isEmptyFolder: Bool
    /// A folder asked for by its path, with the picture of its own that Finder draws.
    public var isFolder: Bool
    /// A Finder alias: drawn as its original is, with the arrow on it, as Finder draws one.
    public var isAlias: Bool
    /// A symbolic link: drawn as its original is, with a chain where an alias has the arrow (`LinkBadge`).
    public var isSymlink: Bool

    public init(
        cacheKey: String, path: DiskPath, generic: GenericIconKind? = nil, tint: FinderTagColor? = nil,
        isEmptyFolder: Bool = false, isFolder: Bool = false, isAlias: Bool = false, isSymlink: Bool = false
    ) {
        self.isAlias = isAlias
        self.isSymlink = isSymlink
        self.cacheKey = cacheKey
        self.path = path
        self.generic = generic
        self.tint = tint
        self.isEmptyFolder = isEmptyFolder
        self.isFolder = isFolder
    }

    /// The icon of a listing entry. Files share one icon per extension, extension-less files one of two,
    /// and ordinary folders one for holding something and one for holding nothing; apps, bundles, symlinks,
    /// volumes and special folders have their own.
    ///
    /// A special folder (by its path) or a disk is drawn by NSWorkspace, not Quick Look: its picture doesn't change
    /// with what it holds, and Quick Look looks inside, which for Desktop, Documents and Downloads makes macOS ask for
    /// permission though the folder was only shown.
    public init(entry: IconEntry) {
        let key = IconCacheKey.key(for: entry)
        let tint = entry.tagColor.flatMap {
            key == IconCacheKey.tintedFolderKey($0, isEmpty: entry.isEmptyFolder) ? $0 : nil
        }
        let generic = IconCacheKey.genericKind(forKey: key)
        self.init(
            cacheKey: key, path: entry.path, generic: generic, tint: tint,
            isEmptyFolder: tint != nil && entry.isEmptyFolder,
            isFolder: entry.kind == .directory && generic == nil && tint == nil
                && !IconCacheKey.isDrawnBySystem(entry),
            isAlias: entry.kind == .alias || entry.kind == .aliasDirectory,
            isSymlink: entry.isSymlink || entry.kind == .symlinkFile || entry.kind == .symlinkDirectory)
    }

    /// An application's own icon, for the app pop-ups and lists in Settings.
    public static func app(path: DiskPath) -> IconRequest {
        IconRequest(cacheKey: "app:\(path.string)", path: path)
    }

    /// The plain folder of a tag color, which all folders of that color share. The path is not used.
    public static func tintedFolder(_ color: FinderTagColor, isEmpty: Bool) -> IconRequest {
        IconRequest(
            cacheKey: IconCacheKey.tintedFolderKey(color, isEmpty: isEmpty), path: "/", tint: color,
            isEmptyFolder: isEmpty)
    }

    /// The plain icon of a kind. The path is not used for an icon asked for by kind.
    public static func generic(_ kind: GenericIconKind) -> IconRequest {
        IconRequest(cacheKey: kind.cacheKey, path: "/", generic: kind)
    }
}

public enum IconCacheKey {
    /// The folders macOS draws with their own icon, by path: the startup disk's and the home folder's. A folder of one
    /// of these names anywhere else is an ordinary folder, drawn with its tag color.
    static func specialFolderPaths(homePath: DiskPath) -> Set<DiskPath> {
        let home = homePath.string.utf8.last == UInt8(ascii: "/") ? String(homePath.string.dropLast()) : homePath.string
        let system = ["/Applications", "/Developer", "/Library", "/System", "/Users"]
        let own = [
            "Applications", "Desktop", "Documents", "Downloads", "Library", "Movies", "Music", "Pictures", "Public",
        ]
        return Set((system + own.map { home + "/" + $0 }).map(DiskPath.init))
    }

    private static let specialFolders = specialFolderPaths(homePath: .home)

    /// A special folder or a disk's top folder, which is drawn as the disk: a drive, a disk image, a network share.
    static func isDrawnBySystem(_ entry: IconEntry) -> Bool {
        isDrawnBySystem(path: entry.path)
    }

    static func isDrawnBySystem(path: DiskPath) -> Bool {
        let text = path.string
        let trimmed =
            text.utf8.count > 1 && text.utf8.last == UInt8(ascii: "/") ? DiskPath(String(text.dropLast())) : path
        return VolumePaths.isVolumeRootPath(path) || specialFolders.contains(trimmed)
    }

    public static func key(for entry: IconEntry) -> String {
        switch entry.kind {
        // An alias is drawn as Finder draws it, by what its original is (`IconSamples.aliasLink`).
        case .bundle, .other, .symlinkFile, .symlinkDirectory, .alias, .aliasDirectory:
            return "path:\(entry.path.string)"
        case .directory:
            let isEmpty = entry.isEmptyFolder
            if entry.hasCustomIcon || isDrawnBySystem(entry) {
                return isEmpty ? "path:\(entry.path.string):empty" : "path:\(entry.path.string)"
            }
            return entry.tagColor.map { tintedFolderKey($0, isEmpty: isEmpty) }
                ?? (isEmpty ? GenericIconKind.emptyFolder : .folder).cacheKey
        case .file:
            break
        }
        let fileExtension = entry.extension.lowercased()
        if !fileExtension.isEmpty {
            return "ext:\(fileExtension)"
        }
        // A listing says whether such a file is executable; anything else (a search result) does not,
        // and is asked for by path.
        if let executable = entry.isExecutable {
            return executable ? GenericIconKind.executable.cacheKey : GenericIconKind.file.cacheKey
        }
        return "path:\(entry.path.string)"
    }

    /// The key the folders of a tag color share, those holding nothing apart from the others.
    static func tintedFolderKey(_ color: FinderTagColor, isEmpty: Bool = false) -> String {
        "\((isEmpty ? GenericIconKind.emptyFolder : .folder).cacheKey):\(color.rawValue)"
    }

    /// The extension of a key the files of one extension share; nil for other keys.
    public static func fileExtension(ofKey key: String) -> String? {
        // By bytes: an extension that starts with a combining mark would join the ":" by `Character`.
        key.utf8.starts(with: "ext:".utf8) ? String(decoding: key.utf8.dropFirst(4), as: UTF8.self) : nil
    }

    /// The sample kind to draw a shared key from; nil for keys that go with one path.
    public static func genericKind(forKey key: String) -> GenericIconKind? {
        GenericIconKind.allCases.first { $0.cacheKey == key }
    }
}
