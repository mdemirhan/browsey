// A picture's XMP found from the picture: its sidecars from its folder's listing or beside it by name, and its own
import BrowseyFoundation
import Foundation
import os

/// What a picture's XMP says, for the views that show one picture at a time or read no facts (the viewer, the Info
/// panel, the Icons view's and the filmstrip's pictures of a RAW): its sidecars, "IMG_0138.ARW.xmp" and
/// "IMG_0138.xmp", taken from its folder's listing where the caller has it, or else looked for beside it by name, and
/// read with its own XMP. What a sidecar says is kept by its path, time and size, so a sidecar unchanged isn't read
/// again; the picture's own XMP is kept as well (`OwnXMPReads`).
public enum XMPLookup {
    /// The XMP sidecars of the picture at `path`: one named after its whole name, then one after its name without its
    /// extension, each by the name it has on its disk. `listed` is what its folder's listing pairs with it
    /// (`ListingSidecars`), where the caller has it, and nothing is looked for but those; nil looks for each beside it.
    public static func sidecars(ofPicture path: String, listed: [DirectoryEntry]? = nil) -> [String] {
        found(ofPicture: path, extensions: ["xmp"], listed: listed)
    }

    /// The sidecars of other apps of the picture at `path` (`OtherSidecars.pictureExtensions`), each under the names
    /// its app gives it (`OtherSidecars.namings`), in that order, by the name it has on its disk; from `listed` as
    /// `sidecars(ofPicture:listed:)` takes them.
    public static func otherSidecars(ofPicture path: String, listed: [DirectoryEntry]? = nil) -> [String] {
        found(ofPicture: path, extensions: OtherSidecars.pictureExtensions, listed: listed)
    }

    /// The sidecars of the picture at `path` with `extensions` (lowercased), in their order, each named as its app
    /// names it, in its own order (`OtherSidecars.namings`), the lowercase spelling before the capital one. From
    /// `listed` where it can say (`listingSays`), else looked for beside it by name: in capitals too only where the
    /// folder's disk tells case apart, or doesn't say (`tellsCaseApart`, asked of the system where nil).
    static func found(
        ofPicture path: String, extensions: [String], listed: [DirectoryEntry]?, tellsCaseApart: Bool? = nil
    ) -> [String] {
        let picture = DiskPath(path)
        let name = picture.name
        guard !(name as NSString).pathExtension.isEmpty else { return [] }
        let stem = (name as NSString).deletingPathExtension
        let folder = picture.parent
        if let listed, listingSays(stem: stem) {
            return fromListing(listed, folder: folder, name: name, extensions: extensions)
        }
        // A disk that ignores case finds `IMG.XMP` asked for as `IMG.xmp`: one look a name. Asked at each look, one
        // call that asks nothing of the disk's files, so a disk mounted in place of another is never taken for it.
        let bothSpellings = tellsCaseApart ?? (pathconf(folder.string, _PC_CASE_SENSITIVE) != 0)
        var found: [String] = []
        var seen = Set<UInt64>()
        for sidecarExtension in extensions {
            for naming in OtherSidecars.namings(ofExtension: sidecarExtension) {
                let base = naming == .wholeName ? name : stem
                let spellings = bothSpellings ? [sidecarExtension, sidecarExtension.uppercased()] : [sidecarExtension]
                for spelled in spellings {
                    let candidate = folder.appending("\(base).\(spelled)").string
                    guard let inode = regularFile(candidate), seen.insert(inode).inserted else { continue }
                    // By the name it has on its disk: one that ignores case finds `IMG.XMP` asked for as `IMG.xmp`.
                    found.append(DiskPath.nameOnDisk(candidate).map { folder.appending($0).string } ?? candidate)
                }
            }
        }
        return found
    }

    /// Whether a folder's listing says which sidecars a picture of the name `stem` without its extension has: not
    /// where the stem itself ends in a picture's or a movie's extension (`IMG.ARW.JPG`, exported), whose sidecar named
    /// after it (`IMG.ARW.xmp`) the listing leaves unpaired, as it may be the sidecar of a picture `IMG.ARW` instead.
    public static func listingSays(stem: String) -> Bool {
        let inner = (stem as NSString).pathExtension
        return inner.isEmpty || !SidecarIndex.isPictureOrMovie(extension: inner)
    }

