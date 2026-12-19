import BrowseyFoundation
import CBrowsey
import Darwin
import Foundation

/// Finder aliases and symbolic links: what each is, and where it leads.
///
/// An alias is a file that holds where its original is, found again after the original is moved or renamed; a
/// symbolic link holds a path. Opening either, or looking at what is in it, reaches the original; everything else
/// (Rename, Copy, Compress, Get Info) acts on the alias or the link itself, as in Finder.
public enum Links {
    /// Whether the file at `path` is a Finder alias. A symbolic link isn't one, though the system's own check says it
    /// is. Told from Finder's flag in one `getattrlist` (1 to 2 µs, where the system's check through a URL took 7);
    /// an item that can't be read that way is asked through the URL.
    public static func isFinderAlias(_ path: DiskPath) -> Bool {
        switch browsey_has_alias_flag(path.string) {
        case 1: return true
        case 0: return false
        default: return isFinderAliasByURL(path)
        }
    }

    /// The system's own check, by the item's URL.
    static func isFinderAliasByURL(_ path: DiskPath) -> Bool {
        let values = try? path.url(isDirectory: false).resourceValues(
            forKeys: [.isAliasFileKey, .isSymbolicLinkKey])
        return values?.isAliasFile == true && values?.isSymbolicLink != true
    }

    /// Whether the symbolic link or alias at `path` leads nowhere: its original is gone. One whose original is on a
    /// disk or a server not connected isn't counted, as the original may still be there: nothing is mounted to look,
    /// and nothing asked. Nor is one whose original can't be reached (a folder on the way that can't be entered), or
    /// an alias kept only in a cloud. Anything else isn't broken.
    public static func isBroken(_ path: DiskPath, isLink: Bool) -> Bool {
        if isLink {
            var info = stat()
            if fstatat(AT_FDCWD, path.string, &info, 0) == 0 { return false }
            // Gone only when the system says so: an original in a folder that can't be entered may well be there.
            guard [ENOENT, ENOTDIR, ELOOP].contains(errno) else { return false }
            guard let target = linkTarget(path) else { return true }
            return !isOnDiskNotConnected(target)
        }
        guard isFinderAlias(path) else { return false }
        // An alias whose own data is only in a cloud would be downloaded to be resolved: it isn't, and isn't counted.
        var own = stat()
        if lstat(path.string, &own) == 0, own.st_flags & UInt32(SF_DATALESS) != 0 { return false }
        let url = path.url(isDirectory: false)
        if (try? URL(resolvingAliasFileAt: url, options: [.withoutUI, .withoutMounting])) != nil { return false }
        guard let data = try? URL.bookmarkData(withContentsOf: url),
            let volume = URL.resourceValues(forKeys: [.volumeURLKey], fromBookmarkData: data)?.volume
        else { return true }
        return FileManager.default.fileExists(atPath: volume.path)
    }

    /// What the symbolic link at `path` holds, made whole from its folder when it is relative, its `..` taken out
    /// (`../../Volumes/Disk/a` from a folder two deep is on that disk). Text, as the link holds it: it is only looked
    /// at for a disk's folder, never compared with a listed path.
    private static func linkTarget(_ path: DiskPath) -> String? {
        guard let target = try? FileManager.default.destinationOfSymbolicLink(atPath: path.string) else { return nil }
        // By bytes: a name that starts with a combining mark joins the slash before it into one `Character`.
        let slash = UInt8(ascii: "/")
        if target.utf8.first == slash { return target }
        var parts: [Substring.UTF8View.SubSequence] = []
        for part in (path.parent.string + "/" + target).utf8.split(separator: slash) {
            if part.elementsEqual("..".utf8) {
                _ = parts.popLast()
            } else if !part.elementsEqual(".".utf8) {
                parts.append(part)
            }
        }
        return "/" + parts.map { String(decoding: $0, as: UTF8.self) }.joined(separator: "/")
    }

    /// Whether `path` is on a disk that would be under /Volumes and isn't there.
    /// Cut by bytes, as `linkTarget` is.
    private static func isOnDiskNotConnected(_ path: String) -> Bool {
        let parts = path.utf8.split(separator: UInt8(ascii: "/"), omittingEmptySubsequences: true)
        guard parts.count >= 2, parts[0].elementsEqual("Volumes".utf8) else { return false }
        return !FileManager.default.fileExists(atPath: "/Volumes/" + String(decoding: parts[1], as: UTF8.self))
    }

    /// Where `path` leads: a symbolic link or an alias followed to its original, through any number of either, as a
    /// real path. Anything else is its own real path. Nil when the original can't be found, or is on a disk or a
    /// server not connected: nothing is mounted and nothing asked to find it.
    public static func original(of path: DiskPath) -> DiskPath? {
        var current = path
        for _ in 0..<16 {
            guard let real = realPath(current) else { return nil }
            guard isFinderAlias(real) else { return real }
            guard
                let next = try? URL(
                    resolvingAliasFileAt: real.url(isDirectory: false), options: [.withoutUI, .withoutMounting]),
                let spelled = DiskPath(urlSpelling: next)
            else { return nil }
            // In the URL's spelling, which `realpath` above spells as the disk does on the next turn.
            current = spelled
        }
        return nil
    }

