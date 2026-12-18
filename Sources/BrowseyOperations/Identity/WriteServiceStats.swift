import BrowseyFoundation
import CBrowsey
import Darwin
import Foundation

/// What `lstat` or `stat` says of an item, as the write engine uses it.
public struct WriteServiceStats: Equatable, Sendable {
    public enum FileType: Sendable {
        case file, directory, symlink, other
    }

    public var type: FileType
    public var size: Int64
    /// The whole `st_mode`, file type bits included.
    public var mode: UInt32
    public var mtimeMs: Double?
    /// When the item was made, which its disk keeps for it.
    public var birthtimeMs: Double?
    public var ino: UInt64?
    public var dev: Int64?
    /// How many names lead to the item (`st_nlink`); nil where unknown.
    public var links: UInt64?

    public init(
        type: FileType, size: Int64 = 0, mode: UInt32 = 0, mtimeMs: Double? = nil, birthtimeMs: Double? = nil,
        ino: UInt64? = nil, dev: Int64? = nil, links: UInt64? = nil
    ) {
        self.type = type
        self.size = size
        self.mode = mode
        self.mtimeMs = mtimeMs
        self.birthtimeMs = birthtimeMs
        self.ino = ino
        self.dev = dev
        self.links = links
    }

    public var isFile: Bool { type == .file }

    /// Whether `found`, the item at another name, is this file under the only name it has: the same disk and a file id
    /// that can be trusted (`fileIdOf`), and one link, so no other name leads to it. A name the disk takes for the
    /// file's own, whatever it folds ("straße" and "STRASSE" on APFS), finds it so. A folder, or a file with more
    /// names (a hard link under another name is another entry), is left to the names and the folder's entries.
    public func isOnlyName(_ found: WriteServiceStats) -> Bool {
        isFile && links == 1 && dev != nil && fileIdOf(ino) != nil && dev == found.dev && ino == found.ino
    }
    public var isDirectory: Bool { type == .directory }
    public var isSymbolicLink: Bool { type == .symlink }

    /// The stats of a `stat` structure.
    public init(_ info: stat) {
        let format = info.st_mode & S_IFMT
        type =
            switch format {
            case S_IFREG: .file
            case S_IFDIR: .directory
            case S_IFLNK: .symlink
            default: .other
            }
        size = Int64(info.st_size)
        mode = UInt32(info.st_mode)
        mtimeMs = Self.milliseconds(info.st_mtimespec)
        birthtimeMs = Self.milliseconds(info.st_birthtimespec)
        ino = UInt64(info.st_ino)
        dev = Int64(info.st_dev)
        links = UInt64(info.st_nlink)
    }

    /// Milliseconds: `sec * 1e3 + nsec / 1e6`.
    private static func milliseconds(_ time: timespec) -> Double {
        Double(time.tv_sec) * 1e3 + Double(time.tv_nsec) / 1e6
    }
}

/// What reading items for fingerprints, ids and stamps needs of the disk. The write service's file system
/// adds the writing calls to it.
public protocol IdentityFileSystem: Sendable {
    func lstat(_ path: DiskPath) throws -> WriteServiceStats
    func stat(_ path: DiskPath) throws -> WriteServiceStats
    func realpath(_ path: DiskPath) throws -> DiskPath
    func readdir(_ path: DiskPath) throws -> [String]
    /// What the link at `path` holds: a path that may be relative to the link's folder, so text rather than a
    /// `DiskPath`.
    func readlink(_ path: DiskPath) throws -> String
}

/// The disk itself, through system calls; errors carry fixed syscall names ("scandir" for a listing).
public struct PosixFileSystem: IdentityFileSystem {
    public init() {}

    public func lstat(_ path: DiskPath) throws -> WriteServiceStats {
        var info = Darwin.stat()
        if Darwin.lstat(path.string, &info) != 0 {
            throw NativeError.errno(errno, syscall: "lstat", path: path.string)
        }
        return WriteServiceStats(info)
    }

    public func stat(_ path: DiskPath) throws -> WriteServiceStats {
        var info = Darwin.stat()
        if statFollowingLinks(path, &info) != 0 {
            throw NativeError.errno(errno, syscall: "stat", path: path.string)
        }
        return WriteServiceStats(info)
    }

    public func realpath(_ path: DiskPath) throws -> DiskPath {
        guard let resolved = Darwin.realpath(path.string, nil) else {
            throw NativeError.errno(errno, syscall: "realpath", path: path.string)
        }
        defer { free(resolved) }
        return DiskPath(String(cString: resolved))
    }

    /// The names in the folder, as the disk holds them, without "." and "..".
    public func readdir(_ path: DiskPath) throws -> [String] {
        guard let directory = opendir(path.string) else {
            throw NativeError.errno(errno, syscall: "scandir", path: path.string)
        }
        defer { closedir(directory) }
        return try Self.names(in: directory, path: path)
    }

    /// The names the open folder `directory` lists from where it is, without "." and ".."; `path` is for the error.
    static func names(in directory: UnsafeMutablePointer<DIR>, path: DiskPath) throws -> [String] {
        // A disk that lists a name otherwise than it answers to it (FAT, exFAT) is asked for each such name.
        let folder = dirfd(directory)
        let respells = browsey_listing_respells_names(folder) != 0
        // The folder's disk, read once for every name it is asked about.
        var folderInfo = Darwin.stat()
        let device = respells && fstat(folder, &folderInfo) == 0 ? folderInfo.st_dev : nil
        var names: [String] = []
        while true {
            errno = 0
            guard let entry = Darwin.readdir(directory) else {
                if errno != 0 {
                    throw NativeError.errno(errno, syscall: "scandir", path: path.string)
                }
                return names
            }
            let name = withUnsafePointer(to: entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: Int(entry.pointee.d_namlen) + 1) {
                    String(cString: $0)
                }
            }
            if name != "." && name != ".." {
                names.append(device.map { heldName(name, in: folder, on: $0) } ?? name)
            }
        }
    }

    /// `name` as the disk `device` of the open folder holds it (`browsey_held_name_on`); `name` itself when it has no
    /// accent or the disk doesn't say.
    private static func heldName(_ name: String, in folder: Int32, on device: dev_t) -> String {
        guard name.utf8.contains(where: { $0 >= 0x80 }) else { return name }
        var held = [UInt8](repeating: 0, count: Int(BROWSEY_HELD_NAME_SIZE))
        let status = held.withUnsafeMutableBytes { bytes in
            browsey_held_name_on(folder, device, name, bytes.baseAddress, bytes.count)
        }
        guard status == 0 else { return name }
        return String(decoding: held.prefix { $0 != 0 }, as: UTF8.self)
    }

    public func readlink(_ path: DiskPath) throws -> String {
        var buffer = [CChar](repeating: 0, count: Int(PATH_MAX) + 1)
        let length = Darwin.readlink(path.string, &buffer, buffer.count - 1)
        if length < 0 {
            throw NativeError.errno(errno, syscall: "readlink", path: path.string)
        }
        return String(decoding: buffer.prefix(length).map { UInt8(bitPattern: $0) }, as: UTF8.self)
    }
}

/// `stat(2)`, which a method named `stat` can't call by its own name.
private func statFollowingLinks(_ path: DiskPath, _ info: UnsafeMutablePointer<stat>) -> Int32 {
    stat(path.string, info)
}
