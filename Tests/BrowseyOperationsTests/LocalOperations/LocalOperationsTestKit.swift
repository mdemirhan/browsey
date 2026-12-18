import BrowseyFileSystem
import BrowseyFoundation
// The disks local operations run on in tests: one the test answers for, and the disk itself with a stand-in Trash
import Darwin
import Foundation
import Testing
import os

@testable import BrowseyOperations

/// Every call goes through a closure the test can replace, and is recorded. Calls come from the operations' disk
/// threads.
final class TestLocalFileSystem: UndoFileSystem, @unchecked Sendable {
    struct Calls {
        var lstat: [String] = []
        var stat: [String] = []
        var mkdir: [String] = []
        var writeNewFile: [String] = []
        var rename: [(String, String)] = []
        var renameExclusive: [(String, String)] = []
        var rm: [(String, Bool, Bool)] = []
        var trash: [String] = []
        var readdir: [String] = []
    }

    private let lock = NSRecursiveLock()
    private var recorded = Calls()

    var lstatImpl: @Sendable (String) throws -> WriteServiceStats
    private let statImpl: @Sendable (String) throws -> WriteServiceStats
    private let mkdirImpl: @Sendable (String) throws -> Void
    var renameImpl: @Sendable (String, String) throws -> Void
    var renameExclusiveImpl: @Sendable (String, String) throws -> Void
    var rmImpl: @Sendable (String, Bool, Bool) throws -> Void
    var trashImpl: @Sendable (String) throws -> String?
    var readdirImpl: @Sendable (String) throws -> [String]
    var realpathImpl: @Sendable (String) throws -> String
    private let getFlagsImpl: @Sendable (String) throws -> UInt32
    var itemSizeImpl: (@Sendable (String) throws -> ItemSize)?
    /// Every folder takes new items, unless the test says otherwise.
    var canModifyFolderImpl: @Sendable (String) throws -> Void = { _ in }
    /// Every file written works, holding nothing, unless the test says otherwise.
    var writeNewFileImpl: @Sendable (String, Data) throws -> Void = { _, _ in }

    init(
        lstat: @escaping @Sendable (String) throws -> WriteServiceStats,
        stat: @escaping @Sendable (String) throws -> WriteServiceStats,
        mkdir: @escaping @Sendable (String) throws -> Void, rename: @escaping @Sendable (String, String) throws -> Void,
        renameExclusive: @escaping @Sendable (String, String) throws -> Void,
        rm: @escaping @Sendable (String, Bool, Bool) throws -> Void,
        trash: @escaping @Sendable (String) throws -> String?,
        readdir: @escaping @Sendable (String) throws -> [String],
        realpath: @escaping @Sendable (String) throws -> String,
        getFlags: @escaping @Sendable (String) throws -> UInt32
    ) {
        lstatImpl = lstat
        statImpl = stat
        mkdirImpl = mkdir
        renameImpl = rename
        renameExclusiveImpl = renameExclusive
        rmImpl = rm
        trashImpl = trash
        readdirImpl = readdir
        realpathImpl = realpath
        getFlagsImpl = getFlags
    }

    /// Nothing is there (lstat fails, without a code), every folder exists, and every
    /// write works; the Trash says where an item went (`inTrash`).
    static func stub() -> TestLocalFileSystem {
        TestLocalFileSystem(
            lstat: { _ in throw OperationError("missing") }, stat: { _ in Stats.directory() }, mkdir: { _ in },
            rename: { _, _ in }, renameExclusive: { _, _ in }, rm: { _, _, _ in }, trash: { inTrash($0) },
            readdir: { path in throw NativeError.errno(ENOENT, syscall: "scandir", path: path) },
            realpath: { $0 }, getFlags: { _ in 0 })
    }

