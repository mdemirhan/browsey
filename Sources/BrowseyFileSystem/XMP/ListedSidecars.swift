// The sidecars' names in a folder of this Mac's own disks, read once while the folder stays as it was
import BrowseyFoundation
import Darwin
import Foundation
import os

/// A folder as it is: which disk and file it is, and its modified and changed times. A name added to the folder,
/// renamed or removed gives it other times, and its changed time can't be set back, as a sync or restore tool sets the
/// modified one.
struct FolderStamp: Hashable, Sendable {
    var device: Int64
    var inode: UInt64
    var modified: timespec
    var changed: timespec

    init(_ info: stat) {
        device = Int64(info.st_dev)
        inode = UInt64(info.st_ino)
        modified = info.st_mtimespec
        changed = info.st_ctimespec
    }

    /// The folder at `path` as it is now; nil where it isn't a folder.
    static func read(_ path: String) -> FolderStamp? {
        var info = stat()
        guard stat(path, &info) == 0, info.st_mode & S_IFMT == S_IFDIR else { return nil }
        return FolderStamp(info)
    }

    /// When the folder last changed, by either time.
    var lastChange: TimeInterval {
        func seconds(_ time: timespec) -> TimeInterval { TimeInterval(time.tv_sec) + TimeInterval(time.tv_nsec) / 1e9 }
        return max(seconds(modified), seconds(changed))
    }

    static func == (left: FolderStamp, right: FolderStamp) -> Bool {
        left.device == right.device && left.inode == right.inode && left.modified.tv_sec == right.modified.tv_sec
            && left.modified.tv_nsec == right.modified.tv_nsec && left.changed.tv_sec == right.changed.tv_sec
            && left.changed.tv_nsec == right.changed.tv_nsec
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(device)
        hasher.combine(inode)
        hasher.combine(modified.tv_sec)
        hasher.combine(modified.tv_nsec)
    }
}

/// The names of the possible sidecars (an XMP's, or another app's, `OtherSidecars.pictureExtensions`) in the folders
/// pictures are looked at in, so a look for a picture's sidecars (`XMPLookup`) looks on disk only for the names its
/// folder has: one look at the folder in place of up to 28 at names beside the picture. A folder's names are read
/// whole, once, and kept while the folder is as it was when they were read (`FolderStamp`).
///
/// Only where a folder's times say every change: on APFS and HFS+, whose changed time moves with any change and can't
/// be set back. FAT and exFAT keep one time for both, which a sync or restore tool sets back; a share's listing can be
/// one its client kept from before (macOS keeps SMB folders' listings a while), which a time read from the server
/// doesn't show. Elsewhere a picture's sidecars are looked for name by name, as they always were. A folder changed less
/// than 2 s before isn't read either: HFS+ keeps a folder's times to the second, and a name added in the second of the
/// last change leaves them as they were. Nor is a folder that can't be read to its end, or changes while it is read.
///
/// Names are compared only where they are plain (`isPlain`: printable ASCII, no `#`): two such names are one on these
/// disks only when they are one whatever their case. A folder with a possible sidecar named otherwise, or a picture
/// named otherwise, is looked in name by name, as a disk may take such a name for another (HFS+ passes over some
/// characters and finds a long name by one with `#`, a disk that ignores case takes some letters for ASCII ones).
public final class ListedSidecars: @unchecked Sendable {
    /// The one the looks go by.
    public static let shared = ListedSidecars()

    private struct Folder {
        var stamp: FolderStamp
        /// The possible sidecars' names (`folded`); nil where one isn't plain (`isPlain`).
        var names: Set<String>?
    }

    private struct Known {
        var trusted: Bool
        var asked: TimeInterval
    }

    private struct State {
        var folders = LRUCache<DiskPath, Folder>(capacity: ListedSidecars.foldersKept)
        /// Whether the mount table puts a folder on a disk of this Mac's, by its path.
        var local: [DiskPath: Known] = [:]
        /// Whether a disk's times say every change of its folders (`trustsTimes`), by its device.
        var disks: [Int64: Known] = [:]
        /// The folders being read, which other looks meanwhile don't read again.
        var reading: Set<DiskPath> = []
    }

