// The calls that write what is waiting out to a disk, and to its drive
import Darwin

/// The system calls that write out what is waiting for a disk (the write service's `flushToDisk`, the write journal,
/// the app's state), replaceable to fail any of them on any disk. Each gives 0, or the errno it failed with.
public struct FlushCalls: Sendable {
    public init() {}

    /// Everything waiting for the disk `path` is on, the drive's own cache too. `sync_volume_np` returns its error
    /// and leaves `errno` as it was.
    public var syncVolume: @Sendable (String) -> Int32 = { sync_volume_np($0, SYNC_VOLUME_FULLSYNC | SYNC_VOLUME_WAIT) }
    public var syncAll: @Sendable () -> Void = { sync() }
    public var fullSync: @Sendable (Int32) -> Int32 = { fcntl($0, F_FULLFSYNC) == 0 ? 0 : errno }
    public var fsync: @Sendable (Int32) -> Int32 = { Darwin.fsync($0) == 0 ? 0 : errno }

    /// What a disk answers that has no such call. The system flushes a whole disk by asking the disk's own code for
    /// `F_FULLFSYNC`, and code that doesn't know it says ENOTSUP (SMB shares, `/dev`) or ENOTTY; EINVAL is what
    /// `fsync` says of an item that has nothing to flush.
    public static let noSuchCall: Set<Int32> = [ENOTSUP, EINVAL, ENOTTY]

    /// What the full sync of one item answers where there is none to make: a disk with no such call, or a device
    /// (`/dev/null` says ENODEV), which has nothing of its own to write out. APFS, HFS+, exFAT and FAT32 answer 0 for
    /// a file, an empty file and a folder alike, and for a pipe where they have them, so no other answer is that of a
    /// disk that did what it was asked.
    public static let noFullSync: Set<Int32> = noSuchCall.union([ENODEV])
}

extension FlushCalls {
    /// The file or folder open as `descriptor` written out by `F_FULLFSYNC`, which asks the drive to write out its own
    /// cache (`fsync` alone leaves it there); `fsync` only where the disk has no such call, as the write service's
    /// `flushToDisk` does. A full sync that failed otherwise (a drive that failed to write out its cache) isn't made
    /// good by the lesser one: what is written is written out by one or the other, or not at all. Whether it
    /// succeeded; `errno` says why not.
    public static func toDrive(_ descriptor: Int32, calls: FlushCalls = FlushCalls()) -> Bool {
        let fullSync = calls.fullSync(descriptor)
        if fullSync == 0 { return true }
        guard FlushCalls.noFullSync.contains(fullSync) else {
            errno = fullSync
            return false
        }
        let plain = calls.fsync(descriptor)
        errno = plain
        return plain == 0
    }
}
