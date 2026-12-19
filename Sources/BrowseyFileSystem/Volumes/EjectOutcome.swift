import BrowseyFoundation
import Foundation

public struct EjectRequest: Sendable, Equatable {
    public var path: DiskPath
    public var wholeDisk: Bool
    public var force: Bool
    /// The whole disk the volume at `path` was on, for a Try Again after that disk itself was busy: its volumes are
    /// unmounted already, and it is ejected by its name while that name is still this disk's (`EjectSteps`). Nil for
    /// any other eject.
    public var disk: PhysicalDisk?

    public init(path: DiskPath, wholeDisk: Bool, force: Bool, disk: PhysicalDisk? = nil) {
        self.path = path
        self.wholeDisk = wholeDisk
        self.force = force
        self.disk = disk
    }
}

/// How an eject went: `busy` names the volume in use (with `wholeDisk`, it may be another on the same disk);
/// `failed` carries the errno and Disk Arbitration's own sentence when there was one.
public struct EjectResponse: Sendable, Equatable {
    public enum Status: String, Sendable, Equatable {
        case ejected, busy, failed
    }

    public var status: Status
    public var failedPath: DiskPath?
    public var errnum: Int32?
    public var reason: String?
    /// The whole disk, when the disk itself refused (`EjectError.disk`).
    public var disk: PhysicalDisk?

    public init(
        status: Status, failedPath: DiskPath? = nil, errnum: Int32? = nil, reason: String? = nil,
        disk: PhysicalDisk? = nil
    ) {
        self.status = status
        self.failedPath = failedPath
        self.errnum = errnum
        self.reason = reason
        self.disk = disk
    }
}

public enum EjectOutcome {
    /// Ejects a disk with `eject` and says how it went. A volume already gone counts as ejected: it may have
    /// been ejected elsewhere while the button was pressed.
    public static func ejectVolume(
        _ request: EjectRequest,
        using eject: (DiskPath, _ force: Bool, _ wholeDisk: Bool, _ disk: PhysicalDisk?) async throws -> Void = {
            try await VolumeEjector.eject(path: $0, force: $1, wholeDisk: $2, disk: $3)
        }
    ) async -> EjectResponse {
        do {
            try await eject(request.path, request.force, request.wholeDisk, request.disk)
        } catch {
            let failure = error as? EjectError
            let errnum = failure?.errnum
            let failedPath = failure?.path ?? request.path
            // The request's own volume gone counts as ejected. Both are the mount table's spelling (`planEject`).
            if errnum == ENOENT, failedPath == request.path {
                return EjectResponse(status: .ejected)
            }
            let reason = failure?.reason.flatMap { $0.isEmpty ? nil : $0 }
            return EjectResponse(
                status: errnum == EBUSY ? .busy : .failed, failedPath: failedPath, errnum: errnum, reason: reason,
                disk: failure?.disk)
        }
        return EjectResponse(status: .ejected)
    }
}
