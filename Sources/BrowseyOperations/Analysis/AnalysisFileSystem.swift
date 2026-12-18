import BrowseyFileSystem
import BrowseyFoundation
import Darwin
import Foundation

/// What the review asks of the disk: the reading calls, and the questions a disk may not answer. Each question's
/// default is used when a file system leaves the call out.
public protocol AnalysisFileSystem: IdentityFileSystem {
    /// Whether the volume holding `path` tells names apart by letter case (`pathconf(_PC_CASE_SENSITIVE)`), or
    /// nil when it doesn't say. Without it, an existing name is looked up with its case swapped.
    func isCaseSensitive(_ path: DiskPath) throws -> Bool?
    /// Whether macOS shows the folder as one item, a package; nil when it can't tell.
    /// Without it, the folder's extension decides.
    func isPackage(_ path: DiskPath) throws -> Bool?
    /// Whether a "._name" file is AppleDouble metadata that macOS reads as "name"'s own attributes. Without it,
    /// every "._name" file is an ordinary item.
    func isAppleDouble(_ path: DiskPath) -> Bool
    /// Whether the item is in quarantine (it has `com.apple.quarantine`): it came from the internet. Without it,
    /// nothing is.
    func isQuarantined(_ path: DiskPath) -> Bool
    /// The file system of the disk holding `path`, as `statfs` names it ("apfs", "hfs", "exfat", "msdos", "smbfs"…);
    /// nil when it can't be told. Without it, Replace if Newer isn't offered.
    func fileSystemType(_ path: DiskPath) -> String?
}

extension AnalysisFileSystem {
    public func fileSystemType(_ path: DiskPath) -> String? { nil }
    public func isCaseSensitive(_ path: DiskPath) throws -> Bool? { nil }
    public func isPackage(_ path: DiskPath) throws -> Bool? { nil }
    public func isAppleDouble(_ path: DiskPath) -> Bool { false }
    public func isQuarantined(_ path: DiskPath) -> Bool { false }
}

/// Whether the name at `path` is an app's.
func hasAppExtension(_ path: DiskPath) -> Bool {
    (path.string as NSString).pathExtension.caseInsensitiveCompare("app") == .orderedSame
}

/// The disk itself, asked as the app's native file system asks it.
extension PosixFileSystem: AnalysisFileSystem {
    public func isCaseSensitive(_ path: DiskPath) throws -> Bool? {
        try NativeFS.isCaseSensitive(path.string)
    }

    /// `NSURLIsPackageKey`: true for folders Finder shows as one item, by their type or
    /// by the folder's own package bit; nil when it can't be told (the item is gone, say).
    public func isPackage(_ path: DiskPath) throws -> Bool? {
        let values = try? path.fileURL().resourceValues(forKeys: [.isPackageKey])
        return values?.isPackage
    }

    public func isAppleDouble(_ path: DiskPath) -> Bool {
        NativeFS.isAppleDoubleOnItsVolume(path.string)
    }

    public func isQuarantined(_ path: DiskPath) -> Bool {
        getxattr(path.string, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) >= 0
    }

    /// A symbolic link's is its folder's disk's: one that leads nowhere, or to a disk of a kind not known, is still
    /// pasted to and from the disk it is on.
    public func fileSystemType(_ path: DiskPath) -> String? {
        var info = statfs()
        guard NativeFS.statfsOfItem(path.string, &info) else { return nil }
        return withUnsafeBytes(of: &info.f_fstypename) { bytes in
            String(decoding: bytes.prefix { $0 != 0 }, as: UTF8.self)
        }
    }
}

/// Whether a folder is a package, which is pasted whole: never merged with another, as mixing
/// two versions of an app or a document breaks it. macOS is asked when it can be; otherwise the extension tells.
public func isPackageFolder(_ fileSystem: some AnalysisFileSystem, _ path: DiskPath) -> Bool {
    // path-border
    CopyPasteNames.isPackage(folderAt: path.string) { (try? fileSystem.isPackage(DiskPath($0))) ?? nil }
}

/// Free only when lstat says nothing is there (ENOENT); any other failure counts as taken, so
/// a name is never reused by mistake.
public func isPathTaken(_ fileSystem: some IdentityFileSystem, _ path: DiskPath) -> Bool {
    do {
        _ = try fileSystem.lstat(path)
        return true
    } catch {
        return errorCode(error) != .errno(ENOENT)
    }
}

/// `resolveDuplicateName` on a disk: Finder-style "name copy.ext", "name copy 2.ext", … that is free on disk and
/// not already claimed by another item of the same paste (`reserved`, keyed by `NameKeys.exactDestinationKey`).
public func resolveDuplicateName(
    _ sourceName: String, in directory: DiskPath, _ fileSystem: some IdentityFileSystem,
    reserved: Set<NameKeys.Exact>? = nil, options: CopyPasteNames.Options = .init()
) throws -> DiskPath {
    // path-border
    let name = try CopyPasteNames.resolveDuplicateName(
        sourceName: sourceName, in: directory.string, reserved: reserved, options: options,
        exists: { isPathTaken(fileSystem, DiskPath($0)) })
    return DiskPath(name)
}

/// `detectCaseSensitivity` on a disk: whether the volume holding `directory` tells names apart by letter case.
public func detectCaseSensitivity(_ fileSystem: some AnalysisFileSystem, in directory: DiskPath) -> Bool {
    CopyPasteNames.detectCaseSensitivity(CaseProbe(fileSystem: fileSystem), in: directory.string)  // path-border
}

/// What the case probe sees of the disk. A lookup without ids (or devices) gives values that no probe takes for
/// an id, as `fileIdOf` gives nothing for them.
private struct CaseProbe<FileSystem: AnalysisFileSystem>: CopyPasteNames.CaseProbingFileSystem {
    let fileSystem: FileSystem

    func isCaseSensitive(_ directory: String) -> Bool? {
        (try? fileSystem.isCaseSensitive(DiskPath(directory))) ?? nil  // path-border
    }

    func entries(_ directory: String) -> [String] {
        (try? fileSystem.readdir(DiskPath(directory))) ?? []  // path-border
    }

    func lookup(_ path: String) -> CopyPasteNames.Lookup {
        do {
            let stats = try fileSystem.lstat(DiskPath(path))  // path-border
            return .found(dev: stats.dev.map { UInt64(bitPattern: $0) } ?? .max, ino: stats.ino ?? .max)
        } catch {
            return errorCode(error) == .errno(ENOENT) ? .missing : .failed
        }
    }
}
