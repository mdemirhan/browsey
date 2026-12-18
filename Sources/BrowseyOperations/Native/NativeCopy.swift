import BrowseyFoundation
import CBrowsey
import Darwin
import Foundation

/// The native calls of the write engine. Each blocks the thread it is called on, which is never the main
/// thread: network volumes can be slow to answer.
public enum NativeFS {}

/// The stop flag of one copy and the bytes it has copied so far. Shared between the copy's thread and those that
/// stop it or read its progress.
public final class CopyControl: @unchecked Sendable {
    // Atomic fields in C, set and read from any thread.
    private let pointer: OpaquePointer

    public init() {
        guard let pointer = browsey_copy_control_create() else { fatalError("out of memory for a copy's stop flag") }
        self.pointer = pointer
    }

    deinit { browsey_copy_control_free(pointer) }

    /// Stops the copy: it quits at its next chunk of data, or doesn't start.
    public func stop() { browsey_copy_control_stop(pointer) }

    public var isStopped: Bool { browsey_copy_control_is_stopped(pointer) != 0 }

    /// The bytes of the file's data copied so far.
    public var copiedBytes: Int64 {
        get { browsey_copy_control_copied(pointer) }
        set { browsey_copy_control_set_copied(pointer, newValue) }
    }

    /// What copyfile reported to the copy: each step that failed, then what it returned. Read once the copy returned.
    /// Debug builds only, for the tests; empty in a release build.
    public var trace: String { String(cString: browsey_copy_control_trace(pointer)) }

    /// For a test, in a debug build: the copy is stopped as copyfile begins, past the check that keeps a stopped copy
    /// from starting, as a Stop pressed in that moment lands.
    func stopAsCopyBegins() { browsey_copy_control_stop_as_copy_begins(pointer) }

    fileprivate var raw: OpaquePointer { pointer }
}

extension NativeFS {
    /// copyfile(3) with `COPYFILE_ALL | CLONE | NOFOLLOW_SRC | EXCL | DATA_SPARSE`. With a `control` it can be
    /// stopped part way (ECANCELED) and counts its bytes; a stop set before it begins keeps it from starting. Errors
    /// name the syscall `copyfile`, the source and the destination.
    public static func copyFile(_ source: DiskPath, _ destination: DiskPath, control: CopyControl? = nil) throws {
        let errnum = withExtendedLifetime(control) { browsey_copyfile(source.string, destination.string, control?.raw) }
        if errnum != 0 {
            throw NativeError.errno(errnum, syscall: "copyfile", path: source, dest: destination)
        }
    }

    /// Copies a folder's own metadata (mode, flags, dates, extended attributes such as tags and the custom-icon flag,
    /// ACLs) onto an existing folder, without its items.
    public static func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws {
        let errnum = browsey_copy_metadata(source.string, destination.string)
        if errnum != 0 {
            throw NativeError.errno(errnum, syscall: "copyfile", path: source, dest: destination)
        }
    }

    /// `copyMetadata` for the folder of an app copied on its own: a source in quarantine gives the copy that
    /// quarantine, marked to run where it is put instead of being translocated (COPYFILE_RUN_IN_PLACE).
    public static func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        let errnum = browsey_copy_metadata_run_in_place(source.string, destination.string)
        if errnum != 0 {
            throw NativeError.errno(errnum, syscall: "copyfile", path: source, dest: destination)
        }
    }

    /// `chmod(path, mode)`, with only the permission bits of `mode`.
    public static func chmod(_ path: DiskPath, _ mode: UInt32) throws {
        if Darwin.chmod(path.string, mode_t(mode & 0o7777)) != 0 {
            throw NativeError.errno(Darwin.errno, syscall: "chmod", path: path)
        }
    }

    /// `utimes(path, atime, mtime)`, times in milliseconds (a symlink is followed).
    public static func utimes(_ path: DiskPath, atimeMs: Double, mtimeMs: Double) throws {
        var times = [timespec(milliseconds: atimeMs), timespec(milliseconds: mtimeMs)]
        if utimensat(AT_FDCWD, path.string, &times, 0) != 0 {
            throw NativeError.errno(Darwin.errno, syscall: "utime", path: path)
        }
    }
}

extension timespec {
    /// The time `milliseconds` after 1970, its fraction of a second never negative (a time before 1970 rounds down).
    fileprivate init(milliseconds: Double) {
        let seconds = milliseconds / 1000
        var whole = seconds.rounded(.towardZero)
        var fraction = seconds - whole
        if fraction < 0 {
            whole -= 1
            fraction += 1
        }
        self.init(tv_sec: Int(whole), tv_nsec: Int(fraction * 1e9))
    }
}

/// The metadata a folder copy carries over once its items are in (a read-only or locked folder can't be
/// written into afterwards).
public enum FolderMetadata {
    /// Gives the folder `mode`, unless the disk can't keep it (ENOTSUP).
    static func preserveMode(_ path: DiskPath, _ mode: UInt32?, _ chmod: (DiskPath, UInt32) throws -> Void) throws {
        guard let mode else { return }
        do {
            try chmod(path, mode)
        } catch  where isUnsupported(error) {}
    }

    /// Gives the folder `mtimeMs` as its access and modification dates, unless the disk can't keep them (ENOTSUP).
    static func preserveTimestamps(
        _ path: DiskPath, _ mtimeMs: Double?, _ utimes: (DiskPath, Double, Double) throws -> Void
    ) throws {
        guard let mtimeMs else { return }
        do {
            try utimes(path, mtimeMs, mtimeMs)
        } catch  where isUnsupported(error) {}
    }

    private static func isUnsupported(_ error: any Error) -> Bool {
        let code = errorCode(error)
        return code == .errno(ENOTSUP) || code == .errno(EOPNOTSUPP)
    }
}
