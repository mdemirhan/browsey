import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyFileSystem

/// Records what the eject was asked.
private final class Calls: @unchecked Sendable {
    var all: [(path: DiskPath, force: Bool, wholeDisk: Bool)] = []
}

@Suite struct EjectOutcomeTests {
    let request = EjectRequest(path: "/Volumes/Backup", wholeDisk: true, force: false)

    @Test func passesTheChoicesOnAndSaysTheDiskIsEjected() async {
        let calls = Calls()
        let response = await EjectOutcome.ejectVolume(request) { path, force, wholeDisk, _ in
            calls.all.append((path, force, wholeDisk))
        }
        #expect(response == EjectResponse(status: .ejected, failedPath: nil, errnum: nil, reason: nil))
        #expect(calls.all.count == 1)
        #expect(calls.all.first?.path == "/Volumes/Backup")
        #expect(calls.all.first?.force == false)
        #expect(calls.all.first?.wholeDisk == true)
    }

    // A Try Again after the disk itself was busy carries the disk on to the eject.
    @Test func passesTheDiskOfATryAgainOn() async {
        let disks = Calls()
        let disk4 = PhysicalDisk(whole: "disk4", ejectable: true, registryID: 4242)
        let retry = EjectRequest(path: "/Volumes/Backup", wholeDisk: true, force: false, disk: disk4)
        let response = await EjectOutcome.ejectVolume(retry) { path, force, wholeDisk, disk in
            disks.all.append((path, force, wholeDisk))
            #expect(disk == disk4)
        }
        #expect(response.status == .ejected)
        #expect(disks.all.count == 1)
    }

    // The disk itself refusing carries the disk on to the answer, for its Try Again.
    @Test func aBusyDiskIsCarriedOnToTheAnswer() async {
        let disk4 = PhysicalDisk(whole: "disk4", ejectable: true, registryID: 4242)
        let response = await EjectOutcome.ejectVolume(request) { _, _, _, _ in
            throw EjectError(errnum: EBUSY, path: "/dev/disk4", disk: disk4)
        }
        #expect(response == EjectResponse(status: .busy, failedPath: "/dev/disk4", errnum: EBUSY, disk: disk4))
    }

    private static let disk4 = PhysicalDisk(whole: "disk4", ejectable: true, registryID: 4242)
    private static let card = PhysicalDisk(whole: "disk6", ejectable: true, registryID: 6060)

    /// Where each mount's device is: disk4's partitions are disk4, disk6's another card.
    private static func onDisk(_ mount: MountRecord) -> PhysicalDisk? {
        mount.source.hasPrefix("/dev/disk4") ? disk4 : mount.source.hasPrefix("/dev/disk6") ? card : nil
    }

    private static func mount(_ path: DiskPath, _ device: String) -> MountRecord {
        MountRecord(path: path, source: "/dev/\(device)", fileSystem: "msdos", flags: 0)
    }

    private static func retry(
        mounted: MountRecord?, mounts: [MountRecord], now: PhysicalDisk?, disk: PhysicalDisk = disk4
    ) -> EjectSteps {
        EjectSteps.of(
            path: "/Volumes/NO NAME", wholeDisk: true, disk: disk, mounted: mounted, mounts: mounts,
            lookup: { _ in now }, mountedOn: onDisk)
    }

