import BrowseyFoundation
import Darwin
import DiskArbitration
import Dispatch
import Foundation

/// Eject, as Finder's sidebar button and File > Eject do it.
///
/// With `wholeDisk`, every volume mounted from the same physical disk is unmounted, then the disk itself is
/// ejected: a disk image is detached, a drive spun down and let go. Without it only the volume at `path` is
/// unmounted and its disk stays attached. A network share, or another mount not on a device, is unmounted
/// either way.
///
/// Unmounting goes through Disk Arbitration, which asks the apps that registered to hear of it (they may
/// refuse) and refuses itself while a file on the volume is open. `force` unmounts anyway, as Finder's Force
/// Eject does. Throws `EjectError`. Runs on a background queue: an unmount waits for the file system to
/// finish writing, and a network share that stopped answering can take long.
public enum VolumeEjector {
    /// Long enough for a slow disk to finish writing; a network share that stopped answering fails rather
    /// than holding a thread forever.
    public static let defaultTimeoutSeconds = 120

    /// `disk`: the whole disk the volume was on, ejected by its name when the volume is unmounted already (a Try
    /// Again after the disk itself was busy, `EjectRequest.disk`).
    public static func eject(
        path: DiskPath, force: Bool = false, wholeDisk: Bool = false, disk: PhysicalDisk? = nil,
        timeoutSeconds: Int = defaultTimeoutSeconds
    ) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let job = EjectJob(
                    path: path, force: force, wholeDisk: wholeDisk, disk: disk, timeout: timeoutSeconds)
                do {
                    try job.run()
                    continuation.resume()
                } catch {
                    continuation.resume(throwing: error)
                }
            }
        }
    }

    /// The errno a Disk Arbitration status stands for. A refusal for an open file comes as
    /// unix_err(EBUSY), the system's errno wrapped.
    static func errno(ofStatus status: Int32) -> Int32 {
        if (status & ~0x3fff) == 0xc000 {
            return status & 0x3fff
        }
        switch UInt32(bitPattern: status) {
        case bits(kDAReturnBusy), bits(kDAReturnExclusiveAccess): return EBUSY
        case bits(kDAReturnNotFound): return ENOENT
        case bits(kDAReturnNotPermitted): return EPERM
        case bits(kDAReturnNotPrivileged): return EACCES
        case bits(kDAReturnNotReady): return EAGAIN
        case bits(kDAReturnUnsupported): return ENOTSUP
        default: return EIO
        }
    }

    private static func bits<T: BinaryInteger>(_ value: T) -> UInt32 { UInt32(truncatingIfNeeded: value) }
}

/// What Disk Arbitration's callback reports. The callback holds one reference of its own, so a result that
/// comes after the wait gave up lands in memory that is still there.
private final class DAResult: @unchecked Sendable {
    let done = DispatchSemaphore(value: 0)
    var status: Int32 = 0
    var reason: String?
}

private let daCallback: @convention(c) (DADisk, DADissenter?, UnsafeMutableRawPointer?) -> Void = {
    _, dissenter, context in
    guard let context else { return }
    let result = Unmanaged<DAResult>.fromOpaque(context).takeRetainedValue()
    if let dissenter {
        result.status = Int32(truncatingIfNeeded: DADissenterGetStatus(dissenter))
        result.reason = DADissenterGetStatusString(dissenter) as String?
    } else {
        result.status = 0
    }
    result.done.signal()
}

private final class EjectJob {
    let path: DiskPath
    let force: Bool
    let wholeDisk: Bool
    let disk: PhysicalDisk?
    let timeout: Int

    init(path: DiskPath, force: Bool, wholeDisk: Bool, disk: PhysicalDisk?, timeout: Int) {
        self.path = path
        self.force = force
        self.wholeDisk = wholeDisk
        self.disk = disk
        self.timeout = timeout
    }

    func run() throws {
        guard let session = DASessionCreate(kCFAllocatorDefault) else {
            throw EjectError(errnum: EIO, path: path)
        }
        let queue = DispatchQueue(label: "browsey.eject")
        DASessionSetDispatchQueue(session, queue)
        defer { DASessionSetDispatchQueue(session, nil) }
        try eject(session)
    }

    private func eject(_ session: DASession) throws {
        // A Try Again carrying its disk goes by the disk, never by what is mounted at the path now: not looked at.
        var mount = statfs()
        let mounted = wholeDisk && disk != nil ? nil : statfs(path.string, &mount) == 0 ? MountRecord(mount) : nil
        let lookup = PhysicalDisk.lookup(bsdName:)
        let plan = EjectSteps.of(
            path: path, wholeDisk: wholeDisk, disk: disk, mounted: mounted, mounts: VolumeListing.mounts(),
            lookup: lookup, mountedOn: { VolumeListing.deviceDisk(of: $0, lookup) })
        switch plan {
        case .gone:
            throw EjectError(errnum: ENOENT, path: path)
        case .cantVerify:
            throw EjectError(errnum: EIO, path: path)
        case .unmount(let volume):
            try unmountVolume(session, volume)
        case .unmountAndEject(let volumes, let device):
            for volume in volumes { try unmountVolume(session, volume) }
            try ejectDisk(session, device)
        }
    }