    /// The disk itself, with a Trash that only says where an item would have gone.
    static func real() -> TestLocalFileSystem {
        let disk = NativeWriteFileSystem()
        let fileSystem = TestLocalFileSystem(
            lstat: { try disk.lstat(DiskPath($0)) }, stat: { try disk.stat(DiskPath($0)) },
            mkdir: { try disk.mkdir(DiskPath($0)) }, rename: { try disk.rename(DiskPath($0), DiskPath($1)) },
            renameExclusive: { try disk.renameExclusive(DiskPath($0), DiskPath($1)) },
            rm: { try disk.rm(DiskPath($0), recursive: $1, force: $2) }, trash: { inTrash($0) },
            readdir: { try disk.readdir(DiskPath($0)) }, realpath: { try disk.realpath(DiskPath($0)).string },
            getFlags: { try disk.getFlags(DiskPath($0)) })
        fileSystem.itemSizeImpl = { try NativeItemSize.of(DiskPath($0)) }
        fileSystem.writeNewFileImpl = { try disk.writeNewFile(DiskPath($0), $1) }
        return fileSystem
    }

    var calls: Calls { lock.withLock { recorded } }

    private func record(_ change: (inout Calls) -> Void) {
        lock.withLock { change(&recorded) }
    }

    func lstat(_ path: DiskPath) throws -> WriteServiceStats {
        record { $0.lstat.append(path.string) }
        return try lstatImpl(path.string)
    }

    func stat(_ path: DiskPath) throws -> WriteServiceStats {
        record { $0.stat.append(path.string) }
        return try statImpl(path.string)
    }

    func realpath(_ path: DiskPath) throws -> DiskPath { DiskPath(try realpathImpl(path.string)) }

    func readdir(_ path: DiskPath) throws -> [String] {
        record { $0.readdir.append(path.string) }
        return try readdirImpl(path.string)
    }

    func readlink(_ path: DiskPath) throws -> String { try PosixFileSystem().readlink(path) }

    func rename(_ from: DiskPath, _ to: DiskPath) throws {
        record { $0.rename.append((from.string, to.string)) }
        try renameImpl(from.string, to.string)
    }

    func renameExclusive(_ from: DiskPath, _ to: DiskPath) throws {
        record { $0.renameExclusive.append((from.string, to.string)) }
        try renameExclusiveImpl(from.string, to.string)
    }

    func mkdir(_ path: DiskPath) throws {
        record { $0.mkdir.append(path.string) }
        try mkdirImpl(path.string)
    }

    func writeNewFile(_ path: DiskPath, _ contents: Data) throws {
        record { $0.writeNewFile.append(path.string) }
        try writeNewFileImpl(path.string, contents)
    }

    /// The archive as the disk opens it: no test of these doubles extracts one.
    func openArchive(_ path: DiskPath) throws -> Int32 { try NativeArchive.open(path) }

    func rm(_ path: DiskPath, recursive: Bool, force: Bool) throws {
        record { $0.rm.append((path.string, recursive, force)) }
        try rmImpl(path.string, recursive, force)
    }

    func rmdir(_ path: DiskPath) throws { throw OperationError("rmdir isn't used by these operations") }

    func copyFile(
        _ source: DiskPath, _ destination: DiskPath, stop: StopSignal?, onProgress: (@Sendable (Int64) -> Void)?
    ) throws {
        throw OperationError("copyFile isn't used by these operations")
    }

    func getFlags(_ path: DiskPath) throws -> UInt32 { try getFlagsImpl(path.string) }
    func setFlags(_ path: DiskPath, _ flags: UInt32) throws {}

    func chmod(_ path: DiskPath, _ mode: UInt32) throws { throw OperationError("chmod isn't used by these operations") }
    func utimes(_ path: DiskPath, _ atimeMs: Double, _ mtimeMs: Double) throws {
        throw OperationError("utimes isn't used by these operations")
    }
    func copyMetadata(_ source: DiskPath, _ destination: DiskPath) throws {
        throw OperationError("copyMetadata isn't used by these operations")
    }
    func copyMetadataToRunInPlace(_ source: DiskPath, _ destination: DiskPath) throws {
        throw OperationError("copyMetadataToRunInPlace isn't used by these operations")
    }
    func setAcl(_ path: DiskPath, _ acl: String?) throws {
        throw OperationError("setAcl isn't used by these operations")
    }
    func getAcl(_ path: DiskPath) throws -> String? { throw OperationError("getAcl isn't used by these operations") }
    func canModifyFolder(_ path: DiskPath) throws { try canModifyFolderImpl(path.string) }
    func flushToDisk(_ path: DiskPath, wholeDisk: Bool) throws {}