    // A Try Again ejects the disk only while its name is still that disk's: one detached since, or another disk
    // given its name since, is none to eject, and the eject counts as done; one whose registry entry can't be read,
    // then or now, can't be told for it, and the eject fails.
    // Volumes of it mounted again since are unmounted first, the one asked first; another disk's are left.
    @Test func aTryAgainEjectsTheDiskOnlyWhileItsNameIsStillThatDisks() {
        let again = Self.mount("/Volumes/NO NAME", "disk4s1")
        let other = Self.mount("/Volumes/Other", "disk6s1")
        let elsewhere = Self.mount("/Volumes/Second", "disk4s2")
        #expect(
            Self.retry(mounted: again, mounts: [elsewhere, other, again], now: Self.disk4)
                == .unmountAndEject(volumes: ["/Volumes/NO NAME", "/Volumes/Second"], disk: Self.disk4))
        #expect(
            Self.retry(mounted: nil, mounts: [other], now: Self.disk4)
                == .unmountAndEject(volumes: [], disk: Self.disk4))
        #expect(Self.retry(mounted: nil, mounts: [], now: nil) == .gone)
        let renamed = PhysicalDisk(whole: "disk4", ejectable: true, registryID: 9999)
        #expect(Self.retry(mounted: nil, mounts: [], now: renamed) == .gone)
        // A disk that can't be told for the one that refused: nothing ejected, and no eject said done either.
        let unread = PhysicalDisk(whole: "disk4", ejectable: true)
        #expect(Self.retry(mounted: nil, mounts: [], now: unread, disk: unread) == .cantVerify)
        #expect(Self.retry(mounted: nil, mounts: [], now: unread) == .cantVerify)
        #expect(Self.retry(mounted: nil, mounts: [], now: Self.disk4, disk: unread) == .cantVerify)
        let invalid = PhysicalDisk(whole: "disk4", ejectable: true, registryID: 0)
        #expect(Self.retry(mounted: nil, mounts: [], now: invalid, disk: invalid) == .cantVerify)
        #expect(Self.retry(mounted: nil, mounts: [], now: nil, disk: unread) == .gone)
    }

    // Another card mounted at the very path since (both named NO NAME): a Try Again never unmounts or ejects it, gone
    // or not the disk it was for.
    @Test func aTryAgainLeavesAnotherDiskMountedAtTheVolumesPath() {
        let card = Self.mount("/Volumes/NO NAME", "disk6s1")
        #expect(Self.retry(mounted: card, mounts: [card], now: nil) == .gone)
        #expect(
            Self.retry(mounted: card, mounts: [card], now: Self.disk4)
                == .unmountAndEject(volumes: [], disk: Self.disk4))
    }

    // A first eject goes by what is mounted at the path: its disk's volumes, it first, then the disk; the volume
    // alone without the whole disk; nothing where nothing is mounted there.
    @Test func aFirstEjectGoesByWhatIsMountedAtThePath() {
        let usb = Self.mount("/Volumes/NO NAME", "disk4s1")
        let second = Self.mount("/Volumes/Second", "disk4s2")
        func plan(_ whole: Bool, _ mounted: MountRecord?) -> EjectSteps {
            EjectSteps.of(
                path: "/Volumes/NO NAME", wholeDisk: whole, disk: nil, mounted: mounted, mounts: [second, usb],
                lookup: { _ in nil }, mountedOn: Self.onDisk)
        }
        #expect(
            plan(true, usb) == .unmountAndEject(volumes: ["/Volumes/NO NAME", "/Volumes/Second"], disk: Self.disk4))
        #expect(plan(false, usb) == .unmount("/Volumes/NO NAME"))
        #expect(plan(true, nil) == .gone)
        #expect(plan(true, Self.mount("/Volumes/Other", "disk6s1")) == .gone)
    }

    // The disk's own eject refused as unsupported (a drive let go once its volumes are unmounted) or as not found
    // (detached already) lets it go; anything else is said.
    @Test func aDiskDetachedAlreadyIsLetGo() {
        #expect(EjectSteps.diskIsLetGo(ENOENT))
        #expect(EjectSteps.diskIsLetGo(ENOTSUP))
        #expect(!EjectSteps.diskIsLetGo(EBUSY))
        #expect(!EjectSteps.diskIsLetGo(EIO))
    }

    @Test func namesTheVolumeInUseWhichMayBeAnotherOnTheSameDisk() async {
        let response = await EjectOutcome.ejectVolume(request) { _, _, _, _ in
            throw EjectError(errnum: EBUSY, path: "/Volumes/Backup 2")
        }
        #expect(
            response
                == EjectResponse(status: .busy, failedPath: "/Volumes/Backup 2", errnum: EBUSY, reason: nil))
    }

    @Test func countsAVolumeAlreadyGoneAsEjected() async {
        let response = await EjectOutcome.ejectVolume(request) { _, _, _, _ in
            throw EjectError(errnum: ENOENT, path: "/Volumes/Backup")
        }
        #expect(response.status == .ejected)
    }

    @Test func aVolumeOfTheDiskGoneIsAFailureNotAnEject() async {
        let response = await EjectOutcome.ejectVolume(request) { _, _, _, _ in
            throw EjectError(errnum: ENOENT, path: "/Volumes/Backup 2")
        }
        #expect(response.status == .failed)
    }

    /// The volume gone is matched by its bytes: both sides are the mount table's spelling (`planEject`), so another
    /// spelling of the name is another volume, and its being gone is no eject of this one.
    @Test func aVolumeGoneUnderAnotherSpellingIsNotThisOne() async {
        let composed = EjectRequest(path: "/Volumes/Caf\u{E9}", wholeDisk: false, force: false)
        let same = await EjectOutcome.ejectVolume(composed) { _, _, _, _ in
            throw EjectError(errnum: ENOENT, path: "/Volumes/Caf\u{E9}")
        }
        #expect(same.status == .ejected)
        let other = await EjectOutcome.ejectVolume(composed) { _, _, _, _ in
            throw EjectError(errnum: ENOENT, path: "/Volumes/Cafe\u{301}")
        }
        #expect(other.status == .failed)
        #expect(other.failedPath.map { Array($0.string.utf8) } == Array("/Volumes/Cafe\u{301}".utf8))
    }

    @Test func givesAnyOtherFailureWithDiskArbitrationsSentence() async {
        let response = await EjectOutcome.ejectVolume(request) { _, _, _, _ in
            throw EjectError(errnum: EPERM, path: "/dev/disk4", reason: "Not permitted by a claim.")
        }
        #expect(
            response
                == EjectResponse(
                    status: .failed, failedPath: "/dev/disk4", errnum: EPERM, reason: "Not permitted by a claim."))
    }

    @Test func statusesMapToErrnos() {
        // unix_err(EBUSY): the system's errno wrapped.
        #expect(VolumeEjector.errno(ofStatus: Int32(0xc000 | EBUSY)) == EBUSY)
        #expect(VolumeEjector.errno(ofStatus: Int32(bitPattern: 0xf8da_0002)) == EBUSY)
        #expect(VolumeEjector.errno(ofStatus: Int32(bitPattern: 0xf8da_000b)) == EIO)
        #expect(Errno.nameOrUnknown(of: ETIMEDOUT) == "ETIMEDOUT")
        #expect(Errno.nameOrUnknown(of: 9999) == "UNKNOWN")
    }
}
