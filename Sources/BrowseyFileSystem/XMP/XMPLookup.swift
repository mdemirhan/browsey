// A picture's XMP found from the picture alone: its sidecars beside it by name, and its own
import BrowseyFoundation
import Foundation
import os

/// What a picture's XMP says, for the views that show one picture at a time or read no facts (the viewer, the Info
/// panel, the Icons view's and the filmstrip's pictures of a RAW): its sidecars are found beside it by the names the
/// folder's sidecars are paired by (`SidecarIndex`), "IMG_0138.ARW.xmp" and "IMG_0138.xmp", and read with its own XMP.
/// What a sidecar says is kept by its path, time and size, so a sidecar unchanged isn't read again; the picture's own
/// XMP is kept as well (`OwnXMPReads`).
public enum XMPLookup {
    /// The XMP sidecars beside the picture at `path`: one named after its whole name, then one after its name without
    /// the extension, each spelled with a lowercase or capital extension; the same file once on a disk that ignores case.
    public static func sidecars(ofPicture path: String) -> [String] {
        sidecars(ofPicture: path, listed: ListedSidecars.shared.names(besidePicture: path))
    }

    /// The XMP sidecars beside the picture at `path`, where its folder has the possible sidecars' names `listed`
    /// (`ListedSidecars`): only a name it has is looked for on disk. Nil looks for each.
    static func sidecars(ofPicture path: String, listed: Set<String>?) -> [String] {
        if listed?.isEmpty == true { return [] }
        let picture = DiskPath(path)
        let folder = picture.parent
        let name = picture.name
        let ext = (name as NSString).pathExtension
        guard !ext.isEmpty else { return [] }
        let stem = (name as NSString).deletingPathExtension
        var found: [String] = []
        var seen = Set<UInt64>()
        for base in [name, stem] {
            if let listed, !listed.contains(ListedSidecars.folded(base: base, fileExtension: "xmp")) { continue }
            for sidecarExtension in ["xmp", "XMP"] {
                let candidate = folder.appending("\(base).\(sidecarExtension)").string
                var info = stat()
                guard lstat(candidate, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                    seen.insert(UInt64(info.st_ino)).inserted
                else { continue }
                // By the name it has on its disk: one that ignores case finds `IMG.XMP` asked for as `IMG.xmp`.
                found.append(DiskPath.nameOnDisk(candidate).map { folder.appending($0).string } ?? candidate)
            }
        }
        return found
    }

    /// The sidecars of other apps beside the picture at `path` (`OtherSidecars.pictureExtensions`), by its whole name
    /// and by its name without its extension, each file once, in that order, by the name it has on its disk (a disk
    /// that ignores case finds `IMG_0001.AAE` asked for as `IMG_0001.aae`).
    public static func otherSidecars(ofPicture path: String) -> [String] {
        otherSidecars(ofPicture: path, listed: ListedSidecars.shared.names(besidePicture: path))
    }

    /// The sidecars of other apps beside the picture at `path`, where its folder has the possible sidecars' names
    /// `listed` (`ListedSidecars`): only a name it has is looked for on disk. Nil looks for each.
    static func otherSidecars(ofPicture path: String, listed: Set<String>?) -> [String] {
        if listed?.isEmpty == true { return [] }
        let picture = DiskPath(path)
        let name = picture.name
        guard !(name as NSString).pathExtension.isEmpty else { return [] }
        let stem = (name as NSString).deletingPathExtension
        // Each base folded once, its extensions added to it (`ListedSidecars.folded(base:fileExtension:)`).
        let foldedBases = listed == nil ? [] : [ListedSidecars.folded(name), ListedSidecars.folded(stem)]
        var found: [String] = []
        var seen = Set<UInt64>()
        for sidecarExtension in OtherSidecars.pictureExtensions {
            for (position, base) in [name, stem].enumerated() {
                if let listed, !listed.contains(foldedBases[position] + "." + sidecarExtension.uppercased()) {
                    continue
                }
                for spelled in [sidecarExtension, sidecarExtension.uppercased()] {
                    let candidate = picture.parent.appending("\(base).\(spelled)").string
                    var info = stat()
                    guard lstat(candidate, &info) == 0, info.st_mode & S_IFMT == S_IFREG,
                        seen.insert(UInt64(info.st_ino)).inserted
                    else { continue }
                    let named = DiskPath.nameOnDisk(candidate).map { picture.parent.appending($0).string }
                    found.append(named ?? candidate)
                }
            }
        }
        return found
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
    public static func summary(ofPicture path: String) -> XMPSummary? {
        summary(ofPicture: path, ownReads: .shared)
    }

    static func summary(ofPicture path: String, ownReads: OwnXMPReads) -> XMPSummary? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_flags & UInt32(SF_DATALESS) == 0 else { return nil }
        let listed = ListedSidecars.shared.names(besidePicture: path)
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
    public static func turn(ofPicture path: String) -> UInt8? {
        turn(ofPicture: path, ownReads: .shared)
    }

    static func turn(ofPicture path: String, ownReads: OwnXMPReads) -> UInt8? {
        let name = NodePath.basename(path)
        guard PicturePreviewRenderer.isRaw(extension: String(NodePath.extname(name).dropFirst())) else { return nil }
        var packets = sidecars(ofPicture: path).compactMap { sidecar in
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
