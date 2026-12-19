import BrowseyFoundation
import Darwin
import Foundation

/// An eject that failed: the errno, the volume (or disk, "/dev/disk4") that failed, which with `wholeDisk`
/// may be another volume of the disk, and Disk Arbitration's own sentence when it gave one.
public struct EjectError: Error, Equatable, Sendable {
    public var errnum: Int32
    public var path: DiskPath
    public var reason: String?
    /// The whole disk, when it was the disk itself that refused once its volumes were unmounted: a Try Again ejects it
    /// (`EjectRequest.disk`).
    public var disk: PhysicalDisk?

    public init(errnum: Int32, path: DiskPath, reason: String? = nil, disk: PhysicalDisk? = nil) {
        self.errnum = errnum
        self.path = path
        self.reason = reason
        self.disk = disk
    }
}