    func trash(_ path: DiskPath) throws -> DiskPath? {
        record { $0.trash.append(path.string) }
        return try trashImpl(path.string).map(DiskPath.init)
    }

    /// Through `itemSizeImpl`; without it no size can be read, so the folders that held the item are measured again.
    func itemSize(_ path: DiskPath) throws -> ItemSize {
        guard let itemSizeImpl else { throw OperationError("No item size here.") }
        return try itemSizeImpl(path.string)
    }
}

/// `inTrash`: where a stand-in Trash says an item went.
func inTrash(_ path: String) -> String {
    "/Users/demo/.Trash/\(NodePath.basename(path))"
}

enum Stats {
    static func file(dev: Int64? = nil, ino: UInt64? = nil, mtimeMs: Double? = nil, links: UInt64? = nil)
        -> WriteServiceStats
    {
        WriteServiceStats(type: .file, mtimeMs: mtimeMs, ino: ino, dev: dev, links: links)
    }

    static func directory(dev: Int64? = nil, ino: UInt64? = nil, mtimeMs: Double? = nil) -> WriteServiceStats {
        WriteServiceStats(type: .directory, mtimeMs: mtimeMs, ino: ino, dev: dev)
    }
}

/// An error with a code.
func errorWithCode(_ message: String, _ code: ErrorCode) -> OperationError {
    OperationError(message, code: code)
}

/// A disk call the test holds until it lets it go: the call says it has begun, then waits.
final class HeldCall: @unchecked Sendable {
    private struct State {
        var hasBegun = false
        var waiters: [CheckedContinuation<Void, Never>] = []
    }

    private let semaphore = DispatchSemaphore(value: 0)
    private let state = OSAllocatedUnfairLock(initialState: State())

    var hasBegun: Bool { state.withLock { $0.hasBegun } }

    /// Returns once the call has begun: told by the call itself, so a busy machine only makes it later.
    func begun() async {
        await withCheckedContinuation { (continuation: CheckedContinuation<Void, Never>) in
            let begun = state.withLock { state in
                if !state.hasBegun { state.waiters.append(continuation) }
                return state.hasBegun
            }
            if begun { continuation.resume() }
        }
    }

    /// From the disk thread.
    func hold() {
        let waiters = state.withLock { state in
            state.hasBegun = true
            defer { state.waiters = [] }
            return state.waiters
        }
        for waiter in waiters { waiter.resume() }
        semaphore.wait()
    }

    func release() {
        semaphore.signal()
    }
}

extension WriteCoordinator {
    /// A coordinator over `fileSystem`, with a stub write service.
    static func local(
        _ fileSystem: TestLocalFileSystem, homePath: String = NSHomeDirectory(),
        options: WriteCoordinatorOptions? = nil
    ) -> WriteCoordinator {
        var options = options ?? WriteCoordinatorOptions()
        options.homePath = DiskPath(homePath)
        return WriteCoordinator(writeService: StubWriteService(), fileSystem: fileSystem, options: options)
    }
}

extension TestWindow {
    /// The statuses of everything it was sent.
    var statuses: [WriteOperationStatus] { progress.map(\.status) }

    /// Told by the window when the event comes rather than polled for until a deadline: in a
    /// full run the operation's disk thread and the main actor can both be kept waiting for seconds by other suites,
    /// which made a deadline fail operations that were only slow. A hang is caught by the suite's time limit.
    func ended(_ operationId: String) async -> WriteOperationEvent {
        if let end = end(of: operationId) { return end }
        return await withCheckedContinuation { continuation in
            var waiting = true
            let previous = onReceive
            onReceive = { message in
                previous?(message)
                guard waiting, case .progress(let event) = message, event.operationId == operationId,
                    event.status.isTerminal
                else { return }
                waiting = false
                continuation.resume(returning: event)
            }
        }
    }
}

extension Trait where Self == TimeLimitTrait {
    /// What a local operation test may take before it counts as hung: far beyond what any of them needs, even on a
    /// machine busy with the full run.
    static var localOperationHang: Self { .timeLimit(.minutes(2)) }
}
