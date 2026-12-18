import BrowseyFoundation
import Foundation
import Testing

@testable import BrowseyOperations

private let home: DiskPath = "/Users/demo"
private let startupDev: Int64 = 16_777_231

private let refusal = OperationError("“a.txt” couldn’t be moved to the trash because it’s in use.")

private final class Recorder: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [DiskPath] = []

    func record(_ path: DiskPath) { lock.withLock { paths.append(path) } }
    var all: [DiskPath] { lock.withLock { paths } }
}

private func makeTrashItem(
    devices: [DiskPath: Int64], flags: [DiskPath: UInt32] = [:], diskHasTrash: (@Sendable (DiskPath) -> Bool)? = nil,
    isReadOnly: (@Sendable (DiskPath) -> Bool)? = nil, trash: @escaping TrashItem.Trash
) -> TrashItem {
    TrashItem(
        trash: trash,
        lstat: { path in
            guard let dev = devices[path] else {
                throw OperationError("ENOENT: \(path)", code: .errno(ENOENT))
            }
            return WriteServiceStats(type: .file, dev: dev)
        },
        getFlags: { flags[$0] ?? 0 }, homePath: home, diskHasTrash: diskHasTrash, isReadOnly: isReadOnly)
}

private func failure(_ body: () throws -> DiskPath?) -> OperationError? {
    do {
        _ = try body()
        return nil
    } catch {
        return error as? OperationError
    }
}

struct TrashItemTests {
    @Test func movesTheItemToTheTrash() throws {
        let recorder = Recorder()
        let trashItem = makeTrashItem(devices: [:]) { path in
            recorder.record(path)
            return "/Users/demo/.Trash/a 2.txt"
        }

        #expect(try trashItem("/Users/demo/a.txt") == "/Users/demo/.Trash/a 2.txt")
        #expect(recorder.all == ["/Users/demo/a.txt"])
    }

    @Test func givesTheTrashsOwnReasonOnTheStartupDiskNeverSuggestingToDelete() {
        let trashItem = makeTrashItem(devices: [home: startupDev, "/Users/demo/a.txt": startupDev]) { _ in throw refusal
        }

        let error = failure { try trashItem("/Users/demo/a.txt") }

        #expect(error?.message == refusal.message)
        #expect(error?.code == nil)
    }

