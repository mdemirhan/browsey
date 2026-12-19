import BrowseyFoundation
import BrowseyTestSupport
import Darwin
import Foundation
import IOKit
import Testing

@testable import BrowseyFileSystem

/// A disk image attached on this Mac. Its image file is a test's own; the `/dev/diskN` it had, and the
/// `/Volumes/<name>` its volume had, go to the next disk attached anywhere on the Mac once it is gone
/// (other test processes attach and detach clones all the time), so a test asks after the image.
///
/// Read from the I/O Registry, where every disk of an attached image (its whole disk, its slices, the APFS
/// container synthesized on it) has the image's path above it, and not from `hdiutil info`: that listing now
/// and then leaves out an image that is attached while the Mac is busy (one listing has it, the next doesn't,
/// with nothing detaching it).
private struct AttachedImage {
    let path: String
    let devices: Set<String>
    let mountPoints: Set<String>
}

private let parentsRecursively = IOOptionBits(kIORegistryIterateParents | kIORegistryIterateRecursively)

/// The path of the image a disk entry of the registry is on; nil for a disk that isn't an image's.
private func imagePath(of media: io_registry_entry_t) -> String? {
    let value = IORegistryEntrySearchCFProperty(
        media, kIOServicePlane, "image-path" as CFString, kCFAllocatorDefault, parentsRecursively)
    let path: String? =
        if let data = value as? Data { String(decoding: data.prefix { $0 != 0 }, as: UTF8.self) } else {
            value as? String
        }
    return path.map(realPath)
}

/// The devices (`/dev/disk5s1`) of the disks on the image at `path`, empty once it is detached.
private func devices(ofImageAt path: String) -> Set<String> {
    var media: io_iterator_t = IO_OBJECT_NULL
    guard IOServiceGetMatchingServices(kIOMainPortDefault, IOServiceMatching("IOMedia"), &media) == KERN_SUCCESS
    else { return [] }
    defer { IOObjectRelease(media) }
    var devices = Set<String>()
    while case let entry = IOIteratorNext(media), entry != IO_OBJECT_NULL {
        defer { IOObjectRelease(entry) }
        guard imagePath(of: entry) == path,
            let name = IORegistryEntryCreateCFProperty(entry, "BSD Name" as CFString, kCFAllocatorDefault, 0)?
                .takeRetainedValue() as? String
        else { continue }
        devices.insert("/dev/\(name)")
    }
    return devices
}

/// realpath(3): resolvingSymlinksInPath would take /private off a mount point in a temporary folder.
private func realPath(_ path: String) -> String {
    guard let resolved = realpath(path, nil) else { return path }
    defer { free(resolved) }
    return String(cString: resolved)
}

/// The image at `path` as attached now; nil once it is detached.
private func attachedImage(at path: String) -> AttachedImage? {
    let devices = devices(ofImageAt: path)
    guard !devices.isEmpty else { return nil }
    let mountPoints = VolumeListing.mounts().filter { devices.contains($0.source) }.map { realPath($0.path.string) }
    return AttachedImage(path: path, devices: devices, mountPoints: Set(mountPoints))
}

/// The image whose volume is mounted at `path`.
private func image(mountedAt path: String) throws -> AttachedImage {
    let source = try source(of: path)
    let bsdName = String(source.dropFirst("/dev/".count))
    let media = IOServiceGetMatchingService(kIOMainPortDefault, IOBSDNameMatching(kIOMainPortDefault, 0, bsdName))
    try #require(media != IO_OBJECT_NULL, "the registry has no \(source)")
    defer { IOObjectRelease(media) }
    let imagePath = try #require(imagePath(of: media), "\(source) is not on a disk image")
    return try #require(attachedImage(at: imagePath))
}

/// `image` as attached now; nil once it is detached.
private func attached(_ image: AttachedImage) -> AttachedImage? {
    attachedImage(at: image.path)
}

/// Whether `image` is detached, waiting a few seconds for the registry to let go of its disks: Disk Arbitration
/// can tell of an eject before the kernel has taken the disks away.
private func detached(_ image: AttachedImage) -> Bool {
    for _ in 0..<50 {
        if attached(image) == nil { return true }
        usleep(100_000)
    }
    return attached(image) == nil
}

private func isMounted(_ path: String) -> Bool {
    VolumeListing.mounts().contains { $0.path == DiskPath(path) }
}

