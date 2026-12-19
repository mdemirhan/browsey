import AppKit
import BrowseyFileSystem
import BrowseyFoundation

/// What the person answers when asked which volumes of a disk to eject.
enum EjectWhichVolumesAnswer: Equatable, Sendable {
    case all, one, cancel
}

/// What the person answers when a disk is in use.
enum EjectBusyAnswer: Equatable, Sendable {
    case retry, force, cancel
}

/// Where the questions and the notices of an eject are drawn: the window's alerts (`InWindowEjectPresenter`), or a
/// test's stand-in.
@MainActor
protocol EjectPresenter: AnyObject {
    /// "Do you want to eject “Name” only, or all N volumes on its disk?" with Eject All (the default), Eject and Cancel.
    func askWhichVolumes(name: String, otherNames: [String], answer: @escaping (EjectWhichVolumesAnswer) -> Void)
    /// "The disk “Name” wasn’t ejected because one or more programs may be using it." with Try Again (the default),
    /// Force Eject and Cancel.
    func askBusy(_ notice: EjectNotice, answer: @escaping (EjectBusyAnswer) -> Void)
    /// A modal notice: the eject failed.
    func show(_ notice: EjectNotice)
}

/// Eject, from a disk's button in Locations, its right-click menu or File ▸ Eject. A disk that shares its physical disk
/// with other volumes asks first, as Finder does; a disk in use asks whether to force it. A request for a disk already
/// being ejected is ignored; the disk's Eject button waits meanwhile.
@MainActor
final class EjectCoordinator {
    private let volumes: () -> [Volume]
    private let eject: (EjectRequest) async -> EjectResponse
    weak var presenter: (any EjectPresenter)?
    /// The disks being ejected changed.
    var onChange: () -> Void = {}
    /// An eject request returned: the volume list is read again.
    var didFinish: () -> Void = {}

    /// The disks being ejected, by their paths.
    private(set) var ejectingPaths: Set<DiskPath> = []

    init(
        volumes: @escaping () -> [Volume],
        eject: @escaping (EjectRequest) async -> EjectResponse = { await EjectOutcome.ejectVolume($0) }
    ) {
        self.volumes = volumes
        self.eject = eject
    }

    /// Ejects the disk at `path`: at once, or after the question when other volumes share its physical disk. Nothing
    /// for a path that is not a listed volume or cannot be ejected.
    func requestEject(path: DiskPath) {
        guard let plan = EjectPlanning.planEject(volumes(), path: path) else { return }
        switch plan {
        case .eject(let path):
            Task { await run(path: path, wholeDisk: true, force: false) }
        case .askWhichVolumes(let path, let name, let otherNames):
            presenter?.askWhichVolumes(name: name, otherNames: otherNames) { [weak self] answer in
                self?.answerWhichVolumes(path: path, answer)
            }
        }
    }

    /// Eject All, Eject (this volume only) or Cancel.
    func answerWhichVolumes(path: DiskPath, _ answer: EjectWhichVolumesAnswer) {
        guard answer != .cancel else { return }
        Task { await run(path: path, wholeDisk: answer == .all, force: false) }
    }

    /// Force Eject, Try Again or Cancel. Both go on from the volume in use: volumes of the same disk unmounted before it
    /// was refused are gone already. `disk`: the whole disk, when it was the one in use (`EjectRequest.disk`).
    func answerBusy(busyPath: DiskPath, wholeDisk: Bool, disk: PhysicalDisk? = nil, _ answer: EjectBusyAnswer) {
        guard answer != .cancel else { return }
        Task { await run(path: busyPath, wholeDisk: wholeDisk, force: answer == .force, disk: disk) }
    }

    /// Runs one eject and reports how it went. Awaiting it is for tests.
    func run(path: DiskPath, wholeDisk: Bool, force: Bool, disk: PhysicalDisk? = nil) async {
        guard ejectingPaths.insert(path).inserted else { return }
        onChange()
        let response = await eject(EjectRequest(path: path, wholeDisk: wholeDisk, force: force, disk: disk))
        ejectingPaths.remove(path)
        onChange()
        switch response.status {
        case .ejected:
            break
        case .busy:
            // The disk itself, refused once its volumes were unmounted, answers by its device (/dev/disk4): asked of
            // by the volume asked for, which Try Again goes on from, with the disk to eject. Its device is no volume:
            // an eject of it would find none there, and count that as done.
            let failed = response.failedPath ?? path
            let byDevice = failed.parent == "/dev"
            let busyDisk = byDevice ? response.disk ?? disk : nil
            let busyPath = byDevice ? path : failed
            presenter?.askBusy(EjectPlanning.describeEjectBusy(volumes(), busyPath: busyPath)) { [weak self] answer in
                self?.answerBusy(busyPath: busyPath, wholeDisk: wholeDisk, disk: busyDisk, answer)
            }
        case .failed:
            presenter?.show(
                EjectPlanning.describeEjectFailure(
                    volumes(), path: path, failedPath: response.failedPath, errnum: response.errnum,
                    reason: response.reason
                ))
        }
        didFinish()
    }
}
