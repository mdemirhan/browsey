import BrowseyFileSystem
import BrowseyFoundation
import Foundation

/// Moves an item to the Trash and returns the path it has there (nil when the Trash didn't
/// say), with a failure that says why.
/// The Trash gives its reason as a sentence, with the errno it stands for when that can be told (see
/// `NativeFS.trashItem`). A locked item says so. A disk without a Trash (a network share, some USB drives)
/// answers ENOTSUP, or, once the app has trashed something, often no errno at all (NSFileWriteUnknownError):
/// ENOTSUP, or no errno on a disk `diskHasTrash` takes to have none (a network share), is marked on a disk other
/// than the startup disk with the code `.noTrash`, so callers can offer to delete instead. Any other
/// reason (no permission, a read-only or full disk, an item that is gone, a failure the Trash gives no errno for)
/// is the Trash's own sentence, and nothing is offered for permanent deletion; nor is anything on the startup
/// disk ever. Only a disk known to have no Trash is a reason to delete instead: any other failure may be passing,
/// and the offer would lose what the Trash could have kept. A disk that can only be read answers as one without a
/// Trash does (a disk image, a write-protected card): it is told apart first (`isReadOnly`), and says so, with
/// nothing offered: a delete would fail there too.
public struct TrashItem: Sendable {
    public typealias Trash = @Sendable (DiskPath) throws -> DiskPath?

    private let trash: Trash
    private let lstat: @Sendable (DiskPath) throws -> WriteServiceStats
    private let getFlags: (@Sendable (DiskPath) throws -> UInt32)?
    private let homePath: DiskPath
    private let diskHasTrash: (@Sendable (DiskPath) -> Bool)?
    private let isReadOnly: (@Sendable (DiskPath) -> Bool)?

    public init(
        trash: @escaping Trash, lstat: @escaping @Sendable (DiskPath) throws -> WriteServiceStats,
        getFlags: (@Sendable (DiskPath) throws -> UInt32)?, homePath: DiskPath,
        diskHasTrash: (@Sendable (DiskPath) -> Bool)? = nil, isReadOnly: (@Sendable (DiskPath) -> Bool)? = nil
    ) {
        self.isReadOnly = isReadOnly
        self.trash = trash
        self.lstat = lstat
        self.getFlags = getFlags
        self.homePath = homePath
        self.diskHasTrash = diskHasTrash
    }

    /// The app's Trash: `NativeFS.trashItem`, with the disk's flags and the mount table's idea of which disks
    /// have a Trash (`makeDiskHasTrash`).
    public static func live(homePath: DiskPath = .home) -> TrashItem {
        let fileSystem = PosixFileSystem()
        let trash: Trash = { try NativeFS.trashItem($0) }
        let lstat: @Sendable (DiskPath) throws -> WriteServiceStats = { try fileSystem.lstat($0) }
        let getFlags: @Sendable (DiskPath) throws -> UInt32 = { try NativeFS.getFlags($0) }
        let isReadOnly: @Sendable (DiskPath) -> Bool = { Self.isOnReadOnlyDisk($0) }
        return TrashItem(
            trash: trash, lstat: lstat, getFlags: getFlags, homePath: homePath, diskHasTrash: makeDiskHasTrash(),
            isReadOnly: isReadOnly)
    }

    /// Whether the disk holding `path` is mounted to be read only (`statfs`); false when it can't be told. For a
    /// symbolic link, the disk its name is on, which is the one the move to the Trash changes, not the one it leads
    /// to.
    public static func isOnReadOnlyDisk(_ path: DiskPath) -> Bool {
        var info = statfs()
        return NativeFS.statfsOfItem(path, &info) && info.f_flags & UInt32(MNT_RDONLY) != 0
    }

    public func callAsFunction(_ path: DiskPath) throws -> DiskPath? {
        do {
            return try trash(path)
        } catch {
            if isLocked(getFlags, path) {
                throw OperationError(lockedMessage(path))
            }
            let message = errorMessage(error)
            let reason = message.isEmpty ? nil : message
            // Gone only where the look says so: a disk that stopped answering, or no permission, isn't.
            let looked = Result { try lstat(path) }
            let item = try? looked.get()
            let gone: Bool
            if case .failure(let failure) = looked {
                gone = [.errno(ENOENT), .errno(ENOTDIR)].contains(errorCode(failure))
            } else {
                gone = false
            }
            let home = try? lstat(homePath)
            let onStartupDisk = item?.dev != nil && home?.dev != nil && item?.dev == home?.dev
            let code = errorCode(error)
            let mayHaveNoTrash =
                code == .errno(ENOTSUP) || code == .errno(EOPNOTSUPP) || (code == nil && diskHasTrash?(path) == false)
            let name = path.name
            if item != nil, isReadOnly?(path) == true {
                throw OperationError(
                    "“\(name)” couldn’t be moved to the Trash because its disk is read-only.", code: .errno(EROFS),
                    cause: error)
            }
            if onStartupDisk || item == nil || !mayHaveNoTrash {
                // An item gone, or a disk that can only be read, keeps its errno, so an Undo drops the step rather
                // than trying it again; any other failure is the Trash's own sentence, which may pass.
                let kept: ErrorCode? =
                    gone ? .errno(ENOENT) : [.errno(ENOTDIR), .errno(EROFS)].contains(code) ? code : nil
                throw OperationError(reason ?? "“\(name)” couldn’t be moved to the Trash.", code: kept, cause: error)
            }
            throw OperationError(
                "“\(name)” couldn’t be moved to the Trash. This disk may not have a Trash.",
                code: .noTrash, cause: error)
        }
    }
}