    /// The sidecars of `listed` with `extensions` for the picture `name` in `folder`, in the order the looks find them
    /// (`found`): only one in the picture's own folder (the unified Trash lists several folders, whose names it pairs
    /// together), named as its app names it, and a file there now, not a link nor one gone since the folder was read.
    /// Its extension in any case, as the listing pairs it.
    static func fromListing(
        _ listed: [DirectoryEntry], folder: DiskPath, name: String, extensions: [String]
    ) -> [String] {
        let wholeKey = BrowseyFoundation.NameKeys.nameKey(name, caseSensitive: false)
        var ranked: [(rank: Int, path: String)] = []
        var seen = Set<UInt64>()
        for entry in listed {
            let spelled = (entry.name as NSString).pathExtension
            let lowered = spelled.lowercased()
            guard let extensionRank = extensions.firstIndex(of: lowered) else { continue }
            let sidecar = DiskPath(entry.path)
            guard sidecar.parent == folder else { continue }
            // The listing pairs it by the picture's whole name or by its name without its extension, as its disk
            // compares names.
            let base = (entry.name as NSString).deletingPathExtension
            let naming: SidecarNaming =
                BrowseyFoundation.NameKeys.nameKey(base, caseSensitive: false) == wholeKey ? .wholeName : .stem
            // One file by two names (a hard link) once, as a look by name finds it.
            guard let namingRank = OtherSidecars.namings(ofExtension: lowered).firstIndex(of: naming),
                let inode = regularFile(entry.path), seen.insert(inode).inserted
            else { continue }
            ranked.append(((extensionRank * 2 + namingRank) * 2 + (spelled == lowered ? 0 : 1), entry.path))
        }
        return ranked.enumerated()
            .sorted { ($0.element.rank, $0.offset) < ($1.element.rank, $1.offset) }
            .map(\.element.path)
    }

    /// The file number of the regular file at `path`, not followed if a link; nil for anything else, or nothing.
    private static func regularFile(_ path: String) -> UInt64? {
        var info = stat()
        guard lstat(path, &info) == 0, info.st_mode & S_IFMT == S_IFREG else { return nil }
        return UInt64(info.st_ino)
    }

    /// Whether a folder's listing can stand for the looks beside its pictures (`ListingSidecars`): a folder of a disk
    /// of this Mac's, APFS or HFS+, whose disk says whether it tells case apart. Its changes reach the listing as they
    /// happen, and two names are one on it exactly when the listing takes them for one, whatever their case and accents.
    /// Not a share, whose changes from another Mac its watch may not hear and whose listing can be one kept from
    /// before; nor FAT or exFAT, which keep two spellings of an accent as two names. Asks the mount table, which no
    /// disk holds up, then the disk itself: as the folder is read, off the main thread.
    public static func listingAnswers(forFolder folder: String) -> Bool {
        guard VolumeTokens.isLocal(folder) else { return false }
        var info = statfs()
        guard statfs(folder, &info) == 0, info.f_flags & UInt32(MNT_LOCAL) != 0 else { return false }
        let kind = withUnsafeBytes(of: info.f_fstypename) {
            String(cString: $0.bindMemory(to: CChar.self).baseAddress!)
        }
        return (kind == "apfs" || kind == "hfs") && pathconf(folder, _PC_CASE_SENSITIVE) >= 0
    }

    /// The largest `.pp3` read: a processing profile is a few kilobytes.
    static let otherSidecarLimit = 1 << 20

    /// What the sidecar of another app at `path` says (`OtherSidecars.fields`): a `.pp3` is read, the editing apps'
    /// files only named. Reads a file: off the main thread.
    public static func otherSidecar(at path: String) -> XMPFields? {
        let name = NodePath.basename(path)
        var text: String?
        if OtherSidecars.readsText(extension: (name as NSString).pathExtension) {
            var info = stat()
            guard stat(path, &info) == 0, info.st_size <= otherSidecarLimit,
                info.st_flags & UInt32(SF_DATALESS) == 0,
                let data = FileManager.default.contents(atPath: path)
            else { return nil }
            text = String(decoding: data, as: UTF8.self)
        }
        return OtherSidecars.fields(name: name, text: text)
    }