    @Test func saysALockedItemIsLocked() {
        let trashItem = makeTrashItem(
            devices: [home: startupDev, "/Users/demo/a.txt": startupDev], flags: ["/Users/demo/a.txt": 0x2]
        ) { _ in throw refusal }

        #expect(
            failure { try trashItem("/Users/demo/a.txt") }?.message
                == "“a.txt” is locked. Unlock it in Get Info and try again.")
    }

    // A network share or some USB drives have no Trash: only there may deleting be offered. The Trash says so with
    // NSFeatureUnsupportedError, which NativeFS.trashItem gives as ENOTSUP.
    // A disk that can only be read (a disk image, a write-protected card) answers as one without a Trash does. It
    // isn't one: deleting for good, which would fail there too, is never offered for it.
    @Test func saysADiskCanOnlyBeReadInsteadOfTakingItForOneWithoutATrash() {
        let refuse: TrashItem.Trash = { _ in
            throw NativeError(
                message: "“a.txt” couldn’t be moved to the trash because the volume “Image” doesn’t have one.",
                code: .errno(ENOTSUP))
        }
        let trashItem = makeTrashItem(
            devices: [home: startupDev, "/Volumes/Image/a.txt": 50], diskHasTrash: { _ in false },
            isReadOnly: { $0 == "/Volumes/Image/a.txt" }, trash: refuse)

        let error = failure { try trashItem("/Volumes/Image/a.txt") }

        // Said as a disk that can only be read: an Undo drops the step for good rather than trying it again.
        #expect(error?.code == .errno(EROFS))
        #expect(error?.message == "“a.txt” couldn’t be moved to the Trash because its disk is read-only.")
    }

    @Test func tellsADiskThatCanBeWrittenTo() {
        #expect(!TrashItem.isOnReadOnlyDisk(DiskPath(NSTemporaryDirectory())))
        #expect(!TrashItem.isOnReadOnlyDisk(DiskPath(NSTemporaryDirectory() + "/gone-\(UUID().uuidString)")))
    }

    @Test func marksADiskTheTrashSaysHasNoneAsOneThatMayHaveNoTrash() {
        let trashItem = makeTrashItem(devices: [home: startupDev, "/Volumes/Share/a.txt": 50]) { _ in
            throw NativeError(
                message: "“a.txt” couldn’t be moved to the trash because the volume “Share” doesn’t have one.",
                code: .errno(ENOTSUP))
        }

        let error = failure { try trashItem("/Volumes/Share/a.txt") }

        #expect(error?.code == .noTrash)
        #expect(error?.message == "“a.txt” couldn’t be moved to the Trash. This disk may not have a Trash.")
    }

    // A failure the Trash gives no errno for (NSFileWriteUnknownError, say) says nothing about the disk having no
    // Trash: taken for one, it offered to delete for good with that reason.
    @Test func givesTheTrashsOwnReasonOnAnotherDiskForAFailureItGivesNoCodeFor() {
        let reason = NativeError(message: "“a.txt” couldn’t be moved to the trash.")
        let trashItem = makeTrashItem(devices: [home: startupDev, "/Volumes/Share/a.txt": 50]) { _ in throw reason }

        let error = failure { try trashItem("/Volumes/Share/a.txt") }

        #expect(error?.message == reason.message)
        #expect(error?.code != .noTrash)
    }

    // A network share without a Trash often answers with no errno once something was trashed: the kind of disk
    // tells then.
    @Test func marksAFailureWithNoCodeOnADiskTakenToHaveNoTrash() {
        let reason = NativeError(message: "“a.txt” couldn’t be moved to the trash.")
        let trashItem = makeTrashItem(
            devices: [home: startupDev, "/Volumes/Share/a.txt": 50],
            diskHasTrash: { !$0.isInside("/Volumes/Share") }, trash: { _ in throw reason })

        let error = failure { try trashItem("/Volumes/Share/a.txt") }

        #expect(error?.code == .noTrash)
        #expect(error?.cause as? NativeError == reason)
    }

    @Test func keepsTheTrashsReasonForAFailureWithACodeOnADiskTakenToHaveNoTrash() {
        let reason = NativeError(message: "The disk is full.", code: .errno(ENOSPC))
        let trashItem = makeTrashItem(
            devices: [home: startupDev, "/Volumes/Share/a.txt": 50], diskHasTrash: { _ in false },
            trash: { _ in throw reason })

        let error = failure { try trashItem("/Volumes/Share/a.txt") }

        #expect(error?.message == reason.message)
        #expect(error?.code != .noTrash)
    }

    // Deleting for good must never be offered for these: the disk has a Trash, the item just couldn't go to it.
    @Test(arguments: [EACCES, EPERM, EROFS, ENOENT, EIO, ENOSPC, ECANCELED, EINVAL])
    func givesTheTrashsOwnReasonOnAnotherDisk(errnum: Int32) {
        let reason = NativeError(message: "You don’t have permission to access “a.txt”.", code: .errno(errnum))
        let trashItem = makeTrashItem(devices: [home: startupDev, "/Volumes/USB/a.txt": 50]) { _ in throw reason }

        let error = failure { try trashItem("/Volumes/USB/a.txt") }

        #expect(error?.message == reason.message)
        // A disk that can only be read keeps its errno, which tells an Undo to drop the step; a failure that may pass
        // has none of its own.
        #expect(error?.code == (errnum == EROFS ? .errno(EROFS) : nil))
    }

    @Test func givesTheTrashsReasonForAnItemThatIsGone() {
        let trashItem = makeTrashItem(devices: [home: startupDev]) { _ in throw refusal }

        let error = failure { try trashItem("/Volumes/Share/a.txt") }
        #expect(error?.message == refusal.message)
        #expect(error?.code == .errno(ENOENT))
    }

    // A look at the item that fails for another reason than its being gone (a share that stopped answering, no
    // permission) doesn't take it for gone: an Undo keeps the step for a later try.
    @Test(arguments: [EACCES, EIO])
    func aLookThatFailsIsntTakenForAnItemGone(errnum: Int32) {
        let trashItem = TrashItem(
            trash: { _ in throw refusal },
            lstat: { path in
                if path == home { return WriteServiceStats(type: .directory, dev: startupDev) }
                throw OperationError("can't look", code: .errno(errnum))
            },
            getFlags: { _ in 0 }, homePath: home)

        let error = failure { try trashItem("/Volumes/Share/a.txt") }

        #expect(error?.message == refusal.message)
        #expect(error?.code == nil)
    }

    // Without a sentence of its own, the failure names the item.
    @Test func namesTheItemWhenTheTrashGaveNoReason() {
        let trashItem = makeTrashItem(devices: [home: startupDev, "/Users/demo/a.txt": startupDev]) { _ in
            throw OperationError("")
        }

        #expect(failure { try trashItem("/Users/demo/a.txt") }?.message == "“a.txt” couldn’t be moved to the Trash.")
    }
}