    /// The folders whose names are kept at most: the ones pictures are being looked at in.
    static let foldersKept = 64
    /// How long after a folder's last change its names may be read.
    static let settled: TimeInterval = 2
    /// How long what the mount table and a disk say of a folder is taken as said.
    static let knownFor: TimeInterval = 60
    /// The kinds of disk whose folders' times say every change.
    static let trustedKinds: Set<String> = ["apfs", "hfs"]

    private let state = OSAllocatedUnfairLock(uncheckedState: State())
    private let now: @Sendable () -> TimeInterval
    private let isLocal: @Sendable (String) -> Bool
    private let trustsTimes: @Sendable (String) -> Bool
    private let readNames: @Sendable (String) -> [String]?

    /// `now` is the clock a folder's last change is compared with; `isLocal` says whether a folder is on a disk of this
    /// Mac's by the mount table (which a share that stopped answering doesn't hold up), asked before the folder is
    /// looked at; `trustsTimes` whether the disk a folder is on, as the system has it, is one whose times say every
    /// change (`trustedKinds`); `readNames` lists a folder's possible sidecars' names whole, nil when it can't.
    init(
        now: @escaping @Sendable () -> TimeInterval = { Date().timeIntervalSince1970 },
        isLocal: @escaping @Sendable (String) -> Bool = { VolumeTokens.isLocal($0) },
        trustsTimes: @escaping @Sendable (String) -> Bool = { ListedSidecars.diskTrustsTimes($0) },
        readNames: @escaping @Sendable (String) -> [String]? = { ListedSidecars.possibleSidecars(inFolder: $0) }
    ) {
        self.now = now
        self.isLocal = isLocal
        self.trustsTimes = trustsTimes
        self.readNames = readNames
    }

    /// The possible sidecars' names (`folded`) of the folder of the picture at `path`; nil where they can't be told, and
    /// the picture's sidecars are looked for name by name. Looks at the folder, and reads it once after each change:
    /// off the main thread.
    public func names(besidePicture path: String) -> Set<String>? {
        let picture = DiskPath(path)
        guard Self.isPlain(picture.name) else { return nil }
        let folder = picture.parent
        guard onLocalDisk(folder), let stamp = FolderStamp.read(folder.string), trustsTimes(of: stamp, folder) else {
            return nil
        }
        guard now() - stamp.lastChange > Self.settled else { return nil }
        // The names kept, or the folder taken to be read, at once: no two looks read it one after the other.
        enum Found {
            case kept(Set<String>?)
            case reading, read
        }
        let found = state.withLock { state -> Found in
            if let kept = state.folders.read(folder), kept.stamp == stamp { return .kept(kept.names) }
            return state.reading.insert(folder).inserted ? .read : .reading
        }
        switch found {
        case .kept(let names): return names
        case .reading: return nil
        case .read: break
        }
        defer { state.withLock { _ = $0.reading.remove(folder) } }
        guard let possible = readNames(folder.string), FolderStamp.read(folder.string) == stamp else { return nil }
        let read = Folder(
            stamp: stamp, names: possible.allSatisfy(Self.isPlain) ? Set(possible.map(Self.folded)) : nil)
        state.withLock { _ = $0.folders.write(read, for: folder) }
        return read.names
    }

    private func onLocalDisk(_ folder: DiskPath) -> Bool {
        let uptime = ProcessInfo.processInfo.systemUptime
        if let known = state.withLock({ $0.local[folder] }), uptime - known.asked < Self.knownFor {
            return known.trusted
        }
        let local = isLocal(folder.string)
        state.withLock { state in
            if state.local.count >= Self.foldersKept * 4 { state.local = [:] }
            state.local[folder] = Known(trusted: local, asked: uptime)
        }
        return local
    }

