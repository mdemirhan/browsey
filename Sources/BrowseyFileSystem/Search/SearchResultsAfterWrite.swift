// Search results kept as they are after a write, but for what it removed and what it renamed
import BrowseyFoundation
import Foundation

/// A renamed item: where it was and where it is.
public struct SearchResultRename: Equatable, Sendable {
    public var from: DiskPath
    public var to: DiskPath

    public init(from: DiskPath, to: DiskPath) {
        self.from = from
        self.to = to
    }
}

/// Renames to look a path up in: where a path is after them costs as much as the path is deep, however many they are.
public struct SearchResultRenames: Sendable {
    private var destinations: [DiskPath: DiskPath] = [:]

    public init(_ renamed: [SearchResultRename] = []) {
        for rename in renamed { add(rename) }
    }

    public var isEmpty: Bool { destinations.isEmpty }

    /// Of two renames of one path the first is kept.
    public mutating func add(_ rename: SearchResultRename) {
        if destinations[rename.from] == nil { destinations[rename.from] = rename.to }
    }

    /// Where `path` is after the renames, when it is a renamed item or inside one; nil when it didn't move. Only
    /// renames of the item itself and of folders holding it apply, the deepest first, so items that swapped names
    /// each take the other's. A rename inside a renamed folder finds the item where it was, and the folder then takes
    /// it along, whichever path the write gave the item.
    public func path(_ path: DiskPath) -> DiskPath? {
        guard !destinations.isEmpty else { return nil }
        let units = Array(path.string.utf8)
        let slash = UInt8(ascii: "/")
        var current = path
        var moved = false
        var end = units.count
        while end > 0 {
            let from = DiskPath(String(decoding: units[..<end], as: UTF8.self))
            if let to = destinations[from], let next = SearchResults.replacingPrefix(current, from, to) {
                current = next
                moved = true
            }
            // The folder above: up to the slash before, the first one aside.
            guard let above = units[..<end].lastIndex(of: slash), above > 0 else { break }
            end = above
        }
        return moved ? current : nil
    }
}

extension SearchResults {
    /// `results` without the items at or inside a path of `removed`, and with those at or inside a renamed item at
    /// their new paths, found as the search would have found them there; nil when no result is one of them. A renamed item
    /// stays though its new name may not match the search. Paths are compared byte for byte.
    public static func afterWrite(
        _ results: [SearchResultItem], rootPath: DiskPath, removed: [DiskPath], renamed: [SearchResultRename]
    ) -> [SearchResultItem]? {
        guard !removed.isEmpty || !renamed.isEmpty else { return nil }
        let gone = Set(removed)
        let renames = SearchResultRenames(renamed)
        var changed = false
        var kept: [SearchResultItem] = []
        kept.reserveCapacity(results.count)
        for item in results {
            if isAtOrInsideAny(item.path, gone) {
                changed = true
                continue
            }
            guard let path = renames.path(item.path) else {
                kept.append(item)
                continue
            }
            changed = true
            kept.append(moved(item, to: path, rootPath: rootPath))
        }
        return changed ? kept : nil
    }

    /// Where `path` is after `renamed` (`SearchResultRenames.path`); for many paths, make the renames once.
    public static func path(_ path: DiskPath, after renamed: [SearchResultRename]) -> DiskPath? {
        SearchResultRenames(renamed).path(path)
    }

    /// Whether `path` is one of `paths` or inside one: each folder above it is looked up, so the cost grows with the
    /// path's depth, not with how many paths there are.
    public static func isAtOrInsideAny(_ path: DiskPath, _ paths: Set<DiskPath>) -> Bool {
        guard !paths.isEmpty else { return false }
        if paths.contains(path) { return true }
        let units = Array(path.string.utf16)
        let slash = UInt16(UInt8(ascii: "/"))
        var index = 1
        while index < units.count {
            if units[index] == slash {
                let folder = String(decoding: units[..<index], as: UTF16.self)
                if paths.contains(DiskPath(folder)) { return true }
            }
            index += 1
        }
        return false
    }

    /// Whether `path` is `folder` or inside it, byte for byte. Unlike `DiskPath.isAtOrInside`, a folder spelled with a
    /// slash at its end holds what is in it.
    public static func isAtOrInside(_ path: DiskPath, _ folder: DiskPath) -> Bool {
        if path == folder { return true }
        // The folder's bytes then a "/" (its own when it ends in one), compared in place.
        var path = path.string
        var folder = folder.string
        return path.withUTF8 { path in
            folder.withUTF8 { folder in
                let slash = UInt8(ascii: "/")
                let length = folder.count
                let endsInSlash = length > 0 && folder[length - 1] == slash
                guard path.count > length || (endsInSlash && path.count == length) else { return false }
                guard endsInSlash || path[length] == slash else { return false }
                guard length > 0, let pathStart = path.baseAddress, let folderStart = folder.baseAddress else {
                    return true
                }
                return memcmp(pathStart, folderStart, length) == 0
            }
        }
    }

    /// `path` with `from` replaced by `to` when it is `from` or inside it; nil otherwise.
    static func replacingPrefix(_ path: DiskPath, _ from: DiskPath, _ to: DiskPath) -> DiskPath? {
        if path == from { return to }
        guard !from.isRoot, path.isInside(from) else { return nil }
        return DiskPath(to.string + String(decoding: path.string.utf8.dropFirst(from.string.utf8.count), as: UTF8.self))
    }

    /// `item` at `path`: its name, extension, hidden mark and folders as the search would give them there; a folder
    /// stays a folder, or a package, while its extension stays (an item inside a renamed folder keeps its name), and
    /// one renamed to another extension is a package as its new name tells; a file stays a file, a link a link.
    private static func moved(_ item: SearchResultItem, to path: DiskPath, rootPath: DiskPath) -> SearchResultItem {
        let isFolder = item.kind == .directory || item.kind == .bundle
        let keepsExtension = SearchResults.extensionOf(path.name) == item.fileExtension
        var next = SearchResults.item(
            rootPath: rootPath, outputPath: isFolder ? path.string + "/" : path.string,
            isPackageType: { keepsExtension ? item.kind == .bundle : SystemPackages.isPackageType($0) })
        if !isFolder { next.kind = item.kind }
        next.isSymlink = item.isSymlink
        // A rename changes neither its time nor its size.
        next.modifiedMs = item.modifiedMs
        next.sizeBytes = item.sizeBytes
        return next
    }
}