/// The device node (`/dev/disk5s1`) mounted at `path`. It names this volume only while its image is
/// attached.
private func source(of path: String) throws -> String {
    try #require(VolumeListing.mounts().first { $0.path == DiskPath(path) }).source
}

private func isMounted(source: String) -> Bool {
    VolumeListing.mounts().contains { $0.source == source }
}

private func wholeDevice(of path: String) throws -> String {
    let record = try #require(VolumeListing.mounts().first { $0.path == DiskPath(path) })
    let disk = try #require(VolumeListing.deviceDisk(of: record, PhysicalDisk.lookup(bsdName:)))
    return "/dev/\(disk.whole)"
}

// One at a time: each attaches and ejects a disk image of its own, which hdiutil does in turn.
@Suite(.serialized) struct VolumeEjectorTests {
    @Test(.tags(.diskImage), .diskImages) func unmountsTheVolumeAndEjectsItsDiskDetachingADiskImage() async throws {
        try await DiskImage.withVolume(.apfs) { folder in
            let image = try image(mountedAt: folder.path)
            #expect(isMounted(folder.path))
            // The disk the eject is to take away is this image's.
            #expect(try image.devices.contains(wholeDevice(of: folder.path)))
            try await VolumeEjector.eject(path: DiskPath(folder.path), wholeDisk: true)
            // Detached, so none of its volumes is mounted either.
            #expect(detached(image))
        }
    }

    // Disk Arbitration that doesn't answer in time: the eject fails with ETIMEDOUT rather than waiting on. No time
    // at all to answer stands for a share that stopped answering. Only a release runs it: it mounts an image.
    @Test(.tags(.diskImage), .diskImages, .enabled(if: ReleaseTests.enabled))
    func givesUpWhenTheDiskDoesntAnswerInTime() async throws {
        try await DiskImage.withVolume(.apfs) { folder in
            let error = await #expect(throws: EjectError.self) {
                try await VolumeEjector.eject(path: DiskPath(folder.path), timeoutSeconds: 0)
            }
            #expect(error?.errnum == ETIMEDOUT)
            #expect(error?.path == DiskPath(folder.path))
        }
    }

    @Test(.tags(.diskImage), .diskImages) func unmountsOnlyTheVolumeWithoutWholeDiskLeavingItsDiskAttached()
        async throws
    {
        try await DiskImage.withVolume(.apfs) { folder in
            let image = try image(mountedAt: folder.path)
            let device = try wholeDevice(of: folder.path)
            let source = try source(of: folder.path)
            try await VolumeEjector.eject(path: DiskPath(folder.path))
            // Still attached, the image keeps its devices, so what is mounted from them would be its own.
            let still = try #require(attached(image))
            #expect(still.devices.contains(device) && still.devices.contains(source))
            #expect(still.mountPoints.isEmpty)
            #expect(!isMounted(source: source))
        }
    }

    @Test(.tags(.diskImage), .diskImages) func refusesWithEBUSYWhileAFileIsOpenOnTheVolumeAndForcesWhenAsked()
        async throws
    {
        try await DiskImage.withVolume(.apfs) { folder in
            let image = try image(mountedAt: folder.path)
            let file = folder.appendingPathComponent("open.txt")
            try Data("held".utf8).write(to: file)
            let handle = try FileHandle(forReadingFrom: file)
            defer { try? handle.close() }
            do {
                try await VolumeEjector.eject(path: DiskPath(folder.path), wholeDisk: true)
                Issue.record("the eject should have been refused")
            } catch let error as EjectError {
                #expect(error.errnum == EBUSY)
                #expect(error.path == DiskPath(folder.path))
            }
            #expect(attached(image)?.mountPoints.contains(folder.path) == true)
            try await VolumeEjector.eject(path: DiskPath(folder.path), force: true, wholeDisk: true)
            #expect(detached(image))
        }
    }

    @Test func failsWithENOENTWhereNothingIsMounted() async throws {
        let folder = try TemporaryDirectory(prefix: "native-eject")
        defer { folder.remove() }
        do {
            try await VolumeEjector.eject(path: DiskPath(folder.path))
            Issue.record("nothing is mounted there")
        } catch let error as EjectError {
            #expect(error.errnum == ENOENT)
            #expect(error.path == DiskPath(folder.path))
        }
        let response = await EjectOutcome.ejectVolume(
            EjectRequest(path: DiskPath(folder.path), wholeDisk: false, force: false))
        #expect(response.status == .ejected)
    }
}