    /// Whether the disk the folder stamped is on, by its device, is one whose times say every change; asked of the
    /// system once a minute a disk.
    private func trustsTimes(of stamp: FolderStamp, _ folder: DiskPath) -> Bool {
        let uptime = ProcessInfo.processInfo.systemUptime
        if let known = state.withLock({ $0.disks[stamp.device] }), uptime - known.asked < Self.knownFor {
            return known.trusted
        }
        let trusted = trustsTimes(folder.string)
        state.withLock { $0.disks[stamp.device] = Known(trusted: trusted, asked: uptime) }
        return trusted
    }

    /// Whether the disk `folder` is on is a disk of this Mac's of a kind whose folders' times say every change.
    static func diskTrustsTimes(_ folder: String) -> Bool {
        var info = statfs()
        guard statfs(folder, &info) == 0, info.f_flags & UInt32(MNT_LOCAL) != 0 else { return false }
        let kind = withUnsafeBytes(of: info.f_fstypename) {
            String(cString: $0.bindMemory(to: CChar.self).baseAddress!)
        }
        return trustedKinds.contains(kind)
    }

    /// The names in `folder` that may be sidecars' (`mayBeSidecar`), hidden ones too; nil when it can't be read to its
    /// end.
    static func possibleSidecars(inFolder folder: String) -> [String]? {
        guard let listing = opendir(folder) else { return nil }
        defer { closedir(listing) }
        var names: [String] = []
        while true {
            // Set before each read: readdir says the end and a failure alike, with errno telling them apart.
            errno = 0
            guard let item = readdir(listing) else { break }
            guard Int32(item.pointee.d_type) != DT_DIR else { continue }
            let name = withUnsafeBytes(of: item.pointee.d_name) { bytes in
                String(decoding: bytes.prefix(Int(item.pointee.d_namlen)), as: UTF8.self)
            }
            if mayBeSidecar(name) { names.append(name) }
        }
        return errno == 0 ? names : nil
    }

    // MARK: Names

    /// Whether a name may be a sidecar's: its extension is one, in any case, or has a byte beyond printable ASCII,
    /// which a disk may take for one. Byte by byte, as every name of a folder is asked: no string is made.
    static func mayBeSidecar(_ name: String) -> Bool {
        var code: UInt64 = 0
        var length = 0
        for byte in name.utf8.reversed() {
            if byte == UInt8(ascii: ".") { return length > 0 && extensionCodes.contains(code) }
            // Beyond printable ASCII in the extension: a disk may take it for one, if there is an extension at all.
            if !isPrintable(byte) { return name.utf8.contains(UInt8(ascii: ".")) }
            length += 1
            guard length <= 8 else { return false }
            let lowered = (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte | 0x20 : byte
            code = code << 8 | UInt64(lowered)
        }
        return false
    }

    /// The sidecars' extensions, each its bytes read from its end, as `mayBeSidecar` reads a name.
    private static let extensionCodes = Set(
        (["xmp"] + OtherSidecars.pictureExtensions).map { ext in
            ext.utf8.reversed().reduce(UInt64(0)) { $0 << 8 | UInt64($1) }
        })

    /// Whether a name is plain, the names compared here: printable ASCII (HFS+ passes over some control characters),
    /// and no `#`, which HFS+ also finds a long name by (`IMG#1A2B.xmp`, the name it gives older apps).
    static func isPlain(_ name: String) -> Bool {
        name.utf8.allSatisfy { isPrintable($0) && $0 != UInt8(ascii: "#") }
    }

    private static func isPrintable(_ byte: UInt8) -> Bool { (0x20..<0x7F).contains(byte) }

    /// A plain name as it is compared: in capitals, as two plain names are one on these disks whatever their case (and
    /// exactly as they are on one that tells case apart, where this takes a few for one, which only costs a look).
    static func folded(_ name: String) -> String { name.uppercased() }

    /// The form of the plain name `base` with `fileExtension` (`folded`).
    static func folded(base: String, fileExtension: String) -> String {
        folded(base) + "." + fileExtension.uppercased()
    }
}