    /// Waits for a request's callback, at most `timeout` seconds.
    private func wait(for result: DAResult, path: DiskPath) throws {
        if result.done.wait(timeout: .now() + .seconds(timeout)) == .timedOut {
            throw EjectError(errnum: ETIMEDOUT, path: path)
        }
        if result.status != 0 {
            throw EjectError(
                errnum: VolumeEjector.errno(ofStatus: result.status), path: path,
                reason: result.reason)
        }
    }

    private func unmountVolume(_ session: DASession, _ path: DiskPath) throws {
        let url = path.url(isDirectory: true)
        guard let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL) else {
            // A mount Disk Arbitration doesn't know of.
            if unmount(path.string, force ? MNT_FORCE : 0) != 0 {
                throw EjectError(errnum: errno, path: path)
            }
            return
        }
        let result = DAResult()
        let context = Unmanaged.passRetained(result).toOpaque()
        DADiskUnmount(
            disk, DADiskUnmountOptions(force ? kDADiskUnmountOptionForce : kDADiskUnmountOptionDefault),
            daCallback, context)
        try wait(for: result, path: path)
    }

    private func ejectDisk(_ session: DASession, _ disk: PhysicalDisk) throws {
        let bsdName = disk.whole
        // Gone with its volumes (a disk image can detach on its own).
        guard let made = DADiskCreateFromBSDName(kCFAllocatorDefault, session, bsdName) else { return }
        let result = DAResult()
        let context = Unmanaged.passRetained(result).toOpaque()
        DADiskEject(made, DADiskEjectOptions(kDADiskEjectOptionDefault), daCallback, context)
        do {
            try wait(for: result, path: DiskPath("/dev/\(bsdName)"))
        } catch var error as EjectError {
            if EjectSteps.diskIsLetGo(error.errnum) { return }
            error.disk = disk
            throw error
        }
    }
}

/// What an eject does, decided from what is mounted when it begins.
enum EjectSteps: Equatable {
    /// Nothing to eject: the volume isn't mounted at the path asked (ejected elsewhere meanwhile), or, for a Try Again
    /// after the disk itself refused (`EjectRequest.disk`), that disk is gone or its name is another disk's now. The
    /// eject counts as done.
    case gone
    /// A Try Again whose disk can't be told for the one that refused: its registry entry wasn't read then, or isn't
    /// now. Nothing is ejected by a name that may be another disk's, and the eject fails, said as any failure.
    case cantVerify
    /// The volume at the path, alone; its disk stays attached.
    case unmount(DiskPath)
    /// The volumes of the disk, the one asked first so that a refusal names it when it is the one in use, then the
    /// disk itself.
    case unmountAndEject(volumes: [DiskPath], disk: PhysicalDisk)

    /// `mounted`: what the mount table has at `path`, nil where nothing is. `mountedOn`: the whole disk a mount's
    /// device is on, as the registry has it now.
    static func of(
        path: DiskPath, wholeDisk: Bool, disk: PhysicalDisk?, mounted: MountRecord?, mounts: [MountRecord],
        lookup: (String) -> PhysicalDisk?, mountedOn: (MountRecord) -> PhysicalDisk?
    ) -> EjectSteps {
        // A Try Again after the disk itself refused: that very disk, known by its registry entry, never whatever is
        // mounted at the volume's path now (another card named NO NAME or UNTITLED). Its volumes mounted again since
        // are unmounted first.
        if wholeDisk, let disk {
            guard let now = lookup(disk.whole) else { return .gone }
            guard let id = disk.registryID, id != 0, let nowID = now.registryID, nowID != 0 else { return .cantVerify }
            guard nowID == id else { return .gone }
            let volumes = mounts.filter {
                guard let on = mountedOn($0) else { return false }
                return on.whole == disk.whole && on.registryID == id
            }.map(\.path)
            return .unmountAndEject(volumes: firstly(path, volumes), disk: disk)
        }
        // The volume still mounted there: the request names it as the mount table does (`EjectPlanning.planEject`).
        guard let mounted, mounted.path == path else { return .gone }
        guard wholeDisk, let device = mountedOn(mounted) else { return .unmount(path) }
        let volumes = mounts.filter { mountedOn($0)?.whole == device.whole }.map(\.path)
        return .unmountAndEject(volumes: firstly(path, volumes + [path]), disk: device)
    }

    /// `volumes` with `path` first where it is among them, each once.
    private static func firstly(_ path: DiskPath, _ volumes: [DiskPath]) -> [DiskPath] {
        let rest = volumes.filter { $0 != path }
        var seen = Set<DiskPath>()
        let unique = rest.filter { seen.insert($0).inserted }
        return volumes.contains(path) ? [path] + unique : unique
    }

    /// Whether the disk's own eject failing with `errnum` lets it go all the same: a drive that can't be ejected
    /// (ENOTSUP), let go of once its volumes are unmounted, as Finder leaves it, and a disk detached already (ENOENT).
    static func diskIsLetGo(_ errnum: Int32) -> Bool { errnum == ENOTSUP || errnum == ENOENT }
}
