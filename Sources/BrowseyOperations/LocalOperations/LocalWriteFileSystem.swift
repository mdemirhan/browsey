import BrowseyFileSystem
import BrowseyFoundation
import CBrowsey
import Darwin
import Foundation

/// What rename, New Folder, Paste as File, Trash and Delete Immediately ask of the disk, on top of what a paste does.
public protocol LocalWriteFileSystem: WriteServiceFileSystem {
    /// rename(2), which replaces an item at `to`. Only a rename that changes nothing but the case of a name (or how
    /// an accented letter is encoded) on a disk that ignores that goes through it: there the new name already
    /// "exists", because it is the item itself. Every other rename is `renameExclusive`.
    func rename(_ from: DiskPath, _ to: DiskPath) throws
    /// An item as a folder's measurement counts it, read just before a delete removes it, so the
    /// measured folders that held it can have it taken off their sizes. When it can't be read, they are measured
    /// again.
    func itemSize(_ path: DiskPath) throws -> ItemSize
    /// Makes a file at `path` holding `contents`, never over an item there. A file it couldn't fill is removed.
    func writeNewFile(_ path: DiskPath, _ contents: Data) throws
    /// The archive at `path` open to be read from its start, for Extract to take apart; the caller closes it. What
    /// isn't a file (a pipe or a device named as an archive) is refused at once, never waited on.
    func openArchive(_ path: DiskPath) throws -> Int32
}

extension NativeWriteFileSystem: LocalWriteFileSystem {
    public func rename(_ from: DiskPath, _ to: DiskPath) throws {
        if Darwin.rename(from.string, to.string) != 0 {
            throw NativeError.errno(errno, syscall: "rename", path: from.string, dest: to.string)
        }
    }

    public func itemSize(_ path: DiskPath) throws -> ItemSize { try NativeItemSize.of(path) }

    public func openArchive(_ path: DiskPath) throws -> Int32 { try NativeArchive.open(path) }

    public func writeNewFile(_ item: DiskPath, _ contents: Data) throws {
        let path = item.string
        let descriptor = Darwin.open(path, O_WRONLY | O_CREAT | O_EXCL | O_CLOEXEC, 0o666)
        if descriptor < 0 {
            throw NativeError.errno(errno, syscall: "open", path: path)
        }
        var failure: Int32 = 0
        contents.withUnsafeBytes { bytes in
            guard let start = bytes.baseAddress else { return }
            var written = 0
            while written < bytes.count {
                let count = Darwin.write(descriptor, start + written, bytes.count - written)
                if count < 0 {
                    if errno == EINTR { continue }
                    failure = errno
                    return
                }
                written += count
            }
        }
        // A full disk may only be told when the file is closed.
        if Darwin.close(descriptor) != 0, failure == 0 { failure = errno }
        if failure != 0 {
            Darwin.unlink(path)
            throw NativeError.errno(failure, syscall: "write", path: path)
        }
    }
}

/// Called where it is asked (the local operations ask it off the main thread).
public enum NativeItemSize {
    public static func of(_ path: DiskPath) throws -> ItemSize {
        var item = browsey_item_size()
        let errnum = browsey_item_size_of(path.string, &item)
        if errnum != 0 {
            throw NativeError.errno(errnum, syscall: "item size", path: path.string)
        }
        let kind: ItemSize.Kind =
            switch item.kind {
            case BROWSEY_ITEM_FILE: .file
            case BROWSEY_ITEM_FOLDER: .folder
            default: .other
            }
        return ItemSize(kind: kind, sizeBytes: item.size_bytes, diskBytes: item.disk_bytes, dev: item.dev)
    }
}