    /// What the picture at `path` says, its sidecars' and its own XMP put together; nil where neither says anything, or
    /// it can't be read (a file in iCloud only isn't). Reads files: off the main thread.
    /// `listed`: the sidecars its folder's listing pairs with it, where the caller has them (`sidecars(ofPicture:listed:)`).
    public static func summary(ofPicture path: String, listed: [DirectoryEntry]? = nil) -> XMPSummary? {
        summary(ofPicture: path, listed: listed, ownReads: .shared)
    }

    static func summary(ofPicture path: String, listed: [DirectoryEntry]? = nil, ownReads: OwnXMPReads) -> XMPSummary? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        var packets = sidecars(ofPicture: path, listed: listed).compactMap { sidecar in
            cachedSidecar(sidecar).map { XMPPacket(origin: .sidecar(NodePath.basename(sidecar)), fields: $0) }
        }
        packets += otherSidecars(ofPicture: path, listed: listed).compactMap { sidecar in
            otherSidecar(at: sidecar).map { XMPPacket(origin: .sidecar(NodePath.basename(sidecar)), fields: $0) }
        }
        if let own = ownReads.fields(ofPicture: path) { packets.append(XMPPacket(origin: .file, fields: own)) }
        guard !packets.isEmpty else { return nil }
        let name = NodePath.basename(path)
        let summary = XMPSummary(
            packets: packets, pictureName: name,
            isRaw: PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(name).dropFirst())))
        return summary.isEmpty ? nil : summary
    }

    /// The turn the sidecars beside a RAW give it, an EXIF orientation 1 to 8; nil for any other picture, and for a RAW
    /// no sidecar turns, or whose own XMP is newer than its sidecars' (a DNG turned since, in itself), as `XMPSummary`
    /// has it. Its sidecars are read, each once while it is unchanged, and its own XMP only where a sidecar turns it,
    /// once while it is unchanged too (`OwnXMPReads`).
    /// `listed` as `summary(ofPicture:listed:)` takes it.
    public static func turn(ofPicture path: String, listed: [DirectoryEntry]? = nil) -> UInt8? {
        turn(ofPicture: path, listed: listed, ownReads: .shared)
    }

    static func turn(ofPicture path: String, listed: [DirectoryEntry]? = nil, ownReads: OwnXMPReads) -> UInt8? {
        let name = NodePath.basename(path)
        guard PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(name).dropFirst())) else { return nil }
        var packets = sidecars(ofPicture: path, listed: listed).compactMap { sidecar in
            cachedSidecar(sidecar).map { XMPPacket(origin: .sidecar(NodePath.basename(sidecar)), fields: $0) }
        }
        guard packets.contains(where: { $0.fields.orientation != nil }) else { return nil }
        if let own = ownReads.fields(ofPicture: path) { packets.append(XMPPacket(origin: .file, fields: own)) }
        return XMPSummary(packets: packets, pictureName: name, isRaw: true).orientation
    }

    // MARK: Sidecars read before

    private struct Kept {
        var modifiedSeconds: Int
        var modifiedNanoseconds: Int
        var size: Int64
        var fields: XMPFields?
    }

    /// The sidecars read, by path: a thousand at most, the least recently asked for let go first.
    private static let kept = OSAllocatedUnfairLock(uncheckedState: LRUCache<DiskPath, Kept>(capacity: keptLimit))
    static let keptLimit = 1000

    /// Whether what the sidecar at `path` says is kept, for a test.
    static func isSidecarKept(_ path: String) -> Bool { kept.withLock { $0.contains(DiskPath(path)) } }

    /// What the sidecar at `path` says, read again only when its time or size changed. One in iCloud only says nothing
    /// for now, which isn't kept: downloaded, it keeps its time and size.
    public static func cachedSidecar(_ path: String) -> XMPFields? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let (seconds, nanoseconds, size) = (info.st_mtimespec.tv_sec, info.st_mtimespec.tv_nsec, Int64(info.st_size))
        // By the path's bytes: two spellings of one name are two sidecars on a disk that keeps both.
        let key = DiskPath(path)
        if let known = kept.withLock({ $0.read(key) }), known.modifiedSeconds == seconds,
            known.modifiedNanoseconds == nanoseconds, known.size == size
        {
            return known.fields
        }
        let fields = XMPReader.sidecar(at: path)
        kept.withLock {
            _ = $0.write(
                Kept(modifiedSeconds: seconds, modifiedNanoseconds: nanoseconds, size: size, fields: fields), for: key)
        }
        return fields
    }
}