    /// `original(of:)`, and whether it is a folder to open in place: not a package, which opens as a file does.
    public static func originalItem(of path: DiskPath) -> (path: DiskPath, isFolder: Bool)? {
        guard let original = original(of: path) else { return nil }
        var isDirectory: ObjCBool = false
        guard FileManager.default.fileExists(atPath: original.string, isDirectory: &isDirectory) else { return nil }
        return (original, isDirectory.boolValue && !SystemPackages.isPackageFolder(at: original))
    }

    /// Each path, or an alias's original in its place; nil for an alias whose original can't be found. Looked up away
    /// from the main thread. A symbolic link stays as it is: whatever opens it follows it.
    public static func originalsOfAliases(_ paths: [DiskPath]) async -> [DiskPath?] {
        await BlockingWork.run { paths.map { isFinderAlias($0) ? original(of: $0) : $0 } }
    }

    private static func realPath(_ path: DiskPath) -> DiskPath? {
        guard let pointer = Darwin.realpath(path.string, nil) else { return nil }
        defer { free(pointer) }
        return DiskPath(String(cString: pointer))
    }

    /// Writes a symbolic link at `linkPath` holding `original`'s whole path, as `ln -s` does with one: it leads there
    /// from wherever it is moved, and breaks once the original moves. An item already at `linkPath` is never replaced.
    public static func writeSymbolicLink(to original: DiskPath, at linkPath: DiskPath) throws {
        guard symlink(original.string, linkPath.string) == 0 else {
            throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
        }
    }

    /// Writes a symbolic link at `linkPath` holding the way to `original` from the link's folder ("IMG_0001.CR3" beside
    /// it, "../Raw/IMG_0001.CR3" from a folder beside Raw), so it still leads there when the two move together: the
    /// folder renamed, copied to another disk, archived. Worked out from both folders' real paths (`RelativeLink`).
    /// An original on another disk than the link is refused (`RelativeLinkError`): that way breaks once the disk is
    /// mounted under another name. An item already at `linkPath` is never replaced.
    public static func writeRelativeSymbolicLink(to original: DiskPath, at linkPath: DiskPath) throws {
        let folder = linkPath.parent
        guard let realFolder = realPath(folder), let realOriginalFolder = realPath(original.parent) else {
            throw POSIXError(.ENOENT)
        }
        if let refusal = relativeLinkRefusal(to: original, in: folder) { throw refusal }
        let held = RelativeLink.text(to: realOriginalFolder.appending(original.name), from: realFolder)
        guard symlink(held, linkPath.string) == 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
    }

    /// Why a relative link to `original` can't be made in `folder`, or nil when it can: the two are on different disks.
    /// The original itself, not followed (`lstat`): a disk's own top folder is on that disk, though the folder it is in
    /// isn't, and a link to a link is on the disk the link is. A folder not made yet is on its nearest folder's disk.
    /// Each is asked of the disk, so call it away from the main thread.
    public static func relativeLinkRefusal(to original: DiskPath, in folder: DiskPath) -> RelativeLinkError? {
        var originalInfo = stat()
        guard lstat(original.string, &originalInfo) == 0 else { return nil }
        var folderInfo = stat()
        var existing = folder
        while stat(existing.string, &folderInfo) != 0 {
            guard errno == ENOENT, !existing.isRoot else { return nil }
            existing = existing.parent
        }
        return folderInfo.st_dev == originalInfo.st_dev ? nil : RelativeLinkError(original: original)
    }

    /// Writes a Finder alias of `original` at `aliasPath`, as Finder's Make Alias does: a file holding where the
    /// original is, marked as an alias, that finds it again after it is moved or renamed. Like Finder's, it also holds
    /// where the original is from the alias, which the system looks at first: an alias copied with its original leads
    /// to the copy beside it, and to the original again once that copy is gone, as it is never written again.
    ///
    /// The system writes where the original is from the alias only when the alias's file is there as it is asked, so
    /// the file is made empty first, and taken away again if the alias can't be written. An item already at
    /// `aliasPath` is never replaced.
    public static func writeAlias(of original: DiskPath, at aliasPath: DiskPath) throws {
        let descriptor = open(aliasPath.string, O_CREAT | O_EXCL | O_WRONLY, 0o644)
        guard descriptor >= 0 else { throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO) }
        close(descriptor)
        do {
            let alias = aliasPath.url(isDirectory: false)
            let data = try original.fileURL().bookmarkData(
                options: .suitableForBookmarkFile, includingResourceValuesForKeys: nil, relativeTo: alias)
            try URL.writeBookmarkData(data, to: alias)
        } catch {
            unlink(aliasPath.string)
            throw error
        }
    }
}

/// A relative symbolic link refused: its original is on another disk than the folder it would be made in.
public struct RelativeLinkError: Error, LocalizedError, Equatable {
    public let original: DiskPath

    public var errorDescription: String? {
        "\u{201C}\(original.name)\u{201D} is on another disk, so a relative link to it would break once that disk is "
            + "mounted under another name. Use Make Symbolic Link In\u{2026} instead."
    }
}
